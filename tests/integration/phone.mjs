// Test runner only. Issue the simulator one set of disposable setup details,
// then one code per requested sign-in to the same fictional account. No extra port.
import { execFile } from "node:child_process";
import { randomBytes } from "node:crypto";
import { promisify } from "node:util";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

export async function runPhone({ source, publishable, email, install, closeOnPhone }) {
  assert(
    process.platform === "darwin" &&
      path.basename(process.cwd()).startsWith("cumulus-lab-"),
  );
  assert(/^test-[a-f0-9-]{36}@example\.com$/.test(email));
  const recovery = fs.readFileSync("private/reopen.key", "utf8");
  assert(/^CMK1-[a-zA-Z0-9_-]{43}$/.test(recovery));
  const ticket = randomBytes(32).toString("hex");
  const file = "private/testmail.txt";
  assert.equal(typeof closeOnPhone, "boolean");
  let before = fs.statSync(file).mtimeMs;
  let sent = false, picked = false, renewed = false;
  install((req, res) => {
    res.setHeader("Cache-Control", "no-store");
    res.setHeader("Content-Type", "application/json");
    res.statusCode = 404;
    if (
      req.method !== "GET" || req.headers.host !== "127.0.0.1:56286" ||
      req.headers.origin || req.headers["x-cumulus-test"] !== ticket
    ) return res.end("{}");
    if (!sent && req.url === "/_phone/setup") {
      sent = true;
      res.statusCode = 200;
      return res.end(JSON.stringify({ address: email, publishable, recovery, closeOnPhone }));
    }
    const first = sent && !picked && req.url === "/_phone/code";
    const next = closeOnPhone && picked && !renewed && req.url === "/_phone/renew";
    if (first || next) {
      const current = fs.statSync(file).mtimeMs;
      if (current > before) {
        const [to, line] = fs.readFileSync(file, "utf8").split("\n");
        const code = line?.match(/^Code ([0-9]{6,10})$/)?.[1];
        if (to === email && code) {
          before = current;
          if (first) picked = true;
          else renewed = true;
          res.statusCode = 200;
          return res.end(JSON.stringify({ code }));
        }
      }
      res.statusCode = 202;
    }
    return res.end("{}");
  });
  try {
    const { stdout } = await promisify(execFile)("/usr/bin/python3", [
      "scripts/test-iphone.py",
      "sync",
    ], {
      cwd: path.join(source, "app"),
      env: {
        PATH: process.env.PATH,
        HOME: process.env.HOME,
        USER: process.env.USER,
        TMPDIR: process.env.TMPDIR,
        ...(process.env.DEVELOPER_DIR
          ? { DEVELOPER_DIR: process.env.DEVELOPER_DIR }
          : {}),
        TEST_RUNNER_CUMULUS_PHONE_TICKET: ticket,
      },
      maxBuffer: 12 * 1024 ** 2,
      timeout: 2400000,
    });
    assert(picked && stdout.includes("1 tests passed, none skipped"));
    assert.equal(renewed, closeOnPhone);
    if (closeOnPhone) {
      assert(stdout.includes("PhoneLab stage erased"));
      console.log("PASS iPhone reauthentication, cancel, account deletion and clean relaunch");
    }
    console.log(
      "PASS simulator used the sign-in, key, month, entry, sync and lock UI",
    );
  } catch (error) {
    const output = String(error.stdout) + String(error.stderr);
    const locations = output.match(
      /(?:\w+\.swift:\d+|PhoneLab stage [a-z]+|PhoneLab field \d+ -?\d+ \d+)/g,
    );
    // Report failure classes, never raw XCTest lines (they can include input).
    const issues = output.match(
      /keyboard focus|not hittable|Failed to tap|Failed to type|Lost connection|timed out|Missing field|Field covered|Disabled control|overlapping elements/gi,
    );
    console.error(
      "iPhone suite stopped",
      { sent, picked, renewed, issues: issues?.slice(-4) },
      locations?.slice(-8) ?? error.code,
    );
    throw new Error("Device verification failed");
  } finally {
    install(undefined);
  }
}
