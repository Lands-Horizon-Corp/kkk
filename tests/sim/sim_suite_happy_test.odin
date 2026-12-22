package sim_tests

// CATEGORY 1: HAPPY PATH. Frame-perfect "pro sequences", exact state sequences and cancel frames.
// E = step on which the source state is entered (0-based); a cancel row fires on step E + from_frame.
// Run only these: make test-cat CAT=happy

import "core:log"
import "core:testing"

// PRO SEQUENCE: b,b -> d/b (any time, even early) -> Crouch_Block exactly on Backdash frame 8 ->
// toggle b (Crouch) -> b,b -> Backdash ... x4 cycles (KBD).
@(test)
test_happy_kbd_loop_4_cycles :: proc(t: ^testing.T) {
	for early in 0 ..= 6 {
		k := kbd_script(4, early)
		s: Game_State
		init(&s)
		tr: Tr
		for i in 0 ..< k.n {
			step(&s, {k.inp[i], {}})
			tr.st[tr.n] = s.fighters[0].state
			tr.sf[tr.n] = s.fighters[0].state_frame
			tr.lc[tr.n] = s.fighters[0].last_cancel
			tr.n += 1
		}
		testing.expectf(t, su_entries(&tr, .Backdash) == 5, "early %d: want b,b + 4 KBD backdashes, got %d:%s", early, su_entries(&tr, .Backdash), su_runs(&tr))
		handoffs := 0
		for i in 1 ..< tr.n {
			if tr.st[i] == .Crouch_Block && tr.st[i - 1] == .Backdash {
				handoffs += 1
				// cancel row BD>CrouchBlock (KBD) = table index 2, fired on Backdash frame 8
				testing.expectf(t, tr.sf[i - 1] == 7 && tr.lc[i] == 3, "early %d: hand-off at step %d from sf %d lc %d", early, i, tr.sf[i - 1], tr.lc[i])
			}
		}
		testing.expectf(t, handoffs == 5, "early %d: %d Backdash>Crouch_Block cancels", early, handoffs)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
		// retreated further than a single raw backdash
		testing.expect(t, s.fighters[0].pos.x < fixed_neg(START_X) - FIXED_ONE * 3 / 2)
	}
}

// PRO SEQUENCE: b,b ... u,u (or d,d) double tap landing exactly on Backdash frame 8 -> Sidestep (BDC).
// Buffered (second tap up to 5 frames early) fires on the same step.
@(test)
test_happy_backdash_to_sidestep :: proc(t: ^testing.T) {
	for lead in 0 ..< 3 { // 0 = second tap on the eligible step, 2 = 2 steps early
		for dir in 0 ..< 2 {
			k: Input = dir == 0 ? KU : KD
			b: Segs
			e := pre_backdash(&b)
			second := e + 8 - lead
			sg_at(&b, second - 2, k)
			sg_at(&b, second, k)
			sg(&b, {}, 30)
			tr: Tr
			s := su_exec(&b, &tr)
			expect_entry(t, &tr, .Sidestep, e + 8, "BD>Sidestep")
			testing.expect_value(t, tr.lc[e + 8], i32(dir + 1))
			testing.expectf(t, dir == 0 ? s.fighters[0].pos.z > 0 : s.fighters[0].pos.z < 0, "z sign dir %d", dir)
			testing.expect_value(t, tr.st[e + 7], Fighter_State.Backdash)
			testing.expect_value(t, su_frames_in(&tr, {.Pre_Jump, .Jump, .Crouch}), 0)
		}
	}
}

