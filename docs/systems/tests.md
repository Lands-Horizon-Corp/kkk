# System: tests

- **Rule: tests live in `/tests`, never in `src`** (user request 2026-12-23: "separate the logic from the tests"). `src/` contains game code only, plus one small test-support file per package where a test needs a private internal.
- **Status:** built. Current totals (`make test`, measured 2026-12-23): 795 tests = 685 sim + 3 pace + 76 anim + 21 replay + 10 shots. ADR 0032 also added `hold_release_test.odin` (1 anim test: a held reserved-chord press cancelled during a crouch rise eases the pelvis; chain [crouch >6> d+4 >0> 2,1]) and made the d+ move from a held crouch leave the squat in 3 ticks. Older per-ADR counts below are history. ADR 0031 added 23 sim tests in the category ctrl (`sim_suite_ctrl_test.odin`, `make test-cat CAT=ctrl`) plus one xphase, one p4 and one crush test: sim is now 667 and replay 21. ADR 0032 added 8 anim tests (`roll_test.odin` 3, `shuffle_test.odin` 5: shuffle, hit ease, no reserved-chord flash, hold timing) and rewrote the roll axis test: anim is now 76. ADR 0030 added 3 anim tests (`smooth_test.odin`: 4 recordings with zero exceedances, startup equals data, chord window and reserved pairs; the measurement is `src/smooth`, `make smooth`); anim is now 67. Phase 4 (ADR 0028) added 25 sim tests in the category p4 (`sim_suite_p4_test.odin`: chord window, both orders, inert reserved pairs, link window, every movement state, frame data, hit levels, rollback, mirror, chaos) and chord families in `tests/combo`; the totals below are from before Phase 4 (see the current totals above). 710 tests: 615 sim + 3 pace + 64 anim + 18 replay + 10 shots (ADR 0027 added 7 sim tests in the categories p3 / xphase, `sim_suite_crush_test.odin`: crush windows vs highs, mids and lows, P1 / P2, rollback, determinism, real strings; and 5 anim tests in `squat_test.odin`: pose == window == sim cylinder, shallow poses keep the head in the standing cylinder; ADR 0026 added 11 sim tests in the category xphase, cross-phase coverage, and 15 Phase 3 families to the combination fuzz; ADR 0024 added 25 sim tests in the category p3 (hand + foot strings, branches) and 2 anim tests; ADR 0022 added 15 sim tests in the category trans2 and 2 anim tests, `tests/combo` = shared combination families; ADR 0020 added 16 anim tests `test_move_*`, the movement-animation audit; ADR 0019 added 34 sim tests in the category p1, the hand moves; ADR 0018 added 14 sim tests in the category socd and one replay test; ADR 0014 added 60 sim tests in the categories bt, land, rise, wall, cdchain, ease; ADR 0015 added 21 in the category trans; ADR 0017 added 35 in the category p0, 5 of them for the stun exit). Counts per category and what each covers: [movement.md](movement.md) section 11.

## Layout

| Directory | Package | Tests | Contents |
| --- | --- | --- | --- |
| `tests/sim` | `sim_tests` | 685 | `sim_test.odin` (original tests), `sim_suite_<cat>_test.odin` (categorized suite: happy, sad, poison, chaos, integ, smoke, sync, upwindow, movefix, block (combat), kd, wake, quick, face, roll, crouch, bt, land, rise, wall, cdchain, ease, trans, p0, p1, socd, trans2, state), `sim_suite_trans2_test.odin` (attack <-> movement matrix, combination fuzz, 15 tests), `sim_suite_common_test.odin` (shared helpers: `Rng`, `Fuzzer`, `check_invariants`, trace builders), `prelude.odin` (aliases) |
| `tests/pace` | `pace_tests` | 3 | `pace_test.odin` (pure pacing stats of `src/pace`) |
| `tests/anim` | `anim_tests` | 76 | `anim_test.odin` (rig bones, mirror, IK reach, strike tips, labels), `squat_test.odin` (5: ADR 0027, squat pose vs crush window and shallow poses), `crouch_test.odin` (9: squat pose, d+ and d/f+ moves, strings, ADR 0025; crouch dash reach thresholds 0.20 / 0.12 m re-measured against 0.22 / 0.14 m), `roll_test.odin` (3: per-class roll limits, floor, wake planted feet, ADR 0032), `shuffle_test.odin` (5: shoved stances, Hit_Stun ease, provisional hold), `hold_release_test.odin` (1: ADR 0032 cancelled hold eases), `move_test.odin` (16 `test_move_*`: real-sim movement audit, ADR 0020), `move_harness.odin` (scripted-sim recorder and pose metrics), `prelude.odin` (aliases) |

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
| one category | `make test-cat CAT=<happy sad poison chaos integ smoke sync zero ladder upwin block atk state kd wake face roll crouch bt land rise wall cdchain ease trans trans2 p0 p1 p2 p3 p4 p5 p6a xphase socd ctrl>`; `scripts/test_cat.py` scans `tests/sim/sim_suite_*_test.odin` for the `test_<cat>_` name prefix and passes `-define:ODIN_TEST_NAMES=sim_tests.<name>,...` |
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

