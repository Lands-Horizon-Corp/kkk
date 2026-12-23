package sim_tests

// CATEGORY: BT. Back-turned stance (ADR 0014, docs/systems/movement.md section 22): Bt_Neutral, Bt_Walk_Away, Bt_Turn,
// Bt_Crouch, the 122 / 118 degree hysteresis, no guard while back-turned. `make test-cat CAT=bt`.
// Geometry helper: P1 stands at (-2, 0) facing +x; P2 is placed on a circle of radius 3 around P1 at `deg` degrees from
// P1's facing (0 = in front, 180 = directly behind).

import "core:math"
import "core:testing"

nb_fix :: proc(v: f64) -> Fixed {
	return Fixed(i64(math.round(v * f64(FIXED_ONE))))
}

nb_dir :: proc(from, to: Vec2) -> Vec2 {
	return vec2_normalize(vec2_sub(to, from))
}

// P1 idle Neutral facing +x, P2 on the circle at `deg`, P2 facing P1.
nb_place :: proc(deg: f64, radius := 3.0) -> (s: Game_State) {
	init(&s)
	s.fighters[0].pos = {fixed_neg(2 * FIXED_ONE), 0}
	s.fighters[0].face = {FIXED_ONE, 0}
	a := deg * math.PI / 180
	s.fighters[1].pos = {nb_fix(-2 + radius * math.cos(a)), nb_fix(radius * math.sin(a))}
	s.fighters[1].face = nb_dir(s.fighters[1].pos, s.fighters[0].pos)
	return
}

// Moves P2 to the circle point at `deg` without stepping (the orbit the opponent walked).
nb_orbit_to :: proc(s: ^Game_State, deg: f64, radius := 3.0) {
	a := deg * math.PI / 180
	s.fighters[1].pos = {nb_fix(-2 + radius * math.cos(a)), nb_fix(radius * math.sin(a))}
}

nb_step :: proc(s: ^Game_State, a: Input = {}, b: Input = {}, n := 1) {
	for _ in 0 ..< n {
		step(s, {a, b})
	}
}

nb_to_bt :: proc() -> Game_State {
	s := nb_place(150)
	nb_step(&s)
	return s
}

// ---------------------------------------------------------------- HAPPY

@(test)
test_bt_happy_orbit_entry_without_a_face_snap :: proc(t: ^testing.T) {
	s := nb_place(60)
	face0 := s.fighters[0].face
	// the opponent walks around P1 from 60 to 170 degrees, 1 degree per frame
	for k in 0 ..= 110 {
		nb_orbit_to(&s, 60 + f64(k))
		nb_step(&s)
		f := &s.fighters[0]
		testing.expect_value(t, f.face, face0) // an idle fighter never turns
		if 60 + f64(k) > 122.5 {
			testing.expectf(t, f.state == .Bt_Neutral, "deg %d: %v", 60 + k, f.state)
		} else if 60 + f64(k) < 121.5 {
			testing.expectf(t, f.state == .Neutral, "deg %d: %v", 60 + k, f.state)
		}
	}
}

@(test)
test_bt_happy_turn_into_guard_has_no_dead_frame :: proc(t: ^testing.T) {
	s := nb_to_bt()
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
	nb_step(&s, BACK) // b: Bt_Turn starts this step
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Turn)
	for k in 1 ..< BT_TURN_FRAMES {
		nb_step(&s, BACK)
		testing.expectf(t, s.fighters[0].state == .Bt_Turn, "turn frame %d: %v", k, s.fighters[0].state)
	}
	nb_step(&s, BACK) // last frame: b still held -> Guard in the SAME step (no Neutral frame)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	toward := nb_dir(s.fighters[0].pos, s.fighters[1].pos)
	testing.expect_value(t, s.fighters[0].face, toward) // the new facing is exact
}

@(test)
test_bt_happy_turn_without_b_ends_neutral_and_rotates_monotonically :: proc(t: ^testing.T) {
	s := nb_to_bt()
	nb_step(&s, BACK)
	prev := vec2_length(vec2_sub(s.fighters[0].face, nb_dir(s.fighters[0].pos, s.fighters[1].pos)))
	for _ in 1 ..< BT_TURN_FRAMES {
		nb_step(&s) // b released: the turn is committed
		cur := vec2_length(vec2_sub(s.fighters[0].face, nb_dir(s.fighters[0].pos, s.fighters[1].pos)))
		testing.expect(t, cur <= prev, "the face never turns away")
		prev = cur
	}
	nb_step(&s)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].face, nb_dir(s.fighters[0].pos, s.fighters[1].pos))
}

@(test)
test_bt_happy_walk_away_crouch_and_sidestep_stay_back_turned :: proc(t: ^testing.T) {
	s := nb_to_bt()
	x0 := s.fighters[0].pos
	nb_step(&s, FWD, {}, 10) // f = along the facing (away from the opponent behind)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Walk_Away)
	testing.expect(t, s.fighters[0].pos.x > x0.x)
	nb_step(&s, {.Down})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Crouch)
	nb_step(&s)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
	// u,u sidesteps; the face is kept and the fighter is back-turned again afterwards
	face0 := s.fighters[0].face
	nb_step(&s, KU)
	nb_step(&s)
	nb_step(&s, KU)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	nb_step(&s, {}, {}, SIDESTEP_FRAMES + 2)
	testing.expect_value(t, s.fighters[0].face, face0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
}

