package sim_tests

// CATEGORY: CTRL. Control feel (ADR 0031): (1) movement presses made while the fighter cannot act (attack recovery, Hit_Stun /
// Block_Stun, the wake moves, Bt_Turn) fire on the step the fighter is free, inside MOVE_BUFFER_FRAMES, once, behind a buffered attack
// press, with a double tap still a double tap; (2) a move started from a held crouch keeps the crouch hurt cylinder for its first
// CROUCH_START_HURT_FRAMES frames; (3) a single cancelled by a reserved partner (1+3 / 2+4 / 1+4 / 2+3) leaves no trace.
// Timeline convention of this file: a source state (a recovery) is placed, `E` = the step on which it ends when nothing is pressed
// (the state after step E is the new one). A press "ago a" is a press edge on step E - a, so it is `a` frames old on the exit step.
// Run only these: make test-cat CAT=ctrl

import "core:testing"

// ---------------------------------------------------------------- harness

Ct_Src :: enum {
	Attack, // a jab, recovery in progress
	Hit_Stun,
	Block_Stun,
	Wake_Stand,
	Wake_Crouch,
	Quick_Stand,
	Wake_Backdash,
	Tech_Roll,
	Wake_Kick,
	Bt_Turn,
}

CT_ALL_SRC :: [?]Ct_Src{.Attack, .Hit_Stun, .Block_Stun, .Wake_Stand, .Wake_Crouch, .Quick_Stand, .Wake_Backdash, .Tech_Roll, .Wake_Kick, .Bt_Turn}

// The state the source puts the fighter in (the jab is started through the real press).
ct_place :: proc(src: Ct_Src, who: int) -> (s: Game_State, st: Fighter_State) {
	init(&s)
	f := &s.fighters[who]
	switch src {
	case .Attack:
		step(&s, tt_in(who, {.B1}))
		st = .Attack
	case .Hit_Stun:
		enter_stun(f, .Hit_Stun, 14, 0, 0)
		st = .Hit_Stun
	case .Block_Stun:
		enter_stun(f, .Block_Stun, 14, 0, 0)
		st = .Block_Stun
	case .Wake_Stand:
		enter_state(f, .Wake_Stand)
		st = .Wake_Stand
	case .Wake_Crouch:
		enter_state(f, .Wake_Crouch)
		st = .Wake_Crouch
	case .Quick_Stand:
		enter_state(f, .Quick_Stand)
		st = .Quick_Stand
	case .Wake_Backdash:
		enter_state(f, .Wake_Backdash)
		st = .Wake_Backdash
	case .Tech_Roll:
		enter_state(f, .Tech_Roll_L)
		st = .Tech_Roll_L
	case .Wake_Kick:
		enter_state(f, .Wake_Low_Kick)
		st = .Wake_Low_Kick
	case .Bt_Turn:
		s = tt_place(.Bt_Turn, who)
		st = .Bt_Turn
	}
	return
}

// Steps until the source ends under an idle pad (E; the state after step E is a new one).
ct_exit_step :: proc(src: Ct_Src, who: int) -> int {
	s, st := ct_place(src, who)
	for n in 1 ..= 200 {
		step(&s, {})
		if s.fighters[who].state != st {return n}
	}
	return -1
}

// A press: the pad `pad` (relative, P1 style) held for `len` steps starting on step E + at (at <= 0: before the exit).
Ct_Ev :: struct {
	at:  int,
	pad: Input,
	len: int,
}

ct_ev :: proc(at: int, pad: Input, len := 1) -> Ct_Ev {
	return {at, pad, len}
}

// Frames of a trace: the fighter `who` after each step 1 .. E + after.
Ct_Step :: struct {
	st:    Fighter_State,
	sf:    i32,
	atk:   i32,
	side:  i32,
	pre:   i32,
	pos:   Vec2,
	state: Game_State,
}

ct_pad_at :: proc(evs: []Ct_Ev, e, n: int) -> (p: Input) {
	for ev in evs {
		if n >= e + ev.at && n < e + ev.at + ev.len {p += ev.pad}
	}
	return
}

ct_play :: proc(src: Ct_Src, who: int, evs: []Ct_Ev, after: int, snap_at := -1) -> (tr: [dynamic]Ct_Step, e: int, final: Game_State) {
	e = ct_exit_step(src, who)
	s, _ := ct_place(src, who)
	for n in 1 ..= e + after {
		pad := ct_pad_at(evs, e, n)
		step(&s, tt_in(who, pad))
		f := &s.fighters[who]
		append(&tr, Ct_Step{f.state, f.state_frame, f.atk, f.side_dir, f.prejump_len, f.pos, s})
	}
	final = s
	return
}

// The state of fighter `who` on the exit step E.
ct_at_exit :: proc(src: Ct_Src, who: int, evs: []Ct_Ev) -> (st: Fighter_State, sf: i32, side: i32, pre: i32) {
	tr, e, _ := ct_play(src, who, evs, 2)
	defer delete(tr)
	x := tr[e - 1]
	return x.st, x.sf, x.side, x.pre
}

