"""Check local Markdown paths, pinned npm licenses and expected source notices."""

from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import unquote, urlsplit

root = Path(__file__).resolve().parents[1]
tracked = set(subprocess.check_output(
    ["git", "-C", str(root), "ls-files", "-z"]).decode().split("\0")) - {""}
problems = []
references = 0
directories = {parent for name in tracked for parent in Path(name).parents}
for name in sorted(tracked):
    if not name.endswith(".md"):
        continue
    source = root / name
    content = source.read_text(encoding="utf-8")
    links = re.findall(r'\]\(([^)\s]+)(?:\s+"[^"]*")?\)', content)
    links += re.findall(r'<(?:img|a)\s[^>]*?(?:href|src)="([^"]+)"', content)
    for link in links:
        u = urlsplit(link)
        if u.scheme or u.netloc or not u.path:
            continue
        references += 1
        resolved = (source.parent / unquote(u.path)).resolve()
        try:
            rel = resolved.relative_to(root)
        except ValueError:
            problems.append((name, "path outside repository"))
            continue
        if rel.as_posix() not in tracked and rel not in directories:
            problems.append((name, link))

licenses = Counter()
approved = {"MIT", "ISC", "BSD-2-Clause", "BSD-3-Clause", "Apache-2.0", "0BSD"}
for path in sorted(tracked):
    if Path(path).name != "package-lock.json":
        continue
    packages = json.loads((root / path).read_bytes())["packages"]
    for package, data in packages.items():
        if not package:
            continue
        license_id = data.get("license", "")
        allowed = set(approved)
        if path == "design/figures/package-lock.json":
            allowed.add("LGPL-3.0-or-later")
        if not set(license_id.split(" AND ")).issubset(allowed):
            problems.append((path, "review license for " + package))
        if not (data.get("resolved", "").startswith("https://registry.npmjs.org/")
                and data.get("integrity", "").startswith("sha512-")):
            problems.append((path, "review source or integrity for " + package))
        licenses.update(license_id.split(" AND "))
required = {"LICENSE", "NOTICE", "THIRD_PARTY.md", "SECURITY.md", "CONTRIBUTING.md",
            "assets/inter-OFL.txt", "app/Web/fonts/inter-OFL.txt", "app/Web/fonts/sora-OFL.txt",
            "app/Service/phone/fonts/inter-OFL.txt", "app/Service/phone/fonts/sora-OFL.txt"}
for name in sorted(required - tracked):
    problems.append((name, "required notice or guide missing"))
print(references, "internal references and", sum(licenses.values()), "npm license declarations")
for name, problem in problems:
    print(name, problem)
sys.exit(1 if problems else 0)
