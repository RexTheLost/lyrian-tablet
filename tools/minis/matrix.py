"""Run every test job: the author's own suite, his regression suites, and all of ours.

usage: python tools/minis/matrix.py <prefix> [--only name,name,...] [--skip name,name,...]

Needs the same environment as check.py (GODOT, LYRIAN_MINI_PACK, LT_FIXTURES, optional LT_WORK).
Optional, for the two "character battery" jobs (they build many character files and compare):
  LT_BATTERY_IN    folder of character files for the "battery" job (ours are not shipped:
                   they are converted from a private rules spreadsheet). Without it: job skipped.
  LT_BATTERY_OLD   folder of the same characters built by an older version (optional).
  LT_EDGE_OLD      folder of tests/edge_cases built by an older version (optional).
Results: <LT_WORK>/evidence/<prefix>-<job>.log and <prefix>-matrix.json (merged with earlier
parts of the same prefix, so the matrix can be run in pieces with --only).
Exit code 0 only when every job that ran passed.
"""
import json
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
project = HERE.parents[1]
if len(sys.argv) < 2:
    sys.exit(__doc__)
prefix = sys.argv[1]
only = skip = set()
a = sys.argv[2:]
while a:
    if a[0] == "--only":
        only = set(a[1].split(","))
    elif a[0] == "--skip":
        skip = set(a[1].split(","))
    a = a[2:]
pack = os.environ.get("LYRIAN_MINI_PACK", "")
if not pack or not (Path(pack) / "pack.json").is_file():
    sys.exit("STOPPED: set LYRIAN_MINI_PACK to the parts-pack folder (the one holding pack.json)")
work = Path(os.environ.get("LT_WORK") or project.parent / "lt-work").resolve()
out = work / "evidence"
out.mkdir(parents=True, exist_ok=True)
print("parts pack:", pack, flush=True)
if not os.environ.get("LT_FIXTURES") and not (project / "saves" / "tables" / "combat-preview.json").is_file():
    print("WARNING: LT_FIXTURES is not set and saves/ has no test tables: many rules and table jobs will fail", flush=True)
battery_in, battery_old, edge_old = (os.environ.get(k, "") for k in ("LT_BATTERY_IN", "LT_BATTERY_OLD", "LT_EDGE_OLD"))

jobs = [
    # the author's own suites (his files)
    ("upstream", "run_tests", []),
    ("characters", "regress_character_patch", []),
    ("table", "regress_table_patch", [out / (prefix + "-table-files")]),
    ("remaining", "regress_remaining_patch", [out / (prefix + "-remaining-files")]),
    ("sheet-store", "regress_sheet_store_patch", [out / (prefix + "-store-files")]),
    ("creator-save", "regress_creator_save_patch", [out / (prefix + "-creator-files")]),
    ("basic", "test_basic_attack_fixes", []),
    ("class-expertise", "regress_class_expertise_patch", [out / (prefix + "-class-expertise-files")]),
    ("thrown-ranges", "test_thrown_ranges", []),
    # character batteries (build every file, record sheet and live combat numbers)
    ("edge", "battery_dump", [project / "tests/edge_cases", out / (prefix + "-edge")] + ([edge_old] if edge_old else [])),
]
if battery_in:
    jobs.append(("battery", "battery_dump", [battery_in, out / (prefix + "-battery")] + ([battery_old] if battery_old else [])))
