#!/usr/bin/env python3
"""Attack frame data gate (roadmap Phase 5, ADR 0033): drives `tools/framedata rows` (every row 1..53 of sim.ATTACKS), compares the
Jin_TK8 rows with assets/moves/reference/jin_tk8.json, audits the punish floor, writes docs/systems/framedata.md.

  python3 scripts/framedata_attacks.py            # write docs/systems/framedata.md, exit 1 on an UNEXPLAINED deviation
  python3 scripts/framedata_attacks.py --check    # same, but do not write; exit 1 if the committed page is stale too
  python3 scripts/framedata_attacks.py --stdout

A deviation is a (row, field) where our number differs from the reference. It is allowed only by an entry of
assets/moves/reference/deviations.json with a concrete reason and a phase / source (see validate_allow). Stale entries fail too.
"""
import json
import re
import subprocess
import sys

from common import *  # noqa


def _tidy(text):
    """Collapse runs of blank lines and end with one newline, so generated pages pass markdownlint (MD012) as written."""
    return re.sub(r"\n{3,}", "\n\n", text).rstrip("\n") + "\n"

REF = ROOT / "assets" / "moves" / "reference" / "jin_tk8.json"
ALLOW = ROOT / "assets" / "moves" / "reference" / "deviations.json"
DOC = ROOT / "docs" / "systems" / "framedata.md"

GENERIC = {"", "misc", "todo", "tbd", "n/a", "na", "none", "other", "various", "fixme", "wip", "see above", "same", "ok", "differs", "placeholder", "deferred", "later"}
# a reason must name where the difference comes from: a phase, a source tag or a design rule
ANCHOR = re.compile(r"(Phase\s*\d+|Placeholder|Graybox|archetype|ADR\s*\d{4}|user decision|Jin_TK8 reference)", re.I)
PHASES = {"5", "6", "7", "8", "9", "10", "11", "12", "13", "archetype", "placeholder", "adr", "n/a"}


def validate_allow(entries):
    """Returns a list of problems with the allow-list itself (empty = disciplined)."""
    bad = []
    seen = set()
    for i, e in enumerate(entries):
        tag = f"entry {i} (row {e.get('row')}, {e.get('field')})"
        for k in ("row", "field", "ours", "ref", "reason", "phase"):
            if k not in e:
                bad.append(f"{tag}: missing key {k!r}")
        reason = str(e.get("reason", "")).strip()
        if reason.lower().strip(" .") in GENERIC:
            bad.append(f"{tag}: generic reason {reason!r}")
        if len(reason) < 25:
            bad.append(f"{tag}: reason shorter than 25 characters ({reason!r})")
        if not ANCHOR.search(reason):
            bad.append(f"{tag}: reason names no phase, source tag, ADR or design rule ({reason!r})")
        if str(e.get("phase", "")).strip().lower() in ("", "?", "tbd"):
            bad.append(f"{tag}: empty phase")
        key = (e.get("row"), e.get("field"))
        if key in seen:
            bad.append(f"{tag}: duplicate entry")
        seen.add(key)
    return bad


def rows_from_tool():
    exe = ROOT / "bin" / ("framedata.exe" if OS == "Windows" else "framedata")
    run(["odin", "build", "tools/framedata", f"-out:{exe}", "-vet", "-strict-style"], cwd=ROOT)
    out = subprocess.run([str(exe), "rows"], capture_output=True, text=True, cwd=ROOT, check=True).stdout
    lines = out.strip("\n").split("\n")
    cols = lines[0].split("\t")
    rows = []
    for ln in lines[1:]:
        r = dict(zip(cols, ln.split("\t")))
        for k in ("id", "startup", "own_startup", "active", "recovery", "total", "blockstun", "hitstun", "ch_hitstun", "adv_block", "adv_hit", "adv_ch", "crush_from", "crush_until"):
            r[k] = int(r[k])
        r["homing"] = r["homing"] == "true"
        rows.append(r)
    return rows


def norm_input(s):
    return s.replace("d/f", "df").replace("d/b", "db")