// PRO SEQUENCE: u,u -> (f,f during Sidestep frame >= 6) -> Dash_F; buffered early tap fires on the same step.
@(test)
test_happy_sidestep_to_dash :: proc(t: ^testing.T) {
	for lead in 0 ..< 3 {
		b: Segs
		e := pre_sidestep(&b)
		second := e + 6 - lead
		sg_at(&b, second - 2, FWD)
		sg_at(&b, second, FWD)
		sg(&b, {}, 30)
		tr: Tr
		s := su_exec(&b, &tr)
		expect_entry(t, &tr, .Dash_F, e + 6, "SS>Dash_F")
		testing.expect_value(t, tr.st[e + 5], Fighter_State.Sidestep)
		testing.expect_value(t, tr.lc[e + 6], i32(4))
		// 6 sidestep frames moved P1 into the screen, then the dash closed distance
		testing.expect(t, s.fighters[0].pos.z > 0)
	}
}

// PRO SEQUENCE: u,u -> b,b (Sidestep frame 6) -> Backdash.
@(test)
test_happy_sidestep_to_backdash :: proc(t: ^testing.T) {
	b: Segs
	e := pre_sidestep(&b)
	sg_at(&b, e + 4, BACK)
	sg_at(&b, e + 6, BACK)
	sg(&b, {}, 30)
	tr: Tr
	s := su_exec(&b, &tr)
	expect_entry(t, &tr, .Backdash, e + 6, "SS>Backdash")
	testing.expect_value(t, tr.lc[e + 6], i32(5))
	testing.expect(t, s.fighters[0].pos.x < fixed_neg(START_X) - FIXED_ONE / 2)
}

// PRO SEQUENCE: u,u -> b (single press, Sidestep frame 6) -> Guard (8f) -> Neutral. And d/b -> Crouch_Block.
@(test)
test_happy_sidestep_to_guard_and_crouch_block :: proc(t: ^testing.T) {
	b: Segs
	e := pre_sidestep(&b)
	sg_at(&b, e + 6, BACK)
	sg(&b, {}, 20)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Guard, e + 6, "SS>Guard")
	testing.expect_value(t, tr.lc[e + 6], i32(7))
	testing.expect_value(t, tr.st[e + 6 + GUARD_FRAMES], Fighter_State.Neutral)
	testing.expect_value(t, tr.st[e + 6 + GUARD_FRAMES - 1], Fighter_State.Guard)

	b = {}
	e = pre_sidestep(&b)
	sg_at(&b, e + 3, DB, 12) // d/b held early, fires on frame 6
	tr = {}
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Crouch_Block, e + 6, "SS>CrouchBlock")
	testing.expect_value(t, tr.lc[e + 6], i32(6))
}

// PRO SEQUENCE: f,f -> b (Dash_F frame 5) -> Guard; f,f -> d/b -> Crouch_Block; f,f -> u,u / d,d -> Sidestep.
@(test)
test_happy_dash_cancels :: proc(t: ^testing.T) {
	b: Segs
	e := pre_dash(&b)
	sg_at(&b, e + 5, BACK)
	sg(&b, {}, 20)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Guard, e + 5, "DF>Guard")
	testing.expect_value(t, tr.lc[e + 5], i32(11))
	testing.expect_value(t, tr.st[e + 4], Fighter_State.Dash_F)

	b = {}
	e = pre_dash(&b)
	sg_at(&b, e + 5, DB, 4)
	sg(&b, {}, 20)
	tr = {}
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Crouch_Block, e + 5, "DF>CrouchBlock")
	testing.expect_value(t, tr.lc[e + 5], i32(10))

	for dir in 0 ..< 2 {
		k: Input = dir == 0 ? KU : KD
		b = {}
		e = pre_dash(&b)
		sg_at(&b, e + 3, k)
		sg_at(&b, e + 5, k)
		sg(&b, {}, 30)
		tr = {}
		s := su_exec(&b, &tr)
		expect_entry(t, &tr, .Sidestep, e + 5, "DF>Sidestep")
		testing.expect_value(t, tr.lc[e + 5], i32(8 + dir))
		testing.expectf(t, dir == 0 ? s.fighters[0].pos.z > 0 : s.fighters[0].pos.z < 0, "z sign")
	}
}

