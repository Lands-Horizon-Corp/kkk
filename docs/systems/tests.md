# System: tests

- **Rule: tests live in `/tests`, never in `src`** (user request 2026-12-23: "separate the logic from the tests"). `src/` contains game code only, plus one small test-support file per package where a test needs a private internal.
- **Status:** built. 641 tests: 572 sim + 3 pace + 48 anim + 18 replay (ADR 0022 added 15 sim tests in the category trans2 and 2 anim tests, `tests/combo` = shared combination families; ADR 0020 added 16 anim tests `test_move_*`, the movement-animation audit; ADR 0019 added 34 sim tests in the category p1, the hand moves; ADR 0018 added 14 sim tests in the category socd and one replay test; ADR 0014 added 60 sim tests in the categories bt, land, rise, wall, cdchain, ease; ADR 0015 added 21 in the category trans; ADR 0017 added 35 in the category p0, 5 of them for the stun exit). Counts per category and what each covers: [movement.md](movement.md) section 11.

## Layout

| Directory | Package | Tests | Contents |
| --- | --- | --- | --- |
| `tests/sim` | `sim_tests` | 572 | `sim_test.odin` (original tests), `sim_suite_<cat>_test.odin` (categorized suite: happy, sad, poison, chaos, integ, smoke, sync, upwindow, movefix, block (combat), kd, wake, quick, face, roll, crouch, bt, land, rise, wall, cdchain, ease, trans, p0, p1, socd, trans2, state), `sim_suite_trans2_test.odin` (attack <-> movement matrix, combination fuzz, 15 tests), `sim_suite_common_test.odin` (shared helpers: `Rng`, `Fuzzer`, `check_invariants`, trace builders), `prelude.odin` (aliases) |
| `tests/pace` | `pace_tests` | 3 | `pace_test.odin` (pure pacing stats of `src/pace`) |
| `tests/anim` | `anim_tests` | 46 | `anim_test.odin` (rig bones, mirror, IK reach, strike tips, labels), `move_test.odin` (16 `test_move_*`: real-sim movement audit, ADR 0020), `move_harness.odin` (scripted-sim recorder and pose metrics), `prelude.odin` (aliases) |

Odin builds one package per directory and a test package can only see the PUBLIC API of the package it imports. The tests import with the `game:` collection (`import sim "game:sim"`, `-collection:game=src`, added by `scripts/common.py` `odin_flags()`).

## Helpers and test support (where they live)

- `tests/sim/prelude.odin`: one-line aliases (`Fixed :: sim.Fixed`, `step :: sim.step`, `FIXED_ONE :: sim.FIXED_ONE`, ...) of the public sim API so the test bodies read unqualified. Add a line when a test needs another public name.
- `tests/sim/script_helper.odin`: drives the sim from notation scripts (the `.kkkrec` text of `src/replay`, imported as `game:replay`). `note_make(p1, p2, frames)` parses one script per player (lines `<frame> P1|P2 <notation>`, e.g. `2 P1 d/f+2`, `3 P1 n`; directions are relative to the fighter; a pad holds until its next line; frames must be below `frames`), `note_step(&sc, &g)` runs one sim step, `note_free`, and `run_notation(&g, p1, p2, frames)` runs the whole thing. A `Note_Script` is a value plus two heap `Recording`s, so a rollback test copies the struct together with the `Game_State`. Later phases write attack tests as move scripts with it (examples: `tests/sim/sim_suite_p0_test.odin`).
- `src/sim/testing.odin` (**test support, not for game code**): public `test_*` pass-through wrappers of the private procs the tests call (`test_enter_state`, `test_enter_stun`, `test_knock_down`, `test_transition`, `test_update_facing`, `test_buffered_press`, `test_crouch_dash_input`), read-only views of the private tables (`test_state_table`, `test_ground_rules`, `test_interrupt_table`, `test_wake_rules`, `TEST_STEP_STAGES`) and the type aliases `Test_State_Table` / `Test_State_Handlers`. No behaviour of its own; nothing outside `tests/` may call it.
- `src/anim/testing.odin` (same rule): `test_fx`, `test_walk_f_stride`, `test_ik_miss` (the IK reach check that needs `build_spec` / `solve`), `test_walk_b_stride`, `test_dash_stride`.
- Tests that read files use paths relative to the test file: `#load("../../src/main.odin")` (drift guard of the main loop), `#load("../../docs/systems/*.md")` (priority tables documented in sim.md / movement.md / combat.md must match the code order), and `#directory + "../../src/sim/"` (source scan: only `state.odin` assigns `Fighter.state`).

