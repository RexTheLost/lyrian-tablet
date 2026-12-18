"""Import the Angel's Sword RPG rules into versioned game data.

Opens the official rules site (rpg.angelssword.com) in a hidden Edge window, visits the pages a
reader would, and records the data those pages receive. Writes:

    data/rules/<version>/raw/<endpoint>.json   exactly what the site sent
    data/rules/<version>/<collection>.json     cleaned: base64 text decoded to html + plain text,
                                               class / monster details merged in
    data/rules/<version>/manifest.json         counts, source, time
    data/rules/diff_<old>_to_<new>.txt         what changed since the previous imported version

Usage:
    python tools/import_rules.py               import the latest version if it is new
    python tools/import_rules.py --force       re-import even if that version is already here
    python tools/import_rules.py --version 0.13.2
    python tools/import_rules.py --diff 0.13.2 0.13.3     only write a diff report
    python tools/import_rules.py --fill        fetch only the pages missing from the newest import
    python tools/import_rules.py --paste classes pasted.json   store a pasted copy of a raw
                                               endpoint for the latest imported version, then rebuild

It goes slowly (one page at a time with a pause) and loads each shared file only once.
"""
import argparse, base64, binascii, html, json, re, sys, time
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RULES = ROOT / "data" / "rules"
SITE = "https://rpg.angelssword.com/game"
API = "api.angelssword.com/ttrpg/"
SECTIONS = ["latest-update", "rulebook", "settings-guide", "keywords", "races", "classes",
            "abilities", "breakthroughs", "items", "monsters", "monster-abilities"]
PAUSE = 1.0  # seconds between page visits

# ---------------------------------------------------------------- text helpers

B64 = re.compile(r"^[A-Za-z0-9+/]+={0,2}$")


def decode_b64(s):
    """Return decoded text if s is base64-encoded text, else None."""
    # short values only when padded ("LQ==" is "-"): plain words like "None" are valid base64 too
    if not isinstance(s, str) or len(s) < 4 or len(s) % 4 or not B64.match(s) or (len(s) < 8 and not s.endswith("=")):
        return None
    try:
        t = base64.b64decode(s, validate=True).decode("utf-8")
    except (binascii.Error, UnicodeDecodeError):
        return None
    printable = sum(c.isprintable() or c in "\n\r\t" for c in t)
    return t if t and printable / len(t) > 0.97 else None


def html_to_text(h):
    h = re.sub(r"(?i)<br\s*/?>", "\n", h)
    h = re.sub(r"(?i)</(p|div|h[1-6]|li|tr|table|ul|ol)>", "\n", h)
    h = re.sub(r"(?i)<li[^>]*>", "- ", h)
    h = re.sub(r"(?i)</t[dh]>", " | ", h)
    h = re.sub(r"<[^>]+>", "", h)
    h = html.unescape(h).replace("\xa0", " ")
    h = re.sub(r"[ \t]+", " ", h)
    return re.sub(r"\n\s*\n+", "\n\n", h).strip()


def clean(obj):
    """Decode base64 strings recursively. A decoded field 'x' becomes x (html/text) + x_text."""
    if isinstance(obj, list):
        return [clean(v) for v in obj]
    if not isinstance(obj, dict):
        return obj
    out = {}
    for k, v in obj.items():
        d = decode_b64(v)
        if d is not None:
            out[k] = d
            if "<" in d:
                out[k + "_text"] = html_to_text(d)
        else:
            out[k] = clean(v)
    return out


# ---------------------------------------------------------------- capture

def endpoint_name(url):
    path = url.split(API, 1)[1].split("?", 1)[0]
    parts = path.split("/")
    if parts and re.match(r"^\d+\.\d+", parts[0]):
        parts = parts[1:]
    return "_".join(parts)  # e.g. classes, class_abjurer, true-abilities_summary


