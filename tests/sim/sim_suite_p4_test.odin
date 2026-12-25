package sim_tests

// CATEGORY: P4. Roadmap Phase 4, chords (ADR 0028): `1+2` / `3+4` and their directional rows (`f+1+2` `d/f+1+2` `b+1+2` `d+3+4`), the
// chord window of CHORD_WINDOW_FRAMES (a second button up to 2 frames after the first, either order, is the chord; 3 frames apart are
// two presses), the chord replacing a single that already started (no dead frame), a chord inside a string link window, the reserved
// pairs 1+3 / 2+4 / 1+4 / 2+3 (inert), the inert stance chords (d/b+1+2, b+3+4, f+3+4: Phase 7), every movement state, the frame
// data of the six rows, rollback and the P1 / P2 mirror. Scripts use the notation helper of Phase 0.
// Run only these: make test-cat CAT=p4

import "core:fmt"
import "core:strings"
import "core:testing"

P4_FIRST :: 48
P4_LAST :: 53

P4_Chord :: struct {
	note: string, // notation, P1 style
	id:   i32,
	pad:  Input, // the same pad, P1 style
	cmd:  Chord,
}

P4_CHORDS := [?]P4_Chord {
	{"1+2", 48, {.B1, .B2}, .Hands},
	{"f+1+2", 49, {.Right, .B1, .B2}, .Hands},
	{"d/f+1+2", 50, {.Down, .Right, .B1, .B2}, .Hands},
	{"b+1+2", 51, {.Left, .B1, .B2}, .Hands},
	{"3+4", 52, {.B3, .B4}, .Legs},
	{"d+3+4", 53, {.Down, .B3, .B4}, .Legs},
}

// The reserved cross-limb pairs: throws (Phase 9) and Heat Burst (Phase 13). They start NOTHING today.
P4_RESERVED := [?][2]string{{"1", "3"}, {"2", "4"}, {"1", "4"}, {"2", "3"}}

// Attack ticks (steps whose P1 state is Attack) of a trace, and the first step a P1 Attack was active.
p4_attack_ticks :: proc(tr: ^P3_Trace) -> (ticks, active: int) {
	for i in 0 ..< tr.n {
		if tr.s[i].st[0] == .Attack {ticks += 1}
		if tr.s[i].active[0] {active += 1}
	}
	return
}

// Number of move entries of P1 in a trace (every step an Attack is at its frame 0) and their rows.
p4_entries :: proc(tr: ^P3_Trace) -> (n: int, rows: [8]i32) {
	for i in 0 ..< tr.n {
		if tr.s[i].st[0] == .Attack && tr.s[i].sf[0] == 0 {
			if n < len(rows) {rows[n] = tr.s[i].atk[0]}
			n += 1
		}
	}
	return
}

// The notation of a pair sorted ascending (`1+2`, never `2+1`).
p4_pair :: proc(a, b: string) -> string {
	return a < b ? fmt.tprintf("%s+%s", a, b) : fmt.tprintf("%s+%s", b, a)
}

// "a" pressed at step 2, "b" pressed `gap` steps later. `hold`: the first button stays down (`a+b` on the second step); else it is released.
p4_two_presses :: proc(a, b: string, gap: int, hold: bool) -> string {
	if gap == 0 {
		return fmt.tprintf("2 P1 %s\n3 P1 n", p4_pair(a, b))
	}
	bld := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&bld, "2 P1 %s", a)
	if !hold && gap >= 2 {
		fmt.sbprintf(&bld, "\n3 P1 n") // released before the second press
	}
	fmt.sbprintf(&bld, "\n%d P1 %s\n%d P1 n", 2 + gap, hold ? p4_pair(a, b) : b, 3 + gap)
	return strings.to_string(bld)
}

// ---------------------------------------------------------------- HAPPY: the data and the command table

