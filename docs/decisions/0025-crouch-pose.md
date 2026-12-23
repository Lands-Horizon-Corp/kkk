# 0025. The Tekken crouch pose (render side)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

Sheets `d1`, `p2_d3`, `p2_d4`, `p2_db4`, `p2_df3`, `p3_1_d3` showed every crouch and every `d+` move as a deep kneeling lunge: back knee on the floor (measured 0.05 m), torso leaning 0.95 rad, one foot far behind. `d+3,3` popped from the kneel to a standing kick, `b+3` / `b+4` looked like plain front kicks, and `d+1` kept the fist near the chest. Render side only: `src/sim` and every golden hash are unchanged (hurt height 1.0 m, frame data untouched).

## Decision

1. **One base pose, `crouch_spec`** (`src/anim/states.odin`): a squat with both feet planted wide (0.24 m either side, 0.06 m stagger), pelvis 0.285 m high and 0.06 m behind the origin, torso lean 0.60 rad (head top 0.13 m over the 1.0 m hurt cylinder, limit 0.14), hands up, knees over the toes (min knee height 0.2 m, was 0.05). Crouch, crouch guard, crouch walk (gait added on top), crouch dash (a small slide-step: feet +0.22 / -0.14 m, pelvis -0.03 m), Rising and the forced-crouch hit stun all start from it. New `Spec.knee_out` (extra outward knee pole) exists and defaults to 0; the squat uses 0.
2. **d+ attacks start from and return to it** (`attack_spec`): no slide-step from a crouch (feet stay fixed; `slide = lunge * (1 - crouch)`), the hips travel only part of the lunge (50 percent for punches, 80 percent for kicks, which need the hip within the 0.9 m leg of the volume), so the arm or leg does the reaching (fist now ends 0.5 m from the shoulder, was 0.30). Low kicks add no pelvis drop (it folded the support knee toward the floor).
3. **`b+3` / `b+4` back-sway**: the torso leans back 0.55 rad from the start of the chamber, holds through the strike and recovers with the leg.
4. **Smoothness**: a string link strikes over `startup - 2` frames (was `startup / 2`), so `d+3,3` climbs from squat to standing over 8 ticks, pelvis 0.08 m per tick at most (was 0.15). The Blender takes up to `startup - 2` ticks for a big pelvis DROP into an Attack (1 then `d+3` from a stand: 0.143 to 0.107 m per tick), still finished one tick before the first live frame. Rising no longer flags the feet planted (the stance shuffles in while the body rises, 0.04 m per tick).

## Tests

Follow-up: `tests/anim/crouch_test.odin` gained 3 d/f+ tests (d/f+1, d/f+2, d/f+3, d/f+4 and the strings d/f+1,4 and d/f+3,3: pelvis between the squat and standing heights, knees up, support foot fixed, per-tick limits, tip within 0.05 m of the volume, rise at the string link). They found one real defect, fixed render-side in `attack_spec`: a ducked kick slid its support foot up to 0.1 m per tick (it now stays fixed; the hips shift over it). The striking limb is held to 0.45 m per tick (a standing 1 / 4 measures 0.57 / 0.72), the blend out to 0.30 m. Relaxed thresholds re-measured and tightened: crouch dash foot reach 0.18 / 0.10 m to 0.20 / 0.12 m (measured 0.22 / 0.14 m; 0.25 / 0.20 m before this ADR); the d+3,3 support knee turn stays 0.21 rad per tick (measured 0.202).

New `tests/anim/crouch_test.odin` (6): both feet planted, wide, no knee on the floor and hips in range for Crouch / Crouch_Walk / crouch guard / Crouch_Dash; pose-change limits (0.30 m, 0.15 m, 0.30 rad) through entry, guard, walk, dash and rise; every tick of d+1, d/b+2, d+3, d+4, d/b+4 (feet on the floor, support foot fixed, knees up, pelvis range and step); strike tip within 0.05 m and a punch arm at least 0.45 m extended; b+3 / b+4 sway; d+3,3 pelvis step at most 0.12 m with no tick carrying half the rise.

Existing tests edited, each because it encoded the old kneel: `test_anim_crouch_dash_lunges_low_and_returns_to_the_crouch` (foot reach 0.25 / 0.20 m to 0.18 / 0.10 m: the dash no longer lunges into a kneel); `test_move_the_kneeling_leg_string_eases_up_instead_of_popping` (support knee 0.20 to 0.21 rad per tick: the squat starts with a deeper knee bend than the kneel did).

## Consequences

- Crouch head height is unchanged within 0.01 m, so the existing hurt-height test still passes; the figure sits a little forward of the old one at the hip and farther back at the head.
- Not judged: real-time feel in the sokol window. The software rasterizer shows the poses, not the motion at 60 Hz.
