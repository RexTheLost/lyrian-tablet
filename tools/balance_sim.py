"""Balance sim: real-engine 1v1 duels between equal-EXP builds, with a plain-text report.

Every tier-2 class (official 0.13.3 + data/homebrew) is built as: Human, standard stat arrays,
one tier-1 class it can follow (its prerequisite) mastered + the tier-2 class mastered = 1700 EXP,
a weapon it is proficient with and armor. Godot (tests/balance_runner.gd) fights the duels with
the game's own attack / ability / reaction code; this script plans the builds, splits the fights
over several hidden Godot processes and writes the report.

usage:
  python tools/balance_sim.py --test <classId>[,<classId>...] [--t1 <classId>,...] [--n 20]
        every tier-2 class fights the tested class(es); report: what it beats, what beats it
  python tools/balance_sim.py --test harlequin --only fencer,brawler --n 10      (a few opponents)
  python tools/balance_sim.py --gauntlet --n 10
        every tier-2 class fights a fixed panel of reference builds: a ranking of all of them
options: --jobs 6 (parallel Godot processes), --out <report.txt>, --seed 1, --max-rounds 15
The report lands in reports/balance/<name>.txt (plain text). Abilities the app can't resolve
(GM-only cards) are listed per build: the AI can't use them, so those builds fight weaker than
they would at a real table.
"""
import argparse, json, os, re, subprocess, sys, time
from pathlib import Path

GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
ROOT = Path(__file__).resolve().parent.parent
RULES = ROOT / "data" / "rules" / "0.13.3"
WORK = Path(r"D:\AI\scratch\tmp\balance")
ENV = dict(os.environ, TEMP=r"D:\AI\scratch\tmp", TMP=r"D:\AI\scratch\tmp",
           APPDATA=r"D:\AI\scratch\tmp\appdata_real")

# tier-1 class picked for "Any class mastered" by the tier-2 class's first role
ANY_T1 = {"Striker": "fighter", "Defender": "fighter", "Controller": "rogue", "Healer": "acolyte",
          "Support": "idol", "Specialist": "adventurer", "Utility": "adventurer", "Artisan": "blacksmith",
          "Gatherer": "forager"}
# when the requirement names several tier-1 classes: the most fight-ready first
T1_PREF = ["fighter", "martial-artist", "rogue", "sorcerer", "ranger", "manifestor", "mage", "vampire",
           "adventurer", "acolyte", "medic", "idol", "pierrot", "mime", "cavalier", "cultivator", "maid",
           "alchemist", "culinarian", "farmer", "forager", "miner", "carpenter", "blacksmith",
           "armorsmith", "artificer", "transmuter", "merchant"]
ROLE_OF_T1 = {"fighter": "fighter", "cavalier": "fighter", "martial-artist": "brawler", "rogue": "rogue",
              "ranger": "ranger", "sorcerer": "mage", "mage": "mage", "manifestor": "mage",
              "acolyte": "healer", "medic": "healer", "idol": "face", "pierrot": "rogue", "mime": "rogue",
              "vampire": "fighter", "adventurer": "fighter", "cultivator": "brawler"}
# main-stat priority (5/4/4/3 array, Heart / Soul picks) by the tier-2 class's first role
MAIN_BY_ROLE = {"Striker": ["focus", "power", "agility", "toughness"],
                "Defender": ["toughness", "focus", "power", "agility"],
                "Controller": ["focus", "agility", "power", "toughness"],
                "Healer": ["focus", "toughness", "agility", "power"],
                "Support": ["focus", "agility", "toughness", "power"],
                "Specialist": ["focus", "power", "agility", "toughness"]}
# weapon wanted when the requirement text names a group
WEAPON_WORDS = [("katana", "katana--one-handed-", "Katanas"), ("bow", "bow--two-handed-", "Bows"),
                ("crossbow", "crossbow--two-handed-", "Crossbows"), ("musket", "musket--two-handed-", "Firearms"),
                ("gun", "pistol--one-handed-", "Firearms"), ("pistol", "pistol--one-handed-", "Firearms"),
                ("scythe", "scythe--two-handed-", "Scythes"), ("lance", "lance--one-handed-", "Lances"),
                ("polearm", "polearm--two-handed-", "Polearms"), ("shield", "longsword--one-handed-two-handed-", "Longswords"),
                ("two-handed", "heavy-blade--two-handed-", "Heavy Blades"), ("throwing", "thrown--one-handed-", "Thrown"),
                ("thrown", "thrown--one-handed-", "Thrown"), ("light sword", "light-sword--one-handed-", "Light Swords"),
                ("whip", "whip--one-handed-", "Whips"), ("dueling", "dueling-weapon--one-handed-", "Dueling Weapons")]
GAUNTLET = ["fencer", "brawler", "venomblade", "iai-style", "priest", "aeromancer", "bard", "shield-paladin",
            "curse-knight", "tavern-brawler"]


def load(name):
    return json.load(open(RULES / name, encoding="utf-8"))


