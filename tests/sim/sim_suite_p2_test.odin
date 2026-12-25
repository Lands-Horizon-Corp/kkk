package sim_tests

// CATEGORY: P2. Roadmap Phase 2, the leg moves (ADR 0023): buttons 3 and 4 with a direction picked from the command table,
// the ten kick singles (3, 4, f+3, f+4, d+3, d+4, d/b+4, b+3, b+4, d/f+3, d/f+4), the three leg strings (d+3,3  d/f+3,3  f+3~3),
// the Homing flag (4), the High_Crush window (d+3, d+4), Forced_Crouch (d/f+3, d/f+4) and the graybox Absolute that kept the
// knockdown reachable (d/b+3, row 20). Scripts use the Phase 0 notation helper; the helpers p1_run / p1_free_steps /
// p1_entries / p1_string_script of the p1 file are shared.
// Run only these: make test-cat CAT=p2

import "core:fmt"
import "core:testing"
import "../combo"

// Rows of Phase 2: the singles (a press from a free state), the string starters (link = row + 7 .. 9) and the graybox Absolute.
P2_SINGLES :: [?]i32{3, 4, 21, 22, 23, 24, 25, 26, 27, 28, 29}
P2_STARTERS :: [?]i32{23, 28, 21} // first moves of the leg strings; `link_to` is rows 30, 31, 32 in this order
P2_ABSOLUTE :: 20

// ---------------------------------------------------------------- HAPPY: the command table

@(test)
test_p2_happy_command_table_rows :: proc(t: ^testing.T) {
	Want :: struct {
		id:     i32,
		btn:    Button,
		dir:    Cmd_Dir,
		level:  Hit_Level,
		source: Move_Source,
		flags:  Move_Flags,
	}
	want := [?]Want {
		{3, .B3, .Neutral, .High, .Jin_TK8, {}},
		{4, .B4, .Neutral, .High, .Jin_TK8, {.Homing}},
		{20, .B3, .DB, .Absolute, .Graybox, {}},
		{21, .B3, .F, .Mid, .Jin_TK8, {}},
		{22, .B4, .F, .Mid, .Jin_TK8, {.Launches_On_CH}},
		{23, .B3, .D, .Low, .Jin_TK8, {.High_Crush}},
		{24, .B4, .D, .Low, .Jin_TK8, {.High_Crush}},
		{25, .B4, .DB, .Low, .Jin_TK8, {.High_Crush}},
		{26, .B3, .B, .Mid, .Jin_TK8, {.Crumple_On_CH}},
		{27, .B4, .B, .Mid, .Placeholder, {.Crumple_On_CH}},
		{28, .B3, .DF, .Mid, .Jin_TK8, {.Forced_Crouch}},
		{29, .B4, .DF, .Mid, .Jin_TK8, {.Forced_Crouch}},
		{30, .B3, .Neutral, .Mid, .Placeholder, {.String_Link, .High_Crush}},
		{31, .B3, .Neutral, .High, .Placeholder, {.String_Link}},
		{32, .B3, .Neutral, .High, .Jin_TK8, {.String_Link}},
	}
	for w in want {
		r := attack_row(w.id)
		testing.expectf(t, r.button == w.btn && r.dir == w.dir && r.level == w.level && r.source == w.source && r.flags == w.flags, "row %d: %v", w.id, r)
		testing.expect_value(t, r.damage + r.chip_on_block + r.hitstop, 0) // health-free: data only, never set
	}
	// the three starters name their links; the links carry no link of their own
	for s, k in P2_STARTERS {
		testing.expect_value(t, attack_row(s).link_to, i32(30 + k))
		l := attack_row(attack_row(s).link_to)
		testing.expectf(t, l.link_to == 0 && l.cancel_from_frame == 0, "link %d has a link of its own", l.id)
	}
	// only the graybox Absolute knocks down, and only it carries can_tech
	for r in ATTACKS {
		testing.expectf(t, r.knockdown == (r.id == P2_ABSOLUTE) && r.can_tech == (r.id == P2_ABSOLUTE), "%s: knockdown / can_tech", r.name)
	}
}

