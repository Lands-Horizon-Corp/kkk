# System: movement test suite

- **Package:** `src/sim`, files `sim_suite_*_test.odin` (new) next to the original `sim_test.odin` (46 tests, unchanged).
- **Status:** 107 tests total (46 original + 61 suite). Default `make test` ~1.2 s.
- Tests run the REAL sim (no mocks), pure and contextless; they use `core:testing`, `core:thread`, `base:runtime` type info.

## How to run

| Goal | Command |
| --- | --- |
| everything (fast, ~1.2 s) | `make test` |
| one category | `make test-cat CAT=happy` (`happy sad poison chaos integ smoke sync zero ladder`) |
| heavy fuzz | `make fuzz` (= `-define:FUZZ_ITERS=2000000`, ~80 s on 10 cores) or `make fuzz FUZZ_ITERS=500000` |
| one category, heavy | `python3 scripts/test_cat.py chaos -define:FUZZ_ITERS=1000000` |
| one test | `python3 scripts/build.py test src/sim -define:ODIN_TEST_NAMES=sim.test_happy_kbd_loop_4_cycles` |
| vet the tests too | `python3 scripts/build.py test src/sim -vet -strict-style` (clean) |
| game smoke | `make run ARGS="-frames=120"` (auto-quits; no leak lines expected), `make smoke` = third-party stack |

Category = test-name prefix (`test_<cat>_`), selected by `scripts/test_cat.py` (odin has no prefix filter). `FUZZ_ITERS` (default 30000) is the per-test frame budget; chaos/poison/integ/sync scale with it. Every fuzz failure prints `seed`, `frame`, and both fighters' state (`su_fail`). All randomness is a seeded xorshift64* (`Rng`), no wall clock.

Helpers: `sim_suite_common_test.odin` (`Rng`, `Fuzzer`, `check_invariants`, `Segs`/`su_exec`/`Tr` trace builders, `pre_backdash/pre_dash/pre_sidestep`). Reused from `sim_test.odin`: `mirror`, `run`, `dist`, `kbd_script`, `run_script`, `GOLDEN_HASH_900`.

## Categories (test counts)

