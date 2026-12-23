package sim_tests

// CATEGORY: P3. Roadmap Phase 3, hand + foot strings with branch priority (ADR 0024): up to three branches per row
// (`link_to` plus `extra`), specificity (a branch with a direction, `1,d+3`) over neutral (`1,3`), then `prio`, then slot order;
// 15 new link rows 33..47 (1,3  1,d+3  1,3,4  1,3,2  1,3,2,1  1,3,2,1,4  1,2,3  1,2,4  2,4  2,1,4  d/f+1,4  d/b+2,3
// d/b+2,2,3  3,1  3,1,4); string chains of up to five hits; delay / fuzzy-guard windows as data (`branch_gap`).
// Scripts use the Phase 0 notation helper; the helpers p1_run / p1_entries of the p1 file are shared.
// Run only these: make test-cat CAT=p3

import "core:fmt"
import "core:strings"
import "core:testing"

P3_FIRST :: 33
P3_LAST :: 47

DEF_NONE :: ""
DEF_STAND :: "0 P2 b"
DEF_CROUCH :: "0 P2 d/b"

// One step of a Phase 3 run: what both fighters looked like after the step.
P3_Step :: struct {
	st:     [2]Fighter_State,
	atk:    [2]i32,
	sf:     [2]i32,
	stun:   [2]i32,
	has_hit: [2]i32,
	kind:   [2]i32,
	active: [2]bool,
}

P3_Trace :: struct {
	n:   int,
	s:   [220]P3_Step,
	end: Game_State,
}

// Runs two notation scripts on a duel at the wall (the defender cannot be pushed out of range) or from the far start.
p3_run :: proc(p1, p2: string, frames: int, far := false, swap := false) -> (tr: P3_Trace, ok: bool) {
	if far {
		init(&tr.end)
	} else {
		duel_init(&tr.end)
		if swap { // the mirrored duel: P2 attacks, P1 stands against the other wall
			tr.end.fighters[0].pos = {fixed_neg(Fixed(ARENA_RADIUS)), 0}
			tr.end.fighters[1].pos = {fixed_neg(Fixed(ARENA_RADIUS)) + GAP_STD, 0}
		} else {
			tr.end.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
			tr.end.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
		}
		update_facing(&tr.end)
	}
	sc: Note_Script
	sc, ok = note_make(p1, p2, frames)
	defer note_free(&sc)
	if !ok {return}
	for note_step(&sc, &tr.end) && tr.n < len(tr.s) {
		x: P3_Step
		for k in 0 ..< 2 {
			f := &tr.end.fighters[k]
			x.st[k], x.atk[k], x.sf[k], x.stun[k], x.has_hit[k], x.kind[k] = f.state, f.atk, f.state_frame, f.stun_len, f.has_hit, f.out_kind
			x.active[k] = attack_active(f)
		}
		tr.s[tr.n] = x
		tr.n += 1
	}
	return
}

// The string of row `id` from its first move: {1, 33, 36} for 1,3,2. Returns the number of rows.
p3_chain :: proc(id: i32) -> (c: [8]i32, n: int) {
	tmp: [8]i32
	cur := id
	for cur != 0 && n < len(tmp) {
		tmp[n] = cur
		n += 1
		cur = link_parent(cur)
	}
	for i in 0 ..< n {
		c[i] = tmp[n - 1 - i]
	}
	return
}

p3_branch :: proc(parent, to: i32) -> Branch {
	for k in 0 ..< MAX_BRANCHES {
		if b := row_branch(attack_row(parent), k); b.to == to {return b}
	}
	return {}
}

// The notation of the follow-up press that takes the branch parent -> to (`3`, or `d+3` for a directed branch).
p3_note :: proc(parent, to: i32) -> string {
	pre := p3_branch(parent, to).dir == .D ? "d+" : ""
	return fmt.tprintf("%s%d", pre, int(attack_row(to).button) - int(Button.B1) + 1)
}

// Script of a string: the first move at step 2, each follow-up pressed on the first step of its window. `last` = the last chain
// index pressed (-1 = all), `delay` is added to the press of that last follow-up. Returns the script and every press step.
p3_script :: proc(id: i32, delay := 0, last := -1) -> (script: string, press: [8]int) {
	c, n := p3_chain(id)
	end := last < 0 ? n - 1 : last
	b := strings.builder_make(context.temp_allocator)
	press[0] = 2
	fmt.sbprintf(&b, "2 P1 %s\n3 P1 n", move_note(c[0]))
	for k in 1 ..= end {
		press[k] = press[k - 1] + int(p3_branch(c[k - 1], c[k]).from) - 1 + (k == end ? delay : 0)
		fmt.sbprintf(&b, "\n%d P1 %s\n%d P1 n", press[k], p3_note(c[k - 1], c[k]), press[k] + 1)
	}
	return strings.to_string(b), press
}

// The hit events of the attacker (P1): {row, out_kind} at every step has_hit rose.
p3_events :: proc(tr: ^P3_Trace) -> (ev: [8][2]i32, n: int) {
	for i in 0 ..< tr.n {
		prev := i > 0 ? tr.s[i - 1].has_hit[0] : 0
		if tr.s[i].has_hit[0] == 1 && prev == 0 && n < len(ev) {
			ev[n] = {tr.s[i].atk[0], tr.s[i].kind[0]}
			n += 1
		}
	}
	return
}

// The model of what each hit of a string does to a defender holding `def` (the 4-level matrix, section 1 of combat.md), whiffs skipped:
// a stand guard blocks High / Mid and eats Low, a crouch guard ducks High, blocks Low and eats Mid; once a hit has landed the defender
// is in a standing Hit_Stun and every later hit of the string connects (the strings are guaranteed after a hit).
p3_expected :: proc(c: [8]i32, n: int, def: string) -> (ev: [8][2]i32, m: int) {
	hit_seen := false
	for k in 0 ..< n {
		lvl := attack_row(c[k]).level
		kind := Hit_Kind.Hit
		if !hit_seen {
			switch {
			case def == DEF_STAND:
				kind = lvl == .Low ? .Hit : .Blocked
			case def == DEF_CROUCH:
				switch lvl {
				case .High:
					continue // ducked: the move whiffs
				case .Mid, .Absolute:
					kind = .Hit
				case .Low:
					kind = .Blocked
				}
			}
		}
		ev[m] = {c[k], i32(kind)}
		m += 1
		if kind == .Hit {hit_seen = true}
	}
	return
}

