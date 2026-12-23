# 0027. Crush windows against shallow poses (lows crush, mids stay vulnerable)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

ADR 0025 gave every `d+` move a deep squat, but the sim only crushed highs on `d+3` / `d+4` (frames 4..18 / 4..19), so a jab hit a visibly crouched `d+1`, `d/b+2`, `d/b+4`, `1,3` or `3,1,4` ("visually crouched, gets jabbed anyway"), and `d+3` / `d+4` were low for 44 / 46 frames but crushed for 15. Open item of ADR 0026. User decision: **lows crush, mids stay vulnerable**. The rule "a pose that is low is exactly a pose that crushes" is the contract, so the pose and the data are tied by a test, not by a comment.

## Decision

1. **Every Low is a crusher** (`High_Crush`) and shows the full squat. **Every other down move (`d+1`, `d/b+2`, `d/f+1`, `d/f+2`, `d/f+3`, `d/f+4`, the graybox `d/b+3`) is not a crusher** (standing hurt cylinder, a High still hits it) and shows a SHALLOW half-squat.
2. **Windows are Move_Def data, measured from the pose, source `Placeholder`** (the reference has no crush numbers). Frame n is Tekken numbering (entry step = 1). Method: run the real sim with the blended render pose, frame n is "low" when the head top (head centre + the 0.11 m sphere) is below `BAND_HIGH_LO` 1.2 m, i.e. a High passes over it; `tests/anim/squat_test.odin` asserts low pose == data window == sim crouch cylinder on every tick, so the numbers cannot drift.

   | Row | Move | Window | Total | Why |
   | --- | --- | --- | --- | --- |
   | 23 | `d+3` | 1..44 | 44 | starts from the held crouch, squat held to the end (was 4..18) |
   | 24 | `d+4` | 1..46 | 46 | same (was 4..19) |
   | 25 | `d/b+4` | 1..49 | 49 | same (new) |
   | 33 | `1,3` | 6..26 | 35 | from a stand: the body is down at link frame 6, up again from 27 |
   | 34 | `1,d+3` | 6..29 | 38 | same, rises over its last 10 frames |
   | 35 | `1,3,4` | 1..29 | 38 | follows the squat of `1,3` |
   | 47 | `3,1,4` | 6..29 | 38 | from a stand (3, 1 are standing punches) |
   | 30 | `d+3,3` (Mid) | 1..1 | 34 | carry-over: the first link frame still has the head at 1.18 m |
   | 36 | `1,3,2` (High) | 1..1 | 30 | same, from `1,3` |

   The two 1-frame windows are the honest measurement of the tail of the squat the link inherits; they are data, not a design intent.
3. **A string link row has its own window and needs no new mechanism.** A link row is entered through `start_attack` (`enter_state(.Attack)`, `atk` = the link row, `state_frame` back to 0), so `in_high_crush` already reads the link row's `crush_from` / `crush_until` against the link's own frame count. Proven for 30, 33..36, 47 (`test_p3_crush_*`, `test_xphase_crush_*` play the real chain with real inputs).
4. **Render side** (`src/anim/states.odin`): `attack_duck` returns 1 only for a Low with `High_Crush`; the other down moves use `SHALLOW_DUCK` 0.15 (head top 1.57 .. 1.72 m, was 1.35 .. 1.45 for d/f and 1.08 for d+1 / d/b+2; both feet still on the floor, strike tip within 0.05 m of the volume). A crushing Low that starts from a stand (rows 33 / 34 / 35 / 47) rises again over its last `SQUAT_RISE_FRAMES` 10 frames (`attack_vis`), so the squat is over before the standing cylinder returns; a `d+` crusher keeps the squat to its last frame because the move returns to the crouch.
5. **Gameplay consequence (deliberate, flagged for the user):** a High cannot punish the recovery of a blocked `d+3` / `d+4` / `d/b+4` any more (those windows now cover the recovery); Mids and Lows can. `test_p0_sad_no_counter_hit_during_recovery` punished `d/b+4` with a jab and now uses `d/f+3` (Mid). If this is too strong, shorten the pose (rise inside the recovery) and the window together: the test `test_squat_crushing_moves_are_low_exactly_during_the_crush_window` fails until both agree.

## Tests

- `tests/anim/squat_test.odin` (5): every Low carries a window; low pose == crush window == sim crouch cylinder on every tick of every crushing row; string lows are up again before the move ends; every non-crushing move keeps the head top within `HEAD_TOL` 0.25 m of the standing cylinder (1.80 m) on every tick from a stand, and from a held crouch at most `CROUCH_EXIT_EASE` 5 ticks while the pose rises out of the squat; after a `d+` crusher at most 2 ticks of low pose with the standing cylinder.
- `tests/sim/sim_suite_crush_test.odin` (7, categories p3 and xphase): a High whiffs inside the window and hits just outside it for every crusher, P1 and P2; edge frames of the string lows; Mid and Low connect on every frame of every window; a High hits the shallow moves on every frame; the list of crushing rows and their numbers; the real strings with real inputs at every contact step (wall start so the pushback cannot move the defender); rollback from every step, same-run determinism and the P1 / P2 mirror.
- Edited because they encoded the old data: `p0` inert-flags and `p2` table rows (flags of 25, 30, 33..36, 47), `test_p0_sad_no_counter_hit_during_recovery` (Mid punish), `crouch_test.odin` (d+1 / d/b+2 moved from the deep-squat set to the shallow set; the d/f striking-limb step limit 0.45 to 0.50 m, measured 0.48), `move_test.odin` (the "crouch punches keep a low posture" test became "shallow punches keep the head up").

## Golden hashes

Unchanged: `GOLDEN_HASH_900` 0x1ca0f1345e2e5078, `GOLDEN_COMBAT_HASH` 0x899389b7efefa058 and `GOLDEN_KBD_HASH` pass with the committed constants (no edit to them in this change); none of their scripts meets a High against a crushing Low. No per-frame dump was needed because no hash moved.

## Known limits

- A `d+` move pressed on the same frame as the direction from a stand (no crouch before) crushes from frame 1 while the pose needs 6 frames to go down (head 1.75 to 1.13 m, below the band from frame 7): the sim hurt cylinder shrinks at once, the render eases (the same lag as entering Crouch, ADR 0020). The test pins the canonical start (held crouch, or a stand for the string lows).
- The sim has no stance memory, so a non-crushing move started from a held crouch has a standing cylinder from frame 1 while the pose rises for up to 5 ticks. Real crouch-stance hurtboxes are Phase 6.
- Not judged: real-time feel; the software rasterizer shows poses, not 60 Hz motion.
