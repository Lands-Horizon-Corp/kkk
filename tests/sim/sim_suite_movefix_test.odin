package sim_tests

// Movement perfection pass: Run + vertical (A1), Run + back (A2), wall overlap convergence (A3).
// Category prefixes test_happy_ / test_sad_ / test_chaos_ (selected by make test-cat).

import "core:log"
import "core:testing"

// P1 runs: f,f then f held until Run (entered on step 14, same as test_happy_run_to_sidewalk). Returns steps used.
run_prefix :: proc(b: ^Segs) -> int {
	sg(b, FWD)
	sg(b, {})
	sg(b, FWD, 16)
	return b.steps
}

@(test)
test_happy_run_single_vertical_sidesteps :: proc(t: ^testing.T) {
	for dir in 0 ..< 2 {
		key := dir == 0 ? KU : KD
		want_side: i32 = dir == 0 ? 1 : -1
		b: Segs
		n := run_prefix(&b)
		sg(&b, FWD + key) // ONE press with f held
		sg(&b, FWD, 20)
		tr: Tr
		s := su_exec(&b, &tr)
		testing.expect_value(t, su_first(&tr, .Run), 14)
		expect_entry(t, &tr, .Sidestep, n, "Run>Sidestep (single press)")
		testing.expect_value(t, tr.lc[n], i32(dir == 0 ? 12 : 13)) // Run>Sidestep U / D
		testing.expect_value(t, su_first(&tr, .Pre_Jump), -1)
		testing.expect_value(t, su_first(&tr, .Jump), -1)
		testing.expect_value(t, su_first(&tr, .Crouch), -1)
		testing.expect_value(t, s.fighters[0].side_dir, want_side)
	}
}

@(test)
test_happy_run_vertical_hold_is_sidewalk :: proc(t: ^testing.T) {
	for dir in 0 ..< 2 {
		key := dir == 0 ? KU : KD
		b: Segs
		n := run_prefix(&b)
		sg(&b, FWD + key, 12) // single press held
		tr: Tr
		_ = su_exec(&b, &tr)
		expect_entry(t, &tr, .Sidestep, n, "Run>Sidestep")
		// hold_age 1 on entry; Sidewalk when it reaches 7 = 6 steps later
		expect_entry(t, &tr, .Sidewalk, n + 6, "hold >= 7f -> Sidewalk")
	}
}

@(test)
test_happy_run_double_tap_vertical_works :: proc(t: ^testing.T) {
	b: Segs
	n := run_prefix(&b)
	sg(&b, FWD + KU)
	sg(&b, FWD)
	sg(&b, FWD + KU) // 2nd u re-triggers the arc: no jump, no pending
	sg(&b, FWD, 30)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Sidestep, n, "first u")
	testing.expect_value(t, su_first(&tr, .Jump), -1)
	testing.expect_value(t, su_first(&tr, .Pre_Jump), -1)
	testing.expect_value(t, tr.st[n + 2], Fighter_State.Sidestep)
	testing.expect_value(t, tr.sf[n + 2], i32(0)) // arc restarted
}

@(test)
test_happy_dash_with_f_held_single_vertical_sidesteps :: proc(t: ^testing.T) {
	// press on dash frame k (Dash_F entered on step 2): fires at frame 5 (buffered) or at k, never a jump
	for k in 0 ..= 9 {
		b: Segs
		E := pre_dash(&b)
		sg_until(&b, E + 1 + k)
		sg(&b, FWD + KU)
		sg(&b, FWD, 12)
		tr: Tr
		_ = su_exec(&b, &tr)
		at := E + 1 + k
		fire := max(at, E + 5)
		testing.expectf(t, tr.st[fire] == .Sidestep && tr.st[fire - 1] != .Sidestep, "k=%d: Sidestep expected at step %d: %s", k, fire, su_runs(&tr))
		testing.expect_value(t, su_first(&tr, .Pre_Jump), -1)
		testing.expect_value(t, su_first(&tr, .Jump), -1)
	}
}

@(test)
test_happy_run_f_plus_b_is_neutral_then_back_walks_back :: proc(t: ^testing.T) {
	for p in 0 ..< 2 {
		s: Game_State
		init(&s)
		fwd := p == 0 ? FWD : mirror(FWD)
		back := p == 0 ? BACK : mirror(BACK)
		s.fighters[p].state = .Run
		s.fighters[p].state_frame = 5
		run(&s, fwd, fwd, 3) // both fighters hold forward; only fighter p is injected as Run
		s.fighters[1 - p].state = .Neutral
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Run)
		// ADR 0018: f + b is NEUTRAL, not "b pressed while f is held": it ends the Run but is not a Guard.
		in_f := fwd + back
		step(&s, {p == 0 ? in_f : Input{}, p == 1 ? in_f : Input{}})
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Neutral)
		testing.expect(t, s.fighters[p].last_cancel != i32(14)) // not Run>Guard
		// releasing f leaves b alone: a real back press from neutral, a plain back walk (Guard is only the Run cancel)
		step(&s, {p == 0 ? back : Input{}, p == 1 ? back : Input{}})
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Walk_B)
	}
}

