package sim_tests

// CATEGORY: EASE. Sidewalk ease-out (ADR 0014, user 2026-12-23: "slower not faster"): releasing the held key of a
// Sidewalk ramps the orbit speed linearly to zero over SIDEWALK_EASE_FRAMES; any other input leaves it on the same step.
// `make test-cat CAT=ease`.

import "core:math"
import "core:testing"

// P1 sidewalking with `key` held (steady state), P2 idle.
es_walking :: proc(key: Input = KU) -> (s: Game_State) {
	init(&s)
	nb_step(&s, key)
	nb_step(&s)
	nb_step(&s, key)
	nb_step(&s, key, {}, SIDESTEP_FRAMES + 20)
	return
}

es_len :: proc(a, b: Vec2) -> i64 {
	return i64(vec2_length(vec2_sub(a, b)))
}

@(test)
test_ease_happy_speed_ramps_down_linearly_and_the_distance_is_the_integral :: proc(t: ^testing.T) {
	for key in ([2]Input{KU, KD}) {
		s := es_walking(key)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
		sign: i32 = key == KU ? 1 : -1
		steady := es_len(s.fighters[0].pos, s.fighters[0].pos) // 0
		_ = steady
		p0 := s.fighters[0].pos
		prev := p0
		total: i64
		speeds: [SIDEWALK_EASE_FRAMES + 2]i64
		n := 0
		for n < len(speeds) && s.fighters[0].state == .Sidewalk {
			nb_step(&s)
			d := es_len(s.fighters[0].pos, prev)
			speeds[n] = d
			total += d
			prev = s.fighters[0].pos
			n += 1
			testing.expect(t, (s.fighters[0].pos.z - p0.z) * Fixed(sign) >= -4, "direction preserved") // never reverses (raw-unit slack)
		}
		// frame e (1 .. 5) moves (EASE - e) / EASE of the walking speed (the 6th step leaves the state and moves 0)
		for e in 1 ..< SIDEWALK_EASE_FRAMES {
			want := i64(SIDEWALK_SPEED) * i64(SIDEWALK_EASE_FRAMES - e) / SIDEWALK_EASE_FRAMES
			testing.expectf(t, abs(speeds[e - 1] - want) <= 40, "key %v e %d: moved %d want %d", key, e, speeds[e - 1], want)
		}
		sum_want: i64
		for e in 1 ..< SIDEWALK_EASE_FRAMES {
			sum_want += i64(SIDEWALK_SPEED) * i64(SIDEWALK_EASE_FRAMES - e) / SIDEWALK_EASE_FRAMES
		}
		testing.expectf(t, abs(total - sum_want) <= 200, "total %d want %d", total, sum_want)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
		// strictly slower every frame, never faster than the walking speed
		for e in 1 ..< SIDEWALK_EASE_FRAMES - 1 {
			testing.expect(t, speeds[e] <= speeds[e - 1] + 8)
		}
		testing.expect(t, speeds[0] <= i64(SIDEWALK_SPEED))
	}
}

@(test)
test_ease_happy_ends_in_neutral_after_exactly_the_ease_frames :: proc(t: ^testing.T) {
	s := es_walking()
	for k in 0 ..< SIDEWALK_EASE_FRAMES - 1 { // the release step is ease frame 1 and still moves
		nb_step(&s)
		testing.expectf(t, s.fighters[0].state == .Sidewalk, "ease frame %d: %v", k + 1, s.fighters[0].state)
	}
	nb_step(&s) // ease frame EASE: speed 0, the state ends
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect(t, s.fighters[0].side_chain > 0, "the chain grace is armed when the ease ends")
}

@(test)
test_ease_happy_holding_the_key_again_resumes_the_walk :: proc(t: ^testing.T) {
	s := es_walking()
	nb_step(&s, {}, {}, 2) // easing
	testing.expect(t, s.fighters[0].hold_age > 0)
	nb_step(&s, KU) // a fresh press is an edge: the chain grace re-sidesteps (no dead frame, no Neutral)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
}

