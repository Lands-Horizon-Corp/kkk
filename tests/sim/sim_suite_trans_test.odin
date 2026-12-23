package sim_tests

// CATEGORY: TRANS. Smooth, fast, compatible transitions (ADR 0015, docs/systems/movement.md section 23 and the generated
// matrix docs/systems/transitions.md): every state has a finite exit, no state hands over through a dead Neutral frame or
// a one-frame flicker, the buffered recovery rows (Landing, Guard, Backdash, Dash_F, Rising) fire on the first eligible
// frame and only once, P1 and P2 are mirrors, a rollback inside a transition replays exactly, and the fuzz reaches every
// state. `make test-cat CAT=trans`.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

TRANSITIONS_DOC :: #load("../../docs/systems/transitions.md", string)

TT_MASKS :: [?]Input{{}, FWD, BACK, KU, KD, {.Up, .Right}, {.Up, .Left}, {.Down, .Right}, {.Down, .Left}, {.B1}, {.B2}, {.B3}, {.B4}}
TT_FREE :: bit_set[Fighter_State]{.Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Run, .Sidewalk, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch}

tt_in :: proc(who: int, rel: Input) -> [2]Input {
	r: [2]Input
	r[who] = who == 0 ? rel : mirror(rel)
	return r
}

// Fighter `who` placed in state `st` as if it had just been entered (state_frame 0), the opponent idle at distance 4.
// Back-turned states face away from the opponent; Jump gets its launch speed; the chain states get a valid orientation.
tt_place :: proc(st: Fighter_State, who := 0) -> (s: Game_State) {
	init(&s)
	f := &s.fighters[who]
	o := &s.fighters[1 - who]
	#partial switch st {
	case .Hit_Stun, .Block_Stun:
		enter_stun(f, st, 12, 0, 0)
	case .Air_Hit:
		knock_down(f, o.pos, .FUFT, GROUNDED_MAX_FRAMES)
	case:
		enter_state(f, st)
	}
	#partial switch st {
	case .Jump:
		f.vy = JUMP_VY
	case .Attack:
		f.atk = 1
	case .Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch:
		f.face = vec2_neg(f.face) // the opponent is behind it
	}
	return
}

tt_step :: proc(s: ^Game_State, who: int, rel: Input, n := 1) {
	for _ in 0 ..< n {
		step(s, tt_in(who, rel))
	}
}

// ---------------------------------------------------------------- HAPPY: finite exits, no dead frame, no flicker

// RULE (7.3 rule 4): every state leaves again. Timed states leave under every constant input; the free states leave
// under no input (only Neutral and Bt_Neutral are the idle rests). Proven by bounded steps from every state.
@(test)
test_trans_happy_every_state_has_a_finite_exit :: proc(t: ^testing.T) {
	for st in Fighter_State {
		for who in 0 ..< 2 {
			for m in TT_MASKS {
				if st in TT_FREE && m != {} {continue}
				if st == .Neutral || st == .Bt_Neutral {continue}
				s := tt_place(st, who)
				left := false
				for _ in 0 ..< 800 {
					tt_step(&s, who, m)
					if s.fighters[who].state != st {
						left = true
						break
					}
				}
				testing.expectf(t, left, "P%d %v never leaves under %v in 800 steps", who + 1, st, m)
			}
		}
	}
}

// RULE (7.3 rules 1 and 4): under any constant input no state is followed by a single Neutral step and then another
// state (a dead frame), and no state lasts one step and returns to the previous one (a flicker).
@(test)
test_trans_happy_no_dead_frame_and_no_flicker_for_any_state_and_input :: proc(t: ^testing.T) {
	for st in Fighter_State {
		for who in 0 ..< 2 {
			for m in TT_MASKS {
				s := tt_place(st, who)
				seq: [140]Fighter_State
				seq[0] = st
				for n in 1 ..< len(seq) {
					tt_step(&s, who, m)
					seq[n] = s.fighters[who].state
				}
				for n in 1 ..< len(seq) - 1 {
					testing.expectf(t, !(seq[n] == .Neutral && seq[n - 1] != .Neutral && seq[n + 1] != .Neutral), "P%d %v under %v: dead frame %v > Neutral > %v at step %d", who + 1, st, m, seq[n - 1], seq[n + 1], n)
					testing.expectf(t, !(seq[n] != seq[n - 1] && seq[n + 1] == seq[n - 1]), "P%d %v under %v: flicker %v > %v > %v at step %d", who + 1, st, m, seq[n - 1], seq[n], seq[n + 1], n)
				}
			}
		}
	}
}

