#!/usr/bin/env python3
"""One-command verification gate (roadmap Phase 5, ADR 0033).

  python3 scripts/gate.py [--fuzz] [--skip name,name] [--only name,name]

Runs every gate in order, logs each to build/gate/<name>.log, prints one PASS / FAIL table and exits non-zero on any failure:
  check        make check (odin check -vet -strict-style of every package, tests and tools)
  test         make test (sim, pace, anim, replay, shots)
  framedata    make framedata: movement.md section 10 (0 FAIL) and framedata.md (Jin deviations, allow-list, punish floor); stale pages fail
  transitions  make transitions with no flags open (DEAD FRAME / FLICKER / STUCK / ASYMMETRY / LOST PRESS / PHANTOM / BLOCKS ATTACK); stale pages fail
  latency      input-latency.md equals the sim
  smooth       make smooth (0 hard exceedances)
  realloop     make realloop (real app vs headless sim on every recording; needs a visible window)
  lint         make lint (markdownlint, 0 issues)
  smoke        make smoke (third-party stack links and runs)
  fuzz         make fuzz (only with --fuzz, 6+ minutes)
"""
import subprocess
import sys
import time

from common import *  # noqa

LOGS = ROOT / "build" / "gate"
GENERATED = [
    "docs/systems/movement.md", "docs/systems/framedata.md", "docs/systems/input-latency.md",
    "docs/systems/transitions.md", "docs/systems/transitions-attacks.md",
]


def sh(cmd, log):
    with open(LOGS / f"{log}.log", "w") as f:
        r = subprocess.run(cmd, cwd=ROOT, stdout=f, stderr=subprocess.STDOUT, shell=isinstance(cmd, str))
    return r.returncode


def norm(text):
    """Generated pages are committed after `make lint-fix`: compare modulo runs of blank lines and trailing spaces."""
    import re
    return re.sub(r"\n{3,}", "\n\n", "\n".join(l.rstrip() for l in text.split("\n"))).strip()


def snapshot():
    return {p: norm((ROOT / p).read_text()) if (ROOT / p).exists() else "" for p in GENERATED}


def tail(log, n=12):
    lines = (LOGS / f"{log}.log").read_text().strip().split("\n")
    return "\n".join("      " + l for l in lines[-n:])


def g_check():
    return sh(["make", "check"], "check"), "all packages type-check clean"


def g_test():
    rc = sh(["make", "test"], "test")
    txt = (LOGS / "test.log").read_text()
    import re
    done = re.findall(r"Finished (\d+) tests", txt)
    return rc, f"{sum(int(x) for x in done)} tests in {len(done)} packages"


def g_framedata():
    before = snapshot()
    rc = sh("python3 scripts/framedata.py && python3 scripts/framedata_attacks.py", "framedata")
    after = snapshot()
    stale = [p for p in ("docs/systems/movement.md", "docs/systems/framedata.md") if before[p] != after[p]]
    if rc == 0 and stale:
        return 1, "STALE (regenerated now, review and rerun): " + ", ".join(stale)
    txt = (LOGS / "framedata.log").read_text()
    last = [l for l in txt.split("\n") if l.startswith("framedata attacks:")]
    return rc, last[-1] if last else "framedata failed"


def g_transitions():
    before = snapshot()
    rc = sh(["python3", "scripts/transitions.py"], "transitions")
    after = snapshot()
    txt = (LOGS / "transitions.log").read_text()
    if rc != 0:
        return rc, "tool failed"
    if "FLAGS OPEN" in txt:
        return 1, "flags open (see build/gate/transitions.log and the Findings section of transitions*.md)"
    full = after["docs/systems/transitions.md"]
    att = after["docs/systems/transitions-attacks.md"]
    if "No DEAD FRAME" not in full or "No LOST PRESS" not in att:
        return 1, "a flag is open in the matrix"
    stale = [p for p in ("docs/systems/transitions.md", "docs/systems/transitions-attacks.md", "docs/systems/movement.md") if before[p] != after[p]]
    if stale:
        return 1, "STALE (regenerated now, review and rerun): " + ", ".join(stale)
    return 0, "no flags, pages current"


def g_latency():
    rc = sh(["python3", "scripts/input_latency.py", "--check"], "latency")
    return rc, "input-latency.md equals the sim" if rc == 0 else "input-latency.md is stale: run make latency"


def g_smooth():
    rc = sh(["make", "smooth"], "smooth")
    txt = (LOGS / "smooth.log").read_text()
    return rc, "0 hard exceedances" if rc == 0 else "hard exceedance (build/smooth/REPORT.txt)"


def g_realloop():
    rc = sh(["make", "realloop"], "realloop")
    txt = (LOGS / "realloop.log").read_text()
    ok = txt.count("\nOK ") + (1 if txt.startswith("OK ") else 0)
    return rc, f"{ok} recordings match real vs headless"


def g_lint():
    rc = sh(["make", "lint"], "lint")
    return rc, "markdownlint clean"


def g_smoke():
    return sh(["make", "smoke"], "smoke"), "third-party stack runs"


def g_fuzz():
    return sh(["make", "fuzz"], "fuzz"), "FUZZ_ITERS 2000000"


GATES = [("check", g_check), ("test", g_test), ("framedata", g_framedata), ("transitions", g_transitions), ("latency", g_latency),
         ("smooth", g_smooth), ("realloop", g_realloop), ("lint", g_lint), ("smoke", g_smoke)]


def main():
    LOGS.mkdir(parents=True, exist_ok=True)
    args = sys.argv[1:]
    gates = list(GATES)
    if "--fuzz" in args:
        gates.append(("fuzz", g_fuzz))
    for i, a in enumerate(args):
        if a == "--skip":
            gates = [g for g in gates if g[0] not in args[i + 1].split(",")]
        if a == "--only":
            gates = [g for g in gates if g[0] in args[i + 1].split(",")]
    results = []
    for name, fn in gates:
        t0 = time.time()
        print(f"[gate] {name} ...", flush=True)
        try:
            rc, note = fn()
        except Exception as e:  # a broken gate is a failed gate
            rc, note = 1, f"gate crashed: {e}"
        results.append((name, rc == 0, time.time() - t0, note))
        if rc != 0:
            print(tail(name), flush=True)
    print("\n+-------------+------+---------+--------------------------------------------------------------+")
    print("| gate        | res  | seconds | detail                                                       |")
    print("+-------------+------+---------+--------------------------------------------------------------+")
    for name, ok, secs, note in results:
        print(f"| {name:<11} | {'PASS' if ok else 'FAIL'} | {secs:7.1f} | {note[:60]:<60} |")
    print("+-------------+------+---------+--------------------------------------------------------------+")
    bad = [r[0] for r in results if not r[1]]
    print(("GATE FAIL: " + ", ".join(bad)) if bad else f"GATE PASS ({len(results)} gates)")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
