# 0020. Movement animation audit: render-side Blender, measured gait travel, crouch punch posture

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The user plays the game and says the movement animation does not look like Tekken 8 (no more detail; areas selected: walk / dash / run / backdash, sidestep / sidewalk, crouch / jump / landing, back-turned / guard / wall slide, crouch punches). The agent has no window, so the rig was audited with measurements instead: `tests/anim/move_harness.odin` runs the REAL sim (`game:sim`) with scripted inputs and records the pose of P1 each tick; every number below comes from it. Constraint: `src/sim` unchanged (golden hashes, sim tests untouched); floats only in `src/anim` / `src/render`.

Findings (pure `pose_for`, before):

1. The sim changes state in ONE frame; `pose_for` is a pure function of the state, so every state change popped. Largest single-tick changes (fighter frame): Neutral -> Crouch head 0.82 m / pelvis 0.48 m / lean 0.62 rad; Walk start foot 0.36 m, Walk_F stop foot 0.345 m; Dash stop pelvis 0.162 m, lean 0.24 rad; Run stop hand 0.43 m; Run -> Guard hand 0.48 m; Pre_Jump -> Jump hand 0.58 m, pelvis 0.27 m; Jump -> Landing pelvis 0.19 m; attack started from a crouch head 0.82 m (the Attack pose is always the STANDING one).
2. Planted feet slid in the world: Walk_F entry ramp 0.108 m per tick, Dash_F entry 0.222, Backdash 0.091 (feet flagged planted while the body glides), attack slide-step 0.180, Bt_Turn 0.064, Sidewalk ease-out 0.025, wall slide 0.034. Steady gaits were exact (0.000) because phase = nominal speed x `state_frame`, which is wrong whenever the body does not move at the nominal speed (wall, pushbox, ease-out).
3. Crouch punches (d+1, d/b+2, d/f+1, d/f+2) were drawn standing (pelvis 0.76 to 0.88 m, head 1.70 m); the crouch itself had its head top 0.18 m above the 1.0 m sim hurt cylinder.
4. Jump: the rising / falling arm change was a hard flip (elbow 0.173 m in one tick).
5. Stride vs speed in steady gait, mirror P1 / P2, bone lengths, NaN: already fine (no change needed).

## Decision

1. **`anim.blend_pose` + `Blender`** (`src/anim/blend.odin`), the only new state, render-side (`render.blenders`, reset in `reset_effects`, not in `Game_State`, not hashed). `pose_for` stays pure and tested. The Blender (a) eases the last drawn SPEC into the new one over 2 to 4 sim frames at a state / move-row / restarted-`state_frame` change (spec lerp, so bone lengths stay exact), and (b) drives the gait phase from the measured body travel along the gait axis instead of nominal speed x `state_frame`. It keys on `Game_State.frame` and caches per frame, so skipped or repeated render frames are fine; a rewound counter or a gap above 8 frames restarts it.
2. **Never blended:** Hit_Stun, Air_Hit, Kd_Bounce, the grounded four and the wake / roll / tech family (impact and authored falls). **Attacks:** the ease into an Attack lasts at most `startup - 2` frames, so it is finished one frame before the first live frame and the strike tip is exactly at `sim.attack_volume` on every active frame (tested for all move rows from stand, walk and crouch and for the four links).
3. **Pose fixes:** gait entry ramps removed (the Blender eases); Backdash and Bt_Turn feet not planted; the attack slide-step flags planted only on frames where the body stands; crouch pelvis 0.40 -> 0.33 m; jump tuck builds over 6 f, apex-eased arms.
4. **Crouch punches:** `Move_Def.dir` D / DB = fully ducked, DF = 55 percent; the attack pose starts from the crouch pose, the body stays low, the strike height is the lower part of the Mid band (0.74 m, inside it). The sim hurt cylinder is NOT changed (see below).

## Consequences

- Measured after (same scripts): no tick above 0.30 m joint / 0.15 m pelvis / 0.30 rad lean in any scripted sequence (excluding the attack strike and the Hit_Stun impact); crouch entry now 0.22 m / 0.14 m per tick over 5 ticks; planted slide 0.012 m per tick or less everywhere (0.022 on a wall, 0.02 in Rising), steady gait 0.000; Backdash / Bt_Turn not planted; attack entry / exit from stand and crouch 0.09 m joint, 0.05 m pelvis. Full table: [render.md](../systems/render.md) "Movement audit". 16 new tests `test_move_*` (anim 30 -> 46); one existing assertion relaxed (`test_anim_strike_tip_matches_sim_hit_volume`: "limb is home" threshold 0.3 -> 0.2 m, because a crouched guard hand starts 0.28 m from the volume centre).
- The figure lags the sim by up to 5 frames (83 ms) into a crouch and 3 to 4 frames at other changes; the hurt box follows the sim immediately. A crouching figure may therefore show its head above the hurt box for a few frames. Documented trade-off; shorter eases pop more.
- ADR 0008 decision 2 ("no render-side accumulators") is relaxed: the Blender is one. LOW LATENCY vs SMOOTH still agree (both call it with the same `state.frame`); replays render the same figure as long as every tick is drawn; dropped render frames (a skipped state) change the easing slightly, never the sim.
- The pure `pose_for` poses are still what tests/older code call; the renderer is the only user of `blend_pose` (and the F1 overlay, cached).

## Not verified / open

- No window: nothing was looked at. The guard rails are numeric (continuity, slide, strike tip, posture); whether it feels like Tekken 8 needs the user's eyes. Watch list in render.md.
- Sim rule found: `is_crouched` has no Attack case, so d+1 / d/b+2 keep the standing 1.8 m hurt cylinder while the figure ducks (a High still hits it). Changing that is a gameplay decision (hashes, Phase 6 WS / crouching moves) and needs its own ADR.
- Wall slide: only the part of the slide along the gait axis turns the legs; the sideways part still shows as a foot slide (0.019 m per tick, was 0.034).
- Gait entry still brings one foot off the ground by blend, not by a true first step; planted-foot IK pinning in the world is not implemented (feet are exact only inside steady gaits).
- Jump takeoff arms move 0.19 m per tick at most, Pre_Jump of an `u/f` jump (3 f load) 0.27 m: bounded by the sim's 3 f pre-jump.

## Rejected alternatives

- Longer or per-joint adaptive eases: more code, more lag; the single weight function is enough for the guard rails.
- Put the blend into the pure `pose_for` (needs the previous state, which the sim does not store): would need new sim fields (hash change).
- Change the sim hurt cylinder for crouch attacks or add an animation state to `Fighter`: out of scope (sim frozen).
