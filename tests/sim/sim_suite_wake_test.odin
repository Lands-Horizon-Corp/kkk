package sim_tests

// CATEGORY: WAKE. Getting up from the ground, rolls, tech rolls and wake attacks (ADR 0010,
// docs/systems/grounded.md). Happy / sad / poison / zero / chaos / sync tests all carry the `test_wake_`
// prefix so one command runs them: make test-cat CAT=wake
//
// Conventions: fighter `idx` lies in a settled grounded state; inputs are written for P1 and mirrored for
// P2, so every test runs for both players. Step 0 = the first step after the setup.

import "core:fmt"
import "core:strings"
import "core:testing"

COMBAT_DOC :: #load("../../docs/systems/combat.md", string)

WK_ORIENTS :: [4]Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}

// Fresh duel (`gap` m apart) with fighter `idx` lying in `st`; it stays down `stay` frames.
wk_lie :: proc(idx: int, st: Fighter_State, gap := Fixed(GAP_STD), stay := i32(KD_STAY_DEBUG_FRAMES)) -> (s: Game_State) {
	init(&s)
	s.fighters[0].pos = {fixed_neg(gap / 2), 0}
	s.fighters[1].pos = {gap / 2, 0}
	update_facing(&s)
	f := &s.fighters[idx]
	enter_state(f, st)
	f.kd_orient = i32(st)
	f.kd_stay = stay
	return
}

// Steps fighter `idx` with a P1-style input (mirrored for P2); the other fighter is idle.
wk_step :: proc(s: ^Game_State, idx: int, inp: Input) {
	in2: [2]Input
	in2[idx] = idx == 0 ? inp : mirror(inp)
	step(s, in2)
}

WK_TR_MAX :: 700
Wk_Tr :: struct {
	st: [WK_TR_MAX]Fighter_State,
	sf: [WK_TR_MAX]i32,
	n:  int,
}

// Plays P1-style segments on fighter `idx`, recording its state / state_frame after every step.
wk_play :: proc(s: ^Game_State, idx: int, b: ^Segs, tr: ^Wk_Tr) {
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {
			wk_step(s, idx, g.inp)
			if tr.n < WK_TR_MAX {
				tr.st[tr.n] = s.fighters[idx].state
				tr.sf[tr.n] = s.fighters[idx].state_frame
				tr.n += 1
			}
		}
	}
}

// P1-style input of step `i` that starts a roll from the ground (ADR 0012): one tap of f / b on step 0, then let go.
// The roll starts on the press step. Holding the key longer would chain (test_roll_*).
wk_roll_input :: proc(roll: Fighter_State, i: int) -> Input {
	if i != 0 {return {}}
	return roll == .Roll_F ? FWD : BACK
}

wk_roll_start :: proc(roll: Fighter_State) -> int {
	return 1 // a plain direction starts one step after its press (the diagonal chord grace, ADR 0012)
}

wk_roll_segs :: proc(b: ^Segs, roll: Fighter_State) {
	n := wk_roll_start(roll) + 1
	for i in 0 ..< n {
		sg(b, wk_roll_input(roll, i))
	}
}

// Idle frames to append so a script runs to `total` steps.
wk_pad :: proc(b: ^Segs, total: int) {
	if total > b.steps {sg(b, {}, total - b.steps)}
}

// The trace is `st` on steps lo ..< hi.
wk_expect_run :: proc(t: ^testing.T, tr: ^Wk_Tr, st: Fighter_State, lo, hi: int, what: string, loc := #caller_location) {
	for i in lo ..< hi {
		if i >= tr.n || tr.st[i] != st {
			got := i < tr.n ? tr.st[i] : Fighter_State(-1)
			testing.expectf(t, false, "%s: step %d is %v, want %v (steps %d..%d)", what, i, got, st, lo, hi - 1, loc = loc)
			return
		}
	}
}

// First step >= from where the trace shows `st`, -1 = never.
wk_first :: proc(tr: ^Wk_Tr, st: Fighter_State, from := 0) -> int {
	for i in from ..< tr.n {
		if tr.st[i] == st {return i}
	}
	return -1
}

wk_runs :: proc(tr: ^Wk_Tr) -> string {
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

wk_label :: proc(idx: int, st: Fighter_State, what: string) -> string {
	return fmt.tprintf("P%d from %v: %s", idx + 1, st, what)
}

// ---------------------------------------------------------------- HAPPY: every getting-up input, every orientation

// One tap of u: Side_Roll_L at once (no pending wait, ADR 0012), then Wake_Stand for 16, then Neutral.
@(test)
test_wake_happy_u_tap_rolls_at_once_then_wake_stand_then_neutral :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st)
			b: Segs
			sg(&b, KU)
			wk_pad(&b, 60)
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			w := wk_label(idx, st, "u tap")
			wk_expect_run(t, &tr, .Side_Roll_L, 1, 1 + SIDE_ROLL_FRAMES, w)
			wk_expect_run(t, &tr, .Wake_Stand, 1 + SIDE_ROLL_FRAMES, 1 + SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES, w)
			testing.expectf(t, tr.st[1 + SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES] == .Neutral, "%s: no Neutral after the rise:%s", w, wk_runs(&tr))
		}
	}
}

// u held: ONE Side_Roll_L (no chain), Wake_Stand, then a Pre_Jump into a Jump, never Neutral in between.
@(test)
test_wake_happy_u_hold_is_one_roll_then_wake_stand_pre_jump_jump :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st)
			b: Segs
			sg(&b, KU, 80)
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			w := wk_label(idx, st, "u hold")
			up := 1 + SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES
			wk_expect_run(t, &tr, .Side_Roll_L, 1, 1 + SIDE_ROLL_FRAMES, w)
			wk_expect_run(t, &tr, .Wake_Stand, 1 + SIDE_ROLL_FRAMES, up, w)
			wk_expect_run(t, &tr, .Pre_Jump, up, up + PREJUMP_FRAMES, w)
			testing.expectf(t, tr.st[up + PREJUMP_FRAMES] == .Jump, "%s: no Jump:%s", w, wk_runs(&tr))
			testing.expect_value(t, wk_first(&tr, .Neutral), -1)
		}
	}
}

// Plain d (tap or hold) and d/b = Wake_Crouch (one step after the press, the chord grace), then Crouch / Crouch_Block while
// held; Down never rolls (ADR 0012: down is the low shield).
@(test)
test_wake_happy_d_and_d_b_rise_into_a_crouch :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			for k in 0 ..< 3 {
				keys := [3]Input{KD, KD, DB}
				w := wk_label(idx, st, fmt.tprintf("down key %d", k))
				s := wk_lie(idx, st)
				b: Segs
				if k == 0 {
					sg(&b, keys[k]) // a tap
					wk_pad(&b, 60)
				} else {
					sg(&b, keys[k], 60)
				}
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				wk_expect_run(t, &tr, .Wake_Crouch, 1, 1 + WAKE_CROUCH_FRAMES, w)
				want: Fighter_State = k == 0 ? .Neutral : (k == 1 ? .Crouch : .Crouch_Block)
				testing.expectf(t, tr.st[1 + WAKE_CROUCH_FRAMES] == want, "%s: after the rise %v want %v:%s", w, tr.st[1 + WAKE_CROUCH_FRAMES], want, wk_runs(&tr))
				testing.expect_value(t, wk_first(&tr, .Side_Roll_R), -1)
			}
		}
	}
}

// f,f: Roll_F, 24 f, then Wake_Stand 16 f. b,b (2nd b tapped): Roll_B, then the rise.
@(test)
test_wake_happy_f_f_and_b_b_tap_roll_then_wake_stand :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			for roll in ([?]Fighter_State{.Roll_F, .Roll_B}) {
				s := wk_lie(idx, st, FIXED_ONE * 3)
				b: Segs
				wk_roll_segs(&b, roll) // f,f / b,b, then let go: one roll (holding on would chain, test_roll_*)
				sg(&b, {}, 70)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				w := wk_label(idx, st, fmt.tprintf("%v", roll))
				start := wk_roll_start(roll)
				wk_expect_run(t, &tr, st, 0, start, w)
				wk_expect_run(t, &tr, roll, start, start + ROLL_FRAMES, w)
				wk_expect_run(t, &tr, .Wake_Stand, start + ROLL_FRAMES, start + ROLL_FRAMES + WAKE_STAND_FRAMES, w)
				after := start + ROLL_FRAMES + WAKE_STAND_FRAMES
				want: Fighter_State = .Neutral // released: the rise ends standing (the held-key recovery is in test_wake_*recover*)
				testing.expectf(t, tr.st[after] == want, "%s: after the rise %v, want %v:%s", w, tr.st[after], want, wk_runs(&tr))
				testing.expect_value(t, s.fighters[idx].kd_orient, i32(0))
			}
		}
	}
}

