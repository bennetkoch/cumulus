// The guide never runs SQL. Tests use isolated browser profiles and an in-memory
// clipboard. Run from the repository root. Supply Playwright in a test tool dir.
const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { chromium, webkit } = require("playwright");

const root = path.resolve(__dirname, "../..");
const local = (file) => readFileSync(path.join(root, file));
const files = [
  "setup/check.sql",
  "setup/install.sql",
  "setup/index.html",
  "de/setup/index.html",
  "setup/guide.js",
  "setup/guide.css",
  "style.css",
  "assets/inter.woff2",
  "assets/mark.svg",
  "assets/favicon.png",
  "assets/horizon.webp",
];
const types = {
  ".sql": "text/plain",
  ".js": "text/javascript",
  ".html": "text/html",
  ".woff2": "font/woff2",
  ".css": "text/css",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".webp": "image/webp",
};
const engine = process.argv[2] || "chromium";
const secureBase = process.argv[3];
assert(["chromium", "webkit"].includes(engine));
const isLocal = !secureBase;
assert(
  isLocal ||
    ["https://bennetkoch.github.io/kontur-mac/", "https://cumulus.bennetk.com/"]
      .includes(secureBase),
);
const preview = process.env.CUMULUS_SETUP_CAPTURES;
const reports = [];
const errors = [];
const open = () =>
  new Promise((resolve, reject) => {
    const app = http.createServer((req, res) => {
      const route = new URL(req.url, "http://127.0.0.1/").pathname;
      const file = route.slice(1) + (route.endsWith("/") ? "index.html" : "");
      if (req.method !== "GET" || !files.includes(file)) {
        res.writeHead(404);
        res.end();
        return;
      }
      res.writeHead(200, {
        "Content-Type": types[path.extname(file)],
        "Cache-Control": "no-store",
      });
      res.end(local(file));
    });
    app.once("error", reject);
    app.listen(0, "127.0.0.1", () => resolve(app));
  });

