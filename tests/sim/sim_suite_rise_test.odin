package sim_tests

// CATEGORY: RISE. Full crouch and the crouch-rise (WS) window (ADR 0014): the crouch-posture counter (hold_age),
// FULL_CROUCH_FRAMES = 11, Rising only after a FULL crouch, straight to the held keys after a partial one, and the
// cancels out of Rising. `make test-cat CAT=rise`.

import "core:testing"

// P1 holds d for `h` steps (the plain crouch starts on step 7, so h - 7 posture frames pass before the release step).
rs_after_hold :: proc(h: int, release: Input = {}) -> (s: Game_State) {
	init(&s)
	run(&s, KD, {}, h)
	step(&s, {release, {}})
	return
}

@(test)
test_rise_happy_exactly_11_posture_frames_open_the_window :: proc(t: ^testing.T) {
	s := rs_after_hold(17) // 10 posture frames: partial
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	s = rs_after_hold(18) // 11 posture frames: full
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	// is_full_crouch flips on the 11th posture frame
	init(&s)
	run(&s, KD, {}, 17)
	testing.expect(t, !is_full_crouch(&s.fighters[0]))
	run(&s, KD, {}, 1)
	testing.expect(t, is_full_crouch(&s.fighters[0]))
	testing.expect_value(t, s.fighters[0].hold_age, i32(FULL_CROUCH_FRAMES))
}

@(test)
test_rise_happy_window_length_and_no_dead_frame :: proc(t: ^testing.T) {
	s := rs_after_hold(30)
	for k in 0 ..< WS_WINDOW_FRAMES {
		testing.expectf(t, s.fighters[0].state == .Rising && s.fighters[0].state_frame == i32(k), "window frame %d: %v", k, s.fighters[0].state)
		step(&s, {{}, {}})
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_rise_happy_partial_release_goes_straight_to_the_held_keys :: proc(t: ^testing.T) {
	// f held at the release: Walk_F on the release step (no Neutral frame, no window)
	s := rs_after_hold(12, FWD)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	s = rs_after_hold(12, BACK)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	s = rs_after_hold(12, {})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	// a full crouch with b held skips the window too
	s = rs_after_hold(30, BACK)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	// f held after a full crouch: the window opens
	s = rs_after_hold(30, FWD)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
}

@(test)
test_rise_happy_counter_survives_crouch_block_toggles :: proc(t: ^testing.T) {
	init_s :: proc(frames: int) -> (s: Game_State) {
		init(&s)
		run(&s, DB, {}, 4) // Crouch_Block, posture frames 1..4
		run(&s, KD, {}, 4) // Crouch (b released), 5..8
		run(&s, DB, {}, frames - 8) // Crouch_Block again
		return
	}
	s := init_s(11)
	testing.expect(t, is_full_crouch(&s.fighters[0]))
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	s = init_s(10)
	testing.expect(t, !is_full_crouch(&s.fighters[0]))
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_rise_happy_d_b_then_b_is_a_guard_with_no_dead_frame :: proc(t: ^testing.T) {
	for held in ([?]int{4, 30}) { // partial and full crouch
		s: Game_State
		init(&s)
		run(&s, DB, {}, held)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
		step(&s, {BACK, {}})
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	}
}

@(test)
test_rise_happy_one_frame_release_resets_the_counter :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	run(&s, KD, {}, 30)
	step(&s, {{}, {}}) // 1 f release: Rising
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	run(&s, KD, {}, 1) // pressed again: Rising>Crouch
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	testing.expect_value(t, s.fighters[0].hold_age, i32(1)) // a fresh posture
	run(&s, KD, {}, 4)
	step(&s, {{}, {}}) // 5 posture frames: partial
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_rise_happy_cancels_out_of_rising :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		segs: []Seg,
		want: Fighter_State,
	}
	cases := [?]Case{
		{"b (held 2 f)", {{BACK, 2}}, .Guard},
		{"d", {{KD, 1}}, .Crouch},
		{"d/b", {{DB, 1}}, .Crouch_Block},
		{"f,f", {{FWD, 1}, {{}, 1}, {FWD, 1}}, .Dash_F},
		{"b,b", {{BACK, 1}, {{}, 1}, {BACK, 1}}, .Backdash},
		{"u,u", {{KU, 1}, {{}, 1}, {KU, 1}}, .Sidestep},
		{"d,d", {{KD, 1}, {{}, 1}, {KD, 1}}, .Sidestep},
	}
	for c in cases {
		for idx in 0 ..< 2 {
			s: Game_State
			init(&s)
			run(&s, idx == 0 ? KD : {}, idx == 1 ? KD : {}, 30)
			step(&s, {{}, {}})
			testing.expect_value(t, s.fighters[idx].state, Fighter_State.Rising)
			for g in c.segs {
				for _ in 0 ..< g.n {
					in1, in2 := g.inp, mirror(g.inp)
					step(&s, idx == 0 ? [2]Input{in1, {}} : [2]Input{{}, in2})
				}
			}
			testing.expectf(t, s.fighters[idx].state == c.want, "P%d %s: %v want %v", idx + 1, c.name, s.fighters[idx].state, c.want)
		}
	}
}

@(test)
test_rise_poison_hostile_counter_in_crouch :: proc(t: ^testing.T) {
	for v in ([?]i32{-9, 0, 1, 10, 11, 31, 32, 500, max(i32), min(i32)}) {
		for st in ([?]Fighter_State{.Crouch, .Crouch_Block, .Crouch_Walk, .Bt_Crouch, .Crouch_Dash}) {
			s: Game_State
			init(&s)
			enter_state(&s.fighters[0], st)
			s.fighters[0].hold_age = v
			for k in 0 ..< 40 {
				step(&s, {k < 15 ? KD : {}, {}})
				msg := check_invariants(&s, -1)
				testing.expectf(t, msg == "", "hold_age %d in %v step %d: %s", v, st, k, msg)
			}
		}
	}
}

@(test)
test_rise_sync_rollback_inside_the_window :: proc(t: ^testing.T) {
	s := rs_after_hold(30)
	run(&s, {}, {}, 3)
	snap := s
	run(&s, KD, {}, 20)
	a := s
	s = snap
	run(&s, KD, {}, 20)
	testing.expect(t, a == s)
}

@(test)
test_rise_chaos_fuzz_crouch_heavy_holds_the_invariants :: proc(t: ^testing.T) {
	r := rng_seed(9001)
	fz: [2]Fuzzer
	s: Game_State
	init(&s)
	seen: bit_set[Fighter_State]
	for k in 0 ..< 6000 {
		a := fz_next(&fz[0], &r)
		if (k / 40) % 2 == 0 {a += {.Down}}
		step(&s, {a, fz_next(&fz[1], &r)})
		seen += {s.fighters[0].state}
		msg := check_invariants(&s, k + 1)
		testing.expectf(t, msg == "", "frame %d: %s", k, msg)
	}
	testing.expect(t, .Rising in seen)
}
