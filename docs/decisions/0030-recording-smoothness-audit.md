# 0030. Recording smoothness audit

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The animation limits of `tests/anim` (joint 0.30 m, pelvis 0.15 m, lean 0.30 rad per tick, planted foot slide) were proven on scripted scenarios, not on long mixed play with hits, blocks, knockdowns, rolls and shoving. The four committed recordings (ADR 0029) are such play.

## Decision

1. **`src/smooth`** (measurement library, test and tooling support, no gameplay data) plays a `.kkkrec` through `game:replay` + `sim.step` + `anim.blend_pose` (one Blender per fighter, once per tick, exactly the renderer's call) and measures both fighters every tick. Sim: position step (0.25 m), facing step (0.6 rad), distance pop (0.25 m), pushbox penetration (0.02 m), arena (0.01 m), floor y, A-B-A flicker, dead presses, stun exits. Anim: the `tests/anim` limits plus floor (-0.02 m), bone drift (2e-3), strike reach (0.05 m / band 0.005 m, chord midpoint), NaN. Attack episodes give press-to-live latency against the data startup.
2. **`tools/smooth`** (`make smooth`) writes `build/smooth/REPORT.txt` (summary per recording, top 40 per metric, exceedances grouped by transition, cadence, latency table per row, stun exits, flickers, chord probe), `--dump` per-tick TSVs, `--trace F0 F1 file` world foot positions. `shots --from-recording FILE --start F --every 1 --count N [--name N]` renders any window of a recording (frame N = state after N steps, same numbering as the report).
3. **Test** `tests/anim/smooth_test.odin`: zero hard exceedances on all four recordings, measured startup == data startup, a free press starts within the 2 f chord window, chord window and inert reserved pairs.
4. **Defects fixed (render side, sim and goldens untouched):**
   - `blend.odin`: the gait travel was `abs(projection)`. A dash or walk that the pushbox shoved BACKWARD ran the feet forward while the body went back, a planted foot slid at twice the body speed (0.044 m/tick). Travel is now signed along the gait direction (clamped at 0; sidestep / sidewalk keep the magnitude).
   - `states.odin`: `Air_Hit` poses flagged the feet planted while airborne (inherited from the lying pose). Now none planted.
   - `states_wake.odin`: the first part of a roll (lying to ball) flagged planted feet that move 0.11 m/tick. Now none planted until the turn is done.

> Amended by ADR 0032: the roll, Skid, Wake_Stand and Hit_Stun relaxations below were tightened (per-class roll limits, shuffle step, 2-tick Hit_Stun ease).

1. **Accepted, with deliberately relaxed limits (measured value in brackets):**
   - Hit_Stun ticks 0..2: authored impact snap, blend-exempt since ADR 0020 (joint 0.73 m on a re-hit, pelvis 0.22 m forced-crouch drop). Excluded from joint / pelvis / lean.
   - Roll states (rigid 360 degree tumble in about 14 ticks): joint 0.75 m (0.70), pelvis 0.22 m (0.20), lean 0.90 rad (0.88), planted slide 0.085 m on the last tick (the ball eases to the crouch). Phase 10 / polish item: a longer spin share or a lower peak ease would bring it under 0.30.
   - Wake_Stand slide 0.03 m (0.029): the feet ease from the kneel to the stance.
   - **Skid** (new metric, hard limit 0.06 m = the sim's own push speed 0.05 plus margin): a foot dragged by a body the SIM moves (pushbox shove of a standing / blocking / attacking fighter, block pushback), or a gait state shoved against its direction. The feet are fixed to the body, no shuffle step is animated. Worst 0.054 m/tick. Phase 8 candidate: a shuffle step for a shoved fighter.
   - The lean metric uses the angle between the torso directions when the torso is below z 0.2 (lying, tumbling): the two atan2 leans of `tests/anim` are undefined there (`atan2(0, -0)` = pi).
2. Informational (no limit): A-B-A flicker (Neutral-Walk-Neutral from 1 to 2 tick pad taps, 1 tick Neutral between two attacks), dead presses (none found), stun exits (Neutral, Walk_F, Crouch, Guard, Attack only).

## Consequences

- Input latency finding: every attack that went live did so exactly `startup` ticks after its entry tick (all 50 rows, no MEAS != DATA); a press on a free fighter starts at once. A press during recovery waits for the buffer (`ATTACK_BUFFER_FRAMES` 4) and adds at most 2 ticks over it. Chords cost the gap between the two presses on top of the startup (probe: gap 0 / 1 / 2 gives 13 / 14 / 15 for `1+2`); gap 3 is two separate presses. Pressed on one tick, reserved pairs start nothing; with a gap of 1 or 2 ticks a single starts and is cancelled to nothing (the accepted 1 to 2 tick flash).
- No sim change, `GOLDEN_*` unchanged, `tools/framedata` agrees (measured startup equals the data for every row).
- Not judged: real-time feel, the Metal look, shots show the pose data only.