// ---------------------------------------------------------------- HAPPY: the table

@(test)
test_p3_happy_the_fifteen_new_rows_are_the_documented_strings :: proc(t: ^testing.T) {
	// id, parent, branch direction, follow-up button, hit levels of the whole string (the reference's), source
	Want :: struct {
		id:     i32,
		parent: i32,
		dir:    Cmd_Dir,
		btn:    Button,
		levels: []Hit_Level,
		source: Move_Source,
	}
	want := [?]Want {
		{33, 1, .Neutral, .B3, {.High, .Low}, .Jin_TK8}, // 1,3
		{34, 1, .D, .B3, {.High, .Low}, .Placeholder}, // 1,d+3
		{35, 33, .Neutral, .B4, {.High, .Low, .Low}, .Jin_TK8}, // 1,3,4
		{36, 33, .Neutral, .B2, {.High, .Low, .High}, .Placeholder}, // 1,3,2 (stress)
		{37, 36, .Neutral, .B1, {.High, .Low, .High, .Mid}, .Placeholder}, // 1,3,2,1 (stress)
		{38, 37, .Neutral, .B4, {.High, .Low, .High, .Mid, .Mid}, .Placeholder}, // 1,3,2,1,4 (stress)
		{39, 16, .Neutral, .B3, {.High, .High, .Mid}, .Placeholder}, // 1,2,3
		{40, 16, .Neutral, .B4, {.High, .High, .High}, .Placeholder}, // 1,2,4
		{41, 2, .Neutral, .B4, {.High, .High}, .Jin_TK8}, // 2,4
		{42, 17, .Neutral, .B4, {.High, .Mid, .Mid}, .Jin_TK8}, // 2,1,4
		{43, 9, .Neutral, .B4, {.Mid, .High}, .Jin_TK8}, // d/f+1,4
		{44, 15, .Neutral, .B3, {.Mid, .Mid}, .Jin_TK8}, // d/b+2,3
		{45, 18, .Neutral, .B3, {.Mid, .High, .Mid}, .Placeholder}, // d/b+2,2,3
		{46, 3, .Neutral, .B1, {.High, .High}, .Jin_TK8}, // 3,1
		{47, 46, .Neutral, .B4, {.High, .High, .Low}, .Jin_TK8}, // 3,1,4
	}
	testing.expect_value(t, len(want), P3_LAST - P3_FIRST + 1)
	for w in want {
		r := attack_row(w.id)
		testing.expect_value(t, r.id, w.id)
		testing.expectf(t, .String_Link in r.flags && r.button == w.btn && r.dir == .Neutral && r.source == w.source, "row %d: %v", w.id, r)
		testing.expect_value(t, link_parent(w.id), w.parent)
		testing.expect_value(t, p3_branch(w.parent, w.id).dir, w.dir)
		c, n := p3_chain(w.id)
		testing.expect_value(t, n, len(w.levels))
		for k in 0 ..< min(n, len(w.levels)) {
			testing.expectf(t, attack_row(c[k]).level == w.levels[k], "row %d hit %d: level %v, want %v", w.id, k + 1, attack_row(c[k]).level, w.levels[k])
		}
		// frame data of a link is measured from the link (own startup, active 2)
		testing.expectf(t, r.active == 2 && r.startup >= 7 && r.startup <= 11, "row %d: startup %d active %d", w.id, r.startup, r.active)
	}
}

@(test)
test_p3_happy_advantage_numbers_are_the_jin_reference_or_the_documented_placeholder :: proc(t: ^testing.T) {
	// id, block, hit. Jin_TK8 rows equal the reference list (jin_tk8.json) on the final hit; Placeholder rows are ours:
	// 1,d+3 (no reference), the stress chains, and the three where only the block number is Jin's (1,2,3 hit +8 vs +31d, 1,2,4 hit +6 vs
	// +23a, d/b+2,2,3 hit +8 vs +20a: a knockdown / launch is Phase 10)
	want := [?][3]i32 {
		{33, -12, -1}, {34, -14, -3}, {35, -13, 3}, {36, -9, 2}, {37, -10, 2}, {38, -13, 5}, {39, 0, 8}, {40, -4, 6},
		{41, -13, 7}, {42, -10, 3}, {43, -9, 10}, {44, -8, 7}, {45, -9, 8}, {46, -1, 7}, {47, -13, 3},
	}
	for w in want {
		m := attack_row(w[0])
		testing.expect_value(t, frame_advantage(m, .Blocked), w[1])
		testing.expect_value(t, frame_advantage(m, .Hit), w[2])
		testing.expect_value(t, m.ch_hitstun, i32(0)) // the reference CH values are launches (Phase 10): flag only
		testing.expect(t, m.damage == 0 && m.chip_on_block == 0 && m.hitstop == 0, "a data-only field is set")
	}
	for id in ([?]i32{35, 42, 43, 47}) {
		testing.expect(t, .Launches_On_CH in attack_row(id).flags, "the reference CH launch must be declared")
	}
}

