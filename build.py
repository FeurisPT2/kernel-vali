"""Build the installable Universal Kernel Health ZIP with Python 3."""

import hashlib
import json
from io import BytesIO
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
# Only ship module files. Logs, test data and local reports must stay out.
FILES = (
    "module.prop", "customize.sh", "action.sh", "service.sh", "sources.sh",
    "events.awk", "history.awk", "report.sh", "diagnostics.sh", "checks.sh", "device.sh",
    "builder.awk", "webroot/index.html", "webroot/app.js", "webroot/style.css",
)


def build():
    props = dict(line.split("=", 1) for line in
                 (SRC / "module.prop").read_text(encoding="utf-8").splitlines()
                 if line and not line.startswith("#"))
    manifest = json.loads((ROOT / "update.json").read_text(encoding="utf-8"))
    version = props["version"]
    if manifest["version"] != version or manifest["versionCode"] != int(props["versionCode"]):
        raise SystemExit("Version mismatch between module.prop and update.json")
    filename = f"Universal-Kernel-Health-v{version}.zip"
    if Path(filename).name != filename or not manifest["zipUrl"].endswith(f"/v{version}/{filename}"):
        raise SystemExit("Check the release tag and ZIP name in update.json")

    data = BytesIO()
    with ZipFile(data, "w") as archive:
        for name in (*FILES, "skip_mount"):
            content = b"" if name == "skip_mount" else (SRC / name).read_bytes().replace(b"\r\n", b"\n")
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = (0o100755 if name.endswith(".sh") else 0o100644) << 16
            archive.writestr(entry, content, compress_type=ZIP_DEFLATED)

    dest = ROOT / "dist" / filename
    dest.parent.mkdir(exist_ok=True)
    dest.write_bytes(data.getvalue())
    print(dest)
    print("SHA-256", hashlib.sha256(data.getvalue()).hexdigest())


if __name__ == "__main__":
    build()