jobs += [
    # ours
    ("loadout", "test_equipment_features", []),
    ("menu", "test_private_menu", ["--no-update-check"]),
    ("ability-gear", "test_ability_equipment", []),
    ("attacks", "regress_attack_options", []),
    ("mini-parts", "test_mini_parts", []),
    ("action-hook", "action_hook", []),
    ("templates", "e2e_templates", [pack, out / (prefix + "-templates.json")]),
    ("moves", "moves_bake", [pack, out / (prefix + "-moves.json")]),
    ("nameplates", "regress_token_nameplates", []),
    ("armor-pierce", "regress_weapon_armor_pierce", []),
    ("wand", "regress_wand_property", [out / (prefix + "-wand-files")]),
    ("class-abilities", "regress_class_ability_rules", []),
    ("weapon-groups", "regress_weapon_groups", []),
    ("hands", "regress_hands", []),
    ("conditional-cards", "regress_conditional_cards", []),
    ("inventory", "regress_inventory", []),
    ("scorpionfolk", "regress_scorpionfolk_rules", []),
    ("log-privacy", "regress_log_privacy", []),
    ("equip-on-mini", "test_equip_on_mini", [pack]),
    ("projectiles", "test_projectiles", [pack]),
    ("table-fixes", "regress_table_fixes", []),
    ("mini-sizing", "regress_mini_sizing", []),
    ("mini-colours", "regress_mini_colours", [pack]),
    ("mini-auto", "regress_mini_auto", [pack]),
    ("creator-preview", "regress_creator_preview", [pack]),
    ("mini-moves", "regress_mini_moves", [pack]),
    ("feet-on-base", "regress_feet_on_base", [pack]),
    ("recipe-file", "regress_recipe_file", [pack]),
    ("hat-fit", "regress_hat_fit", [pack]),
    ("weapon-handling", "regress_weapon_handling", [pack]),
    ("weapon-hands-2", "regress_weapon_hands_2", [pack]),
    ("edit-mini-hands", "regress_edit_mini_hands", [pack]),
    ("start-combat-window", "shot_start_combat_many", ["-", 17, 40]),   # opens a real window, off the screen
    # fixes of 2026-12-18
    ("move-preview-rise", "regress_move_preview_rise", []),
    ("rules-bugs-1218", "regress_rules_bugs_1218", []),
    ("safe-saves", "regress_safe_saves", []),
    ("host-load", "regress_host_load", []),
    ("host-keep", "shot_host_keep", [out / (prefix + "-host-keep"), "--no-update-check"]),   # opens a real window, off the screen
    ("pack-folder", "regress_pack_folder", [pack]),
    ("quit-leak", "regress_quit_leak", ["--no-update-check"]),
    ("mini-kept", "regress_mini_kept_on_sheet_write", []),
]
EXPECTED_ROWS = {"edge": 54, "battery": None}   # battery: as many rows as files given
jobs = [j for j in jobs if (not only or j[0] in only) and j[0] not in skip and (project / "tests" / (j[1] + ".gd")).is_file()]
result_file = out / (prefix + "-matrix.json")
report = json.loads(result_file.read_text(encoding="utf-8")) if result_file.is_file() else {}
for name, script, args in jobs:
    label = prefix + "-" + name
    r = subprocess.run([sys.executable, "-B", str(HERE / "check.py"), label, script, *map(str, args)],
                       cwd=project, stdout=subprocess.DEVNULL)
    log = (out / (label + ".log")).read_text(encoding="utf-8", errors="replace")
    counts = re.findall(r"(\d+) passed[,; ]+\s*(\d+) failed", log, re.I)
    diagnostics = [line for line in log.splitlines() if line.startswith(("ERROR:", "SCRIPT ERROR:"))]
    if counts:
        good, bad = map(int, counts[-1])
        ok = r.returncode == 0 and bad == 0 and good > 0
    elif name in EXPECTED_ROWS:
        summary = out / (prefix + "-" + name) / "summary.json"
        good = len(json.loads(summary.read_text(encoding="utf-8"))) if summary.is_file() else 0
        want = EXPECTED_ROWS[name] or len(list(Path(args[0]).glob("*.json")))
        ok, bad = r.returncode == 0 and good == want, None
    else:
        good = bad = None
        ok = False
    if name == "templates" and ok:
        details = json.loads((out / (prefix + "-templates.json")).read_text(encoding="utf-8"))
        ok = details["failed"] == 0 and details["passed"] == good
    if any("Node not inside tree" in line for line in log.splitlines()):
        ok = False      # an engine error even when every check passed
    report[name] = {"ok": ok, "passed_or_fixtures": good, "failed": bad, "exit": r.returncode, "diagnostics": diagnostics}
    print(name, ok, good, bad, "diagnostics", len(diagnostics), flush=True)
    result_file.write_text(json.dumps(report, indent=2), encoding="utf-8")
total = sum(v["passed_or_fixtures"] or 0 for v in report.values())
failed = sum(v["failed"] or 0 for v in report.values())
print(f"MATRIX {prefix}: {len(report)} jobs, {total} passed (fixture rows included), {failed} failed, "
      f"{sum(not v['ok'] for v in report.values())} jobs not ok")
sys.exit(0 if all(row["ok"] for jname, row in report.items() if jname in {j[0] for j in jobs}) else 1)
