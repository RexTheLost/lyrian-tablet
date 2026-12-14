"""Lists the files packed into a built game (exe with embedded .pck, a .pck, or an .apk) and fails
if anything private got in: player reports, saves, logs, design notes, docs, tools, tests.
Run by build_exe.py, build_sheetmaker.py and publish.py after every export (2026-12-13: reports/*.json
had been shipping in 0.28.9-0.28.17 because the export includes every .json).
usage: python tools/pck_check.py <exe|pck|apk>"""
import struct, sys, zipfile

# top-level folders and root files a build may contain; anything else fails the build
ALLOWED_DIRS = {".godot", "addons", "ai", "assets", "data", "net", "rules", "ui", "vr"}
ALLOWED_ROOT = {"icon.ico", "icon.png", "icon.png.import", "project.binary", ".godot",
                "assets.sparsepck", "_cl_"}      # (the last two: Android APK packing files)
FORBIDDEN = ("reports/", "saves/", "logs/", "docs/", "tools/", "tests/", "build/", "relay/", "homebrew/",
             "DESIGN.txt", "STATUS.txt", ".env", ".md", ".log")


def problems(files: list) -> list:
    bad = []
    for f in files:
        top = f.split("/", 1)[0]
        if any(f.startswith(x) or f.endswith(x) for x in FORBIDDEN):
            bad.append(f)
        elif "/" in f and top not in ALLOWED_DIRS:
            bad.append(f)
        elif "/" not in f and f not in ALLOWED_ROOT:
            bad.append(f)
    return bad


def check(path) -> None:
    files = pck_files(str(path))
    bad = problems(files)
    if bad:
        sys.exit("PRIVATE FILES IN THE BUILD %s - not shipping it:\n  %s" % (path, "\n  ".join(bad[:40])))
    print("pck check ok: %d files, nothing private (%s)" % (len(files), path))
def pck_files(path):
    if path.endswith('.apk'):
        return [n[len('assets/'):] for n in zipfile.ZipFile(path).namelist() if n.startswith('assets/')]
    f = open(path, 'rb'); data = f.read()
    if data[:4] == b'GDPC':
        start = 0
    else:
        assert data[-4:] == b'GDPC', 'no embedded pck'
        size = struct.unpack('<Q', data[-12:-4])[0]
        start = len(data) - 12 - size
        while data[start:start+4] != b'GDPC':   # padding before the pck
            start += 1
    p = start + 4
    ver, ma, mi, pa, flags = struct.unpack('<5I', data[p:p+20]); p += 20
    file_base = struct.unpack('<Q', data[p:p+8])[0]; p += 8
    if ver >= 3:
        dir_off = struct.unpack('<Q', data[p:p+8])[0]; p += 8
        p = start + dir_off
    else:
        p += 64
    if flags & 1:
        raise SystemExit('encrypted directory')
    n = struct.unpack('<I', data[p:p+4])[0]; p += 4
    out = []
    for _ in range(n):
        l = struct.unpack('<I', data[p:p+4])[0]; p += 4
        out.append(data[p:p+l].rstrip(b'\0').decode('utf8')); p += l
        p += 8 + 8 + 16 + 4
    return out
if __name__ == '__main__':
    if len(sys.argv) > 2 and sys.argv[2] == "--list":
        for x in pck_files(sys.argv[1]):
            print(x)
    else:
        check(sys.argv[1])
