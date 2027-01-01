#!/usr/bin/env python3
"""Run Xcode-local StoreKit and UI tests on a disposable iPhone simulator.

The selector uses only available iPhone simulator templates and never boots,
resets, or deletes any existing device. This is not an Apple Sandbox test.
"""
import argparse
import json
import os
import platform
import plistlib
from pathlib import Path
import re
import subprocess
import tempfile
import uuid

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-"
DEVICE = "com.apple.CoreSimulator.SimDeviceType.iPhone-"
SUITES = {"store": ("CumulusStoreTests", 2), "ui": ("CumulusUITests", 6),
          "sync": ("CumulusUITests/PhoneSync", 1)}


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
    minimum = SUITES["ui"][1]
    report = dict(result="Passed", failedTests=0, skippedTests=0, passedTests=minimum, totalTestCount=minimum)
    assert verify_summary(report, minimum) == minimum
    for change in [dict(passedTests=0, totalTestCount=0), dict(skippedTests=1), dict(failedTests=1)]:
        try:
            verify_summary({**report, **change}, 1)
        except ValueError:
            continue
        raise AssertionError("Invalid result accepted")
    ax = "failed to initialize for UI testing. Timed out waiting for AX loaded notification"
    assert runtime_not_ready(ax)
    for prefix in ["Test Case 'example' started.", "Test Suite 'UI'", "PhoneLab stage fixture", "Executed 1 test"]:
        assert not runtime_not_ready(prefix + ax)
    assert not runtime_not_ready("Timed out waiting for element")
    case = "-[CumulusUITests.NativeFlows testInitial]"
    other = "-[CumulusUITests.NativeFlows testRest]"
    timeout = (
        f"Test Case '{case}' started.\n"
        f"NativeFlows.swift:17: error: {case} : Failed to launch <XCUIApplicationImpl: "
        "0x0 com.bennetkoch.cumulus> via Xcode: Timed out while launching application via Xcode.\n"
        f"Test Case '{case}' failed (71.0 seconds).\n"
        f"Test Case '{other}' started.\nTest Case '{other}' passed (12.0 seconds).\n"
    )
    assert cold_launch_only(timeout, minimum=2)
    assert not cold_launch_only(timeout, minimum=3)
    assert not cold_launch_only(timeout.replace("failed (71.0", "passed (71.0"), minimum=2)
    assert not cold_launch_only(timeout.replace("passed (12.0", "failed (12.0"), minimum=2)
    assert not cold_launch_only(timeout + "Test.swift:1: error: XCTAssertTrue failed", minimum=2)
    assert not cold_launch_only(timeout.replace("Failed to launch", "Failed to tap"), minimum=2)
    assert not cold_launch_only(timeout.replace("com.bennetkoch.cumulus", "another.bundle"), minimum=2)
    assert not cold_launch_only("Timed out waiting for element", minimum=2)
    print("Simulator selection and XCTest report checks passed.")


def get(*args, timeout=100):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=timeout).strip()


def run(*args, timeout=720):
    subprocess.run(args, cwd=ROOT, check=True, timeout=timeout)


def build_tests(derived, target, phone_lab):
    """Compile the package, host and XCTest targets for one Simulator architecture.

    Some runners expose arm64 and Rosetta for the same device UUID. Build
    once against the generic simulator, without coupling SwiftPM to a booted
    device. Select a fresh runtime only when executing the generated plan.
    """
    cpu = platform.machine()
    if cpu not in ("arm64", "x86_64"):
        raise SystemExit("Use an Intel or Apple silicon Mac with Xcode installed.")
    flags = ["SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG CUMULUS_PHONE_LAB"] if phone_lab else []
    run("xcodebuild", "-quiet", "-project", "Phone/KonturPhone.xcodeproj",
        "-scheme", "KonturPhone", "-configuration", "Debug",
        "-disableAutomaticPackageResolution", "-skipPackageUpdates",
        "-destination", "generic/platform=iOS Simulator",
        "-jobs", "2", "ARCHS=" + cpu, "ONLY_ACTIVE_ARCH=YES",
        "-parallel-testing-enabled", "NO", "-derivedDataPath", str(derived),
        *flags, "-only-testing:" + target, "build-for-testing", timeout=1100)


def runtime_not_ready(output):
    """Retry only a failed AX bootstrap. A started test always counts."""
    return ("failed to initialize for ui testing" in output.lower()
            and "timed out waiting for ax loaded" in output.lower()
            and not re.search(r"Test (?:Case|Suite) |PhoneLab stage |Executed \d+ tests?", output))


def cold_launch_only(output, minimum):
    """Recognize a cold Xcode launch timeout before the very first screen.

    All remaining tests must have finished successfully. Do not retry
    assertion failures, a crash or a missing test. The complete UI plan
    must pass on the same freshly provisioned device on the second run.
    """
    starts = re.findall(r"^Test Case '([^']+)' started\.", output, re.M)
    passed = re.findall(r"^Test Case '([^']+)' passed \(", output, re.M)
    failed = re.findall(r"^Test Case '([^']+)' failed \(", output, re.M)
    errors = [line for line in output.splitlines() if ": error:" in line]
    if (len(starts) < max(minimum, 2) or len(set(starts)) != len(starts)
            or failed != starts[:1] or passed != starts[1:] or len(errors) != 1):
        return False
    return (starts[0].startswith("-[CumulusUITests.NativeFlows ")
            and (": error: " + starts[0] + " : Failed to launch <XCUIApplicationImpl:") in errors[0]
            and " com.bennetkoch.cumulus" in errors[0]
            and errors[0].endswith("via Xcode: Timed out while launching application via Xcode."))