// 1 / d+1 / u: the side rolls, then Wake_Stand.
@(test)
test_wake_happy_side_rolls_then_wake_stand :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		want: Fighter_State,
		at:   int, // step the roll starts on
	}
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			for k in 0 ..< 4 {
				s := wk_lie(idx, st)
				b: Segs
				cs: Case
				switch k {
				case 0:
					sg(&b, Input{.B1})
					cs = {"1", .Side_Roll_L, 0}
				case 1:
					sg(&b, Input{.B1, .Down})
					cs = {"d+1", .Side_Roll_R, 0}
				case 2:
					sg(&b, KU)
					cs = {"u", .Side_Roll_L, 1} // a plain direction starts one step after its press
				case 3:
					sg(&b, Input{.B1, .Down}, 3)
					cs = {"d+1 held", .Side_Roll_R, 0}
				}
				wk_pad(&b, 70)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				w := wk_label(idx, st, cs.name)
				wk_expect_run(t, &tr, st, 0, cs.at, w)
				wk_expect_run(t, &tr, cs.want, cs.at, cs.at + SIDE_ROLL_FRAMES, w)
				wk_expect_run(t, &tr, .Wake_Stand, cs.at + SIDE_ROLL_FRAMES, cs.at + SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES, w)
				testing.expectf(t, tr.st[cs.at + SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES] == .Neutral, "%s: no Neutral:%s", w, wk_runs(&tr))
				// no Wake_Stand / Wake_Crouch flicker before the roll
				testing.expectf(t, wk_first(&tr, .Wake_Stand) >= cs.at + SIDE_ROLL_FRAMES, "%s: Wake_Stand flicker:%s", w, wk_runs(&tr))
				testing.expect_value(t, wk_first(&tr, .Wake_Crouch), -1)
			}
		}
	}
}

// b tap (Roll_B at once) + b held 7 f while it runs: the roll is cancelled into the short backdash (WAKE_BACKDASH_FRAMES).
@(test)
test_wake_happy_b_b_wake_backdash :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st, FIXED_ONE * 3)
			x0 := s.fighters[idx].pos
			b: Segs
			sg_dtap(&b, BACK, 3, TAP_MAX_FRAMES + 1) // the 2nd b is HELD to its 7th frame (a tapped 2nd b is Roll_B)
			wk_pad(&b, 60)
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			w := wk_label(idx, st, "b,b held")
			E := 3 + TAP_MAX_FRAMES // step of the 7th held frame
			wk_expect_run(t, &tr, .Roll_B, 1, E, w) // the first b tap rolled at once, the held 2nd b cancels it
			wk_expect_run(t, &tr, .Wake_Backdash, E, E + WAKE_BACKDASH_FRAMES, w)
			testing.expectf(t, tr.st[E + WAKE_BACKDASH_FRAMES] != .Wake_Backdash, "%s: too long:%s", w, wk_runs(&tr))
			moved := vec2_length(vec2_sub(s.fighters[idx].pos, x0)) // E - 1 frames of Roll_B plus the backdash
			want := Fixed(i64(ROLL_SPEED) * i64(E - 1) + i64(WAKE_BACKDASH_SPEED) * i64(WAKE_BACKDASH_FRAMES - WAKE_BACKDASH_RISE))
			testing.expectf(t, abs(i64(moved) - i64(want)) < 64, "%s: distance %d want %d", w, moved, want)
			// away from the opponent
			away := idx == 0 ? s.fighters[idx].pos.x < x0.x : s.fighters[idx].pos.x > x0.x
			testing.expectf(t, away, "%s: not away", w)
		}
	}
}

// No input: lies the stay time, then Wake_Stand (60 f for a real knockdown).
@(test)
test_wake_happy_no_input_stays_down_until_kd_stay :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st, GAP_STD, GROUNDED_MAX_FRAMES)
			b: Segs
			wk_pad(&b, 100)
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			w := wk_label(idx, st, "no input")
			// the setup entered the state at frame 0 (a real loop counts that frame too): step i is state_frame i + 1
			wk_expect_run(t, &tr, st, 0, GROUNDED_MAX_FRAMES - 1, w)
			wk_expect_run(t, &tr, .Wake_Stand, GROUNDED_MAX_FRAMES - 1, GROUNDED_MAX_FRAMES - 1 + WAKE_STAND_FRAMES, w)
		}
	}
}

// ---------------------------------------------------------------- distances

@(test)
test_wake_happy_roll_distances_and_direction :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for roll in ([?]Fighter_State{.Roll_F, .Roll_B}) {
			s := wk_lie(idx, .FUFT, FIXED_ONE * 3)
			p0 := s.fighters[idx].pos
			o0 := s.fighters[1 - idx].pos
			b: Segs
			wk_roll_segs(&b, roll)
			sg(&b, {}, ROLL_FRAMES - 1) // exactly ROLL_FRAMES steps of the roll (it starts on step 1), none after
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			d := vec2_sub(s.fighters[idx].pos, p0)
			testing.expect_value(t, d.z, Fixed(0))
			// 24 steps of ROLL_SPEED, toward (P1: +x, P2: -x) or away
			sign: i64 = (idx == 0) == (roll == .Roll_F) ? 1 : -1
			testing.expect_value(t, i64(d.x), sign * i64(ROLL_FRAMES) * i64(ROLL_SPEED))
			testing.expectf(t, abs(i64(ROLL_FRAMES) * i64(ROLL_SPEED) - i64(ROLL_DISTANCE)) < i64(ROLL_FRAMES), "constants: %d vs %d", ROLL_FRAMES * ROLL_SPEED, ROLL_DISTANCE)
			testing.expect_value(t, s.fighters[1 - idx].pos, o0) // the opponent is never moved
		}
	}
}

@(test)
test_wake_happy_roll_f_stops_at_the_pushbox :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for gap in ([?]Fixed{PUSHBOX_MIN_DIST, PUSHBOX_MIN_DIST + FIXED_ONE / 10, FIXED_ONE * 12 / 10, FIXED_ONE * 2}) {
			s := wk_lie(idx, .FDFA, gap)
			o0 := s.fighters[1 - idx].pos
			prev := s.fighters[idx].pos
			worst := Fixed(0)
			for i in 0 ..< wk_roll_start(.Roll_F) + ROLL_FRAMES { // the roll only
				wk_step(&s, idx, wk_roll_input(.Roll_F, i))
				testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256, "the roll passed into the pushbox")
				worst = max(worst, vec2_length(vec2_sub(s.fighters[idx].pos, prev)))
				prev = s.fighters[idx].pos
			}
			testing.expectf(t, worst <= ROLL_SPEED + 8, "gap %d: a roll step moved %d (teleport)", gap, worst)
			testing.expect_value(t, s.fighters[1 - idx].pos, o0)
			// the roll ended at the 0.90 m minimum (or earlier if it was never that far)
			if gap <= PUSHBOX_MIN_DIST + FIXED_ONE / 10 {
				testing.expectf(t, dist(&s) <= PUSHBOX_MIN_DIST + 16, "gap %d: ended %d apart", gap, dist(&s))
			}
		}
	}
}

@(test)
test_wake_happy_side_rolls_keep_the_orbit_distance :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for roll in ([?]Fighter_State{.Side_Roll_L, .Side_Roll_R}) {
			for gap in ([?]Fixed{GAP_STD, FIXED_ONE * 2, FIXED_ONE * 3}) {
				s := wk_lie(idx, .FUFA, gap)
				r0 := dist(&s)
				z0 := s.fighters[idx].pos.z
				inp := roll == .Side_Roll_L ? Input{.B1} : Input{.B1, .Down}
				wk_step(&s, idx, inp)
				testing.expect_value(t, s.fighters[idx].state, roll)
				for _ in 0 ..< SIDE_ROLL_FRAMES - 1 {
					wk_step(&s, idx, {})
					testing.expectf(t, abs(i64(dist(&s)) - i64(r0)) <= 64, "orbit distance drifted %d -> %d", r0, dist(&s))
				}
				testing.expect_value(t, s.fighters[idx].state, roll)
				wk_step(&s, idx, {})
				testing.expect_value(t, s.fighters[idx].state, Fighter_State.Wake_Stand)
				dz := s.fighters[idx].pos.z - z0
				// +z = background = L, -z = foreground = R, for both players
				testing.expectf(t, roll == .Side_Roll_L ? dz > 0 : dz < 0, "%v moved z by %d", roll, dz)
				// a ~0.95 m tangent arc: the lateral displacement is the arc projected on z (<= 0.95 m)
				testing.expectf(t, abs(i64(dz)) <= i64(SIDE_ROLL_DISTANCE) && abs(i64(dz)) > i64(SIDE_ROLL_DISTANCE) * 6 / 10 / (gap > GAP_STD ? 2 : 1), "gap %d: dz %d", gap, dz)
			}
		}
	}
}

