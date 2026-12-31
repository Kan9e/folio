"""Create the sealed Web asset list for simulator and device builds."""
import hashlib
import json
from pathlib import Path
import sys

app = Path(sys.argv[1])
root = app / "Web"
entries = {}
digest = hashlib.sha256(b"folio-web-v4\0")
for item in sorted(root.rglob("*")):
    if item.is_symlink():
        raise ValueError(f"symlink in Web resources: {item}")
    if not item.is_file():
        continue
    key = item.relative_to(root).as_posix()
    if "\\" in key or any(part.startswith(".") for part in key.split("/")):
        raise ValueError(f"unexpected resource path: {key}")
    data = item.read_bytes()
    entries[key] = len(data)
    digest.update(key.encode() + b"\0" + hashlib.sha256(data).digest())
for key in ["index.html", "js/main.js", "css/app.css", "vendor/three/three.module.min.js"]:
    if not entries.get(key):
        raise ValueError(f"missing entry: {key}")
(app / "FolioWeb.json").write_text(json.dumps(entries, separators=(",", ":")), encoding="utf-8")
print(digest.hexdigest())