@(test)
test_bt_happy_hysteresis_exit_130_to_117 :: proc(t: ^testing.T) {
	s := nb_place(130)
	nb_step(&s)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
	face0 := s.fighters[0].face
	for deg in ([?]f64{125, 121, 119.5, 118.5}) { // inside the band: still back-turned
		nb_orbit_to(&s, deg)
		nb_step(&s)
		testing.expectf(t, s.fighters[0].state == .Bt_Neutral, "%v deg: %v", deg, s.fighters[0].state)
	}
	nb_orbit_to(&s, 117)
	nb_step(&s)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].face, face0) // exit never snaps the face
	// Bt_Crouch leaves to Crouch and keeps the full-crouch counter
	s = nb_place(130)
	nb_step(&s, {.Down}, {}, 3)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Crouch)
	c0 := s.fighters[0].hold_age
	nb_orbit_to(&s, 100)
	nb_step(&s, {.Down})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	testing.expect_value(t, s.fighters[0].hold_age, c0 + 1)
}

@(test)
test_bt_happy_oscillation_across_the_120_degree_edge_never_flickers :: proc(t: ^testing.T) {
	// 119.5 <-> 120.5 degrees every frame: a fighter that started Neutral stays Neutral, one that started back-turned stays so
	for start in ([2]f64{100, 150}) {
		s := nb_place(start)
		nb_step(&s)
		first := s.fighters[0].state
		changes := 0
		for k in 0 ..< 200 {
			nb_orbit_to(&s, k % 2 == 0 ? 119.5 : 120.5)
			prev := s.fighters[0].state
			nb_step(&s)
			if s.fighters[0].state != prev {changes += 1}
		}
		testing.expectf(t, changes == 0, "start %v: %d state changes (first %v)", start, changes, first)
	}
}

@(test)
test_bt_happy_sidestep_to_119_degrees_stays_neutral :: proc(t: ^testing.T) {
	s := nb_place(119)
	nb_step(&s, {}, {}, 10)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	s = nb_place(122.5)
	nb_step(&s)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
}

@(test)
test_bt_happy_all_four_states_have_the_documented_hurt_volumes :: proc(t: ^testing.T) {
	s := nb_to_bt()
	_, _, _, y1 := hurt_volume(&s.fighters[0])
	testing.expect_value(t, y1, Fixed(HURT_STAND_H))
	nb_step(&s, {.Down})
	_, _, _, y1 = hurt_volume(&s.fighters[0])
	testing.expect_value(t, y1, Fixed(HURT_CROUCH_H))
}

// ---------------------------------------------------------------- SAD

// A back-turned fighter (idle, or crouched with d) takes every level; the same attack is blocked by the same fighter
// when it is not back-turned and holds the right guard.
@(test)
test_bt_sad_cannot_guard_every_blockable_level_hits :: proc(t: ^testing.T) {
	for btn, level in ([?]Input{{.B1}, {.Down, .Left, .B1}, {.Down, .Right, .B4}}) { // High jab, Mid d/f+1 (P2 forward = Left), Low d/b+4
		for crouched in 0 ..< 2 {
			s := nb_place(180, 1.2) // P2 directly behind P1
			p1 := crouched == 1 ? Input{.Down} : Input{}
			nb_step(&s, p1, btn)
			nb_step(&s, p1, {}, 40)
			want := (level == 0 && crouched == 1) ? Hit_Kind.Whiff : Hit_Kind.Hit // a High still ducks under a crouch (geometry), it is never "blocked"
			testing.expectf(t, s.fighters[1].out_kind == i32(want), "level %d crouched %d: out_kind %d", level, crouched, s.fighters[1].out_kind)
			// control: not back-turned, guarding: High / Mid blocked by b, Low by d/b
			c := nb_place(0, 1.2)
			c.fighters[1].face = {fixed_neg(FIXED_ONE), 0}
			guard := level == 2 ? Input{.Down, .Left} : Input{.Left}
			nb_step(&c, guard, btn)
			nb_step(&c, guard, {}, 40)
			testing.expectf(t, c.fighters[1].out_kind == i32(Hit_Kind.Blocked), "control level %d: out_kind %d", level, c.fighters[1].out_kind)
		}
	}
	// holding b while back-turned: the turn is committed first, the hit that lands during the turn is not blocked
	s := nb_place(180, 1.2)
	nb_step(&s, BACK, {.B1})
	nb_step(&s, BACK, {}, 40)
	testing.expect_value(t, s.fighters[1].out_kind, i32(Hit_Kind.Hit))
}

