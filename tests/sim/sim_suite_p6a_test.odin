package sim_tests

// CATEGORY: P6A. Roadmap Phase 6, slice 6a (ADR 0034): the 48-tick direction history, the Unbufferable flag, and the FC / WS attacks
// off the crouch and the Rising window (rows 54..57: WS+1, WS+2, WS+4, FC.d/f+4).
//   (a) the 48 ring: the same canonical pad as the 16 ring, exact hold / neutral / edge queries, wrap, mirror, rollback, poison
//   (b) Unbufferable: the flag, the free_mark rule, a press made before the fighter was actionable never starts such a move
//   (c) WS: the Rising window starts the move on the release step and on every frame of the window, nothing is lost or fired twice
//   (d) FC: the FULL crouch picks the sweep, a short crouch keeps d/f+4; d/b and d/f + button fire right after ducking a High
//   (e) the new rows against the real sim: frame data, one hit, defence parity, crush, mirror, rollback, chaos, poison
// Controls first: every check states what a press costs (latency 0 on the stance steps) and that no press is lost or fires twice.
// Run only these: make test-cat CAT=p6a

import "core:fmt"
import "core:strings"
import "core:testing"

P6_FULL :: T2_FULL_CROUCH_STEPS // steps of a held d that make a FULL crouch from a stand (8 pending + 11 posture + margin)
P6_ROWS :: [?]i32{54, 55, 56, 57}

// A duel (1.2 m apart) where fighter `who` has held d for `n` steps.
p6_crouched :: proc(who: int, n: int) -> (s: Game_State) {
	duel_init(&s)
	for _ in 0 ..< n {
		step(&s, tt_in(who, {.Down}))
	}
	return
}

// The pad that starts stance row `id` (relative, P1 convention): WS = the button alone (d released with the press), FC = d/f + button.
p6_pad :: proc(id: i32) -> Input {
	return t2_pad_of(id)
}

// ---------------------------------------------------------------- (a) the 48-tick ring

// RULE: the 48 ring is fed from the same canonical pad as the 16 ring, so the newest 16 ticks are identical, the older 32 are exactly
// what the pad was (canonical: junk dropped, f+b / u+d neutral), and nothing is lost when the ring wraps.
@(test)
test_p6a_happy_the_48_ring_is_the_16_ring_extended_and_keeps_the_exact_pad_for_48_ticks :: proc(t: ^testing.T) {
	r := rng_seed(60601)
	s: Game_State
	duel_init(&s)
	rec: [2][400]Input
	for i in 0 ..< 400 {
		raw := [2]Input{transmute(Input)(u16(su_rand(&r))), transmute(Input)(u16(su_rand(&r)))}
		step(&s, raw)
		for k in 0 ..< 2 {
			rec[k][i] = canonical_input(raw[k])
			f := &s.fighters[k]
			for ago in 0 ..< HIST48_LEN {
				if i - ago < 0 {break}
				testing.expectf(t, hist48_input(f, ago) == rec[k][i - ago], "P%d tick %d ago %d: ring48 %v, pad %v", k + 1, i, ago, hist48_input(f, ago), rec[k][i - ago])
				if ago < HIST_LEN {
					testing.expectf(t, hist48_input(f, ago) == hist_input(f, ago), "P%d tick %d ago %d: the 48 ring and the 16 ring differ", k + 1, i, ago)
				}
			}
		}
	}
	// outside the ring: empty, never a stale value
	for k in 0 ..< 2 {
		testing.expect_value(t, hist48_input(&s.fighters[k], HIST48_LEN), Input{})
		testing.expect_value(t, hist48_input(&s.fighters[k], -1), Input{})
	}
}

@(test)
test_p6a_happy_hold_neutral_and_edge_queries_count_exact_ticks_past_the_16_ring :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s: Game_State
		duel_init(&s)
		// 3 neutral, f for 5, neutral 2, d for 30 (longer than the 16 ring), d/f for 2
		script := [?]struct {
			pad: Input,
			n:   int,
		}{{{}, 3}, {{.Right}, 5}, {{}, 2}, {{.Down}, 30}, {{.Down, .Right}, 2}}
		for sg in script {
			for _ in 0 ..< sg.n {
				step(&s, tt_in(who, sg.pad))
			}
		}
		f := &s.fighters[who]
		testing.expect_value(t, dir_hold_ticks(f, who, .Down), 32) // d is held through the d/f ticks
		testing.expect_value(t, dir_hold_ticks(f, who, .Fwd), 2)
		testing.expect_value(t, dir_hold_ticks_at(f, who, .Down, 2), 30) // the run of d as it stood before the d/f ticks
		testing.expect_value(t, dir_hold_ticks_at(f, who, .Fwd, 2), 0)
		testing.expect_value(t, dir_hold_ticks(f, who, .Back), 0)
		testing.expect_value(t, neutral_ticks_at(f, who, 32), 2) // the 2 neutral ticks before the d hold: ago 32 and 33
		testing.expect_value(t, neutral_ticks_at(f, who, 34), 0) // ago 34..38 is the f hold: not neutral
		testing.expect_value(t, neutral_ticks_at(f, who, 39), 9) // the 3 neutral ticks at the start of the game, then the not yet recorded ticks read as neutral
		// edges: the d/f press is 1 tick before the end, the d press 31 ago, the f press of the first hold 39 ago
		testing.expect_value(t, press_ago48(f, who, .Fwd, 0), 1)
		testing.expect_value(t, press_ago48(f, who, .Down, 0), 31)
		testing.expect_value(t, press_ago48(f, who, .Fwd, 1), 38) // the f hold lasted ago 34..38
		testing.expect_value(t, press_ago48(f, who, .Fwd, 2), -1)
		testing.expect_value(t, press_ago48(f, who, .Back, 0), -1)
		testing.expect(t, dir_pressed_at48(f, who, .Down, 31))
		testing.expect(t, !dir_pressed_at48(f, who, .Down, 30))
		testing.expect(t, !dir_pressed_at48(f, who, .Down, HIST48_LEN - 1), "the oldest slot has no predecessor and cannot be judged")
	}
}