def capture(version_wanted=None, skip=(), prefill=None, log=print):
    """prefill: raw endpoints already on disk for this version (--fill): pages whose data is
    already there are not visited, and shared files are answered from it."""
    from playwright.sync_api import sync_playwright

    raw, failed = dict(prefill or {}), []
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge", headless=True)
        page = browser.new_page()

        def on_response(resp):
            if API in resp.url and resp.request.method == "GET":
                try:
                    if resp.status == 200:
                        raw.setdefault(endpoint_name(resp.url), json.loads(resp.body()))
                except Exception as e:  # noqa: BLE001
                    log(f"   could not read {resp.url}: {e}")

        def on_route(route):
            # A shared file already captured is not fetched again: answer from what we have.
            u = route.request.url
            name = endpoint_name(u) if API in u else None
            if name and name in raw and name != "version_list":
                route.fulfill(status=200, content_type="application/json",
                              body=json.dumps(raw[name]))
            else:
                route.continue_()

        page.on("response", on_response)
        page.route(f"**/{API}**", on_route)

        def visit(path):
            for attempt in range(2):
                try:
                    page.goto(f"{SITE}/{path}", wait_until="networkidle", timeout=60000)
                    time.sleep(PAUSE)
                    return True
                except Exception as e:  # noqa: BLE001
                    log(f"   retry {path}: {e.__class__.__name__}")
                    time.sleep(5)
            failed.append(path)
            return False

        visit("latest/rulebook")
        latest = page.url.rstrip("/").split("/game/")[1].split("/")[0]
        version = version_wanted or latest
        log(f"latest version on site: {latest}; importing {version}")
        if version in skip:
            browser.close()
            return version, latest, {}, []
        if version_wanted and version_wanted != latest and not prefill:
            raw.clear()

        for s in SECTIONS:
            log(f"  section {s}")
            visit(f"{version}/{s}")

        def detail_pages(label, items, key, endpoint, path):
            todo = [x for x in items if f"{endpoint}_{x[key]}" not in raw]
            for i, x in enumerate(todo, 1):
                if i % 25 == 0 or i == len(todo):
                    log(f"  {label} pages {i}/{len(todo)}")
                visit(f"{version}/{path}/{x[key]}")

        detail_pages("race", raw.get("primary-races") or [], "primaryRaceId", "primary-race",
                     "races/primary")
        # sub-race pages: traits II and III (Horse Body, Own Mount...) are only in the detail data
        detail_pages("sub-race", raw.get("ancestries") or [], "ancestryId", "ancestry", "races/secondary")
        detail_pages("class", raw.get("classes") or [], "classId", "class", "classes")
        detail_pages("monster", raw.get("monsters") or [], "monsterId", "monster", "monsters")
        detail_pages("item", raw.get("items") or [], "itemId", "item", "items")
        browser.close()
    return version, latest, raw, failed


# ---------------------------------------------------------------- build clean collections

