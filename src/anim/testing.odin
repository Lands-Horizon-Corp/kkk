package anim

import "core:math/linalg"
import "../sim"

// Test support, not for game code. tests/anim lives outside this package and sees only its public API;
// these thin wrappers expose the few private internals the tests need. No behaviour of their own.

// Fixed -> f32 (the private `fx`).
test_fx :: proc "contextless" (x: sim.Fixed) -> f32 {
	return fx(x)
}

// Stride length (m) of the forward walk gait.
test_walk_f_stride :: proc "contextless" () -> f32 {
	return WALK_F_GAIT.stride
}

// Largest distance between a solved hand / foot joint and its requested IK target for fighter `f`
// (standing at the origin, facing +x, left = +z). A reachable pose gives ~0.
test_ik_miss :: proc "contextless" (f: ^sim.Fighter, who: int) -> f32 {
	fr := Frame{o = {}, f = {1, 0, 0}, l = {0, 0, 1}}
	spec := build_spec(f, who)
	p := solve(&spec, fr)
	worst: f32
	for s in Side {
		worst = max(worst, linalg.length(p.hand[s] - to_world(fr, spec.hand[s])))
		worst = max(worst, linalg.length(p.foot[s] - to_world(fr, spec.foot[s])))
	}
	return worst
}

// Stride lengths (m) of the backward walk and the dash / run gait.
test_walk_b_stride :: proc "contextless" () -> f32 {
	return WALK_B_GAIT.stride
}

test_dash_stride :: proc "contextless" () -> f32 {
	return DASH_GAIT.stride
}

// Centre and radius of the tucked roll ball (pelvis relative).
test_ball_pivot :: proc "contextless" () -> (c: V3, r: f32) {
	return ball_pivot()
}