// ---------------------------------------------------------------- pending buffer and tap rules

// SOCD: Up+Down is neither; u with d held is nothing, the d wins nothing either.
@(test)
test_wake_sad_socd_up_and_down_together_is_neutral_input :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, .FDFT)
		b: Segs
		sg(&b, Input{.Up, .Down}, 30)
		tr: Wk_Tr
		wk_play(&s, idx, &b, &tr)
		wk_expect_run(t, &tr, .FDFT, 0, 30, "up+down")
		s = wk_lie(idx, .FDFT)
		b = {}
		sg(&b, Input{.Left, .Right}, 30)
		tr = {}
		wk_play(&s, idx, &b, &tr)
		wk_expect_run(t, &tr, .FDFT, 0, 30, "left+right")
	}
}

// d+1 is a side roll on the ground and NEVER the crouching `1` attack (grounded.md decision 2).
@(test)
test_wake_sad_d_plus_1_is_a_roll_never_an_attack :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st)
			b: Segs
			sg(&b, Input{.Down, .B1}, 3)
			wk_pad(&b, 120)
			tr: Wk_Tr
			wk_play(&s, idx, &b, &tr)
			testing.expect_value(t, wk_first(&tr, .Attack), -1)
			testing.expect_value(t, tr.st[0], Fighter_State.Side_Roll_R)
		}
	}
}

// ---------------------------------------------------------------- guard buffering on recovery

@(test)
test_wake_happy_guard_buffering_at_the_end_of_every_rise :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			for k in 0 ..< 2 {
				held: Input = k == 0 ? BACK : DB
				want: Fighter_State = k == 0 ? .Guard : .Crouch_Block
				w := wk_label(idx, st, fmt.tprintf("side roll then %v", want))
				// after a side roll (the roll ends in Wake_Stand, whose last frame buffers)
				s := wk_lie(idx, st)
				b: Segs
				sg(&b, Input{.B1})
				sg_until(&b, SIDE_ROLL_FRAMES + 5)
				sg(&b, held, 40)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				end := SIDE_ROLL_FRAMES + WAKE_STAND_FRAMES
				testing.expectf(t, tr.st[end] == want, "%s after a side roll: step %d is %v:%s", w, end, tr.st[end], wk_runs(&tr))
			}
		}
	}
}

// ---------------------------------------------------------------- no cancel out of a roll

wk_chain_states :: proc() -> bit_set[Fighter_State] {
	return {.Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll,
		.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Wake_Stand, .Wake_Crouch, .FUFA, .FDFT, .FUFT, .FDFA, .Air_Hit, .Kd_Bounce}
}

@(test)
test_wake_happy_no_cancel_row_has_a_roll_or_wake_state_as_source :: proc(t: ^testing.T) {
	rows := CANCEL_TABLE
	for r in rows {
		testing.expectf(t, r.from not_in wk_chain_states(), "cancel row %s starts from %v", r.name, r.from)
		testing.expectf(t, r.to not_in wk_chain_states(), "cancel row %s ends in %v", r.name, r.to)
	}
	for r in interrupt_table() {
		testing.expectf(t, r.from not_in wk_chain_states(), "interrupt row %s starts from %v", r.name, r.from)
	}
}

// Spam every input (taps, double taps, buttons) during a roll: it plays out its full duration, nothing starts early.
@(test)
test_wake_sad_spam_during_rolls_changes_nothing :: proc(t: ^testing.T) {
	Roll :: struct {
		st:     Fighter_State,
		start:  Input,
		frames: int,
	}
	rolls := [?]Roll{
		{.Roll_F, FWD, ROLL_FRAMES},
		{.Roll_B, BACK, ROLL_FRAMES},
		{.Side_Roll_L, Input{.B1}, SIDE_ROLL_FRAMES},
		{.Side_Roll_R, Input{.B1, .Down}, SIDE_ROLL_FRAMES},
		{.Wake_Backdash, BACK, WAKE_BACKDASH_FRAMES},
	}
	for rl in rolls {
		for idx in 0 ..< 2 {
			ref := wk_lie(idx, .FUFT, FIXED_ONE * 3)
			spam := ref
			// start the move
			lead := 1
			#partial switch rl.st {
			case .Roll_F, .Roll_B:
				lead = wk_roll_start(rl.st) + 1
			case .Wake_Backdash:
				lead = 2 + TAP_MAX_FRAMES + 1 // b, n, then the 2nd b held to its 7th frame
			}
			for i in 0 ..< lead {
				in1 := rl.start
				#partial switch rl.st {
				case .Roll_F, .Roll_B:
					in1 = wk_roll_input(rl.st, i)
				case .Wake_Backdash:
					in1 = i == 1 ? Input{} : BACK
				}
				wk_step(&ref, idx, in1)
				wk_step(&spam, idx, in1)
			}
			testing.expect_value(t, ref.fighters[idx].state, rl.st)
			r := rng_seed(u64(77 + int(rl.st)))
			// the same ROLL timing with idle input vs random 8-bit spam: identical state sequence
			for i in 1 ..< rl.frames {
				base := rl.start
				if rl.st == .Roll_F || rl.st == .Roll_B {base = {}} // a 2nd press would queue a 2nd roll
				wk_step(&ref, idx, base) // keeps holding the roll key (the legal baseline)
				raw := transmute(Input)(u16(su_rand(&r)) & ALL_BUTTONS_MASK)
				wk_step(&spam, idx, raw)
				testing.expectf(t, spam.fighters[idx].state == rl.st, "%v: spam changed the state to %v on roll frame %d", rl.st, spam.fighters[idx].state, i)
				testing.expect_value(t, spam.fighters[idx].state_frame, ref.fighters[idx].state_frame)
			}
		}
	}
}

// ---------------------------------------------------------------- TECH ROLLS

// Puts the knocked-down fighter's NEXT step on bounce frame `k` and returns the state after that step
// (the press `inp` is applied on that very step). `tech` = the attack row's can_tech.
wk_bounce_press :: proc(idx: int, k: int, inp: Input, tech := true) -> (s: Game_State) {
	init(&s)
	s.fighters[0].pos = {fixed_neg(GAP_STD / 2), 0}
	s.fighters[1].pos = {GAP_STD / 2, 0}
	update_facing(&s)
	knock_down(&s.fighters[idx], s.fighters[1 - idx].pos, .FUFT, KD_STAY_DEBUG_FRAMES, tech)
	for n := 0; n < 200; n += 1 {
		f := &s.fighters[idx]
		if f.state == .Kd_Bounce && int(f.state_frame) == k - 1 {break} // the next step is bounce frame k
		if k == 0 { // the landing step IS bounce frame 0: look one step ahead
			probe := s
			wk_step(&probe, idx, {})
			if probe.fighters[idx].state == .Kd_Bounce {break}
		}
		wk_step(&s, idx, {})
	}
	wk_step(&s, idx, inp)
	return
}

@(test)
test_wake_happy_tech_window_is_bounce_frames_0_to_6 :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		inp:  Input,
		want: Fighter_State,
	}
	cases := [?]Case{
		{"1", {.B1}, .Tech_Roll_L},
		{"2", {.B2}, .Tech_Roll_L},
		{"3", {.B3}, .Tech_Roll_R},
		{"4", {.B4}, .Tech_Roll_R},
		{"b", BACK, .Quick_Back_Roll},
	}
	for idx in 0 ..< 2 {
		for c in cases {
			for k in 0 ..< KD_BOUNCE_FRAMES {
				s := wk_bounce_press(idx, k, idx == 0 ? c.inp : c.inp) // wk_step mirrors for P2
				f := &s.fighters[idx]
				testing.expectf(t, f.state == c.want, "P%d %s at bounce frame %d: %v want %v", idx + 1, c.name, k, f.state, c.want)
				testing.expect_value(t, f.state_frame, 0)
			}
			// frame 7 and later: settled, the press is a grounded input (never a tech roll)
			for k in KD_BOUNCE_FRAMES ..< KD_BOUNCE_FRAMES + 4 {
				s := wk_bounce_press(idx, k, c.inp)
				st := s.fighters[idx].state
				testing.expectf(t, st != .Tech_Roll_L && st != .Tech_Roll_R && st != .Quick_Back_Roll, "P%d %s at frame %d teched", idx + 1, c.name, k)
			}
		}
	}
}