// Does the trace enter `st` (from another state) how many times?
ct_entries :: proc(tr: []Ct_Step, st: Fighter_State) -> (n: int) {
	for i in 0 ..< len(tr) {
		if tr[i].st == st && (i == 0 || tr[i - 1].st != st) {n += 1}
	}
	return
}

CT_TAP_BOTH :: [2]int{0, 1}

// Pad events of a double tap of key `k` whose second press is `a2` frames old and whose first is `a1` old (a1 > a2).
ct_dtap :: proc(k: Input, a1, a2: int) -> [2]Ct_Ev {
	return {ct_ev(-a1, k), ct_ev(-a2, k)}
}

// ---------------------------------------------------------------- 1. lost presses fire on the exit step (every source, P1 and P2)

@(test)
test_ctrl_a_double_taps_and_the_jump_fire_on_the_exit_step_for_every_source_and_player :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		key:  Input,
		want: Fighter_State,
		side: i32, // Sidestep side_dir
	}
	cases := [?]Case{{"f,f", {.Right}, .Dash_F, 0}, {"b,b", {.Left}, .Backdash, 0}, {"d,d", {.Down}, .Sidestep, -1}, {"u,u", {.Up}, .Sidestep, 1}}
	for src in CT_ALL_SRC {
		for who in 0 ..< 2 {
			for c in cases {
				for a2 in 0 ..= MOVE_BUFFER_FRAMES {
					gap := min(3, ct_exit_step(src, who) - 1 - a2) // the first press must fall inside the source (Bt_Turn lasts 11 steps)
					evs := ct_dtap(c.key, a2 + gap, a2)
					st, sf, side, _ := ct_at_exit(src, who, evs[:])
					testing.expectf(t, st == c.want && sf == 0, "%v P%d %s second press %d old: state %v/%d, want %v/0", src, who + 1, c.name, a2, st, sf, c.want)
					if c.want == .Sidestep {testing.expectf(t, side == c.side, "%v P%d %s side %d, want %d", src, who + 1, c.name, side, c.side)}
				}
				// one frame past the window: lost (the exit step is a plain recovery)
				evs := ct_dtap(c.key, MOVE_BUFFER_FRAMES + 3, MOVE_BUFFER_FRAMES + 1)
				st, _, _, _ := ct_at_exit(src, who, evs[:])
				testing.expectf(t, st != c.want, "%v P%d %s second press %d old (past the window) still fired %v", src, who + 1, c.name, MOVE_BUFFER_FRAMES + 1, st)
			}
			// a single Up press: Pre_Jump with the plain takeoff delay
			for a in 0 ..= MOVE_BUFFER_FRAMES {
				st, sf, _, pre := ct_at_exit(src, who, {ct_ev(-a, KU)})
				testing.expectf(t, st == .Pre_Jump && sf == 0 && pre == PREJUMP_FRAMES, "%v P%d single u %d old: state %v/%d prejump %d", src, who + 1, a, st, sf, pre)
			}
			st, _, _, _ := ct_at_exit(src, who, {ct_ev(-(MOVE_BUFFER_FRAMES + 1), KU)})
			testing.expectf(t, st != .Pre_Jump, "%v P%d single u past the window jumped", src, who + 1)
			// u/f held on the press: the diagonal takeoff delay
			st2, _, _, pre2 := ct_at_exit(src, who, {ct_ev(-3, {.Up, .Right}, 4)})
			testing.expectf(t, st2 == .Pre_Jump && pre2 == PREJUMP_DIAG_FRAMES, "%v P%d u/f: state %v prejump %d", src, who + 1, st2, pre2)
		}
	}
}

// The window is the same for every source (one constant, one rule), the edge frames are the ones the table states.
@(test)
test_ctrl_b_the_window_constants_are_the_documented_ones :: proc(t: ^testing.T) {
	testing.expect_value(t, MOVE_BUFFER_FRAMES, 8)
	testing.expect_value(t, ATTACK_BUFFER_FRAMES, 4) // locked
	testing.expect_value(t, CANCEL_BUFFER_FRAMES, 6) // locked
	testing.expect_value(t, HIST_LEN, 16) // locked
	testing.expect(t, MOVE_BUFFER_FRAMES > CANCEL_BUFFER_FRAMES && MOVE_BUFFER_FRAMES < HIST_LEN - 1)
}

// ---------------------------------------------------------------- 2. no double fire, consumed, once