// RULE: a hold longer than the ring reads as the ring depth (48), and the count never goes past it.
@(test)
test_p6a_happy_a_hold_longer_than_the_ring_reads_48_and_the_ring_wraps_cleanly :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	for i in 0 ..< 200 {
		step(&s, {{.Down}, {}})
		want := min(i + 1, HIST48_LEN)
		testing.expectf(t, dir_hold_ticks(&s.fighters[0], 0, .Down) == want, "tick %d: hold %d, want %d", i, dir_hold_ticks(&s.fighters[0], 0, .Down), want)
	}
	step(&s, {{}, {}})
	testing.expect_value(t, dir_hold_ticks(&s.fighters[0], 0, .Down), 0)
	testing.expect_value(t, neutral_ticks_at(&s.fighters[0], 0, 0), 1)
	testing.expect_value(t, dir_hold_ticks_at(&s.fighters[0], 0, .Down, 1), 47) // the run behind the neutral tick, capped by the ring
}

// SAD: opposite cardinals never enter the ring (ADR 0018): f+b held is neutral on both rings, u+d too; the button chords pass through.
@(test)
test_p6a_sad_opposite_cardinals_and_junk_never_enter_the_48_ring :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	for _ in 0 ..< 10 {
		step(&s, {{.Left, .Right, .Up, .Down, .B1, .B2}, transmute(Input)u16(0xFF00)})
	}
	for k in 0 ..< 2 {
		f := &s.fighters[k]
		for ago in 0 ..< 10 {
			x := hist48_input(f, ago)
			testing.expectf(t, !(.Left in x && .Right in x) && !(.Up in x && .Down in x), "P%d ago %d: an opposite pair is in the ring", k + 1, ago)
		}
		testing.expect_value(t, dir_hold_ticks(f, k, .Fwd), 0)
		testing.expect_value(t, dir_hold_ticks(f, k, .Back), 0)
		testing.expect_value(t, dir_hold_ticks(f, k, .Down), 0)
		testing.expect_value(t, dir_hold_ticks(f, k, .Up), 0)
	}
	testing.expect_value(t, hist48_input(&s.fighters[0], 0), Input{.B1, .B2}) // the chord buttons pass
	testing.expect_value(t, hist48_input(&s.fighters[1], 0), Input{}) // 0xFF00 is all junk
}

@(test)
test_p6a_zero_a_fresh_fighter_has_an_empty_48_ring_and_every_query_is_empty :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	f := &s.fighters[0]
	for d in Rel_Dir {
		testing.expect_value(t, dir_hold_ticks(f, 0, d), 0)
		testing.expect_value(t, press_ago48(f, 0, d), -1)
		for ago in 0 ..< HIST48_LEN + 2 {
			testing.expect(t, !dir_pressed_at48(f, 0, d, ago))
		}
	}
	testing.expect_value(t, f.free_mark, i32(0))
	for ago in -2 ..< HIST48_LEN + 3 {
		testing.expect_value(t, hist48_input(f, ago), Input{})
	}
	// a negative or oversized `ago` of the run queries is still safe
	testing.expect_value(t, dir_hold_ticks_at(f, 0, .Down, -5), 0)
	testing.expect_value(t, neutral_ticks_at(f, 0, 100), 0)
}

// POISON: a hostile ring is masked to the 8 button bits by the next step and the queries stay inside the ring.
@(test)
test_p6a_poison_a_hostile_48_ring_and_free_mark_are_sanitized_by_the_next_step :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s: Game_State
		duel_init(&s)
		f := &s.fighters[who]
		f.input_hist48 = max(u16)
		f.free_mark = max(i32)
		f.hist_n = 7
		step(&s, tt_in(who, {}))
		for h in f.input_hist48 {
			testing.expect(t, h & ~u16(ALL_BUTTONS_MASK) == 0, "junk bits survived in the 48 ring")
		}
		testing.expect(t, f.free_mark >= 0 && f.free_mark <= f.hist_n, "free_mark out of range after the step")
		f.free_mark = min(i32)
		f.hist_n = -50
		step(&s, tt_in(who, {}))
		testing.expect(t, f.free_mark >= 0 && f.free_mark <= f.hist_n)
		for ago in -3 ..< HIST48_LEN + 3 {
			_ = hist48_input(f, ago) // never indexes outside the ring
		}
		if msg := check_invariants(&s, -1); msg != "" {
			testing.expectf(t, false, "P%d: %s", who + 1, msg)
		}
	}
}

// SYNC: two runs of the same pads are bit identical, a snapshot taken at any tick and replayed gives the same ring and hash, and P2 reads
// the mirrored pad as the same ticks as P1.
@(test)
test_p6a_sync_the_48_ring_rolls_back_replays_bit_identical_and_mirrors_p1_p2 :: proc(t: ^testing.T) {
	r := rng_seed(60602)
	pads: [300][2]Input
	for i in 0 ..< len(pads) {
		pads[i] = {transmute(Input)(u16(su_rand(&r)) & 0xFF), transmute(Input)(u16(su_rand(&r)) & 0xFF)}
	}
	run :: proc(pads: []([2]Input), from: Game_State, a, b: int) -> Game_State {
		s := from
		for i in a ..< b {
			step(&s, pads[i])
		}
		return s
	}
	start: Game_State
	duel_init(&start)
	full := run(pads[:], start, 0, len(pads))
	again := run(pads[:], start, 0, len(pads))
	testing.expect(t, full == again && state_hash(&full) == state_hash(&again), "two runs differ")
	for at in ([?]int{1, 15, 16, 47, 48, 49, 100, 250}) {
		snap := run(pads[:], start, 0, at)
		replay := run(pads[:], snap, at, len(pads))
		testing.expectf(t, replay == full && replay.fighters[0].input_hist48 == full.fighters[0].input_hist48, "rollback to tick %d diverged", at)
	}
	// mirror: the same relative pad for P1 and for P2 reads the same hold and edge ticks
	for who in 0 ..< 2 {
		s: Game_State
		duel_init(&s)
		for i in 0 ..< 60 {
			rel: Input = i < 20 ? Input{} : (i < 45 ? Input{.Down} : Input{.Down, .Right})
			step(&s, tt_in(who, rel))
		}
		f := &s.fighters[who]
		testing.expect_value(t, dir_hold_ticks(f, who, .Down), 40)
		testing.expect_value(t, dir_hold_ticks(f, who, .Fwd), 15)
		testing.expect_value(t, press_ago48(f, who, .Fwd), 14)
		testing.expect_value(t, press_ago48(f, who, .Down), 39)
	}
}

