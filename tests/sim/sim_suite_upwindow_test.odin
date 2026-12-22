package sim_tests

import "core:testing"

// Up,Up window decoupled from jump startup (late cancel): PREJUMP_FRAMES = takeoff latency of a plain Up,
// UP_DOUBLETAP_WINDOW = press-to-press u,u window. A 2nd Up in gaps PREJUMP_FRAMES+1 ..= window snaps the
// already-airborne hop back to the ground and starts the Sidestep.

// u,u on every gap 2..window (incl. gaps after takeoff): Sidestep entered on step `gap`, grounded, on the arc.
@(test)
test_upwin_happy_all_gaps :: proc(t: ^testing.T) {
	for gap in 2 ..= UP_DOUBLETAP_WINDOW {
		b: Segs
		sg_dtap(&b, KU, gap)
		sg(&b, {}, 30)
		tr: Tr
		s := su_exec(&b, &tr)
		expect_entry(t, &tr, .Sidestep, gap, "u,u")
		f := s.fighters[0]
		testing.expect_value(t, f.y, Fixed(0))
		testing.expect_value(t, f.vy, Fixed(0))
		testing.expect_value(t, f.jump_d, Vec2{})
		testing.expect_value(t, su_frames_in(&tr, {.Jump}), max(0, gap - PREJUMP_FRAMES))
		testing.expect_value(t, su_entries(&tr, .Sidestep), 1)
	}
}

// A snapped sidestep is the same sidestep: same position 18 frames after entry as an early (grounded) u,u.
@(test)
test_upwin_late_cancel_same_arc :: proc(t: ^testing.T) {
	ref: Vec2
	for gap in 2 ..= UP_DOUBLETAP_WINDOW {
		s: Game_State
		init(&s)
		run(&s, {.Up}, {}, 1)
		run(&s, {}, {}, gap - 1)
		run(&s, {.Up}, {}, 1)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
		run(&s, {}, {}, SIDESTEP_FRAMES - 1)
		p := s.fighters[0].pos
		if gap == 2 {
			ref = p
		}
		testing.expectf(t, p == ref, "gap %d: pos %v != %v", gap, p, ref)
	}
}

// Hold after a late-cancelled u,u is still the Sidewalk.
@(test)
test_upwin_late_cancel_hold_is_sidewalk :: proc(t: ^testing.T) {
	b: Segs
	sg_dtap(&b, KU, UP_DOUBLETAP_WINDOW, 12)
	sg(&b, {}, 5)
	tr: Tr
	s := su_exec(&b, &tr)
	testing.expect(t, su_first(&tr, .Sidewalk) > 0)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
}

// Takeoff is exactly PREJUMP_FRAMES after the press; gap window+1 is a jump plus an unrelated press.
@(test)
test_upwin_sad_gap_past_window_and_takeoff :: proc(t: ^testing.T) {
	b: Segs
	sg(&b, KU, 1)
	sg(&b, {}, 40)
	tr: Tr
	_ = su_exec(&b, &tr)
	testing.expect_value(t, su_first(&tr, .Jump), PREJUMP_FRAMES)
	testing.expect_value(t, su_first(&tr, .Pre_Jump), 0)

	b2: Segs
	sg_dtap(&b2, KU, UP_DOUBLETAP_WINDOW + 1)
	sg(&b2, {}, 40)
	tr2: Tr
	_ = su_exec(&b2, &tr2)
	testing.expect_value(t, su_first(&tr2, .Jump), PREJUMP_FRAMES)
	testing.expect_value(t, su_first(&tr2, .Sidestep), -1)
	// the 13th-frame press happens in the air and is just a press
	testing.expect_value(t, su_entries(&tr2, .Jump) >= 1, true)
}

// Any other direction pressed between the two Up taps breaks the pair, before and after takeoff.
@(test)
test_upwin_sad_other_direction_breaks_pair :: proc(t: ^testing.T) {
	for other in ([?]Input{FWD, BACK, KD}) {
		for mid in 2 ..< UP_DOUBLETAP_WINDOW - 1 {
			b: Segs
			sg(&b, KU, 1)
			sg(&b, {}, mid - 1)
			sg(&b, other, 1)
			sg(&b, {}, UP_DOUBLETAP_WINDOW - mid - 1)
			sg(&b, KU, 1) // 2nd Up at gap == UP_DOUBLETAP_WINDOW: would pair, but the other press broke it
			sg(&b, {}, 40)
			tr: Tr
			_ = su_exec(&b, &tr)
			testing.expectf(t, su_first(&tr, .Sidestep) < 0, "other %v at %d:%s", other, mid, su_runs(&tr))
		}
	}
}