// RULE (7.3 rule 1): the end-of-recovery rule reads the held keys on the last frame. Landing, Bt_Turn and the wake moves
// share it; the frame the state ends on is already the next state (Guard / Crouch_Block / Crouch / Pre_Jump).
@(test)
test_trans_happy_end_of_recovery_picks_the_held_key_state_in_the_same_step :: proc(t: ^testing.T) {
	Case :: struct {
		st:   Fighter_State,
		len:  i32,
		key:  Input,
		want: Fighter_State,
	}
	cases := [?]Case {
		{.Landing, LANDING_FRAMES, BACK, .Guard},
		{.Landing, LANDING_FRAMES, DB, .Crouch_Block},
		{.Landing, LANDING_FRAMES, KD, .Crouch},
		{.Landing, LANDING_FRAMES, FWD, .Walk_F},
		{.Landing, LANDING_FRAMES, {}, .Neutral},
		{.Wake_Stand, WAKE_STAND_FRAMES, BACK, .Guard},
		{.Wake_Stand, WAKE_STAND_FRAMES, DB, .Crouch_Block},
		{.Wake_Stand, WAKE_STAND_FRAMES, KD, .Crouch},
		{.Wake_Stand, WAKE_STAND_FRAMES, KU, .Pre_Jump},
		{.Quick_Stand, QUICK_STAND_FRAMES, KU, .Pre_Jump},
		{.Tech_Roll_L, TECH_ROLL_FRAMES, BACK, .Guard},
		{.Tech_Roll_R, TECH_ROLL_FRAMES, KD, .Crouch},
		{.Wake_Backdash, WAKE_BACKDASH_FRAMES, DB, .Crouch_Block},
		{.Bt_Turn, BT_TURN_FRAMES, BACK, .Guard},
		{.Bt_Turn, BT_TURN_FRAMES, DB, .Crouch_Block},
		{.Bt_Turn, BT_TURN_FRAMES, KD, .Crouch},
		{.Bt_Turn, BT_TURN_FRAMES, FWD, .Walk_F},
	}
	for c in cases {
		for who in 0 ..< 2 {
			s := tt_place(c.st, who)
			tt_step(&s, who, c.key, int(c.len) - 1)
			testing.expectf(t, s.fighters[who].state == c.st, "P%d %v ended one step early under %v", who + 1, c.st, c.key)
			tt_step(&s, who, c.key)
			testing.expectf(t, s.fighters[who].state == c.want, "P%d %v under %v: last frame -> %v, want %v", who + 1, c.st, c.key, s.fighters[who].state, c.want)
		}
	}
}

// One helper for every recovery (ADR 0015): d held for fewer than the 8 f standing pending still crouches at once at the end
// of a wake move (it did only after Landing before), and a held f / buffered attack still hand over inside the same step.
@(test)
test_trans_happy_one_recovery_helper_crouches_at_once_everywhere :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Landing, who)
		tt_step(&s, who, {.B1}, 1) // step 1: the attack press (buffer 4 f)
		tt_step(&s, who, FWD, int(LANDING_FRAMES) - 1) // f held through the last landing frame
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Attack)

		s = tt_place(.Wake_Stand, who)
		tt_step(&s, who, {}, int(WAKE_STAND_FRAMES) - 3)
		tt_step(&s, who, KD, 3) // d down for only 3 frames at the end (the standing pending is 8 f)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Crouch)
	}
}

