package sim_tests

// CATEGORY: ROLL. Rolling on the ground (ADR 0012, docs/systems/grounded.md): while lying, ONE tap of f / b / u / d
// rolls once at once (Roll_F / Roll_B / Side_Roll_L / Side_Roll_R). A 2nd tap of the same direction inside the
// double-tap window while that roll runs queues exactly one more roll (2 in all, a 3rd tap adds nothing). Holding a
// key never chains: one roll, then the stand-up and the held key walks / guards. A roll that cannot move (pushbox,
// wall) drops the queued roll. Tech rolls and Quick_Back_Roll never chain. Happy / sad / poison / zero / chaos /
// sync tests all carry the `test_roll_` prefix so one command runs them: make test-cat CAT=roll
//
// Conventions as in the wake suite: fighter `idx` lies in a settled grounded state, inputs are written for P1
// and mirrored for P2 (wk_step), the opponent is idle. Step 0 = the first step after the setup.

import "core:fmt"
import "core:testing"

FUFA :: Fighter_State.FUFA
FUFT :: Fighter_State.FUFT

RL_STATES :: [4]Fighter_State{.Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R}
RL_FAR :: Fixed(FIXED_ONE * 6) // gap that leaves room for two rolls in every direction

rl_len :: proc(st: Fighter_State) -> int {
	return (st == .Side_Roll_L || st == .Side_Roll_R) ? SIDE_ROLL_FRAMES : ROLL_FRAMES
}

// P1-style key of each roll. Side_Roll_R is d+1 (plain d is Wake_Crouch, ADR 0012).
rl_key :: proc(st: Fighter_State) -> Input {
	#partial switch st {
	case .Roll_F:
		return FWD
	case .Roll_B:
		return BACK
	case .Side_Roll_L:
		return KU
	}
	return Input{.Down, .B1}
}

// Step a roll starts on when its key goes down on step 0: plain keys start 1 step after the press (the diagonal
// chord grace), d+1 starts on the press.
RL_S :: 1
rl_s :: proc(st: Fighter_State) -> int {
	return st == .Side_Roll_R ? 0 : RL_S
}

// One tap (1 step), then idle.
rl_tap :: proc(st: Fighter_State, idle := 160) -> (b: Segs) {
	sg(&b, rl_key(st))
	sg(&b, {}, idle)
	return
}

// Two taps `gap` steps apart (press to press), 1 step each, then idle.
rl_dtap :: proc(st: Fighter_State, gap: int, idle := 160) -> (b: Segs) {
	sg_dtap(&b, rl_key(st), gap, 1)
	sg(&b, {}, idle)
	return
}

// The key pressed on step 0 and held for `n` steps, then idle.
rl_hold :: proc(st: Fighter_State, n: int, idle := 160) -> (b: Segs) {
	sg(&b, rl_key(st), n)
	if idle > 0 {sg(&b, {}, idle)}
	return
}

Rl_Tr :: struct {
	st: [WK_TR_MAX]Fighter_State,
	sf: [WK_TR_MAX]i32,
	ks: [WK_TR_MAX]i32, // kd_stay after the step
	p:  [WK_TR_MAX]Vec2,
	n:  int,
}

rl_play :: proc(s: ^Game_State, idx: int, b: ^Segs, tr: ^Rl_Tr, limit := max(int)) {
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {
			if tr.n >= limit {return}
			wk_step(s, idx, g.inp)
			f := &s.fighters[idx]
			if tr.n < WK_TR_MAX {
				tr.st[tr.n], tr.sf[tr.n], tr.ks[tr.n], tr.p[tr.n] = f.state, f.state_frame, f.kd_stay, f.pos
				tr.n += 1
			}
		}
	}
}

// Number of rolls of `st` in the trace (a roll starts where state_frame is 0 inside `st`).
rl_rolls :: proc(tr: ^Rl_Tr, st: Fighter_State) -> (n: int) {
	for i in 0 ..< tr.n {
		if tr.st[i] == st && tr.sf[i] == 0 {n += 1}
	}
	return
}

rl_any_rolls :: proc(tr: ^Rl_Tr) -> (n: int) {
	for st in RL_STATES {
		n += rl_rolls(tr, st)
	}
	return
}

rl_expect_run :: proc(t: ^testing.T, tr: ^Rl_Tr, st: Fighter_State, lo, hi: int, what: string, loc := #caller_location) {
	for i in lo ..< hi {
		if i >= tr.n || tr.st[i] != st {
			got := i < tr.n ? tr.st[i] : Fighter_State(-1)
			testing.expectf(t, false, "%s: step %d is %v, want %v (steps %d..%d)", what, i, got, st, lo, hi - 1, loc = loc)
			return
		}
	}
}

rl_runs :: proc(tr: ^Rl_Tr) -> string {
	out := ""
	i := 0
	for i < tr.n {
		j := i
		for j < tr.n && tr.st[j] == tr.st[i] {j += 1}
		out = fmt.tprintf("%s %v@%d x%d", out, tr.st[i], i, j - i)
		i = j
	}
	return out
}

wk_first_rl :: proc(tr: ^Rl_Tr, st: Fighter_State) -> int {
	for i in 0 ..< tr.n {
		if tr.st[i] == st {return i}
	}
	return -1
}

// ---------------------------------------------------------------- HAPPY

// One tap of each direction, from every orientation, for both players: the roll starts on the press step, lasts its
// whole length, moves the documented way, then Wake_Stand (the rig rises from a crouch) and Neutral. Exactly one roll.
@(test)
test_roll_happy_one_tap_rolls_once_at_once :: proc(t: ^testing.T) {
	for o in WK_ORIENTS {
		for st in RL_STATES {
			for idx in 0 ..< 2 {
				s := wk_lie(idx, o, RL_FAR)
				p0 := s.fighters[idx].pos
				b := rl_tap(st)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := wk_label(idx, o, fmt.tprintf("tap -> %v", st))
				L := rl_len(st)
				S := rl_s(st)
				rl_expect_run(t, &tr, st, S, S + L, w)
				rl_expect_run(t, &tr, .Wake_Stand, S + L, S + L + WAKE_STAND_FRAMES, w)
				testing.expectf(t, tr.sf[S] == 0 && tr.ks[S] == 1, "%s: first frame sf %d kd_stay %d", w, tr.sf[S], tr.ks[S])
				testing.expectf(t, rl_any_rolls(&tr) == 1, "%s: %d rolls:%s", w, rl_any_rolls(&tr), rl_runs(&tr))
				testing.expect_value(t, tr.st[S + L + WAKE_STAND_FRAMES], Fighter_State.Neutral)
				d := vec2_sub(tr.p[S + L - 1], p0)
				#partial switch st {
				case .Roll_F, .Roll_B:
					toward_opp := idx == 0 ? d.x > 0 : d.x < 0
					testing.expectf(t, toward_opp == (st == .Roll_F), "%s: wrong radial direction", w)
					want := i64(ROLL_SPEED) * i64(L)
					testing.expectf(t, abs(i64(vec2_length(d)) - want) < 16, "%s: moved %d want %d", w, vec2_length(d), want)
				case:
					testing.expectf(t, (st == .Side_Roll_L) == (d.z > 0), "%s: wrong lateral direction (z %d)", w, d.z)
				}
				testing.expectf(t, check_invariants(&s, -1) == "", "%s: %s", w, check_invariants(&s, -1))
			}
		}
	}
}