// ---- sad ----

@(test)
test_sad_run_vertical_never_jumps_or_crouches :: proc(t: ^testing.T) {
	// every press edge of Up/Down while in Run (any frame, any f-held pattern) must avoid Pre_Jump/Crouch
	for gap in 0 ..< 8 { // still in Run (auto-exit at 1.2 m is on step 26)
		for key in ([2]Input{KU, KD}) {
			b: Segs
			_ = run_prefix(&b)
			sg(&b, FWD, gap)
			sg(&b, FWD + key)
			sg(&b, FWD, 40)
			tr: Tr
			_ = su_exec(&b, &tr)
			testing.expectf(t, su_first(&tr, .Pre_Jump) < 0 && su_first(&tr, .Jump) < 0 && su_first(&tr, .Crouch) < 0, "gap %d: %s", gap, su_runs(&tr))
		}
	}
}

@(test)
test_sad_vertical_press_outside_run_unchanged :: proc(t: ^testing.T) {
	// Walk_F + Up is still the diagonal jump; Neutral Up is still the pending/pre-jump
	b: Segs
	sg(&b, FWD, 6) // Walk_F
	sg(&b, FWD + KU)
	sg(&b, FWD, 10)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Pre_Jump, 6, "diagonal jump from Walk_F")
	testing.expect_value(t, su_first(&tr, .Sidestep), -1)
	// Dash_F with f RELEASED: a single Up does nothing special (no sidestep, no jump)
	b2: Segs
	E := pre_dash(&b2)
	sg_until(&b2, E + 7)
	sg(&b2, KU)
	sg(&b2, {}, 12)
	tr2: Tr
	_ = su_exec(&b2, &tr2)
	testing.expect_value(t, su_first(&tr2, .Sidestep), -1)
	testing.expect_value(t, su_first(&tr2, .Jump), -1)
}

@(test)
test_sad_back_with_forward_held_outside_run_is_socd :: proc(t: ^testing.T) {
	// Walk_F: pressing b with f held cancels (SOCD): no Guard, no Backdash, no Walk_B
	b: Segs
	sg(&b, FWD, 6)
	sg(&b, FWD + BACK, 6)
	tr: Tr
	_ = su_exec(&b, &tr)
	testing.expect_value(t, su_first(&tr, .Guard), -1)
	testing.expect_value(t, su_first(&tr, .Backdash), -1)
	testing.expect_value(t, su_first(&tr, .Walk_B), -1)
	testing.expect_value(t, tr.st[11], Fighter_State.Neutral)
	// Dash_F (plain dash, not Run): the same b press does not guard through the Run row
	b2: Segs
	E := pre_dash(&b2)
	sg_until(&b2, E + 6)
	sg(&b2, FWD + BACK)
	sg(&b2, FWD, 10)
	tr2: Tr
	_ = su_exec(&b2, &tr2)
	testing.expect_value(t, su_first(&tr2, .Guard), -1)
}

// ---- A3: wall overlap ----