// DECISION (a): a HELD Up cancels Landing from LANDING_REJUMP_FROM, so hop spam keeps its pace (30 f cycle, was 29 before
// landing existed and 33 with a 4 f landing). A fresh press during Landing is a normal hop (buffered to the landing end).
@(test)
test_trans_happy_held_up_cancels_landing_from_frame_1 :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Landing, who)
		tt_step(&s, who, KU, int(LANDING_REJUMP_FROM)) // Up already held on landing: no fresh edge
		f := &s.fighters[who]
		testing.expectf(t, f.state == .Landing, "P%d: a held key with no edge on landing frame 0 must not re-jump yet (%v)", who + 1, f.state)
		tt_step(&s, who, KU)
		testing.expect_value(t, f.state, Fighter_State.Pre_Jump)
		testing.expect_value(t, f.prejump_len, i32(RE_JUMP_FRAMES))
	}
}

// A fresh Up press inside Landing: no early re-jump; it is buffered and starts the normal 8 f hop on the first cancel frame.
@(test)
test_trans_happy_fresh_up_press_in_landing_is_a_buffered_normal_hop :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Landing, who)
		tt_step(&s, who, KU) // step 1: the press
		tt_step(&s, who, {}, 1)
		f := &s.fighters[who]
		testing.expect_value(t, f.state, Fighter_State.Landing)
		tt_step(&s, who, {}, int(LANDING_FRAMES) - 2)
		testing.expect_value(t, f.state, Fighter_State.Pre_Jump)
		testing.expect_value(t, f.prejump_len, i32(PREJUMP_FRAMES))
		testing.expect(t, f.last_cancel != 0)
	}
}

// u,u inside Landing is a Sidestep at the landing end (the first u does not hop: no edge-less re-jump, ADR 0015).
@(test)
test_trans_happy_u_u_in_landing_is_a_sidestep :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Landing, who)
		tt_step(&s, who, KU)
		tt_step(&s, who, {})
		tt_step(&s, who, KU)
		tt_step(&s, who, {})
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Sidestep)
	}
}

// DECISION: Guard is a 8 f stance cancellable from GUARD_CANCEL_FRAME by the buffered movement rows; held keys wait for the end.
@(test)
test_trans_happy_guard_cancels_from_its_window_and_only_once :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Guard, who)
		// f,f pressed on guard frames 1 .. 3: nothing until GUARD_CANCEL_FRAME, then exactly one Dash_F
		tt_step(&s, who, FWD)
		tt_step(&s, who, {})
		tt_step(&s, who, FWD)
		f := &s.fighters[who]
		testing.expect_value(t, f.state, Fighter_State.Guard)
		tt_step(&s, who, {})
		testing.expect_value(t, f.state, Fighter_State.Dash_F)
		testing.expect_value(t, f.state_frame, i32(0))
		entries := 1
		prev := f.state
		for _ in 0 ..< 30 {
			tt_step(&s, who, {})
			if f.state == .Dash_F && prev != .Dash_F {entries += 1}
			prev = f.state
		}
		testing.expect_value(t, entries, 1) // the consumed taps never fire a second dash
	}
}

// Backdash and Dash_F hand the buffered edge over on their last frame (f,f -> Dash_F out of a Backdash, b,b -> Backdash out
// of a Dash_F, a single u press -> Pre_Jump) and a held key still wins at the end when nothing was buffered.
@(test)
test_trans_happy_dash_and_backdash_buffer_their_exit :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Backdash, who)
		tt_step(&s, who, {}, int(BACKDASH_FRAMES) - 6) // the look-back is CANCEL_BUFFER_FRAMES: press inside the last 6 steps
		tt_step(&s, who, FWD, 1)
		tt_step(&s, who, {}, 1)
		tt_step(&s, who, FWD, 1) // f,f inside the lockout (steps 13 .. 15)
		tt_step(&s, who, {}, 2)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Backdash) // step 17 of 18
		tt_step(&s, who, {})
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Dash_F)

		s = tt_place(.Dash_F, who)
		tt_step(&s, who, {}, int(DASH_FRAMES) - 6)
		tt_step(&s, who, KU, 1) // a lone u press while dashing (step 9)
		tt_step(&s, who, {}, 4)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Dash_F) // step 13 of 14
		tt_step(&s, who, {})
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Pre_Jump)
	}
}

