package sim_tests

// CATEGORY: P1. Roadmap Phase 1, the hand moves (ADR 0019): buttons 1 and 2 with a direction picked from the command
// table, the nine singles (1, 2, d/f+1, d/f+2, f+2, b+2, b+1, d+1, d/b+2) and the four string links (1,2  2,1  d/b+2,2
// b+2,1). Move scripts use the notation helper of Phase 0 (tests/sim/script_helper.odin). Buttons 3 and 4 are untouched.
// Run only these: make test-cat CAT=p1

import "core:fmt"
import "core:testing"

// The single moves (a press from a free state) and the string starters with their follow-up.
P1_SINGLES :: [?]i32{1, 2, 9, 10, 11, 12, 13, 14, 15}
P1_STARTERS :: [?]i32{1, 2, 15, 12} // first moves of a string; `link_to` of each is the follow-up row 16, 17, 18, 19 in this order

// A Phase 1 row: a hand move or hand string link (rows 1, 2 and 9..19).
is_hand_row :: proc(id: i32) -> bool {
	return id == 1 || id == 2 || (id >= 9 && id <= 19)
}

// What one sim step looked like, per fighter.
P1_Step :: struct {
	st:     [2]Fighter_State,
	atk:    [2]i32,
	has_hit: [2]i32,
	active: [2]bool,
	stun:   [2]i32,
	ch:     [2]bool,
	kind:   [2]i32, // out_kind after the step
}

P1_Trace :: struct {
	n:   int,
	s:   [200]P1_Step,
	end: Game_State,
}

// Runs two notation scripts on a duel (1.2 m apart) or, with `far`, from the default start (4 m: nothing connects).
// `wall` pins the duel to the arena wall behind P2 (a held back cannot retreat out of range, like the Standing_Back duels).
p1_run :: proc(p1, p2: string, frames: int, far := false, wall := false) -> (tr: P1_Trace, ok: bool) {
	if far {
		init(&tr.end)
	} else {
		duel_init(&tr.end)
		if wall {
			tr.end.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
			tr.end.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
			update_facing(&tr.end)
		}
	}
	sc: Note_Script
	sc, ok = note_make(p1, p2, frames)
	defer note_free(&sc)
	if !ok {return}
	for note_step(&sc, &tr.end) && tr.n < len(tr.s) {
		x: P1_Step
		for k in 0 ..< 2 {
			f := &tr.end.fighters[k]
			x.st[k], x.atk[k], x.has_hit[k], x.stun[k], x.ch[k], x.kind[k] = f.state, f.atk, f.has_hit, f.stun_len, is_counter_hit(f), f.out_kind
			x.active[k] = attack_active(f)
		}
		tr.s[tr.n] = x
		tr.n += 1
	}
	return
}

// First step the fighter `k` has `atk == id` while in Attack (-1 = never), and how many separate entries it had.
p1_entries :: proc(tr: ^P1_Trace, k: int, id: i32) -> (first, count: int) {
	first = -1
	prev := false
	for i in 0 ..< tr.n {
		on := tr.s[i].st[k] == .Attack && tr.s[i].atk[k] == id
		if on && !prev {
			count += 1
			if first < 0 {first = i}
		}
		prev = on
	}
	return
}

// The first step each fighter is free again after its Attack / stun (the p0 measurement): d_free - a_free is the advantage.
p1_free_steps :: proc(tr: ^P1_Trace) -> (a_free, d_free: int) {
	a_free, d_free = -1, -1
	saw_a, saw_d := false, false
	for i in 0 ..< tr.n {
		a_in := tr.s[i].st[0] == .Attack
		d_in := tr.s[i].st[1] == .Hit_Stun || tr.s[i].st[1] == .Block_Stun
		if saw_a && !a_in && a_free < 0 {a_free = i}
		if saw_d && !d_in && d_free < 0 {d_free = i}
		saw_a ||= a_in
		saw_d ||= d_in
	}
	return
}

// Script lines of a string: starter `first` pressed at step 2, the follow-up button pressed at step `at`.
p1_string_script :: proc(first: i32, at: int) -> string {
	link := attack_row(attack_row(first).link_to)
	return fmt.tprintf("2 P1 %s\n3 P1 n\n%d P1 %d\n%d P1 n", move_note(first), at, int(link.button) - int(Button.B1) + 1, at + 1)
}

// The step a string link first starts for a follow-up pressed at `at` (starter pressed at step 2): the press is buffered
// ATTACK_BUFFER_FRAMES, the window is steps from + 1 ..= until + 1 (frame n is step n + 1 for a move started at step 2).
p1_expected_link_step :: proc(first: i32, at: int) -> int {
	row := attack_row(first)
	lo, hi := int(row.cancel_from_frame) + 1, int(row.cancel_until_frame) + 1
	s := max(at, lo)
	if s <= min(at + ATTACK_BUFFER_FRAMES, hi) {return s}
	return -1
}

// ---------------------------------------------------------------- HAPPY: the command table