@(test)
test_wake_happy_tech_roll_frames_distance_and_recovery :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for k in 0 ..< 3 {
			inp: Input = k == 0 ? Input{.B1} : (k == 1 ? Input{.B3} : BACK)
			want: Fighter_State = k == 0 ? .Tech_Roll_L : (k == 1 ? .Tech_Roll_R : .Quick_Back_Roll)
			frames := k == 2 ? QUICK_BACK_ROLL_FRAMES : TECH_ROLL_FRAMES
			s := wk_bounce_press(idx, 3, inp)
			testing.expect_value(t, s.fighters[idx].state, want)
			p0 := s.fighters[idx].pos
			r0 := dist(&s)
			// the press step already moved once; count the remaining steps in the state
			n := 1
			for s.fighters[idx].state == want && n < 100 {
				wk_step(&s, idx, {})
				if s.fighters[idx].state == want {n += 1}
			}
			testing.expect_value(t, n, frames)
			after := s.fighters[idx].state
			testing.expectf(t, after == (k == 2 ? Fighter_State.Guard : Fighter_State.Neutral), "%v ended in %v", want, after)
			moved := vec2_sub(s.fighters[idx].pos, p0)
			if k < 2 {
				testing.expect(t, abs(i64(dist(&s)) - i64(r0)) <= 64, "tech roll left the orbit")
				testing.expectf(t, k == 0 ? moved.z > 0 : moved.z < 0, "tech roll %v went the wrong z way (%d)", want, moved.z)
			} else {
				away := idx == 0 ? moved.x < 0 : moved.x > 0
				testing.expectf(t, away, "quick back roll did not move away (%d)", moved.x)
			}
			testing.expect_value(t, s.fighters[idx].kd_orient, i32(0))
			testing.expect_value(t, s.fighters[idx].kd_stay, i32(0))
		}
	}
}

@(test)
test_wake_sad_no_tech_when_the_row_forbids_it :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for inp in ([?]Input{{.B1}, {.B2}, {.B3}, {.B4}, BACK}) {
			for k in 0 ..< KD_BOUNCE_FRAMES {
				s := wk_bounce_press(idx, k, inp, false)
				f := &s.fighters[idx]
				testing.expectf(t, f.state == .Kd_Bounce, "P%d no-tech knockdown rolled at frame %d (%v)", idx + 1, k, f.state)
				testing.expect(t, !kd_can_tech(f), "flag lost")
			}
			// it still settles into the same orientation, flag gone
			s := wk_bounce_press(idx, 0, inp, false)
			for _ in 0 ..< 12 {
				wk_step(&s, idx, {})
			}
			testing.expect_value(t, s.fighters[idx].state, Fighter_State.FUFT)
		}
	}
	// the data row: only the Absolute can be teched
	rows := ATTACKS
	for r in rows {
		if r.knockdown {testing.expect(t, r.can_tech, "the Absolute row must allow tech")}
	}
}

// A real Absolute hit follows the same rules (the row's can_tech = true).
@(test)
test_wake_happy_real_absolute_can_be_teched :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], ROW_ABS)
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Air_Hit)
	testing.expect(t, kd_can_tech(&s.fighters[1]), "Absolute must be techable")
	for s.fighters[1].state != .Kd_Bounce {step(&s, {{}, {}})}
	run(&s, {}, {}, 2)
	step(&s, {{}, {.B3}})
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Tech_Roll_R)
}

// ---------------------------------------------------------------- invulnerability

// Defender in `st` at frame `frame` (position untouched) takes a hit of each level.
wk_hit_kind :: proc(st: Fighter_State, frame: i32, level_atk: i32) -> (kind: Hit_Kind, after: Fighter_State) {
	s: Game_State
	duel_init(&s)
	d := &s.fighters[1]
	enter_state(d, st)
	d.kd_orient = i32(Fighter_State.FUFT)
	d.kd_stay = GROUNDED_MAX_FRAMES
	d.state_frame = frame - 1 // the step adds one: the hit is judged on `frame`
	inject_attack(&s.fighters[0], level_atk)
	step(&s, {{}, {}})
	kind = Hit_Kind(s.fighters[0].out_kind)
	if kind == .None {kind = .Whiff}
	return kind, s.fighters[1].state
}

@(test)
test_wake_happy_rolls_pass_high_and_mid_but_not_low_and_absolute :: proc(t: ^testing.T) {
	want := [4]Hit_Kind{.Whiff, .Whiff, .Hit, .Hit}
	for st in ([?]Fighter_State{.Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R}) {
		for atk in LEVEL_ROWS {
			for frame in ([?]i32{1, 7, 20}) {
				k, after := wk_hit_kind(st, frame, atk)
				w := want[int(attack_row(atk).level)]
				testing.expectf(t, k == w, "%v frame %d vs atk %d: %v want %v", st, frame, atk, k, w)
				if w == .Hit { // a hit that reaches a roller interrupts it (not a lockout)
					expect: Fighter_State = atk == ROW_ABS ? .Air_Hit : .Hit_Stun
					testing.expectf(t, after == expect, "%v vs atk %d: reacted with %v", st, atk, after)
				} else {
					testing.expectf(t, after == st, "%v vs atk %d: left the roll (%v)", st, atk, after)
				}
			}
		}
	}
}

@(test)
test_wake_happy_tech_rolls_are_invulnerable_for_their_first_8_frames :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll}) {
		for atk in LEVEL_ROWS {
			for frame in i32(1) ..= 14 {
				k, _ := wk_hit_kind(st, frame, atk)
				want: Hit_Kind
				if frame < TECH_INVULN_FRAMES {
					want = .Whiff // everything passes through
				} else {
					want = (atk == ROW_LOW || atk == ROW_ABS) ? .Hit : .Whiff // then: the grounded 0.3 m volume
				}
				testing.expectf(t, k == want, "%v frame %d vs atk %d: %v want %v", st, frame, atk, k, want)
			}
		}
	}
}

// ---------------------------------------------------------------- WAKE ATTACKS

WK_ATK_STATES :: [4]Fighter_State{.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick}

// The press that starts each wake attack (P1 style).
wk_press_for :: proc(st: Fighter_State) -> Input {
	#partial switch st {
	case .Wake_Low_Kick:
		return {.B3}
	case .Wake_Mid_Kick:
		return {.B4}
	case .Toe_Kick:
		return {.B3, .Down}
	case .Spring_Kick:
		return {.B3, .B4, .Left} // b+3+4 (Left = P1 back)
	}
	return {}
}

wk_allowed :: proc(move, orient: Fighter_State) -> bool {
	#partial switch move {
	case .Toe_Kick:
		return orient == .FUFA || orient == .FUFT
	case .Spring_Kick:
		return orient == .FUFA || orient == .FDFT
	}
	return true
}

@(test)
test_wake_happy_wake_attacks_start_per_orientation_and_run_their_frame_data :: proc(t: ^testing.T) {
	for move in WK_ATK_STATES {
		row := attack_row(wake_attack_id(move))
		for st in WK_ORIENTS {
			for idx in 0 ..< 2 {
				s := wk_lie(idx, st, FIXED_ONE * 3)
				b: Segs
				sg(&b, wk_press_for(move))
				wk_pad(&b, 90)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				w := wk_label(idx, st, fmt.tprintf("%v", move))
				if wk_allowed(move, st) {
					// the press resolves WAKE_KICK_DELAY frames late (3+4 chord grace)
					at := WAKE_KICK_DELAY
					wk_expect_run(t, &tr, st, 0, at, w)
					wk_expect_run(t, &tr, move, at, at + int(attack_total(row)), w)
					testing.expectf(t, tr.st[at + int(attack_total(row))] != move, "%s: lasted too long:%s", w, wk_runs(&tr))
					// afterwards the fighter stands (Neutral; the keys are released by then)
					testing.expectf(t, tr.st[at + int(attack_total(row))] == .Neutral, "%s: did not end Neutral:%s", w, wk_runs(&tr))
				} else {
					testing.expectf(t, wk_first(&tr, move) < 0, "%s: illegal from this orientation:%s", w, wk_runs(&tr))
				}
			}
		}
	}
}

