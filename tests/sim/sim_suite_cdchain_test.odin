package sim_tests

// CATEGORY: CDCHAIN. Crouch_Dash chaining (ADR 0014): from frame CROUCH_DASH_CHAIN_FRAME (6) a Crouch_Dash cancels
// through CANCEL_TABLE rows into another Crouch_Dash (f,n,d,d/f again), Dash_F, Sidestep, Crouch_Block or Guard; the
// motion is consumed on entry. `make test-cat CAT=cdchain`.

import "core:testing"

// P1 (or P2) performs the first crouch dash (entered on step 6), then plays `b`. Returns the trace of fighter idx.
cd_run :: proc(idx: int, b: ^Segs, tr: ^Cr_Tr) -> (s: Game_State) {
	s = cr_init()
	first := cr_motion(2, 2, 2, DF, 1) // the dash is entered on step 6 (frame 0 = step 6)
	cr_play(&s, idx, &first, tr)
	cr_play(&s, idx, b, tr)
	return
}

CD_E :: 6 // step on which the first dash is entered

// The motion (release), f, n, d, d/f with its d/f on the dash frame `at` (frame 0 = step CD_E, at >= 5): f at at-3, n at at-2, d at at-1.
// The first dash's d/f keeps being held until the f frame, so the script is relative to the step after the entry.
cd_motion_at :: proc(b: ^Segs, at: int) {
	sg(b, DF, at - 5) // frames 1 .. at-5: d/f still held
	sg(b, {}, 1) // the f of the motion must be a fresh press, so everything is released first
	sg(b, FWD, 1)
	sg(b, {}, 1)
	sg(b, KD, 1)
	sg(b, DF, 40)
}

cd_entries :: proc(tr: ^Cr_Tr, st: Fighter_State) -> (n: int) {
	for i in 0 ..< tr.n {
		if tr.st[i] == st && (i == 0 || tr.st[i - 1] != st || tr.sf[i] == 0) {n += 1}
	}
	return
}

@(test)
test_cdchain_happy_motion_chains_exactly_at_frame_6 :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for at in 5 ..= 8 { // arrival frame of the second motion; early ones are buffered up to the chain frame (its f press is inside the 6 f lock)
			b: Segs
			cd_motion_at(&b, at)
			tr: Cr_Tr
			_ = cd_run(idx, &b, &tr)
			want := CD_E + max(at, CROUCH_DASH_CHAIN_FRAME)
			testing.expectf(t, tr.st[want] == .Crouch_Dash && tr.sf[want] == 0, "P%d at %d: step %d is %v/%d:%s", idx + 1, at, want, tr.st[want], tr.sf[want], cr_runs(&tr))
			if want > 0 {testing.expectf(t, tr.sf[want - 1] == i32(want - 1 - CD_E), "P%d at %d: the first dash was cut early", idx + 1, at)}
			testing.expectf(t, cd_entries(&tr, .Crouch_Dash) == 2, "P%d at %d: %d dashes", idx + 1, at, cd_entries(&tr, .Crouch_Dash))
		}
	}
}

// RULE (movement.md 22.5): a plain f press on dash frames 6 .. 10 pairs with the d/f press that started the dash
// (f,f tracker, 10 f window) and is the CD>Dash_F cancel, so a motion whose f lands there becomes a Dash_F.
@(test)
test_cdchain_happy_an_f_press_in_frames_6_to_10_is_the_ff_dash_not_the_motion :: proc(t: ^testing.T) {
	for at in 9 ..= 10 {
		b: Segs
		cd_motion_at(&b, at)
		tr: Cr_Tr
		_ = cd_run(0, &b, &tr)
		testing.expectf(t, cd_entries(&tr, .Crouch_Dash) == 1 && cr_first(&tr, .Dash_F) >= 0, "at %d:%s", at, cr_runs(&tr))
	}
}

@(test)
test_cdchain_happy_other_options_open_at_frame_6 :: proc(t: ^testing.T) {
	Case :: struct {
		name:  string,
		build: proc(b: ^Segs),
		want:  Fighter_State,
		at:    int, // step (relative to CD_E) of the entry
	}
	// every script first releases d/f for frame 1 so the presses below are fresh edges
	cases := [?]Case{
		{"f,f", proc(b: ^Segs) {sg(b, {}, 4); sg(b, FWD); sg(b, {}); sg(b, FWD, 3)}, .Dash_F, 7},
		{"u,u", proc(b: ^Segs) {sg(b, {}, 4); sg(b, KU); sg(b, {}); sg(b, KU, 3)}, .Sidestep, 7},
		{"d/b", proc(b: ^Segs) {sg(b, {}, 5); sg(b, DB, 5)}, .Crouch_Block, 6},
		{"b", proc(b: ^Segs) {sg(b, {}, 5); sg(b, BACK, 5)}, .Guard, 6},
	}
	for c in cases {
		for idx in 0 ..< 2 {
			b: Segs
			c.build(&b)
			tr: Cr_Tr
			_ = cd_run(idx, &b, &tr)
			testing.expectf(t, tr.st[CD_E + c.at] == c.want, "P%d %s: step %d is %v:%s", idx + 1, c.name, CD_E + c.at, tr.st[CD_E + c.at], cr_runs(&tr))
			testing.expectf(t, tr.st[CD_E + c.at - 1] == .Crouch_Dash || c.at > 6, "P%d %s: cancelled before the first dash allowed it", idx + 1, c.name)
		}
	}
}