@(test)
test_p3_happy_branch_lists_are_legal_for_every_row :: proc(t: ^testing.T) {
	rows := ATTACKS
	for r in rows {
		// a link row has exactly one parent; a non-link row has none
		parents := 0
		for q in rows {
			if row_links_to(q, r.id) {parents += 1}
		}
		testing.expectf(t, parents == (.String_Link in r.flags ? 1 : 0), "row %d: %d parents", r.id, parents)
		// extra slots are filled from the left, no hole
		testing.expectf(t, r.extra[0].to != 0 || r.extra[1].to == 0, "row %d: a hole in the extra branches", r.id)
		n := 0
		for k in 0 ..< MAX_BRANCHES {
			b := row_branch(r, k)
			if b.to == 0 {continue}
			n += 1
			l := attack_row(b.to)
			testing.expectf(t, .String_Link in l.flags && b.to > r.id || b.to < r.id, "row %d -> %d", r.id, b.to)
			testing.expectf(t, .String_Link in l.flags, "row %d: branch to a non-link row %d", r.id, b.to)
			testing.expectf(t, b.from >= r.startup + r.active, "row %d -> %d: the window opens (%d) before the active frames end (%d)", r.id, b.to, b.from, r.startup + r.active)
			testing.expectf(t, b.from <= b.until && b.until < attack_total(r), "row %d -> %d: window %d..%d, total %d", r.id, b.to, b.from, b.until, attack_total(r))
			// (button, dir) is unique inside the row; equally specific branches have different priorities
			for j in 0 ..< k {
				o := row_branch(r, j)
				testing.expectf(t, !(attack_row(o.to).button == l.button && o.dir == b.dir), "row %d: two branches on %v dir %v", r.id, l.button, b.dir)
				testing.expectf(t, !((o.dir != .Neutral) == (b.dir != .Neutral) && o.prio == b.prio), "row %d: branches %d and %d tie on priority", r.id, o.to, b.to)
			}
		}
		testing.expectf(t, n <= MAX_BRANCHES, "row %d: %d branches", r.id, n)
		// a row's branch list is empty exactly when it has no link_to
		testing.expectf(t, (n > 0) == (r.link_to != 0), "row %d: branches without a primary link", r.id)
	}
	// the longest string is five hits (1,3,2,1,4)
	c, n := p3_chain(38)
	testing.expect_value(t, n, 5)
	testing.expect_value(t, c[0], i32(1))
	for id in P3_FIRST ..= P3_LAST {
		_, depth := p3_chain(i32(id))
		testing.expect(t, depth >= 2 && depth <= 5, "string depth out of range")
	}
	testing.expect_value(t, MAX_BRANCHES, 3)
}

// ---------------------------------------------------------------- HAPPY: playing the strings

@(test)
test_p3_happy_every_string_plays_through_once_in_order_even_when_every_hit_whiffs :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		c, n := p3_chain(i32(id))
		script, press := p3_script(i32(id))
		tr, ok := p3_run(script, "", int(press[n - 1]) + 90, far = true)
		testing.expect(t, ok)
		for k in 0 ..< n {
			entries, first := 0, -1
			prev := false
			for i in 0 ..< tr.n {
				on := tr.s[i].st[0] == .Attack && tr.s[i].atk[0] == c[k]
				if on && !prev {
					entries += 1
					if first < 0 {first = i}
				}
				prev = on
			}
			testing.expectf(t, entries == 1, "string %d: row %d entered %d times", id, c[k], entries)
			testing.expectf(t, first == press[k], "string %d: row %d entered at step %d, want %d", id, c[k], first, press[k])
		}
		// the last link runs its own data and the fighter is free again after it
		last := attack_row(c[n - 1])
		active_first, active_n := -1, 0
		for i in press[n - 1] ..< tr.n {
			if tr.s[i].active[0] && tr.s[i].atk[0] == last.id {
				if active_first < 0 {active_first = i}
				active_n += 1
			}
		}
		testing.expect_value(t, active_first, press[n - 1] + int(last.startup) - 1)
		testing.expect_value(t, active_n, int(last.active))
		testing.expect_value(t, tr.end.fighters[0].state, Fighter_State.Neutral)
		testing.expect_value(t, tr.s[press[n - 1] + int(attack_total(last)) - 1].st[0], Fighter_State.Attack)
		testing.expect_value(t, tr.s[press[n - 1] + int(attack_total(last))].st[0], Fighter_State.Neutral)
	}
}

@(test)
test_p3_happy_a_string_on_a_standing_defender_hits_once_per_move_instance_and_every_hit_connects :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		c, n := p3_chain(i32(id))
		script, press := p3_script(i32(id))
		tr, ok := p3_run(script, DEF_NONE, int(press[n - 1]) + 90)
		testing.expect(t, ok)
		ev, m := p3_events(&tr)
		testing.expectf(t, m == n, "string %d: %d hits, want %d", id, m, n)
		for k in 0 ..< min(m, n) {
			testing.expectf(t, ev[k][0] == c[k] && Hit_Kind(ev[k][1]) == .Hit, "string %d hit %d: row %d kind %v", id, k + 1, ev[k][0], Hit_Kind(ev[k][1]))
		}
		testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), attack_row(c[n - 1]).level)
	}
}

@(test)
test_p3_happy_each_hit_of_a_string_follows_the_level_matrix_against_stand_guard_and_crouch_guard :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		c, n := p3_chain(i32(id))
		script, press := p3_script(i32(id))
		for def in ([?]string{DEF_NONE, DEF_STAND, DEF_CROUCH}) {
			tr, ok := p3_run(script, def, int(press[n - 1]) + 90)
			testing.expect(t, ok)
			got, gn := p3_events(&tr)
			want, wn := p3_expected(c, n, def)
			testing.expectf(t, gn == wn, "string %d vs %q: %d hits, want %d", id, def, gn, wn)
			for k in 0 ..< min(gn, wn) {
				testing.expectf(t, got[k] == want[k], "string %d vs %q hit %d: got row %d kind %v, want row %d kind %v", id, def, k + 1, got[k][0], Hit_Kind(got[k][1]), want[k][0], Hit_Kind(want[k][1]))
			}
		}
	}
}

