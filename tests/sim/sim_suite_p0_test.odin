package sim_tests

// CATEGORY: P0. Roadmap Phase 0, the core attack pipeline (ADR 0017): the Move_Def data layer, frame advantage from
// the data (checked against the real sim), counter-hit, one hit per move, the hit-level matrix from the data, and the
// notation-script helper (tests/sim/script_helper.odin) that later phases use to write attack tests as move scripts.
// Run only these: make test-cat CAT=p0

import "core:fmt"
import "core:testing"

// One duel on the standard gap, driven by two notation scripts for `frames` steps (P1 is left, P2 is right).
p0_duel :: proc(p1, p2: string, frames: int) -> (s: Game_State, ok: bool) {
	duel_init(&s)
	ok = run_notation(&s, p1, p2, frames)
	return
}

// Steps a duel script until `pred` is true (or `frames` are used up); returns the step index it became true at (-1 = never).
p0_until :: proc(s: ^Game_State, sc: ^Note_Script, frames: int, pred: proc(s: ^Game_State) -> bool) -> int {
	for i in 0 ..< frames {
		if !note_step(sc, s) {return -1}
		if pred(s) {return i}
	}
	return -1
}

p0_p2_hit :: proc(s: ^Game_State) -> bool {
	return s.fighters[1].state == .Hit_Stun
}

// ---------------------------------------------------------------- HAPPY: the data layer

@(test)
test_p0_happy_move_def_rows_are_pinned :: proc(t: ^testing.T) {
	// id, startup, active, recovery, blockstun, hitstun. Rows 3..8 are the pre-ADR-0017 numbers, unchanged. Rows 1 and 2 became
	// the Phase 1 jabs (ADR 0019); rows 9..19 are the Phase 1 hand moves and string links.
	want := [?][6]i32{
		{1, 10, 2, 15, 19, 26}, {2, 10, 2, 17, 20, 29}, {3, 14, 2, 21, 17, 28}, {4, 13, 2, 24, 18, 37},
		{5, 14, 3, 22, 12, 24}, {6, 16, 3, 22, 14, 24}, {7, 10, 2, 16, 10, 22}, {8, 14, 3, 11, 14, 26},
		{9, 13, 2, 16, 16, 23}, {10, 15, 2, 22, 16, 31}, {11, 14, 2, 18, 15, 25}, {12, 15, 2, 20, 12, 23},
		{13, 12, 2, 17, 11, 22}, {14, 16, 2, 18, 13, 23}, {15, 16, 2, 20, 13, 19}, {16, 4, 2, 17, 17, 26},
		{17, 5, 2, 18, 18, 27}, {18, 7, 2, 24, 15, 20}, {19, 6, 2, 20, 14, 25}, {20, 40, 4, 28, 0, 40},
		{21, 14, 2, 28, 15, 26}, {22, 16, 2, 24, 19, 31}, {23, 15, 2, 27, 16, 27}, {24, 16, 2, 28, 19, 30},
		{25, 20, 2, 27, 17, 33}, {26, 16, 2, 24, 21, 32}, {27, 17, 2, 26, 22, 34}, {28, 12, 2, 22, 17, 28},
		{29, 20, 2, 24, 27, 35}, {30, 8, 2, 24, 18, 29}, {31, 8, 2, 22, 17, 29}, {32, 8, 2, 22, 17, 33},
		// Phase 3 (ADR 0024) string links, startup counted from the link
		{33, 9, 2, 24, 15, 26}, {34, 11, 2, 25, 14, 25}, {35, 10, 2, 26, 16, 32}, {36, 8, 2, 20, 14, 25},
		{37, 7, 2, 21, 14, 26}, {38, 9, 2, 27, 17, 35}, {39, 10, 2, 15, 18, 26}, {40, 9, 2, 18, 17, 27},
		{41, 8, 2, 26, 16, 36}, {42, 9, 2, 24, 17, 30}, {43, 8, 2, 23, 17, 36}, {44, 10, 2, 22, 17, 32},
		{45, 10, 2, 23, 17, 34}, {46, 8, 2, 14, 16, 24}, {47, 10, 2, 26, 16, 32},
		// Phase 4 (ADR 0028) chords
		{48, 13, 2, 27, 16, 42}, {49, 14, 2, 24, 21, 48}, {50, 17, 2, 22, 13, 28}, {51, 23, 2, 26, 17, 35},
		{52, 16, 2, 26, 16, 32}, {53, 15, 2, 36, 20, 71},
		// Phase 6a (ADR 0034) FC / WS rows
		{54, 13, 2, 18, 15, 26}, {55, 14, 2, 22, 13, 64}, {56, 11, 2, 16, 16, 27}, {57, 21, 2, 34, 11, 39},
	}
	testing.expect_value(t, len(ATTACKS), len(want))
	rows := ATTACKS
	for r, i in rows {
		w := want[i]
		testing.expectf(t, r.id == w[0] && r.startup == w[1] && r.active == w[2] && r.recovery == w[3] && r.blockstun == w[4] && r.hitstun == w[5], "row %d changed: %v", i + 1, r)
		testing.expect_value(t, attack_row(i32(i + 1)).id, i32(i + 1))
		testing.expect_value(t, attack_total(r), w[1] + w[2] + w[3])
	}
}