@(test)
test_p2_happy_press_picks_the_move_of_the_pad_direction :: proc(t: ^testing.T) {
	// button x direction -> row, through the real sim, P1 and P2 (P2 forward = Left): a single-frame press from Neutral
	Case :: struct {
		pad: Input, // P1 orientation
		id:  i32,
	}
	cases := [?]Case {
		{{.B3}, 3}, {{.Right, .B3}, 21}, {{.Left, .B3}, 26}, {{.Down, .B3}, 23}, {{.Down, .Right, .B3}, 28}, {{.Down, .Left, .B3}, 20},
		{{.B4}, 4}, {{.Right, .B4}, 22}, {{.Left, .B4}, 27}, {{.Down, .B4}, 24}, {{.Down, .Right, .B4}, 29}, {{.Down, .Left, .B4}, 25},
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
test_p2_happy_the_direction_is_read_on_the_press_edge_frame_for_kicks :: proc(t: ^testing.T) {
	// a direction that arrives after the button does not change the move (the p1 rule holds for legs): `d` one step late = `3`
	s: Game_State
	init(&s)
	step(&s, {{.B3}, {}})
	testing.expect_value(t, s.fighters[0].atk, i32(3))
	s2: Game_State
	init(&s2)
	step(&s2, {{.Down, .B3}, {}}) // d on the press frame: d+3
	testing.expect_value(t, s2.fighters[0].atk, i32(23))
	// held d, then 3: the direction is on the press-edge frame, so d+3 as well
	s3: Game_State
	init(&s3)
	run(&s3, {.Down}, {}, 12)
	step(&s3, {{.Down, .B3}, {}})
	testing.expect_value(t, s3.fighters[0].atk, i32(23))
}

// ---------------------------------------------------------------- HAPPY: frame data equals the table

@(test)
test_p2_happy_startup_active_recovery_equal_the_data_for_every_leg_move :: proc(t: ^testing.T) {
	ids := [?]i32{3, 4, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29}
	for id in ids {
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

@(test)
test_p2_happy_startups_are_the_documented_jin_numbers :: proc(t: ^testing.T) {
	// id -> startup: 3 i14, 4 i13, f+3 i14, f+4 i16, d+3 i15, d+4 i16, d/b+4 i20, b+3 i16, b+4 i17, d/f+3 i12, d/f+4 i20
	doc := [?][2]i32{{3, 14}, {4, 13}, {21, 14}, {22, 16}, {23, 15}, {24, 16}, {25, 20}, {26, 16}, {27, 17}, {28, 12}, {29, 20}}
	for d in doc {
		testing.expect_value(t, attack_row(d[0]).startup, d[1])
	}
	// the leg lows are slower than the i10 jab by design (a low that beats the jab would break the punish floor)
	for id in ([?]i32{23, 24, 25}) {
		testing.expect(t, attack_row(id).startup >= 15 && attack_row(id).level == .Low)
	}
}

@(test)
test_p2_sync_frame_advantage_on_block_hit_and_counter_hit_equals_the_data :: proc(t: ^testing.T) {
	// id, block, hit, counter-hit (the reference numbers, see ADR 0023)
	doc := [?][4]i32{
		{3, -7, 4, 4}, {4, -9, 10, 13}, {21, -16, -5, -5}, {22, -8, 4, 4}, {23, -14, -3, -3}, {24, -12, -1, -1}, {25, -13, 3, 13},
		{26, -6, 5, 5}, {27, -7, 5, 5}, {28, -8, 3, 3}, {29, 0, 8, 8},
	}
	for d in doc {
		id := d[0]
		m := attack_row(id)
		testing.expect_value(t, frame_advantage(m, .Blocked), d[1])
		testing.expect_value(t, frame_advantage(m, .Hit), d[2])
		testing.expect_value(t, frame_advantage(m, .Hit, true), d[3])
		defence := m.level == .Low ? "0 P2 d/b" : "0 P2 b"
		for mode in 0 ..< 3 { // 0 block, 1 hit, 2 counter-hit (P2 starts its own 40 f graybox Absolute)
			p2 := mode == 0 ? defence : (mode == 1 ? "" : "2 P2 d/b+3\n3 P2 n")
			tr, ok := p1_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), p2, 190, wall = mode == 0)
			testing.expect(t, ok)
			a, dd := p1_free_steps(&tr)
			kind := mode == 0 ? Hit_Kind.Blocked : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(tr.end.fighters[0].out_kind) == kind, "%s mode %d: out_kind %d", m.name, mode, tr.end.fighters[0].out_kind)
			want := frame_advantage(m, kind, mode == 2)
			testing.expectf(t, i32(dd - a) == want, "%s mode %d: sim %d, data %d", m.name, mode, dd - a, want)
		}
	}
}

@(test)
test_p2_sync_leg_string_link_advantage_is_measured_from_the_link :: proc(t: ^testing.T) {
	doc := [?][3]i32{{30, -9, 2}, {31, -8, 4}, {32, -8, 8}}
	for first, k in P2_STARTERS {
		l := attack_row(attack_row(first).link_to)
		testing.expect_value(t, l.id, doc[k][0])
		testing.expect_value(t, frame_advantage(l, .Blocked), doc[k][1])
		testing.expect_value(t, frame_advantage(l, .Hit), doc[k][2])
		at := int(attack_row(first).cancel_from_frame) + 1
		for blocked in ([?]bool{true, false}) {
			// d+3 is a low: its starter is crouch-blocked, then the link (Mid) hits a crouch blocker, so the second defence is a plain
			// stand block for the Mid / High links; use the hit case for the exact advantage and the block case with a stand guard
			tr, ok := p1_run(p1_string_script(first, at), blocked ? "0 P2 b" : "", 220, wall = blocked)
			testing.expect(t, ok)
			a, dd := p1_free_steps(&tr)
			kind := blocked ? Hit_Kind.Blocked : Hit_Kind.Hit
			if blocked && first == 23 {continue} // d+3 (Low) is not blocked by a stand guard: the starter hits, the link is blocked (measured below)
			if !blocked && first == 28 {continue} // d/f+3 forces a crouch on hit: its High link whiffs (next test)
			testing.expectf(t, Hit_Kind(tr.end.fighters[0].out_kind) == kind, "%s blocked=%v: out_kind %d", l.name, blocked, tr.end.fighters[0].out_kind)
			testing.expectf(t, i32(dd - a) == frame_advantage(l, kind), "%s blocked=%v: sim %d, data %d", l.name, blocked, dd - a, frame_advantage(l, kind))
			testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), l.level)
		}
	}
}

// ---------------------------------------------------------------- HAPPY: hit level against stances