@(test)
test_ctrl_c_a_buffered_movement_fires_exactly_once :: proc(t: ^testing.T) {
	cases := [?]struct {
		key:  Input,
		want: Fighter_State,
	}{{{.Right}, .Dash_F}, {{.Left}, .Backdash}, {{.Down}, .Sidestep}, {{.Up}, .Sidestep}}
	for src in CT_ALL_SRC {
		for who in 0 ..< 2 {
			for c in cases {
				evs := ct_dtap(c.key, 5, 2)
				tr, e, _ := ct_play(src, who, evs[:], 80)
				defer delete(tr)
				testing.expectf(t, ct_entries(tr[e - 1:], c.want) == 1, "%v P%d %v key %v entered %d times", src, who + 1, c.want, c.key, ct_entries(tr[e - 1:], c.want))
			}
			// three presses f, f, f inside the window: one dash, the third press is a new first tap (no second dash)
			evs := [?]Ct_Ev{ct_ev(-8, {.Right}), ct_ev(-5, {.Right}), ct_ev(-2, {.Right})}
			tr, e, _ := ct_play(src, who, evs[:], 80)
			defer delete(tr)
			testing.expectf(t, ct_entries(tr[e - 1:], .Dash_F) == 1, "%v P%d f,f,f: %d dashes", src, who + 1, ct_entries(tr[e - 1:], .Dash_F))
			// a single jump press: one Pre_Jump, one Jump
			tr2, e2, _ := ct_play(src, who, {ct_ev(-3, KU)}, 80)
			defer delete(tr2)
			testing.expectf(t, ct_entries(tr2[e2 - 1:], .Pre_Jump) == 1 && ct_entries(tr2[e2 - 1:], .Jump) == 1, "%v P%d single u: %d pre-jumps", src, who + 1, ct_entries(tr2[e2 - 1:], .Pre_Jump))
		}
	}
}

// The press behind the fired one is spent too: f,f then u (jump) in the window: only the dash fires, the jump press does not leak out of the dash.
@(test)
test_ctrl_d_older_presses_do_not_leak_into_the_next_state :: proc(t: ^testing.T) {
	for src in ([?]Ct_Src{.Attack, .Hit_Stun}) {
		evs := [?]Ct_Ev{ct_ev(-7, {.Up}), ct_ev(-5, {.Right}), ct_ev(-2, {.Right})}
		tr, e, _ := ct_play(src, 0, evs[:], 60)
		defer delete(tr)
		testing.expectf(t, tr[e - 1].st == .Dash_F, "%v: f,f after a u press: %v", src, tr[e - 1].st)
		testing.expectf(t, ct_entries(tr[e - 1:], .Pre_Jump) == 0, "%v: the older u press leaked into a jump after the dash", src)
	}
}

// ---------------------------------------------------------------- 3. attack beats movement, in both directions

@(test)
test_ctrl_e_a_buffered_attack_beats_the_buffered_movement_and_spends_it :: proc(t: ^testing.T) {
	for src in ([?]Ct_Src{.Attack, .Hit_Stun, .Block_Stun, .Wake_Stand}) {
		for who in 0 ..< 2 {
			for a in 0 ..= ATTACK_BUFFER_FRAMES {
				evs := [?]Ct_Ev{ct_ev(-(a + 4), {.Right}), ct_ev(-(a + 1), {.Right}), ct_ev(-a, {.B1})}
				// the dash keys are older than the jab: the jab (inside the 4 f attack buffer) wins
				tr, e, _ := ct_play(src, who, evs[:], 90)
				defer delete(tr)
				testing.expectf(t, tr[e - 1].st == .Attack && tr[e - 1].atk == 1, "%v P%d jab %d old + f,f: exit step %v/%d", src, who + 1, a, tr[e - 1].st, tr[e - 1].atk)
				testing.expectf(t, ct_entries(tr[e - 1:], .Dash_F) == 0, "%v P%d: the spent dash fired after the jab", src, who + 1)
			}
			// the jab is past the 4 f buffer: it is lost and the dash fires (the movement window is wider)
			evs := [?]Ct_Ev{ct_ev(-8, {.B1}), ct_ev(-6, {.Right}), ct_ev(-3, {.Right})}
			if src == .Attack || src == .Hit_Stun {
				tr, e, _ := ct_play(src, who, evs[:], 90)
				defer delete(tr)
				testing.expectf(t, tr[e - 1].st == .Dash_F, "%v P%d old jab + f,f: %v", src, who + 1, tr[e - 1].st)
				attacks := 0
				for x in tr[e - 1:] {
					if x.st == .Attack {attacks += 1}
				}
				testing.expectf(t, attacks == 0, "%v P%d: the lost jab started after the dash", src, who + 1)
			}
		}
	}
}

// A chord pressed in the buffer is an attack press as well.
@(test)
test_ctrl_f_a_buffered_chord_beats_the_buffered_movement :: proc(t: ^testing.T) {
	evs := [?]Ct_Ev{ct_ev(-6, {.Up}), ct_ev(-1, {.B1, .B2})}
	tr, e, _ := ct_play(.Hit_Stun, 0, evs[:], 40)
	defer delete(tr)
	testing.expect_value(t, tr[e - 1].st, Fighter_State.Attack)
	testing.expect_value(t, tr[e - 1].atk, i32(48)) // 1+2
}

// ---------------------------------------------------------------- 4. a double tap is still a double tap