@(test)
test_p0_happy_data_only_fields_are_inert_and_never_applied :: proc(t: ^testing.T) {
	// the health-free game: damage / chip / hitstop are data only and stay 0 in every row; ch_hitstun, the link window and
	// the flags are set ONLY where Phases 1 and 2 gave a row one (d/f+1, d/f+2, 4, d/b+4 have a CH hitstun; the string starters have a link; flags per row)
	for r in ATTACKS {
		testing.expectf(t, r.damage == 0 && r.chip_on_block == 0 && r.hitstop == 0, "%s: a data-only field is set", r.name)
		testing.expectf(t, (r.ch_hitstun != 0) == (r.id == 4 || r.id == 9 || r.id == 10 || r.id == 25), "%s: ch_hitstun %d", r.name, r.ch_hitstun)
		testing.expectf(t, (r.cancel_from_frame != 0) == (r.link_to != 0), "%s: link window without a link", r.name)
		want_flags: Move_Flags
		switch r.id {
		case 4:
			want_flags = {.Homing}
		case 10, 22:
			want_flags = {.Launches_On_CH}
		case 23, 24, 25:
			want_flags = {.High_Crush} // ADR 0027: every Low crushes highs for the frames its squat is visible
		case 30, 36:
			want_flags = {.String_Link, .High_Crush} // the last squat frame carried over from the crushing parent (d+3 / 1,3)
		case 33, 34:
			want_flags = {.String_Link, .High_Crush}
		case 26, 27:
			want_flags = {.Crumple_On_CH}
		case 28, 29:
			want_flags = {.Forced_Crouch}
		case 16 ..= 19, 31, 32, 37 ..= 41, 44 ..= 46:
			want_flags = {.String_Link}
		case 42, 43:
			want_flags = {.String_Link, .Launches_On_CH} // Phase 3: Jin counter-hit launchers, flag only (Phase 10)
		case 35, 47:
			want_flags = {.String_Link, .Launches_On_CH, .High_Crush}
		case 48, 49:
			want_flags = {.Launches_On_Hit} // Phase 4: Jin launchers, flag only (Phase 10)
		case 53:
			want_flags = {.Launches_On_Hit, .High_Crush} // the squat window, ADR 0028
		case 54, 56:
			want_flags = {.Unbufferable} // Phase 6a (ADR 0034): WS+1 / WS+4
		case 55:
			want_flags = {.Unbufferable, .Launches_On_Hit} // WS+2, the launcher (flag only, Phase 10)
		case 57:
			want_flags = {.Unbufferable, .High_Crush, .Launches_On_CH} // FC.d/f+4: the squat window, CH launch (flag only)
		}
		testing.expectf(t, r.flags == want_flags, "%s: flags %v", r.name, r.flags)
	}
}

@(test)
test_p0_happy_frame_advantage_from_the_data :: proc(t: ^testing.T) {
	jab := Move_Def{startup = 10, active = 3, recovery = 12, blockstun = 17, hitstun = 24}
	testing.expect_value(t, frame_advantage(jab, .Blocked), i32(1)) // (17 - 1) - (3 + 12)
	testing.expect_value(t, frame_advantage(jab, .Hit), i32(8))
	jab.ch_hitstun = 30
	testing.expect_value(t, frame_advantage(jab, .Hit), i32(8)) // not a counter-hit
	testing.expect_value(t, frame_advantage(jab, .Hit, true), i32(14))
	testing.expect_value(t, frame_advantage(jab, .Blocked, true), i32(1)) // a block never counts as CH
	testing.expect_value(t, frame_advantage(jab, .Whiff), i32(0))
	testing.expect_value(t, frame_advantage(jab, .None), i32(0))
}