// Worst overlap after one step from random (possibly out-of-arena) placements near/at the wall.
@(test)
test_chaos_wall_overlap_converges_same_step :: proc(t: ^testing.T) {
	TOL :: FIXED_ONE / 256
	worst: Fixed
	r := rng_seed(7777)
	N := FUZZ_ITERS / 3
	for i in 0 ..< N {
		s: Game_State
		init(&s)
		// ring radius 6.5 .. 9 (sanitize box allows up to 9 per axis), random angle-ish placement
		pick :: proc(r: ^Rng) -> Vec2 {
			switch su_below(r, 4) {
			case 0: // random box point
				return {Fixed(su_below(r, 18 * 65536 + 1) - 9 * 65536), Fixed(su_below(r, 18 * 65536 + 1) - 9 * 65536)}
			case 1: // at the wall on an axis
				v := su_chance(r, 50) ? ARENA_RADIUS : fixed_neg(ARENA_RADIUS)
				return su_chance(r, 50) ? Vec2{v, Fixed(su_below(r, 2 * 65536) - 65536)} : Vec2{Fixed(su_below(r, 2 * 65536) - 65536), v}
			case 2: // same point as nothing special
				return {Fixed(su_below(r, 4 * 65536) - 2 * 65536), Fixed(su_below(r, 4 * 65536) - 2 * 65536)}
			}
			return {ARENA_RADIUS, 0}
		}
		a := pick(&r)
		b: Vec2
		switch su_below(&r, 3) {
		case 0:
			b = a // identical point
		case 1:
			b = {a.x + Fixed(su_below(&r, 2 * 65536) - 65536), a.z + Fixed(su_below(&r, 2 * 65536) - 65536)}
		case:
			b = pick(&r)
		}
		s.fighters[0].pos = a
		s.fighters[1].pos = b
		update_facing(&s)
		inputs: [2]Input
		for k in 0 ..< 2 {
			inputs[k] = transmute(Input)(u16(su_rand(&r)) & ALL_BUTTONS_MASK)
		}
		step(&s, inputs)
		d := dist(&s)
		ov := PUSHBOX_MIN_DIST - d
		if ov > worst {worst = ov}
		if ov > TOL {
			su_fail(t, "wall overlap > 1/256 m after one step", 7777, i, &s)
			return
		}
		for &f in s.fighters {
			if vec2_length(f.pos) > ARENA_RADIUS + TOL {
				su_fail(t, "outside arena after step", 7777, i, &s)
				return
			}
		}
	}
	log.infof("worst pushbox overlap after one step (raw 1/65536 m): %d of %d allowed", worst, TOL)
}

@(test)
test_happy_wall_same_radius_regression :: proc(t: ^testing.T) {
	// Both fighters at exactly the same wall radius (the old 0.45 m one-frame overlap case), P1/P2 mirrored placement.
	TOL :: FIXED_ONE / 256
	cases := [?][2]Vec2 {
		{{ARENA_RADIUS, 0}, {ARENA_RADIUS, 0}},
		{{0, ARENA_RADIUS}, {0, ARENA_RADIUS}},
		{{fixed_neg(ARENA_RADIUS), 0}, {fixed_neg(ARENA_RADIUS), 0}},
		{{ARENA_RADIUS, 0}, {ARENA_RADIUS, 1}},
		{{ARENA_RADIUS, FIXED_ONE / 4}, {ARENA_RADIUS, fixed_neg(FIXED_ONE / 4)}},
		{{ARENA_RADIUS * 9 / 8, 0}, {ARENA_RADIUS * 9 / 8, 0}},
		{{0, 0}, {0, 0}},
	}
	for c, i in cases {
		s: Game_State
		init(&s)
		s.fighters[0].pos = c[0]
		s.fighters[1].pos = c[1]
		update_facing(&s)
		step(&s, {{}, {}})
		testing.expectf(t, dist(&s) >= PUSHBOX_MIN_DIST - TOL, "case %d: dist %d", i, dist(&s))
		testing.expectf(t, vec2_length(s.fighters[0].pos) <= ARENA_RADIUS + TOL && vec2_length(s.fighters[1].pos) <= ARENA_RADIUS + TOL, "case %d outside", i)
		// swapping the fighters mirrors the result in separation distance
		s2: Game_State
		init(&s2)
		s2.fighters[0].pos = c[1]
		s2.fighters[1].pos = c[0]
		update_facing(&s2)
		step(&s2, {{}, {}})
		testing.expectf(t, dist(&s2) >= PUSHBOX_MIN_DIST - TOL, "swapped case %d", i)
	}
}

// P1/P2 mirror: identical (mirrored) Run + vertical + back-stop script gives identical states and cancels.
@(test)
test_happy_run_cancels_mirror_symmetric :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {fixed_neg(FIXED_ONE * 4), 0}
	s.fighters[1].pos = {FIXED_ONE * 4, 0}
	update_facing(&s)
	script := [?]struct {
		i: Input,
		n: int,
	}{{FWD, 1}, {{}, 1}, {FWD, 14}, {FWD + KU, 1}, {FWD, 9}, {FWD + BACK, 1}, {FWD, 12}, {FWD + KD, 1}, {FWD, 30}}
	for g in script {
		for _ in 0 ..< g.n {
			step(&s, {g.i, mirror(g.i)})
			a, b := &s.fighters[0], &s.fighters[1]
			testing.expect(t, a.state == b.state && a.state_frame == b.state_frame && a.last_cancel == b.last_cancel && b.pos.x == fixed_neg(a.pos.x) && a.pos.z == b.pos.z)
		}
	}
	testing.expect(t, s.fighters[0].last_cancel != 0)
}
