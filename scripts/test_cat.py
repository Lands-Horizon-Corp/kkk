#!/usr/bin/env python3
"""Run one category of the sim test suite.

  python3 scripts/test_cat.py <cat> [odin args]
cat = happy | sad | poison | chaos | integ | smoke | sync | zero | ladder | upwin | block | atk | state | kd | wake | face | roll | crouch | bt | land | rise | wall | cdchain | ease | trans | p0 | socd | p1 | trans2 | p2 | p3 | p4 | p5 | p6a | pb | xphase | ctrl
Tests live in tests/sim (package sim_tests) and are selected by the `test_<cat>_` name prefix in
tests/sim/sim_suite_*_test.odin (odin test filters with -define:ODIN_TEST_NAMES=<pkg>.<name>,...).
"""
import re
import sys

from common import *  # noqa

CATS = ("happy", "sad", "poison", "chaos", "integ", "smoke", "sync", "zero", "ladder", "upwin", "block", "atk", "state", "kd", "wake", "face", "roll", "crouch", "bt", "land", "rise", "wall", "cdchain", "ease", "trans", "p0", "socd", "p1", "trans2", "p2", "p3", "p4", "p5", "p6a", "pb", "xphase", "ctrl")

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in CATS:
        sys.exit(__doc__)
    cat, extra = sys.argv[1], sys.argv[2:]
    names = []
    for f in sorted((ROOT / "tests" / "sim").glob("sim_suite_*_test.odin")):
        # `atk` = every combat test of any category (test_<cat>_atk_*) plus the block matrix
        pat = r"^(test_(?:block|\w+?_atk)_\w+)" if cat == "atk" else rf"^(test_{cat}_\w+)"
        names += re.findall(pat, f.read_text(), re.M)
    if not names:
        sys.exit(f"no tests with prefix test_{cat}_")
    check_odin_version()
    args = ["odin", "test", "tests/sim", *odin_flags(), "-define:ODIN_TEST_NAMES=" + ",".join("sim_tests." + n for n in names)]
    run(args + extra, cwd=ROOT)