@(test)
test_cdchain_sad_early_cancel_inputs_are_locked_then_buffered :: proc(t: ^testing.T) {
	// b pressed on dash frame 3 (and held): the dash is locked until frame 6, then the buffered b fires Guard at once
	b: Segs
	sg(&b, DF, 2)
	sg(&b, BACK, 10)
	tr: Cr_Tr
	_ = cd_run(0, &b, &tr)
	for k in 0 ..< CROUCH_DASH_CHAIN_FRAME {
		testing.expectf(t, tr.st[CD_E + k] == .Crouch_Dash, "frame %d is %v", k, tr.st[CD_E + k])
	}
	testing.expect_value(t, tr.st[CD_E + CROUCH_DASH_CHAIN_FRAME], Fighter_State.Guard)
}

@(test)
test_cdchain_sad_one_motion_cannot_fire_twice_and_cleared_history_dash_completes :: proc(t: ^testing.T) {
	b: Segs
	cd_motion_at(&b, 8)
	tr: Cr_Tr
	_ = cd_run(0, &b, &tr)
	// d/f is held for 40 frames after the chain: the second dash plays its full length, then Crouch_Walk; no 3rd dash
	testing.expect_value(t, cd_entries(&tr, .Crouch_Dash), 2)
	e2 := CD_E + 8
	for k in 0 ..< CROUCH_DASH_FRAMES {
		testing.expectf(t, tr.st[e2 + k] == .Crouch_Dash && tr.sf[e2 + k] == i32(k), "second dash frame %d: %v/%d", k, tr.st[e2 + k], tr.sf[e2 + k])
	}
	testing.expect_value(t, tr.st[e2 + CROUCH_DASH_FRAMES], Fighter_State.Crouch_Walk)
}

@(test)
test_cdchain_sad_wrong_motions_do_not_chain :: proc(t: ^testing.T) {
	// f then d/f without the neutral, a chord, and d/f alone never chain
	scripts := [?][]Seg{
		{{DF, 2}, {FWD, 1}, {DF, 20}},
		{{DF, 2}, {{}, 1}, {DF, 20}},
		{{DF, 2}, {FWD, 1}, {KD, 1}, {DF, 20}}, // no neutral frame between f and d
	}
	for sc in scripts {
		b: Segs
		for g in sc {sg(&b, g.inp, g.n)}
		tr: Cr_Tr
		_ = cd_run(0, &b, &tr)
		testing.expectf(t, cd_entries(&tr, .Crouch_Dash) == 1, "a wrong motion chained:%s", cr_runs(&tr))
	}
}

@(test)
test_cdchain_zero_and_poison_history :: proc(t: ^testing.T) {
	// hostile ring buffer / cancel_mark in Crouch_Dash: no panic, invariants hold
	for junk in ([?]u16{0, 0xFFFF, 0x1234, 0x00FF, 0xFF00}) {
		s := cr_init()
		enter_state(&s.fighters[0], .Crouch_Dash)
		s.fighters[0].state_frame = 9
		for &h in s.fighters[0].input_hist {h = junk}
		s.fighters[0].hist_n = 31
		s.fighters[0].cancel_mark = 7
		for k in 0 ..< 60 {
			step(&s, {k % 5 == 0 ? FWD : DF, {}})
			testing.expect_value(t, check_invariants(&s, -1), "")
		}
	}
}

@(test)
test_cdchain_sync_priority_tie_break_is_the_same_after_a_rollback :: proc(t: ^testing.T) {
	// the motion and a held b complete on the same frame: the table order decides (motion first), also after a replay
	run_it :: proc(restore_at: int) -> Game_State {
		s := cr_init()
		inputs: [80]Input
		for i in 0 ..< 80 {
			switch {
			case i < 6:
				inputs[i] = i < 2 ? FWD : (i < 4 ? Input{} : (i == 4 ? KD : DF))
			case i >= 8 && i < 9:
				inputs[i] = FWD
			case i == 9:
				inputs[i] = {}
			case i == 10:
				inputs[i] = KD
			case i >= 11 && i < 14:
				inputs[i] = DF
			case:
				inputs[i] = i % 17 < 5 ? BACK : DF
			}
		}
		snap: Game_State
		for i in 0 ..< 80 {
			if i == restore_at {snap = s}
			step(&s, {inputs[i], mirror(inputs[i])})
		}
		if restore_at >= 0 {
			s = snap
			for i in restore_at ..< 80 {
				step(&s, {inputs[i], mirror(inputs[i])})
			}
		}
		return s
	}
	ref := run_it(-1)
	for at in ([?]int{2, 6, 9, 12, 13, 30} ) {
		testing.expect(t, run_it(at) == ref, "rollback diverged")
	}
}

@(test)
test_cdchain_chaos_wavedash_spam_stays_bounded :: proc(t: ^testing.T) {
	s := cr_init(FIXED_ONE * 6)
	first := cr_motion(2, 2, 2, DF, 1)
	tr: Cr_Tr
	cr_play(&s, 0, &first, &tr)
	dashes, last_entry := 1, CD_E
	step_i := CD_E + 1
	for _ in 0 ..< 40 { // 6-frame cycles: n, f, n, d, d/f x2 (the f press stays inside the 6 f lock, the chain fires on frame 6)
		cyc: Segs
		sg(&cyc, {})
		sg(&cyc, FWD)
		sg(&cyc, {})
		sg(&cyc, KD)
		sg(&cyc, DF, 2)
		for g in cyc.a[:cyc.n] {
			for _ in 0 ..< g.n {
				wk_step(&s, 0, g.inp)
				f := &s.fighters[0]
				if f.state == .Crouch_Dash && f.state_frame == 0 {
					dashes += 1
					testing.expect(t, step_i - last_entry >= CROUCH_DASH_CHAIN_FRAME, "chained before frame 6")
					last_entry = step_i
				}
				msg := check_invariants(&s, -1)
				testing.expectf(t, msg == "", "step %d: %s", step_i, msg)
				step_i += 1
			}
		}
	}
	testing.expect(t, dashes >= 20, "spam never chained")
}