@(test)
test_p2_happy_high_is_ducked_mid_and_low_hit_crouchers_and_guards_follow_the_level :: proc(t: ^testing.T) {
	for id in P2_SINGLES {
		row := attack_row(id)
		for st in ([?]Stance{.Crouch, .Crouch_Block, .Crouch_Walk}) {
			r := duel_run(id, st)
			switch row.level {
			case .High:
				testing.expectf(t, r.kind == .Whiff, "%s vs %v: %v (a High is ducked)", row.name, st, r.kind)
			case .Mid:
				testing.expectf(t, r.kind == .Hit, "%s vs %v: %v (a Mid hits a crouching target)", row.name, st, r.kind)
			case .Low:
				want: Hit_Kind = st == .Crouch_Block ? .Blocked : .Hit
				testing.expectf(t, r.kind == want, "%s vs %v: %v want %v", row.name, st, r.kind, want)
			case .Absolute:
			}
		}
		// the stand guard blocks High and Mid and eats a Low; an idle target eats everything
		testing.expect_value(t, duel_run(id, .Standing_Back).kind, row.level == .Low ? Hit_Kind.Hit : Hit_Kind.Blocked)
		testing.expect_value(t, duel_run(id, .Guard).kind, row.level == .Low ? Hit_Kind.Hit : Hit_Kind.Blocked)
		testing.expect_value(t, duel_run(id, .Standing).kind, Hit_Kind.Hit)
	}
}

@(test)
test_p2_happy_the_whole_matrix_holds_for_every_leg_move_and_both_sides :: proc(t: ^testing.T) {
	m := MATRIX
	for id in P2_SINGLES {
		for st in Stance {
			if st == .Airborne || st == .Sidestep || st == .Backdash || st == .Run {continue} // timing / range stances: covered by the block tests
			a := duel_run(id, st)
			b := duel_run(id, st, swap = true)
			want := m[st][int(attack_row(id).level)]
			testing.expectf(t, a.kind == want, "%s vs %v: %v want %v", attack_row(id).name, st, a.kind, want)
			testing.expectf(t, a.kind == b.kind && a.hits == b.hits && a.stun_n == b.stun_n, "%s vs %v: P1->P2 %v/%d, P2->P1 %v/%d", attack_row(id).name, st, a.kind, a.hits, b.kind, b.hits)
		}
	}
}

@(test)
test_p2_happy_leg_volumes_have_the_level_band_and_the_range_edge :: proc(t: ^testing.T) {
	for id in P2_SINGLES {
		r := attack_row(id)
		lo, hi := level_band(r.level)
		switch r.level {
		case .High:
			testing.expectf(t, lo == BAND_HIGH_LO && hi == BAND_HIGH_HI, "%s: band", r.name)
		case .Mid:
			testing.expectf(t, lo == BAND_MID_LO && hi == BAND_MID_HI, "%s: band", r.name)
		case .Low:
			testing.expectf(t, lo == BAND_LOW_LO && hi == BAND_LOW_HI, "%s: band", r.name)
		case .Absolute:
		}
		// a kick reaches farther than a hand: 0.95 .. 1.25 m, radius 0.35 .. 0.45
		testing.expectf(t, r.reach >= FIXED_ONE * 95 / 100 && r.reach <= FIXED_ONE * 125 / 100 && r.radius >= FIXED_ONE * 35 / 100 && r.radius <= FIXED_ONE * 45 / 100, "%s: reach %d radius %d", r.name, r.reach, r.radius)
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

// ---------------------------------------------------------------- HAPPY: knockdown still works through the graybox Absolute

@(test)
test_p2_happy_the_graybox_absolute_d_b_3_still_knocks_down_and_buttons_3_and_4_alone_never_do :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	step(&s, {ABS_PAD_P1, {}})
	testing.expect_value(t, s.fighters[0].atk, i32(P2_ABSOLUTE))
	hit := false
	for _ in 0 ..< 60 {
		step(&s, {{}, {}})
		if s.fighters[1].state == .Air_Hit {hit = true; break}
	}
	testing.expect(t, hit, "d/b+3 never launched the defender into Air_Hit")
	testing.expect(t, kd_can_tech(&s.fighters[1]), "the graybox Absolute must be techable (can_tech)")
	// every OTHER row of buttons 3 and 4 only stuns
	for id in P2_SINGLES {
		d := duel_run(id, .Standing)
		testing.expectf(t, d.kind == .Hit && !is_knockdown_state(d.s.fighters[1].state), "%s knocked down", attack_row(id).name)
	}
	// it is unblockable and keeps its evasions (the old button-4 behaviour)
	testing.expect_value(t, duel_run(P2_ABSOLUTE, .Standing_Back).kind, Hit_Kind.Hit)
	testing.expect_value(t, duel_run(P2_ABSOLUTE, .Crouch_Block).kind, Hit_Kind.Hit)
	testing.expect_value(t, duel_run(P2_ABSOLUTE, .Sidestep).kind, Hit_Kind.Whiff)
}

// ---------------------------------------------------------------- HAPPY: homing

@(test)
test_p2_happy_homing_data_only_the_roundhouse_tracks_one_side :: proc(t: ^testing.T) {
	for r in ATTACKS {
		if r.id == 4 {
			testing.expect(t, .Homing in r.flags)
			testing.expect(t, r.track_left >= r.startup + r.active - 1 && r.track_right == 0, "4 tracks the left side through its active frames only")
		} else {
			testing.expectf(t, .Homing not_in r.flags && r.track_left == 0 && r.track_right == 0, "%s: tracking data without the flag", r.name)
		}
	}
}

// A defender stood at a lateral offset beyond the locked volume, placed during the startup (after the attacker's facing is
// locked): the homing row connects when the defender is on the tracked side, a plain row whiffs. Direct placement, because a
// sidestep (about 0.05 m / f) cannot reach 0.9 m of lateral offset inside the 13 f startup of a kick.
p2_lateral :: proc(id: i32, z: Fixed, swap: bool) -> (kind: Hit_Kind, hit: bool) {
	s: Game_State
	duel_init(&s)
	a, d := swap ? 1 : 0, swap ? 0 : 1
	inject_attack(&s.fighters[a], id)
	// defender (1.2 m away radially) displaced sideways by z; the sign is in WORLD coordinates (z > 0 = P1's left, P2's right)
	s.fighters[d].pos = {s.fighters[d].pos.x - (swap ? fixed_neg(FIXED_ONE / 10) : FIXED_ONE / 10), z}
	step(&s, {{}, {}})
	return Hit_Kind(s.fighters[a].out_kind), s.fighters[a].has_hit != 0
}

@(test)
test_p2_happy_homing_connects_through_a_lateral_offset_on_the_tracked_side_only :: proc(t: ^testing.T) {
	off := Fixed(FIXED_ONE * 9 / 10) // beyond reach + radius + hurt radius of the locked volume (0.85 m max lateral)
	// P1 faces +x: world z > 0 is its left. The plain high kick `3` whiffs at +-0.9 m, the homing `4` hits on the left only.
	for z in ([?]Fixed{off, fixed_neg(off)}) {
		_, hit3 := p2_lateral(3, z, false)
		testing.expectf(t, !hit3, "the plain 3 reached a defender at z %d", z)
	}
	_, left := p2_lateral(4, off, false)
	_, right := p2_lateral(4, fixed_neg(off), false)
	testing.expect(t, left, "4 did not track a defender on its left")
	testing.expect(t, !right, "4 tracked the right side (only the left is tracked)")
	// P2 attacks P1: P2 faces -x, its left is world z < 0: the mirrored result
	_, left2 := p2_lateral(4, fixed_neg(off), true)
	_, right2 := p2_lateral(4, off, true)
	testing.expect(t, left2, "P2's 4 did not track a defender on ITS left")
	testing.expect(t, !right2, "P2's 4 tracked its right side")
}

@(test)
test_p2_happy_homing_changes_nothing_for_a_defender_straight_ahead_or_out_of_range :: proc(t: ^testing.T) {
	// straight ahead: identical to the locked volume (the whole matrix still holds, tested above); too far: tracking does not extend the reach
	_, hit := p2_lateral(4, 0, false)
	testing.expect(t, hit)
	s: Game_State
	duel_init(&s)
	s.fighters[1].pos = {FIXED_ONE * 3 / 2, FIXED_ONE * 9 / 10} // 1.75 m from P1: beyond 4's reach 1.15 + 0.35 + 0.45 = 1.95? no, inside; push it out
	s.fighters[1].pos = {FIXED_ONE * 2, FIXED_ONE} // 2.2 m away: beyond the range (1.95 m)
	inject_attack(&s.fighters[0], 4)
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].has_hit, i32(0))
}