@(test)
test_p4_happy_chord_rows_are_pinned_to_the_reference_and_tagged :: proc(t: ^testing.T) {
	// id, level, startup, block adv, hit adv, source, button, dir, chord
	Want :: struct {
		id:      i32,
		lvl:     Hit_Level,
		startup: i32,
		blk, hit: i32,
		src:     Move_Source,
		btn:     Button,
		dir:     Cmd_Dir,
		chord:   Chord,
	}
	want := [?]Want {
		{48, .Mid, 13, -14, 12, .Jin_TK8, .B1, .Neutral, .Hands}, // Median Line Destruction i13 -14 +12a
		{49, .High, 14, -6, 21, .Jin_TK8, .B1, .F, .Hands}, // Double Chamber Punch i14 -6 +21a
		{50, .Mid, 17, -12, 3, .Placeholder, .B1, .DF, .Hands}, // Jin has no d/f+1+2
		{51, .Mid, 23, -12, 6, .Jin_TK8, .B1, .B, .Hands}, // Suigetsu Strike i23~24 -12 +6
		{52, .Mid, 16, -13, 3, .Placeholder, .B3, .Neutral, .Legs}, // Jin has no standing 3+4
		{53, .Mid, 15, -19, 32, .Jin_TK8, .B3, .D, .Legs}, // Double Lift Kick i15 -19 +32a
	}
	testing.expect_value(t, len(ATTACKS), 57) // 53 chords and strings + the four Phase 6a stance rows (ADR 0034)
	for w in want {
		r := attack_row(w.id)
		testing.expectf(t, r.level == w.lvl && r.startup == w.startup && r.source == w.src && r.button == w.btn && r.dir == w.dir && r.chord == w.chord, "row %d: %v", w.id, r)
		testing.expect_value(t, frame_advantage(r, .Blocked), w.blk)
		testing.expect_value(t, frame_advantage(r, .Hit), w.hit)
		testing.expectf(t, .String_Link not_in r.flags && r.link_to == 0, "row %d: a chord is never a link", w.id)
		testing.expect_value(t, r.damage, i32(0))
		launch := w.id == 48 || w.id == 49 || w.id == 53
		testing.expectf(t, (.Launches_On_Hit in r.flags) == launch, "row %d: Launches_On_Hit %v", w.id, .Launches_On_Hit in r.flags)
		testing.expect_value(t, (.High_Crush in r.flags), w.id == 53)
	}
	testing.expect_value(t, int(attack_press(48) == Input{.B1, .B2}) + int(attack_press(52) == Input{.B3, .B4}) + int(attack_press(1) == Input{.B1}), 3)
}

@(test)
test_p4_happy_the_chord_table_and_the_single_table_never_mix :: proc(t: ^testing.T) {
	// chord lookup: the exact direction row, else the neutral row of the chord, else nothing for the stance chords (Phase 7)
	want := [?]struct {
		c:   Chord,
		d:   Cmd_Dir,
		id:  i32,
	} {
		{.Hands, .Neutral, 48}, {.Hands, .F, 49}, {.Hands, .DF, 50}, {.Hands, .B, 51}, {.Hands, .D, 48}, {.Hands, .DB, 0},
		{.Legs, .Neutral, 52}, {.Legs, .D, 53}, {.Legs, .DF, 52}, {.Legs, .DB, 52}, {.Legs, .F, 0}, {.Legs, .B, 0},
		{.None, .Neutral, 0},
	}
	for w in want {
		testing.expectf(t, chord_for_command(w.c, w.d) == w.id, "chord %v dir %v: row %d, want %d", w.c, w.d, chord_for_command(w.c, w.d), w.id)
	}
	for b in ATTACK_BUTTONS {
		for d in Cmd_Dir {
			testing.expect(t, attack_row(move_for_command(b, d)).chord == .None, "a single press resolved to a chord row")
		}
	}
}

// ---------------------------------------------------------------- HAPPY: same-frame chords and the chord window

@(test)
test_p4_happy_a_same_frame_chord_starts_its_row_and_the_startup_counts_from_that_frame :: proc(t: ^testing.T) {
	for c in P4_CHORDS {
		tr, ok := p3_run(fmt.tprintf("2 P1 %s\n3 P1 n", c.note), "", 120, far = true)
		testing.expect(t, ok)
		first, count := p1_entries_p3(&tr, c.id)
		testing.expectf(t, first == 2 && count == 1, "%s: row %d entered at step %d, %d times", c.note, c.id, first, count)
		n, rows := p4_entries(&tr)
		testing.expectf(t, n == 1 && rows[0] == c.id, "%s: %d entries %v (a single must never start)", c.note, n, rows[:n])
		row := attack_row(c.id)
		active := -1
		for i in 0 ..< tr.n {
			if tr.s[i].active[0] {active = i;break}
		}
		testing.expectf(t, active == 2 + int(row.startup) - 1, "%s: first active step %d, want %d", c.note, active, 2 + int(row.startup) - 1)
	}
}