// A double tap with the 2nd press 2 .. DOUBLE_TAP_WINDOW steps after the 1st (press to press) = exactly two rolls
// back to back: the 2nd restarts on the very step the 1st ends (no dead frame), kd_stay 1 then 2, then the stand-up.
// One step past the window the 2nd tap is just a tap: one roll.
@(test)
test_roll_happy_double_tap_rolls_twice_no_dead_frame :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			for gap in 2 ..= DOUBLE_TAP_WINDOW + 2 {
				s := wk_lie(idx, FUFA, RL_FAR)
				b := rl_dtap(st, gap)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := wk_label(idx, FUFA, fmt.tprintf("%v gap %d", st, gap))
				L := rl_len(st)
				S := rl_s(st)
				if gap <= DOUBLE_TAP_WINDOW {
					rl_expect_run(t, &tr, st, S, S + 2 * L, w)
					testing.expectf(t, rl_rolls(&tr, st) == 2, "%s: %d rolls:%s", w, rl_rolls(&tr, st), rl_runs(&tr))
					testing.expectf(t, tr.st[S + L] == st && tr.sf[S + L] == 0 && tr.ks[S + L - 1] == 1 && tr.ks[S + L] == 2, "%s: no clean restart:%s", w, rl_runs(&tr))
					rl_expect_run(t, &tr, .Wake_Stand, S + 2 * L, S + 2 * L + WAKE_STAND_FRAMES, w)
				} else {
					rl_expect_run(t, &tr, st, S, S + L, w)
					testing.expectf(t, rl_any_rolls(&tr) == 1, "%s: a late 2nd tap rolled again:%s", w, rl_runs(&tr))
				}
			}
		}
	}
}

// A 3rd tap (also a 4th) adds nothing: two rolls in all.
@(test)
test_roll_happy_triple_tap_is_still_two_rolls :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, RL_FAR)
			k := rl_key(st)
			b: Segs
			sg(&b, k)
			sg(&b, {}, 2)
			sg(&b, k)
			sg(&b, {}, 2)
			sg(&b, k)
			sg(&b, {}, 2)
			sg(&b, k)
			sg(&b, {}, 160)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			testing.expectf(t, rl_rolls(&tr, st) == 2 && rl_any_rolls(&tr) == 2, "P%d %v: %d rolls:%s", idx + 1, st, rl_any_rolls(&tr), rl_runs(&tr))
			// a 3rd tap inside the SECOND roll while it runs: still nothing
			s2 := wk_lie(idx, FUFA, RL_FAR)
			b2: Segs
			sg_dtap(&b2, k, 3, 1)
			sg(&b2, {}, rl_len(st) + 2)
			sg(&b2, k)
			sg(&b2, {}, 160)
			tr2: Rl_Tr
			rl_play(&s2, idx, &b2, &tr2)
			testing.expectf(t, rl_rolls(&tr2, st) == 2, "P%d %v tap inside roll 2: %d rolls:%s", idx + 1, st, rl_rolls(&tr2, st), rl_runs(&tr2))
		}
	}
}

// Holding a direction never chains: ONE roll, the stand-up, then the held key does what it does on the ground
// (f walks forward, b guards, d crouches, u jumps from the rise). A key already down when the body settles
// (the first step here) starts that ONE roll.
@(test)
test_roll_happy_hold_is_one_roll_then_the_held_key_acts :: proc(t: ^testing.T) {
	want := [4]Fighter_State{.Walk_F, .Guard, .Pre_Jump, .Crouch}
	for st, k in RL_STATES {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, RL_FAR)
			b := rl_hold(st, 300, 0)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			w := wk_label(idx, FUFA, fmt.tprintf("%v held", st))
			testing.expectf(t, rl_any_rolls(&tr) == 1 && rl_rolls(&tr, st) == 1, "%s: %d rolls:%s", w, rl_any_rolls(&tr), rl_runs(&tr))
			after := rl_s(st) + rl_len(st) + WAKE_STAND_FRAMES
			rl_expect_run(t, &tr, .Wake_Stand, rl_s(st) + rl_len(st), after, w)
			seen := false
			for i in after ..< tr.n {
				if tr.st[i] == want[k] {seen = true}
			}
			testing.expectf(t, seen, "%s: never reached %v after the rise:%s", w, want[k], rl_runs(&tr))
		}
	}
}

// b tapped, released, then b pressed again and HELD for TAP_MAX_FRAMES + 1 steps while Roll_B runs: the roll is
// cancelled into Wake_Backdash. Held for only TAP_MAX_FRAMES steps (a tap) it is the second Roll_B instead.
@(test)
test_roll_happy_b_b_held_second_press_is_wake_backdash :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for gap in 2 ..= DOUBLE_TAP_WINDOW {
			for held in 1 ..= TAP_MAX_FRAMES + 3 {
				s := wk_lie(idx, FUFA, RL_FAR)
				b: Segs
				sg_dtap(&b, BACK, gap, held)
				sg(&b, {}, 160)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := fmt.tprintf("P%d gap %d held %d", idx + 1, gap, held)
				if held > TAP_MAX_FRAMES {
					at := gap + TAP_MAX_FRAMES
					rl_expect_run(t, &tr, .Roll_B, RL_S, at, w)
					testing.expectf(t, tr.st[at] == .Wake_Backdash && tr.sf[at] == 0, "%s: no Wake_Backdash on step %d:%s", w, at, rl_runs(&tr))
					testing.expectf(t, rl_rolls(&tr, .Roll_B) == 1, "%s: %d rolls:%s", w, rl_rolls(&tr, .Roll_B), rl_runs(&tr))
				} else {
					testing.expectf(t, wk_first_rl(&tr, .Wake_Backdash) < 0, "%s: backdash from a tap:%s", w, rl_runs(&tr))
					testing.expectf(t, rl_rolls(&tr, .Roll_B) == 2, "%s: %d rolls:%s", w, rl_rolls(&tr, .Roll_B), rl_runs(&tr))
				}
			}
		}
	}
}

