package sim_tests

// CATEGORY: LAND. Landing (ADR 0014): every jump touchdown enters Landing (LANDING_FRAMES); the last frame reads the
// held keys through recover_free (b Guard, d/b Crouch_Block, d Crouch, f Walk_F, u Pre_Jump, else Neutral), no dead
// frame. `make test-cat CAT=land`.

import "core:testing"

// P1 mid-air about to touch down on the next step.
ld_jumper :: proc() -> (s: Game_State) {
	init(&s)
	f := &s.fighters[0]
	enter_state(f, .Jump)
	f.y = 10
	f.vy = -100
	return
}

// Steps until P1 is in Landing; returns the step count (the landing step is the last one).
ld_to_landing :: proc(s: ^Game_State, inp: Input = {}) -> int {
	n := 0
	for s.fighters[0].state != .Landing && n < 200 {
		step(s, {inp, {}})
		n += 1
	}
	return n
}

@(test)
test_land_happy_every_jump_lands_into_landing_then_neutral :: proc(t: ^testing.T) {
	for dir in ([?]Input{{}, FWD, BACK}) {
		s: Game_State
		init(&s)
		run(&s, KU | dir, {}, PREJUMP_DIAG_FRAMES + 1)
		for s.fighters[0].state != .Landing {step(&s, {{}, {}})}
		testing.expect_value(t, s.fighters[0].y, Fixed(0))
		for k in 0 ..< LANDING_FRAMES {
			testing.expectf(t, s.fighters[0].state == .Landing && s.fighters[0].state_frame == i32(k), "landing frame %d: %v/%d", k, s.fighters[0].state, s.fighters[0].state_frame)
			step(&s, {{}, {}})
		}
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	}
}

@(test)
test_land_happy_held_keys_pick_the_next_state_on_the_last_frame :: proc(t: ^testing.T) {
	Case :: struct {
		held: Input,
		want: Fighter_State,
	}
	cases := [?]Case{{BACK, .Guard}, {Input{.Down, .Left}, .Crouch_Block}, {KD, .Crouch}, {FWD, .Walk_F}, {{}, .Neutral}, {KU, .Pre_Jump}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := ld_jumper()
			if idx == 1 {s = ld_jumper(); s.fighters[1], s.fighters[0] = s.fighters[0], s.fighters[1]; s.fighters[0].pos, s.fighters[1].pos = {fixed_neg(2 * FIXED_ONE), 0}, {2 * FIXED_ONE, 0}; s.fighters[0].face, s.fighters[1].face = {FIXED_ONE, 0}, {fixed_neg(FIXED_ONE), 0}}
			inp: [2]Input
			inp[idx] = idx == 0 ? c.held : mirror(c.held)
			for s.fighters[idx].state != .Landing {step(&s, {{}, {}})}
			for _ in 0 ..< LANDING_FRAMES - 1 {step(&s, {{}, {}})} // keys are only read on the last frame
			testing.expect_value(t, s.fighters[idx].state, Fighter_State.Landing)
			step(&s, inp)
			testing.expectf(t, s.fighters[idx].state == c.want, "P%d held %v: got %v want %v", idx + 1, c.held, s.fighters[idx].state, c.want)
			testing.expect(t, s.fighters[idx].state_frame == 0 || c.want == .Neutral)
		}
	}
}

@(test)
test_land_sad_early_presses_do_not_cancel_and_are_not_buffered :: proc(t: ^testing.T) {
	s := ld_jumper()
	for s.fighters[0].state != .Landing {step(&s, {{}, {}})}
	step(&s, {BACK, {}}) // b pressed on landing frame 1 and released
	step(&s, {{}, {}})
	step(&s, {{.Down, .Left}, {}})
	step(&s, {{}, {}}) // frame 4 reached with nothing held: Neutral
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	// premature dash / sidestep / attack inputs are locked out
	s = ld_jumper()
	for s.fighters[0].state != .Landing {step(&s, {{}, {}})}
	run(&s, {.B1}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Landing)
}

@(test)
test_land_sad_zero_height_hop_and_overshoot_clamp :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	enter_state(&s.fighters[0], .Jump) // y = 0, vy = 0: touches down on the first step
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Landing)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	// a huge downward speed clamps to the floor (sanitize bounds vy; jump_exit zeroes y)
	init(&s)
	enter_state(&s.fighters[0], .Jump)
	s.fighters[0].y = 5
	s.fighters[0].vy = fixed_neg(FIXED_ONE * 50)
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Landing)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	testing.expect_value(t, s.fighters[0].vy, Fixed(0))
}

@(test)
test_land_poison_hostile_counters_in_landing :: proc(t: ^testing.T) {
	for sf in ([?]i32{-500, -1, 0, 3, 4, 5, 1000, STATE_FRAME_CAP + 9}) {
		s: Game_State
		init(&s)
		enter_state(&s.fighters[0], .Landing)
		s.fighters[0].state_frame = sf
		s.fighters[0].y = FIXED_ONE // hostile height outside a jump
		s.fighters[0].vy = 77
		for _ in 0 ..< 100 {
			step(&s, {{}, {}})
			testing.expect_value(t, check_invariants(&s, -1), "")
		}
		testing.expect(t, s.fighters[0].state != .Landing)
	}
}

@(test)
test_land_sync_rollback_on_the_exact_landing_frame :: proc(t: ^testing.T) {
	s := ld_jumper()
	n := ld_to_landing(&s)
	testing.expect(t, n >= 1)
	// snapshot taken one step BEFORE touchdown and exactly ON it
	for pre in 0 ..< 2 {
		s = ld_jumper()
		if pre == 0 {step(&s, {{}, {}})}
		snap := s
		run(&s, BACK, {}, 12)
		a := s
		s = snap
		run(&s, BACK, {}, 12)
		testing.expect(t, a == s)
	}
}

@(test)
test_land_chaos_repeated_jumps_hold_the_invariants :: proc(t: ^testing.T) {
	r := rng_seed(31337)
	fz: [2]Fuzzer
	s: Game_State
	init(&s)
	seen: bit_set[Fighter_State]
	for k in 0 ..< 4000 {
		i1 := fz_next(&fz[0], &r)
		if k % 3 != 0 {i1 += {.Up}} // jump-heavy
		step(&s, {i1, fz_next(&fz[1], &r)})
		seen += {s.fighters[0].state}
		msg := check_invariants(&s, k + 1)
		testing.expectf(t, msg == "", "frame %d: %s", k, msg)
	}
	testing.expect(t, .Landing in seen)
}

@(test)
test_land_sync_hold_up_hops_forever_with_a_landing_each_time :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	landings := 0
	prev := Fighter_State.Neutral
	for _ in 0 ..< 400 {
		step(&s, {{.Up}, mirror({.Up})})
		testing.expect_value(t, s.fighters[1].state, s.fighters[0].state)
		if s.fighters[0].state == .Landing && prev != .Landing {landings += 1}
		prev = s.fighters[0].state
	}
	testing.expect(t, landings >= 8)
}