@(test)
test_bt_sad_no_attack_and_no_jump_out_of_the_stance :: proc(t: ^testing.T) {
	s := nb_to_bt()
	nb_step(&s, {.B1}, {}, 3)
	testing.expect(t, s.fighters[0].state != .Attack)
	nb_step(&s, KU, {}, 12)
	testing.expect(t, s.fighters[0].state != .Jump && s.fighters[0].state != .Pre_Jump)
}

@(test)
test_bt_sad_not_entered_from_air_stun_or_rolls :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Jump, .Hit_Stun, .Roll_F, .Wake_Stand, .Pre_Jump, .Attack}) {
		s := nb_place(170)
		enter_state(&s.fighters[0], st)
		s.fighters[0].stun_len = 5
		s.fighters[0].atk = st == .Attack ? 1 : 0
		if st == .Roll_F || st == .Wake_Stand {s.fighters[0].kd_orient = i32(Fighter_State.FUFA); s.fighters[0].kd_stay = 1}
		if st == .Jump {s.fighters[0].vy = JUMP_VY}
		nb_step(&s)
		testing.expectf(t, s.fighters[0].state != .Bt_Neutral && s.fighters[0].state != .Bt_Crouch, "%v became back-turned", st)
	}
}

// ---------------------------------------------------------------- ZERO / POISON

@(test)
test_bt_zero_distance_and_zero_face_stay_sane :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {}
	s.fighters[1].pos = {}
	s.fighters[0].face = {}
	s.fighters[1].face = {}
	for _ in 0 ..< 60 {
		nb_step(&s, {.Left}, {.Right})
		testing.expect_value(t, check_invariants(&s, -1), "")
	}
}

@(test)
test_bt_poison_garbage_face_vectors :: proc(t: ^testing.T) {
	garbage := [?]Vec2{{}, {FIXED_MAX, FIXED_MIN}, {1, 0}, {FIXED_ONE * 7, FIXED_ONE * 7}, {fixed_neg(FIXED_ONE), 0}, {0, 3}}
	for g in garbage {
		for st in ([?]Fighter_State{.Neutral, .Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch, .Guard, .Crouch}) {
			s := nb_place(170)
			s.fighters[0].face = g
			enter_state(&s.fighters[0], st)
			s.fighters[0].face = g
			for k in 0 ..< 40 {
				nb_step(&s, k % 7 < 3 ? Input{.Left} : Input{.Right, .Down})
				testing.expectf(t, check_invariants(&s, -1) == "", "face %v start %v step %d: %s", g, st, k, check_invariants(&s, -1))
			}
		}
	}
}

// ---------------------------------------------------------------- SYNC

@(test)
test_bt_sync_p1_p2_mirror_symmetric_setup :: proc(t: ^testing.T) {
	// both fighters face away from each other: the same inputs (mirrored) give the same states and mirrored positions
	s: Game_State
	init(&s)
	s.fighters[0].face = {fixed_neg(FIXED_ONE), 0}
	s.fighters[1].face = {FIXED_ONE, 0}
	script := [?]Input{{}, BACK, BACK, {}, FWD, FWD, {.Down}, {}, KU, {}, KU, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}}
	saw_bt := false
	for inp in script {
		nb_step(&s, inp, mirror(inp))
		testing.expect_value(t, s.fighters[0].state, s.fighters[1].state)
		testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(s.fighters[1].pos.x))
		testing.expect_value(t, s.fighters[0].pos.z, s.fighters[1].pos.z)
		saw_bt |= s.fighters[0].state == .Bt_Neutral || s.fighters[0].state == .Bt_Walk_Away || s.fighters[0].state == .Bt_Turn
	}
	testing.expect(t, saw_bt)
}

@(test)
test_bt_sync_rollback_3_frames_into_bt_turn :: proc(t: ^testing.T) {
	s := nb_to_bt()
	nb_step(&s, BACK, {}, 4) // 3 frames into Bt_Turn
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Turn)
	snap := s
	nb_step(&s, BACK, {}, 30)
	a := s
	s = snap
	nb_step(&s, BACK, {}, 30)
	testing.expect(t, a == s)
	testing.expect_value(t, state_hash(&a), state_hash(&s))
}

// ---------------------------------------------------------------- CHAOS

@(test)
test_bt_chaos_opponent_orbits_360_degrees_300_frames :: proc(t: ^testing.T) {
	r := rng_seed(777)
	fz: Fuzzer
	s := nb_place(0)
	seen: bit_set[Fighter_State]
	for k in 0 ..< 300 {
		nb_orbit_to(&s, f64(k) * 360.0 / 300.0 * 1.0)
		// fuzzed inputs while the opponent is in front, then P1 idles while the orbit passes behind it (the fuzz alone is
		// seed-sensitive: a busy fighter is in no idle state when the orbit goes by)
		nb_step(&s, k < 100 ? fz_next(&fz, &r) : Input{}, {})
		seen += {s.fighters[0].state}
		msg := check_invariants(&s, -1)
		testing.expectf(t, msg == "", "frame %d: %s", k, msg)
	}
	testing.expect(t, .Bt_Neutral in seen || .Bt_Walk_Away in seen || .Bt_Turn in seen || .Bt_Crouch in seen, "the orbit never made P1 back-turned")
}
