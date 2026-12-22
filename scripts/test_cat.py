#!/usr/bin/env python3
"""Run one category of the sim test suite.

  python3 scripts/test_cat.py <cat> [odin args]
cat = happy | sad | poison | chaos | integ | smoke | sync | zero | ladder | upwin
Tests are selected by the `test_<cat>_` name prefix in src/sim/sim_suite_*_test.odin
(odin test filters with -define:ODIN_TEST_NAMES=<pkg>.<name>,...).
"""
import re
import sys

from common import *  # noqa

CATS = ("happy", "sad", "poison", "chaos", "integ", "smoke", "sync", "zero", "ladder", "upwin")

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in CATS:
        sys.exit(__doc__)
    cat, extra = sys.argv[1], sys.argv[2:]
    names = []
    for f in sorted((ROOT / "src" / "sim").glob("sim_suite_*_test.odin")):
        names += re.findall(rf"^(test_{cat}_\w+)", f.read_text(), re.M)
    if not names:
        sys.exit(f"no tests with prefix test_{cat}_")
    check_odin_version()
    args = ["odin", "test", "src/sim", *odin_flags(), "-define:ODIN_TEST_NAMES=" + ",".join("sim." + n for n in names)]
    run(args + extra, cwd=ROOT)