// Rolls stop at the 0.90 m pushbox. 2.2 m: roll 1 closes 1.1 m, the queued roll only the 0.2 m left. Touching:
// the first roll is not refused but the queued one is dropped.
@(test)
test_roll_happy_roll_forward_stops_at_the_pushbox :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, FUFA, FIXED_ONE * 22 / 10)
		b := rl_dtap(.Roll_F, 3)
		tr: Rl_Tr
		rl_play(&s, idx, &b, &tr, 2 * ROLL_FRAMES + 3 + RL_S)
		w := fmt.tprintf("P%d Roll_F 2.2 m", idx + 1)
		testing.expectf(t, rl_rolls(&tr, .Roll_F) == 2, "%s: %d rolls:%s", w, rl_rolls(&tr, .Roll_F), rl_runs(&tr))
		testing.expectf(t, dist(&s) >= Fixed(PUSHBOX_MIN_DIST) - 64, "%s: pushbox overlap, dist %d", w, dist(&s))
		testing.expectf(t, dist(&s) <= Fixed(PUSHBOX_MIN_DIST) + 400, "%s: stopped short, dist %d", w, dist(&s))
		testing.expect_value(t, s.fighters[1 - idx].pos, wk_lie(idx, FUFA, FIXED_ONE * 22 / 10).fighters[1 - idx].pos) // never shoved
		s2 := wk_lie(idx, FUFA, PUSHBOX_MIN_DIST)
		b2 := rl_dtap(.Roll_F, 3)
		tr2: Rl_Tr
		rl_play(&s2, idx, &b2, &tr2)
		testing.expectf(t, rl_rolls(&tr2, .Roll_F) == 1, "%s touching: %d rolls:%s", w, rl_rolls(&tr2, .Roll_F), rl_runs(&tr2))
		testing.expectf(t, dist(&s2) >= Fixed(PUSHBOX_MIN_DIST) - 64, "%s touching: dist %d", w, dist(&s2))
	}
}

// Rolling back into the wall: 0.4 m of room = 1 roll (the queued one is dropped), 3 m = 2 rolls. Never leaves the arena.
@(test)
test_roll_happy_roll_back_stops_at_the_wall :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for start in ([?]Fixed{FIXED_ONE * 76 / 10, FIXED_ONE * 5}) {
			s := wk_lie(idx, FUFA, FIXED_ONE * 2)
			sign := idx == 0 ? Fixed(-1) : 1
			s.fighters[idx].pos = {sign * start, 0}
			s.fighters[1 - idx].pos = {sign * (start - FIXED_ONE * 2), 0}
			update_facing(&s)
			b := rl_dtap(.Roll_B, 3)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			w := fmt.tprintf("P%d Roll_B from %d", idx + 1, start)
			testing.expectf(t, vec2_length(s.fighters[idx].pos) <= ARENA_RADIUS, "%s: left the arena", w)
			want := start > FIXED_ONE * 7 ? 1 : 2
			testing.expectf(t, rl_rolls(&tr, .Roll_B) == want, "%s: %d rolls (want %d):%s", w, rl_rolls(&tr, .Roll_B), want, rl_runs(&tr))
		}
	}
}

// Side rolls orbit the opponent; at the wall the arena clamp bounds them.
@(test)
test_roll_happy_side_roll_double_tap_stays_in_the_arena :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Side_Roll_L, .Side_Roll_R}) {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, FIXED_ONE * 2)
			sign := idx == 0 ? Fixed(-1) : 1
			s.fighters[idx].pos = {sign * (ARENA_RADIUS - FIXED_ONE / 20), 0}
			s.fighters[1 - idx].pos = {sign * (ARENA_RADIUS - FIXED_ONE * 21 / 10), 0}
			update_facing(&s)
			b := rl_dtap(st, 3)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			for i in 0 ..< tr.n {
				testing.expectf(t, vec2_length(tr.p[i]) <= ARENA_RADIUS + 64, "P%d %v: outside the arena at step %d", idx + 1, st, i)
			}
			testing.expect(t, rl_rolls(&tr, st) >= 1 && rl_rolls(&tr, st) <= ROLL_CHAIN_MAX)
		}
	}
}

// A hit in the middle of the second roll leaves the chain and wipes its data.
@(test)
test_roll_happy_a_hit_interrupts_the_second_roll :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, RL_FAR)
			b := rl_dtap(st, 3)
			n := rl_s(st) + rl_len(st) + 6
			i := 0
			for g in b.a[:b.n] {
				for _ in 0 ..< g.n {
					if i == n {break}
					wk_step(&s, idx, g.inp)
					i += 1
				}
			}
			f := &s.fighters[idx]
			testing.expect_value(t, f.state, st)
			testing.expect_value(t, f.kd_stay, i32(2))
			o := &s.fighters[1 - idx]
			dir := vec2_normalize(vec2_sub(o.pos, f.pos))
			o.pos = vec2_add(f.pos, vec2_scale(dir, FIXED_ONE * 95 / 100))
			o.face = vec2_neg(dir)
			inject_attack(o, ROW_LOW)
			step(&s, {})
			w := wk_label(idx, FUFA, fmt.tprintf("%v (roll 2) hit by a Low", st))
			testing.expectf(t, f.state == .Hit_Stun, "%s: state %v", w, f.state)
			testing.expect_value(t, f.kd_stay, i32(0))
			testing.expect_value(t, f.kd_orient, i32(0))
		}
	}
}

// u and d are plain rolls now (no 8 f pending on the ground): u,u / d,d are two side rolls of the same side.
@(test)
test_roll_happy_u_and_d_roll_at_once_without_the_pending_wait :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Side_Roll_L, .Side_Roll_R}) {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFT, RL_FAR)
			b := rl_dtap(st, 2)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			testing.expectf(t, tr.st[rl_s(st)] == st && tr.sf[rl_s(st)] == 0, "P%d %v: no roll on the expected step:%s", idx + 1, st, rl_runs(&tr))
			testing.expectf(t, rl_rolls(&tr, st) == 2 && rl_any_rolls(&tr) == 2, "P%d %v: %d rolls:%s", idx + 1, st, rl_any_rolls(&tr), rl_runs(&tr))
		}
	}
}

// ---------------------------------------------------------------- SAD