// A press made in the air long after the first pair expired never snaps a hop (state_frame guard).
@(test)
test_upwin_sad_midair_press_never_snaps :: proc(t: ^testing.T) {
	b: Segs
	sg_dtap(&b, KU, 14) // gap 14: jump, 2nd press is a fresh tap in the air
	sg_at(&b, 18, KU) // 4 frames later, inside 12 of the fresh tap, 10 frames into the jump
	sg(&b, {}, 40)
	tr: Tr
	_ = su_exec(&b, &tr)
	testing.expectf(t, su_first(&tr, .Sidestep) < 0, "%s", su_runs(&tr))
}

// Diagonal jump (f held) is never snapped by an Up re-press.
@(test)
test_upwin_diag_jump_not_snapped :: proc(t: ^testing.T) {
	for gap in 2 ..= UP_DOUBLETAP_WINDOW {
		b: Segs
		sg(&b, FWD, 1)
		sg(&b, FWD + KU, 1)
		sg(&b, FWD, gap - 1)
		sg(&b, FWD + KU, 1)
		sg(&b, FWD, 10)
		tr: Tr
		_ = su_exec(&b, &tr)
		testing.expectf(t, su_first(&tr, .Jump) >= 0, "diag gap %d:%s", gap, su_runs(&tr))
	}
}

