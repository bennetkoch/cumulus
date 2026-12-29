#!/usr/bin/env python3
"""Build a deterministic full-source ZIP from an audited Git commit.

Run from a clean, complete clone. Refuse to include worktree-only files, local
deployment artifacts, symlinks and unaudited submodules. Never overwrite a file.
"""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile, ZipInfo, ZIP_STORED

ROOT = Path(__file__).resolve().parents[2]


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    out = parser.parse_args().output.resolve()
    if out.suffix.lower() != ".zip" or ROOT in out.parents or out.exists():
        raise SystemExit("Choose an unused .zip outside the checkout")
    if git("status", "--porcelain", "--untracked-files=normal"):
        raise SystemExit("Commit or move unreviewed changes before archiving")
    sha = git("rev-parse", "--verify", "HEAD").strip().decode()
    subprocess.run([sys.executable, "scripts/audit.py", "--history"], check=True, cwd=ROOT)
    if git("rev-parse", "HEAD").strip().decode() != sha:
        raise SystemExit("Source changed during the audit")
    # A fixed timestamp and no compression keep bytes stable across zlib versions.
    entries = []
    for row in git("ls-tree", "-rz", sha).split(b"\0"):
        if not row:
            continue
        header, raw = row.split(b"\t", 1)
        mode, kind, oid = header.decode().split()
        name = raw.decode()
        if (mode not in ("100644", "100755") or kind != "blob" or
                Path(name).is_absolute() or ".." in Path(name).parts or "\\" in name):
            raise SystemExit("Unexpected source entry")
        entries.append((name, mode, oid))
    with subprocess.Popen(["git", "cat-file", "--batch"], cwd=ROOT, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as process, ZipFile(out, "x") as archive:
        for name, mode, oid in sorted(entries):
            process.stdin.write((oid + "\n").encode())
            process.stdin.flush()
            actual, kind, length = process.stdout.readline().decode().split()
            if actual != oid or kind != "blob" or int(length) > 6_000_000:
                raise SystemExit("Object mismatch")
            data = process.stdout.read(int(length))
            if len(data) != int(length) or process.stdout.read(1) != b"\n":
                raise SystemExit("Truncated object")
            entry = ZipInfo("Cumulus/" + name, date_time=(2026, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = int(mode, 8) << 16
            archive.writestr(entry, data, compress_type=ZIP_STORED)
        process.stdin.close()
        if process.wait():
            raise SystemExit("Object extraction failed")
        archive.comment = sha.encode()
    print("Commit", sha, "• files", len(entries))
    print(hashlib.sha256(out.read_bytes()).hexdigest(), out.name)


if __name__ == "__main__":
    main()