def homebrew(name):
    p = ROOT / "data" / "homebrew" / name
    return json.load(open(p, encoding="utf-8")) if p.exists() else []


def strip(h):
    return re.sub(r"<[^>]+>", " ", h or "").strip()


def classes():
    out = {}
    for c in load("classes.json") + homebrew("classes.json"):
        out[c["classId"]] = c
    return out


def plan(cid, cls):
    """The build for tier-2 (or tier-3) class `cid`: tier-1 class, AutoBuilder role, stats, weapon."""
    c = cls[cid]
    req = (c.get("requirements_text") or strip(c.get("requirements", ""))).lower()
    t1s = {k: v for k, v in cls.items() if str(v.get("tier")) == "1"}
    named = [k for k, v in t1s.items() if re.search(r"\b" + re.escape(v["name"].lower()) + r"\b", req)]
    named.sort(key=lambda k: T1_PREF.index(k) if k in T1_PREF else 99)
    if named:
        t1 = named[0]
    elif "spell" in req or "mastered" in req and any(e in req for e in ("fire", "frost", "wind", "water", "earth", "lightning", "holy", "dark", "arcane")):
        t1 = "sorcerer"
    else:
        t1 = ANY_T1.get(c.get("role1") or "Striker", "fighter")
    spec = {"t1": t1, "t2": cid, "role": ROLE_OF_T1.get(t1, "fighter"),
            "main": MAIN_BY_ROLE.get(c.get("role1") or "Striker", MAIN_BY_ROLE["Striker"])}
    for word, item, group in WEAPON_WORDS:
        if word in req:
            spec["weapon"], spec["groups"] = item, [group]
            break
    return spec


def run_batches(builds, fights, jobs, seed, max_rounds, tag):
    WORK.mkdir(parents=True, exist_ok=True)
    chunks = [fights[i::jobs] for i in range(jobs)]
    procs = []
    for i, ch in enumerate(chunks):
        if not ch:
            continue
        job = WORK / f"{tag}_job{i}.json"
        out = WORK / f"{tag}_out{i}.json"
        if out.exists():
            out.unlink()
        used = {k for f in ch for k in f[:2]}
        job.write_text(json.dumps({"seed": seed + i, "max_rounds": max_rounds,
                                   "builds": {k: v for k, v in builds.items() if k in used},
                                   "fights": ch}), encoding="utf-8")
        log = open(WORK / f"{tag}_log{i}.txt", "w", encoding="utf-8")
        procs.append((subprocess.Popen([GODOT, "--headless", "--fixed-fps", "1000", "--path", str(ROOT),
                                        "--script", "res://tests/balance_runner.gd", "--", str(job), str(out)],
                                       stdout=log, stderr=subprocess.STDOUT, env=ENV,
                                       creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)), out, log, len(ch)))
    total = sum(p[3] for p in procs)
    t0 = time.time()
    while any(p[0].poll() is None for p in procs):
        time.sleep(10)
        done = 0
        for p in procs:
            try:
                done += open(p[2].name, encoding="utf-8", errors="replace").read().count("FIGHT ")
            except OSError:
                pass
        print(f"  {done}/{total} matchups, {time.time() - t0:.0f}s", flush=True)
    results, info, errors = [], {}, []
    for p in procs:
        p[2].close()
        if not p[1].exists():
            errors.append(f"a Godot batch crashed (see {p[2].name})")
            continue
        d = json.loads(p[1].read_text(encoding="utf-8"))
        results += d["results"]
        info.update(d["builds"])
    for p in procs:
        txt = open(p[2].name, encoding="utf-8", errors="replace").read()
        errors += sorted({l.strip() for l in txt.splitlines() if "SCRIPT ERROR" in l})[:20]
    return results, info, errors


def label(cls, key):
    t1, t2 = key.split(">")
    return f"{cls[t1]['name']} > {cls[t2]['name']}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--test", default="")
    ap.add_argument("--t1", default="", help="tier-1 classes for the tested class (one build each)")
    ap.add_argument("--only", default="", help="opponent tier-2 classIds (default: all)")
    ap.add_argument("--gauntlet", action="store_true")
    ap.add_argument("--n", type=int, default=20)
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--max-rounds", type=int, default=15)
    ap.add_argument("--out", default="")
    ap.add_argument("--effects", default="", help="json of ability_effects entries that replace the real ones (test variants)")
    a = ap.parse_args()
    if a.effects:
        ENV["BAL_EFFECTS"] = os.path.abspath(a.effects)
    cls = classes()
    tier2 = sorted(k for k, v in cls.items() if str(v.get("tier")) == "2" and not v.get("homebrew"))
    if a.only:
        tier2 = [k for k in a.only.split(",") if k in cls]
    builds, fights = {}, []
    tested = []
    if a.test:
        for cid in a.test.split(","):
            if cid not in cls:
                sys.exit(f"no class {cid}")
            base = plan(cid, cls)
            for t1 in (a.t1.split(",") if a.t1 else [base["t1"]]):
                b = dict(base, t1=t1, role=ROLE_OF_T1.get(t1, base["role"]))
                key = f"{t1}>{cid}"
                builds[key] = b
                tested.append(key)
        for o in tier2:
            if o in a.test.split(","):
                continue
            ob = plan(o, cls)
            okey = f"{ob['t1']}>{o}"
            builds[okey] = ob
            for tk in tested:
                fights.append([tk, okey, a.n])
        name = a.out or f"{a.test.replace(',', '_')}_vs_tier2"
    elif a.gauntlet:
        panel = [g for g in GAUNTLET if g in cls]
        for o in sorted(set(tier2) | set(panel)):
            ob = plan(o, cls)
            builds[f"{ob['t1']}>{o}"] = ob
        pkeys = [k for k in builds if k.split(">")[1] in panel]
        for k in builds:
            for pk in pkeys:
                if k != pk:
                    fights.append([k, pk, a.n])
        tested = list(builds)
        name = a.out or "gauntlet"
    else:
        sys.exit(__doc__)
    print(f"{len(builds)} builds, {len(fights)} matchups x {a.n} fights, {a.jobs} Godot processes")
    results, info, errors = run_batches(builds, fights, a.jobs, a.seed, a.max_rounds, name)
    report(name, cls, builds, tested, results, info, errors, a, gauntlet=a.gauntlet)