// ---------------------------------------------------------------- HAPPY: crush and forced crouch

@(test)
test_p2_happy_high_crush_window_lowers_the_hurt_cylinder_of_d_3_and_d_4 :: proc(t: ^testing.T) {
	for id in ([?]i32{23, 24}) {
		row := attack_row(id)
		testing.expect(t, .High_Crush in row.flags && row.crush_from >= 1 && row.crush_until >= row.startup, "crush window must cover the startup")
		s: Game_State
		duel_init(&s)
		step(&s, {move_input(id), {}})
		for n in 1 ..= int(attack_total(row)) {
			f := &s.fighters[0]
			inside := i32(n) >= row.crush_from && i32(n) <= row.crush_until
			testing.expectf(t, in_high_crush(f) == inside, "%s frame %d: in_high_crush %v want %v", row.name, n, in_high_crush(f), inside)
			_, _, y0, y1 := hurt_volume(f)
			testing.expectf(t, (y1 - y0 == Fixed(HURT_CROUCH_H)) == inside, "%s frame %d: hurt height %d", row.name, n, y1 - y0)
			step(&s, {{}, {}})
		}
		testing.expect(t, !in_high_crush(&s.fighters[0]))
	}
	// a plain kick never crushes
	testing.expect(t, !in_high_crush(&Fighter{state = .Attack, atk = 3, state_frame = 5}))
}

@(test)
test_p2_happy_a_high_whiffs_over_a_high_crushing_low_but_a_mid_still_hits_it :: proc(t: ^testing.T) {
	for id in ([?]i32{23, 24}) {
		row := attack_row(id)
		// P1 starts the low; P2's attack is active on a step inside the crush window
		for att, level in ([?]i32{1, 9}) { // jab (High) and d/f+1 (Mid)
			s: Game_State
			duel_init(&s)
			step(&s, {move_input(id), {}}) // P1 frame 1 = this step
			run(&s, {}, {}, 3) // P1 is at frame 5 (inside the window starting at frame 4)
			inject_attack(&s.fighters[1], att) // P2's move is active on the NEXT step (P1 frame 6, inside the window)
			step(&s, {{}, {}})
			if level == 0 {
				testing.expectf(t, in_high_crush(&s.fighters[0]), "%s: not crushing at the contact step", row.name)
				testing.expectf(t, s.fighters[1].has_hit == 0, "%s: a High connected inside the crush window", row.name)
			} else { // the Mid connects and interrupts the low (its crush window ends with the move)
				testing.expectf(t, s.fighters[1].has_hit != 0, "%s: a Mid did not connect with a high-crushing low", row.name)
				testing.expect_value(t, s.fighters[0].state, Fighter_State.Hit_Stun)
			}
		}
	}
}

