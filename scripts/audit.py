#!/usr/bin/env python3
"""Privacy gate for the exact Git index and all reachable history.

Run locally from a full clone. Reports paths/rule names, never matched values.
Requires gitleaks 8.30.1 or later. Review the resulting tree by hand too.
"""
import argparse
import base64
import collections
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
os.umask(0o077)


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


# False positives, reviewed line by line. Each entry matches a particular
# source block, never a path alone. A one-byte change triggers review again.
REVIEW = {
    # SHA-256 integrity pins for the two auth modules in the service template.
    ("generic-api-key", "app/Service/source-map.json", "cceaea40be74fe9e6c55beae"),
    ("generic-api-key", "app/Service/source-map.json", "d4a65fac9272984e48d6fc84"),
    # Swift type declarations without values.
    ("generic-api-key", "app/Sources/KonturCore/Pairing.swift", "d183a11ec6dd87fa83271fe4"),
    ("generic-api-key", "app/Sources/KonturCore/ReaderClient.swift", "3cc9da43092335c60624d7d6"),
    # PEM delimiters in a parser and a locally generated, ephemeral test key.
    ("private-key", "app/Sources/KonturCore/EnableClient.swift", "60279de904a86cd2ea16079a"),
    ("private-key", "app/Tests/KonturCoreTests/BankTests.swift", "1ab678648138b827324f03e7"),
}

rules = {
    "local path": rb"/[U]sers/[^/\t\n <>\"']+/|/private/var/[f]olders/",
    "deployment": rb"(?:[a-z0-9]{20}[.]supabase[.]co|appgprj_[0-9a-f]{30,}|[a-z0-9-]{1,63}[.]webapp[.]openai[.]com)",
    "bank identifier": rb"(?<![a-z0-9])[a-z]{2}\d{2}(?: ?\d){15,26}(?!\d)",
    "private key material": rb"-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----\s+[A-Za-z0-9+/]{22,}",
    "project key": rb"sb_(?:secret|publishable)_[0-9a-z_-]{14,}",
    "session": rb"eyJ[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}",
    "mailbox": rb"\b[a-z0-9_.+-]{1,65}@(?:icloud|gmail|outlook|protonmail|me)\.com\b",
    "image metadata": rb"(?i)GPSLatitude|GPSLongitude|http://ns.adobe.com/xap/1\.0/|Exif\x00\x00",
}
rules = {name: re.compile(pattern, re.I) for name, pattern in rules.items()}
forbidden = re.compile(
    r"(^|/)(\.env(?:\..*)?|private|\.build|\.temp|node_modules|xcuserdata|DerivedData|backups|exports)(/|$)"
    r"|\.(?:mobileprovision|cer|crt|der|pem|pfx|key|p8|p12|ipa|app|dmg|xcarchive|zip|sqlite[\w-]*|db|log|har|heic|eml|pdf|ofx|xlsx|kontur|cumulus|gz|bak|pgp|age)$",
    re.I,
)
issues = set()
checked = set()
reviewed = collections.Counter()


def inspect(name, data, depth=0):
    if forbidden.search(name) or ".." in Path(name).parts or not name.isprintable():
        issues.add(("restricted name", name))
    if name.lower().endswith((".csv", ".tsv")) and name not in {
        "app/examples/bank.csv", "app/examples/normalize.csv"
    }:
        issues.add(("unreviewed statement", name))
    if name.lower().endswith(".json") and b"cumulus.setup.v1" in data:
        issues.add(("server setup file", name))
    digest = hashlib.sha256(data).digest()
    if digest in checked:
        return
    checked.add(digest)
    if len(data) > 6_000_000:
        issues.add(("oversize file", name))
    for rule, pattern in rules.items():
        if rule == "image metadata" and not data.startswith((b"\x89PNG",b"RIFF",b"\xff\xd8")):
            continue
        if pattern.search(data):
            issues.add((rule, name))
    if b";base64," in data and depth < 2:
        for match in re.finditer(rb"data:(?:font|image)/[^;]{2,40};base64,([A-Za-z0-9+/]{20,}={0,2})",data):
            try:
                item=base64.b64decode(match.group(1),validate=True)
            except ValueError:
                issues.add(("unreadable inline object", name))
            else:
                inspect(name+" (embedded)",item,depth+1)