def report(name, cls, builds, tested, results, info, errors, a, gauntlet=False):
    out = ROOT / "reports" / "balance"
    out.mkdir(parents=True, exist_ok=True)
    path = out / (name + ".txt")
    L = []
    L.append(f"BALANCE REPORT: {name}")
    L.append(f"{time.strftime('%Y-%m-%d %H:%M')}  real-engine 1v1 duels, {a.n} fights per matchup, "
             f"start 20 ft apart, up to {a.max_rounds} rounds (then the side with more HP share wins)")
    L.append("Builds: Human, standard arrays, a tier-1 class mastered + the tier-2 class mastered (1700 EXP),")
    L.append("a proficient weapon and armor, no breakthroughs, no items. AI: full turns, best value per AP;")
    L.append("reactions picked by the game's own automatic rule (after seeing the roll).")
    L.append("")
    # per build: wins / games
    score = {}
    for r in results:
        for k, w, l in ((r["a"], r["a_wins"], r["b_wins"]), (r["b"], r["b_wins"], r["a_wins"])):
            s = score.setdefault(k, [0, 0, 0])
            s[0] += w
            s[1] += r["n"]
    if not gauntlet:
        for tk in tested:
            rows = [r for r in results if r["a"] == tk]
            rows.sort(key=lambda r: -r["a_wins"] / max(1, r["n"]))
            tot = sum(r["a_wins"] for r in rows)
            games = sum(r["n"] for r in rows)
            L.append("=" * 78)
            L.append(f"{label(cls, tk)}: won {tot}/{games} = {100 * tot / max(1, games):.0f}% against {len(rows)} tier-2 builds")
            beaten = sum(1 for r in rows if r["a_wins"] / r["n"] > 0.5)
            L.append(f"  wins more than half its fights against {beaten} of {len(rows)} builds")
            stomps = [r for r in rows if r["a_wins"] / r["n"] >= 0.9]
            losses = [r for r in rows if r["a_wins"] / r["n"] <= 0.1]
            L.append(f"  stomps (90%+): {len(stomps)}   gets stomped (10% or less): {len(losses)}")
            L.append("")
            L.append(f"  {'opponent':44} {'win':>5}  {'avg rounds':>10}  {'its HP left':>11}")
            for r in rows:
                L.append(f"  {label(cls, r['b'])[:44]:44} {100 * r['a_wins'] / r['n']:4.0f}%  {r['rounds']:10.1f}  {100 * max(0, r['a_hp']):10.0f}%")
            L.append("")
    else:
        L.append("=" * 78)
        L.append("RANKING (win share against the reference panel)")
        rank = sorted(score.items(), key=lambda kv: -kv[1][0] / max(1, kv[1][1]))
        for i, (k, s) in enumerate(rank, 1):
            L.append(f"  {i:3}. {label(cls, k)[:46]:46} {100 * s[0] / max(1, s[1]):4.0f}%")
        L.append("")
    L.append("=" * 78)
    L.append("BUILD NOTES (abilities the app can't resolve are GM-only cards: the AI never uses them)")
    for k in tested + sorted(set(builds) - set(tested)):
        i = info.get(k, {})
        if not i:
            continue
        gm = i.get("gm_only", [])
        L.append(f"  {label(cls, k)}: HP {i.get('max_hp')}, " + ", ".join(f"{s[:3]} {v}" for s, v in i.get("main", {}).items())
                 + (f"; GM-only: {', '.join(gm)}" if gm else ""))
        for e in i.get("errors", []):
            L.append(f"      build issue: {e}")
    if errors:
        L.append("")
        L.append("ENGINE ERRORS DURING THE RUN")
        L += ["  " + e for e in errors]
    path.write_text("\r\n".join(L) + "\r\n", encoding="utf-8")
    print("report:", path)


if __name__ == "__main__":
    main()
