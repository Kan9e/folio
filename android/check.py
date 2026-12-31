"""Check the final signed package after alignment."""
from pathlib import Path
from zipfile import ZipFile
import sys

apk, root = map(Path, sys.argv[1:])
with ZipFile(apk) as archive:
    assert archive.testzip() is None
    assert archive.read("classes.dex").startswith(b"dex\n")
    assert "AndroidManifest.xml" in archive.namelist()
    expected = {p.relative_to(root) for p in root.rglob("*") if p.is_file()}
    for p in expected:
        contents = archive.read("assets/" + str(p))
        assert contents == (root / p).read_bytes(), p
        if str(p) not in ("index.html", "bridge.js"):
            assert contents == p.read_bytes(), p
    assert b'src="bridge.js"' in archive.read("assets/index.html")
    assert not any(p.endswith((".p12", ".jks", "/pass")) for p in archive.namelist())
    print(f"Verified DEX, manifest and {len(expected)} assets.")