// Orientation restrictions fall back to the plain wake kick of the same button.
@(test)
test_wake_sad_restricted_kicks_fall_back_to_plain_kicks :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for st in WK_ORIENTS {
			if !wk_allowed(.Toe_Kick, st) { // d+3 from a face-down body = the sweeping kick
				s := wk_lie(idx, st)
				b: Segs
				sg(&b, wk_press_for(.Toe_Kick), 2)
				wk_pad(&b, 20)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				testing.expectf(t, wk_first(&tr, .Wake_Low_Kick) >= 0 && wk_first(&tr, .Toe_Kick) < 0, "%v d+3:%s", st, wk_runs(&tr))
			}
			if !wk_allowed(.Spring_Kick, st) { // b+3+4 from FUFT / FDFA: a plain kick, not a spring
				s := wk_lie(idx, st)
				b: Segs
				sg(&b, wk_press_for(.Spring_Kick), 2)
				wk_pad(&b, 20)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				testing.expectf(t, wk_first(&tr, .Spring_Kick) < 0 && wk_first(&tr, .Wake_Low_Kick) >= 0, "%v b+3+4:%s", st, wk_runs(&tr))
			}
		}
	}
}

// 3+4 pressed a frame apart still forms the chord; f+3+4 works like b+3+4.
@(test)
test_wake_happy_spring_kick_chord_grace_and_forward_variant :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for fwd in 0 ..< 2 {
			dir: Input = fwd == 0 ? BACK : FWD
			for gap in 0 ..= 1 {
				s := wk_lie(idx, .FUFA, FIXED_ONE * 3)
				b: Segs
				if gap == 0 {
					sg(&b, dir + Input{.B3, .B4}, 2)
				} else {
					sg(&b, dir + Input{.B3})
					sg(&b, dir + Input{.B3, .B4}, 2)
				}
				wk_pad(&b, 60)
				tr: Wk_Tr
				wk_play(&s, idx, &b, &tr)
				testing.expectf(t, wk_first(&tr, .Spring_Kick) >= 0 && wk_first(&tr, .Wake_Low_Kick) < 0, "f/b %d gap %d:%s", fwd, gap, wk_runs(&tr))
			}
		}
	}
}

// Spring_Kick moves ~1 m forward (stopping at the pushbox if the opponent is closer).
@(test)
test_wake_happy_spring_kick_moves_forward_and_stops_at_the_pushbox :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, .FUFA, FIXED_ONE * 3)
		p0 := s.fighters[idx].pos
		b: Segs
		sg(&b, wk_press_for(.Spring_Kick), 2)
		wk_pad(&b, 50)
		tr: Wk_Tr
		wk_play(&s, idx, &b, &tr)
		moved := vec2_length(vec2_sub(s.fighters[idx].pos, p0))
		testing.expectf(t, abs(i64(moved) - i64(SPRING_KICK_DISTANCE)) < 32, "spring distance %d", moved)
		toward := idx == 0 ? s.fighters[idx].pos.x > p0.x : s.fighters[idx].pos.x < p0.x
		testing.expect(t, toward, "spring went away from the opponent")
		// close opponent: the springer yields, nobody is shoved before the hit, no overlap
		s = wk_lie(idx, .FUFA, GAP_STD)
		o0 := s.fighters[1 - idx].pos
		hit_seen := false
		for i in 0 ..< 50 {
			wk_step(&s, idx, i < 2 ? wk_press_for(.Spring_Kick) : Input{})
			testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256, "spring overlapped")
			hit_seen ||= s.fighters[idx].has_hit != 0
			if !hit_seen {testing.expect_value(t, s.fighters[1 - idx].pos, o0)}
		}
	}
}

Stand_Kind :: enum {
	Stand,
	Guard,
	Crouch_Block,
	Crouch,
	Jump_High,
	Far,
}

// Fighter `att` lies in `orient`, performs `move` against a defender in `kind`: returns the attack's result.
wk_duel :: proc(att: int, orient, move: Fighter_State, kind: Stand_Kind) -> (res: Hit_Kind, s: Game_State, stun: i32) {
	gap := kind == .Far ? Fixed(FIXED_ONE * 4) : Fixed(GAP_STD)
	s = wk_lie(att, orient, gap)
	d := 1 - att
	df := &s.fighters[d]
	#partial switch kind {
	case .Guard:
		enter_state(df, .Guard)
		df.state_frame = -80
	case .Crouch:
		enter_state(df, .Crouch)
	case .Jump_High:
		df.state = .Jump
		df.y = FIXED_ONE
		df.vy = 0
	}
	press := wk_press_for(move)
	for i in 0 ..< 70 {
		in2: [2]Input
		in2[att] = att == 0 ? (i < 2 ? press : Input{}) : mirror(i < 2 ? press : Input{})
		dp: Input
		#partial switch kind {
		case .Crouch_Block:
			dp = Input{.Down, .Left} // P1 d/b
		case .Crouch:
			dp = KD
		}
		in2[d] = d == 0 ? dp : mirror(dp)
		step(&s, in2)
	}
	k := Hit_Kind(s.fighters[att].out_kind)
	return k, s, 0
}

@(test)
test_wake_happy_wake_attack_matrix_hit_block_whiff :: proc(t: ^testing.T) {
	// rows = move (Low kick, Mid kick, Toe kick, Spring kick); columns = Stand, Guard, Crouch_Block, Crouch, Jump_High, Far
	m := [4][6]Hit_Kind {
		{.Hit, .Hit, .Blocked, .Hit, .Whiff, .Whiff}, // Low
		{.Hit, .Blocked, .Hit, .Hit, .Hit, .Whiff}, // Mid
		{.Hit, .Hit, .Blocked, .Hit, .Whiff, .Whiff}, // Toe (Low)
		{.Hit, .Blocked, .Hit, .Hit, .Hit, .Whiff}, // Spring (Mid)
	}
	for move, mi in WK_ATK_STATES {
		for kind in Stand_Kind {
			for att in 0 ..< 2 {
				orient: Fighter_State = .FUFA // legal for all four moves
				res, s, _ := wk_duel(att, orient, move, kind)
				testing.expectf(t, res == m[mi][int(kind)], "P%d %v vs %v: %v want %v", att + 1, move, kind, res, m[mi][int(kind)])
				if msg := check_invariants(&s, -1); msg != "" {
					testing.expectf(t, false, "invariant %s (%v vs %v)", msg, move, kind)
				}
			}
		}
	}
}

// Timing: the hit lands on the first active frame (Tekken numbering), one hit per move.
@(test)
test_wake_happy_wake_attack_hits_on_the_first_active_frame_once :: proc(t: ^testing.T) {
	for move in WK_ATK_STATES {
		row := attack_row(wake_attack_id(move))
		for att in 0 ..< 2 {
			s := wk_lie(att, .FUFA, GAP_STD)
			hit_step := -1
			hits := 0
			for i in 0 ..< 80 {
				in2: [2]Input
				p := i < 2 ? wk_press_for(move) : Input{}
				in2[att] = att == 0 ? p : mirror(p)
				prev := s.fighters[att].has_hit
				step(&s, in2)
				if prev == 0 && s.fighters[att].has_hit != 0 {
					hit_step = i
					hits += 1
				}
			}
			// state entered on step WAKE_KICK_DELAY (frame 0); the active window opens at state_frame startup-1
			testing.expectf(t, hit_step == WAKE_KICK_DELAY + int(row.startup) - 1, "P%d %v: hit on step %d, want %d", att + 1, move, hit_step, WAKE_KICK_DELAY + int(row.startup) - 1)
			testing.expect_value(t, hits, 1)
		}
	}
}

