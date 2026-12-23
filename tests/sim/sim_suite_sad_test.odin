package sim_tests

// CATEGORY 2: SAD PATH. Realistic noob / near-miss execution must give the specified (worse) result.
// Run only these: make test-cat CAT=sad

import "core:testing"

DASHY :: bit_set[Fighter_State]{.Dash_F, .Backdash, .Sidestep, .Sidewalk, .Run}

// Double-tap press-to-press windows: f,f / b,b = 10, d,d = 12, u,u = 12 (gap 13 is already a jump).
@(test)
test_sad_double_tap_one_frame_past_window :: proc(t: ^testing.T) {
	Kind :: struct {
		name:   string,
		key:    Input,
		window: int,
		result: Fighter_State,
	}
	kinds := [?]Kind{{"f,f", FWD, DOUBLE_TAP_WINDOW, .Dash_F}, {"b,b", BACK, DOUBLE_TAP_WINDOW, .Backdash}, {"d,d", KD, DOUBLE_TAP_WINDOW_VERT, .Sidestep}, {"u,u", KU, UP_DOUBLETAP_WINDOW, .Sidestep}}
	for k in kinds {
		for gap in 2 ..= k.window + 3 {
			b: Segs
			sg_dtap(&b, k.key, gap)
			sg(&b, {}, 40)
			tr: Tr
			_ = su_exec(&b, &tr)
			got := su_first(&tr, k.result) >= 0
			testing.expectf(t, got == (gap <= k.window), "%s gap %d: result %v present=%v (window %d):%s", k.name, gap, k.result, got, k.window, su_runs(&tr))
			if got {
				expect_entry(t, &tr, k.result, gap, k.name)
			}
		}
	}
	// u,u gap 13: the jump has already taken off, the 2nd Up is ignored in the air
	b: Segs
	sg_dtap(&b, KU, UP_DOUBLETAP_WINDOW + 1)
	sg(&b, {}, 40)
	tr: Tr
	_ = su_exec(&b, &tr)
	testing.expectf(t, su_first(&tr, .Jump) == PREJUMP_FRAMES && su_first(&tr, .Sidestep) < 0, "u,u gap 13:%s", su_runs(&tr))
}

// Mashing alternating directions every frame never produces a dash, backdash or sidestep.
@(test)
test_sad_mashing_alternating :: proc(t: ^testing.T) {
	patterns := [?][]Input{{BACK, FWD}, {KU, KD}, {BACK, KU, FWD, KD}, {FWD, KD, BACK, KU}, {FWD + KU, BACK + KD}, {FWD, BACK, FWD, KU, BACK, KD}}
	for pat, pi in patterns {
		s: Game_State
		init(&s)
		for i in 0 ..< 240 {
			step(&s, {pat[i % len(pat)], mirror(pat[(i + 1) % len(pat)])})
			for f in s.fighters {
				testing.expectf(t, f.state not_in DASHY, "pattern %d frame %d: %v", pi, i, f.state)
			}
		}
	}
}

