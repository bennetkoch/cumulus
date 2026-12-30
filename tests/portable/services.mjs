// Called only by the optional Linux harness, after local.mjs has created
// its own database, Auth service, SMTP sink and REST API on loopback.
import { execFile } from "node:child_process";
import assert from "node:assert/strict";
import { realpathSync, statSync } from "node:fs";
import { basename, dirname, join, sep } from "node:path";
import { promisify } from "node:util";

export async function testSwift(folder, origin, publishable, mail) {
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
  assert(count >= 107 && !stdout.includes(" skipped"));
  assert(stdout.includes("Executed " + count + " tests, with 0 failures"));
  console.log("PASS", count, "Swift tests on Linux including Auth and REST, zero skipped");
}