@(test)
test_p1_happy_command_table_rows :: proc(t: ^testing.T) {
	// id, button, dir, level, source: the whole Phase 1 table pinned
	Want :: struct {
		id:     i32,
		btn:    Button,
		dir:    Cmd_Dir,
		level:  Hit_Level,
		source: Move_Source,
	}
	want := [?]Want {
		{1, .B1, .Neutral, .High, .Jin_TK8}, {2, .B2, .Neutral, .High, .Jin_TK8}, {9, .B1, .DF, .Mid, .Jin_TK8}, {10, .B2, .DF, .Mid, .Placeholder},
		{11, .B2, .F, .High, .Placeholder}, {12, .B2, .B, .Mid, .Jin_TK8}, {13, .B1, .B, .High, .Jin_TK8}, {14, .B1, .D, .Mid, .Placeholder},
		{15, .B2, .DB, .Mid, .Jin_TK8}, {16, .B2, .Neutral, .High, .Jin_TK8}, {17, .B1, .Neutral, .Mid, .Jin_TK8}, {18, .B2, .Neutral, .High, .Jin_TK8},
		{19, .B1, .Neutral, .Mid, .Jin_TK8},
	}
	for w in want {
		r := attack_row(w.id)
		testing.expectf(t, r.button == w.btn && r.dir == w.dir && r.level == w.level && r.source == w.source, "row %d: %v", w.id, r)
		testing.expectf(t, r.level != .Low && r.level != .Absolute, "row %d: a hand move is High / Mid only", w.id)
	}
	// the four wake rows keep the Graybox tag and are never a command (buttons 3 and 4 are Phase 2 now: see the p2 tests)
	for id in ([?]i32{5, 6, 7, 8}) {
		testing.expect_value(t, attack_row(id).source, Move_Source.Graybox)
	}
}

@(test)
test_p1_happy_every_command_is_unique_and_links_are_never_commands :: proc(t: ^testing.T) {
	rows := ATTACKS
	for a, i in rows {
		is_cmd := is_move_row(a.id) && .String_Link not_in a.flags && a.chord == .None // chords have their own table (p4)
		if !is_cmd {continue}
		for b, j in rows {
			if j <= i || !is_move_row(b.id) || .String_Link in b.flags || b.chord != .None {continue}
			testing.expectf(t, !(a.button == b.button && a.dir == b.dir && a.stance == b.stance), "rows %d and %d share the command %v+%v (stance %v)", a.id, b.id, a.dir, a.button, a.stance) // ADR 0034: the stance is part of the command
		}
		testing.expect_value(t, move_for_command(a.button, a.dir, a.stance), a.id) // the table finds its own row (ADR 0034: with its stance)
	}
	for btn in ([?]Button{.B1, .B2, .B3, .B4}) {
		for d in Cmd_Dir {
			id := move_for_command(btn, d)
			testing.expectf(t, is_move_row(id) && .String_Link not_in attack_row(id).flags, "%v %v -> row %d", d, btn, id)
		}
	}
	// links: flagged, reached through exactly one starter, carry no link of their own, take their own button
	for s in P1_STARTERS {
		l := attack_row(attack_row(s).link_to)
		testing.expectf(t, .String_Link in l.flags && (l.link_to == 0 || l.link_to >= 33), "link of %d: %v", s, l) // a Phase 1 link is a leaf unless Phase 3 (ids 33..) gave it a third hit
		testing.expect_value(t, l.source, Move_Source.Jin_TK8)
	}
}

// ---------------------------------------------------------------- HAPPY: direction priority

@(test)
test_p1_happy_direction_priority_table :: proc(t: ^testing.T) {
	// button x direction -> row (neutral row wherever the button has no move for that direction)
	//             N   f   b   d  d/f d/b
	want := [4][6]i32{
		{1, 1, 13, 14, 9, 1}, // button 1: f+1 and d/b+1 do not exist -> the jab
		{2, 11, 12, 2, 10, 15}, // button 2: d+2 does not exist -> the right jab
		{3, 21, 26, 23, 28, 20}, // Phase 2 (ADR 0023): 3, f+3, b+3, d+3, d/f+3, the graybox Absolute d/b+3
		{4, 22, 27, 24, 29, 25},
	}
	btns := [4]Button{.B1, .B2, .B3, .B4}
	for b, bi in btns {
		for d in Cmd_Dir {
			testing.expectf(t, move_for_command(b, d) == want[bi][int(d)], "%v + %v: row %d, want %d", d, b, move_for_command(b, d), want[bi][int(d)])
		}
	}
}

@(test)
test_p1_happy_press_picks_the_move_of_the_pad_direction :: proc(t: ^testing.T) {
	// the same table through the real sim, P1 and P2 (P2 forward = Left): a single-frame press from Neutral
	Case :: struct {
		pad: Input, // P1 orientation
		id:  i32,
	}
	cases := [?]Case {
		{{.B1}, 1}, {{.Right, .B1}, 1}, {{.Left, .B1}, 13}, {{.Down, .B1}, 14}, {{.Down, .Right, .B1}, 9}, {{.Down, .Left, .B1}, 1},
		{{.B2}, 2}, {{.Right, .B2}, 11}, {{.Left, .B2}, 12}, {{.Down, .B2}, 2}, {{.Down, .Right, .B2}, 10}, {{.Down, .Left, .B2}, 15},
		{{.B3}, 3}, {{.Down, .Right, .B3}, 28}, {{.Left, .B3}, 26}, {{.B4}, 4}, {{.Down, .Left, .B4}, 25},
	}
	for c in cases {
		s: Game_State
		init(&s)
		step(&s, {c.pad, mirror(c.pad)})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == c.id, "P1 %v -> state %v atk %d, want row %d", c.pad, s.fighters[0].state, s.fighters[0].atk, c.id)
		testing.expectf(t, s.fighters[1].state == .Attack && s.fighters[1].atk == c.id, "P2 %v -> state %v atk %d, want row %d", mirror(c.pad), s.fighters[1].state, s.fighters[1].atk, c.id)
	}
}