// The formula is checked against the real sim: the first step the attacker is free minus the first step the defender is free.
@(test)
test_p0_sync_frame_advantage_matches_the_real_sim :: proc(t: ^testing.T) {
	for id in ([?]i32{1, 2, 3, 9, 10, 11, 12, 13, 14, 15}) {
		m := attack_row(id)
		for blocked in ([?]bool{true, false}) {
			guard := m.level == .Low ? "0 P2 d/b" : "0 P2 b"
			sc, ok := note_make(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), blocked ? guard : "", 160)
			testing.expect(t, ok)
			s: Game_State
			duel_init(&s)
			a_free, d_free := -1, -1
			saw_a, saw_d := false, false
			for i in 0 ..< 160 {
				if !note_step(&sc, &s) {break}
				a_in := s.fighters[0].state == .Attack
				d_in := s.fighters[1].state == .Hit_Stun || s.fighters[1].state == .Block_Stun
				if saw_a && !a_in && a_free < 0 {a_free = i}
				if saw_d && !d_in && d_free < 0 {d_free = i}
				saw_a ||= a_in
				saw_d ||= d_in
			}
			note_free(&sc)
			kind := blocked ? Hit_Kind.Blocked : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(s.fighters[0].out_kind) == kind, "row %d blocked=%v: out_kind %d", id, blocked, s.fighters[0].out_kind)
			testing.expectf(t, i32(d_free - a_free) == frame_advantage(m, kind), "row %d blocked=%v: sim %d, formula %d", id, blocked, d_free - a_free, frame_advantage(m, kind))
		}
	}
}

// ---------------------------------------------------------------- HAPPY: the notation helper

@(test)
test_p0_happy_script_drives_an_attack :: proc(t: ^testing.T) {
	s, ok := p0_duel("2 P1 1\n3 P1 n", "", 60)
	testing.expect(t, ok)
	testing.expect_value(t, Hit_Kind(s.fighters[0].out_kind), Hit_Kind.Hit)
	testing.expect_value(t, s.fighters[0].out_level, i32(Hit_Level.High))
	testing.expect_value(t, s.frame, u32(60))
}

@(test)
test_p0_happy_script_matches_hand_built_inputs :: proc(t: ^testing.T) {
	a, ok := p0_duel("2 P1 d/f+2\n3 P1 n\n5 P1 f", "0 P2 b", 80)
	testing.expect(t, ok)
	b: Game_State
	duel_init(&b)
	for i in 0 ..< 80 {
		p1: Input
		switch {
		case i == 2:
			p1 = {.Down, .Right, .B2}
		case i >= 5:
			p1 = {.Right}
		}
		step(&b, {p1, {.Right}})
	}
	testing.expect_value(t, state_hash(&a), state_hash(&b))
}

@(test)
test_p0_happy_script_directions_are_relative_to_the_fighter :: proc(t: ^testing.T) {
	// the same line gives P1 Right and P2 Left (forward / back), so one script serves both sides
	s: Game_State
	duel_init(&s)
	sc, ok := note_make("0 P1 f", "0 P2 f", 4)
	testing.expect(t, ok)
	defer note_free(&sc)
	for note_step(&sc, &s) {}
	testing.expect(t, s.fighters[0].pos.x > fixed_neg(GAP_STD / 2), "P1 f did not walk right")
	testing.expect(t, s.fighters[1].pos.x < GAP_STD / 2, "P2 f did not walk left")
}

// ---------------------------------------------------------------- SAD: the helper refuses bad scripts

@(test)
test_p0_sad_script_rejects_malformed_and_late_lines :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	testing.expect(t, !run_notation(&s, "0 P1 banana", "", 10), "bad notation accepted")
	testing.expect(t, !run_notation(&s, "10 P1 1", "", 10), "frame == length accepted")
	testing.expect(t, !run_notation(&s, "5 P1 1\n2 P1 n", "", 10), "frames going backwards accepted")
	testing.expect(t, !run_notation(&s, "", "0 P3 f", 10), "bad player accepted")
	testing.expect_value(t, s.frame, u32(0)) // nothing stepped on a bad script
}

@(test)
test_p0_zero_empty_script_and_zero_frames :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	before := state_hash(&s)
	testing.expect(t, run_notation(&s, "", "", 0))
	testing.expect_value(t, state_hash(&s), before)
	testing.expect(t, run_notation(&s, "", "", 5))
	testing.expect_value(t, s.frame, u32(5))
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// ---------------------------------------------------------------- HAPPY: counter-hit

// P1 jab (active at step 11) lands while P2's mid (startup 14, pressed at step 4) is still in its startup.
P0_CH_P1 :: "2 P1 1\n3 P1 n"
P0_CH_P2 :: "4 P2 2\n5 P2 n"

@(test)
test_p0_happy_counter_hit_when_hit_during_startup :: proc(t: ^testing.T) {
	s, ok := p0_duel(P0_CH_P1, P0_CH_P2, 12)
	testing.expect(t, ok)
	d := &s.fighters[1]
	testing.expect_value(t, d.state, Fighter_State.Hit_Stun)
	testing.expect(t, is_counter_hit(d), "hit during startup is not flagged CH")
	testing.expect_value(t, d.block_stance, i32(STANCE_COUNTER_HIT))
	testing.expect_value(t, d.stun_len, attack_row(1).hitstun) // the jab has no ch_hitstun: the CH changes nothing but the flag
	testing.expect_value(t, d.atk, i32(0)) // the interrupted move is gone
	testing.expect(t, !is_counter_hit(&s.fighters[0]), "the attacker is not CH")
}