@(test)
test_ctrl_g_double_tap_integrity :: proc(t: ^testing.T) {
	for src in ([?]Ct_Src{.Attack, .Hit_Stun}) {
		for who in 0 ..< 2 {
			// one f in the recovery, the second after the exit inside the 10 f tap window: the live tracker dashes on that step
			tr, e, _ := ct_play(src, who, {ct_ev(-4, {.Right}), ct_ev(2, {.Right})}, 6)
			defer delete(tr)
			testing.expectf(t, tr[e - 1].st != .Dash_F && tr[e].st != .Dash_F, "%v P%d: a single f dashed", src, who + 1)
			testing.expectf(t, tr[e + 1].st == .Dash_F, "%v P%d: f (in the recovery) + f (2 after) is f,f: %v", src, who + 1, tr[e + 1].st)
			// a single f: no dash, ever
			tr1, _, _ := ct_play(src, who, {ct_ev(-4, {.Right})}, 40)
			defer delete(tr1)
			testing.expectf(t, ct_entries(tr1[:], .Dash_F) == 0, "%v P%d: one f dashed", src, who + 1)
			// f, u, f: another direction between the presses voids the pair
			evs := [?]Ct_Ev{ct_ev(-6, {.Right}), ct_ev(-4, {.Up}), ct_ev(-2, {.Right})}
			tr2, e2, _ := ct_play(src, who, evs[:], 3)
			defer delete(tr2)
			testing.expectf(t, tr2[e2 - 1].st != .Dash_F, "%v P%d: f,u,f dashed", src, who + 1)
			// the two presses further apart than the 10 f tap window: no dash
			far := [?]Ct_Ev{ct_ev(-(DOUBLE_TAP_WINDOW + 3), {.Right}), ct_ev(-1, {.Right})}
			if DOUBLE_TAP_WINDOW + 3 <= 14 {
				tr3, e3, _ := ct_play(src, who, far[:], 3)
				defer delete(tr3)
				testing.expectf(t, tr3[e3 - 1].st != .Dash_F, "%v P%d: f ... f %d frames apart dashed", src, who + 1, DOUBLE_TAP_WINDOW + 2)
			}
			// d,d: a held first d (crouch) is not a first tap
			held := [?]Ct_Ev{ct_ev(-12, {.Down}, 9), ct_ev(-2, {.Down})}
			tr4, e4, _ := ct_play(src, who, held[:], 3)
			defer delete(tr4)
			testing.expectf(t, tr4[e4 - 1].st != .Sidestep, "%v P%d: a held d then d sidestepped", src, who + 1)
		}
	}
}

// The pair is judged from the ring: the first press may be up to 14 frames old, never older. With the second press `a2` old the widest
// gap that still works is min(tap window, 14 - a2): documented in ADR 0031 as the remaining ring limit.
@(test)
test_ctrl_h_the_ring_limit_of_a_buffered_pair :: proc(t: ^testing.T) {
	for a2 in 0 ..= MOVE_BUFFER_FRAMES {
		widest := min(DOUBLE_TAP_WINDOW, HIST_LEN - 2 - a2)
		evs := ct_dtap({.Right}, a2 + widest, a2)
		st, _, _, _ := ct_at_exit(.Wake_Backdash, 0, evs[:])
		testing.expectf(t, st == .Dash_F, "second press %d old, gap %d: %v (the widest legal pair must fire)", a2, widest, st)
		if widest < DOUBLE_TAP_WINDOW {
			evs2 := ct_dtap({.Right}, a2 + widest + 1, a2)
			if a2 + widest + 1 < 14 + 1 {
				st2, _, _, _ := ct_at_exit(.Wake_Backdash, 0, evs2[:])
				testing.expectf(t, st2 != .Dash_F, "second press %d old, gap %d: %v (the ring cannot see the first press)", a2, widest + 1, st2)
			}
		}
	}
}

// ---------------------------------------------------------------- 5. defence keys (stun exits only)

@(test)
test_ctrl_i_a_released_guard_tap_in_a_stun_is_answered :: proc(t: ^testing.T) {
	for src in ([?]Ct_Src{.Hit_Stun, .Block_Stun}) {
		for who in 0 ..< 2 {
			st, sf, _, _ := ct_at_exit(src, who, {ct_ev(-4, {.Left})}) // b tapped 4 f before the end, released
			testing.expectf(t, st == .Guard && sf == 0, "%v P%d b tap: %v/%d", src, who + 1, st, sf)
			// a released d/b tap is a back press too: Guard (Crouch_Block is a held posture that crouch_control leaves the same step, so it is never buffered)
			st, _, _, _ = ct_at_exit(src, who, {ct_ev(-4, {.Down, .Left})})
			testing.expectf(t, st == .Guard, "%v P%d a released d/b tap produced %v", src, who + 1, st)
			st, _, _, _ = ct_at_exit(src, who, {ct_ev(-(MOVE_BUFFER_FRAMES + 1), {.Left})})
			testing.expectf(t, st != .Guard, "%v P%d b tap past the window guarded", src, who + 1)
			// the held keys are unchanged: held b = Guard, held d/b = Crouch_Block, held d = Crouch (ADR 0017)
			st, _, _, _ = ct_at_exit(src, who, {ct_ev(-12, {.Left}, 14)})
			testing.expectf(t, st == .Guard, "%v P%d held b: %v", src, who + 1, st)
			st, _, _, _ = ct_at_exit(src, who, {ct_ev(-12, {.Down, .Left}, 14)})
			testing.expectf(t, st == .Crouch_Block, "%v P%d held d/b: %v", src, who + 1, st)
			st, _, _, _ = ct_at_exit(src, who, {ct_ev(-12, {.Down}, 14)})
			testing.expectf(t, st == .Crouch, "%v P%d held d: %v", src, who + 1, st)
			// a b,b in the stun is a backdash, not a guard (taps first)
			bb := ct_dtap({.Left}, 5, 2)
			st, _, _, _ = ct_at_exit(src, who, bb[:])
			testing.expectf(t, st == .Backdash, "%v P%d b,b: %v", src, who + 1, st)
		}
	}
	// the attack recovery does NOT turn a released b / d/b tap into a guard (held b walks back there): documented decision
	st, _, _, _ := ct_at_exit(.Attack, 0, {ct_ev(-4, {.Left})})
	testing.expect(t, st != .Guard && st != .Crouch_Block, "an attack recovery answered a released b tap with a Guard")
	// a single d tap (released) never crouches: the 8 f pending window decides standing from crouching (movement.md, user rule)
	st, _, _, _ = ct_at_exit(.Hit_Stun, 0, {ct_ev(-4, {.Down})})
	testing.expect(t, st != .Crouch, "a released d tap crouched")
}