@(test)
test_p1_happy_up_counts_as_neutral_and_extra_directions_do_not_select :: proc(t: ^testing.T) {
	for pad in ([?]Input{{.Up, .B2}, {.Up, .Right, .B2}, {.Up, .Left, .B2}}) {
		s: Game_State
		init(&s)
		step(&s, {pad, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == 2, "%v -> atk %d (u, u/f and u/b have no move: the right jab)", pad, s.fighters[0].atk)
	}
}

@(test)
test_p1_happy_the_direction_is_read_on_the_press_edge_frame :: proc(t: ^testing.T) {
	// d/f held, then `1` pressed 2 frames later while d/f is still held: d/f+1. `1` pressed first, d/f one frame AFTER it
	// (the press edge frame had neutral): the jab, the late direction does not rewrite the choice.
	s: Game_State
	init(&s)
	step(&s, {{.Down, .Right}, {}})
	step(&s, {{.Down, .Right}, {}})
	step(&s, {{.Down, .Right, .B1}, {}})
	testing.expect_value(t, s.fighters[0].atk, i32(9))
	r: Game_State
	init(&r)
	step(&r, {{.B1}, {}})
	step(&r, {{.Down, .Right, .B1}, {}})
	testing.expect_value(t, r.fighters[0].atk, i32(1))
}

// ---------------------------------------------------------------- HAPPY: every move starts and runs on its data

@(test)
test_p1_happy_every_move_starts_on_its_input_and_not_on_another_direction :: proc(t: ^testing.T) {
	for id in P1_SINGLES {
		row := attack_row(id)
		tr, ok := p1_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), fmt.tprintf("2 P2 %s\n3 P2 n", move_note(id)), 8, far = true)
		testing.expect(t, ok)
		first, count := p1_entries(&tr, 0, id)
		testing.expectf(t, first == 2 && count == 1, "%s: P1 entered at step %d, %d times", row.name, first, count)
		first, count = p1_entries(&tr, 1, id)
		testing.expectf(t, first == 2 && count == 1, "%s: P2 entered at step %d, %d times", row.name, first, count)
		// every OTHER direction of the same button never starts this row (unless it falls back to the same row)
		for d in Cmd_Dir {
			if d != row.dir && move_for_command(row.button, d) == id {
				testing.expectf(t, row.dir == .Neutral, "%s also starts on %v", row.name, d)
			}
		}
	}
}

@(test)
test_p1_happy_startup_active_recovery_equal_the_data_for_every_move :: proc(t: ^testing.T) {
	for id in P1_SINGLES {
		row := attack_row(id)
		tr, ok := p1_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), "", 2 + int(attack_total(row)) + 6, far = true)
		testing.expect(t, ok)
		first_active, active_n, last_attack := -1, 0, -1
		for i in 0 ..< tr.n {
			if tr.s[i].active[0] {
				if first_active < 0 {first_active = i}
				active_n += 1
			}
			if tr.s[i].st[0] == .Attack {last_attack = i}
		}
		testing.expectf(t, first_active == 2 + int(row.startup) - 1, "%s: first active step %d, want %d (startup %d)", row.name, first_active, 2 + int(row.startup) - 1, row.startup)
		testing.expectf(t, active_n == int(row.active), "%s: %d active steps, want %d", row.name, active_n, row.active)
		testing.expectf(t, last_attack == 2 + int(attack_total(row)) - 1, "%s: last Attack step %d, want %d (total %d)", row.name, last_attack, 2 + int(attack_total(row)) - 1, attack_total(row))
		testing.expect_value(t, tr.end.fighters[0].state, Fighter_State.Neutral)
		testing.expect_value(t, Hit_Kind(tr.end.fighters[0].out_kind), Hit_Kind.Whiff)
		testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), row.level)
	}
}

// ---------------------------------------------------------------- SYNC: measured frame advantage equals the data

@(test)
test_p1_sync_frame_advantage_on_block_and_hit_equals_the_data :: proc(t: ^testing.T) {
	// the documented advantages (roadmap Phase 1 + reference rows), as numbers: block / hit
	doc := [?][3]i32{{1, 1, 8}, {2, 0, 9}, {9, -3, 4}, {10, -9, 6}, {11, -6, 4}, {12, -11, 0}, {13, -9, 2}, {14, -8, 2}, {15, -10, -4}}
	for d in doc {
		id := d[0]
		m := attack_row(id)
		testing.expect_value(t, frame_advantage(m, .Blocked), d[1])
		testing.expect_value(t, frame_advantage(m, .Hit), d[2])
		for blocked in ([?]bool{true, false}) {
			tr, ok := p1_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), blocked ? "0 P2 b" : "", 170, wall = blocked)
			testing.expect(t, ok)
			a, dd := p1_free_steps(&tr)
			kind := blocked ? Hit_Kind.Blocked : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(tr.end.fighters[0].out_kind) == kind, "%s blocked=%v: out_kind %d", m.name, blocked, tr.end.fighters[0].out_kind)
			testing.expectf(t, i32(dd - a) == frame_advantage(m, kind), "%s blocked=%v: sim %d, data %d", m.name, blocked, dd - a, frame_advantage(m, kind))
		}
	}
}

@(test)
test_p1_sync_string_link_advantage_is_measured_from_the_link :: proc(t: ^testing.T) {
	doc := [?][3]i32{{16, -3, 6}, {17, -3, 6}, {18, -12, -7}, {19, -9, 2}}
	for first, k in P1_STARTERS {
		l := attack_row(attack_row(first).link_to)
		testing.expect_value(t, l.id, doc[k][0])
		testing.expect_value(t, frame_advantage(l, .Blocked), doc[k][1])
		testing.expect_value(t, frame_advantage(l, .Hit), doc[k][2])
		at := int(attack_row(first).cancel_from_frame) + 1
		for blocked in ([?]bool{true, false}) {
			tr, ok := p1_run(p1_string_script(first, at), blocked ? "0 P2 b" : "", 190, wall = blocked)
			testing.expect(t, ok)
			a, dd := p1_free_steps(&tr)
			kind := blocked ? Hit_Kind.Blocked : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(tr.end.fighters[0].out_kind) == kind, "%s blocked=%v: out_kind %d", l.name, blocked, tr.end.fighters[0].out_kind)
			testing.expectf(t, i32(dd - a) == frame_advantage(l, kind), "%s blocked=%v: sim %d, data %d", l.name, blocked, dd - a, frame_advantage(l, kind))
			testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), l.level)
		}
	}
}

