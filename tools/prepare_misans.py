"""Prepare the original MiSans VF 4.009 for the local Flutter build.

Usage: python tools/prepare_misans.py [directory with MiSansVF.ttf and MiSans-license.pdf]
See https://hyperos.mi.com/font/download for the applicable terms.
"""
import hashlib
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path
from urllib.parse import quote
from urllib.request import urlopen

DEST = Path(__file__).resolve().parents[1] / "apps/tianlai/assets/fonts"
BASE = "https://hyperos.mi.com/font-download/"
PDF = "MiSans-license.pdf"
FONT = "MiSansVF.ttf"
EXPECTED = {
    FONT: "0ddef90648998900175cfdca9a6f087a2544c182f130b0ad4f7e94a03a115e79",
    PDF: "4a93a27cd2bd81b3b5ecfd0a853144a876fa26938a93a68443c67d74172fcb86",
}


def verify(name, data):
    if hashlib.sha256(data).hexdigest() != EXPECTED[name]:
        raise SystemExit(f"{name} differs from the reviewed release. Check the version and license before updating.")


def download():
    with urlopen(BASE + quote("MiSans字体知识产权许可协议.pdf"), timeout=60) as response:
        license_bytes = response.read()
    verify(PDF, license_bytes)
    with tempfile.TemporaryFile() as temp:
        with urlopen(BASE + "MiSans.zip", timeout=90) as response:
            shutil.copyfileobj(response, temp)
        with zipfile.ZipFile(temp) as archive:
            entry, = [n for n in archive.namelist() if n.endswith("/" + FONT) and not n.startswith("__MACOSX/")]
            return {PDF: license_bytes, FONT: archive.read(entry)}


if __name__ == "__main__":
    if len(sys.argv) > 2:
        raise SystemExit(__doc__)
    if len(sys.argv) == 2:
        source = Path(sys.argv[1])
    elif all((DEST / name).exists() for name in EXPECTED):
        source = DEST
    else:
        source = None
    assets = download() if source is None else {name: (source / name).read_bytes() for name in EXPECTED}
    for name, contents in assets.items():
        verify(name, contents)
    if source != DEST:
        for name in (PDF, FONT):
            (DEST / name).write_bytes(assets[name])
    print("Verified MiSans VF 4.009 and its original license.")