// PRO SEQUENCE: f,f (hold) -> Run -> d,d (2nd press held) with f still held -> Sidestep -> Sidewalk (hold 7).
@(test)
test_happy_run_to_sidewalk :: proc(t: ^testing.T) {
	b: Segs
	sg(&b, FWD)
	sg(&b, {})
	sg(&b, FWD, 16) // steps 2..17: Dash_F, Run from step 14
	sg(&b, FWD + KD) // step 18: first d
	sg(&b, FWD)
	sg(&b, FWD + KD, 14) // second d held
	tr: Tr
	_ = su_exec(&b, &tr)
	run_at := su_first(&tr, .Run)
	testing.expect_value(t, run_at, 14)
	// Run>Sidestep D: row index 12 -> last_cancel 13, fires on the FIRST d (single press; Run never crouches/jumps)
	expect_entry(t, &tr, .Sidestep, 18, "Run>Sidestep D")
	testing.expect_value(t, tr.lc[18], i32(13))
	// the 2nd d (step 20) re-triggers the arc and, held, makes Sidewalk exactly when its hold_age reaches 7
	expect_entry(t, &tr, .Sidewalk, 26, "Sidestep->Sidewalk")
}

// PRO SEQUENCE: crouch (d held 8f) -> release -> f,f (Rising frame 0) -> Dash_F, no Neutral frame wasted.
@(test)
test_happy_crouch_release_ff :: proc(t: ^testing.T) {
	b: Segs
	sg(&b, KD, 20) // crouch from step 7; 13 posture frames = a FULL crouch (>= FULL_CROUCH_FRAMES), so the window opens
	sg(&b, {}) // step 20: Rising
	sg(&b, FWD)
	sg(&b, {})
	sg(&b, FWD) // step 23
	sg(&b, {}, 20)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Crouch, 7, "crouch after 8f")
	expect_entry(t, &tr, .Rising, 20, "release")
	expect_entry(t, &tr, .Dash_F, 23, "Rising>Dash_F")
	testing.expect_value(t, tr.lc[23], i32(18))
}

// PRO SEQUENCE: crouch -> release -> d again (any time, also during Rising) crouches again (pending 8 f
// for plain d, instant Crouch_Block for d/b), never a sidestep. A real d,d from Neutral still sidesteps.
@(test)
test_happy_crouch_release_recrouch :: proc(t: ^testing.T) {
	for gap in ([?]int{1, 6, DOUBLE_TAP_WINDOW_VERT}) {
		b: Segs
		sg(&b, KD, 10)
		sg_at(&b, 10 + gap, KD, 20)
		tr: Tr
		s := su_exec(&b, &tr)
		testing.expect_value(t, su_first(&tr, .Sidestep), -1)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
		testing.expect_value(t, s.fighters[0].pos.z, Fixed(0))
		// d/b pressed after the release: Crouch_Block (instant once Rising has ended)
		b2: Segs
		sg(&b2, KD, 10)
		sg_at(&b2, 10 + gap, DB, 20)
		tr2: Tr
		s2 := su_exec(&b2, &tr2)
		testing.expect_value(t, su_first(&tr2, .Sidestep), -1)
		testing.expect_value(t, s2.fighters[0].state, Fighter_State.Crouch_Block)
	}
	// a fresh d,d tapped inside Rising (two quick taps after the release) is a real double-tap: sidestep
	br: Segs
	sg(&br, KD, 10)
	sg(&br, {}, 1)
	sg(&br, KD, 1)
	sg(&br, {}, 2)
	sg(&br, KD, 1)
	sg(&br, {}, 30)
	trr: Tr
	_ = su_exec(&br, &trr)
	testing.expect(t, su_first(&trr, .Sidestep) > 0)
	// control: real d,d from Neutral still sidesteps -z
	b: Segs
	sg_dtap(&b, KD, 4)
	sg(&b, {}, 30)
	tr: Tr
	s := su_exec(&b, &tr)
	expect_entry(t, &tr, .Sidestep, 4, "d,d")
	testing.expect(t, s.fighters[0].pos.z < 0)
}