// ---------------------------------------------------------------- 6. the states that do NOT buffer, and the crouch dash

@(test)
test_ctrl_j_the_crouch_dash_motion_is_never_buffered_out_of_a_recovery :: proc(t: ^testing.T) {
	// f, n, d, d/f completed 1 frame before the end of a stun / an attack recovery: no Crouch_Dash (roadmap Phase 6 rule)
	evs := [?]Ct_Ev{ct_ev(-6, {.Right}), ct_ev(-4, {}), ct_ev(-3, {.Down}), ct_ev(-1, {.Down, .Right}, 6)}
	for src in ([?]Ct_Src{.Attack, .Hit_Stun, .Block_Stun}) {
		tr, e, _ := ct_play(src, 0, evs[:], 3)
		defer delete(tr)
		testing.expectf(t, tr[e - 1].st != .Crouch_Dash, "%v: the crouch dash was buffered out of a recovery", src)
	}
}

@(test)
test_ctrl_k_airborne_and_committed_states_do_not_buffer :: proc(t: ^testing.T) {
	// f,f pressed during a jump arc does not dash on landing (Landing has its own buffered rows from the cancel buffer, 6 f, tested in
	// trans); a double tap in the knockdown loop is a roll / wake choice, not a buffered dash
	s: Game_State
	init(&s)
	step(&s, {KU, {}})
	for _ in 0 ..< 60 {
		step(&s, {})
		if s.fighters[0].state == .Jump {break}
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	step(&s, {{.Right}, {}})
	step(&s, {{}, {}})
	step(&s, {{.Right}, {}})
	for _ in 0 ..< 60 {
		step(&s, {})
		if s.fighters[0].state == .Dash_F {testing.fail_now(t, "an airborne f,f dashed after landing")}
	}
}

// ---------------------------------------------------------------- 7. determinism, rollback, mirror

@(test)
test_ctrl_l_same_stream_twice_is_bit_identical :: proc(t: ^testing.T) {
	for src in CT_ALL_SRC {
		evs := ct_dtap({.Right}, 6, 3)
		_, _, a := ct_play(src, 0, evs[:], 30)
		_, _, b := ct_play(src, 0, evs[:], 30)
		testing.expectf(t, a == b && state_hash(&a) == state_hash(&b), "%v: two runs differ", src)
	}
}

@(test)
test_ctrl_m_rollback_from_inside_the_buffer_window_resimulates_to_the_same_hash :: proc(t: ^testing.T) {
	for src in ([?]Ct_Src{.Attack, .Hit_Stun, .Wake_Stand}) {
		for who in 0 ..< 2 {
			evs := ct_dtap({.Right}, 6, 3)
			ref_tr, e, ref := ct_play(src, who, evs[:], 30)
			defer delete(ref_tr)
			for at in 1 ..= e + 4 { // restore the state after step `at` (inside the window: at >= E - 8), replay the same pads
				s := ref_tr[at - 1].state
				for n in at + 1 ..= e + 30 {
					step(&s, tt_in(who, ct_pad_at(evs[:], e, n)))
				}
				testing.expectf(t, s == ref, "%v P%d: rollback from step %d diverged", src, who + 1, at)
			}
		}
	}
}

@(test)
test_ctrl_n_p1_and_p2_are_mirrors :: proc(t: ^testing.T) {
	cases := [?][]Ct_Ev{{ct_ev(-5, {.Right}), ct_ev(-2, {.Right})}, {ct_ev(-5, {.Down}), ct_ev(-2, {.Down})}, {ct_ev(-3, KU)}, {ct_ev(-4, {.Left}), ct_ev(-2, {.Left})}}
	for src in CT_ALL_SRC {
		for evs in cases {
			a, _, _ := ct_play(src, 0, evs, 40)
			b, _, _ := ct_play(src, 1, evs, 40)
			defer {delete(a); delete(b)}
			for i in 0 ..< len(a) {
				same := a[i].st == b[i].st && a[i].sf == b[i].sf && a[i].atk == b[i].atk && a[i].pos.x == fixed_neg(b[i].pos.x) && a[i].pos.z == b[i].pos.z
				if !same {
					testing.expectf(t, false, "%v: mirror broke at step %d: %v/%d vs %v/%d", src, i + 1, a[i].st, a[i].sf, b[i].st, b[i].sf)
					break
				}
			}
		}
	}
}

// ---------------------------------------------------------------- 8. chaos: random pads through stuns and attacks keep every invariant

@(test)
test_ctrl_o_chaos_random_pads_against_a_hitting_opponent :: proc(t: ^testing.T) {
	fires := 0
	for seed in 0 ..< 40 {
		s: Game_State
		duel_init(&s)
		x := u32(0x9E3779B9) * u32(seed + 1)
		pad :: proc(x: ^u32) -> Input {
			x^ = x^ * 1664525 + 1013904223
			bits := u16(x^ >> 20) & 0xFF
			return canonical_input(transmute(Input)bits)
		}
		prev := Fighter_State.Neutral
		for n in 0 ..< 600 {
			p1 := pad(&x)
			p2 := n % 40 == 5 ? Input{.B1} : (n % 40 == 17 ? Input{.B2} : Input{})
			step(&s, {p1, mirror(p2)})
			if msg := check_invariants(&s, n + 1); msg != "" {
				testing.expectf(t, false, "seed %d step %d: %s", seed, n + 1, msg)
				break
			}
			st := s.fighters[0].state
			if (st == .Dash_F || st == .Backdash || st == .Sidestep || st == .Pre_Jump) && (prev == .Hit_Stun || prev == .Block_Stun || prev == .Attack) {fires += 1}
			prev = st
		}
	}
	testing.expect(t, fires > 20, "the chaos runs never fired a buffered movement out of a recovery")
}

// ---------------------------------------------------------------- 9. crouch hurt cylinder from a held crouch

// P2 holds a crouch state long enough to be in `st`, presses `pad` (a move), and P1 throws `probe` so that it connects when P2 is on
// its frame `n` (state_frame n after the step). hit = P2 is in Hit_Stun afterwards.
ct_crouch_probe :: proc(who: int, hold: Input, press: Input, n: int, probe: i32) -> (hit: bool, st: Fighter_State, sf: i32) {
	s: Game_State
	duel_init(&s)
	d := who
	a := 1 - who
	for _ in 0 ..< 24 {
		step(&s, tt_in2(d, hold, a, {}))
	}
	step(&s, tt_in2(d, press, a, {})) // frame 0 of the move
	for _ in 0 ..< n - 1 {
		step(&s, tt_in2(d, hold, a, {}))
	}
	inject_attack(&s.fighters[a], probe)
	step(&s, tt_in2(d, hold, a, {}))
	f := &s.fighters[d]
	return f.state == .Hit_Stun, f.state, i32(n) // the contact step is frame n of the move (state_frame n after the step)
}

tt_in2 :: proc(who: int, rel: Input, who2: int, rel2: Input) -> [2]Input {
	r: [2]Input
	r[who] = who == 0 ? rel : mirror(rel)
	r[who2] = who2 == 0 ? rel2 : mirror(rel2)
	return r
}

CT_Crouch_Move :: struct {
	hold:  Input, // the held crouch (P1 style): d / d/b / d/f
	press: Input, // the same keys plus the button
	row:   i32,
}

// every crouch-start move: d+, d/b+ and d/f+ rows, plus the ones with no row of their own (d/b+1 is the jab, d+2 the jab)
CT_CROUCH_MOVES := [?]CT_Crouch_Move {
	{{.Down}, {.Down, .B1}, 14}, // d+1
	{{.Down}, {.Down, .B3}, 23}, // d+3 (Low, crusher)
	{{.Down}, {.Down, .B4}, 24}, // d+4 (Low, crusher)
	{{.Down, .Left}, {.Down, .Left, .B2}, 15}, // d/b+2
	{{.Down, .Left}, {.Down, .Left, .B4}, 25}, // d/b+4 (Low, crusher)
	{{.Down, .Right}, {.Down, .Right, .B1}, 9}, // d/f+1
	{{.Down, .Right}, {.Down, .Right, .B2}, 10}, // d/f+2
	{{.Down, .Right}, {.Down, .Right, .B3}, 28}, // d/f+3
	{{.Down, .Right}, {.Down, .Right, .B4}, 57}, // d/f+4 after a 24 frame hold = a FULL crouch: FC.d/f+4 (ADR 0034; the short-crouch d/f+4 is row 29, tested in p6a)
	{{.Down}, {.Down, .B2}, 2}, // d+2: no row, the neutral right jab
	{{.Down, .Left}, {.Down, .Left, .B1}, 1}, // d/b+1: no row, the neutral jab
}

@(test)
test_ctrl_p_a_move_from_a_held_crouch_keeps_the_crouch_cylinder_for_its_first_frames :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for m in CT_CROUCH_MOVES {
			row := attack_row(m.row)
			for n in 1 ..< 14 {
				hit, _, sf := ct_crouch_probe(who, m.hold, m.press, n, 1) // a High
				if own_active(m.row, i32(n) + 1) {continue} // a trade with the defender's own active frame is not a crouch test
				inside_crush := .High_Crush in row.flags && i32(n) + 1 >= row.crush_from && i32(n) + 1 <= row.crush_until
				crouch_start := sf < CROUCH_START_HURT_FRAMES
				want_whiff := crouch_start || inside_crush
				testing.expectf(t, hit != want_whiff, "%s P%d state_frame %d: a High %s (crouch start %v, crush %v)", row.name, who + 1, sf, hit ? "hit" : "whiffed", crouch_start, inside_crush)
			}
			// a Mid and a Low always connect with the crouched fighter (Mid band reaches the crouch cylinder)
			for probe in ([?]i32{9, 24}) {
				for n in 1 ..< 6 {
					hit, _, _ := ct_crouch_probe(who, m.hold, m.press, n, probe)
					testing.expectf(t, hit, "%s P%d frame %d: %s did not connect", row.name, who + 1, n, attack_row(probe).name)
				}
			}
		}
	}
}