@(test)
test_p0_happy_counter_hit_flag_ends_with_the_stun :: proc(t: ^testing.T) {
	s, _ := p0_duel(P0_CH_P1, P0_CH_P2, 12)
	testing.expect(t, is_counter_hit(&s.fighters[1]))
	run(&s, {}, {}, int(attack_row(1).hitstun) + 2)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[1].block_stance, i32(0))
	testing.expect(t, !is_counter_hit(&s.fighters[1]))
}

// The effect of the flag is a pure function of the data: ch_hitstun replaces hitstun when set and a CH happened.
@(test)
test_p0_happy_ch_hitstun_replaces_hitstun_only_when_set :: proc(t: ^testing.T) {
	m := Move_Def{hitstun = 20}
	testing.expect_value(t, hit_stun_length(m, false), i32(20))
	testing.expect_value(t, hit_stun_length(m, true), i32(20)) // 0 = same as hitstun
	m.ch_hitstun = 34
	testing.expect_value(t, hit_stun_length(m, false), i32(34 - 14))
	testing.expect_value(t, hit_stun_length(m, true), i32(34))
	for r in ATTACKS { // only the rows that declare a counter-hit hitstun change on a CH
		testing.expect_value(t, hit_stun_length(r, true), r.ch_hitstun > 0 ? r.ch_hitstun : r.hitstun)
		testing.expect_value(t, hit_stun_length(r, false), r.hitstun)
	}
}

// ---------------------------------------------------------------- SAD: when it is NOT a counter-hit

@(test)
test_p0_sad_no_counter_hit_on_an_idle_defender :: proc(t: ^testing.T) {
	s, _ := p0_duel("2 P1 1\n3 P1 n", "", 12)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Hit_Stun)
	testing.expect(t, !is_counter_hit(&s.fighters[1]))
	testing.expect_value(t, s.fighters[1].block_stance, i32(0))
}

@(test)
test_p0_sad_no_counter_hit_on_a_block :: proc(t: ^testing.T) {
	s, _ := p0_duel("2 P1 1\n3 P1 n", "0 P2 b", 12)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Block_Stun)
	testing.expect(t, !is_counter_hit(&s.fighters[1]))
	testing.expect_value(t, s.fighters[1].block_stance, i32(0)) // standing block
}

// Hit during the RECOVERY of the defender's own attack is a normal hit: P2 blocks into the jab-vs-low exchange, then P1
// punishes the long recovery of P2's low (which is blocked by P1's d/b first) with a Mid: d/b+4 crushes highs while its squat is
// visible (ADR 0027: the whole move), so the old jab punish now whiffs by geometry.
@(test)
test_p0_sad_no_counter_hit_during_recovery :: proc(t: ^testing.T) {
	// P2 swings the low at step 2 (active 17..19), P1 crouch-blocks it, then jabs while P2 is still recovering.
	sc, ok := note_make("0 P1 d/b\n34 P1 n\n36 P1 d/f+3\n37 P1 n", "2 P2 d/b+4\n3 P2 n", 80)
	testing.expect(t, ok)
	defer note_free(&sc)
	s: Game_State
	duel_init(&s)
	p2_state_at_hit := Fighter_State.Neutral
	p2_frame_at_hit := i32(-1)
	for note_step(&sc, &s) {
		if s.fighters[1].state == .Hit_Stun {
			break
		}
		p2_state_at_hit, p2_frame_at_hit = s.fighters[1].state, s.fighters[1].state_frame
	}
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Hit_Stun)
	testing.expect_value(t, p2_state_at_hit, Fighter_State.Attack)
	testing.expectf(t, p2_frame_at_hit + 1 > attack_row(ROW_LOW).startup, "P2 was still in startup (frame %d)", p2_frame_at_hit)
	testing.expect(t, !is_counter_hit(&s.fighters[1]), "a hit in recovery was flagged CH")
}

// A hit that lands on the first ACTIVE frame of the defender's move is a trade, not a CH.
@(test)
test_p0_sad_same_frame_trade_is_not_a_counter_hit_and_is_symmetric :: proc(t: ^testing.T) {
	// P1 d/f+1 (startup 13) pressed at step 2, P2 jab (startup 10) pressed at step 5: both become active on step 14.
	s, ok := p0_duel("2 P1 d/f+1\n3 P1 n", "5 P2 1\n6 P2 n", 16)
	testing.expect(t, ok)
	a, d := &s.fighters[0], &s.fighters[1]
	testing.expect_value(t, a.state, Fighter_State.Hit_Stun)
	testing.expect_value(t, d.state, Fighter_State.Hit_Stun)
	testing.expect(t, !is_counter_hit(a) && !is_counter_hit(d), "a trade was flagged CH")
	testing.expect_value(t, a.stun_len, attack_row(1).hitstun) // each takes the OTHER move's hitstun
	testing.expect_value(t, d.stun_len, attack_row(9).hitstun)
	testing.expect_value(t, Hit_Kind(a.out_kind), Hit_Kind.Hit)
	testing.expect_value(t, Hit_Kind(d.out_kind), Hit_Kind.Hit)
}