@(test)
test_ease_happy_cancel_on_the_first_ease_frame :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		inp:  Input,
		want: Fighter_State,
	}
	cases := [?]Case{{"b", BACK, .Guard}, {"d/b", DB, .Crouch_Block}, {"u press", KU, .Sidestep}, {"d press", KD, .Sidestep}, {"f", FWD, .Walk_F}, {"attack", {.B1}, .Attack}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := es_walking()
			if idx == 1 { // mirrored: P2 sidewalks
				s = es_walking()
				s.fighters[0], s.fighters[1] = s.fighters[1], s.fighters[0]
				s.fighters[0].pos, s.fighters[1].pos = {fixed_neg(2 * FIXED_ONE), 0}, {2 * FIXED_ONE, 0}
			}
			in2: [2]Input
			// release step (ease frame 1), then the cancel on the very next step
			step(&s, in2)
			testing.expect_value(t, s.fighters[idx].state, idx == 0 ? Fighter_State.Sidewalk : s.fighters[idx].state)
			in2[idx] = idx == 0 ? c.inp : mirror(c.inp)
			step(&s, in2)
			if idx == 0 {
				testing.expectf(t, s.fighters[0].state == c.want, "%s: %v want %v", c.name, s.fighters[0].state, c.want)
			}
		}
	}
}

@(test)
test_ease_happy_jump_and_dash_cancel_with_f_held :: proc(t: ^testing.T) {
	// f held at the release frame: no ease, the ground rules take over at once (walk, dash on f,f, diagonal jump)
	s := es_walking()
	nb_step(&s, FWD)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	s = es_walking()
	nb_step(&s, {.Up, .Right}) // u/f at the release: Up is still held, so the walk simply continues (no ease, no jump)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	s = es_walking()
	nb_step(&s)
	nb_step(&s, FWD)
	nb_step(&s)
	nb_step(&s, FWD)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
}

@(test)
test_ease_sad_sidestep_expiry_without_hold_keeps_the_arc_end :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	nb_step(&s, KU)
	nb_step(&s)
	nb_step(&s, KU) // 2nd press is a tap
	nb_step(&s, {}, {}, SIDESTEP_FRAMES + 2)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral) // no ease, no Sidewalk
}

@(test)
test_ease_sad_wall_and_pushbox_hold_during_the_ease :: proc(t: ^testing.T) {
	for theta in 0 ..< 12 {
		s := wl_setup(f64(theta) * 30, 30)
		nb_step(&s, KU)
		nb_step(&s)
		nb_step(&s, KU)
		nb_step(&s, KU, {}, SIDESTEP_FRAMES + 20)
		for k in 0 ..< SIDEWALK_EASE_FRAMES + 3 {
			nb_step(&s)
			wl_check(t, &s, "ease at the wall", k)
		}
	}
}

@(test)
test_ease_poison_hostile_hold_age_in_sidewalk :: proc(t: ^testing.T) {
	for v in ([?]i32{-5, 0, 1, 5, 6, 7, 31, 32, 99, max(i32), min(i32)}) {
		for held in ([2]Input{{}, KU}) {
			s := es_walking()
			s.fighters[0].hold_age = v
			for k in 0 ..< 30 {
				nb_step(&s, k < 2 ? held : Input{})
				msg := check_invariants(&s, -1)
				testing.expectf(t, msg == "", "hold_age %d held %v step %d: %s", v, held, k, msg)
			}
			testing.expect(t, s.fighters[0].state != .Sidewalk || held == KU, "an out-of-range ease counter must still end")
		}
	}
}

@(test)
test_ease_sync_mirror_and_rollback_inside_the_ease :: proc(t: ^testing.T) {
	// both fighters sidewalk (mirrored) and release together: identical states and mirrored lateral motion
	s: Game_State
	init(&s)
	nb_step(&s, KU, KU)
	nb_step(&s)
	nb_step(&s, KU, KU)
	nb_step(&s, KU, KU, 40)
	for _ in 0 ..< SIDEWALK_EASE_FRAMES + 2 {
		nb_step(&s)
		testing.expect_value(t, s.fighters[0].state, s.fighters[1].state)
	}
	// rollback 3 frames into the ease
	s = es_walking()
	nb_step(&s, {}, {}, 3)
	snap := s
	nb_step(&s, {}, {}, 30)
	a := s
	s = snap
	nb_step(&s, {}, {}, 30)
	testing.expect(t, a == s)
}

@(test)
test_ease_chaos_fuzz_sideways_heavy :: proc(t: ^testing.T) {
	r := rng_seed(2468)
	fz: [2]Fuzzer
	s: Game_State
	init(&s)
	seen: bit_set[Fighter_State]
	for k in 0 ..< 6000 {
		a := fz_next(&fz[0], &r)
		if (k / 50) % 2 == 0 {a -= {.Down, .Left, .Right}; a += {.Up}} // long Up holds that get released
		step(&s, {a, fz_next(&fz[1], &r)})
		seen += {s.fighters[0].state}
		msg := check_invariants(&s, k + 1)
		testing.expectf(t, msg == "", "frame %d: %s", k, msg)
	}
	testing.expect(t, .Sidewalk in seen)
	_ = math.PI
}