// ---------------------------------------------------------------- (b) Unbufferable

@(test)
test_p6a_happy_the_unbufferable_flag_is_on_exactly_the_four_stance_rows :: proc(t: ^testing.T) {
	for r in ATTACKS {
		stance_row := r.stance != .Any
		testing.expectf(t, (.Unbufferable in r.flags) == stance_row, "%s: Unbufferable %v, stance %v", r.name, .Unbufferable in r.flags, r.stance)
	}
	testing.expect_value(t, len(ATTACKS), 57)
	for id in P6_ROWS {
		testing.expect(t, is_move_row(id) && .String_Link not_in attack_row(id).flags, "a stance row is a command row")
	}
}

// RULE: `buffered` (the press was made before the fighter turned actionable) skips an Unbufferable row and the press falls through to
// the plain row of the same command; a stance row never answers another stance.
@(test)
test_p6a_happy_move_for_command_skips_an_unbufferable_row_for_a_buffered_press :: proc(t: ^testing.T) {
	// WS: Rising + Neutral direction
	testing.expect_value(t, move_for_command(.B1, .Neutral, .Rising), i32(54))
	testing.expect_value(t, move_for_command(.B2, .Neutral, .Rising), i32(55))
	testing.expect_value(t, move_for_command(.B4, .Neutral, .Rising), i32(56))
	testing.expect_value(t, move_for_command(.B3, .Neutral, .Rising), i32(3)) // WS+3 has no row: the plain left kick
	testing.expect_value(t, move_for_command(.B1, .Neutral, .Rising, true), i32(1))
	testing.expect_value(t, move_for_command(.B2, .Neutral, .Rising, true), i32(2))
	testing.expect_value(t, move_for_command(.B4, .Neutral, .Rising, true), i32(4))
	// FC: Full_Crouch + d/f
	testing.expect_value(t, move_for_command(.B4, .DF, .Full_Crouch), i32(57))
	testing.expect_value(t, move_for_command(.B4, .DF, .Full_Crouch, true), i32(29))
	testing.expect_value(t, move_for_command(.B4, .DF), i32(29))
	// a stance row never answers another stance
	testing.expect_value(t, move_for_command(.B4, .DF, .Rising), i32(29))
	testing.expect_value(t, move_for_command(.B1, .Neutral, .Full_Crouch), i32(1))
	// a direction the stance has no row for is the plain command: WS with f / b / d held is f+1 (= the jab), b+1, d+1
	testing.expect_value(t, move_for_command(.B1, .F, .Rising), i32(1))
	testing.expect_value(t, move_for_command(.B1, .B, .Rising), i32(13))
	testing.expect_value(t, move_for_command(.B1, .D, .Full_Crouch), i32(14))
	testing.expect_value(t, move_for_command(.B3, .DF, .Full_Crouch), i32(28))
	// every plain command is unchanged by a stance it has no row in, for every button and direction
	for b in ATTACK_BUTTONS {
		for d in Cmd_Dir {
			for st in Move_Stance {
				got := move_for_command(b, d, st)
				if attack_row(got).stance == .Any {
					testing.expect_value(t, got, move_for_command(b, d))
				} else {
					testing.expectf(t, attack_row(got).stance == st && attack_row(got).button == b && attack_row(got).dir == d, "%v+%v in %v gave row %d", d, b, st, got)
				}
			}
		}
	}
}

// RULE: free_mark is the hist_n of the step a lockout ended into a free state (and only then): a free state to a free state, a lockout to
// a lockout and a restart of the same state leave it alone.
@(test)
test_p6a_happy_free_mark_is_set_exactly_when_a_lockout_turns_into_a_free_state :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	f := &s.fighters[0]
	for _ in 0 ..< 5 {
		step(&s, {{}, {}})
	}
	testing.expect_value(t, f.free_mark, i32(0)) // never locked out: Neutral to Neutral
	for _ in 0 ..< 3 {
		step(&s, {{.Right}, {}}) // Neutral -> Walk_F (free to free)
	}
	testing.expect_value(t, f.free_mark, i32(0))
	step(&s, {{.B1}, {}}) // starts the jab (free -> lockout: no mark)
	testing.expect_value(t, f.state, Fighter_State.Attack)
	testing.expect_value(t, f.free_mark, i32(0))
	end := -1
	for i in 0 ..< 60 {
		step(&s, {{}, {}})
		if f.state != .Attack {
			end = i
			break
		}
	}
	testing.expect(t, end >= 0)
	testing.expect_value(t, f.free_mark, f.hist_n) // the step the jab ended on
	mark := f.free_mark
	step(&s, {{.Right}, {}})
	step(&s, {{.Down}, {}})
	testing.expect_value(t, f.free_mark, mark) // free to free again: unchanged
	// a stun exit sets it too, and so does a roll
	for who in 0 ..< 2 {
		g: Game_State
		duel_init(&g)
		enter_stun(&g.fighters[who], .Hit_Stun, 6, 0, 0)
		for i in 0 ..< 20 {
			step(&g, {{}, {}})
			if g.fighters[who].state != .Hit_Stun {
				testing.expect_value(t, g.fighters[who].free_mark, g.fighters[who].hist_n)
				testing.expect_value(t, i, 5)
				break
			}
		}
	}
}