// A wake kick that hits: hitstun, pushback along the radial axis; blocked: blockstun and pushback.
@(test)
test_wake_happy_wake_kick_hit_gives_stun_and_pushback :: proc(t: ^testing.T) {
	for move in ([?]Fighter_State{.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick}) {
		row := attack_row(wake_attack_id(move))
		for att in 0 ..< 2 {
			for blocked in 0 ..< 2 {
				s := wk_lie(att, .FUFA, GAP_STD)
				d := 1 - att
				if blocked == 1 {
					if row.level == .Low {
						enter_state(&s.fighters[d], .Crouch_Block)
					} else {
						enter_state(&s.fighters[d], .Guard)
						s.fighters[d].state_frame = -80
					}
				}
				x0 := s.fighters[d].pos.x
				saw := Fighter_State.Neutral
				stun: i32
				for i in 0 ..< 70 {
					in2: [2]Input
					p := i < 2 ? wk_press_for(move) : Input{}
					in2[att] = att == 0 ? p : mirror(p)
					if blocked == 1 && row.level == .Low {in2[d] = d == 0 ? Input{.Down, .Left} : mirror(Input{.Down, .Left})}
					step(&s, in2)
					if s.fighters[d].state == .Hit_Stun || s.fighters[d].state == .Block_Stun {
						saw = s.fighters[d].state
						stun = max(stun, s.fighters[d].stun_len)
					}
				}
				w := fmt.tprintf("P%d %v blocked=%d", att + 1, move, blocked)
				testing.expectf(t, saw == (blocked == 1 ? Fighter_State.Block_Stun : Fighter_State.Hit_Stun), "%s: %v", w, saw)
				testing.expectf(t, stun == (blocked == 1 ? row.blockstun : row.hitstun), "%s: stun %d", w, stun)
				// pushed away from the attacker by the row's pushback (the attacker never moves back)
				pushed := s.fighters[d].pos.x - x0
				if d == 0 {pushed = -pushed}
				want_push := test_push_defender(row, blocked == 1 ? Hit_Kind.Blocked : Hit_Kind.Hit) // ADR 0035: the defender's part of the slide
				testing.expectf(t, pushed >= want_push - 4 && pushed <= want_push + FIXED_ONE / 4, "%s: pushback %d want %d", w, pushed, want_push)
			}
		}
	}
}

// The attacker's facing is locked when the move starts: a sidestepping opponent does not steer it.
@(test)
test_wake_happy_wake_attack_facing_is_locked_at_the_start :: proc(t: ^testing.T) {
	for att in 0 ..< 2 {
		s := wk_lie(att, .FUFA, GAP_STD)
		d := 1 - att
		face0 := Vec2{}
		for i in 0 ..< 40 {
			in2: [2]Input
			p := i < 2 ? wk_press_for(.Wake_Mid_Kick) : Input{}
			in2[att] = att == 0 ? p : mirror(p)
			in2[d] = Input{.Up} // the defender circles away (a hop / sidestep stream)
			step(&s, in2)
			if i == WAKE_KICK_DELAY {face0 = s.fighters[att].face}
			if i > WAKE_KICK_DELAY && s.fighters[att].state == .Wake_Mid_Kick {
				testing.expect_value(t, s.fighters[att].face, face0)
			}
		}
	}
}

// The hurt volume of a wake move: grounded (0.3 m) until the first active frame, standing afterwards.
@(test)
test_wake_happy_wake_move_hurt_volume_is_low_in_startup_and_standing_after :: proc(t: ^testing.T) {
	for move in WK_ATK_STATES {
		row := attack_row(wake_attack_id(move))
		s := wk_lie(0, .FUFA, FIXED_ONE * 3)
		f := &s.fighters[0]
		enter_state(f, move)
		for fr in 0 ..< i32(attack_total(row)) {
			f.state_frame = fr
			_, _, y0, y1 := hurt_volume(f)
			low_until: i32 = move == .Spring_Kick ? SPRING_KICK_RISE : row.startup - 1
			want := fr < low_until ? Fixed(HURT_GROUND_H) : Fixed(HURT_STAND_H)
			testing.expectf(t, y1 - y0 == want, "%v frame %d: volume %d want %d", move, fr, y1 - y0, want)
		}
	}
	// the kick reaches the hit volume of its row: reach and band come from the attack table
	for move in WK_ATK_STATES {
		row := attack_row(wake_attack_id(move))
		s := wk_lie(0, .FUFA)
		f := &s.fighters[0]
		enter_state(f, move)
		f.state_frame = row.startup - 1
		c, r, y0, y1, ok := attack_volume(f)
		testing.expectf(t, ok, "%v: no volume in its first active frame", move)
		testing.expect_value(t, r, row.radius)
		lo, hi := level_band(row.level)
		testing.expect_value(t, y0, lo)
		testing.expect_value(t, y1, hi)
		testing.expect_value(t, vec2_length(vec2_sub(c, f.pos)), row.reach)
		f.state_frame = row.startup + row.active - 1 // first frame after the window
		_, _, _, _, ok2 := attack_volume(f)
		testing.expectf(t, !ok2, "%v: still live after its active frames", move)
	}
}

// Interrupting: a hit during the rise (Wake_Backdash startup) or a wake kick cancels it like any state.
@(test)
test_wake_happy_hit_interrupts_wake_backdash_and_wake_kicks :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Wake_Backdash, .Wake_Low_Kick, .Toe_Kick}) {
		s: Game_State
		duel_init(&s)
		d := &s.fighters[1]
		enter_state(d, st)
		d.kd_orient = i32(Fighter_State.FUFA)
		d.kd_stay = GROUNDED_MAX_FRAMES
		inject_attack(&s.fighters[0], ROW_LOW) // the low (a Mid / High passes over the low startup volume)
		step(&s, {{}, {}})
		testing.expectf(t, d.state == .Hit_Stun, "%v was not interrupted: %v", st, d.state)
		testing.expect_value(t, d.atk, 0)
		testing.expect_value(t, d.kd_orient, i32(0)) // left the chain
		testing.expect_value(t, d.kd_stay, i32(0))
	}
}

// ---------------------------------------------------------------- lockouts

// Button spam on the ground never starts a normal-table Attack straight out of a grounded / roll / wake state.
@(test)
test_wake_sad_spam_on_the_ground_never_starts_a_normal_attack :: proc(t: ^testing.T) {
	for st in WK_ORIENTS {
		for idx in 0 ..< 2 {
			s := wk_lie(idx, st)
			r := rng_seed(u64(500 + int(st) * 2 + idx))
			for i in 0 ..< 300 {
				prev := s.fighters[idx].state
				step(&s, {transmute(Input)(u16(su_rand(&r)) & ALL_BUTTONS_MASK), transmute(Input)(u16(su_rand(&r)) & ALL_BUTTONS_MASK)})
				if msg := check_invariants(&s, i + 1); msg != "" {
					su_fail(t, msg, u64(st), i, &s)
					return
				}
				// (a move that ENDS hands over to the ground rules the same step, so a buffered press may start an Attack then: normal buffer)
				testing.expectf(t, !(s.fighters[idx].state == .Attack && (prev == .Air_Hit || prev == .Kd_Bounce || is_grounded_state(prev))), "step %d: a normal Attack started from %v", i, prev)
			}
		}
	}
}

// ---------------------------------------------------------------- state-table priority is documented

@(test)
test_wake_happy_wake_rules_match_documented_priority :: proc(t: ^testing.T) {
	rules := wake_rules()
	names := make([]string, len(rules))
	defer delete(names)
	for r, i in rules {
		names[i] = r.name
		testing.expectf(t, r.applies != nil && r.run != nil, "rule %s has a nil proc", r.name)
	}
	expect_in_doc_in_order(t, "wake rules", names[:])
}

// The attack table rows of the wake moves are in the documented table (combat.md).
@(test)
test_wake_happy_attack_rows_documented_in_combat_doc :: proc(t: ^testing.T) {
	rows := ATTACKS
	names: [len(ATTACKS)]string
	for r, i in rows {
		names[i] = r.name[strings.index_byte(r.name, ' ') + 1:] // "1 Jab" -> "Jab": the combat.md table has the id in its own column
	}
	expect_in_doc_in_order(t, "attack rows", names[:], COMBAT_DOC, "| ", " |")
}

// ---------------------------------------------------------------- POISON / ZERO

@(test)
test_wake_poison_wake_attack_rows_are_forced_by_the_state :: proc(t: ^testing.T) {
	for move in WK_ATK_STATES {
		for bad in ([?]i32{min(i32), -1, 0, 1, 4, 5, 8, 9, 99, max(i32)}) {
			s := wk_lie(0, .FUFA, FIXED_ONE * 3)
			enter_state(&s.fighters[0], move)
			s.fighters[0].atk = bad
			s.fighters[0].has_hit = bad
			step(&s, {{}, {}})
			f := &s.fighters[0]
			testing.expectf(t, f.state == move && f.atk == wake_attack_id(move), "%v atk=%d -> state %v atk %d", move, bad, f.state, f.atk)
			testing.expect(t, f.has_hit == 0 || f.has_hit == 1, "has_hit unclamped")
		}
	}
	// an Attack with a wake row id is meaningless: it ends
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], ROW_ABS)
	s.fighters[0].atk = 7
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_wake_poison_no_tech_flag_only_lives_in_air_hit_and_bounce :: proc(t: ^testing.T) {
	for st in Fighter_State {
		s: Game_State
		duel_init(&s)
		f := &s.fighters[1]
		f.state = st
		f.kd_orient = i32(Fighter_State.FUFA) | KD_NO_TECH
		f.kd_stay = 30
		step(&s, {{}, {}})
		o := s.fighters[1].kd_orient
		if s.fighters[1].state == .Air_Hit || s.fighters[1].state == .Kd_Bounce {
			testing.expectf(t, o == i32(Fighter_State.FUFA) | KD_NO_TECH, "%v lost its flag", st)
		} else if is_knockdown_state(s.fighters[1].state) {
			testing.expectf(t, o & KD_NO_TECH == 0, "%v kept the flag (%d)", s.fighters[1].state, o)
		} else {
			testing.expectf(t, o == 0, "%v kept kd_orient %d", s.fighters[1].state, o)
		}
	}
}