// Same trade with the roles swapped: the outcome mirrors (each fighter's data follows its MOVE, not its side).
@(test)
test_p0_sync_trade_mirror_swaps_cleanly :: proc(t: ^testing.T) {
	s1, _ := p0_duel("2 P1 d/f+1\n3 P1 n", "5 P2 1\n6 P2 n", 16)
	s2, _ := p0_duel("5 P1 1\n6 P1 n", "2 P2 d/f+1\n3 P2 n", 16)
	for k in 0 ..< 2 {
		x, y := &s1.fighters[k], &s2.fighters[1 - k]
		testing.expectf(t, x.state == y.state && x.state_frame == y.state_frame && x.stun_len == y.stun_len && x.block_stance == y.block_stance && x.out_kind == y.out_kind && x.out_level == y.out_level && x.has_hit == y.has_hit && x.atk == y.atk, "fighter %d does not mirror", k)
	}
}

// ---------------------------------------------------------------- HAPPY / SAD: one hit per move

// The defender is put back to Neutral on the hit volume while the move is still active: it must NOT be hit again.
@(test)
test_p0_happy_multi_frame_active_window_hits_once :: proc(t: ^testing.T) {
	for id in 1 ..= 3 {
		m := attack_row(i32(id))
		testing.expect(t, m.active >= 2, "this test needs a multi-frame active window")
		sc, ok := note_make(fmt.tprintf("2 P1 %d\n3 P1 n", id), "", 120)
		testing.expect(t, ok)
		s: Game_State
		duel_init(&s)
		replaced, still_active := false, 0
		for note_step(&sc, &s) {
			a, d := &s.fighters[0], &s.fighters[1]
			_, _, _, _, live := attack_volume(a)
			if replaced && live {
				still_active += 1
				testing.expectf(t, d.state == .Neutral, "row %d: the defender was hit again inside one active window (%v)", id, d.state)
			}
			if !replaced && a.has_hit == 1 && live && d.state == .Hit_Stun {
				enter_state(d, .Neutral)
				d.pos = vec2_add(a.pos, vec2_scale(a.face, m.reach)) // dead centre of the live volume
				replaced = true
			}
		}
		note_free(&sc)
		testing.expectf(t, replaced && still_active >= 1, "row %d: the first hit did not leave an active frame to test (replaced %v, active frames %d)", id, replaced, still_active)
		testing.expect_value(t, Hit_Kind(s.fighters[0].out_kind), Hit_Kind.Hit)
	}
}

// Blocked moves also count once: one Block_Stun entry per move, however many active frames overlap the guard.
@(test)
test_p0_happy_blocked_multi_frame_move_blocks_once :: proc(t: ^testing.T) {
	for id in 1 ..= 2 {
		sc, _ := note_make(fmt.tprintf("2 P1 %d\n3 P1 n", id), "0 P2 b", 120)
		s: Game_State
		duel_init(&s)
		entries := 0
		prev := Fighter_State.Neutral
		for note_step(&sc, &s) {
			if s.fighters[1].state == .Block_Stun && prev != .Block_Stun {entries += 1}
			prev = s.fighters[1].state
		}
		note_free(&sc)
		testing.expectf(t, entries == 1, "row %d: %d Block_Stun entries", id, entries)
	}
}

// ---------------------------------------------------------------- HAPPY: the hit-level matrix from the data

@(test)
test_p0_happy_guard_blocks_matrix_from_the_data :: proc(t: ^testing.T) {
	// (guard kind) x (level of each row, read from the table)
	for r in ATTACKS {
		stand, crouch, none := guard_blocks(.Stand, r.level), guard_blocks(.Crouch, r.level), guard_blocks(.None, r.level)
		switch r.level {
		case .High, .Mid:
			testing.expectf(t, stand && !crouch && !none, "%s", r.name)
		case .Low:
			testing.expectf(t, !stand && crouch && !none, "%s", r.name)
		case .Absolute:
			testing.expectf(t, !stand && !crouch && !none, "%s", r.name)
		}
	}
}