def gitleaks(cmd, target, root):
    report = root / (cmd + ".json")
    args = ["gitleaks", cmd, str(target), "--redact=100", "--no-banner",
            "--report-format", "json", "--report-path", str(report), "--ignore-gitleaks-allow"]
    if cmd=="git":
        args.extend(["--log-opts=--all --full-history -m"])
    result = subprocess.run(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if result.returncode not in (0,1) or not report.exists():
        raise SystemExit("Gitleaks did not complete. Check installation and flags.")
    records=json.loads(report.read_bytes())
    if result.returncode==1 and not records:
        raise SystemExit("Gitleaks failed without a report.")
    for f in records:
        name=f["File"]
        if cmd=="dir":
            path=Path(name)
            if path.is_absolute():
                name=path.relative_to(target).as_posix()
            content=(target/name).read_bytes()
        else:
            content=git("show",f["Commit"]+":"+name)
        block=b"\n".join(content.splitlines()[f["StartLine"]-1:f["EndLine"]])
        token=(f["RuleID"],name,hashlib.sha256(block).hexdigest()[:24])
        if token in REVIEW:
            reviewed[cmd]+=1
        else:
            issues.add((cmd+" "+f["RuleID"],name+" line "+str(f["StartLine"])))


def read_blobs(entries, destination=None):
    """Read only object IDs emitted by Git. Do not apply smudge or textconv filters."""
    names = collections.defaultdict(set)
    for oid, name in entries:
        if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", oid):
            raise SystemExit("Invalid object ID")
        names[oid].add(name)
    with subprocess.Popen(["git", "cat-file", "--batch"], cwd=ROOT,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for oid, paths in names.items():
            proc.stdin.write((oid + "\n").encode())
            proc.stdin.flush()
            header = proc.stdout.readline().decode().split()
            if len(header) != 3 or header[0] != oid:
                raise SystemExit("Missing object")
            size = int(header[2])
            if size > 6_000_000:
                raise SystemExit("Oversize object " + min(paths))
            data = proc.stdout.read(size)
            if len(data) != size or proc.stdout.read(1) != b"\n":
                raise SystemExit("Incomplete object")
            if header[1] == "blob":
                for name in sorted(paths):
                    inspect(name, data)
                    if destination:
                        path = destination / name
                        path.parent.mkdir(parents=True, exist_ok=True)
                        path.write_bytes(data)
            elif destination:
                raise SystemExit("Unexpected non-blob")
        proc.stdin.close()
        if proc.wait():
            raise SystemExit("Git object scan failed")


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--history", action="store_true", help="include all reachable commits")
    args=parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="cumulus-index-") as scratch:
        root=Path(scratch)
        stage=root/"index"
        stage.mkdir()
        if (ROOT / ".gitleaks.toml").exists() or (ROOT / ".gitleaksignore").exists():
            raise SystemExit("Do not apply repository-specific Gitleaks exclusions")
        entries = []
        for line in git("ls-files", "--stage", "-z").split(b"\0"):
            if not line:
                continue
            attrs, name = line.decode().split("\t", 1)
            mode, oid, number = attrs.split()
            if mode not in ("100644", "100755") or number != "0" or Path(name).is_absolute() or ".." in Path(name).parts:
                raise SystemExit("Refusing symlink, unmerged path or submodule")
            entries.append((oid, name))
        paths = len(entries)
        read_blobs(entries, stage)
        if not (stage/"LICENSE").is_file() or paths<1:
            raise SystemExit("Missing staged source or license")
        gitleaks("dir",stage,root)
        if args.history:
            if git("rev-parse","--is-shallow-repository").strip()!=b"false":
                raise SystemExit("Fetch complete history before auditing")
            history = set()
            for row in git("log", "--all", "--raw", "--full-history", "-m", "--no-abbrev",
                           "--format=", "--no-renames", "-z").split(b"\0"):
                if not row:
                    continue
                if row.startswith(b":"):
                    attrs = row[1:].decode().split()
                    if len(attrs) != 5 or attrs[1] not in ("100644", "100755", "000000"):
                        raise SystemExit("Unsupported path mode in history")
                    oid = attrs[3] if attrs[1] != "000000" else None
                    continue
                if oid:
                    history.add((oid, row.decode()))
                oid = None
            read_blobs(history)
            inspect("(commit metadata)", git("log", "--all", "--format=%B%n%ae%n%ce"))
            gitleaks("git",ROOT,root)
        print("Staged files",paths,"• unique objects",len(checked),"• reviewed exact matches",dict(reviewed))
        for rule,path in sorted(issues):
            print("REVIEW",rule,path)
        if issues: raise SystemExit("Unresolved findings. Do not release.")
        print("No unresolved scanner findings. Manual privacy and license review still required.")


if __name__=="__main__":
    main()
