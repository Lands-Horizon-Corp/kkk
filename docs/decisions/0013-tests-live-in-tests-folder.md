# 0013. All tests live in `/tests`, test support is a thin public wrapper file

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Tests sat beside the code (`src/sim/*_test.odin`, `src/anim/anim_test.odin`, `src/pace/pace_test.odin`), about 12 000 lines next to about 6 000 lines of game code, as `package sim` etc. so they could use private names. The user asked to separate the logic from the tests. Odin builds one package per directory, so tests outside the directory see only the PUBLIC API.

## Decision

1. All tests move to the top-level `tests/` folder: `tests/sim` (package `sim_tests`), `tests/anim` (`anim_tests`), `tests/pace` (`pace_tests`). Rule: tests live in `/tests`, never in `src`.
2. Tests import the code via a new collection `game` (`-collection:game=<repo>/src`, added to `odin_flags()` in `scripts/common.py`): `import sim "game:sim"`.
3. Minimum exposure: almost everything the tests use was already public. The private rest is exposed through ONE file per package, `src/sim/testing.odin` and `src/anim/testing.odin`, containing only pass-through `test_*` wrappers, read-only views of the private tables and type aliases (documented "test support, not for game code"). No large internal was made public; every wrapper keeps `proc "contextless"`.
4. Each test package has a `prelude.odin` aliasing the public names (`step :: sim.step`, ...) so the 8 000 lines of test bodies did not have to be rewritten; the few private-table uses were edited (`state_table()[st]`, `ground_rules()` slices).
5. Tests that read files use paths relative to the test file (`#load("../../src/main.odin")`, `#load("../../docs/...")`, `#directory + "../../src/sim/"`). `scripts/test_cat.py` scans `tests/sim` and selects `sim_tests.<name>`; `make check` also type-checks and vets the three test packages.

## Consequences

- No gameplay change: `Game_State` layout and the three golden hashes are unchanged; the sorted list of the 385 `@(test)` names and the per-category counts are identical before and after (sim 353, pace 3, anim 29).
- Nothing had to stay beside the code.
- A test that needs a new private internal needs a wrapper line in `testing.odin`: a small, visible cost that keeps the game API minimal. `src/sim/testing.odin` must not be called from game code (review rule).
- Documented in [tests.md](../systems/tests.md).