@(test)
test_p0_happy_level_vs_defence_matrix_in_the_real_sim :: proc(t: ^testing.T) {
	H, M, L, A := Hit_Level.High, Hit_Level.Mid, Hit_Level.Low, Hit_Level.Absolute
	Case :: struct {
		st:     Stance,
		level:  Hit_Level,
		result: Hit_Kind,
	}
	cases := [?]Case {
		// Guard (back held): blocks High / Mid, eats Low
		{.Standing_Back, H, .Blocked}, {.Standing_Back, M, .Blocked}, {.Standing_Back, L, .Hit}, {.Standing_Back, A, .Hit},
		// Crouch_Block (d/b): ducks High, eats Mid, blocks Low
		{.Crouch_Block, H, .Whiff}, {.Crouch_Block, M, .Hit}, {.Crouch_Block, L, .Blocked}, {.Crouch_Block, A, .Hit},
		// plain Crouch: ducks High, eats everything else (no guard)
		{.Crouch, H, .Whiff}, {.Crouch, M, .Hit}, {.Crouch, L, .Hit}, {.Crouch, A, .Hit},
		// idle standing: everything hits
		{.Standing, H, .Hit}, {.Standing, M, .Hit}, {.Standing, L, .Hit}, {.Standing, A, .Hit},
	}
	for c in cases {
		id := i32(0)
		for lr in LEVEL_ROWS {
			if attack_row(lr).level == c.level {id = lr}
		}
		testing.expectf(t, id != 0, "no row of level %v", c.level)
		r := duel_run(id, c.st)
		testing.expectf(t, r.kind == c.result, "%v vs %v: want %v got %v", c.level, c.st, c.result, r.kind)
	}
}

@(test)
test_p0_happy_back_turned_eats_every_blockable_level :: proc(t: ^testing.T) {
	for btn, i in ([?]Input{{.B1}, {.Down, .Left, .B1}, {.Down, .Right, .B4}}) { // High jab, Mid d/f+1 (P2 forward = Left), Low d/b+4
		for crouched in 0 ..< 2 {
			s := nb_place(180, 1.2) // P2 directly behind P1: P1 is back-turned
			p1 := crouched == 1 ? Input{.Down} : Input{}
			nb_step(&s, p1, btn)
			nb_step(&s, p1, {}, 40)
			want := (i == 0 && crouched == 1) ? Hit_Kind.Whiff : Hit_Kind.Hit
			testing.expectf(t, Hit_Kind(s.fighters[1].out_kind) == want, "row %d crouched %d: %v", i + 1, crouched, Hit_Kind(s.fighters[1].out_kind))
		}
	}
}

// ---------------------------------------------------------------- HAPPY: stun exit has no dead frame

@(test)
test_p0_happy_stun_exit_is_free_the_same_step :: proc(t: ^testing.T) {
	// P2 holds f after a hit: on the first step out of Hit_Stun it already walks (no dead Neutral step)
	sc, _ := note_make("2 P1 1\n3 P1 n", "0 P2 f", 80)
	defer note_free(&sc)
	s: Game_State
	duel_init(&s)
	seen_stun, done := false, false
	for note_step(&sc, &s) && !done {
		st := s.fighters[1].state
		if st == .Hit_Stun {seen_stun = true}
		if seen_stun && st != .Hit_Stun {
			testing.expect_value(t, st, Fighter_State.Walk_F)
			done = true
		}
	}
	testing.expect(t, done, "Hit_Stun never ended")
}

// ---------------------------------------------------------------- POISON

@(test)
test_p0_poison_counter_hit_stance_is_clamped :: proc(t: ^testing.T) {
	for v in ([?]i32{-7, 0, 1, 2, 3, 99, max(i32), min(i32)}) {
		s: Game_State
		duel_init(&s)
		enter_stun(&s.fighters[1], .Hit_Stun, 10, 0, 0)
		s.fighters[1].block_stance = v
		step(&s, {{}, {}})
		bs := s.fighters[1].block_stance
		testing.expectf(t, bs >= 0 && bs <= STANCE_HIT_MAX, "Hit_Stun block_stance %d -> %d", v, bs)
		// Block_Stun keeps its 0..1 range: a CH value there is clamped to a crouch block
		enter_stun(&s.fighters[1], .Block_Stun, 10, 0, 0)
		s.fighters[1].block_stance = v
		step(&s, {{}, {}})
		bs = s.fighters[1].block_stance
		testing.expectf(t, bs == 0 || bs == 1, "Block_Stun block_stance %d -> %d", v, bs)
	}
}

@(test)
test_p0_poison_stray_counter_hit_stance_outside_stun_is_wiped :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	s.fighters[1].block_stance = STANCE_COUNTER_HIT // Neutral with a CH mark
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[1].block_stance, i32(0))
	testing.expect(t, !is_counter_hit(&s.fighters[1]))
}

@(test)
test_p0_poison_garbage_move_def_never_crashes_the_pure_helpers :: proc(t: ^testing.T) {
	for v in ([?]i32{0, -1, 1, max(i32) / 4, min(i32) / 4}) {
		m := Move_Def{startup = v, active = v, recovery = v, blockstun = v, hitstun = v, ch_hitstun = v}
		for k in Hit_Kind {
			_ = frame_advantage(m, k)
			_ = frame_advantage(m, k, true)
		}
		_ = hit_stun_length(m, true)
		_ = hit_stun_length(m, false)
	}
}

