"""Build the Windows exe: build/Lyrian Tablet.exe (single file, rules data inside).
Saved characters from saves/characters are copied to build/characters the first time.
usage: python tools/build_exe.py"""
import shutil, subprocess, sys
from pathlib import Path

GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
root = Path(__file__).resolve().parent.parent
out = root / "build" / "Lyrian Tablet.exe"
out.parent.mkdir(exist_ok=True)


def running() -> bool:
    r = subprocess.run(["tasklist", "/FI", "IMAGENAME eq Lyrian Tablet.exe"], capture_output=True, text=True)
    return "Lyrian Tablet.exe" in r.stdout


# Windows can't replace an exe that is running: wait (up to 30 min) for the game to be closed
if running():
    print("Lyrian Tablet is open - waiting for it to be closed to replace it...", flush=True)
    import time
    for _ in range(360):
        time.sleep(5)
        if not running():
            break
    else:
        sys.exit("still open after 30 minutes; close the game and build again")
subprocess.run([GODOT, "--headless", "--path", str(root), "--import"], capture_output=True, timeout=600)
r = subprocess.run([GODOT, "--headless", "--path", str(root), "--export-release", "Windows", str(out)],
                   capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900)
errors = [l for l in (r.stdout + r.stderr).splitlines() if "ERROR" in l]
if not out.exists() or errors:
    print("\n".join(errors) or "export failed")
    sys.exit(1)
sys.path.insert(0, str(root / "tools"))
import pck_check
pck_check.check(out)      # fails the build if reports, saves, notes... got packed in
for kind in ["characters", "tables"]:
    src, dst = root / "saves" / kind, out.parent / kind
    dst.mkdir(exist_ok=True)
    if src.exists():
        for f in src.glob("*.json"):
            if not (dst / f.name).exists() and not f.name.startswith("capture-test"):
                shutil.copy2(f, dst / f.name)
print(f"built {out} ({out.stat().st_size // 1024 // 1024} MB)")