// ---------------------------------------------------------------- HAPPY: the i10 punish floor

// The defender blocks the move (back held), then jabs on the very first step it is free (the press lands in the buffer
// during the blockstun). The attacker holds back: it blocks the jab when it is free on the step the jab goes active.
p1_punish :: proc(id: i32) -> Hit_Kind {
	// pass 1: when is the defender free?
	tr, _ := p1_run(fmt.tprintf("2 P1 %s\n3 P1 b", move_note(id)), "0 P2 b", 170, wall = true)
	_, d_free := p1_free_steps(&tr)
	// pass 2: P2 releases back and presses the jab on the step before it is free (buffered), P1 holds back
	p2 := fmt.tprintf("0 P2 b\n%d P2 1\n%d P2 n", d_free - 1, d_free)
	tr2, _ := p1_run(fmt.tprintf("2 P1 %s\n3 P1 b", move_note(id)), p2, 170, wall = true)
	return Hit_Kind(tr2.end.fighters[1].out_kind)
}

@(test)
test_p1_happy_i10_punish_floor_minus_10_is_punished_minus_9_is_safe :: proc(t: ^testing.T) {
	testing.expect_value(t, attack_row(1).startup, i32(10))
	testing.expect_value(t, attack_row(2).startup, i32(10)) // both jabs are i10
	// d/b+2 is -10 on block: the i10 jab connects first (the attacker is still in recovery when it goes active)
	testing.expect_value(t, frame_advantage(attack_row(15), .Blocked), i32(-10))
	kind := p1_punish(15)
	testing.expect_value(t, kind, Hit_Kind.Hit)
	// d/f+2 and b+1 are -9: the attacker is free on that very step, holds back, blocks the jab
	for id in ([?]i32{10, 13}) {
		testing.expect_value(t, frame_advantage(attack_row(id), .Blocked), i32(-9))
		k := p1_punish(id)
		testing.expectf(t, k == .Blocked, "row %d (-9): the jab was %v, it should be blocked", id, k)
	}
	// b+2 (-11) and d/b+2,2 (-12) are punished as well; the safe-ish moves (+1, 0, -3, -6, -8) are not punished either
	k := p1_punish(12)
	testing.expect_value(t, k, Hit_Kind.Hit)
	for id in ([?]i32{1, 2, 9, 11, 14}) {
		kk := p1_punish(id)
		testing.expectf(t, kk != .Hit, "row %d: an i10 jab punished it (%v)", id, kk)
	}
}

// ---------------------------------------------------------------- HAPPY: levels against stances (the 4-level matrix stays intact)

@(test)
test_p1_happy_high_is_ducked_and_mid_hits_crouchers_for_every_hand_move :: proc(t: ^testing.T) {
	for id in P1_SINGLES {
		row := attack_row(id)
		for st in ([?]Stance{.Crouch, .Crouch_Block}) {
			r := duel_run(id, st)
			if row.level == .High {
				testing.expectf(t, r.kind == .Whiff, "%s vs %v: %v (a High is ducked)", row.name, st, r.kind)
			} else {
				testing.expectf(t, r.kind == .Hit, "%s vs %v: %v (a Mid hits a crouching target)", row.name, st, r.kind)
			}
		}
		// the standing guard blocks both, an idle target eats both, a back-turned target is hit by both (bt tests)
		testing.expect_value(t, duel_run(id, .Standing_Back).kind, Hit_Kind.Blocked)
		testing.expect_value(t, duel_run(id, .Standing).kind, Hit_Kind.Hit)
		testing.expect_value(t, duel_run(id, .Guard).kind, Hit_Kind.Blocked)
		testing.expect_value(t, duel_run(id, .Crouch_Walk).kind, row.level == .High ? Hit_Kind.Whiff : Hit_Kind.Hit)
	}
}

@(test)
test_p1_happy_the_whole_matrix_holds_for_every_hand_move_and_both_sides :: proc(t: ^testing.T) {
	m := MATRIX
	for id in P1_SINGLES {
		for st in Stance {
			if st == .Airborne || st == .Sidestep || st == .Backdash || st == .Run {continue} // timing / range stances: covered by block tests for the graybox rows
			a := duel_run(id, st)
			b := duel_run(id, st, swap = true)
			want := m[st][int(attack_row(id).level)]
			testing.expectf(t, a.kind == want, "%s vs %v: %v want %v", attack_row(id).name, st, a.kind, want)
			testing.expectf(t, a.kind == b.kind && a.hits == b.hits && a.stun_n == b.stun_n, "%s vs %v: P1->P2 %v/%d, P2->P1 %v/%d", attack_row(id).name, st, a.kind, a.hits, b.kind, b.hits)
		}
	}
}

// ---------------------------------------------------------------- HAPPY: geometry