// PRO SEQUENCE: u,u hold -> Sidewalk for 120 frames keeps distance (orbit) and advances +z steadily.
@(test)
test_happy_sidewalk_orbit_keeps_distance :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	d0 := dist(&s)
	step(&s, {KU, {}})
	step(&s, {{}, {}})
	z_prev := Fixed(0)
	for i in 0 ..< 120 {
		step(&s, {KU, {}})
		if i > 12 {
			testing.expectf(t, s.fighters[0].state == .Sidewalk, "frame %d state %v", i, s.fighters[0].state)
			testing.expect(t, s.fighters[0].pos.z >= z_prev)
		}
		z_prev = s.fighters[0].pos.z
		testing.expectf(t, abs_diff(dist(&s), d0) < FIXED_ONE / 16, "distance drift %d at %d", abs_diff(dist(&s), d0), i)
	}
	// orbit moved far: 120+ frames at 0.03 m
	testing.expect(t, s.fighters[0].pos.z > FIXED_ONE * 3 / 2)
}

// PRO SEQUENCE: u,u on any gap 2..12 -> Sidestep (gap 9..12 = late cancel of an already-airborne hop); gap 13 is the jump (see sad tests).
@(test)
test_happy_prejump_uu_to_sidestep :: proc(t: ^testing.T) {
	for gap in 2 ..= UP_DOUBLETAP_WINDOW {
		b: Segs
		sg_dtap(&b, KU, gap)
		sg(&b, {}, 30)
		tr: Tr
		s := su_exec(&b, &tr)
		expect_entry(t, &tr, .Sidestep, gap, "u,u")
		// gaps 9..12 land after takeoff: the hop is visible for gap-8 frames, then snaps back
		testing.expect_value(t, su_frames_in(&tr, {.Jump}), max(0, gap - PREJUMP_FRAMES))
		testing.expect_value(t, s.fighters[0].y, Fixed(0))
	}
}

// PRO SEQUENCE: hold f then Up (diagonal jump) skips the 12f pending: airborne in 3 frames, travelling forward.
@(test)
test_happy_diagonal_jump_bypass :: proc(t: ^testing.T) {
	b: Segs
	sg(&b, FWD)
	sg(&b, FWD + KU, 30)
	tr: Tr
	s := su_exec(&b, &tr)
	expect_entry(t, &tr, .Pre_Jump, 1, "diag Pre_Jump")
	expect_entry(t, &tr, .Jump, 1 + PREJUMP_DIAG_FRAMES, "diag Jump")
	testing.expect(t, s.fighters[0].pos.x > fixed_neg(START_X))

	b = {}
	sg(&b, KU, 30)
	tr = {}
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Jump, PREJUMP_FRAMES, "straight Jump after pending")
}

// PRO SEQUENCE: hold Up forever -> hop cycle of 30 frames (3 pre-jump + 1 landing + 26 air; a held Up cancels Landing from frame LANDING_REJUMP_FROM, ADR 0015; was 33 in ADR 0014), never Neutral, never moves sideways.
@(test)
test_happy_held_up_hopping :: proc(t: ^testing.T) {
	b: Segs
	sg(&b, KU, 150)
	tr: Tr
	s := su_exec(&b, &tr)
	starts: [8]int
	n := 0
	for i in 1 ..< tr.n {
		if tr.st[i] == .Jump && tr.st[i - 1] != .Jump && n < 8 {
			starts[n] = i
			n += 1
		}
	}
	testing.expect(t, n >= 4)
	testing.expect_value(t, starts[0], PREJUMP_FRAMES)
	for i in 1 ..< n {
		testing.expect_value(t, starts[i] - starts[i - 1], RE_JUMP_FRAMES + LANDING_REJUMP_FROM + 26)
	}
	testing.expect_value(t, su_frames_in(&tr, {.Neutral, .Sidestep, .Sidewalk}), 0)
	testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(START_X))
	testing.expect_value(t, s.fighters[0].pos.z, Fixed(0))
}