## How to run

| Goal | Command |
| --- | --- |
| everything | `make test` (= `scripts/build.py test tests/sim`, `tests/pace`, `tests/anim`) |
| one category | `make test-cat CAT=<happy sad poison chaos integ smoke sync zero ladder upwin block atk state kd wake face roll crouch bt land rise wall cdchain ease trans trans2 p0 p1 p2 socd>`; `scripts/test_cat.py` scans `tests/sim/sim_suite_*_test.odin` for the `test_<cat>_` name prefix and passes `-define:ODIN_TEST_NAMES=sim_tests.<name>,...` |
| one test | `python3 scripts/build.py test tests/sim -define:ODIN_TEST_NAMES=sim_tests.test_happy_kbd_loop_4_cycles` (`anim_tests.`, `pace_tests.` for the others) |
| heavy fuzz | `make fuzz` (`-define:FUZZ_ITERS=2000000`, about 3.5 minutes) |
| type-check and vet | `make check` (includes `tests/*` with `-vet -strict-style`) |

## Adding a test

1. Put it in the matching `tests/<pkg>/` file; name it `test_<cat>_<what>` (the prefix is the category).
2. Use only public names. Missing one: alias it in `prelude.odin`; private: add a thin `test_*` wrapper to the package's `testing.odin` (keep `proc "contextless"` and no behaviour).
3. Run `make check`, `make test`, `make test-cat CAT=<cat>`; update the counts in movement.md section 11.2 and here.
4. Moves of tests must keep the set of `@(test)` names identical (diff the sorted names before and after).

## Golden hashes

`GOLDEN_HASH_900` (`sim_test.odin`) `0x1c9172deca0e0060` (ADR 0019 moved it: the script presses a jab; per-frame proof in the comment), `GOLDEN_KBD_HASH` (`sim_suite_smoke_test.odin`) `0x6626591fe40ec77`, `GOLDEN_COMBAT_HASH` (`sim_suite_block_test.odin`) `0x9ae02a599996d9b2` (ADR 0019 moved this one and `GOLDEN_HASH_900`, `GOLDEN_KBD_HASH` is unchanged; ADR 0018 had moved only this one; all three changed by ADR 0014 with a per-frame differential proof, see the comments at the constants and the ADR). They changed only with deliberate sim changes (history: [sim.md](sim.md)); moving the tests changed none.

## tests/shots (package shots_tests)

10 tests of the headless screenshot library ([shots.md](shots.md)): PNG structure, CRC32 / Adler32 known values, encode / decode round trip, several stored blocks, corruption detection, sheet and panel dimension math, projection of known points (side and top view), every preset script parses, rasterizer primitives touch the expected pixels (capsule, disc, ring, clip, text), capture determinism. Run: `python3 scripts/build.py test tests/shots`, included in `make test`. Not counted in the 601 above.

## tests/replay (package replay_tests)

18 tests: notation round trip `parse(format(x)) == normalize(x)` for all 256 pads x 2 players, `normalize` == `sim.canonical_input` for all 65 536 pads, recorder stores the canonical pad, hex notation parses canonical and is never written, recorder/player identity, overflow, text parse errors (16 cases incl. `kkk-rec 1` = `Old_Version`), disk round trip, and `state_hash` equality between a live run and its replay (3600 frames). Run: `python3 scripts/build.py test tests/replay`, included in `make test`.

`tests/combo` (package `combo`, no tests, imported by tests/sim and tests/anim): the 32 action families (idle, walks, dashes, run, sidesteps, crouch family, guard, jumps, the 12 hand inputs, the four strings), `build`, `mirror`, `Rng`. `tests/anim/combo_test.odin` (2 tests): pose continuity and planted-foot slide over every ordered pair x 2 gaps, random triples / quadruples and a named long sequence.