def ints(s):
    return [int(x) for x in re.findall(r"[+-]?\d+", s or "")]


def first_signed(s):
    m = re.search(r"[+-]\d+", s or "")
    return int(m.group(0)) if m else None


def ref_index():
    d = json.loads(REF.read_text())
    idx = {}
    for m in d["sections"]["attacks"]["moves"]:
        idx[m["input"]] = m
    return idx


def deviations(rows, ref):
    """Every difference between a Jin_TK8 row and its reference row: list of dicts (row, field, ours, ref, note)."""
    out = []
    compared = 0
    for r in rows:
        if r["source"] != "Jin_TK8" or r["kind"] in ("wake", "graybox"):
            continue
        ref_in = norm_input(r["input"])
        m = ref.get(ref_in)
        if m is None:
            out.append(dict(row=r["id"], field="reference", ours=r["input"], ref="none", note="no reference row with this input"))
            continue
        compared += 1
        su = ints(m["startup"])
        if not (min(su) <= r["startup"] <= max(su)):
            out.append(dict(row=r["id"], field="startup", ours=str(r["startup"]), ref=m["startup"]))
        rb = first_signed(m["on_block"])
        if rb != r["adv_block"]:
            out.append(dict(row=r["id"], field="block", ours=f"{r['adv_block']:+d}", ref=m["on_block"]))
        hit_txt = m["on_hit"].split(" CH")[0]
        rh = first_signed(hit_txt)
        if rh != r["adv_hit"]:
            out.append(dict(row=r["id"], field="hit", ours=f"{r['adv_hit']:+d}", ref=hit_txt))
        launch_hit = re.search(r"\d[ad]\b", hit_txt) is not None
        if launch_hit and "Launches_On_Hit" not in r["flags"]:
            out.append(dict(row=r["id"], field="hit_launch", ours="no launch flag", ref=hit_txt))
        ch = m.get("on_ch")
        if ch:
            launch_ch = re.search(r"\d[ad]\b", ch) is not None
            if launch_ch:
                if "Launches_On_CH" not in r["flags"] and "Launches_On_Hit" not in r["flags"]:
                    out.append(dict(row=r["id"], field="ch_launch", ours="no launch flag", ref=ch))
            elif first_signed(ch) != r["adv_ch"]:
                out.append(dict(row=r["id"], field="ch", ours=f"{r['adv_ch']:+d}", ref=ch))
        elif r["adv_ch"] != r["adv_hit"]:
            out.append(dict(row=r["id"], field="ch", ours=f"{r['adv_ch']:+d}", ref="none"))
        ref_levels = "/".join(m["hit_levels"])
        if ref_levels != r["levels"]:
            out.append(dict(row=r["id"], field="levels", ours=r["levels"], ref=ref_levels))
    return out, compared


def split_deviations(devs, allow):
    by = {(e["row"], e["field"]): e for e in allow}
    explained, unexplained, used = [], [], set()
    for d in devs:
        e = by.get((d["row"], d["field"]))
        if e and str(e["ours"]) == d["ours"] and str(e["ref"]) == d["ref"]:
            explained.append((d, e))
            used.add((d["row"], d["field"]))
        else:
            unexplained.append(d)
    stale = [e for e in allow if (e["row"], e["field"]) not in used]
    return explained, unexplained, stale


def floor_class(adv):
    if adv >= -9:
        return "safe"
    if adv >= -14:
        return "i10 punish"
    return "launch punish"


def punish_notes(rows):
    """Per row the punish class of the BLOCK advantage. The sim proves -10 punished / -9 safe by an i10 (tests p1 / p5)."""
    return [(r, floor_class(r["adv_block"])) for r in rows if r["kind"] not in ("wake", "graybox")]