@(test)
test_p2_happy_forced_crouch_on_hit_only :: proc(t: ^testing.T) {
	for id in ([?]i32{28, 29}) {
		row := attack_row(id)
		testing.expect(t, .Forced_Crouch in row.flags)
		// hit: the victim is crouching in Hit_Stun for the whole stun, the mark ends with it
		d := duel_run(id, .Standing)
		testing.expect_value(t, d.kind, Hit_Kind.Hit)
		s: Game_State
		duel_init(&s)
		step(&s, {move_input(id), {}})
		crouched_steps, stun_steps := 0, 0
		for _ in 0 ..< 120 {
			step(&s, {{}, {}})
			v := &s.fighters[1]
			if v.state == .Hit_Stun {
				stun_steps += 1
				if is_forced_crouch(v) {crouched_steps += 1}
				_, _, y0, y1 := hurt_volume(v)
				testing.expectf(t, y1 - y0 == Fixed(HURT_CROUCH_H) || !is_forced_crouch(v), "%s: forced crouch with a standing cylinder", row.name)
			}
		}
		testing.expectf(t, stun_steps > 0 && crouched_steps == stun_steps, "%s: %d of %d stun steps crouched", row.name, crouched_steps, stun_steps)
		testing.expect_value(t, s.fighters[1].block_stance, i32(0))
		// blocked: no forced crouch (the block stance is the defender's own)
		b := duel_run(id, .Standing_Back)
		testing.expect_value(t, b.kind, Hit_Kind.Blocked)
		testing.expect(t, !is_forced_crouch(&b.s.fighters[1]))
		// every other kick leaves the victim standing in hitstun
		plain := duel_run(3, .Standing)
		testing.expect(t, !is_forced_crouch(&plain.s.fighters[1]))
	}
}

@(test)
test_p2_happy_a_forced_crouching_victim_ducks_a_high_follow_up_but_not_a_mid :: proc(t: ^testing.T) {
	for st in ([?]i32{0, STANCE_FORCED_CROUCH}) {
		for att in ([?]i32{1, 9}) { // jab High, d/f+1 Mid
			s: Game_State
			duel_init(&s)
			enter_stun(&s.fighters[1], .Hit_Stun, 30, st, 0)
			inject_attack(&s.fighters[0], att)
			step(&s, {{}, {}})
			connected := s.fighters[0].has_hit != 0
			want := !(st == STANCE_FORCED_CROUCH && att == 1) // only the High whiffs over the forced crouch
			testing.expectf(t, connected == want, "stance %d, row %d: connected %v want %v", st, att, connected, want)
		}
	}
}

@(test)
test_p2_happy_a_counter_hit_forced_crouch_keeps_both_marks :: proc(t: ^testing.T) {
	// P2 starts its own slow Absolute; P1's d/f+4 (i20) lands in its startup (the Absolute is i40): CH + forced crouch together
	tr, ok := p1_run("2 P1 d/f+4\n3 P1 n", "2 P2 d/b+3\n3 P2 n", 120)
	testing.expect(t, ok)
	hit_step := 2 + int(attack_row(29).startup) - 1
	testing.expect(t, tr.s[hit_step].ch[1], "not a counter-hit")
	s: Game_State
	duel_init(&s)
	enter_stun(&s.fighters[1], .Hit_Stun, 20, STANCE_COUNTER_HIT | STANCE_FORCED_CROUCH, 0)
	testing.expect(t, is_counter_hit(&s.fighters[1]) && is_forced_crouch(&s.fighters[1]))
}

// ---------------------------------------------------------------- HAPPY / SAD: strings

@(test)
test_p2_happy_leg_string_levels_are_the_documented_pairs :: proc(t: ^testing.T) {
	// d+3,3 (Low, Mid)  d/f+3,3 (Mid, High)  f+3~3 (Mid, High)
	want := [?][2]Hit_Level{{.Low, .Mid}, {.Mid, .High}, {.Mid, .High}}
	for first, k in P2_STARTERS {
		testing.expect_value(t, attack_row(first).level, want[k][0])
		testing.expect_value(t, attack_row(attack_row(first).link_to).level, want[k][1])
	}
}

@(test)
test_p2_happy_leg_string_link_starts_only_inside_its_window_buffer_included :: proc(t: ^testing.T) {
	for first in P2_STARTERS {
		row := attack_row(first)
		testing.expect(t, row.cancel_from_frame >= row.startup + row.active, "the window opens before the starter's active frames end")
		testing.expect(t, row.cancel_until_frame < attack_total(row), "the window outlives the move")
		for at in 3 ..< int(attack_total(row)) + 8 {
			tr, ok := p1_run(p1_string_script(first, at), "", 2 + int(attack_total(row)) + 90, far = true)
			testing.expect(t, ok)
			got, count := p1_entries(&tr, 0, row.link_to)
			want := p1_expected_link_step(first, at)
			testing.expectf(t, got == want, "%s: press at step %d linked at %d, want %d", row.name, at, got, want)
			testing.expectf(t, count <= 1, "%s: press at step %d entered the link %d times", row.name, at, count)
		}
	}
}

@(test)
test_p2_happy_f_3_tilde_3_is_the_narrow_slide_window :: proc(t: ^testing.T) {
	row := attack_row(21)
	testing.expect(t, row.cancel_until_frame - row.cancel_from_frame <= 4, "f+3~3 must stay a tight window (<= 4 frames wide)")
	for first in ([?]i32{23, 28}) {
		r := attack_row(first)
		testing.expect(t, r.cancel_until_frame - r.cancel_from_frame > row.cancel_until_frame - row.cancel_from_frame, "the d+3,3 / d/f+3,3 windows are wider than the slide input")
	}
	// a press 6+ frames after the window closes is the plain `3` once the kick is over, never the Stinger
	late := int(row.cancel_until_frame) + 3
	tr, _ := p1_run(p1_string_script(21, late), "", 2 + int(attack_total(row)) + 80, far = true)
	got, _ := p1_entries(&tr, 0, 32)
	testing.expect_value(t, got, -1)
}