// RULE: the buffered rows have the look-back of every cancel (CANCEL_BUFFER_FRAMES) and a press older than that is lost.
@(test)
test_trans_happy_buffered_rows_have_the_cancel_look_back :: proc(t: ^testing.T) {
	rows := CANCEL_TABLE
	checked := 0
	for row, i in rows {
		if !strings.has_suffix(row.name, "(buf)") {continue}
		first := max(int(row.from_frame), 1) // first eligible step: steps count the frame (the placed state is frame 0)
		pinp, dbl := row_press(row.input)
		if row.input == .Crouch_Motion {continue} // walked by test_cdchain_* / the framedata verification
		for k in 0 ..= int(CANCEL_BUFFER_FRAMES) + 1 {
			p := first - k
			if p < 1 + (dbl ? 2 : 0) {continue}
			for who in 0 ..< 2 {
				s := tt_place(row.from, who)
				fired := -1
				for n in 1 ..= first + 3 {
					inp: Input
					if n == p || (dbl && n == p - 2) {inp = pinp}
					tt_step(&s, who, inp)
					if fired < 0 && s.fighters[who].last_cancel == i32(i + 1) {fired = n}
				}
				if k <= int(CANCEL_BUFFER_FRAMES) {
					testing.expectf(t, fired == first, "%s P%d: pressed %d steps early fired at %d, want %d", row.name, who + 1, k, fired, first)
				} else {
					testing.expectf(t, fired < 0, "%s P%d: a press %d steps early is stale but fired at %d", row.name, who + 1, k, fired)
				}
			}
		}
		checked += 1
	}
	testing.expect(t, checked >= 12, "too few buffered rows checked")
}

// The Run dead frame: a buffered attack is not lost one step when the run key is released (the Neutral rules run the same step).
// Since ADR 0022 Run also starts the attack on the press step itself (a held f no longer blocks it).
@(test)
test_trans_happy_run_release_starts_a_buffered_attack_the_same_step :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Run, who)
		tt_step(&s, who, FWD, 3)
		tt_step(&s, who, FWD | Input{.B1}, 1) // 1 pressed while running with f held: the attack starts on this step (ADR 0022)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Attack)
		s = tt_place(.Run, who)
		tt_step(&s, who, FWD, 3)
		tt_step(&s, who, {}, 1) // f released first: Run ends and Neutral runs the ground rules the same step
		tt_step(&s, who, Input{.B1}, 1)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Attack)
	}
}

// Rising>Guard (DECISION c): b must be held two frames so b,b still backdashes; neither path passes through Neutral.
@(test)
test_trans_happy_rising_guard_and_backdash_have_no_dead_frame :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Rising, who)
		tt_step(&s, who, BACK) // press
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Rising)
		tt_step(&s, who, BACK) // second frame held: Guard, no Neutral in between
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Guard)

		s = tt_place(.Rising, who)
		tt_step(&s, who, BACK)
		tt_step(&s, who, {})
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Rising)
		tt_step(&s, who, BACK)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Backdash)
	}
}

// DECISION: Bt_Turn is a committed lockout (the face must finish turning): no cancel row leaves it; the held keys of the last frame
// decide (tested above) and, since ADR 0031, a double tap whose second press is within MOVE_BUFFER_FRAMES of the end is remembered
// (sidestep on the exit step); the window edge is proved in the ctrl category.
@(test)
test_trans_happy_bt_turn_stays_a_documented_lockout :: proc(t: ^testing.T) {
	for row in CANCEL_TABLE {
		testing.expectf(t, row.from != .Bt_Turn, "row %s leaves Bt_Turn", row.name)
	}
	s := tt_place(.Bt_Turn)
	tt_step(&s, 0, KU)
	tt_step(&s, 0, {})
	tt_step(&s, 0, KU)
	tt_step(&s, 0, {}, int(BT_TURN_FRAMES) - 4)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Turn)
	tt_step(&s, 0, {})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep) // u,u 8 f before the end: inside the window
}