// SAD: a press made before the fighter was actionable never starts an Unbufferable move. A full crouch is injected right after a stun
// (the posture counter restarts at 1 after a stun in the real game, so FC cannot happen by buffer there: this proves the rule itself);
// the d/f+4 press made in the stun starts the PLAIN row 29, the same press made on or after the free step starts the sweep.
@(test)
test_p6a_sad_a_press_made_in_the_stun_never_starts_an_unbufferable_move_but_the_plain_row :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for age in 0 ..= ATTACK_BUFFER_FRAMES + 1 { // how many steps old the press is when the fighter turns actionable
			s: Game_State
			duel_init(&s)
			f := &s.fighters[who]
			enter_stun(f, .Hit_Stun, 40, 0, 0)
			step(&s, tt_in(who, {.Down, .Right, .B4})) // the press edge, in the stun
			for _ in 0 ..< age {
				step(&s, tt_in(who, {.Down, .Right}))
			}
			// the stun ends: a full crouch is placed through the real transition (free_mark = hist_n now)
			enter_state(f, .Crouch)
			f.hold_age = FULL_CROUCH_FRAMES + 4
			testing.expect_value(t, f.free_mark, f.hist_n)
			entered := false
			for _ in 0 ..< 3 {
				step(&s, tt_in(who, {.Down, .Right}))
				if f.state == .Attack {
					entered = true
					break
				}
			}
			if age == 0 { // the press is on the very step the fighter turned actionable: not buffered, the sweep
				testing.expectf(t, entered && f.atk == 57, "P%d press on the free step: started row %d (entered %v), want the sweep 57", who + 1, f.atk, entered)
			} else if age <= ATTACK_BUFFER_FRAMES - 1 {
				testing.expectf(t, entered && f.atk == 29, "P%d press %d old: started row %d (entered %v), want the plain d/f+4 (29)", who + 1, age, f.atk, entered)
			} else {
				testing.expectf(t, !entered || f.atk == 29, "P%d press %d old: started row %d", who + 1, age, f.atk)
			}
		}
		// the same press made on the free step (free_mark == the press frame) is not buffered: the sweep
		s: Game_State
		duel_init(&s)
		f := &s.fighters[who]
		enter_stun(f, .Hit_Stun, 40, 0, 0)
		step(&s, tt_in(who, {}))
		enter_state(f, .Crouch)
		f.hold_age = FULL_CROUCH_FRAMES + 4
		step(&s, tt_in(who, {.Down, .Right, .B4}))
		testing.expectf(t, f.state == .Attack && f.atk == 57, "P%d press on the free step: row %d, want the sweep 57", who + 1, f.atk)
		testing.expect_value(t, f.state_frame, i32(0)) // latency 0
	}
}

// ---------------------------------------------------------------- (c) WS: the Rising window

// RULE: d released together with a button from a FULL crouch is a WS move on that very step (latency 0), startup counted from the press,
// P1 and P2 alike; the first active step is press + startup - 1.
@(test)
test_p6a_happy_ws_moves_start_on_the_release_step_with_the_data_startup_for_p1_and_p2 :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for e in ([?][2]i32{{i32(Button.B1), 54}, {i32(Button.B2), 55}, {i32(Button.B4), 56}}) {
			s := p6_crouched(who, P6_FULL)
			f := &s.fighters[who]
			testing.expect_value(t, f.state, Fighter_State.Crouch)
			testing.expect(t, is_full_crouch(f))
			step(&s, tt_in(who, {Button(e[0])})) // d released, button pressed, one step
			row := attack_row(e[1])
			testing.expectf(t, f.state == .Attack && f.atk == e[1] && f.state_frame == 0, "P%d %v: state %v row %d frame %d, want row %d at frame 0", who + 1, Button(e[0]), f.state, f.atk, f.state_frame, e[1])
			first_active := -1
			for i in 0 ..< 40 {
				step(&s, tt_in(who, {}))
				if first_active < 0 && attack_active(f) {first_active = i + 1}
			}
			// the press step is frame 1, so the first active frame (startup) is `startup - 1` steps later
			testing.expectf(t, first_active == int(row.startup) - 1, "P%d row %d: first active %d steps after the press, want %d", who + 1, e[1], first_active, row.startup - 1)
		}
	}
}

// RULE: a press on ANY frame of the Rising window (frames 0..RISING_FRAMES-1 of the state) starts the WS move with latency 0, and the
// frame after the window the press is the plain move: the window is exactly WS_WINDOW_FRAMES.
@(test)
test_p6a_happy_every_frame_of_the_rising_window_starts_the_ws_row_and_the_next_frame_is_plain :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for e in ([?][2]i32{{i32(Button.B1), 54}, {i32(Button.B2), 55}, {i32(Button.B4), 56}}) {
			for k in 0 ..= WS_WINDOW_FRAMES + 1 { // press k steps after the release step
				s := p6_crouched(who, P6_FULL)
				f := &s.fighters[who]
				step(&s, tt_in(who, {})) // d released: Rising (state_frame 0)
				testing.expect_value(t, f.state, Fighter_State.Rising)
				for _ in 0 ..< k {
					step(&s, tt_in(who, {}))
				}
				// the release step is frame 0 of the window; the press step is the (k + 1)th step of Rising and must see state_frame < RISING_FRAMES
				in_window := k + 1 < WS_WINDOW_FRAMES
				step(&s, tt_in(who, {Button(e[0])}))
				want := in_window ? e[1] : move_for_command(Button(e[0]), .Neutral)
				testing.expectf(t, f.state == .Attack && f.atk == want && f.state_frame == 0, "P%d %v pressed %d after the release (window %v): state %v row %d, want row %d", who + 1, Button(e[0]), k, in_window, f.state, f.atk, want)
			}
		}
	}
}

// RULE: a direction held with the button is the plain command, not WS (WS needs the neutral press); WS+3 has no row and is the plain
// left kick; the chords keep their own rows; u counts as neutral for the command but jumps first (the cancel table).
@(test)
test_p6a_sad_ws_needs_the_neutral_press_and_a_chord_or_a_direction_is_not_ws :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		cases := [?]struct {
			pad: Input,
			row: i32,
		}{
			{{.B1}, 54},
			{{.Right, .B1}, 1}, // f+1: no f+1 row, the jab
			{{.Left, .B1}, 13}, // b+1: the backsway left punch (the held b is a guard, the attack wins, ADR 0022)
			{{.Right, .B2}, 11}, // f+2
			{{.Left, .B2}, 12}, // b+2
			{{.B3}, 3}, // WS+3: no row, the plain kick
			{{.B1, .B2}, 48}, // 1+2 is the chord, not WS+1
			{{.B3, .B4}, 52}, // 3+4
			{{.Down, .B1}, 14}, // d held again: d+1 (the crouch is re-entered)
		}
		for c in cases {
			s := p6_crouched(who, P6_FULL)
			f := &s.fighters[who]
			rel := c.pad - {.Down}
			if .Down in c.pad {rel = c.pad}
			step(&s, tt_in(who, rel))
			testing.expectf(t, f.state == .Attack && f.atk == c.row, "P%d pad %v: state %v row %d, want %d", who + 1, rel, f.state, f.atk, c.row)
		}
	}
}