10 tests of the headless screenshot library ([shots.md](shots.md)): PNG structure, CRC32 / Adler32 known values, encode / decode round trip, several stored blocks, corruption detection, sheet and panel dimension math, projection of known points (side and top view), every preset script parses, rasterizer primitives touch the expected pixels (capsule, disc, ring, clip, text), capture determinism. Run: `python3 scripts/build.py test tests/shots`, included in `make test`. Counted in the 777 total above.

## tests/replay (package replay_tests)

21 tests (3 are the real-loop recordings, ADR 0029: pinned final `state_hash` of each `assets/recordings` file, text round trip, move coverage; `make realloop` runs the same files in the real game): notation round trip `parse(format(x)) == normalize(x)` for all 256 pads x 2 players, `normalize` == `sim.canonical_input` for all 65 536 pads, recorder stores the canonical pad, hex notation parses canonical and is never written, recorder/player identity, overflow, text parse errors (16 cases incl. `kkk-rec 1` = `Old_Version`), disk round trip, and `state_hash` equality between a live run and its replay (3600 frames). Run: `python3 scripts/build.py test tests/replay`, included in `make test`.

`tests/combo` (package `combo`, no tests, imported by tests/sim and tests/anim): the 60 action families (movement, Phase 1 / 2 hands and legs, and since ADR 0026 the 15 Phase 3 strings) (idle, walks, dashes, run, sidesteps, crouch family, guard, jumps, the 12 hand inputs, the four strings), `build`, `mirror`, `Rng`. `tests/anim/combo_test.odin` (2 tests): pose continuity and planted-foot slide over every ordered pair x 2 gaps, random triples / quadruples and a named long sequence.

## Cross-phase category `xphase` (ADR 0026)

`tests/sim/sim_suite_xphase_test.odin`, 11 tests, `make test-cat CAT=xphase` (about 17 s). Coverage numbers printed by the run: 60 families (43 attack families) reach 43 of 43 move rows; (a) 26 620 presses from the movement states start the right row and 4 840 are buffer-lost lockout presses, each followed by a later accepted press; 1 804 placed state x command cells (wake-up, rolls, stuns, back-turned, landing) plus 220 never-attack cells; (b) 60 seeds x 600 frames x 2 players (2 332 moves, 925 string links, 504 hits); (c) determinism, mirror and rollback on the same 60 streams; (d) 215 row x pose cells; (e) 43 move rows of the movement.md table, 79 advantage cells re-measured in the real sim; (f) 8 crossing chains x 2 defenders and 6 mixup sequences x 2 guards.

## Category `p6a` (ADR 0034, Phase 6a)

`tests/sim/sim_suite_p6a_test.odin`, 29 tests, `make test-cat CAT=p6a`. The 48-tick ring (happy, hold length, neutral length, edges, wrap, sad, zero, poison, sync, mirror), `Unbufferable` (flag, `move_for_command` skip, `free_mark` rule), WS start on release and window edges, FC boundary, frame data of rows 54..57 played by the sim (P1 / P2, block, hit, CH), defence parity (Guard / Crouch_Block / Back-turned), crush, latency, rollback at window edges, chaos, docs pin. Generic tests (p0, p1, p2, p5, trans2, xphase) are stance-aware. The sim is now 714 tests (was 685).

## Category `p5` (ADR 0033, Phase 5 gate)

`tests/sim/sim_suite_p5_test.odin`, 18 tests, `make test-cat CAT=p5` (about 5 s). Every attack row (1..53), no sim change. Press-to-first-active latency for all rows and both sides, chord gap cost and the 3 frame spacing rule, buffered press out of stun (0..4 early, 5 early lost), multi-frame dedup, P1 / P2 mirror, one-sided Homing pinned (red in Phase 8), counter-hit advantage in the real sim, crouch-walk and forced-crouch hit levels, the i10 / i15 punish floor played by the sim, rollback at both edges of every window (offsets -2..+2, mispredicted detour) for stun / block / string link / chord / buffered movement, same-frame trades for every pair of command rows at offsets -2..+2, hitstop absent + a pending rollback-inside-hitstop test that turns red when hitstop exists, the allow-list discipline of `deviations.json` (with proof that bad entries are rejected), and the pins of `framedata.md` and `input-latency.md` (the latter over the whole `Fighter_State` enum, with proof that a missing state, an extra row, a changed number and a new enum value are reported). The generated pages are `#load`ed, so regenerate them (`make framedata`, `make latency`) before running the tests after a sim change. `make gate` runs everything in one command.
