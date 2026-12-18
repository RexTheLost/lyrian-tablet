"""Run one Godot job on this project in isolation and keep its console and engine output.

usage: python tools/minis/check.py <label> <test script name | import> [script arguments]

Settings come from the environment (nothing about your PC is written in this file):
  GODOT              path to the Godot 4.7 console program (required),
                     e.g. Godot_v4.7.2-stable_win64_console.exe or Godot_v4.7.2-stable_linux.x86_64
  LYRIAN_MINI_PACK   the parts-pack folder (the one holding pack.json). Tests that need the full
                     pack read it; without it they use the small stand-in pack in assets/mini_parts.
  LT_WORK            where logs and Godot's user data go (default: ../lt-work beside this project).
  LT_FIXTURES        the unpacked lyrian-test-fixtures folder (saved characters, tables and minis that
                     many of our tests read from saves/). Copied into saves/ when missing.
Each label gets its own user-data folder (APPDATA, LOCALAPPDATA, TEMP, XDG_* on Linux), so jobs
never share saves and never touch your real Godot settings.
Scripts named shot_* draw pictures, so they get a real window, placed far off the screen;
everything else runs headless.
Exit code: Godot's, or 124 when the job ran over 480 seconds and was stopped.
"""
import os
import subprocess
import sys
from pathlib import Path

project = Path(__file__).resolve().parents[2]
if len(sys.argv) < 3:
    sys.exit(__doc__)
label, task, *args = sys.argv[1:]
godot = os.environ.get("GODOT")
if not godot or not Path(godot).is_file():
    sys.exit("STOPPED: set GODOT to the Godot 4.7 console program")
pack = os.environ.get("LYRIAN_MINI_PACK", "")
if pack and not (Path(pack) / "pack.json").is_file():
    sys.exit(f"STOPPED: LYRIAN_MINI_PACK is '{pack}', which has no pack.json. Fix it or unset it")
work = Path(os.environ.get("LT_WORK") or project.parent / "lt-work").resolve()
evidence = work / "evidence"
evidence.mkdir(parents=True, exist_ok=True)
env = os.environ.copy()
home = work / "env" / label
for key, folder in {"APPDATA": "roaming", "LOCALAPPDATA": "local", "TEMP": "temp", "TMP": "temp",
                    "XDG_DATA_HOME": "data", "XDG_CONFIG_HOME": "config", "XDG_CACHE_HOME": "cache"}.items():
    (home / folder).mkdir(parents=True, exist_ok=True)
    env[key] = str(home / folder)
env.pop("TEST_ONLY", None)
# Test fixtures: several of our tests read saved characters, tables and minis from the project's saves/
# folder (which git ignores). LT_FIXTURES names the unpacked lyrian-test-fixtures folder; its saves/ files
# are copied in when missing. Files already in saves/ are never overwritten.
fixtures = os.environ.get("LT_FIXTURES", "")
if fixtures:
    fx = Path(fixtures) / "saves"
    if not fx.is_dir():
        sys.exit(f"STOPPED: LT_FIXTURES is '{fixtures}', which has no saves/ folder")
    import shutil
    for f in fx.rglob("*"):
        dest = project / "saves" / f.relative_to(fx)
        if f.is_file() and not dest.exists():
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, dest)
draws = task.startswith("shot_")
cmd = [godot, *(["--position", "-16000,-16000"] if draws else ["--headless"]),
       "--path", str(project), "--log-file", str(evidence / f"{label}-engine.log")]
cmd += ["--editor", "--import"] if task == "import" else ["--script", "res://tests/" + task + ".gd"]
if args:
    cmd += ["--", *args]
# Godot's Vulkan start-up can crash while it fills an empty shader cache, before any script runs.
# A retry is right for that crash only, and only for picture jobs.
CRASHED = {0xC0000005, 0xC0000374}
for attempt in range(1, 5):
    with (evidence / f"{label}.log").open("wb") as stream:
        run = subprocess.Popen(cmd, cwd=project, env=env, stdout=stream, stderr=subprocess.STDOUT)
        try:
            code = run.wait(timeout=480)
        except subprocess.TimeoutExpired:
            if os.name == "nt":   # the console program starts the real one, so stop both
                subprocess.run(["taskkill", "/T", "/F", "/PID", str(run.pid)], capture_output=True)
            else:
                run.kill()
            run.wait()
            code = 124
            print(f"FAIL: {label} was still running after 480 seconds and was stopped")
    if not (draws and code & 0xFFFFFFFF in CRASHED) or attempt == 4:
        break
    print(f"{label}: Godot crashed while starting ({code & 0xFFFFFFFF:#x}), try {attempt + 1}")
print(label, "exit", code if 0 <= code < 256 else hex(code & 0xFFFFFFFF))
for line in (evidence / f"{label}.log").read_text(encoding="utf-8", errors="replace").splitlines():
    if "passed" in line.lower() and "failed" in line.lower() or line.startswith(("FAIL:", "SCRIPT ERROR:")):
        print(line.encode("ascii", errors="replace").decode())
sys.exit(code if 0 <= code < 256 else 1)