// From a STAND the rule does not apply: the same move pressed on the frame the direction arrives has the standing cylinder.
@(test)
test_ctrl_q_a_move_started_from_a_stand_keeps_the_standing_cylinder :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for m in ([?]CT_Crouch_Move{CT_CROUCH_MOVES[0], CT_CROUCH_MOVES[3], CT_CROUCH_MOVES[5]}) {
			hit, _, sf := ct_crouch_probe(who, {}, m.press, 2, 1) // no held crouch: the press frame is the first frame of the direction
			testing.expectf(t, hit, "%s P%d from a stand: a High %s at frame %d", attack_row(m.row).name, who + 1, hit ? "hit" : "whiffed", sf)
		}
	}
}

// A string link restarts the move without a stance: its first frames have the standing cylinder again (d/b+2,2: the second punch is standing).
@(test)
test_ctrl_r_a_string_link_does_not_carry_the_crouch_start :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	for _ in 0 ..< 24 {
		step(&s, tt_in(0, {.Down, .Left}))
	}
	step(&s, tt_in(0, {.Down, .Left, .B2})) // d/b+2
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Attack)
	testing.expect(t, in_crouch_start_probe(&s.fighters[0]), "the first frame is a crouch start")
	for _ in 0 ..< 16 {
		step(&s, tt_in(0, {.Down, .Left}))
	}
	for _ in 0 ..< 12 { // the follow-up 2 inside the d/b+2,2 window
		step(&s, tt_in(0, {.B2}))
		if s.fighters[0].atk != 15 {break}
		step(&s, tt_in(0, {}))
	}
	testing.expect(t, s.fighters[0].state == .Attack && s.fighters[0].atk != 15, "the string link never started")
	testing.expect(t, !in_crouch_start_probe(&s.fighters[0]), "a string link carried the crouch start")
	testing.expect_value(t, s.fighters[0].resume, Resume{})
}