// A 2nd tap of ANOTHER direction never queues a roll (f then b, u then d, f then u ...).
@(test)
test_roll_sad_other_direction_second_tap_queues_nothing :: proc(t: ^testing.T) {
	for a in RL_STATES {
		for c in RL_STATES {
			if a == c {continue}
			for idx in 0 ..< 2 {
				s := wk_lie(idx, FUFA, RL_FAR)
				b: Segs
				sg(&b, rl_key(a))
				sg(&b, {}, 2)
				sg(&b, rl_key(c))
				sg(&b, {}, 160)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				testing.expectf(t, rl_rolls(&tr, a) == 1 && rl_rolls(&tr, c) == 0, "P%d %v then %v: %d / %d rolls:%s", idx + 1, a, c, rl_rolls(&tr, a), rl_rolls(&tr, c), rl_runs(&tr))
			}
		}
	}
}

// A slow 2nd tap (outside the window) is a plain tap: one roll. A tap after the first roll ended is the stand-up
// lockout (Wake_Stand): no new roll.
@(test)
test_roll_sad_slow_second_tap_is_not_queued :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			for gap in ([?]int{DOUBLE_TAP_WINDOW + 1, 15, rl_len(st) - 1}) {
				s := wk_lie(idx, FUFA, RL_FAR)
				b := rl_dtap(st, gap)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				testing.expectf(t, rl_any_rolls(&tr) == 1, "P%d %v gap %d: %d rolls:%s", idx + 1, st, gap, rl_any_rolls(&tr), rl_runs(&tr))
			}
			s2 := wk_lie(idx, FUFA, RL_FAR)
			b2 := rl_dtap(st, rl_len(st) + 3)
			tr2: Rl_Tr
			rl_play(&s2, idx, &b2, &tr2)
			testing.expectf(t, rl_any_rolls(&tr2) == 1, "P%d %v tap in Wake_Stand: %d rolls:%s", idx + 1, st, rl_any_rolls(&tr2), rl_runs(&tr2))
		}
	}
}

// No key, no roll: the fighter lies for kd_stay frames and rises on its own (Wake_Stand), no roll at all.
@(test)
test_roll_sad_no_input_never_rolls_and_auto_rises :: proc(t: ^testing.T) {
	for o in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, o, RL_FAR, 60)
			b: Segs
			sg(&b, {}, 200)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			testing.expectf(t, rl_any_rolls(&tr) == 0, "P%d %v: rolled with no input:%s", idx + 1, o, rl_runs(&tr))
			testing.expectf(t, tr.st[58] == o && tr.st[60] == .Wake_Stand, "P%d %v: auto-rise at kd_stay:%s", idx + 1, o, rl_runs(&tr))
		}
	}
}

// Tech rolls and Quick_Back_Roll never chain, whatever is tapped or held during them.
@(test)
test_roll_sad_tech_rolls_and_quick_back_roll_do_not_chain :: proc(t: ^testing.T) {
	for kind in 0 ..< 3 {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, RL_FAR)
			f := &s.fighters[idx]
			enter_state(f, .Kd_Bounce)
			f.kd_orient = i32(FUFA)
			f.kd_stay = KD_STAY_DEBUG_FRAMES
			first: Input
			switch kind {
			case 0:
				first = {.B1}
			case 1:
				first = {.B3}
			case:
				first = BACK
			}
			b: Segs
			sg(&b, first)
			for _ in 0 ..< 6 {
				sg(&b, FWD)
				sg(&b, {})
			}
			sg(&b, FWD, 20)
			sg(&b, {}, 100)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			// the tech roll itself is not a Roll_*; only the f taps made once it ended may roll (after the lockout)
			testing.expectf(t, rl_rolls(&tr, .Roll_B) == 0 && rl_rolls(&tr, .Side_Roll_L) == 0 && rl_rolls(&tr, .Side_Roll_R) == 0, "P%d tech kind %d: chained a roll:%s", idx + 1, kind, rl_runs(&tr))
		}
	}
}

// A kick chord pressed with the direction kicks (the roll rules wait for the chord grace), it does not roll.
@(test)
test_roll_sad_kicks_win_over_the_direction_in_the_same_chord :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, FUFA, RL_FAR)
		b: Segs
		sg(&b, Input{.Right, .B3, .B4}) // f + 3 + 4 together: Spring_Kick, not a roll
		sg(&b, {}, 80)
		tr: Rl_Tr
		rl_play(&s, idx, &b, &tr)
		testing.expectf(t, wk_first_rl(&tr, .Spring_Kick) >= 0 && rl_any_rolls(&tr) == 0, "P%d: chord rolled:%s", idx + 1, rl_runs(&tr))
		s2 := wk_lie(idx, FUFA, RL_FAR)
		b2: Segs
		sg(&b2, Input{.Down, .B3})
		sg(&b2, {}, 80)
		tr2: Rl_Tr
		rl_play(&s2, idx, &b2, &tr2)
		testing.expectf(t, wk_first_rl(&tr2, .Toe_Kick) >= 0 && rl_any_rolls(&tr2) == 0, "P%d: d+3 rolled:%s", idx + 1, rl_runs(&tr2))
	}
}

// ---------------------------------------------------------------- POISON (hostile fields)

// The roll ordinal is clamped into 1 .. ROLL_CHAIN_MAX in every roll state, whatever a snapshot says.
@(test)
test_roll_poison_hostile_kd_stay_is_clamped :: proc(t: ^testing.T) {
	bad := [?]i32{min(i32), -100000, -1, 0, ROLL_CHAIN_MAX + 1, 99, KD_STAY_DEBUG_FRAMES, 100000, max(i32)}
	for st in RL_STATES {
		for v in bad {
			for idx in 0 ..< 2 {
				s := wk_lie(idx, FUFA, RL_FAR)
				f := &s.fighters[idx]
				enter_state(f, st)
				f.kd_orient = i32(FUFA)
				f.kd_stay = v
				wk_step(&s, idx, rl_key(st))
				testing.expectf(t, f.kd_stay >= 1 && f.kd_stay <= ROLL_CHAIN_MAX, "P%d %v kd_stay %d -> %d", idx + 1, st, v, f.kd_stay)
				testing.expectf(t, check_invariants(&s, -1) == "", "P%d %v kd_stay %d: %s", idx + 1, st, v, check_invariants(&s, -1))
			}
		}
	}
}

// A claimed last roll (ordinal == ROLL_CHAIN_MAX) never chains even with a queued tap (hold_age) forged.
@(test)
test_roll_poison_a_claimed_last_roll_never_chains :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			for claim in ([?]i32{ROLL_CHAIN_MAX, ROLL_CHAIN_MAX + 7, max(i32)}) {
				for age in ([?]i32{0, 1, 5, 32, max(i32), -3}) {
					s := wk_lie(idx, FUFA, RL_FAR)
					f := &s.fighters[idx]
					enter_state(f, st)
					f.kd_orient = i32(FUFA)
					f.kd_stay = claim
					f.hold_age = age
					f.state_frame = i32(rl_len(st)) - 1
					wk_step(&s, idx, {})
					testing.expectf(t, f.state == .Wake_Stand, "P%d %v claiming roll %d age %d chained (now %v)", idx + 1, st, claim, age, f.state)
				}
			}
		}
	}
}