// Zero-value / injected states: the snap needs the plain-hop marker and an early Jump frame.
@(test)
test_upwin_zero_value_guards :: proc(t: ^testing.T) {
	setup :: proc(s: ^Game_State, plen: i32, sframe: i32) {
		init(s)
		f := &s.fighters[0]
		f.state = .Jump
		f.vy = JUMP_VY
		f.y = FIXED_ONE / 10
		f.prejump_len = plen
		f.state_frame = sframe
		f.tap_dir = TAP_UP
		f.tap_timer = UP_DOUBLETAP_WINDOW
		// ring: Up pressed 3 frames before the coming step (the pair's first press)
		f.hist_n = 20
		f.input_hist[(21 - 3) & (HIST_LEN - 1)] = transmute(u16)Input{.Up}
	}
	s: Game_State
	setup(&s, 0, 1) // no marker (diag / re-jump / zero value)
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	setup(&s, PREJUMP_DIAG_FRAMES, 1)
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	setup(&s, PREJUMP_FRAMES, UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES + 1) // too late into the hop
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	setup(&s, PREJUMP_FRAMES, 0) // marker + early frame: snaps
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	// no tap armed: nothing to cancel
	setup(&s, PREJUMP_FRAMES, 0)
	s.fighters[0].tap_dir = TAP_NONE
	s.fighters[0].tap_timer = 0
	step(&s, {{.Up}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
}

// Sync: P2 mirrored plays the same u,u at every gap and stays in lock-step with P1.
@(test)
test_upwin_sync_mirror :: proc(t: ^testing.T) {
	for gap in 2 ..= UP_DOUBLETAP_WINDOW + 1 {
		s: Game_State
		init(&s)
		for i in 0 ..< 50 {
			in1: Input
			if i == 0 || i == gap {in1 = {.Up}}
			step(&s, {in1, mirror(in1)})
			testing.expect_value(t, s.fighters[1].state, s.fighters[0].state)
			testing.expect_value(t, s.fighters[1].y, s.fighters[0].y)
		}
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	}
}

// Fuzz: random Up-heavy inputs for both fighters. Grounded states are always at y == 0, vy == 0,
// and the sim is deterministic over a replay.
@(test)
test_upwin_chaos_grounded_invariant :: proc(t: ^testing.T) {
	hashes: [2]u64
	for rep in 0 ..< 2 {
		s: Game_State
		init(&s)
		lcg: u32 = 4242
		for _ in 0 ..< 20000 {
			ins: [2]Input
			for p in 0 ..< 2 {
				lcg = lcg * 1664525 + 1013904223
				r := lcg >> 16
				if r & 3 == 0 {ins[p] += {.Up}}
				if r & 15 == 5 {ins[p] += {.Right}}
				if r & 15 == 6 {ins[p] += {.Left}}
				if r & 31 == 7 {ins[p] += {.Down}}
			}
			step(&s, ins)
			for f in s.fighters {
				if f.state != .Jump {
					testing.expect_value(t, f.y, Fixed(0))
					testing.expect_value(t, f.vy, Fixed(0))
				}
			}
		}
		hashes[rep] = state_hash(&s)
	}
	testing.expect_value(t, hashes[0], hashes[1])
}

// ---- Held / hopping Up and held / crouching Down are never the first tap of a pair ----

// A pair needs a quick first tap: sidestep iff first press held <= TAP_MAX_FRAMES and press-to-press <= window.
@(test)
test_tapheld_vertical_pair_table :: proc(t: ^testing.T) {
	for key in ([2]Button{.Up, .Down}) {
		window := key == .Up ? UP_DOUBLETAP_WINDOW : DOUBLE_TAP_WINDOW_VERT
		for h in 1 ..= 60 {
			for g in 1 ..= 30 {
				s: Game_State
				init(&s)
				run(&s, {key}, {}, h)
				run(&s, {}, {}, g)
				saw := false
				for i in 0 ..< 40 {
					step(&s, {i < 2 ? Input{key} : Input{}, {}})
					if s.fighters[0].state == .Sidestep {saw = true}
				}
				want := h <= TAP_MAX_FRAMES && h + g <= window
				testing.expectf(t, saw == want, "%v held %d release %d: sidestep=%v want %v", key, h, g, saw, want)
			}
		}
	}
}

// Holding Up for a long time (takeoff, flight, landing, re-hops) never sidesteps; Down likewise never
// anything but Crouch; no phantom edge appears while held.
@(test)
test_tapheld_long_hold_never_sidesteps :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	for _ in 0 ..< 200 {
		step(&s, {{.Up}, {}})
		testing.expect(t, s.fighters[0].state != .Sidestep && s.fighters[0].state != .Sidewalk)
	}
	init(&s)
	for _ in 0 ..< 200 {
		step(&s, {{.Down}, {}})
		testing.expect(t, s.fighters[0].state != .Sidestep)
	}
}

// Release the hop key mid-air and re-press (also just after landing): no sidestep unless a true quick tap pair.
@(test)
test_tapheld_hop_release_repress :: proc(t: ^testing.T) {
	for rel in 9 ..= 45 {
		for g in 1 ..= 14 {
			s: Game_State
			init(&s)
			run(&s, {.Up}, {}, rel)
			run(&s, {}, {}, g)
			any_side := false
			for _ in 0 ..< 30 {
				step(&s, {{.Up}, {}})
				if s.fighters[0].state == .Sidestep {any_side = true}
			}
			testing.expectf(t, !any_side, "hold %d release %d re-press: sidestep", rel, g)
		}
	}
}

// Sync: the same held-then-repress and crouch-release scripts give identical P1 / mirrored P2 behavior.
@(test)
test_tapheld_sync_mirror :: proc(t: ^testing.T) {
	for key in ([2]Button{.Up, .Down}) {
		for h in ([?]int{3, 6, 7, 9, 20}) {
			for g in ([?]int{1, 3, 6, 12}) {
				s: Game_State
				init(&s)
				for i in 0 ..< 60 {
					in1: Input
					if i < h || (i >= h + g && i < h + g + 2) {in1 = {key}}
					step(&s, {in1, mirror(in1)})
					testing.expect_value(t, s.fighters[1].state, s.fighters[0].state)
				}
			}
		}
	}
}

// Poison: an armed tracker with an empty ring (corrupt / injected) must not pair; a crouch release
// arms nothing and state stays sane.
@(test)
test_tapheld_poison_tracker_without_history :: proc(t: ^testing.T) {
	for tap in ([2]i32{TAP_UP, TAP_DOWN}) {
		s: Game_State
		init(&s)
		f := &s.fighters[0]
		f.tap_dir = tap
		f.tap_timer = 12
		step(&s, {{tap == TAP_UP ? Button.Up : Button.Down}, {}})
		testing.expect(t, s.fighters[0].state != .Sidestep)
	}
	// crouch release arms no tap
	s: Game_State
	init(&s)
	run(&s, {.Down}, {}, 20)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].tap_dir, i32(TAP_NONE))
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	// crouch_block release arms none either
	init(&s)
	run(&s, {.Down, .Left}, {}, 5)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].tap_dir, i32(TAP_NONE))
}