@(test)
test_p4_happy_one_and_two_frame_forgiveness_in_both_orders_replaces_the_single_without_a_dead_frame :: proc(t: ^testing.T) {
	Case :: struct {
		a, b: string, // first button, second button
		id:   i32,
		first: i32, // the single that starts on the first press
	}
	cases := [?]Case{{"1", "2", 48, 1}, {"2", "1", 48, 2}, {"3", "4", 52, 3}, {"4", "3", 52, 4}}
	for c in cases {
		for gap in 1 ..= CHORD_WINDOW_FRAMES {
			for hold in 0 ..< 2 {
				script := p4_two_presses(c.a, c.b, gap, hold == 1)
				tr, ok := p3_run(script, "", 120, far = true)
				testing.expect(t, ok)
				ctx := fmt.tprintf("%s then %s %d f apart (%s)", c.a, c.b, gap, hold == 1 ? "first held" : "first released")
				// the single starts on its own press frame, the chord replaces it on the second press frame: no step in between is free
				testing.expectf(t, tr.s[2].st[0] == .Attack && tr.s[2].atk[0] == c.first, "%s: step 2 is %v row %d", ctx, tr.s[2].st[0], tr.s[2].atk[0])
				at := 2 + gap
				for i in 2 ..= at {
					testing.expectf(t, tr.s[i].st[0] == .Attack, "%s: step %d is %v (a dead frame)", ctx, i, tr.s[i].st[0])
				}
				testing.expectf(t, tr.s[at].atk[0] == c.id && tr.s[at].sf[0] == 0, "%s: step %d row %d frame %d, want the chord %d at frame 0", ctx, at, tr.s[at].atk[0], tr.s[at].sf[0], c.id)
				n, rows := p4_entries(&tr)
				testing.expectf(t, n == 2 && rows[0] == c.first && rows[1] == c.id, "%s: entries %v", ctx, rows[:n])
				// the startup is measured from the CHORD frame, and the single never reached an active frame
				first_active := -1
				for i in 0 ..< tr.n {
					if tr.s[i].active[0] {first_active = i;break}
				}
				want := at + int(attack_row(c.id).startup) - 1
				testing.expectf(t, first_active == want, "%s: first active step %d, want %d (chord frame %d + startup)", ctx, first_active, want, at)
				for i in 0 ..< tr.n {
					testing.expectf(t, !(tr.s[i].active[0] && tr.s[i].atk[0] == c.first), "%s: the replaced single %d went active", ctx, c.first)
				}
				testing.expectf(t, Hit_Kind(tr.s[tr.n - 1].kind[0]) != .Hit, "%s: a hit was recorded", ctx)
			}
		}
	}
}

@(test)
test_p4_happy_three_frames_apart_are_two_separate_presses_not_a_chord :: proc(t: ^testing.T) {
	for pair in ([?][2]string{{"1", "2"}, {"2", "1"}, {"3", "4"}, {"4", "3"}}) {
		tr, ok := p3_run(p4_two_presses(pair[0], pair[1], CHORD_WINDOW_FRAMES + 1, false), "", 120, far = true)
		testing.expect(t, ok)
		for id in P4_FIRST ..= P4_LAST {
			e, _ := p1_entries_p3(&tr, i32(id))
			testing.expectf(t, e < 0, "%s then %s 3 f apart: chord row %d started at step %d", pair[0], pair[1], id, e)
		}
		first := pair[0] == "1" ? i32(1) : pair[0] == "2" ? 2 : pair[0] == "3" ? 3 : 4
		e, _ := p1_entries_p3(&tr, first)
		testing.expectf(t, e == 2, "the first press must start its own move at step 2, got %d", e)
		n, _ := p4_entries(&tr)
		testing.expectf(t, n == 1, "%s then %s: %d moves, the second press (not buffered long enough for a link) is lost", pair[0], pair[1], n)
	}
}

@(test)
test_p4_happy_a_second_press_inside_the_buffer_that_is_a_real_string_still_links :: proc(t: ^testing.T) {
	// `1` then `2` 10 steps later is the string 1,2 (row 16) and no chord: the chord window is 2 frames, not the 4 f buffer
	tr, ok := p3_run("2 P1 1\n3 P1 n\n13 P1 2\n14 P1 n", "", 120, far = true)
	testing.expect(t, ok)
	e, _ := p1_entries_p3(&tr, 16)
	testing.expectf(t, e == 13, "1,2 string started at step %d, want 13", e)
	e48, _ := p1_entries_p3(&tr, 48)
	testing.expect_value(t, e48, -1)
}

// ---------------------------------------------------------------- HAPPY: chords inside strings and buffers

@(test)
test_p4_happy_a_chord_pressed_in_a_string_link_window_is_the_chord_not_the_link :: proc(t: ^testing.T) {
	// parent move pressed at step 2 (its window opens at parent frame `cancel_from_frame` = step 2 + from - 1), whiffing (far start)
	Case :: struct {
		parent: string,
		chord:  string,
		id:     i32,
		links:  []i32, // every link of that parent: none may start
	}
	cases := [?]Case {
		{"1", "1+2", 48, {16, 33, 34}},
		{"1", "3+4", 52, {16, 33, 34}},
		{"2", "3+4", 52, {17, 41}},
		{"2", "1+2", 48, {17, 41}},
		{"3", "1+2", 48, {46}},
		{"d/f+1", "3+4", 52, {43}},
	}
	for c in cases {
		pid := p4_parent_id(c.parent)
		from := int(attack_row(pid).cancel_from_frame)
		at := 2 + from // inside the window (frame from + 1)
		tr, ok := p3_run(fmt.tprintf("2 P1 %s\n3 P1 n\n%d P1 %s\n%d P1 n", c.parent, at, c.chord, at + 1), "", 160, far = true)
		testing.expect(t, ok)
		e, count := p1_entries_p3(&tr, c.id)
		testing.expectf(t, e == at && count == 1, "%s then %s in the window: chord row %d at step %d x%d, want step %d", c.parent, c.chord, c.id, e, count, at)
		for l in c.links {
			le, _ := p1_entries_p3(&tr, l)
			testing.expectf(t, le < 0, "%s then %s: the link row %d fired as well (step %d)", c.parent, c.chord, l, le)
		}
		n, _ := p4_entries(&tr)
		testing.expectf(t, n == 2, "%s then %s: %d moves, want parent + chord", c.parent, c.chord, n)
	}
}

