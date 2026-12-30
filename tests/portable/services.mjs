// Called only by the optional Linux harness, after local.mjs has created
// its own database, Auth service, SMTP sink and REST API on loopback.
import { execFile } from "node:child_process";
import assert from "node:assert/strict";
import { realpathSync, statSync } from "node:fs";
import { basename, dirname, join, sep } from "node:path";
import { promisify } from "node:util";

function executable(folder, origin) {
  assert.equal(process.platform, "linux");
  assert.equal(origin, "http://127.0.0.1:56286");
  const root = dirname(realpathSync(folder));
  assert.equal(basename(folder), "app");
  assert.match(basename(root), /^cumulus-swift-[a-zA-Z0-9_-]+$/);
  for (const dir of [root, folder]) {
    const stat = statSync(dir);
    assert(stat.isDirectory() && stat.uid === process.getuid() && !(stat.mode & 0o077));
  }
  const exe = realpathSync(join(folder, ".build/debug/CumulusChecksPackageTests.xctest"));
  assert(exe.startsWith(join(folder, ".build") + sep) && statSync(exe).isFile());
  return exe;
}

export async function testSwift(folder, origin, publishable, mail) {
  const exe = executable(folder, origin);
  const { stdout } = await promisify(execFile)(exe, [], {
    cwd: folder,
    env: {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      TMPDIR: process.env.TMPDIR,
      NO_PROXY: "127.0.0.1,localhost",
      no_proxy: "127.0.0.1,localhost",
      CUMULUS_LAB_ORIGIN: origin,
      CUMULUS_LAB_PUBLIC: publishable,
      CUMULUS_LAB_MAIL: mail,
      CUMULUS_INTEROP: "1",
      KONTUR_SQL_TEST: "1",
      SWIFT_BACKTRACE: "enable=no",
    },
    timeout: 180000,
    maxBuffer: 4 * 1024 ** 2,
  }).catch((failure) => {
    // No HTTP responses, session data or environment dumps in test output.
    const locations = String(failure.stdout ?? "").match(/\b[A-Za-z]+Tests\.swift:\d+/g);
    throw Error("Swift lab failed at " + (locations?.slice(0, 6).join(", ") || "process startup"));
  });
  const lines = stdout.split("\n");
  for (const name of [
    "testFileIsSealedExclusiveAndRestartable",
    "testOfflineManualAndImportGuards",
    "testEndToEndTwoClientsAndDivergence",
    "testOwnerCopyIsLocalAndRejectsAnOutdatedConfirmation",
    "testTwoDeviceLoopback",
    "testReadFallbackIsRestrictedToOldManagedGateways",
    "testLocalPostgresEncryptedRoundTrip",
    "testReviewedProviderFilesThroughSwiftAndOfflineReader",
    "testServerRescueAuthenticatesOriginalContext",
    "testNativeLinksKeepTheSelectedLanguageAndDoNotIncludeUserData",
  ]) {
    assert(lines.some((line) => line.includes(name) && line.includes("passed")), name);
  }
  const count = lines.filter((line) => /^Test Case .* passed \(/.test(line)).length;
  const deferred = lines.filter((line) => /^Test Case .* skipped \(/.test(line));
  assert(count >= 111 && deferred.length === 1 && deferred[0].includes("testPortableWorkspace"));
  assert(stdout.includes("Executed " + (count + 1) + " tests, with 1 test skipped and 0 failures"));
  console.log("PASS", count, "Swift tests on Linux including device conflict and owner copy, one move deferred");
}

// The same XCTest method and fixture handoff that the Mac runs. The CLI
// supplies no executable, email, host, user login, key file or data file.
export async function testMove(folder, origin, publishable, mail, address, phase) {
  const exe = executable(folder, origin);
  assert(["origin", "free", "active", "revoked", "return"].includes(phase));
  assert(/^test-[a-f0-9-]{36}@example\.com$/.test(address));
  assert.equal(basename(mail), "testmail.txt");
  assert.equal(basename(dirname(mail)), "private");
  assert.match(basename(dirname(dirname(mail))), /^cumulus-lab-[a-zA-Z0-9_-]+$/);
  const target = "KonturCoreTests.CumulusMoveTests/testPortableWorkspace";
  const { stdout } = await promisify(execFile)(exe, [target], {
    cwd: folder,
    env: {
      PATH: process.env.PATH,
      HOME: process.env.HOME,
      TMPDIR: process.env.TMPDIR,
      NO_PROXY: "127.0.0.1,localhost",
      no_proxy: "127.0.0.1,localhost",
      CUMULUS_LAB_ORIGIN: origin,
      CUMULUS_LAB_PUBLIC: publishable,
      CUMULUS_LAB_MAIL: mail,
      CUMULUS_MOVE_PHASE: phase,
      CUMULUS_MOVE_ADDRESS: address,
      SWIFT_BACKTRACE: "enable=no",
    },
    timeout: 90000,
    maxBuffer: 1024 * 1024,
  }).catch((failure) => {
    const locations = String(failure.stdout ?? "").match(/\b[A-Za-z]+Tests\.swift:\d+/g);
    throw Error("Swift transfer failed " + phase + " at " + (locations?.slice(-5).join(", ") || "startup"));
  });
  assert(/^Test Case 'CumulusMoveTests.testPortableWorkspace' passed \(/m.test(stdout));
  assert(/Executed 1 test, with 0 failures/.test(stdout) && !stdout.includes(" skipped"));
  console.log("PASS portable device phase", phase);
}