// ---------------------------------------------------------------- ZERO

@(test)
test_p0_zero_default_move_def_is_inert :: proc(t: ^testing.T) {
	m: Move_Def
	testing.expect_value(t, hit_stun_length(m, true), i32(0))
	testing.expect_value(t, frame_advantage(m, .None), i32(0))
	testing.expect(t, m.flags == {})
}

// ---------------------------------------------------------------- SYNC

// Both fighters run the SAME notation line: every field of the two fighters agrees up to the mirror.
@(test)
test_p0_sync_mirror_hash_same_script_both_sides :: proc(t: ^testing.T) {
	for id in 1 ..= 4 {
		line := fmt.tprintf("2 %%s %d\n3 %%s n", id)
		l1, l2 := fmt.tprintf(line, "P1", "P1"), fmt.tprintf(line, "P2", "P2")
		s, ok := p0_duel(l1, l2, 90)
		testing.expect(t, ok)
		x, y := &s.fighters[0], &s.fighters[1]
		testing.expectf(t, x.state == y.state && x.state_frame == y.state_frame && x.stun_len == y.stun_len && x.block_stance == y.block_stance && x.out_kind == y.out_kind && x.has_hit == y.has_hit && x.atk == y.atk && x.push_left == y.push_left && x.kd_orient == y.kd_orient, "row %d: the two sides diverged (%v vs %v)", id, x.state, y.state)
		testing.expect_value(t, x.pos.x, fixed_neg(y.pos.x))
	}
}

// Rollback through a counter-hit: snapshot (game + script cursor) at every frame of the exchange, restore, replay: identical.
@(test)
test_p0_sync_rollback_through_a_counter_hit :: proc(t: ^testing.T) {
	N :: 60
	ref, _ := p0_duel(P0_CH_P1, P0_CH_P2, N)
	for at in ([?]int{0, 2, 4, 8, 11, 12, 20, 35}) {
		sc, ok := note_make(P0_CH_P1, P0_CH_P2, N)
		testing.expect(t, ok)
		s: Game_State
		duel_init(&s)
		snap_s: Game_State
		snap_sc: Note_Script
		for i in 0 ..< N {
			if i == at {snap_s, snap_sc = s, sc}
			_ = note_step(&sc, &s)
		}
		s, sc = snap_s, snap_sc // roll back, re-simulate the same inputs
		for note_step(&sc, &s) {}
		note_free(&sc)
		testing.expectf(t, s == ref, "rollback from frame %d diverged", at)
	}
}

// ---------------------------------------------------------------- CHAOS

@(test)
test_p0_chaos_counter_hit_state_stays_consistent :: proc(t: ^testing.T) {
	ch_seen := 0
	for seed in 1 ..= 6 {
		r := rng_seed(u64(0x5040 + seed))
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		frames := max(FUZZ_ITERS / 3, 6000)
		for i in 0 ..< frames {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, u64(seed), i, &s)
				return
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if f.block_stance != 0 && f.state != .Hit_Stun && f.state != .Block_Stun {
					su_fail(t, "CH mark outside Hit_Stun", u64(seed), i, &s)
					return
				}
				if is_counter_hit(f) && f.state_frame == 0 {ch_seen += 1}
			}
		}
	}
	testing.expect(t, ch_seen > 0, "the fuzz never produced a counter-hit, so this proves nothing")
}

// ---------------------------------------------------------------- STUN EXIT (ADR 0017: recover_free, STUN_RECOVER_FREE removed)

// Runs one attack into the victim (0 = P1, 1 = P2) who holds `held` (written for P2, mirrored for P1) from before the hit,
// and returns the state on the step the stun ends plus whether any Neutral step sat between the stun and that state.
p0_stun_exit :: proc(victim: int, atk: i32, held: Input, hold_through: bool) -> (after: Fighter_State, stun: Fighter_State, neutral_gap: bool) {
	s: Game_State
	duel_init(&s)
	inp := [2]Input{}
	inp[victim] = victim == 1 ? held : mirror(held)
	s.fighters[victim].state = (.Down in held && .Right in held) ? .Crouch_Block : .Neutral
	inject_attack(&s.fighters[1 - victim], atk)
	step(&s, inp)
	v := &s.fighters[victim]
	stun = v.state
	prev := stun
	for _ in 0 ..< 200 {
		if v.state != .Hit_Stun && v.state != .Block_Stun {break}
		if !hold_through {inp[victim] = {}}
		step(&s, inp)
	}
	after = v.state
	neutral_gap = after == .Neutral && prev != .Neutral && (.Right in held || .Down in held)
	return
}