// No lost press and no double fire: a press one frame BEFORE the release is the crouch move (d+1) once, and holding the button through
// the whole rise never starts a second move.
@(test)
test_p6a_sad_a_press_before_the_release_and_a_held_button_never_fire_twice :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := p6_crouched(who, P6_FULL)
		f := &s.fighters[who]
		entries, prev := 0, Fighter_State.Neutral
		prev_atk: i32
		for i in 0 ..< 80 {
			rel: Input = i == 0 ? Input{.Down, .B1} : (i < 30 ? Input{.B1} : Input{}) // d+1, then the release with the button still held
			step(&s, tt_in(who, rel))
			if f.state == .Attack && f.state_frame == 0 && (prev != .Attack || prev_atk != f.atk) {entries += 1}
			prev, prev_atk = f.state, f.atk
		}
		testing.expectf(t, entries == 1, "P%d: %d move starts for one press held through the rise (a double fire or a re-trigger)", who + 1, entries)
	}
}

// A press made ONE frame before d is released while d is still down is d+1 and fires at once; the stance only matters from the release on.
@(test)
test_p6a_happy_the_stance_only_counts_from_the_release_so_d_plus_button_is_still_the_crouch_move :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for e in ([?][2]i32{{i32(Button.B1), 14}, {i32(Button.B3), 23}, {i32(Button.B4), 24}}) {
			s := p6_crouched(who, P6_FULL)
			step(&s, tt_in(who, {.Down, Button(e[0])}))
			f := &s.fighters[who]
			testing.expectf(t, f.state == .Attack && f.atk == e[1] && f.state_frame == 0, "P%d d+%v: row %d, want %d", who + 1, Button(e[0]), f.atk, e[1])
		}
	}
}

// A reserved pair pressed in the rise window takes the WS press back without a trace (ADR 0031 clean cancel) and never leaves the
// fighter in Rising past the window (the invariant the combination fuzz found).
@(test)
test_p6a_sad_a_reserved_partner_in_the_rise_window_takes_the_ws_press_back_clean :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for gap in 0 ..= CHORD_WINDOW_FRAMES {
			for k in 0 ..< WS_WINDOW_FRAMES + 2 {
				s := p6_crouched(who, P6_FULL)
				f := &s.fighters[who]
				step(&s, tt_in(who, {}))
				for _ in 0 ..< k {
					step(&s, tt_in(who, {}))
				}
				step(&s, tt_in(who, {.B1})) // WS+1 (or the plain jab after the window)
				for _ in 0 ..< gap {
					step(&s, tt_in(who, {.B1}))
				}
				step(&s, tt_in(who, {.B1, .B3})) // 1+3: the reserved throw pair takes the single back
				for i in 0 ..< 40 {
					step(&s, tt_in(who, {}))
					if msg := check_invariants(&s, -1); msg != "" {
						testing.expectf(t, false, "P%d gap %d k %d step %d: %s", who + 1, gap, k, i, msg)
						return
					}
					testing.expectf(t, !(f.state == .Rising && f.state_frame > WS_WINDOW_FRAMES), "P%d: Rising overstayed (frame %d)", who + 1, f.state_frame)
				}
				testing.expectf(t, f.state != .Attack || f.atk != 54, "P%d gap %d k %d: the reserved pair still started WS+1", who + 1, gap, k)
			}
		}
	}
}

// ---------------------------------------------------------------- (d) FC: the full crouch picks the sweep

// RULE: d/f+4 from a crouch is the axe kick (row 29) until the crouch is FULL (hold_age >= FULL_CROUCH_FRAMES) and FC.d/f+4 (row 57)
// from then on: one exact boundary, monotonic, the same for P1 and P2, and the press always starts on its own step.
@(test)
test_p6a_happy_df4_is_the_axe_kick_until_the_crouch_is_full_then_the_sweep :: proc(t: ^testing.T) {
	boundary: [2]int
	for who in 0 ..< 2 {
		boundary[who] = -1
		last := i32(0)
		for n in 1 ..= P6_FULL + 6 { // steps of d held before the press step
			s := p6_crouched(who, n)
			f := &s.fighters[who]
			full := is_full_crouch(f)
			step(&s, tt_in(who, {.Down, .Right, .B4}))
			testing.expectf(t, f.state == .Attack && f.state_frame == 0, "P%d n=%d: state %v frame %d (the press must start a move on its own step)", who + 1, n, f.state, f.state_frame)
			// the stance is judged on the crouch the press sees (the posture counter counts this step too)
			if f.atk == 57 && boundary[who] < 0 {boundary[who] = n}
			testing.expectf(t, last != 57 || f.atk == 57, "P%d n=%d: row %d after row 57 at a shorter hold (not monotonic)", who + 1, n, f.atk)
			testing.expectf(t, f.atk == 29 || f.atk == 57 || f.atk == 9, "P%d n=%d: row %d", who + 1, n, f.atk)
			_ = full
			last = f.atk
		}
		testing.expectf(t, boundary[who] > 0, "P%d never got the sweep", who + 1)
	}
	testing.expect_value(t, boundary[0], boundary[1])
	// the crouch starts at d-step 8 (VERT_PENDING_DOWN) as posture frame 1, so after n d-steps it has lasted n - 7 frames; the sweep needs
	// FULL_CROUCH_FRAMES posture frames behind the press step, the same rule that releases a full crouch into Rising
	testing.expect_value(t, boundary[0], int(VERT_PENDING_DOWN) + int(FULL_CROUCH_FRAMES) - 1)
}