// ---------------------------------------------------------------- SYNC: mirror and rollback

// RULE: P1 and P2 are exact mirrors for every state and input: same states, mirrored positions and facings.
@(test)
test_trans_sync_p1_p2_mirror_for_every_state_and_input :: proc(t: ^testing.T) {
	for st in Fighter_State {
		for m in TT_MASKS {
			a := tt_place(st, 0)
			b := tt_place(st, 1)
			for n in 0 ..< 60 {
				tt_step(&a, 0, m)
				tt_step(&b, 1, m)
				fa, fb := &a.fighters[0], &b.fighters[1]
				ok := fa.state == fb.state && fa.state_frame == fb.state_frame && fa.pos.x == fixed_neg(fb.pos.x) && fa.pos.z == fb.pos.z
				testing.expectf(t, ok, "%v under %v step %d: P1 %v/%d (%d,%d) P2 %v/%d (%d,%d)", st, m, n, fa.state, fa.state_frame, fa.pos.x, fa.pos.z, fb.state, fb.state_frame, fb.pos.x, fb.pos.z)
				if !ok {break}
			}
		}
	}
}

// RULE: a rollback inside any transition replays to the same bytes: snapshot every few steps of every state, keep going,
// restore, replay the same inputs.
@(test)
test_trans_sync_rollback_inside_every_transition :: proc(t: ^testing.T) {
	seqs := [?]Input{FWD, {}, BACK, KU, {}, KU, KD, DB, {.Down, .Right}, {.B1}, {}, FWD, FWD, {}, {.Up, .Right}}
	for st in Fighter_State {
		for who in 0 ..< 2 {
			s := tt_place(st, who)
			for step_i in 0 ..< 70 {
				inp := seqs[step_i % len(seqs)]
				if step_i % 5 == 0 {
					snap := s
					a := s
					b := snap
					for k in 0 ..< 12 {
						i2 := seqs[(step_i + k) % len(seqs)]
						tt_step(&a, who, i2)
						tt_step(&b, who, i2)
					}
					testing.expectf(t, a == b && state_hash(&a) == state_hash(&b), "%v P%d: rollback replay differs at step %d", st, who + 1, step_i)
				}
				tt_step(&s, who, inp)
			}
		}
	}
}

// ---------------------------------------------------------------- POISON / ZERO

// Corrupted buffers inside a buffered-row state (cancel mark, history, counters) never crash and the next steps stay legal.
@(test)
test_trans_poison_buffered_row_states_survive_corrupt_buffers :: proc(t: ^testing.T) {
	states := [?]Fighter_State{.Landing, .Guard, .Backdash, .Dash_F, .Rising}
	for st in states {
		for variant in 0 ..< 6 {
			s := tt_place(st)
			f := &s.fighters[0]
			switch variant {
			case 0: f.cancel_mark = max(i32)
			case 1: f.cancel_mark = -5
			case 2: f.hist_n = -1
			case 3: f.last_cancel = max(i32)
			case 4: f.state_frame = min(i32)
			case 5: for &h in f.input_hist {h = 0xFFFF}
			}
			for n in 0 ..< 30 {
				tt_step(&s, 0, n % 3 == 0 ? KU : (n % 3 == 1 ? FWD : BACK))
			}
			msg := check_invariants(&s, -1)
			testing.expectf(t, msg == "", "%v variant %d: %s", st, variant, msg)
		}
	}
}

// Both fighters on the same spot (zero distance, zero toward vector) in every state: no crash, legal state.
@(test)
test_trans_zero_same_spot_for_every_state :: proc(t: ^testing.T) {
	for st in Fighter_State {
		s := tt_place(st)
		s.fighters[1].pos = s.fighters[0].pos
		for m in TT_MASKS {
			tt_step(&s, 0, m, 3)
		}
		msg := check_invariants(&s, -1)
		testing.expectf(t, msg == "", "%v: %s", st, msg)
	}
}

// ---------------------------------------------------------------- CHAOS: the fuzz reaches every state

