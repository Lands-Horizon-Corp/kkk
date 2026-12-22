package sim

import "core:testing"

state_bytes :: proc(s: ^Game_State) -> []byte {
	return ([^]byte)(s)[:size_of(Game_State)]
}

states_equal :: proc(a, b: ^Game_State) -> bool {
	x, y := state_bytes(a), state_bytes(b)
	for i in 0 ..< len(x) {
		if x[i] != y[i] {return false}
	}
	return true
}

scripted_input :: proc(frame: u32) -> [2]Input {
	p0, p1: Input
	switch (frame / 20) % 6 {
	case 0: p0 = {.Right}
	case 1: p0 = {.Right, .Up}
	case 2: p0 = {.Left}
	case 3: p0 = {.Up}
	case 4: p0 = {.Left, .Light}
	case 5: p0 = {}
	}
	switch (frame / 30) % 4 {
	case 0: p1 = {.Left}
	case 1: p1 = {.Up, .Left}
	case 2: p1 = {.Right}
	case 3: p1 = {.Down}
	}
	return {p0, p1}
}

run :: proc(s: ^Game_State, from, to: u32) {
	for f in from ..< to {
		step(s, scripted_input(f))
	}
}

@(test)
test_fixed_math :: proc(t: ^testing.T) {
	a := fixed_from_int(3)
	b := fixed_from_int(-2)
	testing.expect_value(t, fixed_to_int(a), 3)
	testing.expect_value(t, fixed_mul(a, b), fixed_from_int(-6))
	testing.expect_value(t, fixed_div(fixed_from_int(7), fixed_from_int(2)), Fixed(7 << 15))
	testing.expect_value(t, fixed_abs(b), fixed_from_int(2))
	testing.expect_value(t, fixed_mul(FIXED_ONE >> 1, FIXED_ONE >> 1), FIXED_ONE >> 2)
	testing.expect_value(t, fixed_to_int(fixed_from_int(-5)), -5)
}

@(test)
test_determinism :: proc(t: ^testing.T) {
	a, b: Game_State
	init(&a)
	init(&b)
	run(&a, 0, 600)
	run(&b, 0, 600)
	testing.expect(t, states_equal(&a, &b))
	testing.expect_value(t, a.frame, 600)
}

@(test)
test_snapshot_restore :: proc(t: ^testing.T) {
	s, ref: Game_State
	init(&s)
	run(&s, 0, 100)
	snap := s
	run(&s, 100, 400)
	ref = s
	s = snap
	run(&s, 100, 400)
	testing.expect(t, states_equal(&s, &ref))
}

@(test)
test_movement_rules :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	for _ in 0 ..< 200 {step(&s, {{.Left}, {.Right}})}
	testing.expect_value(t, s.fighters[0].pos_x, -STAGE_HALF_WIDTH)
	testing.expect_value(t, s.fighters[1].pos_x, STAGE_HALF_WIDTH)

	init(&s)
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	for _ in 0 ..< 60 {step(&s, {})}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Idle)
	testing.expect_value(t, s.fighters[0].pos_y, GROUND_Y)
}

@(test)
test_rng :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	a := rng_next(&s)
	b := rng_next(&s)
	testing.expect(t, a != b && a != 0 && b != 0)
}
