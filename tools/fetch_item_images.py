"""Download the official item pictures for a rules version.

Each item in data/rules/<version>/items.json has imageSmUrl / imageLgUrl on the official CDN.
They are saved as assets/items/<version>/<itemId>.webp (small, for lists) and
<itemId>-lg.webp (large, for the item's detail). Pictures already on disk are skipped.

Usage: python tools/fetch_item_images.py [version]   (default: the newest version in data/rules)
import_rules.py runs it after a rules import.
"""
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def newest_version() -> str:
    vs = [p.name for p in (ROOT / "data" / "rules").iterdir() if p.is_dir()]
    return sorted(vs, key=lambda v: [int(x) for x in v.split(".")])[-1]


def safe_name(item_id: str) -> str:
    return "".join(c if c.isalnum() or c in "-_" else "-" for c in item_id)


def fetch(version: str) -> tuple[int, int, list]:
    items = json.loads((ROOT / "data" / "rules" / version / "items.json").read_text(encoding="utf8"))
    if isinstance(items, dict):
        items = next(iter(items.values()))
    out = ROOT / "assets" / "items" / version
    out.mkdir(parents=True, exist_ok=True)
    got = skipped = 0
    failed = []
    for it in items:
        iid = str(it.get("itemId") or it.get("id") or "")
        if not iid:
            continue
        for key, suffix in (("imageSmUrl", ""), ("imageLgUrl", "-lg")):
            url = it.get(key) or ""
            if not url:
                continue
            dest = out / f"{safe_name(iid)}{suffix}.webp"
            if dest.exists() and dest.stat().st_size > 0:
                skipped += 1
                continue
            parts = urllib.parse.urlsplit(url)
            url = urllib.parse.urlunsplit(parts._replace(path=urllib.parse.quote(parts.path)))
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "lyrian-tablet-importer"})
                data = urllib.request.urlopen(req, timeout=30).read()
                if data[:4] != b"RIFF" or data[8:12] != b"WEBP":
                    raise ValueError("not a webp picture")
                dest.write_bytes(data)
                got += 1
                time.sleep(0.05)
            except Exception as e:  # noqa: BLE001 - report and carry on
                failed.append(f"{it.get('name')} ({key}): {e}")
    return got, skipped, failed


if __name__ == "__main__":
    v = sys.argv[1] if len(sys.argv) > 1 else newest_version()
    got, skipped, failed = fetch(v)
    print(f"rules {v}: {got} pictures downloaded, {skipped} already there, {len(failed)} failed")
    for f in failed:
        print("  FAILED", f)