// SOCD: L+R / U+D never create dash or sidestep edges, however they are toggled.
@(test)
test_sad_socd_never_dashes :: proc(t: ^testing.T) {
	LR :: Input{.Left, .Right}
	UD :: Input{.Up, .Down}
	// ADR 0018: opposite cardinals are NEUTRAL, so a pad with L+R / U+D behaves exactly like the same pad
	// with that axis released. Patterns that hold no lone direction can never dash; patterns that do
	// (f, L+R, f == f, n, f) dash exactly as the clean sequence does, no more, no less.
	pure := [?][]Input{{LR}, {UD}, {LR, {}}, {UD, {}}, {LR, UD}, {LR + UD}}
	for pat, pi in pure {
		s: Game_State
		init(&s)
		for i in 0 ..< 200 {
			step(&s, {pat[i % len(pat)], {}})
			testing.expectf(t, s.fighters[0].state not_in DASHY, "pure pattern %d frame %d: %v", pi, i, s.fighters[0].state)
		}
	}
	strip :: proc(i: Input) -> Input { // hand-written, NOT canonical_input
		v := i
		if .Left in v && .Right in v {v -= {.Left, .Right}}
		if .Up in v && .Down in v {v -= {.Up, .Down}}
		return v
	}
	mixed := [?][]Input{{BACK, LR}, {FWD, LR}, {KU, UD}, {KD, UD}, {BACK, LR, FWD, LR}}
	for pat, pi in mixed {
		dirty, clean: Game_State
		init(&dirty)
		init(&clean)
		for i in 0 ..< 200 {
			step(&dirty, {pat[i % len(pat)], {}})
			step(&clean, {strip(pat[i % len(pat)]), {}})
			testing.expectf(t, dirty.fighters[0] == clean.fighters[0], "mixed pattern %d frame %d: dirty %v vs clean %v", pi, i, dirty.fighters[0].state, clean.fighters[0].state)
		}
	}
	// pure SOCD neutral: standing still, nothing moves
	s: Game_State
	init(&s)
	p0 := s.fighters[0].pos
	for _ in 0 ..< 100 {
		step(&s, {LR + UD, {}})
	}
	testing.expect_value(t, s.fighters[0].pos, p0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// X, Y, X with a different direction between the two X presses never counts as a double tap.
@(test)
test_sad_different_direction_between_taps :: proc(t: ^testing.T) {
	dirs := [?]Input{FWD, BACK, KU, KD}
	for x in dirs {
		for y in dirs {
			if x == y {continue}
			b: Segs
			sg(&b, x)
			sg(&b, {})
			sg(&b, y)
			sg(&b, {})
			sg(&b, x)
			sg(&b, {}, 40)
			tr: Tr
			_ = su_exec(&b, &tr)
			// x pressed twice with y between: no Dash_F / Backdash / Sidestep
			testing.expectf(t, su_frames_in(&tr, {.Dash_F, .Backdash, .Sidestep}) == 0, "x=%v y=%v:%s", x, y, su_runs(&tr))
		}
	}
}

// Holding instead of tapping: walk / pre-jump / crouch, never a dash or sidestep.
@(test)
test_sad_holding_instead_of_tapping :: proc(t: ^testing.T) {
	for k in ([?]Input{FWD, BACK, KU, KD}) {
		b: Segs
		sg(&b, k, 120)
		tr: Tr
		_ = su_exec(&b, &tr)
		testing.expectf(t, su_frames_in(&tr, DASHY) == 0, "hold %v:%s", k, su_runs(&tr))
	}
}

// Releasing the 2nd press of u,u / d,d before frame 7 gives a plain Sidestep (no Sidewalk); holding gives Sidewalk.
@(test)
test_sad_release_too_early_for_sidewalk :: proc(t: ^testing.T) {
	for k in ([?]Input{KU, KD}) {
		for hold in 1 ..= TAP_MAX_FRAMES + 2 {
			b: Segs
			sg_dtap(&b, k, 2, hold)
			sg(&b, {}, 40)
			tr: Tr
			_ = su_exec(&b, &tr)
			sidewalk := su_first(&tr, .Sidewalk) >= 0
			testing.expectf(t, sidewalk == (hold > TAP_MAX_FRAMES), "%v hold %d: sidewalk=%v:%s", k, hold, sidewalk, su_runs(&tr))
			if hold <= TAP_MAX_FRAMES {
				testing.expect_value(t, su_frames_in(&tr, {.Sidestep}), SIDESTEP_FRAMES)
			}
		}
	}
}

// f,f then holding: Run only when the 2nd press is held through dash frame 12 AND the gap is > 2.5 m.
@(test)
test_sad_no_run_when_close_or_released_early :: proc(t: ^testing.T) {
	run_seen :: proc(start_dist: Fixed, hold2: int) -> bool {
		s: Game_State
		init(&s)
		s.fighters[1].pos.x = s.fighters[0].pos.x + start_dist
		update_facing(&s)
		b: Segs
		sg_dtap(&b, FWD, 2, hold2)
		sg(&b, {}, 30)
		tr: Tr
		su_play(&s, b.a[:b.n], &tr)
		return su_first(&tr, .Run) >= 0
	}
	testing.expect(t, !run_seen(FIXED_ONE * 2, 30)) // too close
	testing.expect(t, !run_seen(FIXED_ONE * 3, 30)) // still inside 2.5 m at dash frame 12
	testing.expect(t, run_seen(FIXED_ONE * 5, 30)) // far enough
	for hold in 1 ..= 10 {
		testing.expectf(t, !run_seen(FIXED_ONE * 5, hold), "released after %d frames still ran", hold)
	}
}

// f,f from states that do not allow a dash does nothing (and wastes no resources).
@(test)
test_sad_dash_from_wrong_states :: proc(t: ^testing.T) {
	// Crouch (Down held)
	b: Segs
	sg(&b, KD, 12)
	sg(&b, KD + FWD)
	sg(&b, KD)
	sg(&b, KD + FWD)
	sg(&b, KD, 6)
	tr: Tr
	_ = su_exec(&b, &tr)
	testing.expectf(t, su_frames_in(&tr, {.Dash_F}) == 0, "dash from Crouch:%s", su_runs(&tr))

	// Jump: f,f in the air
	b = {}
	sg(&b, KU, 12)
	sg_at(&b, 16, FWD)
	sg_at(&b, 18, FWD)
	sg(&b, {}, 6)
	tr = {}
	_ = su_exec(&b, &tr)
	testing.expectf(t, tr.st[18] == .Jump && su_frames_in(&tr, {.Dash_F}) == 0, "dash from Jump:%s", su_runs(&tr))

	// Backdash: no row, f,f is ignored until it ends
	b = {}
	e := pre_backdash(&b)
	sg_at(&b, e + 3, FWD)
	sg_at(&b, e + 5, FWD)
	sg(&b, {}, 30)
	tr = {}
	_ = su_exec(&b, &tr)
	testing.expectf(t, su_frames_in(&tr, {.Dash_F}) == 0 && tr.st[e + BACKDASH_FRAMES - 1] == .Backdash, "dash from Backdash:%s", su_runs(&tr))

	// Guard lockout
	b = {}
	e = pre_dash(&b)
	sg_at(&b, e + 5, BACK) // Guard at e+5
	sg_at(&b, e + 6, FWD)
	sg_at(&b, e + 8, FWD)
	sg(&b, {}, 30)
	tr = {}
	_ = su_exec(&b, &tr)
	testing.expect_value(t, tr.st[e + 8], Fighter_State.Guard) // f,f pressed inside the lockout: still Guard ...
	testing.expect_value(t, su_entries(&tr, .Dash_F), 2) // ... and ADR 0015 buffers it: Dash_F starts on the first cancel frame (GUARD_CANCEL_FRAME)
	testing.expect_value(t, tr.st[e + 5 + GUARD_CANCEL_FRAME], Fighter_State.Dash_F)
}

// Cancels fire only on/after from_frame and only from their source state; noob b,b during a dash is a Guard, not a backdash.
@(test)
test_sad_cancel_timing_and_wrong_state :: proc(t: ^testing.T) {
	// d/b held from Dash_F frame 1: nothing until frame 5
	b: Segs
	e := pre_dash(&b)
	sg_at(&b, e + 1, DB, 12)
	tr: Tr
	_ = su_exec(&b, &tr)
	for i in e ..< e + 5 {
		testing.expectf(t, tr.st[i] == .Dash_F && tr.lc[i] == 0, "step %d state %v lc %d (cancel before from_frame)", i, tr.st[i], tr.lc[i])
	}
	expect_entry(t, &tr, .Crouch_Block, e + 5, "DF>CrouchBlock on from_frame")

	// b,b during the dash lands in Guard (single b), never Backdash
	b = {}
	e = pre_dash(&b)
	sg_at(&b, e + 1, BACK)
	sg_at(&b, e + 3, BACK)
	sg(&b, {}, 30)
	tr = {}
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Guard, e + 5, "noob b,b in dash")
	testing.expect_value(t, su_entries(&tr, .Backdash), 0)

	// d/b from Neutral is not a cancel (plain crouch-block, last_cancel stays 0)
	b = {}
	sg(&b, DB, 10)
	tr = {}
	_ = su_exec(&b, &tr)
	testing.expect_value(t, tr.st[0], Fighter_State.Crouch_Block)
	testing.expect_value(t, tr.lc[9], i32(0))
}

// A cancel input that arrives after the source state ended is no cancel: it is slower and last_cancel stays 0.
@(test)
test_sad_late_input_loses_the_cancel :: proc(t: ^testing.T) {
	pro: Segs
	e := pre_backdash(&pro)
	sg_at(&pro, e + 6, KU)
	sg_at(&pro, e + 8, KU)
	sg(&pro, {}, 40)
	tr_pro: Tr
	_ = su_exec(&pro, &tr_pro)
	expect_entry(t, &tr_pro, .Sidestep, e + 8, "pro")

	noob: Segs
	e = pre_backdash(&noob)
	sg_at(&noob, e + BACKDASH_FRAMES + 2, KU) // after Backdash has ended
	sg_at(&noob, e + BACKDASH_FRAMES + 4, KU)
	sg(&noob, {}, 40)
	tr_noob: Tr
	_ = su_exec(&noob, &tr_noob)
	at := e + BACKDASH_FRAMES + 4
	expect_entry(t, &tr_noob, .Sidestep, at, "noob (ground sidestep)")
	testing.expect_value(t, tr_noob.lc[at], i32(0))
	testing.expect(t, at > e + 8 + 8)
}