@(test)
test_p3_happy_advantage_measured_in_the_real_sim_equals_the_data_for_every_new_row :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		c, n := p3_chain(i32(id))
		m := attack_row(i32(id))
		script, press := p3_script(i32(id))
		for def in ([?]string{DEF_NONE, DEF_STAND}) {
			// a blocked measurement needs every earlier hit blocked by the same pose (a Low earlier in the string is eaten by a stand guard)
			if def == DEF_STAND {
				all_blocked := true
				for k in 0 ..< n {
					all_blocked &&= attack_row(c[k]).level != .Low
				}
				if !all_blocked {continue}
			}
			tr, ok := p3_run(script, def, int(press[n - 1]) + 120)
			testing.expect(t, ok)
			a_free, d_free := -1, -1
			for i in 0 ..< tr.n {
				if tr.s[i].st[0] == .Attack {a_free = i + 1}
				if tr.s[i].st[1] == .Hit_Stun || tr.s[i].st[1] == .Block_Stun {d_free = i + 1}
			}
			kind := def == DEF_STAND ? Hit_Kind.Blocked : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(tr.s[tr.n - 1].kind[0]) == kind, "string %d vs %q: last hit %v", id, def, Hit_Kind(tr.s[tr.n - 1].kind[0]))
			testing.expectf(t, d_free - a_free == int(frame_advantage(m, kind)), "string %d vs %q: measured %+d, data %+d", id, def, d_free - a_free, frame_advantage(m, kind))
		}
	}
}

// ---------------------------------------------------------------- HAPPY: branch resolution

@(test)
test_p3_happy_one_d_3_beats_one_3_when_down_is_held_on_the_press_frame :: proc(t: ^testing.T) {
	// the jab is started at step 2: its follow-up window is frames 12..22 = steps 13..23
	Case :: struct {
		line: string, // P1 script after the jab
		want: i32, // row entered (0 = neither)
	}
	cases := [?]Case {
		{"13 P1 d+3\n14 P1 n", 34}, // d held on the press frame
		{"13 P1 3\n14 P1 n", 33}, // plain 3
		{"13 P1 d/f+3\n14 P1 n", 33}, // a direction the directed branch does not take: the neutral branch takes any
		{"13 P1 d/b+3\n14 P1 n", 33},
		{"13 P1 f+3\n14 P1 n", 33},
		{"13 P1 b+3\n14 P1 n", 33},
		{"13 P1 u+3\n14 P1 n", 33},
		{"9 P1 d+3\n10 P1 n", 34}, // buffered: the direction was read on the press frame, not on the frame the link starts
		{"9 P1 3\n10 P1 n\n12 P1 d\n14 P1 n", 33}, // d arrives after the press: the press frame was neutral
		{"8 P1 d\n13 P1 d+3\n14 P1 n", 34}, // d held for a while before the press
		{"13 P1 3\n14 P1 d+3\n15 P1 n", 33}, // the button is already down at step 14: no second edge, so the first press wins
		{"23 P1 d+3\n24 P1 n", 34}, // last step of the window
		{"24 P1 d+3\n25 P1 n", 0}, // one step too late: no link
	}
	for who in ([?]string{"P1", "P2"}) {
		for c in cases {
			// P2 takes the same notation (relative to its own facing) and mirrors to the same result
			line, _ := strings.replace_all(c.line, "P1", who, context.temp_allocator)
			first := fmt.tprintf("2 %s 1\n3 %s n\n", who, who)
			p1, p2 := who == "P1" ? fmt.tprintf("%s%s", first, line) : "", who == "P2" ? fmt.tprintf("%s%s", first, line) : ""
			s: Game_State
			duel_init(&s)
			s.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
			s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
			update_facing(&s)
			sc, ok := note_make(p1, p2, 90)
			testing.expect(t, ok)
			k := who == "P1" ? 0 : 1
			e33, e34 := 0, 0
			p33, p34 := false, false
			for note_step(&sc, &s) {
				f := &s.fighters[k]
				on33, on34 := f.state == .Attack && f.atk == 33, f.state == .Attack && f.atk == 34
				if on33 && !p33 {e33 += 1}
				if on34 && !p34 {e34 += 1}
				p33, p34 = on33, on34
			}
			note_free(&sc)
			testing.expectf(t, (e33 == 1) == (c.want == 33) && (e34 == 1) == (c.want == 34) && e33 + e34 <= 1, "%s %q: row 33 x%d row 34 x%d, want %d", who, c.line, e33, e34, c.want)
		}
	}
}

@(test)
test_p3_happy_priority_breaks_ties_and_beats_recency_but_specificity_beats_priority :: proc(t: ^testing.T) {
	// Presses are given as (offset from the first step of the parent's window, notation); the parent is reached through its own string.
	Press :: struct {
		off:  int,
		note: string,
	}
	Case :: struct {
		parent: i32,
		presses: []Press,
		want:   i32, // the one follow-up row that must start
	}
	cases := [?]Case {
		// two single presses are 3 steps apart: a closer pair (1,2 / 1,3 / ...) is a chord or a reserved pair (p4, ADR 0028)
		{1, {{-3, "3"}, {0, "2"}}, 16}, // priority, not recency: the older 3 loses to the newer 2 (1,2 prio 0 beats 1,3 prio 1)
		{1, {{-3, "2"}, {0, "3"}}, 16},
		{1, {{0, "d+3"}}, 34}, // specific beats neutral
		{1, {{0, "2"}}, 16},
		{1, {{0, "3"}}, 33},
		{2, {{-3, "4"}, {0, "1"}}, 17}, // 2,1 beats 2,4
		{2, {{0, "4"}}, 41},
		{15, {{-3, "3"}, {0, "2"}}, 18}, // d/b+2,2 beats d/b+2,3
		{15, {{0, "3"}}, 44},
		{16, {{-3, "4"}, {0, "3"}}, 39}, // 1,2,3 beats 1,2,4
		{16, {{0, "4"}}, 40},
		{33, {{-3, "2"}, {0, "4"}}, 35}, // 1,3,4 beats 1,3,2
		{33, {{0, "2"}}, 36},
	}
	for c in cases {
		base, press := p3_script(c.parent)
		_, n := p3_chain(c.parent)
		open := press[n - 1] + int(attack_row(c.parent).cancel_from_frame) - 1 // first step of the parent's window
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, base)
		for p in c.presses {
			fmt.sbprintf(&b, "\n%d P1 %s\n%d P1 n", open + p.off, p.note, open + p.off + 1)
		}
		tr, ok := p3_run(strings.to_string(b), "", 160, far = true)
		testing.expect(t, ok)
		for d in 1 ..= ATTACK_ROWS {
			if link_parent(i32(d)) != c.parent {continue}
			e := p1_entries_p3_at(&tr, i32(d))
			if i32(d) == c.want {
				testing.expectf(t, e == open, "parent %d presses %v: row %d started at step %d, want %d", c.parent, c.presses, d, e, open)
			} else {
				testing.expectf(t, e < 0, "parent %d presses %v: row %d also started at step %d", c.parent, c.presses, d, e)
			}
		}
	}
}