p4_parent_id :: proc(note: string) -> i32 {
	switch note {
	case "1":
		return 1
	case "2":
		return 2
	case "3":
		return 3
	case "d/f+1":
		return 9
	}
	return 0
}

@(test)
test_p4_happy_a_chord_pressed_early_waits_for_the_window_and_one_pressed_late_waits_for_the_end :: proc(t: ^testing.T) {
	jab := attack_row(1)
	open := 2 + int(jab.cancel_from_frame) - 1 // first step of the 1,x window
	// early (inside the 4 f buffer before the window opens): the chord takes the link's place the step the window opens
	tr, _ := p3_run(fmt.tprintf("2 P1 1\n3 P1 n\n%d P1 1+2\n%d P1 n", open - 3, open - 2), "", 160, far = true)
	e, _ := p1_entries_p3(&tr, 48)
	testing.expectf(t, e == open, "an early chord starts at step %d, want %d (the window opens)", e, open)
	e16, _ := p1_entries_p3(&tr, 16)
	testing.expect_value(t, e16, -1)
	// late (after the window closed, inside the buffer of the move's end): it fires the step the jab ends, once
	end := 2 + int(attack_total(jab))
	tr, _ = p3_run(fmt.tprintf("2 P1 1\n3 P1 n\n%d P1 1+2\n%d P1 n", end - 3, end - 2), "", 160, far = true)
	count: int
	e, count = p1_entries_p3(&tr, 48)
	testing.expectf(t, e == end && count == 1, "a late chord starts at step %d x%d, want %d once", e, count, end)
	// too early (older than the buffer, window still closed): lost
	tr, _ = p3_run(fmt.tprintf("2 P1 1\n3 P1 n\n%d P1 1+2\n%d P1 n", open - 6, open - 5), "", 160, far = true)
	e, _ = p1_entries_p3(&tr, 48)
	testing.expectf(t, e < 0, "a chord older than the buffer must be lost, started at %d", e)
}

@(test)
test_p4_happy_no_double_fire_and_holding_both_buttons_never_repeats :: proc(t: ^testing.T) {
	for c in P4_CHORDS {
		// the chord is pressed once and both buttons stay down for the whole run
		tr, ok := p3_run(fmt.tprintf("2 P1 %s", c.note), "", 200, far = true)
		testing.expect(t, ok)
		n, rows := p4_entries(&tr)
		testing.expectf(t, n == 1 && rows[0] == c.id, "%s held: %d moves %v", c.note, n, rows[:n])
		// the chord pressed and released, then tapped again long after the move: two moves, not three or one
		tr, _ = p3_run(fmt.tprintf("2 P1 %s\n3 P1 n\n100 P1 %s\n101 P1 n", c.note, c.note), "", 200, far = true)
		n, rows = p4_entries(&tr)
		testing.expectf(t, n == 2 && rows[0] == c.id && rows[1] == c.id, "%s twice: %d moves %v", c.note, n, rows[:n])
	}
}

// ---------------------------------------------------------------- HAPPY: every movement state

P4_Class :: struct {
	name: string,
	pad:  Input,
	id:   i32,
	dir:  Cmd_Dir,
}

@(test)
test_p4_happy_every_chord_from_every_movement_state_starts_the_same_row_with_the_same_buffer :: proc(t: ^testing.T) {
	cells := 0
	for st in Fighter_State {
		if st in T2_NO_ATTACK {continue}
		for c in P4_CHORDS {
			e_who: [2]int
			for who in 0 ..< 2 {
				padn := st == .Crouch_Dash ? 20 : 2
				e := -1
				for t0 in 1 ..= 100 {
					n, row := t2_press(st, who, c.pad, t0, padn, t0 + 12)
					if n == t0 {
						e = t0
						testing.expectf(t, row == c.id, "%v P%d %s: started row %d, want %d", st, who + 1, c.note, row, c.id)
						break
					}
				}
				e_who[who] = e
				testing.expectf(t, e > 0, "%v P%d %s never starts a move within 100 steps", st, who + 1, c.note)
				if e < 0 {continue}
				for k in 1 ..= 5 {
					if e - k < 1 {break}
					n, _ := t2_press(st, who, c.pad, e - k, padn, e + 6)
					if k <= ATTACK_BUFFER_FRAMES {
						testing.expectf(t, n >= 0 && n <= e, "%v P%d %s: a chord %d steps before step %d (first accepting) is LOST (started at %d)", st, who + 1, c.note, k, e, n)
					} else {
						testing.expectf(t, n != e, "%v P%d %s: a chord %d steps early still fires (the buffer is %d)", st, who + 1, c.note, k, ATTACK_BUFFER_FRAMES)
					}
				}
				cells += 1
			}
			testing.expectf(t, e_who[0] == e_who[1], "%v %s: P1 first accepting step %d, P2 %d", st, c.note, e_who[0], e_who[1])
		}
	}
	testing.expect(t, cells >= 40 * 6 * 2, "too few cells checked")
}