@(test)
test_p1_happy_hit_volume_band_reach_and_duration_per_move :: proc(t: ^testing.T) {
	for r in ATTACKS {
		if !is_hand_row(r.id) {continue}
		lo, hi := level_band(r.level)
		testing.expectf(t, r.level == .High ? (lo == BAND_HIGH_LO && hi == BAND_HIGH_HI) : (lo == BAND_MID_LO && hi == BAND_MID_HI), "%s: band", r.name)
		testing.expectf(t, r.reach >= FIXED_ONE * 9 / 10 && r.reach <= FIXED_ONE * 11 / 10 && r.radius >= FIXED_ONE * 3 / 10 && r.radius <= FIXED_ONE * 45 / 100, "%s: reach %d radius %d out of the hand range", r.name, r.reach, r.radius)
		// the range edge: connects at max range - 1 cm, whiffs at + 1 cm (the volume is separate from the 0.9 m pushbox)
		max_gap := r.reach + r.radius + PUSHBOX_RADIUS
		for off, i in ([?]Fixed{-FIXED_ONE / 100, FIXED_ONE / 100}) {
			s: Game_State
			init(&s)
			gap := max_gap + off
			s.fighters[0].pos = {fixed_neg(gap / 2), 0}
			s.fighters[1].pos = {gap / 2, 0}
			update_facing(&s)
			inject_attack(&s.fighters[0], r.id)
			step(&s, {{}, {}})
			testing.expectf(t, (s.fighters[0].has_hit != 0) == (i == 0), "%s: gap %d (max %d) hit=%v", r.name, gap, max_gap, s.fighters[0].has_hit != 0)
		}
	}
}

@(test)
test_p1_happy_pushbox_stays_separate_from_the_hit_volume :: proc(t: ^testing.T) {
	// the hand volumes reach past the 0.9 m pushbox, but a move never moves the attacker or pulls the defender in
	for id in P1_SINGLES {
		row := attack_row(id)
		testing.expect(t, row.reach + row.radius > PUSHBOX_MIN_DIST - PUSHBOX_RADIUS, "volume reaches beyond the target's own pushbox")
		tr, _ := p1_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), "", 120)
		testing.expectf(t, tr.end.fighters[0].pos.x == fixed_neg(GAP_STD / 2), "%s moved the attacker", row.name)
		d := tr.end.fighters[1].pos.x - tr.end.fighters[0].pos.x
		testing.expectf(t, d >= PUSHBOX_MIN_DIST, "%s: pushbox distance %d", row.name, d)
		testing.expect_value(t, tr.end.fighters[1].pos.x - GAP_STD / 2, test_push_defender(row, .Hit)) // ADR 0035
	}
}

// ---------------------------------------------------------------- HAPPY: counter-hit

@(test)
test_p1_happy_counter_hit_on_d_f_1_uses_ch_hitstun :: proc(t: ^testing.T) {
	m := attack_row(9)
	testing.expect_value(t, m.ch_hitstun, i32(25))
	// P2 starts its Low (startup 18) on the same step: P1's d/f+1 (startup 13) lands during P2's startup
	tr, ok := p1_run("2 P1 d/f+1\n3 P1 n", "2 P2 3\n3 P2 n", 40)
	testing.expect(t, ok)
	d := &tr.end.fighters[1]
	hit_step := 2 + int(m.startup) - 1
	testing.expect(t, tr.s[hit_step].ch[1], "P2 was not marked counter-hit on the hit step")
	testing.expect_value(t, tr.s[hit_step].stun[1], m.ch_hitstun)
	testing.expect_value(t, d.state, Fighter_State.Neutral) // the CH mark ended with the stun
	// not a CH on an idle defender: plain hitstun
	tr2, _ := p1_run("2 P1 d/f+1\n3 P1 n", "", 40)
	testing.expect_value(t, tr2.s[hit_step].stun[1], m.hitstun)
	testing.expect(t, !tr2.s[hit_step].ch[1])
	// the advantage on CH: +6 measured (first free step of the defender minus the attacker's)
	a, dd := p1_free_steps(&tr)
	testing.expect_value(t, i32(dd - a), frame_advantage(m, .Hit, true))
	testing.expect_value(t, frame_advantage(m, .Hit, true), i32(6))
}

@(test)
test_p1_happy_d_f_2_counter_hit_declares_a_launch_but_only_ch_hitstun_applies :: proc(t: ^testing.T) {
	m := attack_row(10)
	testing.expect(t, .Launches_On_CH in m.flags, "d/f+2 must declare Launches_On_CH")
	testing.expect_value(t, m.ch_hitstun, i32(36))
	tr, ok := p1_run("2 P1 d/f+2\n3 P1 n", "2 P2 d/b+3\n3 P2 n", 80) // P2 starts the 40 f graybox Absolute
	testing.expect(t, ok)
	hit_step := 2 + int(m.startup) - 1
	testing.expect(t, tr.s[hit_step].ch[1], "not a counter-hit")
	testing.expect_value(t, tr.s[hit_step].st[1], Fighter_State.Hit_Stun) // NOT Air_Hit: juggles are Phase 10
	testing.expect_value(t, tr.s[hit_step].stun[1], m.ch_hitstun)
	for i in 0 ..< tr.n {
		testing.expect(t, !is_knockdown_state(tr.s[i].st[1]), "the declared launch was implemented early")
	}
	a, dd := p1_free_steps(&tr)
	testing.expect_value(t, i32(dd - a), frame_advantage(m, .Hit, true))
}

// ---------------------------------------------------------------- HAPPY / SAD: strings

@(test)
test_p1_happy_string_link_starts_only_inside_its_window_buffer_included :: proc(t: ^testing.T) {
	for first in P1_STARTERS {
		row := attack_row(first)
		link := row.link_to
		testing.expect(t, row.cancel_from_frame >= row.startup + row.active, "a link window opens before the first hit is over")
		testing.expect(t, row.cancel_until_frame < attack_total(row), "the link window outlives the move")
		for at in 3 ..< 2 + int(attack_total(row)) + 8 {
			tr, ok := p1_run(p1_string_script(first, at), "", 2 + int(attack_total(row)) + 40, far = true)
			testing.expect(t, ok)
			want := p1_expected_link_step(first, at)
			got, count := p1_entries(&tr, 0, link)
			testing.expectf(t, got == want, "%s press at step %d: link at step %d, want %d", row.name, at, got, want)
			testing.expectf(t, count <= 1, "%s press at step %d: link entered %d times", row.name, at, count)
		}
	}
}