// RULE (roadmap edge case): FC / short-crouch d/b and d/f + button FIRE RIGHT AFTER DUCKING A HIGH: P1 crouches (a standing High whiffs over it),
// and the moment the High is over, every d/b and d/f command starts on the press step (latency 0, nothing eaten by the guard / crouch rule).
@(test)
test_p6a_happy_d_b_and_d_f_moves_fire_right_after_ducking_a_high :: proc(t: ^testing.T) {
	cmds := [?]struct {
		pad: Input,
		row: i32,
	}{
		{{.Down, .Left, .B2}, 15}, // d/b+2
		{{.Down, .Left, .B4}, 25}, // d/b+4
		{{.Down, .Right, .B1}, 9}, // d/f+1
		{{.Down, .Right, .B2}, 10}, // d/f+2
		{{.Down, .Right, .B3}, 28}, // d/f+3
		{{.Down, .Right, .B4}, 29}, // d/f+4 from a short crouch
	}
	for who in 0 ..< 2 {
		for c in cmds {
			for hold in ([?]int{9, 11, 14}) { // a short crouch, ducking when the High comes (before the crouch is full)
				s: Game_State
				duel_init(&s)
				me, foe := &s.fighters[who], &s.fighters[1 - who]
				for _ in 0 ..< hold {
					step(&s, tt_in(who, {.Down}))
				}
				step(&s, tt_in(who, {.Down})) // the High is thrown on this step ...
				inject_attack(foe, 1) // ... a jab that is active on the next step
				whiffed := false
				for _ in 0 ..< 6 {
					step(&s, tt_in(who, {.Down}))
					whiffed = whiffed || foe.out_kind == i32(Hit_Kind.Whiff) || me.state != .Hit_Stun
				}
				testing.expectf(t, me.state != .Hit_Stun && me.state != .Block_Stun, "P%d hold %d: the High was not ducked (state %v)", who + 1, hold, me.state)
				want := c.row
				if c.row == 29 && me.hold_age + 1 - 1 >= FULL_CROUCH_FRAMES {want = 57} // the crouch became FULL by now (posture frames before the press step)
				step(&s, tt_in(who, c.pad)) // the press right after the ducked High
				testing.expectf(t, me.state == .Attack && me.state_frame == 0 && me.atk == want, "P%d hold %d pad %v: state %v row %d frame %d, want row %d on the press step", who + 1, hold, c.pad, me.state, me.atk, me.state_frame, want)
			}
		}
	}
}

// ---------------------------------------------------------------- (e) the rows against the real sim

// Measures row `id` as fighter `who`: the attacker holds d into a full crouch, presses the stance command, the defender (against the wall,
// 1.2 m away) holds `def` or, with `ch`, starts the graybox Absolute (40 f startup) on the press step so the hit is a counter-hit.
// Returns the steps by which the attacker is free before the defender, the kind seen, whether the defender was in a counter-hit stun.
p6_measure :: proc(id: i32, who: int, def: Input, ch: bool) -> (adv: int, kind: Hit_Kind, was_ch: bool, ok: bool) {
	s: Game_State
	init(&s)
	sign: Fixed = who == 0 ? 1 : -1
	s.fighters[who].pos = {sign * (ARENA_RADIUS - FIXED_ONE * 12 / 10), 0}
	s.fighters[1 - who].pos = {sign * ARENA_RADIUS, 0}
	update_facing(&s)
	a, d := &s.fighters[who], &s.fighters[1 - who]
	press := 2 + P6_FULL
	a_free, d_free := -1, -1
	was_a, was_d := false, false
	for i in 0 ..< 260 {
		pa, pd := Input{}, def
		if i < press {pa = {.Down}}
		if i == press {pa = p6_pad(id)}
		if ch && i == press {pd = {.Down, .Left, .B3}}
		inp: [2]Input
		inp[who] = who == 0 ? pa : mirror(pa)
		inp[1 - who] = (1 - who) == 0 ? pd : mirror(pd)
		step(&s, inp)
		in_a := a.state == .Attack
		in_d := d.state == .Hit_Stun || d.state == .Block_Stun
		if d.state == .Hit_Stun && is_counter_hit(d) {was_ch = true}
		if was_a && !in_a && a_free < 0 {a_free = i}
		if was_d && !in_d && d_free < 0 {d_free = i}
		was_a, was_d = was_a || in_a, was_d || in_d
		if a_free >= 0 && d_free >= 0 {break}
	}
	kind = Hit_Kind(a.out_kind)
	return d_free - a_free, kind, was_ch, a_free >= 0 && d_free >= 0
}

// RULE: block / hit / counter-hit advantage of every stance row is the data AND the real sim (P1 and P2).
@(test)
test_p6a_happy_frame_data_of_the_stance_rows_is_the_data_and_the_real_sim :: proc(t: ^testing.T) {
	for id in P6_ROWS {
		m := attack_row(id)
		for who in 0 ..< 2 {
			block_pose: Input = m.level == .Low ? Input{.Down, .Left} : Input{.Left} // the defender's own back (relative: P2 is mirrored by the harness)
			sb, kb, _, okb := p6_measure(id, who, block_pose, false)
			sh, kh, _, okh := p6_measure(id, who, {}, false)
			sc, kc, was_ch, okc := p6_measure(id, who, {}, true)
			testing.expectf(t, okb && kb == .Blocked && sb == int(frame_advantage(m, .Blocked)), "%s P%d block: measured %+d (%v), data %+d", m.name, who + 1, sb, kb, frame_advantage(m, .Blocked))
			testing.expectf(t, okh && kh == .Hit && sh == int(frame_advantage(m, .Hit)), "%s P%d hit: measured %+d (%v), data %+d", m.name, who + 1, sh, kh, frame_advantage(m, .Hit))
			testing.expectf(t, okc && kc == .Hit && was_ch && sc == int(frame_advantage(m, .Hit, true)), "%s P%d CH: measured %+d (%v, counter %v), data %+d", m.name, who + 1, sc, kc, was_ch, frame_advantage(m, .Hit, true))
		}
	}
}

// RULE: one hit per move instance over the whole multi-frame active window, from the stance, against a defender that never moves.
@(test)
test_p6a_happy_each_stance_row_hits_exactly_once_over_its_whole_active_window :: proc(t: ^testing.T) {
	for id in P6_ROWS {
		for who in 0 ..< 2 {
			s := p6_crouched(who, P6_FULL)
			foe := &s.fighters[1 - who]
			step(&s, tt_in(who, p6_pad(id)))
			hits := 0
			prev := foe.state
			for _ in 0 ..< int(attack_total(attack_row(id))) + 4 {
				step(&s, {{}, {}})
				if foe.state == .Hit_Stun && prev != .Hit_Stun {hits += 1}
				prev = foe.state
			}
			// the defender recovers and the move is over: exactly one stun entry
			testing.expectf(t, hits == 1, "%s P%d: %d hit events", attack_row(id).name, who + 1, hits)
		}
	}
}