@(test)
test_p4_happy_the_run_guard_sidewalk_and_crouch_states_chord_on_the_press_step :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for st in ([?]Fighter_State{.Run, .Guard, .Sidewalk, .Crouch, .Crouch_Block, .Crouch_Walk, .Walk_F, .Walk_B, .Neutral}) {
			for c in P4_CHORDS {
				n, row := t2_press(st, who, c.pad, 1, 2, 4)
				testing.expectf(t, n == 1 && row == c.id, "%v P%d %s starts at step %d row %d (want step 1 row %d)", st, who + 1, c.note, n, row, c.id)
			}
		}
	}
}

@(test)
test_p4_happy_chord_keys_are_not_eaten_by_the_stance_key_cancel_rows :: proc(t: ^testing.T) {
	// b+1+2 out of Sidestep / Dash_F / Backdash / Run / Crouch_Dash / Rising is the chord, not a guard cancel (ADR 0022 rule, chords too)
	for who in 0 ..< 2 {
		for st in ([?]Fighter_State{.Sidestep, .Dash_F, .Backdash, .Run, .Crouch_Dash, .Rising}) {
			for c in P4_CHORDS {
				if c.pad == (Input{.B1, .B2}) || c.pad == (Input{.B3, .B4}) {continue}
				padn := st == .Crouch_Dash ? 20 : 2
				e := -1
				for t0 in 7 ..= 40 {
					n, _ := t2_press(st, who, c.pad, t0, padn, t0 + 8)
					if n == t0 {
						e = t0
						break
					}
				}
				testing.expectf(t, e > 0, "%v P%d %s never starts", st, who + 1, c.note)
				if e < 0 {continue}
				for k in 0 ..= ATTACK_BUFFER_FRAMES {
					if e - k < 1 {continue}
					n, row := t2_press(st, who, c.pad, e - k, padn, e + 8)
					testing.expectf(t, n >= 0 && n <= e && row == c.id, "%v P%d %s pressed %d early: start %d row %d", st, who + 1, c.note, k, n, row)
				}
			}
		}
	}
}

// ---------------------------------------------------------------- SAD: reserved pairs and inert stance chords

@(test)
test_p4_sad_reserved_pairs_are_inert_at_every_gap_in_both_orders :: proc(t: ^testing.T) {
	for pair in P4_RESERVED {
		for order in 0 ..< 2 {
			a, b := order == 0 ? pair[0] : pair[1], order == 0 ? pair[1] : pair[0]
			for gap in 0 ..= CHORD_WINDOW_FRAMES {
				for hold in 0 ..< 2 {
					tr, ok := p3_run(p4_two_presses(a, b, gap, hold == 1), "", 120, far = true)
					testing.expect(t, ok)
					ctx := fmt.tprintf("%s then %s %d f apart (hold %d)", a, b, gap, hold)
					ticks, active := p4_attack_ticks(&tr)
					// a same-frame pair never starts anything; a staggered one may show the FIRST button's Attack state for at most the gap
					// (the single is cancelled the step the partner arrives: it never reaches an active frame, records nothing, hits nothing)
					testing.expectf(t, ticks <= gap, "%s: %d Attack ticks, at most %d allowed", ctx, ticks, gap)
					testing.expectf(t, active == 0, "%s: a hit volume was live", ctx)
					for id in P4_FIRST ..= P4_LAST {
						e, _ := p1_entries_p3(&tr, i32(id))
						testing.expectf(t, e < 0, "%s: chord row %d started", ctx, id)
					}
					testing.expect_value(t, tr.s[tr.n - 1].kind[0], i32(0))
					for i in 2 + gap + 1 ..< tr.n {
						testing.expectf(t, tr.s[i].st[0] != .Attack, "%s: step %d is Attack (a single fired late)", ctx, i)
					}
				}
			}
		}
	}
}

@(test)
test_p4_sad_a_reserved_pair_held_down_never_starts_or_repeats_anything :: proc(t: ^testing.T) {
	for pair in P4_RESERVED {
		tr, ok := p3_run(fmt.tprintf("2 P1 %s+%s", pair[0], pair[1]), "", 200, far = true)
		testing.expect(t, ok)
		ticks, _ := p4_attack_ticks(&tr)
		testing.expectf(t, ticks == 0, "%s+%s held: %d Attack ticks", pair[0], pair[1], ticks)
	}
}