@(test)
test_p1_happy_buffered_follow_up_fires_once_and_the_link_runs_its_own_data :: proc(t: ^testing.T) {
	for first in P1_STARTERS {
		row := attack_row(first)
		link := attack_row(row.link_to)
		at := int(row.cancel_from_frame) + 1 - ATTACK_BUFFER_FRAMES // pressed as early as the buffer allows
		tr, ok := p1_run(p1_string_script(first, at), "", 2 + int(attack_total(row)) + int(attack_total(link)) + 30, far = true)
		testing.expect(t, ok)
		start, count := p1_entries(&tr, 0, link.id)
		testing.expect_value(t, start, int(row.cancel_from_frame) + 1)
		testing.expect_value(t, count, 1)
		// the link runs its own startup / active / recovery from its first step and ends in Neutral without a second move
		active_first, active_n, last := -1, 0, -1
		for i in start ..< tr.n {
			if tr.s[i].st[0] == .Attack && tr.s[i].atk[0] == link.id {last = i}
			if tr.s[i].active[0] && tr.s[i].atk[0] == link.id {
				if active_first < 0 {active_first = i}
				active_n += 1
			}
		}
		testing.expect_value(t, active_first, start + int(link.startup) - 1)
		testing.expect_value(t, active_n, int(link.active))
		testing.expect_value(t, last, start + int(attack_total(link)) - 1)
		testing.expect_value(t, tr.end.fighters[0].state, Fighter_State.Neutral) // the spent press did not start anything else
	}
}

@(test)
test_p1_happy_a_string_hits_twice_once_per_move_instance :: proc(t: ^testing.T) {
	for first in P1_STARTERS {
		row := attack_row(first)
		link := attack_row(row.link_to)
		tr, ok := p1_run(p1_string_script(first, int(row.cancel_from_frame) + 1), "", 2 + int(attack_total(row)) + int(attack_total(link)) + 20)
		testing.expect(t, ok)
		rises, hit_kinds := 0, 0
		prev_has: i32
		prev_kind: i32
		for i in 0 ..< tr.n {
			if tr.s[i].has_hit[0] == 1 && prev_has == 0 {rises += 1}
			prev_has = tr.s[i].has_hit[0]
			if tr.s[i].kind[0] == i32(Hit_Kind.Hit) && prev_kind != i32(Hit_Kind.Hit) {hit_kinds += 1}
			prev_kind = tr.s[i].kind[0]
		}
		testing.expectf(t, rises == 2, "%s: has_hit rose %d times, want 2 (one per move instance)", row.name, rises)
		link_hit := int(row.cancel_from_frame) + 1 + int(link.startup) - 1 // the link starts on step from + 1 and is active on its frame `startup`
		testing.expect_value(t, tr.s[link_hit].stun[1], link.hitstun) // the defender is re-stunned with the LINK's hitstun
		testing.expect_value(t, tr.s[link_hit].st[1], Fighter_State.Hit_Stun)
		testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), link.level)
	}
}

@(test)
test_p1_happy_string_levels_are_the_documented_pairs :: proc(t: ^testing.T) {
	// 1,2 (High, High)  2,1 (High, Mid)  d/b+2,2 (Mid, High)  b+2,1 (Mid, Mid)
	want := [?][2]Hit_Level{{.High, .High}, {.High, .Mid}, {.Mid, .High}, {.Mid, .Mid}}
	for first, k in P1_STARTERS {
		testing.expect_value(t, attack_row(first).level, want[k][0])
		testing.expect_value(t, attack_row(attack_row(first).link_to).level, want[k][1])
	}
}

@(test)
test_p1_sad_a_press_after_the_window_never_links_and_never_double_fires :: proc(t: ^testing.T) {
	for first in P1_STARTERS {
		row := attack_row(first)
		link := row.link_to
		// the first move is BLOCKED, then recovers past its window; the follow-up button comes too late
		for at in int(row.cancel_until_frame) + 2 ..< int(attack_total(row)) + 6 {
			tr, ok := p1_run(p1_string_script(first, at), "0 P2 b", 2 + int(attack_total(row)) + 60, wall = true)
			testing.expect(t, ok)
			got, _ := p1_entries(&tr, 0, link)
			testing.expectf(t, got == -1, "%s: a press at step %d (window ends at step %d) linked at step %d", row.name, at, int(row.cancel_until_frame) + 1, got)
		}
		// the same button pressed from Neutral is the plain neutral move, never the link row
		tr, _ := p1_run(fmt.tprintf("2 P1 %d\n3 P1 n", int(attack_row(link).button) - int(Button.B1) + 1), "", 12, far = true)
		got, _ := p1_entries(&tr, 0, link)
		testing.expect_value(t, got, -1)
	}
}

@(test)
test_p1_sad_a_whiffed_first_hit_still_links_and_an_interrupted_first_move_does_not :: proc(t: ^testing.T) {
	first := i32(1)
	row := attack_row(first)
	// whiff: nobody in reach, the follow-up still comes out (documented)
	tr, _ := p1_run(p1_string_script(first, int(row.cancel_from_frame) + 1), "", 80, far = true)
	got, _ := p1_entries(&tr, 0, row.link_to)
	testing.expect_value(t, got, int(row.cancel_from_frame) + 1)
	// P2's jab (pressed at step 2, active at step 11) hits P1 during the startup of P1's own jab (pressed at step 4): the
	// first move is gone, the follow-up press at step 10 does not link
	tr2, _ := p1_run("4 P1 1\n5 P1 n\n10 P1 2\n11 P1 n", "2 P2 1\n3 P2 n", 80)
	got2, _ := p1_entries(&tr2, 0, row.link_to)
	testing.expect_value(t, got2, -1)
	testing.expect_value(t, tr2.s[11].st[0], Fighter_State.Hit_Stun)
}