def warm_up(derived, device):
    # The first UIKit launch can substantially outlast bootstatus on a
    # freshly created device. Bring up the sample first, without a test ticket.
    app = derived / "Build/Products/Debug-iphonesimulator/KonturPhone.app"
    identifier = "com.bennetkoch.cumulus"
    if plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"] != identifier:
        raise SystemExit("Unexpected test host.")
    run("xcrun", "simctl", "install", device, str(app), timeout=420)
    launch = dict(os.environ, SIMCTL_CHILD_CUMULUS_UI_FIXTURE=str(uuid.uuid4()),
                  SIMCTL_CHILD_CUMULUS_CAPTURE="sync", SIMCTL_CHILD_KONTUR_PREVIEW_LANGUAGE="en")
    subprocess.run(["xcrun", "simctl", "launch", device, identifier],
                   cwd=ROOT, env=launch, timeout=360, check=True, stdout=subprocess.DEVNULL)
    run("xcrun", "simctl", "ui", device, "appearance", "light", timeout=90)
    # Wait for the first render pipeline on a new guest before the first
    # XCTest launch. This file only contains the disposable sample.
    run("xcrun", "simctl", "io", device, "screenshot", str(derived / "ready.png"), timeout=90)
    run("xcrun", "simctl", "terminate", device, identifier, timeout=90)


def test_plan(derived, device, target, result, ticket):
    products = derived / "Build" / "Products"
    plans = list(products.glob("KonturPhone_iphonesimulator*.xctestrun"))
    if len(plans) != 1:
        raise SystemExit("Expected one fresh iPhone test plan.")

    def execute(plan):
        args = ["xcodebuild", "-xctestrun", str(plan),
                "-destination", "platform=iOS Simulator,id=" + device,
                "-parallel-testing-enabled", "NO", "-maximum-concurrent-test-simulator-destinations", "1",
                "-resultBundlePath", str(result), "-only-testing:" + target, "test-without-building"]
        for attempt in range(2):
            proc = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  encoding="utf-8", errors="replace", timeout=900)
            if ticket:
                # A local recovery key may be present in UI input traces.
                # Print only event names, error classes and source locations.
                print("\n".join(re.findall(
                    r"PhoneLab stage [a-z]+|PhoneLab field \d+ -?\d+ \d+|\w+\.swift:\d+|"
                    r"keyboard focus|not hittable|Failed to tap|Failed to type|Lost connection|"
                    r"timed out|Missing field|Field covered|Disabled control|overlapping elements",
                    proc.stdout, re.IGNORECASE)), flush=True)
            else:
                print(proc.stdout, flush=True)
            if not proc.returncode:
                return
            cold = target == "CumulusUITests" and cold_launch_only(proc.stdout, SUITES["ui"][1])
            boot = target.startswith("CumulusUITests") and runtime_not_ready(proc.stdout)
            if attempt or not (cold or boot):
                proc.check_returncode()
            reason = "First Xcode launch timed out." if cold else "Accessibility never initialized."
            print(reason + " Retrying the full plan once on the same simulator.", flush=True)
            if result.exists():
                result.rename(result.with_name("startup.xcresult"))

    if not ticket:
        return execute(plans[0])

    # The temporary capability belongs only to the loopback XCTest runner.
    original = plistlib.loads(plans[0].read_bytes())
    bundle = original["CumulusUITests"]
    if not bundle["IsUITestBundle"] or bundle["BlueprintName"] != "CumulusUITests":
        raise SystemExit("Unexpected test bundle.")
    bundle["EnvironmentVariables"]["CUMULUS_PHONE_TICKET"] = ticket
    with tempfile.NamedTemporaryFile(suffix=".xctestrun", dir=products) as plan:
        plistlib.dump(original, plan)
        plan.flush()
        execute(plan.name)


def exercise(suite):
    target, minimum = SUITES[suite]
    ticket = None
    if suite == "sync":
        if not re.fullmatch(r"[a-f0-9]{64}", os.environ.get("TEST_RUNNER_CUMULUS_PHONE_TICKET", "")):
            raise SystemExit("For the opt-in sync test use npm run test:phone.")
        ticket = os.environ.pop("TEST_RUNNER_CUMULUS_PHONE_TICKET")
    sdk = tuple(map(int, get("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version").split(".")[:2]))
    templates = json.loads(get("xcrun", "simctl", "list", "devices", "available", "-j", timeout=300))
    runtime, kind = select_template(templates, sdk, suite == "store")
    print(get("xcodebuild", "-version"), "•", runtime, "•", kind, "•", target, flush=True)
    with tempfile.TemporaryDirectory(prefix="cumulus-iphone-") as tmp:
        derived = Path(tmp) / "DerivedData"
        build_tests(derived, target, ticket is not None)
        label = "Cumulus-" + uuid.uuid4().hex[:12]
        created = get("xcrun", "simctl", "create", label, kind, runtime)
        device = str(uuid.UUID(created)).upper()
        try:
            run("xcrun", "simctl", "bootstatus", device, "-b", timeout=420)
            if target.startswith("CumulusUITests"):
                warm_up(derived, device)
            result = Path(tmp) / "results.xcresult"
            test_plan(derived, device, target, result, ticket)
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