| Cat | # | File | Covers |
| --- | --- | --- | --- |
| happy | 16 | `sim_suite_happy_test.odin` | Named pro sequences with exact entry steps and cancel rows (`E + from_frame`): KBD loop x4 cycles with d/b pressed 0..6f early (5 backdashes, every Backdash->Crouch_Block hand-off on Backdash frame 8), BD>Sidestep (u and d, taps 0..2f early), SS>Dash_F, SS>Backdash, SS>Guard/Crouch_Block, DF>Guard/Crouch_Block/Sidestep, Run>Sidestep(d,d)>Sidewalk, crouch->release->f,f, crouch->d,d (gap 1/6/12), sidewalk orbit distance (drift < 1/16 m over 120f), u,u gaps 2..12, diagonal jump bypass (3f vs 12f), held-Up hopping (29f cycle), body push 85/15, sidewalk reversal, sideways chain grace gap 1..12 vs 13 |
| sad | 10 | `sim_suite_sad_test.odin` | Windows one frame past (f,f/b,b 10, d,d 12, u,u 12 / gap 13 = jump), mashing, SOCD (L+R, U+D, toggled), different direction between taps (all 12 pairs), holding instead of tapping, release before frame 7 (no Sidewalk), no Run inside 2.5 m / released early, dash from Crouch/Jump/Backdash/Guard, cancel before from_frame, b,b during a dash = Guard (not Backdash), late input after the source state ended = no cancel (`last_cancel` 0, slower) |
| poison | 5 | `sim_suite_poison_test.odin` | all 16 bits set, random 16-bit inputs, junk-bits-only == idle hash, ~55 field mutations (extremes, out-of-range counters, invalid enum values, zero/huge face, jump_d, ring junk) x all 14 base states x P1/P2/both x seeds, identical positions at wall, `frame` u32 wrap, `rng` = 0 |
| zero | 7 | same file | un-`init`ed zero `Game_State`, empty input 3000f, zero-length face / same coordinate, all-zero counters in every state, type-info walk proving NO pointer/slice/dynamic array/map/string/cstring/proc/rawptr/any/union in `Game_State` (checker self-tested on offenders), snapshot copy independence, stack vs heap vs global give the same result |
| chaos | 5 | `sim_suite_chaos_test.odin` | seeded fuzz with weighted patterns (idle, holds, double taps with gaps 1..14, triple taps, chords/SOCD, mashes, d/b toggles, raw buttons): invariants every frame, P1/P2 mirror symmetry (pos, y, state, state_frame, last_cancel), deterministic hash across two runs, rng/health untouched, wall-pinned pressure. Asserts the fuzzer reaches 12 states |
| integ | 6 | `sim_suite_integ_test.odin` | fuzz + random pokes (both at wall / touching / far / same point) with a shadow of the 16-frame ring checked every frame, random snapshot at frame K then restore+replay => identical hash, snapshot inside a buffered cancel, accumulator pacing (60/144/240/30/20 Hz, 0.75 s hitches clamped to 0.1 s, jitter, stutter): hash per TICK identical to straight stepping, max 7 ticks per render frame, ticks track real time; key-latch model keeps 3/10/25 ms taps under every pacing and still backdashes; ablation proves the latch matters; drift guard `#load`s `src/main.odin` and fails if the loop/latch lines change |
| smoke | 5 | `sim_suite_smoke_test.odin` | spawn, 60 neutral frames, all 14 states reachable from trivial scripts, golden hash 900f, second golden (KBD loop, `GOLDEN_KBD_HASH`) |
| sync | 5 | `sim_suite_sync_test.odin` | lockstep (2 instances, hash equal every frame, 3 x 3000f), rollback with WRONG predictions (save at N, k<=8 predicted frames, restore, resim real inputs, hash equal on every frame; asserts >=25% of save points had a move in flight and >=25% of predictions actually diverged), late-input correction (resim from t == fresh run with corrected inputs), 8 threads x 4 scripts == sequential, 6 threads with distinct scripts no cross-talk |
| ladder | 2 | smoke file | skill tiers (below) and buffering-beats-late-input |

## Invariants checked per frame (`check_invariants`)

`frame == steps`, `hist_n == steps` (exact mode); `state` valid enum; fighters inside arena (radius + 1/256); pushboxes not overlapping beyond 1/64 m (see gaps); `y >= 0`, `y == 0` and `vy == 0` and `jump_d == 0` unless Jump; `y <= JUMP_Y_CAP`; `state_frame` in [`STATE_FRAME_FLOOR`, cap]; `health` and `rng` untouched; `tap_dir` 0..4, `tap_timer` 0..12, `hold_age` 0..16, `prejump_len` in {0,3,12}, `side_chain` 0..13, `down_held` 0..8, `wr_grace` 0..6, `side_dir` -1..1, `down_dirty` 0/1, `cancel_mark` and `cancel_n` in 0..`hist_n`, `last_cancel` in table range, `prev_input` and ring free of junk bits, `face` unit length (+/- 1/32) outside Jump. Poisoned runs use loose mode (no counter equalities) after a 6-frame settle.

## Skill ladder (`test_ladder_*`)

Same drill, execution quality differs. 120 frames, P1 starts at x=0 (8 m of room behind), P2 idle 4 m ahead. Measured (deterministic, this build):

| Tier | Script | retreat mm | lateral mm | sidesteps | cancels | lockout f | evasive f | standing in open f |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| NOOB | mash, b,b gap 12, hold back, u,u gap 13 | 639 | 0 | 0 | 0 | 0 | 0 | 82 |
| INTERMEDIATE | b,b gap 10, u,u exactly on Backdash frame 8 | 2320 | 3300 | 3 | 3 | 24 | 78 | 42 |
| PRO-KBD | b,b then KBD loop, d/b early in the buffer | 6404 (hits the wall) | 0 | 0 | 16 | 70 | 102 | 2 |
| PRO-CHAIN | u,u -> buffered f,f -> buffered u,u -> ... | -3101 (closes to contact) | 694 | 11 | 21 | 52 | 66 | 0 |