// RULE (ADR 0006 / 0027): defence parity of the new rows against Guard, Crouch_Block, Crouch and the back-turned poses.
@(test)
test_p6a_happy_stance_rows_against_guard_crouch_block_crouch_and_back_turned :: proc(t: ^testing.T) {
	for id in P6_ROWS {
		row := attack_row(id)
		for pose in XP_Pose {
			kind, ok := xp_row_vs(id, pose)
			testing.expectf(t, ok, "row %d: could not build the attack", id)
			want := xp_expected(row.level, pose)
			testing.expectf(t, kind == want, "row %d (%s, %v) vs %v: %v, want %v", id, row.name, row.level, pose, kind, want)
		}
	}
}

// RULE (ADR 0027): FC.d/f+4 is a Low whose squat covers the whole move: a High whiffs on every frame (own active frames excepted) and a
// Mid / Low connects; the WS rows are standing moves and carry no crush window: a High hits them on every frame.
@(test)
test_p6a_happy_fc_sweep_crushes_the_whole_move_and_the_ws_rows_never_crush :: proc(t: ^testing.T) {
	sweep := attack_row(57)
	testing.expect(t, .High_Crush in sweep.flags && sweep.crush_from == 1 && sweep.crush_until == attack_total(sweep))
	for a in 0 ..< 2 {
		for n in i32(2) ..= attack_total(sweep) {
			if own_active(57, n) {continue}
			obs, _ := crush_probe(a, 57, n, ROW_JAB)
			testing.expectf(t, obs.crushing && !obs.hit, "FC.d/f+4 P%d frame %d: a High %s", a + 1, n, obs.hit ? "hit" : "whiffed")
			obs, _ = crush_probe(a, 57, n, ROW_MID_PUNCH)
			testing.expectf(t, obs.hit, "FC.d/f+4 P%d frame %d: a Mid did not connect", a + 1, n)
		}
		for id in ([?]i32{54, 55, 56}) {
			row := attack_row(id)
			testing.expect(t, .High_Crush not_in row.flags && row.crush_from == 0 && row.crush_until == 0)
			for n in i32(2) ..= attack_total(row) {
				if own_active(id, n) {continue}
				obs, _ := crush_probe(a, id, n, ROW_JAB)
				testing.expectf(t, obs.hit && !obs.crushing, "%s P%d frame %d: a High %s a standing WS move", row.name, a + 1, n, obs.hit ? "hit" : "whiffed")
			}
		}
	}
}

// Latency, buffer and lost-press cost of the stance moves: the press starts the move with 0 steps of latency; a WS press on the very step
// d is released and the stance rows' presses 1..4 steps before the first accepting step are not lost (the plain move starts, never nothing).
@(test)
test_p6a_input_latency_is_zero_on_the_stance_steps_and_a_buffered_press_is_never_lost :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		// 1. a press made while the fighter is still locked out of a stun and held through the end starts the move on the step it is free
		for age in 0 ..= ATTACK_BUFFER_FRAMES {
			s: Game_State
			duel_init(&s)
			f := &s.fighters[who]
			enter_stun(f, .Hit_Stun, 10, 0, 0)
			for i in 0 ..< 9 - age {
				step(&s, tt_in(who, {}))
				_ = i
			}
			step(&s, tt_in(who, {.B2})) // the press, `age` steps before the stun ends
			started := -1
			for i in 0 ..< age + 3 {
				if f.state == .Attack && started < 0 {started = i}
				step(&s, tt_in(who, {}))
			}
			if f.state == .Attack && started < 0 {started = 0}
			testing.expectf(t, f.state == .Attack || started >= 0, "P%d press %d steps before the stun ends was LOST", who + 1, age)
			// a press out of a stun is buffered: it must be the PLAIN right jab (an Unbufferable WS row is never started from it)
			testing.expectf(t, f.atk == 2, "P%d buffered press started row %d, want the plain row 2", who + 1, f.atk)
		}
		// 2. WS+2 on the release step: the move starts with 0 steps of latency and its first active frame is data-exact (tested above)
		s := p6_crouched(who, P6_FULL)
		step(&s, tt_in(who, {.B2}))
		testing.expect_value(t, s.fighters[who].atk, i32(55))
		testing.expect_value(t, s.fighters[who].state_frame, i32(0))
	}
}

// SYNC: rollback at every tick of the stance sequences: a snapshot at each step restored and replayed gives the same state and hash, at the
// release step, at both edges of the Rising window and around the FC press.
@(test)
test_p6a_sync_rollback_at_every_edge_of_the_ws_window_and_the_fc_press :: proc(t: ^testing.T) {
	scripts := [?]struct {
		name:  string,
		press: Input,
		at:    int, // steps after the release
	}{{"WS+1 on release", {.B1}, 0}, {"WS+2 mid window", {.B2}, 3}, {"WS+4 last window frame", {.B4}, WS_WINDOW_FRAMES - 1}, {"plain after the window", {.B1}, WS_WINDOW_FRAMES}, {"FC.d/f+4", {.Down, .Right, .B4}, 0}}
	for who in 0 ..< 2 {
		for sc in scripts {
			pads := make([dynamic][2]Input, context.temp_allocator)
			for _ in 0 ..< P6_FULL {append(&pads, tt_in(who, {.Down}))}
			for i in 0 ..< 70 {
				rel: Input = i == sc.at ? sc.press : Input{}
				if sc.press == (Input{.Down, .Right, .B4}) && i < sc.at {rel = {.Down}}
				append(&pads, tt_in(who, rel))
			}
			start: Game_State
			duel_init(&start)
			snaps := make([dynamic]Game_State, context.temp_allocator)
			s := start
			for p in pads {
				append(&snaps, s)
				step(&s, p)
			}
			for k in 0 ..< len(pads) {
				r := snaps[k]
				for i in k ..< len(pads) {
					step(&r, pads[i])
				}
				if r != s || state_hash(&r) != state_hash(&s) {
					testing.expectf(t, false, "%s P%d: rollback from step %d diverged", sc.name, who + 1, k)
					break
				}
			}
		}
	}
}

