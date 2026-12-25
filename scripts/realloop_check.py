#!/usr/bin/env python3
"""Real-loop replay check (ADR 0029): the real game (-play=<rec>) must end on the same state_hash as the headless
harness (tools/replayhash = game:replay + sim.step) for every recording in assets/recordings.

  python3 scripts/realloop_check.py [rec.kkkrec ...]     (default: all assets/recordings/*.kkkrec)

Needs a window (sokol opens one): keep it visible, a hidden / occluded window stops frame callbacks on macOS
and the game's watchdog ends the run with exit code 3, reported here as a failure. Exit code 0 = all match.
"""
import re
import subprocess
import sys

from common import *  # noqa

FINAL = re.compile(r"^FINAL frame=(\d+) hash=(0x[0-9a-f]{16})$", re.M)
HASH = re.compile(r"^HASH (\d+) (0x[0-9a-f]{16})$", re.M)


def run_out(cmd, timeout):
    r = subprocess.run([str(c) for c in cmd], cwd=ROOT, capture_output=True, text=True, timeout=timeout)
    return r.returncode, r.stdout, r.stderr


def main():
    check_odin_version()
    recs = [Path(a) for a in sys.argv[1:]] or sorted((ROOT / "assets" / "recordings").glob("*.kkkrec"))
    if not recs:
        sys.exit("no recordings")
    run(["python3", "scripts/build.py", "build", "tools/replayhash"], cwd=ROOT)
    for attempt in (1, 2):
        run(["python3", "scripts/build.py", "build", "src"], cwd=ROOT)
        if (ROOT / "bin" / "src").exists() and (ROOT / "bin" / "replayhash").exists():
            break
        if attempt == 2:
            sys.exit("FAIL: bin/src or bin/replayhash missing after two builds")
    bad = 0
    for rec in recs:
        rel = rec.relative_to(ROOT) if rec.is_absolute() else rec
        rc, out, _ = run_out([ROOT / "bin" / "replayhash", rel], 120)
        head = FINAL.search(out)
        if rc != 0 or not head:
            print(f"FAIL {rel}: headless tool failed (rc {rc})")
            bad += 1
            continue
        try:
            rc, out2, err2 = run_out([ROOT / "bin" / "src", f"-play={rel}"], 300)
            if rc != 0 or not FINAL.search(out2):  # window may have been occluded at launch: one retry
                rc, out2, err2 = run_out([ROOT / "bin" / "src", f"-play={rel}"], 300)
        except subprocess.TimeoutExpired:
            print(f"FAIL {rel}: real game did not exit within 300 s")
            bad += 1
            continue
        real = FINAL.search(out2)
        if rc != 0 or not real:
            print(f"FAIL {rel}: real game rc {rc}, no FINAL line. stderr: {err2.strip()[-300:]}")
            bad += 1
            continue
        h_hash, r_hash = dict(HASH.findall(out)), dict(HASH.findall(out2))
        ok = real.groups() == head.groups() and h_hash == r_hash and not err2.strip()
        print(f"{'OK  ' if ok else 'FAIL'} {rel}: headless frame={head[1]} hash={head[2]} | real frame={real[1]} hash={real[2]}"
              f" | {len(r_hash)} periodic hashes {'equal' if h_hash == r_hash else 'DIFFER'}")
        if err2.strip():
            print("     stderr:", err2.strip()[-300:])
        bad += not ok
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
