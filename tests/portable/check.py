#!/usr/bin/env python3
"""Exercise the shared Cumulus code on Linux. See README.md for coverage."""
import argparse
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess as sp
import sys
import tempfile

sys.dont_write_bytecode = True
from project import REPO, stage

# Verify both checkouts before executing any manifest from either dependency.
PINS = {
    "swift-crypto": ("5.4.0", "df01f95c89b1e93435419ed15ffd51c9d98293db"),
    "swift-asn1": ("1.8.1", "298eca20ac3bff311aea140d21ee221f1cc04460"),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def checkout(work, env, dependencies):
    for name, (release, pin) in PINS.items():
        dest = work / name
        url = f"https://github.com/apple/{name}.git"
        ref = f"refs/tags/{release}"
        if dependencies:
            local = (dependencies / name).resolve(strict=True)
            require((local / ".git").is_dir(), f"Provide a local checkout of {name}")
            url, ref = local.as_uri(), pin

        def git(*args):
            return sp.check_output(
                ["git", "-c", "core.hooksPath=/dev/null", "-c", "fetch.fsckObjects=true",
                 "-c", "http.followRedirects=false", "-c", "credential.helper=", *args],
                cwd=dest, env=env, text=True, timeout=180,
            ).strip()

        dest.mkdir(mode=0o700)
        git("init", "--quiet")
        git("fetch", "--quiet", "--no-tags", "--depth=1", url, ref)
        require(git("rev-parse", "FETCH_HEAD^{commit}") == pin, f"Unexpected {name} revision")
        git("checkout", "--quiet", "--detach", pin)
        require(git("rev-parse", "HEAD") == pin and not git("status", "--porcelain"), "Checkout changed")
        print(f"Verified {name} {release} {pin}", flush=True)


def exercise(args, work):
    app = work / "app"
    home = work / "home"
    temp = work / "tmp"
    home.mkdir()
    temp.mkdir()
    # Do not forward cloud credentials, bank configuration, dynamic loader
    # flags, existing developer accounts, signing settings or personal prefs.
    env = {
        "PATH": os.environ["PATH"],
        "HOME": str(home), "TMPDIR": str(temp), "LANG": "C.UTF-8",
        "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
        "GIT_TERMINAL_PROMPT": "0", "GIT_ALLOW_PROTOCOL": "file" if args.dependencies else "https",
        "SWIFTCI_USE_LOCAL_DEPS": "1", "SWIFT_BACKTRACE": "enable=no",
        "SWIFTPM_MODULECACHE_OVERRIDE": str(work / "modules"),
        "CLANG_MODULE_CACHE_PATH": str(work / "modules"),
        "SWIFT_MODULECACHE_PATH": str(work / "modules"),
        "NO_PROXY": "127.0.0.1,localhost", "no_proxy": "127.0.0.1,localhost",
    }
    version = sp.check_output(["swift", "--version"], env=env, text=True, timeout=20)
    print(version.splitlines()[0], flush=True)
    require(re.search(r"Swift version 6\.[234]\.", version), "Use Swift 6.2 through 6.4 for this profile")
    sp.run(["node", "-e", "if (+process.versions.node.split('.')[0] < 22) process.exit(1)"],
           env=env, check=True, timeout=20)
    stage(app)
    fetch_env = env.copy()
    if not args.dependencies:
        # Keep HTTPS transport settings only for fetching the two public
        # repositories. The compiler and the tests never inherit the proxy.
        for key in ("HTTPS_PROXY", "https_proxy", "SSL_CERT_FILE", "SSL_CERT_DIR", "GIT_SSL_CAINFO"):
            if key in os.environ:
                fetch_env[key] = os.environ[key]
    checkout(work, fetch_env, args.dependencies)
    env["GIT_ALLOW_PROTOCOL"] = "file"

    def run(*cmd, cwd=app, timeout=120):
        sp.run(cmd, check=True, cwd=cwd, env=env, timeout=timeout)

    # Keep one known layout for XCTest discovery and the service runner.
    run("swift", "build", "--build-tests", "-j", str(args.jobs), "--build-system", "native", timeout=1200)
    binary = app / ".build/debug"
    run("node", REPO / "tests/integration/mcp.mjs", binary / "SampleMCP")
    run(binary / "BackupProbe", cwd=REPO)
    if args.services:
        run("node", REPO / "tests/integration/local.mjs", "self_hosted", "--swift-test", timeout=320)
        if args.move:
            env["DENO_DIR"] = str(args.move.resolve(strict=True))
            run("node", REPO / "tests/integration/move.mjs", "--portable", timeout=600)
    else:
        env.update(CUMULUS_INTEROP="1", KONTUR_SQL_TEST="1")
        result = sp.run([binary / "CumulusChecksPackageTests.xctest"], cwd=app, env=env,
                        text=True, stdout=sp.PIPE, stderr=sp.STDOUT, timeout=180)
        cases = re.findall(r"^Test Case '([^']+)' passed \(", result.stdout, re.M)
        skipped = re.findall(r"^Test Case '([^']+)' skipped \(", result.stdout, re.M)
        deferred = [
            "CumulusDeviceTests.testEndToEndTwoClientsAndDivergence",
            "CumulusMoveTests.testPortableWorkspace",
            "CumulusTransferTests.testTwoDeviceLoopback",
        ]
        if result.returncode or len(set(cases)) < 109 or sorted(skipped) != deferred:
            locations = re.findall(r"\b[A-Za-z]+Tests\.swift:\d+", result.stdout)
            raise SystemExit("Check the Swift result at " + (", ".join(locations[:8]) or "test discovery"))
        print("PASS", len(cases), "Swift tests on Linux. Use --services for two sync tests. The move test needs its own servers.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--services", action="store_true", help="Add disposable loopback Auth/REST and sync")
    parser.add_argument("--move", type=Path, metavar="DENO_CACHE",
                        help="Also test three host transitions with --services and a prewarmed Deno cache")
    parser.add_argument("--dependencies", type=Path, help="Local parent of the two pinned Apple Git checkouts")
    parser.add_argument("--jobs", type=int, choices=range(1, 9), default=3)
    args = parser.parse_args()
    require(sys.platform == "linux" and platform.machine() == "x86_64" and os.geteuid() != 0,
            "Use an unprivileged x86-64 Linux account.")
    if args.move:
        require(args.services and args.move.is_dir() and shutil.which("deno"),
                "Use --services --move PATH with an existing Deno cache.")
    for tool in ["swift", "node", "git"] + (["initdb", "postgres", "gotrue", "postgrest"] if args.services else []):
        require(shutil.which(tool), f"Install {tool} first. See docs/testing.md.")
    for package in ["pg", "@electric-sql/pglite"]:
        require((REPO / "node_modules" / package / "package.json").is_file(),
                "Run npm ci --ignore-scripts at the repository root.")
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="cumulus-swift-") as root:
        exercise(args, Path(root).resolve())


if __name__ == "__main__":
    main()
