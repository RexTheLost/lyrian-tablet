"""Make a clean copy of a mini parts pack for release, and write its manifest.

usage:
  pack_release.py copy  <source pack> <destination folder>   copy, leaving out backups and build leftovers
  pack_release.py manifest <pack folder>                       (re)write PACK-MANIFEST.txt for what is there
  pack_release.py check <pack folder>                          every manifest line matches; every file listed

Left out on copy (and listed in LEFT-OUT.txt beside the destination):
  any folder whose name starts with "_" (e.g. _before-hatfit), any file with ".before-" or
  ".before" in its name, *-swap.json (old swap test lists), convert_report.txt (converter log),
  the source's PACK-MANIFEST.txt and PACK-BUILD.json (rewritten fresh), *.orig, *.rej, *.bak, *.tmp.
The manifest lists sha256, bytes and path of every file except itself.
"""
import fnmatch
import hashlib
import json
import shutil
import sys
from pathlib import Path

LEAVE_FILES = ["*.before-*", "*.before", "*before-*.json", "*.before-hatfit", "*-swap.json", "convert_report.txt",
               "PACK-MANIFEST.txt", "PACK-BUILD.json", "*.orig", "*.rej", "*.bak", "*.tmp"]


def left_out(rel):
    parts = rel.split("/")
    if any(p.startswith("_") for p in parts[:-1]):
        return True
    return any(fnmatch.fnmatch(parts[-1], pat) for pat in LEAVE_FILES)


def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def files_of(root):
    return sorted(p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file())


def write_manifest(root):
    rows = [(sha(root / r), (root / r).stat().st_size, r) for r in files_of(root) if r != "PACK-MANIFEST.txt"]
    head = f"# mini parts pack manifest: sha256  bytes  path   ({len(rows)} files, {sum(r[1] for r in rows)} bytes; this file not listed)"
    (root / "PACK-MANIFEST.txt").write_text(head + "\n" + "\n".join(f"{a}  {b}  {c}" for a, b, c in rows) + "\n",
                                           encoding="utf-8", newline="\n")
    return len(rows), sum(r[1] for r in rows)


def check(root):
    lines = (root / "PACK-MANIFEST.txt").read_text(encoding="utf-8").splitlines()[1:]
    listed, bad = set(), []
    for l in filter(None, lines):
        s, n, rel = l.split("  ", 2)
        listed.add(rel)
        p = root / rel
        if not p.is_file() or p.stat().st_size != int(n) or sha(p) != s:
            bad.append("wrong or missing: " + rel)
    for rel in files_of(root):
        if rel != "PACK-MANIFEST.txt" and rel not in listed:
            bad.append("not listed: " + rel)
    print(f"PACK MANIFEST: {len(listed) - sum(b.startswith('wrong') for b in bad)} passed, {len(bad)} failed")
    for b in bad[:20]:
        print("FAIL:", b)
    return not bad


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "copy":
        src, dst = Path(sys.argv[2]), Path(sys.argv[3])
        if dst.exists() and any(dst.iterdir()):
            sys.exit(f"{dst} is not empty; move it aside first (no deletes)")
        out = []
        for rel in files_of(src):
            if left_out(rel):
                out.append((rel, (src / rel).stat().st_size))
                continue
            (dst / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src / rel, dst / rel)
        n, b = write_manifest(dst)
        build = {"pack_version": json.loads((dst / "pack.json").read_text(encoding="utf-8")).get("pack_version"),
                 "files": n + 1, "bytes": b, "made_by": "pack_release.py copy"}
        (dst / "PACK-BUILD.json").write_text(json.dumps(build, indent=1), encoding="utf-8")
        n, b = write_manifest(dst)
        lo = dst.parent / (dst.name + "-LEFT-OUT.txt")
        lo.write_text(f"Left out of {dst.name} ({len(out)} files, {sum(x[1] for x in out)} bytes):\n" +
                      "\n".join(f"{s:>12}  {r}" for r, s in out) + "\n", encoding="utf-8")
        print(f"copied {n} files ({b} bytes) + manifest; left out {len(out)} files; list in {lo.name}")
    elif cmd == "manifest":
        print("manifest:", write_manifest(Path(sys.argv[2])))
    elif cmd == "check":
        sys.exit(0 if check(Path(sys.argv[2])) else 1)