// Every new state, whatever its counters hold, ends in a bounded number of idle steps.
@(test)
test_wake_poison_every_new_state_has_a_finite_bound :: proc(t: ^testing.T) {
	news := [?]Fighter_State{.Wake_Crouch, .Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll,
		.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick}
	for st in news {
		for sf in ([?]i32{min(i32), STATE_FRAME_FLOOR, 0, 5, 1000, max(i32)}) {
			for orient in ([?]i32{min(i32), 0, 3, i32(Fighter_State.FDFA), 9999, max(i32)}) {
				s: Game_State
				duel_init(&s)
				f := &s.fighters[1]
				f.state = st
				f.state_frame = sf
				f.kd_orient = orient
				f.kd_stay = KD_STAY_DEBUG_FRAMES
				n := 0
				for is_knockdown_state(s.fighters[1].state) && n < 400 {
					step(&s, {{}, {}})
					n += 1
					if msg := check_invariants(&s, -1); msg != "" {
						testing.expectf(t, false, "%v sf=%d o=%d: %s", st, sf, orient, msg)
						return
					}
				}
				testing.expectf(t, !is_knockdown_state(s.fighters[1].state), "%v sf=%d o=%d never finished (%v)", st, sf, orient, s.fighters[1].state)
				testing.expect_value(t, s.fighters[1].kd_orient, i32(0))
			}
		}
	}
}

@(test)
test_wake_zero_value_fighter_in_each_new_state :: proc(t: ^testing.T) {
	news := [?]Fighter_State{.Wake_Crouch, .Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll,
		.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick}
	for st in news {
		s: Game_State
		for &f in s.fighters {
			f = Fighter{state = st}
		}
		s.fighters[0].pos = {fixed_neg(FIXED_ONE), 0}
		s.fighters[1].pos = {FIXED_ONE, 0}
		s.fighters[0].face = {FIXED_ONE, 0}
		s.fighters[1].face = {fixed_neg(FIXED_ONE), 0}
		for i in 0 ..< 200 {
			step(&s, {{}, {}})
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, u64(st), i, &s)
				return
			}
		}
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	}
}

// ---------------------------------------------------------------- CHAOS

// The fuzzer, plus scripted wake patterns (long f / b holds, b,b, 1, d+1, u,u, d,d, kicks with directions, 3+4 chords).
Wk_Fuzz :: struct {
	fz:  [2]Fuzzer,
	q:   [2][40]Input,
	n:   [2]int,
	i:   [2]int,
}

wk_fuzz_new :: proc() -> (w: Wk_Fuzz) {
	w.fz = atk_fuzz_pair()
	return
}

wk_fz_push :: proc(w: ^Wk_Fuzz, k: int, inp: Input, n := 1) {
	for _ in 0 ..< n {
		if w.n[k] < len(w.q[k]) {
			w.q[k][w.n[k]] = inp
			w.n[k] += 1
		}
	}
}

wk_fuzz_inputs :: proc(w: ^Wk_Fuzz, r: ^Rng, i: int) -> (in2: [2]Input) {
	for k in 0 ..< 2 {
		if w.i[k] >= w.n[k] {
			w.i[k], w.n[k] = 0, 0
			back: Input = k == 0 ? Input{.Left} : Input{.Right}
			fwd: Input = k == 0 ? Input{.Right} : Input{.Left}
			switch su_below(r, 24) {
			case 0 ..< 3:
				wk_fz_push(w, k, back, 1 + su_below(r, 2))
				wk_fz_push(w, k, {}, 1 + su_below(r, 3))
				wk_fz_push(w, k, back, 1 + su_below(r, 16)) // b,b: tapped = Roll_B, held = Wake_Backdash
			case 3 ..< 6:
				wk_fz_push(w, k, fwd, 1 + su_below(r, 2))
				wk_fz_push(w, k, {}, 1 + su_below(r, 3))
				wk_fz_push(w, k, fwd, 1 + su_below(r, 30)) // f,f: Roll_F (a long hold chains)
			case 6 ..< 8:
				wk_fz_push(w, k, back)
				wk_fz_push(w, k, {}, 1 + su_below(r, 4))
				wk_fz_push(w, k, back, 1 + su_below(r, 3))
			case 8:
				wk_fz_push(w, k, {.B1})
			case 9:
				wk_fz_push(w, k, {.B1, .Down})
			case 10:
				wk_fz_push(w, k, {.Up})
				wk_fz_push(w, k, {}, 1 + su_below(r, 5))
				wk_fz_push(w, k, {.Up})
			case 11:
				wk_fz_push(w, k, {.B1, .Down})
				wk_fz_push(w, k, {}, 1 + su_below(r, 5))
				wk_fz_push(w, k, {.B1, .Down})
			case 12:
				wk_fz_push(w, k, {.B3}, 2)
			case 13:
				wk_fz_push(w, k, {.B4}, 2)
			case 14:
				wk_fz_push(w, k, back + Input{.B3, .B4}, 3)
			case 15:
				wk_fz_push(w, k, fwd + Input{.B3, .B4}, 3)
			case 16:
				wk_fz_push(w, k, Input{.B3, .Down}, 3)
			case 17:
				wk_fz_push(w, k, {.Up}, 10 + su_below(r, 40))
			case 18:
				wk_fz_push(w, k, Input{.B4, .Down}, 3)
			case 19:
				wk_fz_push(w, k, Input{.B1, .Down}, 2)
			case:
				// plain fuzz
			}
		}
		if w.i[k] < w.n[k] {
			in2[k] = w.q[k][w.i[k]]
			w.i[k] += 1
		} else {
			in2[k] = fz_next(&w.fz[k], r)
		}
	}
	if i % 43 == 7 {in2[0] = ABS_PAD_P1}
	if i % 59 == 11 {in2[1] = mirror(ABS_PAD_P1)}
	return
}

WK_NEW_STATES :: bit_set[Fighter_State]{
	.Wake_Crouch, .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll,
	.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick,
}

@(test)
test_wake_chaos_invariants_and_every_new_state_reachable :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	os := WK_ORIENTS
	for sd in 0 ..< chaos_seeds(6) {
		seed := u64(11000 + sd)
		r := rng_seed(seed)
		fz := wk_fuzz_new()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 70 == 33 {force_knockdown(&s, su_below(&r, 2), os[su_below(&r, 4)])}
			step(&s, wk_fuzz_inputs(&fz, &r, i))
			seen += {s.fighters[0].state, s.fighters[1].state}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	testing.expectf(t, seen >= WK_NEW_STATES, "wake fuzz never reached %v", WK_NEW_STATES - seen)
}