@(test)
test_p4_sad_a_reserved_pair_in_a_link_window_fires_no_link_and_no_single :: proc(t: ^testing.T) {
	// parent `1` (links 1,2 / 1,3 / 1,d+3) and `2` (links 2,1 / 2,4): the pair's buttons include the link buttons
	for parent in ([?]string{"1", "2"}) {
		pid := p4_parent_id(parent)
		at := 2 + int(attack_row(pid).cancel_from_frame)
		for pair in P4_RESERVED {
			tr, ok := p3_run(fmt.tprintf("2 P1 %s\n3 P1 n\n%d P1 %s+%s\n%d P1 n", parent, at, pair[0], pair[1], at + 1), "", 200, far = true)
			testing.expect(t, ok)
			n, rows := p4_entries(&tr)
			testing.expectf(t, n == 1 && rows[0] == pid, "%s then %s+%s in the window: moves %v (no link, no single, no chord)", parent, pair[0], pair[1], rows[:n])
		}
	}
	// the same pair pressed just before the move ends (inside the buffer of its end) fires nothing either
	jab := attack_row(1)
	end := 2 + int(attack_total(jab))
	for pair in P4_RESERVED {
		tr, _ := p3_run(fmt.tprintf("2 P1 1\n3 P1 n\n%d P1 %s+%s\n%d P1 n", end - 3, pair[0], pair[1], end - 2), "", 200, far = true)
		n, rows := p4_entries(&tr)
		testing.expectf(t, n == 1, "%s+%s at the end of the jab: moves %v", pair[0], pair[1], rows[:n])
	}
}

@(test)
test_p4_sad_reserved_pairs_start_nothing_from_any_movement_state_with_any_direction :: proc(t: ^testing.T) {
	dirs := [?]Input{{}, {.Right}, {.Left}, {.Down}, {.Down, .Right}, {.Down, .Left}}
	for st in Fighter_State {
		if st in T2_NO_ATTACK {continue}
		for who in 0 ..< 2 {
			for pair in ([?]Input{{.B1, .B3}, {.B2, .B4}, {.B1, .B4}, {.B2, .B3}}) {
				for d in dirs {
					for t0 in ([?]int{1, 5, 9}) {
						n, row := t2_press(st, who, pair + d, t0, 2, 40)
						testing.expectf(t, n < 0, "%v P%d %v + %v from step %d started row %d at %d", st, who + 1, pair, d, t0, row, n)
					}
				}
			}
		}
	}
}

@(test)
test_p4_sad_the_stance_chords_of_phase_7_start_nothing_yet :: proc(t: ^testing.T) {
	// d/b+1+2 (Power Stance), b+3+4 (Crouching Demon stance), f+3+4 (Zenshin): stance entries, deferred; they are inert, singles do not fire
	for p in ([?]Input{{.Down, .Left, .B1, .B2}, {.Left, .B3, .B4}, {.Right, .B3, .B4}}) {
		for st in ([?]Fighter_State{.Neutral, .Walk_F, .Walk_B, .Guard, .Crouch, .Crouch_Block, .Run, .Sidewalk}) {
			for who in 0 ..< 2 {
				n, row := t2_press(st, who, p, 3, 2, 40)
				testing.expectf(t, n < 0, "%v P%d %v started row %d at step %d", st, who + 1, p, row, n)
			}
		}
	}
}

// ---------------------------------------------------------------- HAPPY: data, defence parity, wake

@(test)
test_p4_happy_frame_advantage_of_every_chord_row_matches_the_data_and_the_real_sim :: proc(t: ^testing.T) {
	for c in P4_CHORDS {
		m := attack_row(c.id)
		for blocked in ([?]bool{true, false}) {
			script, _ := p3_script(c.id)
			tr, ok := p3_run(script, blocked ? DEF_STAND : DEF_NONE, 160)
			testing.expect(t, ok)
			a_free, d_free := -1, -1
			for i in 0 ..< tr.n {
				if tr.s[i].st[0] == .Attack {a_free = i + 1}
				if tr.s[i].st[1] == .Hit_Stun || tr.s[i].st[1] == .Block_Stun {d_free = i + 1}
			}
			want := frame_advantage(m, blocked ? .Blocked : .Hit)
			testing.expectf(t, int(want) == d_free - a_free, "%s %s: measured %+d, data %+d", c.note, blocked ? "blocked" : "hit", d_free - a_free, want)
			testing.expectf(t, Hit_Kind(tr.s[tr.n - 1].kind[0]) == (blocked ? Hit_Kind.Blocked : Hit_Kind.Hit), "%s: kind %v", c.note, Hit_Kind(tr.s[tr.n - 1].kind[0]))
		}
	}
}