@(test)
test_p2_happy_d_f_3_3_high_follow_up_is_ducked_on_hit_and_hits_on_block :: proc(t: ^testing.T) {
	// on hit: the forced crouch (d/f+3) ducks the High second kick; on block: the stand guard blocks both hits
	tr, _ := p1_run(p1_string_script(28, int(attack_row(28).cancel_from_frame) + 1), "", 120)
	testing.expect_value(t, Hit_Kind(tr.end.fighters[0].out_kind), Hit_Kind.Whiff)
	tr2, _ := p1_run(p1_string_script(28, int(attack_row(28).cancel_from_frame) + 1), "0 P2 b", 120, wall = true)
	testing.expect_value(t, Hit_Kind(tr2.end.fighters[0].out_kind), Hit_Kind.Blocked)
	testing.expect_value(t, Hit_Level(tr2.end.fighters[0].out_level), Hit_Level.High)
}

@(test)
test_p2_happy_buffered_follow_up_fires_once_and_the_link_runs_its_own_data :: proc(t: ^testing.T) {
	for first in P2_STARTERS {
		row := attack_row(first)
		link := attack_row(row.link_to)
		at := int(row.cancel_from_frame) + 1 - ATTACK_BUFFER_FRAMES
		tr, ok := p1_run(p1_string_script(first, at), "", 2 + int(attack_total(row)) + int(attack_total(link)) + 30, far = true)
		testing.expect(t, ok)
		start, count := p1_entries(&tr, 0, link.id)
		testing.expect_value(t, start, int(row.cancel_from_frame) + 1)
		testing.expect_value(t, count, 1)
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
		testing.expect_value(t, tr.end.fighters[0].state, Fighter_State.Neutral) // the spent press did not start a third move
	}
}

@(test)
test_p2_happy_a_leg_string_hits_twice_once_per_move_instance :: proc(t: ^testing.T) {
	for first in P2_STARTERS {
		row := attack_row(first)
		link := attack_row(row.link_to)
		tr, ok := p1_run(p1_string_script(first, int(row.cancel_from_frame) + 1), "", 2 + int(attack_total(row)) + int(attack_total(link)) + 20)
		testing.expect(t, ok)
		rises := 0
		prev_has: i32
		for i in 0 ..< tr.n {
			if tr.s[i].has_hit[0] == 1 && prev_has == 0 {rises += 1}
			prev_has = tr.s[i].has_hit[0]
		}
		if .Forced_Crouch in row.flags && link.level == .High {
			// d/f+3,3 (Mid, High): the first hit leaves the victim in a forced crouch, so the High follow-up whiffs over it on HIT
			// (a block mixup: see test_p2_happy_d_f_3_3_high_follow_up_is_ducked_on_hit_and_hits_on_block)
			testing.expectf(t, rises == 1, "%s: has_hit rose %d times on hit, want 1 (the High is ducked)", row.name, rises)
			continue
		}
		testing.expectf(t, rises == 2, "%s: has_hit rose %d times, want 2 (one per move instance)", row.name, rises)
		link_hit := int(row.cancel_from_frame) + 1 + int(link.startup) - 1
		testing.expect_value(t, tr.s[link_hit].stun[1], link.hitstun)
		testing.expect_value(t, tr.s[link_hit].st[1], Fighter_State.Hit_Stun)
		testing.expect_value(t, Hit_Level(tr.end.fighters[0].out_level), link.level)
	}
}

@(test)
test_p2_sad_a_press_after_the_window_never_links_and_never_double_fires :: proc(t: ^testing.T) {
	for first in P2_STARTERS {
		row := attack_row(first)
		link := row.link_to
		// the starter is BLOCKED (Low starter: crouch block), then recovers past its window; the follow-up button comes too late
		defence := row.level == .Low ? "0 P2 d/b" : "0 P2 b"
		for at in int(row.cancel_until_frame) + 2 ..< int(attack_total(row)) + 6 {
			tr, ok := p1_run(p1_string_script(first, at), defence, 2 + int(attack_total(row)) + 60, wall = true)
			testing.expect(t, ok)
			got, _ := p1_entries(&tr, 0, link)
			testing.expectf(t, got == -1, "%s: a press at step %d (window ends at step %d) linked at step %d", row.name, at, int(row.cancel_until_frame) + 1, got)
		}
		// the same button from Neutral is the plain `3`, never the link row
		tr, _ := p1_run("2 P1 3\n3 P1 n", "", 12, far = true)
		got, _ := p1_entries(&tr, 0, link)
		testing.expect_value(t, got, -1)
	}
}

@(test)
test_p2_sad_a_whiffed_leg_starter_still_links_and_an_interrupted_one_does_not :: proc(t: ^testing.T) {
	row := attack_row(23)
	tr, _ := p1_run(p1_string_script(23, int(row.cancel_from_frame) + 1), "", 90, far = true)
	got, _ := p1_entries(&tr, 0, row.link_to)
	testing.expect_value(t, got, int(row.cancel_from_frame) + 1)
	// P2's d/f+1 (Mid, i13) pressed at step 2 is active at step 14 and hits P1 during its d+3 startup (pressed at step 4; a High
	// jab would whiff over the d+3 crush frames): the string is gone
	tr2, _ := p1_run("4 P1 d+3\n5 P1 n\n20 P1 3\n21 P1 n", "2 P2 d/f+1\n3 P2 n", 90)
	got2, _ := p1_entries(&tr2, 0, row.link_to)
	testing.expect_value(t, got2, -1)
	testing.expect_value(t, tr2.s[15].st[0], Fighter_State.Hit_Stun)
}

// ---------------------------------------------------------------- HAPPY: kicks out of every movement state (tests/combo families)

