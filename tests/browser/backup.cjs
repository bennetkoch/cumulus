// Real standalone file. Never pass an actual backup to this test.
// Download bytes are compared in memory. All inputs are generated here.
const { chromium, webkit } = require("playwright");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const { createHash } = require("node:crypto");
const { execFileSync } = require("node:child_process");

const [engine, html] = process.argv.slice(2);
assert(["chromium", "webkit"].includes(engine) && html?.endsWith(".html"));
const output = process.env.CUMULUS_TEST_CAPTURES;
const axe = process.env.CUMULUS_AXE === "1" && engine === "chromium";
const check = path.resolve(__dirname, "../../recovery/build.mjs");
// Refuse to fill even a dummy key into an unknown file.
execFileSync(process.execPath, [check, "--check", html]);
const data = fs.readFileSync(html);
const report = {
  engine, html_sha256: createHash("sha256").update(data).digest("hex"),
  browser: null, downloads: 0, layouts: 0, requests: 0,
  localOnly: true, axeChecks: 0, rejected: [], errors: [], timings: [],
};

async function run() {
  const { parseJournal } = await import("../../journal/journal.mjs");
  const { synthetic, syntheticRescue, workspace } = await import("../fixtures/backup.mjs");
  const browser = await ({ chromium, webkit })[engine].launch({
    headless: true, executablePath: process.env.CUMULUS_BROWSER_BINARY || undefined,
  });
  report.browser = browser.version();
  try {
    for (const lang of ["en", "de"]) {
      const viewport = lang === "en" ? { width: 1280, height: 860 } : { width: 390, height: 844 };
      const context = await browser.newContext({
        viewport, acceptDownloads: true, reducedMotion: "reduce", serviceWorkers: "block",
        locale: lang === "en" ? "en-US" : "de-DE",
      });
      const page = await context.newPage();
      const $ = (s) => page.locator(s);
      const state = (v) => $("body[data-view=" + v + "]").waitFor();
      page.setDefaultTimeout(10000);
      page.on("pageerror", (e) => report.errors.push(e.name));
      // A file: page never needs the network. Even the test's only
      // simulated HTTPS navigation is answered from this exact buffer.
      const mock = "https://local-test.invalid/backup";
      await context.route(/^https?:/, async (route) => {
        if (route.request().url() === mock && route.request().isNavigationRequest()) {
          return route.fulfill({ contentType: "text/html", body: data });
        }
        report.requests++;
        return route.abort();
      });
      let downloads = 0;
      page.on("download", () => { downloads++; });
      const layout = async (stage) => {
        for (const [width, height] of [[320, 568], [390, 844], [844, 390], [768, 1024], [1440, 900]]) {
          await page.setViewportSize({ width, height });
          assert(await page.evaluate(async () => {
            await document.fonts.ready;
            return document.documentElement.scrollWidth <= innerWidth + 1 &&
              [...document.querySelectorAll("button, input, select, summary, dd")].every((el) => {
                if (!el.getClientRects().length) return true;
                const r = el.getBoundingClientRect();
                return r.left >= -1 && r.right <= innerWidth + 1 &&
                  (el.localName !== "dd" || el.scrollWidth <= el.clientWidth + 1);
              });
          }), stage + " overflow at " + width);
          report.layouts++;
        }
        await page.setViewportSize(viewport);
        if (axe) {
          if (!await page.evaluate(() => !!window.axe)) {
            await page.evaluate(fs.readFileSync(require.resolve("axe-core/axe.min.js"), "utf8"));
          }
          const violations = await page.evaluate(async () => {
            const result = await window.axe.run(document, { runOnly: { type: "tag", values:
              ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } });
            return result.violations.map((v) => [v.id, v.nodes.slice(0, 3).map((n) => n.target)]);
          });
          if (violations.length) report.errors.push([stage, violations]);
          report.axeChecks++;
        }
        if (output) {
          const file = path.join(output, [engine, lang, stage].join("-") + ".png");
          assert(!fs.existsSync(file));
          await page.screenshot({ path: file, fullPage: true, caret: "initial" });
        }
      };
      const fake = synthetic(workspace(2, 4));
      const choose = async (bytes, extension = "cumulus") => {
        const f = page.waitForEvent("filechooser");
        await $("#choose").click();
        await (await f).setFiles({
          name: "Synthetic only." + extension, mimeType: "application/octet-stream", buffer: bytes,
        });
      };
      const open = async (key) => {
        await $("#key").fill(key);
        await $("#key").press("Enter");
      };
      if (engine === "chromium") await context.setOffline(true);
      await page.goto(pathToFileURL(path.resolve(html)).href);
      await state("choose");
      report.timings.push(await page.evaluate(async () => {
        await document.fonts.ready;
        return Math.round(performance.now());
      }));
      assert.equal(await $("html").getAttribute("lang"), "en");
      // Voice control needs the visible language code in the accessible name.
      for (const [code, name] of [["EN", "English"], ["DE", "Deutsch"]]) {
        const button = page.getByRole("button", { name: code + " · " + name, exact: true });
        assert.equal(await button.innerText(), code);
      }
      await $("[data-lang=" + lang + "]").click();
      assert.equal(await $("html").getAttribute("lang"), lang);
      assert.equal(await $("[data-lang=" + lang + "]").getAttribute("aria-pressed"), "true");
      await layout("start");
      for (const el of await $("summary").all()) {
        await el.focus();
        await el.press("Enter");
        assert(await el.evaluate((s) => s.parentElement.open));
        await el.press("Enter");
      }
      await choose(Buffer.alloc(56));
      await $("#message:not(:empty)").waitFor();
      assert(await $("#key").isDisabled());
      assert.equal(await $("#source").inputValue(), "");
      report.rejected.push("wrong file");
      await choose(fake.bytes);
      await state("unlock");
      assert(await $("#key").evaluate((el) => el === document.activeElement));
      await layout("key");
      await open("CMK1-short");
      await $("#key[aria-invalid=true]").waitFor();
      report.rejected.push("incomplete key");
      assert.equal(await $("#key").inputValue(), "");
      await open(synthetic().code);
      await $("#key[aria-invalid=true]").waitFor();
      assert.equal(await $("#key").inputValue(), "");
      assert(await $("#save").isDisabled());
      report.rejected.push("different key");
      await layout("mismatch");
      await open(fake.code);
      await state("ready");
      assert.equal(await $("#accounts").textContent(), "2");
      assert.equal(await $("#entries").textContent(), "8");
      assert.equal(await $("#key").inputValue(), "");
      assert.equal(await $("#source").inputValue(), "");
      assert(await $("#save").isDisabled());
      assert(!await page.evaluate(() => /Example <tag>|Fictional|Rücklage|Synthetic only/.test(document.body.innerText)));
      assert(!await page.evaluate((s) => document.documentElement.outerHTML.includes(s), fake.code));
      await layout("ready");
      assert(await $("#consent").isDisabled());
      assert(!await $("#one").isChecked() && !await $("#full").isChecked());
      await $("#full").check();
      await $("#consent").check();
      assert(await $("#save").isEnabled());
      await $("#one").check();
      assert(!await $("#consent").isChecked() && await $("#save").isDisabled());
      assert.equal(await $("#account").inputValue(), "");
      assert(!/Fictional/.test(await $("#account").textContent()));
      await $("#account").selectOption("0");
      await $("#consent").check();
      await $("#reset").click();
      await state("choose");
      assert.equal(downloads, 0);
      assert.equal(await $("#entries").textContent(), "");
      assert(!await $("#consent").isChecked());
      // A simulated hidden tab must close the decrypted preview.
      await choose(fake.bytes);
      await state("unlock");
      await open(fake.code);
      await state("ready");
      await page.evaluate(() => {
        Object.defineProperty(document, "hidden", { configurable: true, value: true });
        document.dispatchEvent(new Event("visibilitychange"));
        delete document.hidden;
      });
      await state("choose");
      assert.equal(await $("#accounts").textContent(), "");
      assert(await $("#save").isDisabled());
      // Drop via File and DataTransfer, then enable the one explicit save.
      await page.evaluate((input) => {
        const transfer = new DataTransfer();
        transfer.items.add(new File([Uint8Array.from(input)], "Test.cumulus"));
        window.dispatchEvent(new DragEvent("drop", { dataTransfer: transfer, cancelable: true }));
      }, [...fake.bytes]);
      await state("unlock");
      await $("#key").fill(fake.code);
      await $("#unlock").click();
      await state("ready");
      await $("#full").check();
      await layout("full");
      await $("#consent").check();
      await $("#consent").uncheck();
      assert(await $("#save").isDisabled());
      assert.equal(downloads, 0);
      await $("#consent").check();
      const event = page.waitForEvent("download");
      await $("#save").click();
      const dl = await event;
      assert.equal(dl.suggestedFilename(), "Cumulus.json");
      assert(!await dl.failure());
      assert(fs.readFileSync(await dl.path()).equals(fake.payload), "Export bytes differ");
      await dl.delete();
      report.downloads++;
      await state("saved");
      assert.equal(downloads, 1);
      assert.equal(await $("#entries").textContent(), "");
      await layout("saved");
      assert(!await $("#consent").isChecked());
      if (lang === "de") {
        // A wide count must fit with increased contrast at the narrowest size.
        // This is a new, independent backup. Never reuse the previous key.
        const limit = synthetic(workspace(24, 500));
        if (engine === "chromium") await page.emulateMedia({ contrast: "more" });
        await choose(limit.bytes);
        await state("unlock");
        await open(limit.code);
        await state("ready");
        assert.equal(await $("#entries").textContent(), "12000");
        assert.equal(await $("#accounts").textContent(), "24");
        assert(await $("#save").isDisabled());
        if (engine === "chromium") {
          assert(await $("#entries").evaluate((el) => !getComputedStyle(el).fontFamily.includes("Figures")));
        }
        await layout("limit");
        await $("#reset").click();
        assert.equal(downloads, 1);
      }
      // A server rescue is a separate, historical file. Its origin and
      // account IDs are never shown. The output is unmodified clear JSON.
      const copy = syntheticRescue(workspace(1, 3));
      await choose(Buffer.alloc(1024, "CMSNAP01"), "rescue");
      await $("#message:not(:empty)").waitFor();
      assert(await $("#key").isDisabled());
      assert.equal(await $("#source").inputValue(), "");
      report.rejected.push("full host snapshot");
      await choose(copy.bytes, "rescue");
      await state("unlock");
      for (const locale of ["de", "en", lang]) {
        await $("[data-lang=" + locale + "]").click();
        assert.equal(await $("label[for=key]").innerText(),
          locale === "en" ? "Sync recovery key" : "Wiederherstellungsschlüssel");
        assert.match(await $("#lead").innerText(), locale === "en" ? /host/ : /Anbieter/);
      }
      const privacy = async () => {
        assert(!await page.evaluate((secrets) => secrets.some((s) =>
          document.documentElement.outerHTML.includes(s)),
        [copy.code, ...copy.context.filter((_, n) => [1, 2, 3, 5].includes(n)),
          "Synthetic only.", "Example <tag>", "Rücklage", "Fictional 1"]));
      };
      await privacy();
      await layout("server");
      await open(fake.code);
      await $("#key[aria-invalid=true]").waitFor();
      assert.equal(await $("#key").inputValue(), "");
      assert(await $("#save").isDisabled());
      report.rejected.push("personal key with server copy");
      await open(copy.code);
      await state("ready");
      assert.match(await $("#lead").innerText(), lang === "en" ? /older/ : /älter/);
      assert.equal(await $("#accounts").textContent(), "1");
      assert.equal(await $("#entries").textContent(), "3");
      assert.equal(await $("#source").inputValue(), "");
      assert.equal(await $("#key").inputValue(), "");
      assert(!await $("#consent").isChecked() && await $("#save").isDisabled());
      await privacy();
      await layout("historical");
      assert.equal(downloads, 1);
      await $("#full").check();
      await $("#consent").check();
      const rescueDownload = page.waitForEvent("download");
      await $("#save").click();
      const out = await rescueDownload;
      assert.equal(out.suggestedFilename(), "Cumulus.json");
      assert(!await out.failure());
      assert(fs.readFileSync(await out.path()).equals(copy.payload), "Rescue bytes differ");
      await out.delete();
      report.downloads++;
      await state("saved");
      assert.equal(downloads, 2);
      await choose(fake.bytes);
      await state("unlock");
      assert.equal(await $("label[for=key]").innerText(), lang === "en" ? "Backup key" : "Backup-Schlüssel");
      await $("#reset").click();
      await state("choose");
      // Journal export is a new, explicit decision. Opening a backup or
      // changing the selected account must never authorize a download.
      const doc = workspace(3, 5);
      const accounts = doc.notebook.portfolio.accounts;
      accounts[0].label = "Fictional <span> 1";
      accounts[1].book.rows[2].amount = -3525;
      accounts[1].label = "Fictional unshared";
      accounts[2].book.rows = [];
      const record = lang === "en" ? synthetic(doc) : syntheticRescue(doc);
      await choose(record.bytes);
      await state("unlock");
      await open(record.code);
      await state("ready");
      assert(await $("#save").isDisabled());
      await $("#one").focus();
      await $("#one").press("Space");
      assert(await $("#one").isChecked());
      assert(await $("#consent").isDisabled());
      assert.equal(await $("#account option").count(), 3);
      assert(!await page.evaluate(() => document.body.textContent.includes("Fictional")));
      await $("#reveal").click();
      assert(/Fictional <span> 1/.test(await $("#account").textContent()));
      assert.equal(await $("#account span").count(), 0);
      await $("#account").selectOption("0");
      await $("#consent").check();
      await $("#reveal").click();
      assert.equal(await $("#account").inputValue(), "0");
      assert(!await $("#consent").isChecked());
      assert(!await page.evaluate(() => document.body.textContent.includes("Fictional")));
      await $("#consent").check();
      await $("#account").selectOption("1");
      assert(await $("#save").isDisabled() && !await $("#consent").isChecked());
      assert.equal(downloads, 2);
      await layout("journal");
      await $("#consent").check();
      assert(await $("#save").isEnabled());
      const accountDownload = page.waitForEvent("download");
      await $("#save").click();
      const journal = await accountDownload;
      assert.equal(journal.suggestedFilename(), "Cumulus-Journal.json");
      assert(!await journal.failure());
      const bytes = fs.readFileSync(await journal.path());
      const payload = parseJournal(bytes);
      assert.equal(payload.rows.length, 5);
      assert.equal(payload.rows[2].amount_minor, -3525);
      assert(payload.rows.every((r) => r.currency === "USD" && r.account === "account_1"));
      for (const name of ["Fictional", "Example", "<tag>", "Rücklage", "EUR", accounts[1].id]) {
        assert(!bytes.includes(name));
      }
      bytes.fill(0);
      await journal.delete();
      report.downloads++;
      await state("saved");
      assert.match(await $("#lead").textContent(), /Cumulus-Journal.json/);
      assert.equal(await $("#account option").count(), 0);
      assert.equal(downloads, 3);

      const tricky = workspace(1, 2);
      tricky.notebook.portfolio.accounts[0].groups.test = "other";
      tricky.notebook.portfolio.accounts[0].book.rows[0].merchant = "例示";
      const other = synthetic(tricky);
      await choose(other.bytes);
      await state("unlock");
      await open(other.code);
      await state("ready");
      await $("#one").check();
      await $("#account").selectOption("0");
      await $("#consent").check();
      await $("#save").click();
      await $("#message:not(:empty)").waitFor();
      assert(await $("#save").isDisabled() && !await $("#consent").isChecked());
      assert.equal(downloads, 3);
      await $("#reveal").click();
      await page.evaluate(() => {
        Object.defineProperty(document, "hidden", { configurable: true, value: true });
        document.dispatchEvent(new Event("visibilitychange"));
        delete document.hidden;
      });
      await state("choose");
      assert(!await page.evaluate(() => document.body.textContent.includes("Fictional")));
      assert.equal(await $("#account option").count(), 0);
      report.rejected.push("unsupported active rule");
      assert.equal(await page.evaluate(() => localStorage.length + sessionStorage.length), 0);
      await page.goto(mock);
      await state("unavailable");
      assert(await $("#key").isDisabled() && await $("#source").isDisabled());
      assert(await $("#choose").isHidden());
      assert(await page.evaluate(() => document.querySelectorAll("form").length === 0));
      await context.close();
    }
  } finally { await browser.close(); }
  assert.equal(report.requests, 0);
  assert.deepEqual(report.errors, []);
  console.log(JSON.stringify(report));
}

run().catch((e) => {
  // Avoid printing any file content, key, browser input or Playwright trace.
  console.error(JSON.stringify({
    engine, problem: e.name, lines: e.stack?.match(/backup[.]cjs:\d+:\d+/g),
    errors: report.errors, layouts: report.layouts, downloads: report.downloads,
  }));
  process.exitCode = 1;
});