p1_entries_p3 :: proc(tr: ^P3_Trace, id: i32) -> (first, count: int) {
	first = -1
	prev := false
	for i in 0 ..< tr.n {
		on := tr.s[i].st[0] == .Attack && tr.s[i].atk[0] == id
		if on && !prev {
			count += 1
			if first < 0 {first = i}
		}
		prev = on
	}
	return
}

@(test)
test_p3_happy_pick_branch_rules_on_a_synthetic_row :: proc(t: ^testing.T) {
	// real follow-up ids supply the buttons: 16 = B2, 33 = B3, 34 = B3 (directed on the real row), 35 = B4
	r := Move_Def{link_to = 16, cancel_from_frame = 5, cancel_until_frame = 9}
	r.extra[0] = {to = 33, dir = .Neutral, from = 5, until = 9, prio = 1}
	r.extra[1] = {to = 34, dir = .D, from = 6, until = 8, prio = 5}
	pad: [Button]Cmd_Dir
	b2, b3, b23 := Input{.B2}, Input{.B3}, Input{.B2, .B3}
	testing.expect_value(t, pick_branch(r, 5, pad, b2).to, i32(16))
	testing.expect_value(t, pick_branch(r, 5, pad, b3).to, i32(33))
	testing.expect_value(t, pick_branch(r, 5, pad, b23).to, i32(16)) // equal specificity: lower prio
	testing.expect_value(t, pick_branch(r, 5, pad, {}).to, i32(0)) // no press
	testing.expect_value(t, pick_branch(r, 4, pad, b2).to, i32(0)) // before the window
	testing.expect_value(t, pick_branch(r, 10, pad, b2).to, i32(0)) // after the window
	pad[.B3] = .D
	testing.expect_value(t, pick_branch(r, 6, pad, b3).to, i32(34)) // the directed branch wins although its prio is worse
	testing.expect_value(t, pick_branch(r, 6, pad, b23).to, i32(34)) // specificity beats priority, even over the primary
	testing.expect_value(t, pick_branch(r, 5, pad, b3).to, i32(33)) // the directed branch's own window has not opened
	testing.expect_value(t, pick_branch(r, 9, pad, b3).to, i32(33)) // ... and has closed
	pad[.B3] = .F
	testing.expect_value(t, pick_branch(r, 6, pad, b3).to, i32(33)) // another direction: the neutral branch takes it
	// equal specificity and equal priority: the earlier slot wins
	r2 := Move_Def{link_to = 16, cancel_from_frame = 1, cancel_until_frame = 9}
	r2.extra[0] = {to = 33, from = 1, until = 9}
	testing.expect_value(t, pick_branch(r2, 3, {}, b23).to, i32(16))
	// three branches, three different buttons
	r3 := Move_Def{link_to = 16, cancel_from_frame = 1, cancel_until_frame = 9}
	r3.extra[0] = {to = 33, from = 1, until = 9, prio = 2}
	r3.extra[1] = {to = 35, from = 1, until = 9, prio = 1}
	testing.expect_value(t, pick_branch(r3, 3, {}, Input{.B3, .B4}).to, i32(35))
	testing.expect_value(t, pick_branch(r3, 3, {}, Input{.B4}).to, i32(35))
	testing.expect_value(t, pick_branch(r3, 3, {}, Input{.B1}).to, i32(0)) // a button no branch uses
}

// ---------------------------------------------------------------- HAPPY: delay, fuzzy guard, guaranteed after a hit

@(test)
test_p3_happy_every_branch_is_guaranteed_after_a_hit_and_a_true_blockstring_at_the_window_start :: proc(t: ^testing.T) {
	rows := ATTACKS
	for r in rows {
		for k in 0 ..< MAX_BRANCHES {
			b := row_branch(r, k)
			if b.to == 0 {continue}
			l := attack_row(b.to)
			// on hit: the whole window is continuous (the follow-up lands while the defender is still locked)
			testing.expectf(t, branch_gap(r, l, b.until, .Hit) <= 0, "%s -> %s: a late press on hit leaves %d free frames", r.name, l.name, branch_gap(r, l, b.until, .Hit))
			// on block: the earliest press is continuous (a real blockstring); a delayed press may leave a gap
			testing.expectf(t, branch_gap(r, l, b.from, .Blocked) <= 0, "%s -> %s: even the earliest press leaves %d free frames on block", r.name, l.name, branch_gap(r, l, b.from, .Blocked))
			testing.expect(t, branch_gap(r, l, b.until, .Blocked) >= branch_gap(r, l, b.from, .Blocked), "the gap shrinks with a later press")
		}
	}
}