@(test)
test_p1_happy_ws_hands_from_the_crouch_rise_are_built_in_phase_6a :: proc(t: ^testing.T) {
	// ADR 0034 (Phase 6a): WS+1 / WS+2 (a hand out of the Rising window) are rows 54 / 55
	for e in ([?][2]i32{{i32(Button.B1), 54}, {i32(Button.B2), 55}}) {
		s: Game_State
		init(&s)
		enter_state(&s.fighters[0], .Rising)
		step(&s, {{Button(e[0])}, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == e[1], "a press in Rising started %v row %d, want %d", s.fighters[0].state, s.fighters[0].atk, e[1])
	}
	// and every non-free state still ignores the hand buttons (the Phase 0 list), checked on a few
	for st in ([?]Fighter_State{.Sidestep, .Dash_F, .Backdash, .Pre_Jump, .Hit_Stun, .Block_Stun}) {
		s: Game_State
		init(&s)
		enter_state(&s.fighters[0], st)
		s.fighters[0].stun_len = 30
		step(&s, {{.B1, .B2}, {}})
		testing.expectf(t, s.fighters[0].state != .Attack, "%v started an attack", st)
	}
}

// ---------------------------------------------------------------- SAD: opposite cardinals and attack buttons

@(test)
test_p1_sad_opposite_cardinals_do_not_select_forward_or_back_moves :: proc(t: ^testing.T) {
	// ADR 0018: f+b is neutral, u+d is neutral; the remaining direction still counts
	Case :: struct {
		pad: Input,
		id:  i32,
	}
	cases := [?]Case {
		{{.Left, .Right, .B2}, 2}, // f+b -> neutral: the right jab, NOT f+2 and NOT b+2
		{{.Left, .Right, .B1}, 1}, // NOT b+1
		{{.Left, .Right, .Down, .B1}, 14}, // f+b cancelled, d remains: d+1
		{{.Left, .Right, .Down, .B2}, 2}, // d+2 has no row: neutral
		{{.Up, .Down, .Right, .B2}, 11}, // u+d cancelled, f remains: f+2
		{{.Up, .Down, .Left, .B2}, 12}, // b+2
		{{.Up, .Down, .Left, .Right, .B2}, 2},
		{{.Up, .Down, .Left, .Right, .B1}, 1},
	}
	for c in cases {
		s: Game_State
		init(&s)
		step(&s, {c.pad, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == c.id, "%v -> atk %d, want %d", c.pad, s.fighters[0].atk, c.id)
	}
}

@(test)
test_p1_sad_up_never_selects_a_kick_either :: proc(t: ^testing.T) {
	// u, u/f and u/b have no move on any button (jumping kicks are Phase 6): buttons 3 and 4 give their neutral row
	for pad in ([?]Input{{.Up}, {.Up, .Right}, {.Up, .Left}}) {
		for b, i in ([?]Button{.B3, .B4}) {
			s: Game_State
			init(&s)
			step(&s, {pad + {b}, {}})
			testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == i32(3 + i), "%v + %v -> atk %d", pad, b, s.fighters[0].atk)
		}
	}
}

// ---------------------------------------------------------------- POISON / ZERO

@(test)
test_p1_poison_corrupted_move_ids_are_sanitized :: proc(t: ^testing.T) {
	for bad in ([?]i32{-1, 0, 5, 6, 7, 8, 20, 99, max(i32), min(i32)}) {
		s: Game_State
		duel_init(&s)
		s.fighters[0].state = .Attack
		s.fighters[0].atk = bad
		step(&s, {{}, {}})
		f := &s.fighters[0]
		valid := is_move_row(clamp(bad, 0, ATTACK_ROWS)) // sanitize clamps an out-of-range id to the table first (a wake row 5..8 is never a move)
		testing.expectf(t, valid ? f.state == .Attack : f.state == .Neutral, "atk %d: state %v", bad, f.state)
		testing.expectf(t, f.atk == 0 || is_move_row(f.atk), "atk %d left %d", bad, f.atk)
		testing.expect(t, check_invariants(&s, 1) == "")
	}
	// a link id in the Attack state is a legal row on its own: it runs to its end like any move
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], 16)
	run(&s, {}, {}, int(attack_total(attack_row(16))) + 4)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].atk, i32(0))
}

@(test)
test_p1_poison_corrupted_link_window_inputs_never_double_fire :: proc(t: ^testing.T) {
	// every pad value (all 8 bits and junk above) pressed at every step of a string: invariants hold, the link row is entered at most once
	first := i32(1)
	for pad in 0 ..< 256 {
		s: Game_State
		duel_init(&s)
		entries, prev := 0, false
		for i in 0 ..< 70 {
			p := i == 2 ? Input{.B1} : (i >= 8 && i <= 30 ? transmute(Input)u16(pad | 0xAB00) : Input{})
			step(&s, {p, {}})
			on := s.fighters[0].state == .Attack && s.fighters[0].atk == attack_row(first).link_to
			if on && !prev {entries += 1}
			prev = on
			if msg := check_invariants(&s, i + 1); msg != "" {
				testing.expectf(t, false, "pad %x step %d: %s", pad, i, msg)
				return
			}
		}
		testing.expectf(t, entries <= 1, "pad %x: link entered %d times", pad, entries)
	}
}