// SYNC: P1 and P2 play the same relative inputs to the same rows, frames and states.
@(test)
test_p6a_sync_mirror_p1_p2_play_the_stance_rows_identically :: proc(t: ^testing.T) {
	for id in P6_ROWS {
		seq: [2][dynamic][3]i32
		for who in 0 ..< 2 {
			s := p6_crouched(who, P6_FULL)
			f := &s.fighters[who]
			step(&s, tt_in(who, p6_pad(id)))
			for _ in 0 ..< int(attack_total(attack_row(id))) + 3 {
				append(&seq[who], [3]i32{i32(f.state), f.atk, f.state_frame})
				step(&s, tt_in(who, {}))
			}
		}
		testing.expectf(t, len(seq[0]) == len(seq[1]), "row %d: lengths differ", id)
		for i in 0 ..< min(len(seq[0]), len(seq[1])) {
			testing.expectf(t, seq[0][i] == seq[1][i], "row %d step %d: P1 %v, P2 %v", id, i, seq[0][i], seq[1][i])
		}
		delete(seq[0])
		delete(seq[1])
	}
}

// POISON: hostile state around the stance rows: Rising with a garbage frame / counter, Crouch with a garbage posture counter, a stance
// row id in a wrong state, a stale `resume`; the step clamps it and nothing crashes or sticks.
@(test)
test_p6a_poison_stance_state_with_garbage_counters_is_sanitized :: proc(t: ^testing.T) {
	Mut :: struct {
		name: string,
		fn:   proc(f: ^Fighter),
	}
	muts := [?]Mut {
		{"Rising frame MAX", proc(f: ^Fighter) {f.state = .Rising; f.state_frame = max(i32)}},
		{"Rising frame MIN", proc(f: ^Fighter) {f.state = .Rising; f.state_frame = min(i32)}},
		{"Rising hold_age MAX", proc(f: ^Fighter) {f.state = .Rising; f.hold_age = max(i32)}},
		{"Crouch hold_age MAX", proc(f: ^Fighter) {f.state = .Crouch; f.hold_age = max(i32)}},
		{"Crouch hold_age MIN", proc(f: ^Fighter) {f.state = .Crouch; f.hold_age = min(i32)}},
		{"Crouch_Walk hold_age 0", proc(f: ^Fighter) {f.state = .Crouch_Walk; f.hold_age = 0}},
		{"Attack row 57 frame MAX", proc(f: ^Fighter) {f.state = .Attack; f.atk = 57; f.state_frame = max(i32)}},
		{"Attack row 58", proc(f: ^Fighter) {f.state = .Attack; f.atk = 58}},
		{"Attack row 54 resume garbage", proc(f: ^Fighter) {f.state = .Attack; f.atk = 54; f.resume = {from = Fighter_State(9999), frame = max(i32), hold_age = min(i32), mark = max(i32), face = {FIXED_MAX, FIXED_MIN}}}},
		{"Neutral atk 55", proc(f: ^Fighter) {f.state = .Neutral; f.atk = 55; f.has_hit = 1}},
		{"free_mark garbage in Rising", proc(f: ^Fighter) {f.state = .Rising; f.free_mark = max(i32)}},
	}
	for m in muts {
		for who in 0 ..< 2 {
			s: Game_State
			duel_init(&s)
			m.fn(&s.fighters[who])
			for i in 0 ..< 80 {
				rel: Input = i % 9 == 0 ? Input{.B1} : (i % 9 == 4 ? Input{.Down, .Right, .B4} : Input{})
				step(&s, tt_in(who, rel))
				if msg := check_invariants(&s, -1); msg != "" {
					testing.expectf(t, false, "%s P%d step %d: %s", m.name, who + 1, i, msg)
					break
				}
			}
		}
	}
}

// CHAOS: random crouch / release / press streams around the stance moves hold every invariant, never get stuck, and two runs are identical.
@(test)
test_p6a_chaos_random_crouch_release_and_press_streams_hold_the_invariants :: proc(t: ^testing.T) {
	for seed in 0 ..< 40 {
		r := rng_seed(u64(61000 + seed))
		pads := make([dynamic][2]Input, 0, 600, context.temp_allocator)
		hold: [2]Input
		left: [2]int
		for _ in 0 ..< 600 {
			pad2: [2]Input
			for k in 0 ..< 2 {
				if left[k] == 0 {
					left[k] = 1 + su_below(&r, k == 0 ? 26 : 6)
					c := su_below(&r, 10)
					switch c {
					case 0, 1, 2: hold[k] = {.Down}
					case 3: hold[k] = {.Down, .Right}
					case 4: hold[k] = {.B1}
					case 5: hold[k] = {.B2}
					case 6: hold[k] = {.B4}
					case 7: hold[k] = {.Down, .Right, .B4}
					case 8: hold[k] = {.Down, .Left}
					case: hold[k] = {}
					}
				}
				left[k] -= 1
				pad2[k] = hold[k]
			}
			append(&pads, pad2)
		}
		a, b: Game_State
		duel_init(&a)
		duel_init(&b)
		rows_seen: [ATTACK_ROWS + 1]bool
		for p, i in pads {
			step(&a, p)
			step(&b, p)
			for f in a.fighters {
				if f.state == .Attack {rows_seen[f.atk] = true}
			}
			if msg := check_invariants(&a, i + 1); msg != "" {
				su_fail(t, msg, u64(seed), i, &a)
				break
			}
		}
		testing.expectf(t, a == b && state_hash(&a) == state_hash(&b), "seed %d: two runs differ", seed)
	}
}

// DOCS: the movement.md table 10.7 lists the four stance rows as verified, and the framedata page compares them with the Jin reference.
@(test)
test_p6a_happy_the_docs_list_the_four_stance_rows_as_verified :: proc(t: ^testing.T) {
	for id in P6_ROWS {
		name := attack_row(id).name
		found := false
		for line in strings.split_lines(MOVEMENT_DOC, context.temp_allocator) {
			if strings.has_prefix(line, fmt.tprintf("| %s |", name)) {
				found = true
				testing.expectf(t, strings.has_suffix(strings.trim_space(line), "| yes |"), "movement.md 10.7 row %d is not verified: %s", id, line)
			}
		}
		testing.expectf(t, found, "row %d (%s) is missing from movement.md 10.7", id, name)
		testing.expectf(t, strings.contains(FRAMEDATA_DOC, fmt.tprintf("| %d |", id)), "row %d is missing from framedata.md", id)
	}
}