// A held b when the stun ends is Guard at once (8 f lockout), after hitstun and after blockstun, for both players.
@(test)
test_p0_happy_held_back_after_stun_is_guard :: proc(t: ^testing.T) {
	for victim in 0 ..< 2 {
		after, stun, _ := p0_stun_exit(victim, 2, P2_BACK, true) // Mid vs standing b = blocked
		testing.expectf(t, stun == .Block_Stun, "victim %d: %v", victim, stun)
		testing.expectf(t, after == .Guard, "victim %d after blockstun: %v want Guard", victim, after)
		// hit: P2 holds b but stands in Neutral at contact? b guards, so use a High-over-nothing: crouch-hit via Low on a stander
		after2, stun2, _ := p0_stun_exit(victim, ROW_LOW, P2_BACK, true) // Low vs standing b = hit
		testing.expectf(t, stun2 == .Hit_Stun, "victim %d: %v", victim, stun2)
		testing.expectf(t, after2 == .Guard, "victim %d after hitstun: %v want Guard", victim, after2)
	}
}

// d held (crouch) after a hit, d/b after a block: the crouch states are entered on the exit step itself.
@(test)
test_p0_happy_held_down_after_stun_is_crouch_same_step :: proc(t: ^testing.T) {
	for victim in 0 ..< 2 {
		after, stun, gap := p0_stun_exit(victim, 2, Input{.Down}, true) // Mid hits a crouching d (not blocked)
		testing.expectf(t, stun == .Hit_Stun, "victim %d: %v", victim, stun)
		testing.expectf(t, after == .Crouch, "victim %d after hitstun with d: %v want Crouch", victim, after)
		testing.expect(t, !gap)
		after2, stun2, _ := p0_stun_exit(victim, ROW_LOW, P2_DB, true) // Low vs d/b = blocked
		testing.expectf(t, stun2 == .Block_Stun, "victim %d: %v", victim, stun2)
		testing.expectf(t, after2 == .Crouch_Block, "victim %d after blockstun with d/b: %v want Crouch_Block", victim, after2)
	}
}

// f held through the stun: the exit enters Neutral and the ground rules run the same step, so it walks forward at once.
@(test)
test_p0_happy_held_forward_after_stun_walks_forward :: proc(t: ^testing.T) {
	for victim in 0 ..< 2 {
		after, stun, _ := p0_stun_exit(victim, 2, P2_FWD, true)
		testing.expectf(t, stun == .Hit_Stun, "victim %d: %v", victim, stun)
		testing.expectf(t, after == .Walk_F, "victim %d after hitstun with f: %v want Walk_F", victim, after)
	}
}

// No dead frame: with a key held every step after the stun, no step in the stun's tail or after it is a lone Neutral
// (the fighter goes stun -> its held-key state with nothing in between), and with no key it ends in Neutral.
@(test)
test_p0_sad_no_dead_neutral_between_stun_and_held_state :: proc(t: ^testing.T) {
	for victim in 0 ..< 2 {
		for held in ([?]Input{P2_BACK, Input{.Down}, P2_FWD}) {
			for atk in ([?]i32{2, 3}) {
				s: Game_State
				duel_init(&s)
				inject_attack(&s.fighters[1 - victim], atk)
				inp := [2]Input{}
				inp[victim] = victim == 1 ? held : mirror(held)
				// the victim is in Neutral holding the key from the contact step, so a held b / d may block or crouch; only stuns count
				was_stun := false
				ended := false
				for _ in 0 ..< 120 {
					step(&s, inp)
					cur := s.fighters[victim].state
					if was_stun && cur != .Hit_Stun && cur != .Block_Stun {
						testing.expectf(t, cur != .Neutral, "victim %d held %v atk %d: dead Neutral step after the stun", victim, held, atk)
						ended = true
						break
					}
					was_stun = cur == .Hit_Stun || cur == .Block_Stun
				}
				testing.expectf(t, ended, "victim %d held %v atk %d: the stun never ended, nothing was proved", victim, held, atk)
			}
		}
		after, _, _ := p0_stun_exit(victim, 2, {}, false) // nothing held: Neutral
		testing.expect_value(t, after, Fighter_State.Neutral)
	}
}

// P1 and P2 are mirror images: the same held key (mirrored) gives the same exit state after the same stun.
@(test)
test_p0_sync_stun_exit_mirrors_between_players :: proc(t: ^testing.T) {
	for held in ([?]Input{P2_BACK, Input{.Down}, P2_DB, P2_FWD, P2_DF}) {
		for atk in ([?]i32{2, 3}) {
			a1, s1, _ := p0_stun_exit(1, atk, held, true)
			a0, s0, _ := p0_stun_exit(0, atk, held, true)
			testing.expectf(t, a1 == a0 && s1 == s0, "held %v atk %d: P2 %v/%v vs P1 %v/%v", held, atk, s1, a1, s0, a0)
		}
	}
}
