"""Ship a new version of Lyrian Tablet.

  python tools/publish.py "short notes for the update"          (Windows only since 0.24.0, + the Sheet Maker zip)
  python tools/publish.py "notes" --only windows                 (or android, quest)
  python tools/publish.py "notes" --no-build                     (reuse build/ files)

Steps: reads the version from project.godot (bump it first: application/config/version, and
the Android preset's version/code + version/name), builds the Windows exe and the Android APK,
uploads each to the relay (the in-app update checker offers it on the next start), pushes the
code to the private repo and makes a GitHub release vX.Y.Z there with both files, and the same
release in the PUBLIC builds repo (download page https://rexthelost.github.io/lyrian-tablet-builds/,
source D:/AI/lyrian-tablet-site) with fixed names LyrianTablet-windows.zip / LyrianTablet-android.apk
so the page's .../releases/latest/download/<name> links always get the newest. Code stays private.
The relay admin key is ANGELS_TABLE_ADMIN_KEY in D:/AI/.env (never printed).
"""
import json, os, re, shutil, subprocess, sys, urllib.request, zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pck_check      # every build is checked for private files before upload

# Builds run with APPDATA pointed at D: (so Godot writes nothing to C:), but gh keeps its login in
# %APPDATA%/GitHub CLI: point gh at the real folder, or every "gh release" fails with exit 4
# ("not logged in") after the relay uploads already went out (0.28.15 and 0.28.16).
if "GH_CONFIG_DIR" not in os.environ:
    _gh = Path(os.environ.get("USERPROFILE", str(Path.home()))) / "AppData" / "Roaming" / "GitHub CLI"
    if (_gh / "hosts.yml").exists():
        os.environ["GH_CONFIG_DIR"] = str(_gh)

ROOT = Path(__file__).resolve().parent.parent
GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
RELAY = "https://angels-table-relay.pinball-leaderboard.workers.dev"
REPO = "RexTheLost/lyrian-tablet"            # public: code + versioned files
PUBLIC = "RexTheLost/lyrian-tablet-builds"    # public: download page + builds only
SITE = Path("D:/AI/lyrian-tablet-site")
PART = 20 * 1024 * 1024       # KV values are limited to 25 MiB
UA = {"User-Agent": "lyrian-tablet-tools"}


def admin_key() -> str:
    for line in open(r"D:\AI\.env", encoding="utf8"):
        if line.startswith("ANGELS_TABLE_ADMIN_KEY="):
            return line.split("=", 1)[1].strip()
    sys.exit("ANGELS_TABLE_ADMIN_KEY is missing from D:/AI/.env")


def version() -> str:
    m = re.search(r'config/version="([^"]+)"', (ROOT / "project.godot").read_text(encoding="utf8"))
    return m.group(1)


def build_windows() -> Path:
    subprocess.run([sys.executable, str(ROOT / "tools" / "build_exe.py")], check=True)
    exe = ROOT / "build" / "Lyrian Tablet.exe"
    z = ROOT / "build" / f"LyrianTablet-{version()}-windows.zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as f:
        f.write(exe, "Lyrian Tablet.exe")
    return z


def build_sheetmaker() -> Path:
    """Lyrian Sheet Maker (the creator on its own, printable PDF sheets): a zip for the releases."""
    subprocess.run([sys.executable, str(ROOT / "tools" / "build_sheetmaker.py")], check=True)
    exe = ROOT / "build" / "Lyrian Sheet Maker.exe"
    z = ROOT / "build" / f"LyrianSheetMaker-{version()}-windows.zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as f:
        f.write(exe, "Lyrian Sheet Maker.exe")
    return z


def relay_zip(z: Path, exe_name: str, legacy: str) -> Path:
    """The relay's update zip holds the exe under its pre-rename name ("Angels Table.exe"), which
    every updater looks for: 0.27.0 and older only know that name, newer ones try both."""
    out = z.with_name(z.stem + "-update.zip")
    with zipfile.ZipFile(z) as src, zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as f:
        f.writestr(legacy, src.read(exe_name))
    return out


def build_android() -> Path:
    apk = ROOT / "build" / "LyrianTablet.apk"
    subprocess.run([GODOT, "--headless", "--path", str(ROOT), "--export-debug", "Android", str(apk)], check=True)
    pck_check.check(apk)      # fails before upload if reports, saves, notes... got packed in
    out = ROOT / "build" / f"LyrianTablet-{version()}.apk"
    out.write_bytes(apk.read_bytes())
    return out


def build_quest() -> Path:
    # Gradle build (android/ holds the build template; ~10 min the first time). The Godot process
    # can hang on the Gradle daemon after the APK is written, so wait for the file instead.
    import time
    apk = ROOT / "build" / "LyrianTablet-quest.apk"
    if apk.exists():
        apk.unlink()
    p = subprocess.Popen([GODOT, "--headless", "--path", str(ROOT), "--export-debug", "Quest", str(apk)])
    t0 = time.time()
    while p.poll() is None:
        time.sleep(5)
        if apk.exists() and time.time() - apk.stat().st_mtime > 20:
            p.kill()
            break
        if time.time() - t0 > 1800:
            p.kill()
            sys.exit("Quest export timed out")
    if not apk.exists():
        sys.exit("Quest export failed")
    pck_check.check(apk)
    out = ROOT / "build" / f"LyrianTablet-{version()}-quest.apk"
    out.write_bytes(apk.read_bytes())
    return out