// After every non-attack family of the combo set (movement, crouch, guard, jump ...) plus a 30 f idle gap, each leg move
// starts exactly once on its first press and runs its data; P1 and P2 give the same result. The whole set is chained for
// both fighters with invariants every step.
@(test)
test_p2_happy_every_leg_move_starts_after_every_movement_family :: proc(t: ^testing.T) {
	legs := [?]struct {
		fam: string,
		row: i32,
	}{{"3", 3}, {"4", 4}, {"f+3", 21}, {"f+4", 22}, {"d+3", 23}, {"d+4", 24}, {"d/b+4", 25}, {"b+3", 26}, {"b+4", 27}, {"d/f+3", 28}, {"d/f+4", 29}}
	fam_of :: proc(name: string) -> int {
		for f, i in combo.FAMILIES {
			if f.name == name {return i}
		}
		return -1
	}
	runs := 0
	for mv in 0 ..< combo.FAMILY_COUNT {
		if combo.FAMILIES[mv].atk {continue}
		for lg in legs {
			li := fam_of(lg.fam)
			testing.expectf(t, li >= 0, "no combo family %s", lg.fam)
			for who in 0 ..< 2 {
				pads := combo.build({mv, li}, {80}, 70)
				defer delete(pads)
				s: Game_State
				init(&s)
				s.fighters[0].pos = {fixed_neg(FIXED_ONE * 3), 0}
				s.fighters[1].pos = {FIXED_ONE * 3, 0}
				update_facing(&s)
				mvn := 0
				for sg in combo.FAMILIES[mv].segs {mvn += sg.n}
				entries := 0
				prev := false
				for i in 0 ..< len(pads) {
					in2: [2]Input
					in2[who] = who == 0 ? pads[i] : mirror(pads[i])
					step(&s, in2)
					f := &s.fighters[who]
					on := f.state == .Attack && f.atk == lg.row
					if on && !prev && i >= mvn {entries += 1}
					prev = on
					if msg := check_invariants(&s, i + 1); msg != "" {
						testing.expectf(t, false, "%s then %s P%d step %d: %s", combo.FAMILIES[mv].name, lg.fam, who + 1, i, msg)
						return
					}
				}
				testing.expectf(t, entries == 1, "%s then %s P%d: the leg move started %d times", combo.FAMILIES[mv].name, lg.fam, who + 1, entries)
				runs += 1
			}
		}
	}
	testing.expect(t, runs >= 17 * 11 * 2, "too few movement x leg chains ran")
}

// ---------------------------------------------------------------- SAD / POISON / ZERO

