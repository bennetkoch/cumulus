"""Package only the fictional offline example and its licensed fonts."""
import base64
import hashlib
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1] / "Web"

def read(name):
    p = root / name
    if p.resolve() != p or not p.is_file():
        raise ValueError("Bad asset")
    return p.read_bytes()

def b64(data):
    return base64.b64encode(data).decode('ascii')

def html():
    template = read("index.html").decode()
    licenses = []
    for name in ("site", "look", "horizon", "boards"):
        css = read(name + ".css").decode()
        if name == "site":
            for family in ("inter", "sora"):
                license = read("fonts/" + family + "-OFL.txt").decode()
                if "*/" in license or "</style" in license.lower():
                    raise ValueError("Bad license")
                licenses.append("\n".join(line.rstrip() for line in license.split("\n")))
                path = "fonts/" + family + ".woff2"
                css = css.replace('url("' + path + '")', 'url("data:font/woff2;base64,' + b64(read(path)) + '")')
            css += '\n/*\n' + "\n\n".join(licenses) + '\n*/\n'
        if name == "horizon":
            css = css.replace("fonts/cumulus-figures.woff2", "data:font/woff2;base64," + b64(read("fonts/cumulus-figures.woff2")))
            css = css.replace("./horizon.webp", "data:image/webp;base64," + b64(read("horizon.webp")))
        if "</style" in css.lower():
            raise ValueError("Bad stylesheet")
        template = template.replace('<link rel="stylesheet" href="' + name + '.css">', '<style>' + css + '</style>')
    scripts = []
    for name in ("interface", "look", "art", "board-data", "boards", "app"):
        raw = read(name + ".js").decode().replace("\r\n", "\n")
        if name == "art":
            for image in ("horizon.webp", "cloud-morning.webp", "cloud-breeze.webp", "cloud-dusk.webp"):
                raw = raw.replace("./" + image, "data:image/webp;base64," + b64(read(image)))
        if "</script" in raw.lower():
            raise ValueError("Bad script")
        scripts.append("'sha256-" + b64(hashlib.sha256(raw.encode()).digest()) + "'")
        template = template.replace('<script src="' + name + '.js"></script>', "<script>" + raw + "</script>")
    template = template.replace("script-src 'self'", "script-src " + " ".join(scripts))
    template = template.replace("style-src 'self' 'unsafe-inline'", "style-src 'unsafe-inline'")
    template = template.replace("font-src 'self'", "font-src data:")
    template = template.replace("img-src 'self' data:", "img-src data:")
    if "./horizon.webp" in template or "./cloud-" in template:
        raise ValueError("Missing offline illustration")
    if re.search('<script src=|<link rel="stylesheet"|url\\("fonts/', template):
        raise ValueError("Unexpected remote reference")
    return template.encode()

if __name__ == "__main__":
    data = html()
    if sys.argv[1:] == ["--check"]:
        target = root.parents[1] / "sample/index.html"
        if target.is_symlink() or target.read_bytes() != data:
            raise SystemExit("Rebuild sample/index.html from app/Web")
        print("Offline sample matches the browser and release file.")
        sys.exit(0)
    with Path(sys.argv[1]).open("xb") as file:
        file.write(data)
    print("Offline example prepared with local fonts and script hashes.")

