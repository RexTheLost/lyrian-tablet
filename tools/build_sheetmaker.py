"""Build Lyrian Sheet Maker: build/Lyrian Sheet Maker.exe (the character creator on its own,
for printable PDF sheets; same code as the game, export preset "Sheet Maker" with the
'sheetmaker' feature tag, 3D minis / props left out).
usage: python tools/build_sheetmaker.py"""
import subprocess, sys
from pathlib import Path

GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
root = Path(__file__).resolve().parent.parent
out = root / "build" / "Lyrian Sheet Maker.exe"
out.parent.mkdir(exist_ok=True)
r = subprocess.run(["tasklist", "/FI", "IMAGENAME eq Lyrian Sheet Maker.exe"], capture_output=True, text=True)
if "Lyrian Sheet Maker.exe" in r.stdout:
    sys.exit("Lyrian Sheet Maker is open: close it and build again")
subprocess.run([GODOT, "--headless", "--path", str(root), "--import"], capture_output=True, timeout=600)
r = subprocess.run([GODOT, "--headless", "--path", str(root), "--export-release", "Sheet Maker", str(out)],
                   capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900)
errors = [l for l in (r.stdout + r.stderr).splitlines() if "ERROR" in l]
if not out.exists() or errors:
    print("\n".join(errors) or "export failed")
    sys.exit(1)
sys.path.insert(0, str(root / "tools"))
import pck_check
pck_check.check(out)      # fails the build if reports, saves, notes... got packed in
print(f"built {out} ({out.stat().st_size // 1024 // 1024} MB)")
