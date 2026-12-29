#!/usr/bin/env python3
"""Run Xcode-local StoreKit and UI tests on a disposable iPhone simulator.

The selector uses only available iPhone simulator templates and never boots,
resets, or deletes any existing device. This is not an Apple Sandbox test.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-"
DEVICE = "com.apple.CoreSimulator.SimDeviceType.iPhone-"
SUITES = {"store": ("CumulusStoreTests", 2), "ui": ("CumulusUITests", 4)}


def select_template(inventory, sdk, store=True):
    candidates = []
    for runtime, devices in inventory["devices"].items():
        if not re.fullmatch(re.escape(RUNTIME) + r"\d+-\d+(?:-\d+)?", runtime):
            continue
        version = tuple(map(int, runtime[len(RUNTIME):].split("-")))[:2]
        if version > sdk or version < (17, 0):
            continue
        # SKTestSession failed on several simulator versions ahead of 26.6.
        if store and (26, 3) <= version < (26, 6):
            continue
        for item in devices:
            kind = item.get("deviceTypeIdentifier", "")
            if not item.get("isAvailable") or not re.fullmatch(
                re.escape(DEVICE) + r"\d+[a-z]?(?:-[A-Za-z]+)*", kind
            ):
                continue
            generation = int(re.search(r"\d+", kind[len(DEVICE):]).group())
            candidates.append((version, kind.endswith("-Pro-Max"), generation, runtime, kind))
    if not candidates:
        raise SystemExit("Install an available iPhone simulator compatible with the selected Xcode and test suite.")
    return max(candidates)[-2:]


def verify_summary(report, minimum):
    if (report["result"] != "Passed" or report["failedTests"] or report["skippedTests"]
            or report["passedTests"] < minimum or report["totalTestCount"] != report["passedTests"]):
        raise ValueError("Missing, skipped, or failing iPhone tests")
    return report["passedTests"]


def check():
    picker = {"devices": {}}

    def add(version, device, available=True):
        picker["devices"].setdefault(RUNTIME + version, []).append({
            "deviceTypeIdentifier": DEVICE + device, "isAvailable": available
        })

    add("26-2", "17-Pro-Max")
    add("26-5", "17-Pro-Max")
    add("27-2", "18-Pro-Max", False)
    add("27-2", "17")
    assert select_template(picker, (26, 5), False)[0] == RUNTIME + "26-5"
    assert select_template(picker, (26, 5))[0] == RUNTIME + "26-2"
    assert select_template(picker, (27, 2))[1] == DEVICE + "17"
    add("27-2", "18-Pro-Max")
    assert select_template(picker, (27, 2))[1] == DEVICE + "18-Pro-Max"
    report = dict(result="Passed", failedTests=0, skippedTests=0, passedTests=4, totalTestCount=4)
    assert verify_summary(report, 4) == 4
    for change in [dict(passedTests=0, totalTestCount=0), dict(skippedTests=1), dict(failedTests=1)]:
        try:
            verify_summary({**report, **change}, 1)
        except ValueError:
            continue
        raise AssertionError("Invalid result accepted")
    print("Simulator selection and XCTest report checks passed.")


def get(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=100).strip()


def run(*args, timeout=720):
    subprocess.run(args, cwd=ROOT, check=True, timeout=timeout)


def exercise(suite):
    target, minimum = SUITES[suite]
    sdk = tuple(map(int, get("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version").split(".")[:2]))
    templates = json.loads(get("xcrun", "simctl", "list", "devices", "available", "-j"))
    runtime, kind = select_template(templates, sdk, suite == "store")
    print(get("xcodebuild", "-version"), "•", runtime, "•", kind, "•", target, flush=True)
    label = "Cumulus-" + uuid.uuid4().hex[:12]
    created = get("xcrun", "simctl", "create", label, kind, runtime)
    device = str(uuid.UUID(created)).upper()
    with tempfile.TemporaryDirectory(prefix="cumulus-iphone-") as tmp:
        try:
            run("xcrun", "simctl", "bootstatus", device, "-b", timeout=200)
            result = Path(tmp) / "results.xcresult"
            run("xcodebuild", "-quiet", "-project", "Phone/KonturPhone.xcodeproj",
                "-scheme", "KonturPhone", "-configuration", "Debug",
                "-disableAutomaticPackageResolution", "-skipPackageUpdates",
                "-destination", "platform=iOS Simulator,id=" + device,
                "-jobs", "3", "-parallel-testing-enabled", "NO",
                "-maximum-concurrent-test-simulator-destinations", "1",
                "-derivedDataPath", str(Path(tmp) / "DerivedData"),
                "-resultBundlePath", str(result), "-only-testing:" + target, "test",
                timeout=1100)
            report = json.loads(get("xcrun", "xcresulttool", "get", "test-results", "summary",
                                    "--path", str(result)))
            count = verify_summary(report, minimum)
            print(f"{target} · {count} tests passed, none skipped", flush=True)
        finally:
            # The only removable UUID here is the one created in this run.
            subprocess.run(["xcrun", "simctl", "shutdown", device], check=False, timeout=100)
            run("xcrun", "simctl", "delete", device, timeout=100)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=["check", *SUITES])
    choice = parser.parse_args().suite
    if choice == "check":
        check()
    else:
        exercise(choice)