in_crouch_start_probe :: proc(f: ^Fighter) -> bool {
	return f.state == .Attack && f.state_frame < CROUCH_START_HURT_FRAMES && (f.resume.from == .Crouch || f.resume.from == .Crouch_Block || f.resume.from == .Crouch_Walk || f.resume.from == .Crouch_Dash)
}

// The stance memory is cleared with the move and costs nothing outside Attack.
@(test)
test_ctrl_s_the_stance_memory_is_cleared_with_the_move :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	for _ in 0 ..< 24 {
		step(&s, tt_in(0, {.Down}))
	}
	step(&s, tt_in(0, {.Down, .B1}))
	testing.expect_value(t, s.fighters[0].resume.from, Fighter_State.Crouch)
	for _ in 0 ..< 60 {
		step(&s, tt_in(0, {}))
	}
	testing.expect(t, s.fighters[0].state != .Attack)
	testing.expect_value(t, s.fighters[0].resume, Resume{})
}

// ---------------------------------------------------------------- 10. the reserved chord leaves no trace

CT_RESERVED := [?][2]Button{{.B1, .B3}, {.B2, .B4}, {.B1, .B4}, {.B2, .B3}}

// Both twins hold `hold` (P1 style) for 20 steps first (they reach `want_st`), then twin A taps the reserved pair `first` then `second`
// `gap` frames apart, twin B holds the same direction with no buttons. Returns every step's state of both.
ct_twin :: proc(who: int, hold: Input, first, second: Button, gap: int, steps: int) -> (a, b: [dynamic]Ct_Step) {
	sa, sb: Game_State
	init(&sa)
	init(&sb)
	for _ in 0 ..< 20 {
		step(&sa, tt_in(who, hold))
		step(&sb, tt_in(who, hold))
	}
	for n in 0 ..< steps {
		pa := hold
		if n == 0 {pa += {first}}
		if n == gap {pa += {second}}
		step(&sa, tt_in(who, pa))
		step(&sb, tt_in(who, hold))
		fa, fb := &sa.fighters[who], &sb.fighters[who]
		append(&a, Ct_Step{fa.state, fa.state_frame, fa.atk, fa.side_dir, fa.prejump_len, fa.pos, sa})
		append(&b, Ct_Step{fb.state, fb.state_frame, fb.atk, fb.side_dir, fb.prejump_len, fb.pos, sb})
	}
	return
}

CT_HOLDS := [?]Input{{}, {.Right}, {.Left}, {.Down}, {.Down, .Left}, {.Down, .Right}}