// Mirrored inputs give mirrored results with wake moves in the stream.
@(test)
test_wake_chaos_mirror_symmetry :: proc(t: ^testing.T) {
	os := WK_ORIENTS
	for sd in 0 ..< chaos_seeds() {
		seed := u64(11100 + sd)
		r := rng_seed(seed)
		fz: Fuzzer
		fz.attacks = true
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 70 == 33 {
				o := os[su_below(&r, 4)]
				force_knockdown(&s, 0, o)
				force_knockdown(&s, 1, o)
			}
			a := fz_next(&fz, &r)
			switch su_below(&r, 40) {
			case 0:
				a += {.B1}
			case 1:
				a += {.B3}
			case 2:
				a += {.B4}
			case 3:
				a += {.B3, .B4, .Left}
			case 4:
				a += {.B3, .Down}
			}
			step(&s, {a, mirror(a)})
			p1, p2 := &s.fighters[0], &s.fighters[1]
			same := p2.pos.x == fixed_neg(p1.pos.x) && p2.pos.z == p1.pos.z && p1.state == p2.state && p1.y == p2.y
			same &&= p1.state_frame == p2.state_frame && p1.kd_orient == p2.kd_orient && p1.kd_stay == p2.kd_stay && p1.atk == p2.atk
			if !same {
				su_fail(t, "wake mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}

// Forced knockdowns of both fighters + fuzz: the pushbox never breaks, nobody leaves the arena (invariants), and
// roll states keep the 0.90 m minimum (checked inside check_invariants every frame).
@(test)
test_wake_chaos_forced_knockdowns_with_wake_inputs :: proc(t: ^testing.T) {
	os := WK_ORIENTS
	rolled := 0
	for sd in 0 ..< chaos_seeds() {
		seed := u64(11200 + sd)
		r := rng_seed(seed)
		fz := wk_fuzz_new()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 55 == 20 {force_knockdown(&s, su_below(&r, 2), os[su_below(&r, 4)])}
			step(&s, wk_fuzz_inputs(&fz, &r, i))
			for k in 0 ..< 2 {
				if s.fighters[k].state in (bit_set[Fighter_State]{.Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R}) {rolled += 1}
			}
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	testing.expect(t, rolled > 0, "no roll in the whole fuzz")
}

// ---------------------------------------------------------------- SYNC

// Rolls and wake moves in the rewound window: restore a snapshot inside / before them and replay.
@(test)
test_wake_sync_rollback_with_a_roll_in_the_window :: proc(t: ^testing.T) {
	os := WK_ORIENTS
	for sd in 0 ..< 6 {
		seed := u64(11300 + sd)
		r := rng_seed(seed)
		fz := wk_fuzz_new()
		N :: 900
		inputs: [N][2]Input
		force: [N]int // -1 none, else idx*4+orientation
		for i in 0 ..< N {
			inputs[i] = wk_fuzz_inputs(&fz, &r, i)
			force[i] = -1
			if i % 70 == 33 {force[i] = su_below(&r, 2) * 4 + su_below(&r, 4)}
		}
		s: Game_State
		init(&s)
		hashes: [N + 1]u64
		snaps := make([]Game_State, N + 1, context.temp_allocator)
		first := -1
		hashes[0] = state_hash(&s)
		snaps[0] = s
		for i in 0 ..< N {
			if force[i] >= 0 {force_knockdown(&s, force[i] / 4, os[force[i] % 4])}
			step(&s, inputs[i])
			hashes[i + 1] = state_hash(&s)
			snaps[i + 1] = s
			rolling := bit_set[Fighter_State]{.Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Wake_Backdash}
			if first < 0 && (s.fighters[0].state in rolling || s.fighters[1].state in rolling) {first = i}
		}
		if first < 0 {continue}
		for off in ([?]int{-6, -1, 0, 3, 9, 17}) {
			at := clamp(first + off, 0, N - 1)
			w := snaps[at]
			for i in at ..< N {
				if force[i] >= 0 {force_knockdown(&w, force[i] / 4, os[force[i] % 4])}
				step(&w, inputs[i])
			}
			testing.expectf(t, state_hash(&w) == hashes[N], "seed %d: restore at %d (first roll %d) diverged", seed, at, first)
		}
	}
}

// Same inputs, same hash: the wake moves are a pure function of (state, input).
@(test)
test_wake_sync_deterministic_replay_of_every_getting_up_input :: proc(t: ^testing.T) {
	scripts := [?]Input{KU, KD, FWD, BACK, {.B1}, {.B3}, {.B4}, {.B1, .Down}, DB, {.B3, .Down}, {.B3, .B4, .Left}}
	for st in WK_ORIENTS {
		for sc in scripts {
			a := wk_lie(1, st)
			b := wk_lie(1, st)
			for i in 0 ..< 120 {
				inp := i < 20 ? sc : Input{}
				wk_step(&a, 1, inp)
				wk_step(&b, 1, inp)
			}
			testing.expectf(t, state_hash(&a) == state_hash(&b), "%v %v diverged", st, sc)
		}
	}
}

// ---------------------------------------------------------------- end-of-recovery rule (one shared helper)

// A held key is read only on the last frame of the chain: b -> Guard, d/b -> Crouch_Block, d -> Crouch (through the
// ground rules, no dead Neutral frame), nothing -> Neutral. The key is held for the WHOLE move (DURING the roll
// frames it does nothing), from the first frame of `want` on.
Wk_End :: struct {
	name:  string,
	want:  Fighter_State, // the move that must be reached
	entry: [3]Input, // P1-style script, repeated per entry_n
	reps:  [3]int,
}

@(test)
test_wake_happy_end_of_recovery_rule_for_every_roll_and_rise :: proc(t: ^testing.T) {
	chain := bit_set[Fighter_State]{.Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Stand, .Wake_Crouch, .Wake_Backdash}
	cases := [?]Wk_End {
		{"u tap", .Side_Roll_L, {KU, {}, {}}, {1, 0, 0}},
		{"d", .Wake_Crouch, {KD, {}, {}}, {1, 0, 0}},
		{"u/f", .Roll_FL, {Input{.Up, .Right}, {}, {}}, {1, 0, 0}},
		{"d/f", .Roll_FR, {Input{.Down, .Right}, {}, {}}, {1, 0, 0}},
		{"d/b", .Wake_Crouch, {DB, {}, {}}, {1, 0, 0}},
		{"f tap", .Roll_F, {Input{.Right}, {}, {}}, {1, 0, 0}},
		{"b tap", .Roll_B, {Input{.Left}, {}, {}}, {1, 0, 0}},
		{"1", .Side_Roll_L, {Input{.B1}, {}, {}}, {1, 0, 0}},
		{"d+1", .Side_Roll_R, {Input{.Down, .B1}, {}, {}}, {1, 0, 0}},
		{"b,b held", .Wake_Backdash, {Input{.Left}, {}, Input{.Left}}, {1, 1, 8}},
	}
	holds := [?]Input{Input{.Left}, DB, KD, {}}
	for c in cases {
		for st in WK_ORIENTS {
			for idx in 0 ..< 2 {
				for h in holds {
					s := wk_lie(idx, st)
					for k in 0 ..< 3 {
						for _ in 0 ..< c.reps[k] {
							wk_step(&s, idx, c.entry[k])
						}
					}
					for i in 0 ..< 80 {
						if s.fighters[idx].state == c.want {break}
						wk_step(&s, idx, {})
						testing.expectf(t, i < 79, "%s: %v never reached", c.name, c.want)
					}
					// hold from the first frame of the move on, until the chain is over
					end := Fighter_State.Neutral
					for i in 0 ..< 200 {
						wk_step(&s, idx, h)
						if s.fighters[idx].state not_in chain {
							end = s.fighters[idx].state
							break
						}
						testing.expectf(t, i < 199, "%s: never ended", c.name)
					}
					want: Fighter_State
					switch h {
					case Input{.Left}:
						want = .Guard
					case DB:
						want = .Crouch_Block
					case KD:
						want = .Crouch
					case:
						want = .Neutral
					}
					testing.expectf(t, end == want, "P%d %v %s hold %v: ends in %v, want %v", idx + 1, st, c.name, h, end, want)
				}
			}
		}
	}
}

@(test)
test_wake_happy_end_of_recovery_rule_for_tech_rolls :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for tech in 0 ..< 3 { // L, R, quick back roll
			for h in ([?]Input{Input{.Left}, DB, KD, {}}) {
				s: Game_State
				init(&s)
				update_facing(&s)
				force_knockdown(&s, idx, .FUFT)
				for s.fighters[idx].state != .Kd_Bounce {
					wk_step(&s, idx, {})
				}
				press: Input = tech == 0 ? Input{.B1} : (tech == 1 ? Input{.B3} : Input{.Left})
				wk_step(&s, idx, press)
				want_move: Fighter_State = tech == 0 ? .Tech_Roll_L : (tech == 1 ? .Tech_Roll_R : .Quick_Back_Roll)
				testing.expectf(t, s.fighters[idx].state == want_move, "tech %d: %v", tech, s.fighters[idx].state)
				end := Fighter_State.Neutral
				for i in 0 ..< 60 {
					wk_step(&s, idx, h)
					if s.fighters[idx].state != want_move {
						end = s.fighters[idx].state
						break
					}
					testing.expect(t, i < 59)
				}
				want: Fighter_State
				switch h {
				case Input{.Left}:
					want = .Guard
				case DB:
					want = .Crouch_Block
				case KD:
					want = tech == 2 ? .Guard : .Crouch
				case:
					want = tech == 2 ? .Guard : .Neutral
				}
				testing.expectf(t, end == want, "P%d tech %d hold %v: ends in %v, want %v", idx + 1, tech, h, end, want)
			}
		}
	}
}