def build(vdir, log=print):
    raw = {f.stem: json.loads(f.read_text(encoding="utf-8")) for f in (vdir / "raw").glob("*.json")}
    out = {}

    def coll(name, key=None):
        v = raw.get(key or name)
        if v is None:
            log(f"   missing raw endpoint: {key or name}")
        return clean(v) if v is not None else None

    out["keywords"] = coll("keywords")
    races = []
    for r in clean(raw.get("primary-races") or []):
        d = raw.get(f"primary-race_{r['primaryRaceId']}")
        if d is None:
            log(f"   race detail missing: {r['primaryRaceId']}")
        races.append({**r, **clean(d)} if d else {**r, "_detail_missing": True})
    out["primary_races"] = races
    ancs = []
    for a in clean(raw.get("ancestries") or []):
        d = raw.get(f"ancestry_{a['ancestryId']}")
        if d is None:
            log(f"   sub-race detail missing: {a['ancestryId']}")
        ancs.append({**a, **clean(d)} if d else {**a, "_detail_missing": True})
    out["ancestries"] = ancs
    out["key_abilities"] = coll("key-abilities")
    out["abilities"] = coll("true-abilities")
    out["breakthroughs"] = coll("breakthroughs")
    items = []
    for it in clean(raw.get("items") or []):
        d = raw.get(f"item_{it['itemId']}")
        if d is None:
            log(f"   item detail missing: {it['itemId']}")
        items.append({**it, **clean(d)} if d else {**it, "_detail_missing": True})
    out["items"] = items
    out["monster_abilities"] = coll("monsters-abilities")
    out["monster_actions"] = coll("monsters-active-actions")
    out["monster_ability_lists"] = coll("monsters-abilities-lists")
    out["monster_action_lists"] = coll("monsters-active-actions-lists")

    # classes: list entry + its detail page
    classes = []
    for c in clean(raw.get("classes") or []):
        d = raw.get(f"class_{c['classId']}")
        if d is None:
            log(f"   class detail missing: {c['classId']}")
        classes.append({**c, **clean(d)} if d else {**c, "_detail_missing": True})
    out["classes"] = classes

    monsters = []
    for m in clean(raw.get("monsters") or []):
        d = raw.get(f"monster_{m['monsterId']}")
        if d is None:
            log(f"   monster detail missing: {m['monsterId']}")
        monsters.append({**m, **clean(d)} if d else {**m, "_detail_missing": True})
    out["monsters"] = monsters

    for name, key in [("rulebook", "rulebook"), ("settings_guide", "settings-guide"),
                      ("patch_notes", "patch-notes")]:
        v = raw.get(key)
        if v is None:
            log(f"   missing raw endpoint: {key}")
            continue
        h = decode_b64(v.get("content", "")) or v.get("content", "")
        (vdir / f"{name}.html").write_text(h, encoding="utf-8")
        (vdir / f"{name}.txt").write_text(html_to_text(h), encoding="utf-8")

    counts = {}
    for name, data in out.items():
        if data is None:
            continue
        (vdir / f"{name}.json").write_text(json.dumps(data, ensure_ascii=False, indent=1),
                                           encoding="utf-8")
        counts[name] = len(data) if isinstance(data, list) else 1
    return counts


# ---------------------------------------------------------------- diff report

DIFF_SETS = [("classes", "classId"), ("abilities", "trueAbilityId"),
             ("key_abilities", "abilityId"), ("breakthroughs", "breakthroughId"),
             ("items", "itemId"), ("keywords", "keywordId"), ("ancestries", "ancestryId"),
             ("primary_races", "primaryRaceId"), ("monsters", "monsterId"),
             ("monster_abilities", "monsterAbilityId"),
             ("monster_actions", "monsterActiveActionsId")]
IGNORE = {"id", "indexId", "imageSmUrl", "imageLgUrl", "imageAlignment"}


def load(vdir, name):
    f = vdir / f"{name}.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else []


def short(v, n=90):
    s = re.sub(r"\s+", " ", str(v))
    return s if len(s) <= n else s[:n] + "..."


def diff(old, new):
    a_dir, b_dir = RULES / old, RULES / new
    lines = [f"Angel's Sword rules: changes from {old} to {new}",
             f"written {datetime.now().strftime('%Y-%m-%d %H:%M')}", ""]
    for name, key in DIFF_SETS:
        a = {x.get(key) or x.get("name"): x for x in load(a_dir, name)}
        b = {x.get(key) or x.get("name"): x for x in load(b_dir, name)}
        added = sorted(set(b) - set(a))
        removed = sorted(set(a) - set(b))
        changed = []
        for k in sorted(set(a) & set(b)):
            fields = [f for f in sorted(set(a[k]) | set(b[k]))
                      if f not in IGNORE and not f.endswith("_text") and a[k].get(f) != b[k].get(f)]
            if fields:
                changed.append((k, fields))
        lines.append(f"== {name}: {len(added)} new, {len(removed)} removed, {len(changed)} changed")
        for k in added:
            lines.append(f"  + {b[k].get('name', k)}")
        for k in removed:
            lines.append(f"  - {a[k].get('name', k)}")
        for k, fields in changed:
            lines.append(f"  * {b[k].get('name', k)}")
            for f in fields:
                fa = a[k].get(f + "_text", a[k].get(f))
                fb = b[k].get(f + "_text", b[k].get(f))
                lines.append(f"      {f}: {short(fa)}")
                lines.append(f"        -> {short(fb)}")
        lines.append("")
    for doc in ["rulebook", "settings_guide"]:
        ta, tb = a_dir / f"{doc}.txt", b_dir / f"{doc}.txt"
        if ta.exists() and tb.exists():
            import difflib
            d = list(difflib.unified_diff(ta.read_text(encoding="utf-8").splitlines(),
                                          tb.read_text(encoding="utf-8").splitlines(),
                                          lineterm="", n=0))
            lines.append(f"== {doc}: {sum(1 for x in d if x[:1] in '+-' and x[:3] not in ('+++', '---'))} lines changed")
            lines += ["  " + x for x in d[2:400]]
            lines.append("")
    out = RULES / f"diff_{old}_to_{new}.txt"
    out.write_text("\n".join(lines), encoding="utf-8")
    return out