// A forged queued tap on the FIRST roll adds at most one roll (never an endless chain).
@(test)
test_roll_poison_a_forged_queue_adds_at_most_one_roll :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for age in ([?]i32{1, 7, 32, max(i32)}) {
			s := wk_lie(0, FUFA, RL_FAR)
			f := &s.fighters[0]
			enter_state(f, st)
			f.kd_orient = i32(FUFA)
			f.kd_stay = 1
			f.hold_age = age
			b: Segs
			sg(&b, {}, 400)
			tr: Rl_Tr
			rl_play(&s, 0, &b, &tr)
			testing.expectf(t, rl_rolls(&tr, st) <= ROLL_CHAIN_MAX, "%v hold_age %d: %d rolls", st, age, rl_rolls(&tr, st))
			testing.expectf(t, check_invariants(&s, -1) == "", "%v: %s", st, check_invariants(&s, -1))
		}
	}
}

// A stray hold_age on a lying fighter with no input starts nothing.
@(test)
test_roll_poison_a_stray_hold_age_on_the_ground_starts_nothing :: proc(t: ^testing.T) {
	for o in WK_ORIENTS {
		for age in ([?]i32{-5, 1, 2, 7, 32, max(i32), min(i32)}) {
			for idx in 0 ..< 2 {
				s := wk_lie(idx, o, RL_FAR)
				s.fighters[idx].hold_age = age
				b: Segs
				sg(&b, {}, 40)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				testing.expectf(t, rl_any_rolls(&tr) == 0 && tr.st[39] == o, "P%d %v hold_age %d started a move:%s", idx + 1, o, age, rl_runs(&tr))
			}
		}
	}
}

// Hostile positions / corrupted history during a double-tap roll never panic and keep the invariants.
@(test)
test_roll_poison_hostile_positions_and_history_during_a_chain :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for k in 0 ..< 6 {
			s := wk_lie(1, FUFA, RL_FAR)
			b := rl_dtap(st, 3)
			n := 0
			for g in b.a[:b.n] {
				for _ in 0 ..< g.n {
					if n == 8 {
						f := &s.fighters[1]
						switch k {
						case 0:
							f.pos = {max(Fixed), max(Fixed)}
						case 1:
							f.pos = {min(Fixed), 0}
						case 2:
							f.prev_input = max(u32)
						case 3:
							for j in 0 ..< HIST_LEN {
								f.input_hist[j] = 0xFFFF
							}
						case 4:
							f.cancel_mark = max(i32)
						case:
							s.fighters[0].pos = f.pos
						}
					}
					wk_step(&s, 1, g.inp)
					n += 1
					if msg := check_invariants(&s, n); msg != "" {
						testing.expectf(t, false, "%v poison %d step %d: %s", st, k, n, msg)
						return
					}
				}
			}
		}
	}
}

// ---------------------------------------------------------------- ZERO / absence

// Zero-valued fighters in each roll state (everything but the state is 0, including kd_stay): sanitized, no crash.
@(test)
test_roll_zero_value_fighter_in_each_roll_state :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			s: Game_State
			s.fighters[idx].state = st
			for _ in 0 ..< 80 {
				wk_step(&s, idx, rl_key(st))
			}
			testing.expectf(t, check_invariants(&s, -1) == "", "%v: %s", st, check_invariants(&s, -1))
		}
	}
}

// Stacked fighters: nobody has room to roll toward the other, the queued roll is dropped.
@(test)
test_roll_zero_stacked_fighters_do_not_queue_a_roll :: proc(t: ^testing.T) {
	s := wk_lie(0, FUFA, 0)
	b := rl_dtap(.Roll_F, 3)
	tr: Rl_Tr
	rl_play(&s, 0, &b, &tr)
	testing.expectf(t, rl_rolls(&tr, .Roll_F) <= 1, "stacked: %d rolls", rl_rolls(&tr, .Roll_F))
	testing.expect(t, check_invariants(&s, -1) == "")
}

// ---------------------------------------------------------------- SYNC / ROLLBACK

// Restore a snapshot anywhere in a double-tap roll (before it, at each boundary, mid-roll) and replay: same hash.
@(test)
test_roll_sync_rollback_mid_chain_replays_identically :: proc(t: ^testing.T) {
	for st in RL_STATES {
		for idx in 0 ..< 2 {
			b := rl_dtap(st, 4, 120)
			inputs: [200]Input
			n := 0
			for g in b.a[:b.n] {
				for _ in 0 ..< g.n {
					if n < len(inputs) {
						inputs[n] = g.inp
						n += 1
					}
				}
			}
			run_all :: proc(s: ^Game_State, idx: int, inputs: []Input, from: int) {
				for i in from ..< len(inputs) {
					wk_step(s, idx, inputs[i])
				}
			}
			s := wk_lie(idx, FUFA, RL_FAR)
			snaps := make([]Game_State, len(inputs) + 1, context.temp_allocator)
			snaps[0] = s
			for i in 0 ..< len(inputs) {
				wk_step(&s, idx, inputs[i])
				snaps[i + 1] = s
			}
			final := state_hash(&s)
			for at in 0 ..< len(inputs) {
				w := snaps[at]
				run_all(&w, idx, inputs[:], at)
				if state_hash(&w) != final {
					testing.expectf(t, false, "P%d %v: restore at step %d diverged", idx + 1, st, at)
					return
				}
			}
		}
	}
}

// Two independent runs are byte-identical and P1 / P2 mirror each other.
@(test)
test_roll_sync_two_runs_and_mirror_are_identical :: proc(t: ^testing.T) {
	for st in RL_STATES {
		a := wk_lie(0, FUFA, RL_FAR)
		b := wk_lie(0, FUFA, RL_FAR)
		c := wk_lie(1, FUFA, RL_FAR)
		sc := rl_dtap(st, 5)
		t1, t2, t3: Rl_Tr
		rl_play(&a, 0, &sc, &t1)
		rl_play(&b, 0, &sc, &t2)
		rl_play(&c, 1, &sc, &t3)
		testing.expect_value(t, state_hash(&a), state_hash(&b))
		for i in 0 ..< t1.n {
			testing.expectf(t, t1.st[i] == t3.st[i] && t1.sf[i] == t3.sf[i] && t1.ks[i] == t3.ks[i], "%v step %d: P1 %v/%d/%d vs P2 %v/%d/%d", st, i, t1.st[i], t1.sf[i], t1.ks[i], t3.st[i], t3.sf[i], t3.ks[i])
			testing.expect_value(t, t1.p[i].x, fixed_neg(t3.p[i].x))
			testing.expect_value(t, t1.p[i].z, t3.p[i].z) // L = background (+z) for both players
		}
	}
}