def call(method: str, path: str, data: bytes = b"", ctype="application/octet-stream") -> dict:
    req = urllib.request.Request(RELAY + path, data=data if method != "GET" else None, method=method,
                                 headers={**UA, "Content-Type": ctype})
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.loads(r.read() or b"{}")


def upload(platform: str, f: Path, notes: str) -> None:
    key, ver = admin_key(), version()
    data = f.read_bytes()
    parts = (len(data) + PART - 1) // PART
    for i in range(parts):
        call("PUT", f"/upload?key={key}&platform={platform}&version={ver}&part={i}", data[i * PART:(i + 1) * PART])
        print(f"  {platform}: part {i + 1}/{parts}")
    call("POST", f"/publish?key={key}&platform={platform}",
         json.dumps({"version": ver, "notes": notes, "parts": parts, "size": len(data), "file": f.name}).encode(), "application/json")
    print(f"  {platform}: {ver} published ({len(data) // 1024 // 1024} MB)")


def main() -> None:
    args = sys.argv[1:]
    if not args or args[0].startswith("--"):
        sys.exit(__doc__)
    # check GitHub before building/uploading anything, so a missing login can't leave a half release
    if subprocess.run(["gh", "auth", "status"], capture_output=True).returncode != 0:
        sys.exit("gh is not logged in (GH_CONFIG_DIR=%s) - nothing was built or uploaded" % os.environ.get("GH_CONFIG_DIR", "?"))
    notes = args[0]
    # Windows only since 0.24.0 (Quest and Android paused until the user resumes them)
    only = args[args.index("--only") + 1] if "--only" in args else "windows"
    files = []
    for platform, builder, pattern in [("windows", build_windows, "LyrianTablet-{}-windows.zip"), ("android", build_android, "LyrianTablet-{}.apk"),
                                       ("quest", build_quest, "LyrianTablet-{}-quest.apk")]:
        if only and only != platform:
            continue
        f = ROOT / "build" / pattern.format(version()) if "--no-build" in args else builder()
        upload(platform, relay_zip(f, "Lyrian Tablet.exe", "Angels Table.exe") if platform == "windows" else f, notes)
        files.append(str(f))
    if only == "windows" and "--no-sheetmaker" not in args:
        # the Sheet Maker rides along with every Windows release (download page only, no relay)
        sm = ROOT / "build" / f"LyrianSheetMaker-{version()}-windows.zip"
        sm = sm if "--no-build" in args and sm.exists() else build_sheetmaker()
        upload("sheetmaker", relay_zip(sm, "Lyrian Sheet Maker.exe", "Angels Sheet Maker.exe"), notes)      # the Sheet Maker's own update channel on the relay
        files.append(str(sm))
    subprocess.run(["git", "-C", str(ROOT), "push", "origin", "main"], check=True)
    tag = "v" + version()
    exists = subprocess.run(["gh", "release", "view", tag, "--repo", REPO], capture_output=True).returncode == 0
    if exists:
        subprocess.run(["gh", "release", "upload", tag, *files, "--repo", REPO, "--clobber"], check=True)
    else:
        subprocess.run(["gh", "release", "create", tag, *files, "--repo", REPO, "--title", f"Lyrian Tablet {version()}",
                        "--notes", notes, "--target", "main"], check=True)
    # public builds repo: fixed names, newest marked latest
    pub = []
    for f in files:
        fixed = ROOT / "build" / ("LyrianSheetMaker-windows.zip" if "SheetMaker" in f else "LyrianTablet-windows.zip" if f.endswith(".zip") else
                                  "LyrianTablet-quest.apk" if f.endswith("-quest.apk") else "LyrianTablet-android.apk")
        shutil.copyfile(f, fixed)
        pub.append(str(fixed))
    if subprocess.run(["gh", "release", "view", tag, "--repo", PUBLIC], capture_output=True).returncode == 0:
        subprocess.run(["gh", "release", "upload", tag, *pub, "--repo", PUBLIC, "--clobber"], check=True)
    else:
        subprocess.run(["gh", "release", "create", tag, *pub, "--repo", PUBLIC, "--title", f"Lyrian Tablet {version()}",
                        "--notes", notes, "--latest"], check=True)
    # the page shows the newest version
    vj = SITE / "version.json"
    if vj.exists():
        vj.write_text(json.dumps({"version": version(), "page": "https://rexthelost.github.io/lyrian-tablet-builds/"}), encoding="utf8")
        # and the "Newest build" label written into the page itself
        ix = SITE / "index.html"
        if ix.exists():
            page = ix.read_text(encoding="utf8")
            ix.write_text(re.sub(r'(<span class="version" id="version">)v[^<]*(</span>)', rf"\g<1>v{version()}\g<2>", page), encoding="utf8")
        subprocess.run(["git", "-C", str(SITE), "commit", "-qam", f"v{version()}"])
        subprocess.run(["git", "-C", str(SITE), "push", "-q", "origin", "main"])
    print("done:", tag)


if __name__ == "__main__":
    main()