@(test)
test_p1_zero_defaults_are_inert :: proc(t: ^testing.T) {
	m: Move_Def
	testing.expect(t, m.link_to == 0 && m.cancel_until_frame == 0 && m.dir == .Neutral && m.source == .Graybox)
	testing.expect_value(t, move_for_command(.Up, .Neutral), i32(0)) // a direction is not an attack button
	testing.expect_value(t, move_for_command(.Left, .DF), i32(0))
	// no press, no move: an empty pad from init never starts an attack
	s: Game_State
	init(&s)
	run(&s, {}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].atk, i32(0))
}

// ---------------------------------------------------------------- SYNC: mirror, rollback

@(test)
test_p1_sync_mirror_hash_for_every_move_both_sides_same_script :: proc(t: ^testing.T) {
	scripts := [?]string{"2 %s 1\n3 %s n", "2 %s 2\n3 %s n", "2 %s d/f+1\n3 %s n", "2 %s d/f+2\n3 %s n", "2 %s f+2\n3 %s n", "2 %s b+2\n3 %s n", "2 %s b+1\n3 %s n", "2 %s d+1\n3 %s n", "2 %s d/b+2\n3 %s n", "2 %s 1\n3 %s n\n13 %s 2\n14 %s n"}
	for line in scripts {
		l1, l2: string
		if line == scripts[len(scripts) - 1] {
			l1, l2 = fmt.tprintf(line, "P1", "P1", "P1", "P1"), fmt.tprintf(line, "P2", "P2", "P2", "P2")
		} else {
			l1, l2 = fmt.tprintf(line, "P1", "P1"), fmt.tprintf(line, "P2", "P2")
		}
		s, ok := p0_duel(l1, l2, 100)
		testing.expect(t, ok)
		x, y := &s.fighters[0], &s.fighters[1]
		same := x.state == y.state && x.state_frame == y.state_frame && x.stun_len == y.stun_len && x.block_stance == y.block_stance && x.out_kind == y.out_kind
		same &&= x.out_level == y.out_level && x.has_hit == y.has_hit && x.atk == y.atk && x.push_left == y.push_left && x.kd_orient == y.kd_orient
		testing.expectf(t, same, "%q: the two sides diverged (%v vs %v)", l1, x.state, y.state)
		testing.expect_value(t, x.pos.x, fixed_neg(y.pos.x))
		testing.expect_value(t, x.pos.z, y.pos.z)
	}
}

@(test)
test_p1_sync_mirrored_roles_give_the_mirrored_result :: proc(t: ^testing.T) {
	for id in P1_SINGLES {
		a := duel_run(id, .Standing_Back)
		b := duel_run(id, .Standing_Back, swap = true)
		testing.expectf(t, a.kind == b.kind && a.hits == b.hits && a.contact == b.contact && a.stun_n == b.stun_n, "%s: P1->P2 and P2->P1 differ", attack_row(id).name)
	}
}

@(test)
test_p1_sync_rollback_inside_a_string_restores_exactly :: proc(t: ^testing.T) {
	N :: 110
	for first in P1_STARTERS {
		row := attack_row(first)
		p1 := p1_string_script(first, int(row.cancel_from_frame) + 1)
		p2 := "0 P2 b"
		ref, _ := p0_duel(p1, p2, N)
		for at in 0 ..< 90 {
			sc, ok := note_make(p1, p2, N)
			testing.expect(t, ok)
			s: Game_State
			duel_init(&s)
			snap_s: Game_State
			snap_sc: Note_Script
			for i in 0 ..< N {
				if i == at {snap_s, snap_sc = s, sc}
				_ = note_step(&sc, &s)
			}
			s, sc = snap_s, snap_sc // roll back to frame `at` (inside the first move, at the link, inside the link) and re-simulate
			for note_step(&sc, &s) {}
			note_free(&sc)
			testing.expectf(t, s == ref, "%s: rollback from step %d diverged", row.name, at)
			if s != ref {break}
		}
	}
}

// ---------------------------------------------------------------- CHAOS

@(test)
test_p1_chaos_every_hand_move_is_reached_and_invariants_hold :: proc(t: ^testing.T) {
	seen: [ATTACK_ROWS + 1]bool
	for sd in 0 ..< chaos_seeds(4) {
		seed := u64(21000 + sd)
		r := rng_seed(seed)
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if f.state == .Attack && f.state_frame == 0 {seen[f.atk] = true}
			}
		}
	}
	for id in ([?]i32{1, 2, 3, 4, 9, 10, 11, 12, 13, 14, 15}) {
		testing.expectf(t, seen[id], "the fuzz never started row %d (%s)", id, attack_row(id).name)
	}
	links := 0 // a link needs the right follow-up press inside a short window: at least one must show up (make fuzz reaches all four)
	for id in 16 ..= 19 {
		if seen[id] {links += 1}
	}
	testing.expect(t, links >= 1, "the fuzz never produced a string link")
}

@(test)
test_p1_chaos_mirror_symmetry_with_hand_moves :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(21500 + sd)
		r := rng_seed(seed)
		fz: Fuzzer
		fz.attacks = true
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			a := fz_next(&fz, &r)
			step(&s, {a, mirror(a)})
			p1, p2 := &s.fighters[0], &s.fighters[1]
			same := p2.pos.x == fixed_neg(p1.pos.x) && p2.pos.z == p1.pos.z && p1.state == p2.state && p1.atk == p2.atk && p1.has_hit == p2.has_hit
			same &&= p1.state_frame == p2.state_frame && p1.stun_len == p2.stun_len && p1.out_kind == p2.out_kind && p1.out_level == p2.out_level
			if !same {
				su_fail(t, "hand-move mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}