@(test)
test_p2_sad_up_and_opposite_cardinals_never_select_a_kick_move :: proc(t: ^testing.T) {
	cases := [?]struct {
		pad: Input,
		id:  i32,
	}{
		{{.Up, .Right, .B3}, 3}, {{.Up, .Left, .B4}, 4}, {{.Up, .Down, .Right, .B3}, 21}, // u+d is neutral: f+3, never d/f+3
		{{.Left, .Right, .B3}, 3}, {{.Left, .Right, .Down, .B4}, 24}, // f+b is neutral, the d stays: d+4
		{{.Down, .Left, .Right, .B3}, 23},
	}
	for c in cases {
		s: Game_State
		init(&s)
		step(&s, {c.pad, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == c.id, "%v -> atk %d, want %d", c.pad, s.fighters[0].atk, c.id)
	}
}

@(test)
test_p2_happy_ws_kicks_out_of_the_crouch_rise_are_built_in_phase_6a :: proc(t: ^testing.T) {
	// ADR 0034 (Phase 6a): WS+4 (row 56) is built; WS+3 has no row of its own and is the plain left kick. Both start out of Rising at once.
	for e in ([?][2]i32{{i32(Button.B3), 3}, {i32(Button.B4), 56}}) {
		s: Game_State
		init(&s)
		enter_state(&s.fighters[0], .Rising)
		step(&s, {{Button(e[0])}, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && s.fighters[0].atk == e[1], "%v out of Rising started %v row %d, want row %d", Button(e[0]), s.fighters[0].state, s.fighters[0].atk, e[1])
	}
}

@(test)
test_p2_poison_corrupted_move_ids_and_stances_are_sanitized :: proc(t: ^testing.T) {
	for bad in ([?]i32{-1, 0, 5, 6, 7, 8, 33, 99, max(i32), min(i32)}) {
		s: Game_State
		duel_init(&s)
		s.fighters[0].state = .Attack
		s.fighters[0].atk = bad
		step(&s, {{}, {}})
		if msg := check_invariants(&s, 1); msg != "" {
			testing.expectf(t, false, "atk %d: %s", bad, msg)
		}
	}
	for v in ([?]i32{-7, 0, 1, 2, 3, 4, 99, max(i32), min(i32)}) {
		s: Game_State
		duel_init(&s)
		enter_stun(&s.fighters[1], .Hit_Stun, 10, 0, 0)
		s.fighters[1].block_stance = v
		step(&s, {{}, {}})
		bs := s.fighters[1].block_stance
		testing.expectf(t, bs >= 0 && bs <= STANCE_HIT_MAX, "Hit_Stun block_stance %d -> %d", v, bs)
		// a Forced_Crouch mark outside Hit_Stun is cleared with the stun
		s.fighters[1].state = .Neutral
		s.fighters[1].block_stance = v
		step(&s, {{}, {}})
		testing.expect_value(t, s.fighters[1].block_stance, i32(0))
	}
}

@(test)
test_p2_poison_corrupted_link_window_inputs_never_double_fire :: proc(t: ^testing.T) {
	for first in P2_STARTERS {
		for pad in 0 ..< 256 {
			s: Game_State
			duel_init(&s)
			entries, prev := 0, false
			for i in 0 ..< 90 {
				p := i == 2 ? move_input(first) : (i >= 8 && i <= 36 ? transmute(Input)u16(pad | 0xAB00) : Input{})
				step(&s, {p, {}})
				on := s.fighters[0].state == .Attack && s.fighters[0].atk == attack_row(first).link_to
				if on && !prev {entries += 1}
				prev = on
				if msg := check_invariants(&s, i + 1); msg != "" {
					testing.expectf(t, false, "row %d pad %x step %d: %s", first, pad, i, msg)
					return
				}
			}
			testing.expectf(t, entries <= 1, "row %d pad %x: link entered %d times", first, pad, entries)
		}
	}
}

@(test)
test_p2_poison_tracking_with_corrupt_positions_stays_finite :: proc(t: ^testing.T) {
	// homing re-aims at the defender: a defender on top of the attacker (zero vector) or at the arena's extremes must not crash or NaN
	for pos in ([?]Vec2{{0, 0}, {Fixed(max(i32)), Fixed(max(i32))}, {Fixed(min(i32)), 0}, {0, Fixed(min(i32))}}) {
		s: Game_State
		duel_init(&s)
		inject_attack(&s.fighters[0], 4)
		s.fighters[0].pos = {}
		s.fighters[1].pos = pos
		step(&s, {{}, {}})
		if msg := check_invariants(&s, 1); msg != "" {
			testing.expectf(t, false, "pos %v: %s", pos, msg)
		}
	}
}

@(test)
test_p2_zero_defaults_are_inert :: proc(t: ^testing.T) {
	m: Move_Def
	testing.expect(t, m.track_left == 0 && m.track_right == 0 && m.crush_from == 0 && m.crush_until == 0 && m.flags == {})
	f: Fighter
	testing.expect(t, !in_high_crush(&f) && !is_forced_crouch(&f))
	// a plain idle fighter never reads as crushing, and no kick press = no kick
	s: Game_State
	init(&s)
	run(&s, {}, {}, 30)
	testing.expect(t, !in_high_crush(&s.fighters[0]) && !in_high_crush(&s.fighters[1]))
	testing.expect_value(t, s.fighters[0].atk, i32(0))
}

// ---------------------------------------------------------------- SYNC: mirror, rollback

@(test)
test_p2_sync_mirror_hash_for_every_leg_move_both_sides_same_script :: proc(t: ^testing.T) {
	for id in ([?]i32{3, 4, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29}) {
		note := move_note(id)
		l1, l2 := fmt.tprintf("2 P1 %s\n3 P1 n", note), fmt.tprintf("2 P2 %s\n3 P2 n", note)
		s, ok := p0_duel(l1, l2, 120)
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
test_p2_sync_mirrored_roles_give_the_mirrored_result :: proc(t: ^testing.T) {
	for id in P2_SINGLES {
		for st in ([?]Stance{.Standing_Back, .Crouch_Block, .Standing}) {
			a := duel_run(id, st)
			b := duel_run(id, st, swap = true)
			testing.expectf(t, a.kind == b.kind && a.hits == b.hits && a.contact == b.contact && a.stun_n == b.stun_n, "%s vs %v: P1->P2 and P2->P1 differ", attack_row(id).name, st)
		}
	}
}

@(test)
test_p2_sync_rollback_inside_a_leg_string_restores_exactly :: proc(t: ^testing.T) {
	N :: 130
	for first in P2_STARTERS {
		row := attack_row(first)
		p1 := p1_string_script(first, int(row.cancel_from_frame) + 1)
		p2 := row.level == .Low ? "0 P2 d/b" : "0 P2 b"
		ref, _ := p0_duel(p1, p2, N)
		for at in 0 ..< 100 {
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
			s, sc = snap_s, snap_sc
			for note_step(&sc, &s) {}
			note_free(&sc)
			testing.expectf(t, s == ref, "%s: rollback from step %d diverged", row.name, at)
			if s != ref {break}
		}
	}
}

@(test)
test_p2_sync_rollback_inside_a_forced_crouch_and_a_homing_hit_restores_exactly :: proc(t: ^testing.T) {
	for id in ([?]i32{4, 28, 29}) {
		N :: 110
		p1 := fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id))
		ref, _ := p0_duel(p1, "", N)
		for at in 0 ..< 70 {
			sc, ok := note_make(p1, "", N)
			testing.expect(t, ok)
			s: Game_State
			duel_init(&s)
			snap_s: Game_State
			snap_sc: Note_Script
			for i in 0 ..< N {
				if i == at {snap_s, snap_sc = s, sc}
				_ = note_step(&sc, &s)
			}
			s, sc = snap_s, snap_sc
			for note_step(&sc, &s) {}
			note_free(&sc)
			testing.expectf(t, s == ref, "row %d: rollback from step %d diverged", id, at)
			if s != ref {break}
		}
	}
}

// ---------------------------------------------------------------- CHAOS

@(test)
test_p2_chaos_the_leg_moves_are_reached_and_invariants_hold :: proc(t: ^testing.T) {
	seen: [ATTACK_ROWS + 1]bool
	for sd in 0 ..< chaos_seeds(2) {
		seed := u64(22000 + sd)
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
	reached := 0
	for id in P2_SINGLES {
		if seen[id] {reached += 1}
	}
	testing.expectf(t, reached >= 8, "the fuzz reached only %d of the %d leg singles", reached, len(P2_SINGLES))
}

@(test)
test_p2_chaos_mirror_symmetry_with_leg_moves :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(22500 + sd)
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
				su_fail(t, "leg-move mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}
