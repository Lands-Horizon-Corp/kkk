# 0008. Procedural humanoid rig (src/anim), render-only

- **Status:** accepted
- **Date:** 2026-12-22

## Context

The fighters were two capsules (cylinder + two spheres). The user wants to SEE hands and feet: alternating steps when walking, longer strides in dash / run, a cross-step in sidestep, a backpedal, a crouch, a jump tuck, a guard pose, and punches / kicks with the right limb (button 1 = left hand, 2 = right hand, 3 = left foot, 4 = right foot). There are no art assets yet (no models, no animations, no glTF pipeline; ADR 0004 only plans cgltf skinning later). The sim (ADR 0002 / 0005) is deterministic fixed-point and must not change: attack levels and numbers stay as in `combat.odin`, golden hashes stay identical, rollback / replays must look the same on every run, and LOW LATENCY vs SMOOTH render modes must show the same figure.

## Decision

1. New package `src/anim` (pure Odin, imports only `sim`, no sokol, unit-testable). `pose_for(f: ^sim.Fighter, who: int) -> Pose` returns world-space joints: pelvis, chest, neck, head, shoulders, elbows, hands, hips, knees, feet (L / R), plus per-foot `planted`, per-limb `striking` (Hand_L, Hand_R, Foot_L, Foot_R), `phase` and `gait`.
2. **Pure function of sim state, no render-side accumulators.** Gait phase = (distance covered) / stride, where distance = the sim's own per-state speed constant (`WALK_F_SPEED`, `DASH_SPEED`, `RUN_SPEED`, ...) times `state_frame`. Attack extension comes from `state_frame` against the row's startup / active / recovery. No wall clock, no `dt`, no previous pose. The same fighter fields always give the same pose (tested).
3. **Fixed bone lengths + two-bone IK.** Torso, neck, head, shoulder and hip offsets are fixed-length steps; arms and legs are solved by two-bone IK from the shoulder / hip to a hand / foot target. An unreachable target is clamped to the reachable shell, so bones never stretch (tested over 5000 random states). Planted feet move back at exactly the body speed (no skating, tested).
4. **Honest strikes.** The striking limb's tip is driven to the sim hit volume: forward distance = the row's `reach`, height = middle of the level's band (`sim.level_band`); `striking` is `sim.attack_active`. Tested against `sim.attack_volume` for all four attacks. The limb only visualises the existing move; combat numbers do not change.
5. **Exhaustive state switch.** `build_spec` has one case per `Fighter_State` and no `default`: a new sim state is a compile error until it gets a pose. Corrupted values fall back to the neutral pose and never produce NaN / Inf.
6. **Render only.** `src/render` draws the rig (bones as prisms, joints as spheres), keeps the capsule body as a fallback (`F3`) and adds a foot trail (`F4`, a render-side ring of the last 60 sim ticks, drawing only). Interpolation (SMOOTH) only translates the finished pose. Floats live only in render / anim, never in `src/sim` (`git diff src/sim` is empty).

## Consequences

- The user can read the movement (steps, strides, guard, which limb strikes) without any art; the F1 overlay prints planted / air per foot, stride phase and the striking limb.
- Attacks are "slide-step lunges": the whole body glides forward by a per-attack amount so the limb can reach the volume centre (a 0.95 to 1.1 m reach is longer than a 0.6 m arm or 0.9 m leg). It looks like a lunge, not a standing punch. Tunable in `ATK_LOOKS`.
- Hit-stun reaction, blocking recoil and the crouch are simple parametric poses, not authored animation. The crouch head is about 1.06 m versus the 1.0 m hurt cylinder.
- Poses do not blend across state changes (only a short ramp when entering a gait), so leaving a walk snaps back to the idle stance. **Amended by [0020](0020-movement-animation-audit.md):** `pose_for` stays pure, but the renderer now draws through a render-side `Blender` that eases state changes and drives the gait from measured travel.
- Cost: 2 poses per frame (a few dozen float ops each) plus the extra F1 call; negligible.

## Rejected alternatives

- **Keep capsules**: cannot show feet or hands. Kept only as the F3 fallback.
- **glTF skeleton + skinning now**: no art exists; the `Pose` type is the seam, so a `.glb` skeleton can later fill the same `Pose` behind `pose_for` and the renderer does not change.
- **Mocap / animation clips and blending**: needs assets and a blend tree; later, with authored moves (JSON frame data).
- **Stateful render-side animation (walk-cycle accumulator by `dt`)**: breaks replay / rollback consistency and makes LOW LATENCY vs SMOOTH disagree. Rejected.
- **Putting limb geometry into the sim**: would change hashed state and behaviour; hit volumes stay the sim's cylinders.