def render(rows, ref, allow):
    devs, compared = deviations(rows, ref)
    explained, unexplained, stale = split_deviations(devs, allow)
    L = []
    w = L.append
    w("# Attack frame data (generated)\n")
    w("> **Generated by `make framedata` (`scripts/framedata_attacks.py`, rows from `tools/framedata rows`, the real `sim.ATTACKS` table). Do not edit by hand.** Frames are Tekken numbering (the entry step is frame 1). The numbers are proved against the real sim by `make framedata` (movement.md section 10.6, 0 FAIL) and by the tests `p0`..`p5`, `xphase`. The reference is `assets/moves/reference/jin_tk8.json`; our fighters are the Filipino roster and every number is an archetype default (roadmap lock-in 5). Gate and rules: [ADR 0033](../decisions/0033-attack-verification-gate.md).\n")
    move_rows = [r for r in rows if r["kind"] not in ("wake",)]
    w(f"{len(rows)} rows in `sim.ATTACKS` (1 to {len(rows)}): {len(move_rows)} move rows (4 wake rows 5..8 are started by the knockdown chain, never by a press), {sum(1 for r in rows if r['kind'] == 'link')} string links, {sum(1 for r in rows if r['kind'] == 'chord')} chords, 1 graybox Absolute. Jin_TK8 rows compared with the reference: {compared}. Deviations: {len(devs)} found, {len(explained)} explained, {len(unexplained)} UNEXPLAINED, {len(stale)} stale allow-list entries.\n")
    w("## 1. Every row\n")
    w("Columns: `st` = startup of the string from its first press (a link row's own startup, counted from the link press, is `own`); `act` active; `rec` recovery; `blk` / `hit` / `CH` = advantage on block / hit / counter-hit (from the stun columns, `sim.frame_advantage`); `hit level(s)` = every hit of the string; `crush` = the attacker's own high-crush window (`cs`, frames) and `js` (jump / low crush, none built, Phase 6); `homing` = tracks a sidestep (one side, Phase 8 makes it symmetric); `links` = branches `row@from-until:dir`; `flags` = declared flags (launches are Phase 10); `src` = source tag.\n")
    w("| Row | Input | Level(s) | st | own | act | rec | blk | hit | CH | crush (cs) | js | homing | links | flags | src |")
    w("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for r in rows:
        if r["kind"] == "wake":
            blk, hit, chv = f"{r['adv_block']:+d}", f"{r['adv_hit']:+d}", "-"
        elif r["kind"] == "graybox":
            blk, hit, chv = "unblockable", "knockdown", "-"
        else:
            blk, hit = f"{r['adv_block']:+d}", f"{r['adv_hit']:+d}"
            chv = f"{r['adv_ch']:+d}" if r["adv_ch"] != r["adv_hit"] else "= hit"
        crush = f"{r['crush_from']}..{r['crush_until']}" if r["crush_from"] else "-"
        w(f"| {r['id']} | {r['input']} | {r['levels']} | {r['startup']} | {r['own_startup']} | {r['active']} | {r['recovery']} | {blk} | {hit} | {chv} | {crush} | none | {'yes' if r['homing'] else '-'} | {r['links']} | {r['flags']} | {r['source']} |")
    w("")
    w("## 2. Deviations from the Jin reference (Jin_TK8 rows)\n")
    w("Fields compared: `startup` (our string startup must lie in the reference range), `block`, `hit`, `ch` (counter-hit; a reference CH that is a launch `a` / `d` needs a `Launches_On_*` flag instead of a number), `hit_launch` (a reference hit that launches needs `Launches_On_Hit`), `levels` (every hit of the string). Only rows with `source == Jin_TK8` are compared; Placeholder and Graybox rows are ours by definition. The allow-list is `assets/moves/reference/deviations.json`: every entry needs a reason that names a phase, source tag, ADR or design rule, and an entry that no longer matches a deviation fails the gate.\n")
    if not devs:
        w("No deviation.\n")
    else:
        w("| Row | Move | Field | Ours | Reference | Reason | Status |")
        w("| --- | --- | --- | --- | --- | --- | --- |")
        name = {r["id"]: r["input"] for r in rows}
        for d, e in explained:
            w(f"| {d['row']} | {name[d['row']]} | {d['field']} | {d['ours']} | {d['ref']} | {e['reason']} ({e['phase']}) | explained |")
        for d in unexplained:
            w(f"| {d['row']} | {name[d['row']]} | {d['field']} | {d['ours']} | {d['ref']} | - | **UNEXPLAINED** |")
        w("")
    for e in stale:
        w(f"STALE allow-list entry: row {e['row']} field {e['field']} (no matching deviation).\n")
    w("## 3. Punish floor (block advantage)\n")
    w("Rule (roadmap Phase 1): an i10 jab punishes -10 and worse, -9 is safe against it; an i15 launcher punishes -15 and worse. Classes below are derived from the block advantage of each row (the sim proves the data: `tests/sim` p5 plays the i10 punish for every row, and `make framedata` measures every advantage).\n")
    cls = {"safe": [], "i10 punish": [], "launch punish": []}
    for r, c in punish_notes(rows):
        cls[c].append(r)
    w("| Class | Block advantage | Rows |")
    w("| --- | --- | --- |")
    for c, rng in (("safe", ">= -9"), ("i10 punish", "-10 .. -14"), ("launch punish", "<= -15")):
        w(f"| {c} | {rng} | {', '.join(str(r['id']) + ' ' + r['input'] + ' (' + format(r['adv_block'], '+d') + ')' for r in cls[c]) or '-'} |")
    w("")
    w("### Worse than -14 on block (Phase 6 baseline)\n")
    worse = [r for r in rows if r["kind"] not in ("wake", "graybox") and r["adv_block"] < -14]
    w("| Row | Move | Block | Source | Why it is that bad |")
    w("| --- | --- | --- | --- | --- |")
    why = {
        21: "reference f+3 is -16 on block (Jin_TK8): a committal sidekick, the fast `f+3~3` link is the safe follow-up (-8)",
        53: "reference d+3+4 is -19 on block (Jin_TK8): the launcher is the biggest risk move, it launches on hit (Phase 10)",
    }
    for r in worse:
        w(f"| {r['id']} | {r['input']} | {r['adv_block']:+d} | {r['source']} | {why.get(r['id'], 'reference number (Jin_TK8)' if r['source'] == 'Jin_TK8' else 'Placeholder number, tune per fighter')} |")
    if not worse:
        w("| - | - | - | - | none |")
    w("")
    w("Rows at exactly -14 (the i10-punish edge, no launch punish): " + (", ".join(f"{r['id']} {r['input']}" for r in rows if r["kind"] not in ("wake", "graybox") and r["adv_block"] == -14) or "none") + ". Unblockable graybox row 20 and the wake rows have no punish floor.\n")
    return "\n".join(L) + "\n", devs, explained, unexplained, stale


def main():
    check_odin_version()
    rows = rows_from_tool()
    ref = ref_index()
    allow = json.loads(ALLOW.read_text())
    problems = validate_allow(allow)
    text, devs, explained, unexplained, stale = render(rows, ref, allow)
    if "--stdout" in sys.argv:
        print(text)
    elif "--check" in sys.argv:
        cur = DOC.read_text() if DOC.exists() else ""
        if cur != _tidy(text):
            problems.append(f"{DOC.relative_to(ROOT)} is stale: run `make framedata`")
    else:
        DOC.write_text(_tidy(text))
        print(f"updated {DOC.relative_to(ROOT)}")
    print(f"framedata attacks: {len(rows)} rows, {len(devs)} deviations ({len(explained)} explained, {len(unexplained)} unexplained, {len(stale)} stale entries), {len(problems)} allow-list problems")
    for d in unexplained:
        print(f"  UNEXPLAINED row {d['row']} {d['field']}: ours {d['ours']} vs reference {d['ref']}")
    for e in stale:
        print(f"  STALE allow-list entry row {e['row']} {e['field']}")
    for p in problems:
        print("  PROBLEM", p)
    sys.exit(1 if (unexplained or stale or problems) else 0)


if __name__ == "__main__":
    main()