async function run() {
  const server = isLocal ? await open() : null;
  const base = secureBase || "http://127.0.0.1:" + server.address().port + "/";
  let browser;
  try {
    const options = { headless: true };
    if (process.env.CUMULUS_BROWSER_BINARY) {
      options.executablePath = process.env.CUMULUS_BROWSER_BINARY;
    }
    browser = await (engine === "chromium" ? chromium : webkit).launch(options);
    const context = await browser.newContext({
      locale: "en-US",
      reducedMotion: "reduce",
      viewport: { width: 1280, height: 900 },
      serviceWorkers: "block",
    });
    await context.addInitScript(() => {
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: {
          writeText: async (text) => {
            if (window.failCopy) throw new Error("Copying unavailable");
            window.saved = String(text);
          },
        },
      });
    });
    const page = await context.newPage();
    page.setDefaultTimeout(25000);
    let tamper = false;
    page.on("pageerror", (e) => errors.push(e.message.slice(0, 180)));
    await page.route("**/*", async (r) => {
      const request = r.request(), url = request.url();
      if (!url.startsWith(base) || request.method() !== "GET") {
        errors.push("Unexpected network destination or method");
        return r.abort();
      }
      if (tamper && url.startsWith(base + "setup/install.sql")) {
        return r.fulfill({
          status: 200,
          contentType: "text/plain",
          body: "-- mismatched file",
        });
      }
      return r.continue();
    });
    const button = (name) => page.locator(name);
    const active = async (n) =>
      assert.equal(
        await page.locator("[aria-current=step]").getAttribute("data-step"),
        String(n),
      );
    const copy = async (selector, expected) => {
      await page.evaluate(() => {
        window.saved = null;
      });
      await button(selector).click();
      await page.waitForFunction(() => window.saved !== null);
      assert.equal(
        await page.evaluate(() =>
          window.saved === undefined ? 0 : window.saved.length
        ),
        expected.length,
      );
      // Use an ordinary comparison so a failure never prints an entire script.
      if ((await page.evaluate(() => window.saved)) !== expected) {
        throw new Error("Clipboard differs from reviewed file");
      }
    };
    const check = local("setup/check.sql").toString(),
      install = local("setup/install.sql").toString();
    const audit = async (stage) => {
      assert(
        await page.evaluate(() =>
          document.documentElement.scrollWidth <= innerWidth + 1
        ),
        "Overflow at " + stage,
      );
      if (engine === "chromium" && process.env.CUMULUS_AXE === "1") {
        if (!await page.evaluate(() => !!window.axe)) {
          await page.evaluate(
            readFileSync(require.resolve("axe-core/axe.min.js"), "utf8"),
          );
        }
        const findings = await page.evaluate(async () => {
          const a = await window.axe.run(document, {
            runOnly: {
              type: "tag",
              values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"],
            },
          });
          return a.violations.map((v) => [
            v.id,
            v.nodes.slice(0, 2).map((n) => n.target),
            v.nodes[0]?.failureSummary?.slice(0, 160),
          ]);
        });
        if (findings.length) errors.push([stage, findings]);
      }
      reports.push(stage);
      if (preview) {
        await page.screenshot({
          path: path.join(preview, stage + ".png"),
          animations: "disabled",
        });
      }
    };
    for (const [lang, w, h] of [["en", 1280, 900], ["de", 390, 844]]) {
      await page.setViewportSize({ width: w, height: h });
      await page.goto(base + (lang === "de" ? "de/" : "") + "setup/", {
        waitUntil: "load",
        timeout: 48000,
      });
      assert.equal(await page.locator("html").getAttribute("lang"), lang);
      await page.waitForSelector("[data-result=empty]:enabled");
      await active(0);
      await audit(lang + "-project");
      await copy('[data-file="check.sql"] [data-copy]', check);
      await button("[data-result=stop]").click();
      assert(await button("#stop").isVisible());
      assert.equal(
        await page.locator("input:not([type=checkbox]),form").count(),
        0,
      );
      await button("[data-result=ready]").click();
      await active(2);
      assert(await button("[data-step='1']").isDisabled());
      await button("[aria-labelledby=title-2] [data-back]").click();
      await active(0);
      await button("[data-result=empty]").click();
      await active(1);
      const send = '[data-file="install.sql"] [data-copy]';
      assert(await button(send).isDisabled());
      assert(await button("#installed").isDisabled());
      await button("#fresh").check();
      await copy(send, install);
      await button('[data-file="install.sql"] [data-show]').click();
      assert.equal(
        (await button("#view-install code").textContent()).length,
        install.length,
      );
      await audit(lang + "-sql");
      await button('[data-file="install.sql"] [data-show]').click();
      await copy("#recheck", check);
      await button("#fresh").uncheck();
      assert(await button("#installed").isDisabled());
      await button("#fresh").check();
      await page.evaluate(() => {
        window.failCopy = true;
      });
      await button("#recheck").click();
      assert(await button("#repeat").isVisible());
      assert.equal(
        await page.evaluate(() => getSelection().toString().trim().length),
        check.trim().length,
      );
      await page.evaluate(() => {
        window.failCopy = false;
      });
      await button("#installed").click();
      await active(2);
      await copy("#copy-token", "{{ .Token }}");
      await audit(lang + "-codes");
      await button("#email").click();
      await active(3);
      await audit(lang + "-devices");
      await button('[data-step="0"]').click();
      await active(0);
      assert(!await button("#fresh").isChecked());
      assert(await button('[data-step="3"]').isDisabled());
      for (const width of [320, 768, 1024, 1540]) {
        await page.setViewportSize({ width, height: 850 });
        assert(
          await page.evaluate(() =>
            document.documentElement.scrollWidth <= innerWidth + 1
          ),
          "Overflow",
        );
      }
      assert.equal(
        await page.evaluate(() => localStorage.length + sessionStorage.length),
        0,
      );
    }
    tamper = true;
    await page.goto(base + "setup/", { waitUntil: "load", timeout: 48000 });
    await button("[data-result=empty]").click();
    await button("#fresh").check();
    await page.waitForFunction(() =>
      document.querySelector('[data-file="install.sql"] [role=status]')
        .textContent.includes("could not be verified")
    );
    assert(await button('[data-file="install.sql"] [data-copy]').isDisabled());
    assert(await button("#installed").isDisabled());
    await context.close();
    console.log(
      JSON.stringify({
        engine,
        stages: reports.length,
        offlineClipboard: true,
        mismatchBlocked: true,
        errors,
      }),
    );
    assert.equal(errors.length, 0);
  } finally {
    if (browser) await browser.close();
    server?.close();
  }
}
run().catch((e) => {
  console.error(String(e).slice(0, 480));
  process.exitCode = 1;
});