@(test)
test_p3_happy_the_fuzzy_guard_windows_are_the_documented_ones :: proc(t: ^testing.T) {
	// a late press on BLOCK leaves free frames (the defender may duck / mash / step): which branches, how many at the window end
	// Phase 3 rows only; the Phase 1 / 2 strings keep their old windows and are listed by tools/framedata too
	Want :: struct {
		parent, to: i32,
		gap:        i32,
	}
	want := [?]Want {
		{1, 16, -6}, {1, 33, 1}, {1, 34, 3}, {2, 17, -4}, {2, 41, -1}, {3, 46, 4}, {9, 43, 4}, {15, 18, 5}, {15, 44, 6},
		{16, 39, 6}, {16, 40, 5}, {17, 42, 5}, {18, 45, 5}, {33, 35, 9}, {33, 36, 7}, {36, 37, 6}, {37, 38, 9}, {46, 47, 3},
	}
	for w in want {
		b := p3_branch(w.parent, w.to)
		got := branch_gap(attack_row(w.parent), attack_row(w.to), b.until, .Blocked)
		testing.expectf(t, got == w.gap, "%d -> %d: block gap at the window end %d, want %d", w.parent, w.to, got, w.gap)
	}
}

@(test)
test_p3_sync_the_gap_formula_matches_the_real_sim :: proc(t: ^testing.T) {
	rows := ATTACKS
	checked := 0
	for r in rows {
		for k in 0 ..< MAX_BRANCHES {
			b := row_branch(r, k)
			if b.to == 0 {continue}
			l := attack_row(b.to)
			c, n := p3_chain(r.id)
			// a blocked measurement needs the whole chain to the parent blocked by a stand guard (no Low before the follow-up)
			chain_ok := true
			for q in 0 ..< n {
				chain_ok &&= attack_row(c[q]).level != .Low
			}
			for kind in ([?]Hit_Kind{.Hit, .Blocked}) {
				if kind == .Blocked && !chain_ok {continue}
				for press_n in ([?]i32{b.from, b.until}) {
					// build the script of the parent chain, then the branch press at parent frame `press_n`
					script, press := p3_script(r.id)
					line := fmt.tprintf("%s\n%d P1 %s\n%d P1 n", script, int(press[n - 1]) + int(press_n) - 1, p3_note(r.id, b.to), int(press[n - 1]) + int(press_n))
					def := kind == .Blocked ? DEF_STAND : DEF_NONE
					tr, ok := p3_run(line, def, 200)
					testing.expect(t, ok)
					entry := int(press[n - 1]) + int(press_n) - 1 // the press step = frame 1 of the follow-up
					active := entry + int(l.startup) - 1
					testing.expectf(t, p1_entries_p3_at(&tr, b.to) == entry, "%s -> %s: the follow-up started at step %d, want %d", r.name, l.name, p1_entries_p3_at(&tr, b.to), entry)
					// is the defender still locked when the follow-up's first active step starts (its stun has not run out)?
					s := tr.s[active - 1]
					locked := (s.st[1] == .Hit_Stun || s.st[1] == .Block_Stun) && s.sf[1] < s.stun[1]
					gap := branch_gap(r, l, press_n, kind)
					testing.expectf(t, locked == (gap <= 0), "%s -> %s %v at frame %d: formula gap %d, sim locked=%v (state %v frame %d stun %d)", r.name, l.name, kind, press_n, gap, locked, s.st[1], s.sf[1], s.stun[1])
					checked += 1
				}
			}
		}
	}
	testing.expect(t, checked > 60, "too few branch / kind / frame combinations were checked")
}

p1_entries_p3_at :: proc(tr: ^P3_Trace, id: i32) -> int {
	e, _ := p1_entries_p3(tr, id)
	return e
}

// ---------------------------------------------------------------- SAD: presses that must not fire

@(test)
test_p3_sad_a_held_button_never_auto_repeats_a_string_or_a_move :: proc(t: ^testing.T) {
	// `2 P1 1` holds button 1 for the whole run: one jab, no link, no second jab
	tr, ok := p3_run("2 P1 1", "", 120, far = true)
	testing.expect(t, ok)
	f, count := p1_entries_p3(&tr, 1)
	testing.expect_value(t, f, 2)
	testing.expect_value(t, count, 1)
	for id in ([?]i32{16, 33, 34}) {
		testing.expect_value(t, p1_entries_p3_at(&tr, id), -1)
	}
	// jab, then 3 pressed and HELD during the jab (step 4: older than the buffer when the window opens at step 13)
	tr2, _ := p3_run("2 P1 1\n3 P1 n\n4 P1 3", "", 120, far = true)
	testing.expect_value(t, p1_entries_p3_at(&tr2, 33), -1)
	testing.expect_value(t, p1_entries_p3_at(&tr2, 34), -1)
	_, plain3 := p1_entries_p3(&tr2, 3) // the held 3 never starts a `3` after the jab either
	testing.expect_value(t, plain3, 0)
	// a held follow-up button of a three-hit string does not run the string on
	tr3, _ := p3_run("2 P1 1\n3 P1 n\n13 P1 3", "", 140, far = true)
	testing.expect_value(t, p1_entries_p3_at(&tr3, 33), 13)
	testing.expect_value(t, p1_entries_p3_at(&tr3, 35), -1)
	testing.expect_value(t, p1_entries_p3_at(&tr3, 36), -1)
	_, again := p1_entries_p3(&tr3, 3)
	testing.expect_value(t, again, 0)
}

@(test)
test_p3_sad_a_buffered_press_fires_once_and_never_starts_the_next_link :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		c, n := p3_chain(i32(id))
		for k in 1 ..< n {
			// presses only up to link k, the earliest the buffer allows (4 steps before the window opens)
			script, press := p3_script(i32(id), delay = -ATTACK_BUFFER_FRAMES, last = k)
			tr, ok := p3_run(script, "", 200, far = true)
			testing.expect(t, ok)
			e, count := p1_entries_p3(&tr, c[k])
			testing.expectf(t, count == 1, "string %d link %d (row %d): entered %d times", id, k, c[k], count)
			testing.expectf(t, e == press[k] + ATTACK_BUFFER_FRAMES, "string %d link %d: entered at step %d, want %d", id, k, e, press[k] + ATTACK_BUFFER_FRAMES)
			// that one press did not also take a deeper branch
			for d in P3_FIRST ..= P3_LAST {
				if link_parent(i32(d)) == c[k] {
					testing.expectf(t, p1_entries_p3_at(&tr, i32(d)) == -1, "string %d link %d: the spent press also started row %d", id, k, d)
				}
			}
		}
	}
}

