#!/usr/bin/env python3
"""Check static routes, locale boundaries, application identity and downloads."""
from html.parser import HTMLParser
import json
from pathlib import Path
import re
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SITE = "https://cumulus.bennetk.com/"
REPO = "https://github.com/bennetkoch/cumulus/"
MAC = REPO + "releases/latest/download/Cumulus-Mac.zip"
URLS = {loc.text for loc in ET.parse(ROOT / "sitemap.xml").findall(".//{*}loc")}
ASSERTIONS = 0


def check(ok, *message):
    global ASSERTIONS
    if not ok:
        raise ValueError(" ".join(map(str, message)))
    ASSERTIONS += 1


class Inspect(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tag = []
        self.by_id = {}
        self.hrefs = []

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        self.tag.append((tag, attributes))
        if "id" in attributes:
            id_ = attributes["id"]
            check(id_ not in self.by_id, "duplicate id", id_)
            self.by_id[id_] = attributes
        for attr in ("src", "href"):
            if attr in attributes:
                self.hrefs.append(attributes[attr])
        for candidate in attributes.get("srcset", "").split(","):
            if candidate.strip():
                self.hrefs.append(candidate.strip().split()[0])


def inspect(key, locale):
    address = SITE + ("de/" if locale == "de" else "") + key
    check(address in URLS, "missing page", address)
    path = ROOT / urlsplit(address).path.strip("/") / "index.html"
    data = path.read_text(encoding="utf-8")
    page = Inspect()
    page.feed(data)
    page.close()
    check([d.get("lang") for t, d in page.tag if t == "html"] == [locale], "language", address)
    check([d.get("href") for t, d in page.tag if d.get("rel") == "canonical"] == [address], "canonical", address)
    check(len([1 for t, d in page.tag if t == "h1"]) == 1, "title", address)
    if locale == "de":
        check(" data-de=" not in data and " data-label-de=" not in data, "translation", address)
    for other in ("en", "de"):
        expected = SITE + ("de/" if other == "de" else "") + key
        found = {urljoin(address, d["href"]) for t, d in page.tag if d.get("hreflang") == other}
        check(found == {expected}, "language link", expected)
    for href in page.hrefs:
        full = urlsplit(urljoin(address, href))
        if full.scheme == "mailto":
            check(full.path == "cumulus@bennetk.com", "contact")
            continue
        check(full.scheme == "https", "insecure link", path.name)
        if full.netloc == "cumulus.bennetk.com":
            p = full.path.lstrip("/")
            if full.path.endswith("/"):
                p += "index.html"
            local = ROOT / p
            check(ROOT in local.resolve().parents and local.is_file(), "missing route", locale, p)
            if full.fragment and local.suffix == ".html" and "journal/" not in p:
                check(('id="' + full.fragment + '"') in local.read_text(encoding="utf-8"), "anchor", p, full.fragment)
        if "/bennetkoch/cumulus/blob/main/" in full.path:
            p = full.path.split("/blob/main/", 1)[1]
            check((ROOT / p).is_file(), "missing documentation", p)
    if key == "setup/":
        check([d.get("data-file") for t, d in page.tag if "data-file" in d] == ["check.sql", "install.sql"], "setup files")
        check([d.get("type") for t, d in page.tag if t == "input"] == ["checkbox"], "never ask for secrets")
        check(not any(t == "form" for t, d in page.tag), "no submission")
    if key:
        check("mailto:cumulus@bennetk.com" in page.hrefs, "contact", key)
    else:
        check([d["href"] for t, d in page.tag if "data-download" in d] == [MAC, MAC], "Mac URLs")
        check(page.by_id["retry"]["href"] == MAC, "download prompt")
        check(urljoin(address, page.by_id["open-sample"]["href"]) == SITE + "sample/?lang=" + locale, "app language")
        offline = page.by_id["save-sample"]
        check(urljoin(address, offline["href"]) == SITE + "sample/index.html" and
              offline["download"] == "Cumulus-Web.html", "offline sample")
        check(re.search(r'id="checksum">[0-9a-f]{64}</code>', data), "checksum")
        check(json.loads((ROOT / "package.json").read_bytes())["version"] + " · " in data, "stale version")
        for t, d in page.tag:
            if "data-feature" not in d:
                continue
            name = "iphone-" + d["data-feature"] + ".webp"
            raw = (ROOT / "assets" / locale / name).read_bytes()
            check(raw[:4] == b"RIFF" and raw[8:12] == b"WEBP" and len(raw) > 40_000, "check capture", name)
        initial = urlsplit(page.by_id["phone-shot"]["src"]).path
        check(initial.endswith(f"assets/{locale}/iphone-agent.webp"), "phone locale")
        for attr, values in [("data-source", ["demo", "file", "personal"]),
                             ("data-demo", ["answer", "agent-view", "request"])]:
            options = [d for t, d in page.tag if t == "button" and attr in d]
            check([d[attr] for d in options] == values, attr)
            for i, d in enumerate(options):
                check(d["aria-pressed"] == ("true" if i == 0 else "false"), attr, i)
                check(("hidden" in page.by_id[d["aria-controls"]]) == (i != 0), attr, i)
        check("Kontur --agent-demo</code>" in data, "sample-first dashboard command")
        check([d["data-step-board"] for t, d in page.tag if "data-step-board" in d] == ["0", "1", "2"],
              "agent conversation")
        check(not any(d.get("type") == "range" for _, d in page.tag), "no manual planner")
        fixture = "dashboard-de" if locale == "de" else "dashboard"
        check(page.by_id["example-download"]["href"].endswith("api/" + fixture + ".json"),
              "downloadable board in page language")


check(len(URLS) == 10, "sitemap")
for language in ("en", "de"):
    for route in ("", "support/", "privacy/", "imprint/", "setup/"):
        inspect(route, language)
print("Static site checked ·", len(URLS), "routes ·", ASSERTIONS, "checks")