def versions_here():
    def key(v):
        return tuple(int(x) for x in re.findall(r"\d+", v))
    return sorted((d.name for d in RULES.iterdir() if (d / "manifest.json").exists()), key=key) \
        if RULES.exists() else []


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--version")
    ap.add_argument("--diff", nargs=2, metavar=("OLD", "NEW"))
    ap.add_argument("--paste", nargs=2, metavar=("ENDPOINT", "FILE"))
    ap.add_argument("--fill", action="store_true",
                    help="re-visit the version already here and fetch only pages whose data is missing")
    args = ap.parse_args()
    RULES.mkdir(parents=True, exist_ok=True)

    if args.diff:
        print("wrote", diff(*args.diff))
        return
    if args.paste:
        v = args.version or (versions_here() or [None])[-1]
        if not v:
            sys.exit("no imported version to paste into; pass --version")
        vdir = RULES / v
        (vdir / "raw").mkdir(parents=True, exist_ok=True)
        data = json.loads(Path(args.paste[1]).read_text(encoding="utf-8"))
        (vdir / "raw" / f"{args.paste[0]}.json").write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        counts = build(vdir)
        print(f"stored {args.paste[0]} in {v} and rebuilt: {counts}")
        return

    have = versions_here()
    if args.version and args.version in have and not args.force:
        print(f"{args.version} is already imported (use --force to redo)")
        return

    t0 = time.time()
    prefill = None
    if args.fill:
        v = args.version or (have or [None])[-1]
        if not v:
            sys.exit("nothing imported yet to fill")
        args.version, args.force = v, True
        prefill = {f.stem: json.loads(f.read_text(encoding="utf-8"))
                   for f in (RULES / v / "raw").glob("*.json") if f.stem != "version_list"}
    version, latest, raw, failed = capture(args.version, () if args.force else have, prefill)
    if not args.version and version in have and not args.force:
        print(f"{version} is already imported; nothing to do (use --force to redo)")
        return
    if not raw.get("classes"):
        sys.exit("the site sent no class data; nothing written. Try again, or paste the data.")

    vdir = RULES / version
    (vdir / "raw").mkdir(parents=True, exist_ok=True)
    for name, data in raw.items():
        (vdir / "raw" / f"{name}.json").write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    counts = build(vdir)
    manifest = {"version": version, "latest_on_site": latest, "source": "https://rpg.angelssword.com",
                "imported": datetime.now(timezone.utc).isoformat(timespec="seconds"),
                "seconds": round(time.time() - t0), "counts": counts,
                "raw_endpoints": len(raw), "failed_pages": failed}
    (vdir / "manifest.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8")
    print(json.dumps(manifest, indent=1))

    older = [v for v in versions_here() if v != version]
    if older and not args.fill:
        print("wrote", diff(older[-1], version))
    if failed:
        print(f"{len(failed)} pages failed; re-run with --force, or paste them with --paste")
    # the official item pictures (assets/items/<version>/), shown in the creator, shop and sheet
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import fetch_item_images
    got, skipped, bad = fetch_item_images.fetch(version)
    print(f"item pictures: {got} new, {skipped} already there, {len(bad)} failed")


if __name__ == "__main__":
    main()