// PRO SEQUENCE: walk into a standing opponent: the defender takes 85% of the shove, the walker 15%.
@(test)
test_happy_body_push_85_15 :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[1].pos.x = s.fighters[0].pos.x + PUSHBOX_MIN_DIST // touching
	update_facing(&s)
	p1, p2 := s.fighters[0].pos.x, s.fighters[1].pos.x
	for _ in 0 ..< 60 {
		step(&s, {FWD, {}})
	}
	d1 := s.fighters[0].pos.x - p1 // walker net advance
	d2 := s.fighters[1].pos.x - p2 // defender pushed
	// Each frame the walker's overlap w is split 85% onto the defender / 15% back onto the walker, so
	// BOTH end up advancing 85% of the unobstructed 60 * walk speed (the walker pays the 15% tax).
	want := i64(60) * i64(WALK_F_SPEED) * PUSH_DEFENDER_PCT / 100
	log.info("body push: walker advance", d1, "defender shoved", d2, "expected each", want)
	testing.expectf(t, abs(i64(d2) - want) < want / 50, "defender shoved %d want ~%d", d2, want)
	testing.expectf(t, abs(i64(d1) - want) < want / 50, "walker advanced %d want ~%d", d1, want)
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Neutral) // shoved fighter keeps its state
}

// PRO SEQUENCE: orbit up, then flip to down without ever dropping to Neutral: the orbit reverses.
@(test)
test_happy_sidewalk_reversal :: proc(t: ^testing.T) {
	b: Segs
	sg_dtap(&b, KU, 2, 14) // u,u held: Sidestep then Sidewalk +z
	sg(&b, KD, 25) // reverse
	tr: Tr
	s := su_exec(&b, &tr)
	testing.expect_value(t, su_frames_in(&tr, {.Neutral, .Walk_F, .Walk_B, .Crouch}), 0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	testing.expect_value(t, s.fighters[0].side_dir, i32(-1))
	// z peaked and came back: replay and track the maximum
	s2: Game_State
	init(&s2)
	zmax := Fixed(0)
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {
			step(&s2, {g.inp, {}})
			zmax = max(zmax, s2.fighters[0].pos.z)
		}
	}
	testing.expectf(t, s.fighters[0].pos.z < zmax - FIXED_ONE / 4, "z %d vs peak %d", s.fighters[0].pos.z, zmax)
}

// PRO SEQUENCE: Sidestep ends -> plain Up/Down within 12f of leaving chains a new Sidestep at once; 13 does not.
@(test)
test_happy_sideways_chain_grace :: proc(t: ^testing.T) {
	for gap in 1 ..= SIDEWAYS_CHAIN_FRAMES + 1 {
		for dir in 0 ..< 2 {
			k: Input = dir == 0 ? KU : KD
			b: Segs
			e := pre_sidestep(&b) // E=2 -> Neutral on step E+18 (leaving step L)
			if dir == 1 {
				b = {}
				sg_dtap(&b, KD, 2)
				e = 2
			}
			leave := e + SIDESTEP_FRAMES
			sg_at(&b, leave + gap, k)
			sg(&b, {}, 4)
			tr: Tr
			_ = su_exec(&b, &tr)
			testing.expect_value(t, tr.st[leave], Fighter_State.Neutral)
			if gap <= SIDEWAYS_CHAIN_FRAMES {
				expect_entry(t, &tr, .Sidestep, leave + gap, "chained Sidestep")
			} else {
				testing.expectf(t, tr.st[leave + gap] != .Sidestep, "gap %d dir %d should not chain: %v", gap, dir, tr.st[leave + gap])
			}
		}
	}
}