@(test)
test_p3_sad_a_link_row_is_never_started_from_a_press_alone :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		for pad in ([?]string{"1", "2", "3", "4", "d+3", "d/f+1", "d/b+2", "f+3", "1+2", "3+4"}) {
			tr, _ := p3_run(fmt.tprintf("2 P1 %s\n3 P1 n", pad), "", 12, far = true)
			testing.expectf(t, p1_entries_p3_at(&tr, i32(id)) == -1, "pad %s started link row %d from neutral", pad, id)
		}
	}
}

@(test)
test_p3_sad_a_starter_that_gets_hit_loses_its_string :: proc(t: ^testing.T) {
	// P2's jab (i10, pressed at step 2) hits P1 during the startup of P1's `3` (i14, pressed at step 4); the follow-up press that
	// would link comes later and must neither link nor start anything
	tr, ok := p3_run("4 P1 3\n5 P1 n\n19 P1 1\n20 P1 n", "2 P2 2\n3 P2 n", 90)
	testing.expect(t, ok)
	testing.expect_value(t, tr.s[14].st[0], Fighter_State.Hit_Stun)
	testing.expect_value(t, p1_entries_p3_at(&tr, 46), -1)
}

// ---------------------------------------------------------------- HAPPY: kicks and punches out of every state still start the strings

@(test)
test_p3_happy_a_string_starter_still_starts_every_string_from_its_own_stance :: proc(t: ^testing.T) {
	// d/f+1 from the crouch walk, d/b+2 from the crouch block, 3 from walking, ...: the first move is not changed by Phase 3
	for first in ([?]i32{1, 2, 3, 9, 15}) {
		for pre in ([?]string{"", "f", "b", "d", "d/b", "d/f"}) {
			script := fmt.tprintf("0 P1 %s\n10 P1 %s\n11 P1 n", pre == "" ? "n" : pre, move_note(first))
			tr, _ := p3_run(script, "", 80, far = true)
			testing.expectf(t, p1_entries_p3_at(&tr, first) >= 10, "%d from %q: never started", first, pre)
		}
	}
}

// ---------------------------------------------------------------- POISON / ZERO

@(test)
test_p3_zero_defaults_have_no_branches :: proc(t: ^testing.T) {
	m: Move_Def
	for k in 0 ..< MAX_BRANCHES {
		testing.expect_value(t, row_branch(m, k).to, i32(0))
	}
	testing.expect_value(t, row_branch(m, -1).to, i32(0))
	testing.expect_value(t, row_branch(m, MAX_BRANCHES).to, i32(0))
	testing.expect_value(t, pick_branch(m, 5, {}, Input{.B1, .B2, .B3, .B4}).to, i32(0))
	testing.expect(t, !row_links_to(m, 0), "id 0 is never a link target")
	testing.expect_value(t, link_parent(0), i32(0))
	testing.expect_value(t, link_parent(-5), i32(0))
	testing.expect_value(t, link_parent(999), i32(0))
	testing.expect_value(t, link_parent(1), i32(0)) // a first move has no parent
	s: Game_State
	init(&s)
	run(&s, {}, {}, 30)
	testing.expect_value(t, s.fighters[0].atk, i32(0))
}

@(test)
test_p3_poison_corrupted_link_ids_and_hostile_pads_never_double_fire_or_break_invariants :: proc(t: ^testing.T) {
	for bad in ([?]i32{-1, 0, 48, 99, max(i32), min(i32)}) {
		s: Game_State
		duel_init(&s)
		s.fighters[0].state = .Attack
		s.fighters[0].atk = bad
		step(&s, {{}, {}})
		if msg := check_invariants(&s, 1); msg != "" {
			testing.expectf(t, false, "atk %d: %s", bad, msg)
		}
	}
	// every link row forced into Attack at every frame, hostile pad bits (all 16) held in the window: invariants hold and a link
	// row is only ever entered from its own parent
	for root in ([?]i32{1, 2, 3, 9, 15}) {
		for pad in 0 ..< 256 {
			s: Game_State
			duel_init(&s)
			prev_atk: i32
			prev_st := Fighter_State.Neutral
			for i in 0 ..< 110 {
				p := i == 2 ? move_input(root) : (i % 2 == 0 && i >= 8 && i <= 100 ? transmute(Input)u16(pad | 0xAB00) : Input{})
				step(&s, {p, {}})
				f := &s.fighters[0]
				if f.state == .Attack && f.atk != prev_atk && f.atk >= P3_FIRST && attack_row(f.atk).chord == .None {
					testing.expectf(t, prev_st == .Attack && link_parent(f.atk) == prev_atk, "row %d entered from row %d (state %v) with pad %x", f.atk, prev_atk, prev_st, pad)
				}
				prev_atk, prev_st = f.atk, f.state
				if msg := check_invariants(&s, i + 1); msg != "" {
					testing.expectf(t, false, "root %d pad %x step %d: %s", root, pad, i, msg)
					return
				}
			}
		}
	}
}

@(test)
test_p3_poison_a_corrupted_state_frame_inside_a_link_row_stays_sane :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		for sf in ([?]i32{-9, 0, 1, 40, 5000, max(i32), min(i32)}) {
			s: Game_State
			duel_init(&s)
			inject_attack(&s.fighters[0], i32(id))
			s.fighters[0].state_frame = sf
			s.fighters[0].cancel_mark = max(i32) // a hostile buffer mark
			step(&s, {Input{.B1, .B2, .B3, .B4}, {}})
			if msg := check_invariants(&s, 1); msg != "" {
				testing.expectf(t, false, "row %d state_frame %d: %s", id, sf, msg)
			}
		}
	}
}