// ---------------------------------------------------------------- CHAOS

// Taps, double taps and holds of every direction on a lying fighter, plus kicks and forced knockdowns.
rl_fuzz_inputs :: proc(w: ^Wk_Fuzz, r: ^Rng) -> (in2: [2]Input) {
	for k in 0 ..< 2 {
		if w.i[k] >= w.n[k] {
			w.i[k], w.n[k] = 0, 0
			back: Input = k == 0 ? Input{.Left} : Input{.Right}
			fwd: Input = k == 0 ? Input{.Right} : Input{.Left}
			dirs := [6]Input{fwd, back, {.Up}, {.Down}, fwd + {.Up}, fwd + {.Down}}
			d := dirs[su_below(r, 6)]
			switch su_below(r, 12) {
			case 0 ..< 3: // single tap
				wk_fz_push(w, k, d)
				wk_fz_push(w, k, {}, 1 + su_below(r, 8))
			case 3 ..< 6: // double tap
				wk_fz_push(w, k, d)
				wk_fz_push(w, k, {}, 1 + su_below(r, 5))
				wk_fz_push(w, k, d, 1 + su_below(r, 9))
			case 6 ..< 8: // hold
				wk_fz_push(w, k, d, 10 + su_below(r, 40))
			case 8:
				wk_fz_push(w, k, {.B1})
			case 9:
				wk_fz_push(w, k, {.Down, .B3})
			case:
				wk_fz_push(w, k, {}, 1 + su_below(r, 6))
			}
		}
		in2[k] = w.q[k][w.i[k]]
		w.i[k] += 1
	}
	return
}

@(test)
test_roll_chaos_invariants_and_double_rolls_happen :: proc(t: ^testing.T) {
	os := WK_ORIENTS
	chained, longest := 0, 0
	for sd in 0 ..< chaos_seeds() {
		seed := u64(15000 + sd)
		r := rng_seed(seed)
		fz: Wk_Fuzz
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 150 == 20 {force_knockdown(&s, su_below(&r, 2), os[su_below(&r, 4)])}
			step(&s, rl_fuzz_inputs(&fz, &r))
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if is_roll_state(f.state) && f.state_frame == 0 && f.kd_stay >= 2 {chained += 1}
				if is_roll_state(f.state) {longest = max(longest, int(f.kd_stay))}
			}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	testing.expect(t, chained > 0, "no double-tap roll ever happened in the whole fuzz")
	testing.expect(t, longest <= ROLL_CHAIN_MAX)
}

// Mirrored inputs give mirrored fights with double-tap rolls in the stream.
@(test)
test_roll_chaos_mirror_symmetry :: proc(t: ^testing.T) {
	os := WK_ORIENTS
	for sd in 0 ..< chaos_seeds() {
		seed := u64(15500 + sd)
		r := rng_seed(seed)
		fz: Wk_Fuzz
		a, b: Game_State
		init(&a)
		init(&b)
		for i in 0 ..< CHAOS_SEG {
			if i % 150 == 20 {
				idx, o := su_below(&r, 2), os[su_below(&r, 4)]
				force_knockdown(&a, idx, o)
				force_knockdown(&b, 1 - idx, o)
			}
			in2 := rl_fuzz_inputs(&fz, &r)
			step(&a, in2)
			step(&b, {mirror(in2[1]), mirror(in2[0])})
			for k in 0 ..< 2 {
				fa, fb := &a.fighters[k], &b.fighters[1 - k]
				same := fa.state == fb.state && fa.state_frame == fb.state_frame && fa.kd_stay == fb.kd_stay
				if !same || fa.pos.x != fixed_neg(fb.pos.x) {
					su_fail(t, "mirror broke", seed, i, &a)
					return
				}
			}
		}
	}
}

// ---------------------------------------------------------------- DIAGONAL ROLLS (u/f, d/f) and the Down rule

RL_DIAGS :: [2]Fighter_State{.Roll_FL, .Roll_FR}

// P1-style chord of a diagonal: u/f = Roll_FL (forward + background, +z), d/f = Roll_FR (forward + foreground, -z).
rl_diag_key :: proc(st: Fighter_State) -> Input {
	return st == .Roll_FL ? Input{.Up, .Right} : Input{.Down, .Right}
}

rl_diag_rolls :: proc(tr: ^Rl_Tr) -> int {
	return rl_rolls(tr, .Roll_FL) + rl_rolls(tr, .Roll_FR)
}

// u/f or d/f pressed together: the diagonal starts on the press step, runs ROLL_FRAMES, travels the radial part
// toward the opponent plus the lateral part to +z / -z (each ROLL_DIAG_SPEED per frame, total = Roll_F's length),
// then Wake_Stand. Every orientation, both players.
@(test)
test_roll_happy_diagonal_travels_forward_and_sideways :: proc(t: ^testing.T) {
	for o in WK_ORIENTS {
		for st in RL_DIAGS {
			for idx in 0 ..< 2 {
				s := wk_lie(idx, o, RL_FAR)
				p0 := s.fighters[idx].pos
				b: Segs
				sg(&b, rl_diag_key(st))
				sg(&b, {}, 120)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := wk_label(idx, o, fmt.tprintf("%v", st))
				rl_expect_run(t, &tr, st, 0, ROLL_FRAMES, w)
				rl_expect_run(t, &tr, .Wake_Stand, ROLL_FRAMES, ROLL_FRAMES + WAKE_STAND_FRAMES, w)
				testing.expectf(t, rl_any_rolls(&tr) == 0 && rl_diag_rolls(&tr) == 1, "%s: %d diagonal rolls:%s", w, rl_diag_rolls(&tr), rl_runs(&tr))
				d := vec2_sub(tr.p[ROLL_FRAMES - 1], p0)
				radial := idx == 0 ? d.x : fixed_neg(d.x) // toward the opponent is +x for P1, -x for P2
				want := i64(ROLL_DIAG_SPEED) * ROLL_FRAMES // (the lateral part turns the radial axis a little: 10% slack)
				testing.expectf(t, abs(i64(radial) - want) < want / 10, "%s: radial %d want %d", w, radial, want)
				testing.expectf(t, abs(abs(i64(d.z)) - want) < want / 10 && ((st == .Roll_FL) == (d.z > 0)), "%s: lateral %d want %s%d", w, d.z, st == .Roll_FL ? "+" : "-", want)
				total := i64(vec2_length(d))
				testing.expectf(t, abs(total - i64(ROLL_SPEED) * ROLL_FRAMES) < 96, "%s: total %d vs %d", w, total, i64(ROLL_SPEED) * ROLL_FRAMES)
				testing.expectf(t, check_invariants(&s, -1) == "", "%s: %s", w, check_invariants(&s, -1))
			}
		}
	}
}

