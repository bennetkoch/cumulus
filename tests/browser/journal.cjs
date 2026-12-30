// Isolated acceptance test for the exact standalone reader in the release tree.
// Only packaged, fictional inputs. Do not select user files or permit requests.
const { chromium, webkit } = require("playwright");
const check = require("node:assert/strict");
const fs = require("node:fs"), path = require("node:path");
const crypto = require("node:crypto");
const url = require("node:url");
const engine = process.argv[2] || "chromium";
const source = path.resolve(__dirname, "../..");
const reader = path.join(source, "journal", "Cumulus-Reader.html");
check(["chromium", "webkit"].includes(engine));
const fixture = (name) => path.join(source, "journal", name + ".json");
const hash = (p) =>
  crypto.createHash("sha256").update(fs.readFileSync(p)).digest("hex");
const blocked = [], problems = [];
const result = {
  engine,
  scenarios: [],
  reader: hash(reader),
  offlineEmulation: engine === "chromium",
  httpBlocked: true,
  network: 0,
};
async function run() {
  const options = { headless: true };
  if (process.env.CUMULUS_BROWSER_BINARY) {
    options.executablePath = process.env.CUMULUS_BROWSER_BINARY;
  }
  const browser = await ({ webkit, chromium })[engine].launch(options);
  result.build = browser.version();
  try {
    for (
      const [lang, p, expected, credit] of [["en", "rails", 890, 189000], [
        "de",
        "finanze",
        1126,
        468,
      ]]
    ) {
      const f = fixture(p + ".example"),
        sha = hash(f),
        rail = p === "rails",
        start = rail ? 1 : 0;
      const c = await browser.newContext({
        acceptDownloads: true,
        viewport: { width: lang === "de" ? 390 : 1280, height: 860 },
        serviceWorkers: "block",
        locale: lang === "de" ? "de-DE" : "en-US",
      });
      await c.route(/^https?:/, (r) => {
        blocked.push("network");
        return r.abort();
      });
      if (engine === "chromium") await c.setOffline(true);
      const page = await c.newPage();
      page.setDefaultTimeout(20000);
      // Keep the sample months closed even when a test host uses a different date.
      await page.clock.setFixedTime(new Date("2026-12-10T12:00:00Z"));
      page.on("pageerror", (e) => problems.push(e.name));
      page.on("request", (r) => {
        if (/^https?:/.test(r.url())) result.network++;
      });
      const $ = (s) => page.locator(s);
      const choose = async (id, file) => {
        const event = page.waitForEvent("filechooser");
        await $(id).click();
        await (await event).setFiles(file);
      };
      const download = async (id, extension) => {
        const ev = page.waitForEvent("download");
        await $(id).click();
        const dl = await ev;
        check(dl.suggestedFilename().endsWith(extension));
        check(!await dl.failure());
        const bytes = fs.readFileSync(await dl.path());
        await dl.delete();
        check(
          bytes.length > 100 &&
            !/Fictional cafe|Test interest|Illustrative|Test income|counterparty|source_id|entity_id|EXP-[0-9]/i
              .test(bytes.toString()),
        );
        return bytes;
      };
      const fit = async (tag) => {
        for (let w of [320, 390, 768, 1280]) {
          await page.setViewportSize({ width: w, height: 869 });
          const { x, y } = await page.evaluate(() => ({
            x: document.documentElement.scrollWidth,
            y: document.documentElement.clientWidth,
          }));
          check(x <= y + 1, tag + " overflow at " + w + ": " + x + " / " + y);
        }
        await page.setViewportSize({
          width: lang === "de" ? 390 : 1280,
          height: 860,
        });
      };
      await page.goto(url.pathToFileURL(reader).href);
      // WebKit offline emulation also blocks file: and blob:. HTTP(S) stays blocked by the context rule.
      if (lang !== "en") await $("#" + lang).click();
      check.equal(await $("html").getAttribute("lang"), lang);
      check(await $("#download").isHidden());

      await $("#other-files summary").click();
      await choose("#choose-source", f);
      await page.waitForFunction(() =>
        !document.getElementById("intake").hidden ||
        document.getElementById("warning").textContent.length > 0
      );
      if (!(await $("#intake").isVisible())) {
        throw Error(
          "Import: " + String(await $("#warning").textContent()).slice(0, 200) +
            " / " + JSON.stringify(problems),
        );
      }
      check.equal(await $("#source-rows .entry").count(), 5);
      check(await $("#src-view").isDisabled());
      check.equal(await $(".entry bdi").count(), 0);
      await $("#reveal").check();
      check.equal(await $(".entry bdi").count(), 5);
      check(
        (await $(".entry bdi").allTextContents()).includes("Fictional cafe"),
      );
      await $("#reveal").uncheck();
      check.equal(await $(".entry bdi").count(), 0);
      if (rail) check(await $("#row-type-0").isDisabled());
      await $("#row-type-" + start).selectOption("purchase");
      await $("#source-rows .entry").nth(start).locator("select").nth(1)
        .selectOption("coffee");
      const matcher = "#match-" + start;
      await $(matcher + " summary").click();
      const boxes = $(matcher + " input[type=checkbox]");
      check.equal(await boxes.count(), 2);
      await boxes.first().check();
      await $(matcher + " button.primary").click();
      check.equal(
        await $(".entry select[id^=row-type-]").evaluateAll((els) =>
          els.filter((e) => e.value === "purchase").length
        ),
        2,
      );
      await $(matcher + " .repeat-actions button").first().click();
      check.equal(
        await $(".entry select[id^=row-type-]").evaluateAll((els) =>
          els.filter((e) => e.value === "purchase").length
        ),
        1,
      );
      await $(matcher + " summary").click();
      for (let i = 0; i < 2; i++) await boxes.nth(i).check();
      await $(matcher + " button.primary").click();
      if (!rail) await $("#row-type-1").selectOption("transfer");
      await $("#row-type-2").selectOption("income");
      await fit("classification");

      const csv = (await download("#src-csv", ".csv")).toString();
      check.equal(csv.trim().split(/\r?\n/).length, 6);
      check.equal((csv.match(/,coffee,purchase/g) || []).length, 3);
      check(csv.includes(rail ? ",pending" : ",transfer"));
      await $("#src-view").click();
      await $("#results").waitFor();
      check.equal(await $("#month").inputValue(), "2026-11");
      const summary = JSON.parse(await $("#preview").textContent());
      check.equal(summary.purchases_minor, expected);
      check.equal(summary.income_minor, credit);
      check.equal(summary.difference_minor, credit - expected);
      const exported = await download("#src-journal", ".json");
      const parsed = JSON.parse(exported);
      check.equal(parsed.schema, "kontur.journal.v1");
      check.equal(parsed.rows.length, 5);
      check.equal(
        parsed.rows.filter((r) =>
          r.kind === "purchase" && r.category === "coffee"
        ).length,
        3,
      );
      check.equal(
        parsed.rows.filter((r) =>
          rail ? r.status === "pending" : r.kind === "transfer"
        ).length,
        1,
      );
      await $("#forget").click();
      check(await $("#results").isHidden());
      check.equal(await $("#source-rows").textContent(), "");
      await choose("#load", {
        name: "journal.json",
        mimeType: "application/json",
        buffer: exported,
      });
      await $("#results").waitFor();
      check.deepEqual(JSON.parse(await $("#preview").textContent()), summary);
      await $("#export summary").click();
      const totals = JSON.parse(await download("#save", ".json"));
      check.deepEqual(totals, summary);
      await $("#" + (lang === "en" ? "de" : "en")).click();
      check.deepEqual(JSON.parse(await $("#preview").textContent()), summary);
      await $("#month").selectOption("2026-10");
      check.equal(
        JSON.parse(await $("#preview").textContent()).net_spending_minor,
        expected,
      );
      await fit("totals");
      await $("#forget").click();
      check.equal(await $("#preview").textContent(), "");
      check.equal(await $("#value").textContent(), "");
      check.equal(await $("#pick").inputValue(), "");
      await $("#other-files summary").click();
      const data = fs.readFileSync(f);
      await choose(
        "#choose-source",
        [1, 2].map((n) => ({
          name: "copy" + n + ".json",
          mimeType: "application/json",
          buffer: data,
        })),
      );
      await $("#warning").waitFor();
      check((await $("#warning").textContent()).length > 4);
      check(await $("#results").isHidden() && await $("#intake").isHidden());
      check.equal(await $("#source-files").inputValue(), "");
      check.equal(hash(f), sha);
      check.equal(
        await page.evaluate(() => localStorage.length + sessionStorage.length),
        0,
      );
      await c.close();
      result.scenarios.push({
        lang,
        source: p,
        spending_minor: expected,
        income_minor: credit,
        assign_undo: true,
        hidden_labels: true,
        reopen: true,
        duplicates_rejected: true,
        unchanged: true,
      });
    }
  } finally {
    await browser.close();
  }
  check.equal(result.network, 0);
  check.deepEqual(blocked, []);
  check.deepEqual(problems, []);
  console.log(JSON.stringify(result));
}
run().catch((e) => {
  console.error(
    String(e.stack).replaceAll(source, ".").split("\n").slice(0, 7).map((l) =>
      l.slice(0, 150)
    ).join("\n"),
  );
  process.exitCode = 1;
});