// ---------------------------------------------------------------- SYNC: mirror, rollback

@(test)
test_p3_sync_mirror_hash_every_string_both_sides_same_script :: proc(t: ^testing.T) {
	for id in P3_FIRST ..= P3_LAST {
		_, n := p3_chain(i32(id))
		s1, press := p3_script(i32(id))
		s2, _ := strings.replace_all(s1, "P1", "P2", context.temp_allocator)
		for def in ([?]string{DEF_NONE, DEF_STAND, DEF_CROUCH}) {
			d2, _ := strings.replace_all(def, "P2", "P1", context.temp_allocator) // the defender of the mirrored duel is P1
			a, ok1 := p3_run(s1, def, int(press[n - 1]) + 100)
			b, ok2 := p3_run(d2, s2, int(press[n - 1]) + 100, swap = true)
			testing.expect(t, ok1 && ok2)
			x, y := &a.end.fighters[0], &b.end.fighters[1]
			xd, yd := &a.end.fighters[1], &b.end.fighters[0]
			same := x.state == y.state && x.state_frame == y.state_frame && x.stun_len == y.stun_len && x.block_stance == y.block_stance && x.out_kind == y.out_kind
			same &&= x.out_level == y.out_level && x.has_hit == y.has_hit && x.atk == y.atk && x.push_left == y.push_left
			same &&= xd.state == yd.state && xd.state_frame == yd.state_frame && xd.stun_len == yd.stun_len && xd.block_stance == yd.block_stance
			testing.expectf(t, same, "string %d vs %q: the two sides diverged (%v vs %v)", id, def, x.state, y.state)
			// the whole per-step trace matches, not only the end
			for i in 0 ..< min(a.n, b.n) {
				ok := a.s[i].st[0] == b.s[i].st[1] && a.s[i].atk[0] == b.s[i].atk[1] && a.s[i].st[1] == b.s[i].st[0] && a.s[i].stun[1] == b.s[i].stun[0] && a.s[i].has_hit[0] == b.s[i].has_hit[1]
				if !ok {
					testing.expectf(t, false, "string %d vs %q: step %d differs between the sides", id, def, i)
					break
				}
			}
		}
	}
}

@(test)
test_p3_sync_rollback_inside_a_three_to_five_hit_string_restores_exactly :: proc(t: ^testing.T) {
	N :: 150
	for id in ([?]i32{38, 45, 34, 47, 42, 35, 40}) {
		script, _ := p3_script(id)
		for def in ([?]string{DEF_NONE, DEF_STAND}) {
			ref, _ := p0_duel(script, def, N)
			for at in 0 ..< 110 {
				sc, ok := note_make(script, def, N)
				testing.expect(t, ok)
				s: Game_State
				duel_init(&s)
				snap_s: Game_State
				snap_sc: Note_Script
				for i in 0 ..< N {
					if i == at {snap_s, snap_sc = s, sc}
					_ = note_step(&sc, &s)
				}
				s, sc = snap_s, snap_sc // roll back to a frame inside the string and replay it
				for note_step(&sc, &s) {}
				note_free(&sc)
				testing.expectf(t, s == ref, "string %d vs %q: rollback from step %d diverged", id, def, at)
				if s != ref {break}
			}
		}
	}
}

// ---------------------------------------------------------------- CHAOS

@(test)
test_p3_chaos_random_string_presses_keep_the_invariants_and_only_enter_links_from_their_parent :: proc(t: ^testing.T) {
	seen: [ATTACK_ROWS + 1]bool
	for sd in 0 ..< chaos_seeds(2) {
		seed := u64(23000 + sd)
		r := rng_seed(seed)
		s: Game_State
		duel_init(&s)
		s.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
		s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
		update_facing(&s)
		prev_atk: [2]i32
		prev_st: [2]Fighter_State
		btn_hold := [2]int{}
		for i in 0 ..< 6000 {
			pads: [2]Input
			for k in 0 ..< 2 {
				// a random attack press every few steps with a random direction; P2 mostly guards
				v := u32(su_rand(&r) >> 16)
				if btn_hold[k] > 0 {
					btn_hold[k] -= 1
				} else if v % 4 == 0 {
					btns := ATTACK_BUTTONS
					pads[k] = Input{btns[(v >> 8) % 4]}
					switch (v >> 16) % 6 {
					case 0: pads[k] += {.Down}
					case 1: pads[k] += {.Down, k == 0 ? .Right : .Left}
					case 2: pads[k] += {.Down, k == 0 ? .Left : .Right}
					}
					btn_hold[k] = 1
				}
				if k == 1 && (v >> 24) % 3 == 0 {pads[k] += {.Right}}
			}
			step(&s, pads)
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if f.state == .Attack && (f.atk != prev_atk[k] || prev_st[k] != .Attack) {
					seen[f.atk] = true
					if f.atk >= P3_FIRST && attack_row(f.atk).chord == .None {
						// a link row is entered only from its own parent, never from a press out of a free state
						ok := prev_st[k] == .Attack && link_parent(f.atk) == prev_atk[k]
						testing.expectf(t, ok, "seed %d step %d: row %d entered from row %d (%v)", seed, i, f.atk, prev_atk[k], prev_st[k])
					}
				}
				prev_atk[k], prev_st[k] = f.atk, f.state
			}
		}
	}
	reached := 0
	for id in P3_FIRST ..= P3_LAST {
		if seen[id] {reached += 1}
	}
	testing.expectf(t, reached >= 3, "the random presses reached only %d of the 15 new link rows", reached)
}

@(test)
test_p3_chaos_mirror_symmetry_with_strings :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(23500 + sd)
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
			same &&= p1.state_frame == p2.state_frame && p1.stun_len == p2.stun_len && p1.out_kind == p2.out_kind && p1.out_level == p2.out_level && p1.block_stance == p2.block_stance
			if !same {
				su_fail(t, "string mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}