// Chord timing (deterministic): the two keys within 1 step of each other (either order) = the diagonal; 2 or more
// steps apart = the first key's plain roll starts and the second key does nothing.
@(test)
test_roll_happy_diagonal_chord_grace_is_one_step :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		side: Input = st == .Roll_FL ? Input{.Up} : Input{.Down}
		plain: Fighter_State = st == .Roll_FL ? .Side_Roll_L : .Wake_Crouch
		for idx in 0 ..< 2 {
			for gap in 0 ..= 3 {
				for fwd_first in 0 ..< 2 {
					s := wk_lie(idx, FUFA, RL_FAR)
					b: Segs
					first, second: Input = fwd_first == 1 ? Input{.Right} : side, fwd_first == 1 ? side : Input{.Right}
					if gap == 0 {
						sg(&b, first + second)
					} else {
						sg(&b, first)
						sg(&b, {}, gap - 1)
						sg(&b, second)
					}
					sg(&b, {}, 120)
					tr: Rl_Tr
					rl_play(&s, idx, &b, &tr)
					w := fmt.tprintf("P%d %v gap %d f first %d", idx + 1, st, gap, fwd_first)
					if gap <= 1 {
						testing.expectf(t, rl_rolls(&tr, st) == 1, "%s: no diagonal:%s", w, rl_runs(&tr))
					} else {
						testing.expectf(t, rl_diag_rolls(&tr) == 0, "%s: diagonal from keys %d steps apart:%s", w, gap, rl_runs(&tr))
						first_state: Fighter_State = fwd_first == 1 ? .Roll_F : plain
						testing.expectf(t, wk_first_rl(&tr, first_state) >= 0, "%s: the first key did not act (%v):%s", w, first_state, rl_runs(&tr))
					}
				}
			}
		}
	}
}

// Down is the low shield: plain d and d/b rise into a crouch (Wake_Crouch -> Crouch / Crouch_Block while held), never a roll.
// u/b is Side_Roll_L (u wins), diagonal back is not a roll input.
@(test)
test_roll_happy_down_is_a_crouch_rise_and_up_back_is_a_side_roll :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for o in WK_ORIENTS {
			for c in 0 ..< 3 {
				keys := [3]Input{KD, DB, Input{.Up, .Left}}
				s := wk_lie(idx, o, RL_FAR)
				b: Segs
				sg(&b, keys[c], 60)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := wk_label(idx, o, fmt.tprintf("key %d", c))
				if c < 2 {
					testing.expectf(t, rl_any_rolls(&tr) == 0 && rl_diag_rolls(&tr) == 0, "%s: rolled:%s", w, rl_runs(&tr))
					rl_expect_run(t, &tr, .Wake_Crouch, 1, 1 + WAKE_CROUCH_FRAMES, w)
					want: Fighter_State = c == 0 ? .Crouch : .Crouch_Block
					testing.expectf(t, tr.st[1 + WAKE_CROUCH_FRAMES] == want, "%s: after the rise %v want %v", w, tr.st[1 + WAKE_CROUCH_FRAMES], want)
				} else {
					testing.expectf(t, rl_rolls(&tr, .Side_Roll_L) == 1 && rl_rolls(&tr, .Roll_B) == 0 && rl_diag_rolls(&tr) == 0, "%s: u/b:%s", w, rl_runs(&tr))
				}
			}
		}
	}
}

// Double tap of the SAME diagonal = two diagonal rolls back to back; a plain f / u tap in between does not.
@(test)
test_roll_happy_diagonal_double_tap_rolls_twice :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		for idx in 0 ..< 2 {
			for gap in 2 ..= DOUBLE_TAP_WINDOW + 1 {
				s := wk_lie(idx, FUFA, RL_FAR)
				b: Segs
				sg_dtap(&b, rl_diag_key(st), gap, 1)
				sg(&b, {}, 160)
				tr: Rl_Tr
				rl_play(&s, idx, &b, &tr)
				w := fmt.tprintf("P%d %v gap %d", idx + 1, st, gap)
				if gap <= DOUBLE_TAP_WINDOW {
					rl_expect_run(t, &tr, st, 0, 2 * ROLL_FRAMES, w)
					testing.expectf(t, rl_rolls(&tr, st) == 2 && tr.ks[ROLL_FRAMES] == 2 && tr.sf[ROLL_FRAMES] == 0, "%s: %d rolls:%s", w, rl_rolls(&tr, st), rl_runs(&tr))
				} else {
					testing.expectf(t, rl_rolls(&tr, st) == 1, "%s: a late tap rolled again:%s", w, rl_runs(&tr))
				}
			}
			// only the forward key tapped again while the diagonal's side key is let go: not the same chord
			s2 := wk_lie(idx, FUFA, RL_FAR)
			b2: Segs
			sg(&b2, rl_diag_key(st))
			sg(&b2, {}, 3)
			sg(&b2, FWD)
			sg(&b2, {}, 160)
			tr2: Rl_Tr
			rl_play(&s2, idx, &b2, &tr2)
			testing.expectf(t, rl_rolls(&tr2, st) == 1, "P%d %v: f alone queued a 2nd diagonal:%s", idx + 1, st, rl_runs(&tr2))
		}
	}
}

// Holding a diagonal: one diagonal roll, then the stand-up (the held u or d / f act: Pre_Jump / crouch walk).
@(test)
test_roll_happy_diagonal_hold_is_one_roll :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFT, RL_FAR)
			b: Segs
			sg(&b, rl_diag_key(st), 300)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			testing.expectf(t, rl_diag_rolls(&tr) == 1 && rl_any_rolls(&tr) == 0, "P%d %v held: %d diagonals:%s", idx + 1, st, rl_diag_rolls(&tr), rl_runs(&tr))
			rl_expect_run(t, &tr, .Wake_Stand, ROLL_FRAMES, ROLL_FRAMES + WAKE_STAND_FRAMES, wk_label(idx, FUFT, "held diag"))
		}
	}
}