@(test)
test_p4_happy_every_chord_row_obeys_the_hit_level_matrix_against_every_defence :: proc(t: ^testing.T) {
	for c in P4_CHORDS {
		row := attack_row(c.id)
		for pose in XP_Pose {
			kind, ok := xp_row_vs(c.id, pose)
			testing.expect(t, ok)
			testing.expectf(t, kind == xp_expected(row.level, pose), "%s (%v) vs %v: %v, want %v", c.note, row.level, pose, kind, xp_expected(row.level, pose))
		}
	}
}

@(test)
test_p4_happy_wake_kick_chord_is_unchanged_and_never_becomes_a_chord_attack :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := wk_lie(idx, .FUFA, FIXED_ONE * 3)
		saw_spring, saw_attack := false, false
		for i in 0 ..< 60 {
			wk_step(&s, idx, i < 2 ? Input{.B3, .B4, .Left} : Input{})
			saw_spring ||= s.fighters[idx].state == .Spring_Kick
			saw_attack ||= s.fighters[idx].state == .Attack
		}
		testing.expectf(t, saw_spring && !saw_attack, "P%d wake b+3+4: spring %v, Attack %v", idx + 1, saw_spring, saw_attack)
	}
}

// ---------------------------------------------------------------- SYNC: rollback, determinism, mirror

p4_scripts :: proc() -> [dynamic]string {
	l := make([dynamic]string, context.temp_allocator)
	append(&l, "2 P1 1+2\n3 P1 n")
	append(&l, "2 P1 1\n3 P1 1+2\n4 P1 n") // 1 f forgiveness
	append(&l, "2 P1 3\n3 P1 n\n4 P1 3+4\n5 P1 n") // 2 f edge
	append(&l, "2 P1 d+3+4\n3 P1 n")
	append(&l, "2 P1 1\n3 P1 n\n14 P1 1+2\n15 P1 n") // chord in a string window
	append(&l, "2 P1 1+3\n3 P1 n\n5 P1 2+4\n6 P1 n") // reserved
	append(&l, "2 P1 b+1+2\n3 P1 n\n30 P1 f+1+2\n31 P1 n")
	return l
}

@(test)
test_p4_sync_rollback_from_every_step_inside_the_chord_window_and_the_chord_move_is_identical :: proc(t: ^testing.T) {
	for script in p4_scripts() {
		N :: 110
		ref: Game_State
		duel_init(&ref)
		sc, _ := note_make(script, DEF_NONE, N)
		for note_step(&sc, &ref) {}
		note_free(&sc)
		for at in 1 ..< 70 {
			s: Game_State
			duel_init(&s)
			sc2, _ := note_make(script, DEF_NONE, N)
			snap_s: Game_State
			snap_sc: Note_Script
			for i in 0 ..< N {
				if i == at {snap_s, snap_sc = s, sc2}
				_ = note_step(&sc2, &s)
			}
			s, sc2 = snap_s, snap_sc // roll back to step `at` and re-simulate
			for note_step(&sc2, &s) {}
			note_free(&sc2)
			testing.expectf(t, s == ref, "script %q: rollback from step %d diverged", script, at)
			if s != ref {break}
		}
	}
}

@(test)
test_p4_sync_two_runs_are_identical_and_p1_p2_mirror :: proc(t: ^testing.T) {
	for script in p4_scripts() {
		a, b: P3_Trace
		a, _ = p3_run(script, "", 120, far = true)
		b, _ = p3_run(script, "", 120, far = true)
		testing.expectf(t, a.end == b.end, "script %q: two runs differ", script)
		// the mirror: the same relative script played by P2 gives the same states, frame by frame
		p2_script, _ := strings.replace_all(script, "P1", "P2", context.temp_allocator)
		mirrored, _ := p3_run("", p2_script, 120, far = true)
		for i in 0 ..< a.n {
			same := a.s[i].st[0] == mirrored.s[i].st[1] && a.s[i].atk[0] == mirrored.s[i].atk[1] && a.s[i].sf[0] == mirrored.s[i].sf[1]
			testing.expectf(t, same, "script %q step %d: P1 %v/%d/%d vs P2 %v/%d/%d", script, i, a.s[i].st[0], a.s[i].atk[0], a.s[i].sf[0], mirrored.s[i].st[1], mirrored.s[i].atk[1], mirrored.s[i].sf[1])
			if !same {break}
		}
	}
}

// ---------------------------------------------------------------- CHAOS / POISON