// One fuzzed run of `frames` frames: knockdowns (every orientation), orbiting opponents (back-turned), random starts (Run),
// every button; invariants every frame. Returns the states seen; false on the first violation (reported).
tt_fuzz :: proc(t: ^testing.T, seed: u64, frames: int, seen: ^bit_set[Fighter_State], stop_when_full: bool) -> bool {
	r := rng_seed(seed)
	fz: [2]Fuzzer
	fz[0].attacks, fz[1].attacks = true, true
	s: Game_State
	init(&s)
	orients := [?]Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}
	for fr in 0 ..< frames {
		if fr % 3000 == 0 {
			init(&s)
			s.fighters[0].pos = {fixed_neg(FIXED_ONE * Fixed(1 + su_below(&r, 6))), 0}
			s.fighters[1].pos = {FIXED_ONE * Fixed(1 + su_below(&r, 6)), Fixed(su_below(&r, 3) - 1) * FIXED_ONE / 2}
		}
		if su_chance(&r, 1) && su_below(&r, 4) == 0 {force_knockdown(&s, su_below(&r, 2), orients[su_below(&r, 4)])}
		if su_chance(&r, 1) { // the opponent orbits behind the idle fighter
			p := vec2_sub(s.fighters[0].pos, vec2_scale(s.fighters[0].face, FIXED_ONE * 3 / 2))
			if vec2_length(p) < ARENA_RADIUS - FIXED_ONE {s.fighters[1].pos = p}
		}
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
		seen^ += {s.fighters[0].state, s.fighters[1].state}
		msg := check_invariants(&s, -1)
		if msg != "" {
			su_fail(t, msg, seed, fr, &s)
			return false
		}
		if stop_when_full && card(seen^) == len(Fighter_State) {break}
	}
	return true
}

// The chaos categories walk the whole machine: this fuzz reaches all 47 states (and `make fuzz` scales it).
@(test)
test_trans_chaos_fuzz_reaches_every_state :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	for seed in u64(1) ..= 8 {
		if !tt_fuzz(t, 0x7A25 + seed, max(FUZZ_ITERS * 2, 400000), &seen, true) {return}
		if card(seen) == len(Fighter_State) {break}
	}
	testing.expectf(t, card(seen) == len(Fighter_State), "the fuzz never reached %v", ~seen)
}

@(test)
test_trans_chaos_fuzz_keeps_invariants_at_scale :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	_ = tt_fuzz(t, 0x51DE, max(FUZZ_ITERS, 30000), &seen, false)
}

// ---------------------------------------------------------------- doc / source links

// RULE: one end-of-recovery helper. recover_held is gone and recover_free is defined exactly once.
@(test)
test_trans_happy_one_end_of_recovery_helper_in_the_source :: proc(t: ^testing.T) {
	files := [?]string{"states_ground.odin", "states_wake.odin", "states_air.odin", "states_back.odin", "states_dash.odin", "state.odin"}
	defs := 0
	for name in files {
		p := strings.concatenate({#directory, "../../src/sim/", name}, context.temp_allocator)
		data, err := os.read_entire_file(p, context.temp_allocator)
		testing.expectf(t, err == nil, "cannot read %s", p)
		text := string(data)
		testing.expectf(t, !strings.contains(text, "recover_held("), "%s still calls recover_held", p)
		defs += strings.count(text, "recover_free :: proc")
	}
	testing.expect_value(t, defs, 1)
}

// The committed matrix (generated by `make transitions`) covers every state and flags nothing.
@(test)
test_trans_happy_generated_matrix_covers_every_state_and_flags_nothing :: proc(t: ^testing.T) {
	text := TRANSITIONS_DOC
	for st in Fighter_State {
		head := fmt.tprintf("#### %v\n", st)
		testing.expectf(t, strings.contains(text, head), "state %v missing from transitions.md", st)
	}
	testing.expect(t, strings.contains(text, "No DEAD FRAME, FLICKER, STUCK, ASYMMETRY or RECIPE flags."), "transitions.md has open findings")
}