lockout = frames in Dash_F/Backdash/Rising/Guard; evasive = Backdash/Sidestep/Sidewalk/Crouch_Block/Guard (Jump excluded; "damage-free time" proxy, there is no damage yet). Asserted (true by design): noob has 0 cancels and 0 sidesteps; cancels intermediate >= noob, both pro tiers > intermediate; sidesteps intermediate >= 1, chain >= intermediate; evasive intermediate > noob and KBD >= intermediate; standing-in-open falls with skill. Numbers are NOT tuned. Honest readings: skill raises cancels (0 -> 3 -> 16/21), evasion and time out of the open, but not simply retreat distance (noob walking back retreats 0.6 m only, KBD is wall-limited; the chain pressures forward). Buffer test: second tap 0..3 frames before from_frame fires on exactly from_frame; the same taps after the Sidestep ended give a plain ground dash with `last_cancel` 0.

## Bugs found

1. **Corrupted state was never sanitized** (poison suite). No panic or hang was found in `step` (integer overflow wraps, all array indices are masked, divisions guarded), but a damaged `Fighter` could stay wrong forever or misbehave: an invalid `state` enum value stuck for ever (no branch handled it), `state_frame = MIN` / `prejump_len = MAX` froze states, `cancel_mark > hist_n` silently disabled every cancel, huge `tap_timer` kept a stale tap armed, nonzero `y` outside Jump persisted, saturated `jump_d`/`face`/`vy` pushed positions into overlap, and an out-of-range `last_cancel` would index `CANCEL_TABLE` in the debug overlay. Fix: `sanitize` at the top of `step` (see `sim.md`), a no-op on sim-produced states (golden hashes unchanged). No tuning or behavior change.
2. Nothing else failed in 2M-frame fuzz runs (`make fuzz`): invariants, mirror symmetry, determinism, rollback, threads all clean.

## Observations / known gaps

- **Cancel buffer never bites in natural play**: both taps of a double-tap must come after the state's entry (entry consumes older input), so the earliest possible 2nd tap is entry+3 and the largest `from_frame` is 8, i.e. at most 5 frames early < `CANCEL_BUFFER_FRAMES` (6). The "7 frames early is lost" case only exists via state injection (covered by `test_cancel_buffer_window` in `sim_test.odin`).
- **Wall overlap tolerance**: the documented 1/256 m is exceeded in rare glancing wall contacts; worst seen in 2M frames is 9 raw units (0.14 mm) in natural fuzz, and ~4 mm earlier with an out-of-arena poke. The suite allows 1/64 m. Two fighters at exactly the same wall radius that overlap are split 50/50 then re-clamped, leaving up to ~0.45 m overlap for ONE frame (self-heals next step); only reachable from an invalid (outside-arena) state.
- Pacing and latch are tested on MODELS (`pace_frame`, `Kb`) because `main.odin` is package `main` and not importable; `test_integ_main_loop_model_matches_source` embeds `main.odin` with `#load` and fails when the loop or latch lines change. Real `sokol_app` event delivery, key repeat from the OS and `stm` time are not exercised. Two taps inside one render frame collapse into one latched press (impossible for a human double tap, < 1 tick apart).
- Not testable yet: render interpolation (`render.draw` alpha), blocking / hitboxes / damage (not built), per-character data (single universal moveset), side switching, real network transport. Sync tests cover the sim-level rollback contract only (snapshot = value copy, `step` pure).
- `health` and `frame` are intentionally not sanitized; `frame` wraps at u32 max.
- Race tests prove no shared mutable state in `sim` for concurrent instances; they cannot prove absence of data races in future code that adds globals (re-run `make fuzz` after adding any).
