package anim

// Crouch movement poses (sim states Crouch_Walk and Crouch_Dash, ADR 0012). Both start from the plain crouch
// (crouch_spec: head about 0.95 m up, hurt volume HURT_CROUCH_H) so they duck highs exactly like it.
import "core:math"
import "../sim"

// Low shuffle: short stride, feet barely lifted. The planted foot slides back at exactly CROUCH_WALK_SPEED.
@(private)
CROUCH_WALK_GAIT :: Gait{0.50, 0.60, 0.05}

// Crouch_Walk: the crouch with the feet alternating along the facing axis; the pelvis dips a little on each step.
@(private)
crouch_walk_spec :: proc "contextless" (sf: i32, travel: f32) -> Spec {
	base := crouch_spec(false)
	s := base
	ph := gait_dist(travel, 0, fx(sim.CROUCH_WALK_SPEED), sf) / CROUCH_WALK_GAIT.stride
	apply_gait(&s, CROUCH_WALK_GAIT, ph, 1, 0, {1, 0, 0})
	s.pelvis.z = base.pelvis.z - 0.015 * (0.5 + 0.5 * math.cos(4 * math.PI * ph))
	return lerp_spec(base, s, clamp(f32(sf) / 4, 0, 1))
}

// Crouch_Dash: a low slide-step from the squat (ADR 0025). Down a little, the front foot reaches forward and the back foot
// trails while the body glides, both feet skimming the floor and both knees staying bent (no kneeling lunge), then the legs
// gather back under the body for the exit. Feet are not planted mid-slide.
@(private)
crouch_dash_spec :: proc "contextless" (sf: i32) -> Spec {
	base := crouch_spec(false)
	t := clamp(f32(sf) / f32(sim.CROUCH_DASH_FRAMES), 0, 1)
	k := math.sin(math.PI * t) // 0 at both ends, 1 mid-slide
	s := base
	s.pelvis.z = base.pelvis.z - 0.03 * k
	s.pelvis.x = base.pelvis.x + 0.08 * k
	s.lean_f = base.lean_f + 0.10 * k
	s.foot[.L] = base.foot[.L] + V3{0.22 * k, 0, 0.02 * k}
	s.foot[.R] = base.foot[.R] + V3{-0.14 * k, 0, 0.03 * k}
	s.leg_fix = 1 // the trailing foot is behind the hip: keep its knee bending forward (ik2, ADR 0022)
	for side in Side {
		s.planted[side] = k < 0.05
	}
	rel := HAND_GUARD
	for side in Side {
		rel[side].x -= 0.12 * k
		rel[side].z -= 0.06 * k
	}
	set_hands(&s, rel)
	return s
}