@(test)
test_ctrl_t_a_reserved_partner_cancels_the_started_single_as_if_the_press_never_happened :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for hold in CT_HOLDS {
			for pair in CT_RESERVED {
				for order in 0 ..< 2 {
					first, second := order == 0 ? pair[0] : pair[1], order == 0 ? pair[1] : pair[0]
					for gap in 1 ..= CHORD_WINDOW_FRAMES {
						a, b := ct_twin(who, hold, first, second, gap, 14)
						defer {delete(a); delete(b)}
						// the single is visible (Attack) on the steps before the partner...
						testing.expectf(t, a[0].st == .Attack, "hold %v %v>%v: the single did not start", hold, first, second)
						// ...and from the partner step on the fighter is exactly the twin that never pressed anything
						for n in gap ..< len(a) {
							x, y := &a[n], &b[n]
							same := x.st == y.st && x.sf == y.sf && x.atk == 0 && x.state.fighters[who].hold_age == y.state.fighters[who].hold_age && x.state.fighters[who].face == y.state.fighters[who].face
							testing.expectf(t, same, "P%d hold %v %v>%v gap %d step +%d: %v/%d (atk %d, hold_age %d) vs the untouched twin %v/%d (hold_age %d)", who + 1, hold, first, second, gap, n, x.st, x.sf, x.atk, x.state.fighters[who].hold_age, y.st, y.sf, y.state.fighters[who].hold_age)
							if !same {break}
							dx := abs(i64(x.pos.x) - i64(y.pos.x))
							dz := abs(i64(x.pos.z) - i64(y.pos.z))
							testing.expectf(t, dx <= 2 && dz <= 2, "P%d hold %v %v>%v gap %d step +%d: position off by %d / %d units after the cancel", who + 1, hold, first, second, gap, n, dx, dz)
						}
						f := &a[len(a) - 1].state.fighters[who]
						testing.expectf(t, f.out_kind == 0 && f.has_hit == 0 && f.atk == 0 && f.resume == Resume{}, "a trace of the cancelled single: out_kind %d has_hit %d atk %d", f.out_kind, f.has_hit, f.atk)
					}
				}
			}
		}
	}
}

// The flash is announced to the render side (attack_provisional) and only for the ticks a partner can still arrive.
@(test)
test_ctrl_u_the_flash_ticks_are_provisional :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	step(&s, tt_in(0, {.B3}))
	testing.expect(t, attack_provisional(&s.fighters[0]), "the press step of a single is provisional")
	step(&s, tt_in(0, {}))
	step(&s, tt_in(0, {}))
	testing.expect(t, attack_provisional(&s.fighters[0]), "frame 2 can still be cancelled")
	step(&s, tt_in(0, {}))
	testing.expect(t, !attack_provisional(&s.fighters[0]), "frame 3 can no longer be cancelled by a partner")
	// a chord and a string link are never provisional
	init(&s)
	step(&s, tt_in(0, {.B1, .B2}))
	testing.expect(t, !attack_provisional(&s.fighters[0]), "a chord is not provisional")
	testing.expect(t, !attack_provisional(&Fighter{}), "Neutral is not provisional")
}

// A partner 3 frames after the single is two presses, not a pair: the single stays (the input-spacing rule of Phase 4).
@(test)
test_ctrl_v_a_partner_three_frames_later_does_not_cancel :: proc(t: ^testing.T) {
	for pair in CT_RESERVED {
		s: Game_State
		init(&s)
		step(&s, tt_in(0, {pair[0]}))
		for _ in 0 ..< CHORD_WINDOW_FRAMES {
			step(&s, tt_in(0, {}))
		}
		step(&s, tt_in(0, {pair[1]}))
		testing.expectf(t, s.fighters[0].state == .Attack, "%v then %v 3 frames later: the single was cancelled (%v)", pair[0], pair[1], s.fighters[0].state)
	}
}

// The inputs the single spent are live again after the cancel: a buffered movement of the prior state survives. Guard (b from a stun) has
// buffered cancel rows from frame GUARD_CANCEL_FRAME; an f,f made in the Guard lockout fires there although a jab + 3 flashed in between.
@(test)
test_ctrl_w_the_buffered_inputs_survive_the_cancel :: proc(t: ^testing.T) {
	run :: proc(with_buttons: bool) -> (dash_at: int, st: Fighter_State) {
		s: Game_State
		init(&s)
		enter_state(&s.fighters[0], .Guard)
		pads := [?]Input{{.Right}, {}, {.Right}, {}, {}, {}, {}, {}, {}, {}, {}, {}}
		for i in 0 ..< len(pads) {
			p := pads[i]
			if with_buttons && i == 1 {p += {.B1}}
			if with_buttons && i == 2 {p += {.B3}}
			step(&s, tt_in(0, p))
			if s.fighters[0].state == .Dash_F && dash_at == 0 {dash_at = i + 1}
		}
		return dash_at, s.fighters[0].state
	}
	d0, _ := run(false)
	d1, _ := run(true)
	testing.expectf(t, d0 > 0, "the control run never dashed (%d)", d0)
	testing.expectf(t, d1 == d0, "buffered f,f fired at step %d with a cancelled single, %d without", d1, d0)
}