@(test)
test_p4_chaos_chord_heavy_random_pads_keep_the_invariants_and_never_double_fire :: proc(t: ^testing.T) {
	for seed in 0 ..< 40 {
		r := u64(0x9E3779B97F4A7C15) ~ u64(seed) * 0x100000001B3
		s: Game_State
		init(&s)
		for i in 0 ..< 400 {
			pads: [2]Input
			for k in 0 ..< 2 {
				r ~= r << 13
				r ~= r >> 7
				r ~= r << 17
				v := r >> 11
				if v % 3 == 0 { // a chord-ish press: two buttons within a few frames
					pads[k] = transmute(Input)(u16(v >> 8) & 0xF0 | u16(v >> 20) & 0x0F)
				}
			}
			step(&s, pads)
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, u64(seed), i, &s)
				return
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if f.state == .Attack && f.state_frame == 0 && f.atk >= P4_FIRST && f.atk <= P4_LAST {
					// a chord row is only ever entered by a chord pair of presses, never from nothing
					row := attack_row(f.atk)
					lo, hi := row.button, Button(int(row.button) + 1)
					seen_lo, seen_hi := false, false
					for ago in 0 ..= ATTACK_BUFFER_FRAMES + CHORD_WINDOW_FRAMES + 1 {
						in_ := hist_input(f, ago)
						seen_lo ||= lo in in_
						seen_hi ||= hi in in_
					}
					testing.expectf(t, seen_lo && seen_hi, "seed %d step %d P%d: chord row %d entered without both buttons in the recent history", seed, i, k + 1, f.atk)
				}
			}
		}
	}
}

@(test)
test_p4_poison_hostile_pad_bits_and_corrupt_chord_ids_never_break_the_sim :: proc(t: ^testing.T) {
	// every chord row forced into Attack at a few frames with every pad of the 4 attack buttons x 4 directions held: invariants hold
	for id in P4_FIRST ..= P4_LAST {
		for sf in ([?]i32{0, 3, 12, 20, 40}) {
			for pad in 0 ..< 256 {
				s: Game_State
				duel_init(&s)
				s.fighters[0].state = .Attack
				s.fighters[0].atk = i32(id)
				s.fighters[0].state_frame = sf
				for i in 0 ..< 6 {
					step(&s, {transmute(Input)u16(pad | 0xAB00), {}})
					if msg := check_invariants(&s, i + 1); msg != "" {
						testing.expectf(t, false, "row %d sf %d pad %x step %d: %s", id, sf, pad, i, msg)
						return
					}
				}
			}
		}
	}
	// ids just outside the table are sanitized, a chord row id in a wake state is not a move
	for bad in ([?]i32{P4_LAST + 1, P4_LAST + 2, 200, -3}) {
		s: Game_State
		duel_init(&s)
		s.fighters[0].state = .Attack
		s.fighters[0].atk = bad
		step(&s, {{}, {}})
		if msg := check_invariants(&s, 1); msg != "" {
			testing.expectf(t, false, "atk %d: %s", bad, msg)
		}
	}
}

@(test)
test_p4_zero_no_buttons_and_single_presses_still_behave_as_before :: proc(t: ^testing.T) {
	// no press: nothing starts; every single press out of Neutral still starts exactly its own row at the press step
	tr, _ := p3_run("", "", 60, far = true)
	ticks, _ := p4_attack_ticks(&tr)
	testing.expect_value(t, ticks, 0)
	for b in ATTACK_BUTTONS {
		n, row := t2_press(.Neutral, 0, Input{b}, 1, 2, 4)
		testing.expectf(t, n == 1 && row == move_for_command(b, .Neutral), "single %v: step %d row %d", b, n, row)
	}
}

// ADR 0031: a single cancelled by a reserved partner (1+3 / 2+4 / 1+4 / 2+3), or by a chord with no move (d/b+1+2, b+3+4, f+3+4), is taken
// back without a trace: same state, state_frame and facing as a fighter that never pressed, no whiff, no move, no resume data left.
@(test)
test_p4_reserved_cancel_leaves_no_trace_for_every_pair_both_orders_and_players :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for pair in CT_RESERVED {
			for order in 0 ..< 2 {
				first, second := order == 0 ? pair[0] : pair[1], order == 0 ? pair[1] : pair[0]
				a, b := ct_twin(who, {}, first, second, 1, 8)
				defer {delete(a); delete(b)}
				for n in 1 ..< len(a) {
					testing.expectf(t, a[n].st == b[n].st && a[n].sf == b[n].sf && a[n].atk == 0, "P%d %v>%v step +%d: %v/%d vs %v/%d", who + 1, first, second, n, a[n].st, a[n].sf, b[n].st, b[n].sf)
				}
				f := &a[len(a) - 1].state.fighters[who]
				testing.expectf(t, f.out_kind == 0 && f.resume == Resume{}, "P%d %v>%v left out_kind %d", who + 1, first, second, f.out_kind)
			}
		}
	}
	// a chord with no move yet: b+3+4 (Phase 7 stance) after the single 3 starts, the chord partner 1 frame later
	s: Game_State
	init(&s)
	step(&s, tt_in(0, {.Left, .B3}))
	step(&s, tt_in(0, {.Left, .B3, .B4}))
	step(&s, tt_in(0, {}))
	testing.expect(t, s.fighters[0].state != .Attack && s.fighters[0].out_kind == 0, "b+3+4 left a move or a whiff behind")
}