// 0.90 m pushbox and the arena clamp: a diagonal toward a close opponent stops at 0.90 m and never shoves it; a roll
// into the wall stays inside the arena and a queued 2nd diagonal that has no room is dropped.
@(test)
test_roll_happy_diagonal_stops_at_the_pushbox_and_the_wall :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, FIXED_ONE * 13 / 10) // 1.3 m: the forward part (0.78 m) would end at 0.52 m
			opp0 := s.fighters[1 - idx].pos
			b: Segs
			sg_dtap(&b, rl_diag_key(st), 3, 1)
			sg(&b, {}, 120)
			tr: Rl_Tr
			rl_play(&s, idx, &b, &tr)
			w := fmt.tprintf("P%d %v 1.3 m", idx + 1, st)
			testing.expectf(t, dist(&s) >= Fixed(PUSHBOX_MIN_DIST) - 64, "%s: pushbox overlap, dist %d", w, dist(&s))
			testing.expect_value(t, s.fighters[1 - idx].pos, opp0)
			testing.expectf(t, rl_rolls(&tr, st) == 1, "%s: the 2nd diagonal had no room:%s", w, rl_runs(&tr))
			// at the wall
			s2 := wk_lie(idx, FUFA, FIXED_ONE * 2)
			sign := idx == 0 ? Fixed(-1) : 1
			s2.fighters[idx].pos = {sign * (ARENA_RADIUS - FIXED_ONE / 20), 0}
			s2.fighters[1 - idx].pos = {sign * (ARENA_RADIUS - FIXED_ONE * 21 / 10), 0}
			update_facing(&s2)
			tr2: Rl_Tr
			b2: Segs
			sg_dtap(&b2, rl_diag_key(st), 3, 1)
			sg(&b2, {}, 120)
			rl_play(&s2, idx, &b2, &tr2)
			for i in 0 ..< tr2.n {
				testing.expectf(t, vec2_length(tr2.p[i]) <= ARENA_RADIUS + 64, "%s wall: outside the arena at step %d", w, i)
			}
			testing.expectf(t, check_invariants(&s2, -1) == "", "%s wall: %s", w, check_invariants(&s2, -1))
		}
	}
}

// A kick chord with u/f or d/f kicks (the diagonal waits for the chord), it does not roll.
@(test)
test_roll_sad_diagonal_with_kick_buttons_keeps_the_chord_rules :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, FUFA, RL_FAR)
		b: Segs
		sg(&b, Input{.Up, .Right, .B3, .B4})
		sg(&b, {}, 80)
		tr: Rl_Tr
		rl_play(&s, idx, &b, &tr)
		testing.expectf(t, wk_first_rl(&tr, .Spring_Kick) >= 0 && rl_diag_rolls(&tr) == 0, "P%d u/f+3+4:%s", idx + 1, rl_runs(&tr))
		s2 := wk_lie(idx, FUFA, RL_FAR)
		b2: Segs
		sg(&b2, Input{.Down, .Right, .B3})
		sg(&b2, {}, 80)
		tr2: Rl_Tr
		rl_play(&s2, idx, &b2, &tr2)
		testing.expectf(t, rl_diag_rolls(&tr2) == 0 && rl_any_rolls(&tr2) == 0, "P%d d/f+3 rolled:%s", idx + 1, rl_runs(&tr2))
	}
}

// Hostile fields in the diagonal states: the ordinal is clamped, a claimed last roll never chains, zero-value
// fighters are sanitized, a forged queue adds at most one roll.
@(test)
test_roll_poison_diagonal_states_hostile_fields :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		for idx in 0 ..< 2 {
			for v in ([?]i32{min(i32), -1, 0, ROLL_CHAIN_MAX, 99, max(i32)}) {
				s := wk_lie(idx, FUFA, RL_FAR)
				f := &s.fighters[idx]
				enter_state(f, st)
				f.kd_orient = i32(FUFA)
				f.kd_stay = v
				f.hold_age = v
				f.state_frame = ROLL_FRAMES - 1
				wk_step(&s, idx, {})
				testing.expectf(t, f.kd_stay >= 0 && f.kd_stay <= KD_STAY_DEBUG_FRAMES, "P%d %v v %d: kd_stay %d", idx + 1, st, v, f.kd_stay)
				testing.expectf(t, check_invariants(&s, -1) == "", "P%d %v v %d: %s", idx + 1, st, v, check_invariants(&s, -1))
			}
			z: Game_State
			z.fighters[idx].state = st
			for _ in 0 ..< 80 {
				wk_step(&z, idx, rl_diag_key(st))
			}
			testing.expectf(t, check_invariants(&z, -1) == "", "zero %v: %s", st, check_invariants(&z, -1))
		}
	}
}

// Rollback at every step of a double-tap diagonal, two identical runs and P1 / P2 mirror.
@(test)
test_roll_sync_diagonal_rollback_and_mirror :: proc(t: ^testing.T) {
	for st in RL_DIAGS {
		inputs: [160]Input
		b: Segs
		sg_dtap(&b, rl_diag_key(st), 4, 1)
		sg(&b, {}, 160)
		n := 0
		for g in b.a[:b.n] {
			for _ in 0 ..< g.n {
				if n < len(inputs) {
					inputs[n] = g.inp
					n += 1
				}
			}
		}
		for idx in 0 ..< 2 {
			s := wk_lie(idx, FUFA, RL_FAR)
			snaps := make([]Game_State, len(inputs) + 1, context.temp_allocator)
			snaps[0] = s
			for i in 0 ..< len(inputs) {
				wk_step(&s, idx, inputs[i])
				snaps[i + 1] = s
			}
			final := state_hash(&s)
			for at in 0 ..< len(inputs) {
				w := snaps[at]
				for i in at ..< len(inputs) {
					wk_step(&w, idx, inputs[i])
				}
				if state_hash(&w) != final {
					testing.expectf(t, false, "P%d %v: restore at step %d diverged", idx + 1, st, at)
					return
				}
			}
		}
		a := wk_lie(0, FUFA, RL_FAR)
		c := wk_lie(1, FUFA, RL_FAR)
		t1, t3: Rl_Tr
		rl_play(&a, 0, &b, &t1)
		rl_play(&c, 1, &b, &t3)
		for i in 0 ..< t1.n {
			testing.expectf(t, t1.st[i] == t3.st[i] && t1.sf[i] == t3.sf[i] && t1.ks[i] == t3.ks[i], "%v step %d: P1 %v/%d vs P2 %v/%d", st, i, t1.st[i], t1.sf[i], t3.st[i], t3.sf[i])
			testing.expect_value(t, t1.p[i].x, fixed_neg(t3.p[i].x))
			testing.expect_value(t, t1.p[i].z, t3.p[i].z)
		}
	}
}
