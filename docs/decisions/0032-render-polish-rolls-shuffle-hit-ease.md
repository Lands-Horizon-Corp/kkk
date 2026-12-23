# 0032 Render polish: continuous rolls, shuffle step, Hit_Stun ease, provisional hold

Status: accepted. Amends ADR 0030 (relaxed limits). Render side only: `src/sim` is untouched, `pose_for` stays a pure function of the sim state, the blender is never hashed.

## Decisions

1. **Rolls are continuous.** Side and tech rolls are a log roll (body along the forward axis, limbs folded, turn spread over the whole roll, rise via `smooth((p-0.55)/0.45)`). Pitch rolls (F, B, FL, FR) are a tumble with a separate torso curl and limb tuck, eased in and out of the lying pose and the ball. `floor_ok` lifts pelvis, feet and hands so no joint is under the floor. No foot is planted during a roll, so the slide metric is 0.
2. **Per-class roll limits** (`smooth.roll_limits`, replaces the single 0.75 / 0.22 / 0.90): log rolls joint 0.50, pelvis 0.19, lean 0.33; Quick_Back_Roll 0.55 / 0.22 / 0.78; tumbles 0.44 / 0.21 / 0.50. The lean stays above the normal 0.30 because a full turn cannot meet it (450 degrees in 24 ticks is 0.33 rad per tick even at constant speed).
3. **Shuffle step** for a shoved Neutral, Guard, Crouch, Crouch_Block, Block_Stun, Attack and similar stances: planted feet are world-anchored, a foot steps over 3 ticks once 0.08 m behind its rest place, with a counter-lean (not in Attack). Skid limit 0.06 to 0.012 m per tick; gait states shoved against their direction 0.03 (`LIM_SKID_GAIT`, measured 0.022).
4. **Wake_Stand, Wake_Crouch, Quick_Stand and the post-roll stand** flag no foot planted while they move: slide limit is the normal 0.012 (the 0.085 roll and 0.03 Wake_Stand relaxations are removed).
5. **Hit_Stun entry** blends over `HIT_EASE_TICKS = 2` (was a one-tick pop of up to 1.13 m). Limits for ticks 0..2: joint 0.50, pelvis 0.25, lean 0.45 (measured 0.48 / 0.224 / 0.422); no longer exempt.
6. **Provisional hold.** While `sim.attack_provisional(f)` (a non-chord single in its first 3 ticks, which the sim may still cancel for a reserved chord), the blender holds the previous pose. The windup then starts 3 ticks later but is finished before the first live frame, so the pose at the hit frame is unchanged (test). The reserved-chord flash is no longer drawn.
7. **A d+ move from a held crouch leaves the squat in `SQUAT_EXIT_BLEND = CROUCH_START_HURT_FRAMES - 2 = 3` ticks.** The sim (ADR 0031) gives the crouch hurt cylinder for 5 frames only; the old 8 tick rise left the head at 1.34 / 1.43 / 1.52 m on frames 6 to 8 (d+1, d/b+2, d/b+3 graybox) under the standing cylinder. Measured: a 5 tick ease still left frame 6 at 1.43 m and a 4 tick one at 1.50 m, because the target pose itself is not yet at full height; 3 passes the ADR 0027 test unchanged (head inside the standing cylinder from frame 6 on) with no pelvis step above the limit (combo worst pelvis 0.129 m). `squat_test.odin` was not edited.
8. **A cancelled hold eases out.** The provisional hold (6) froze the drawn pose, but the sim state kept running: in chain [crouch >6> d+4 >0> 2,1] the d+4 press was cancelled (clean cancel, ADR 0031) while the body was still rising out of the crouch, and tick 26 Attack@1 -> Neutral@8 jumped the pelvis 0.705 -> 0.883 m (0.178 m, limit 0.15). The blender now remembers a hold (`Blender.held`); the first call after it that is not an Attack counts as a state change (ease from the held pose, `base = sf`), the pelvis then moves 0.027 / 0.040 / 0.045 m per tick. Test `hold_release_test.odin`.
9. New `Spec` fields `elbow_out`, `pole_pitch`, `pole_follow` (IK pole control for folded limbs).

## Still relaxed

Roll lean (above), the roll joint and pelvis limits slightly above normal, Hit_Stun entry as in 5, gait skid 0.03.

## Consequences

`make smooth`: 0 hard exceedances. Tests: `roll_test.odin` (3), `shuffle_test.odin` (5), `hold_release_test.odin` (1), a rewritten roll axis test. Tech_Roll could not be reached by a shots script; it is covered by pose-level tests only. Number 0032 because the sim work used 0031.
