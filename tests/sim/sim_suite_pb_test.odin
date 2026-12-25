package sim_tests

// CATEGORY: PB. Pushback feel (ADR 0035): the slide of a hit or a block is an ease-out over about 8 frames, on a block it is shared between
// the defender and the attacker, at a wall the defender hands part of what it could not slide to the attacker. Frame data does not move.
//   happy   the slide equals the data, eases out (never faster than PUSH_MAX, no standing still before it ends), ends inside the stun
//   block   the two shares add up to the total, the attacker slides back, a hit never pushes the attacker
//   wall    corner: the defender stays in the arena, the attacker takes a part, the total gap growth stays bounded
//   mirror  P1 / P2 give mirrored results
//   frame advantage, stun length and hit / block resolution are unchanged by the slide
//   sad / poison / zero / sync / chaos: whiff, wrong state, hostile push_left, a row without pushback, rollback mid-slide, fuzz invariants
// Run only these: make test-cat CAT=pb

import "core:fmt"
import "core:testing"

PB_ROWS :: [?]i32{1, 2, 3, 4, 9, 10, 12, 16, 21, 22, 23, 24, 26, 28, 33, 36, 42, 48, 52, 56}

// The gap the two fighters start a duel with when the jab must reach.
PB_GAP :: FIXED_ONE * 11 / 10

// A duel where fighter `att` is about to land row `id` on the other one. `corner`: the defender stands against the arena wall.
pb_init :: proc(att: int, gap: Fixed, corner: bool) -> (s: Game_State) {
	init(&s)
	d := 1 - att
	// P1 faces +x, P2 faces -x: the defender is on the attacker's forward side
	sign: Fixed = att == 0 ? 1 : -1
	if corner {
		s.fighters[d].pos = {sign * Fixed(ARENA_RADIUS), 0}
	} else {
		s.fighters[d].pos = {sign * gap / 2, 0}
	}
	s.fighters[att].pos = {s.fighters[d].pos.x - sign * gap, 0}
	update_facing(&s)
	return
}

PB_Trace :: struct {
	a_x, d_x: [PB_MAX]Fixed, // signed distance moved AWAY from the other fighter (>= 0 = slid back), per step
	gap:      [PB_MAX]Fixed,
	d_state:  [PB_MAX]Fighter_State,
	kind:     Hit_Kind,
	n:        int,
}
PB_MAX :: 90

// Plays row `id` by attacker `att` (injected, so the first step is startup - 1) for `n` steps; the defender holds back (blocks) or not.
pb_play :: proc(id: i32, att: int, block: bool, gap: Fixed, corner: bool, n := 70) -> (tr: PB_Trace, s: Game_State) {
	s = pb_init(att, gap, corner)
	d := 1 - att
	a0, d0 := s.fighters[att].pos, s.fighters[d].pos
	sign: Fixed = att == 0 ? 1 : -1
	inject_attack(&s.fighters[att], id)
	back := Input{.Right} // P2 back; mirrored below for P1
	for i in 0 ..< min(n, PB_MAX) {
		in2: [2]Input
		if block {in2[d] = d == 1 ? back : mirror(back)}
		step(&s, in2)
		tr.a_x[i] = -sign * (s.fighters[att].pos.x - a0.x)
		tr.d_x[i] = sign * (s.fighters[d].pos.x - d0.x)
		tr.gap[i] = dist(&s)
		tr.d_state[i] = s.fighters[d].state
		tr.n = i + 1
	}
	tr.kind = Hit_Kind(s.fighters[att].out_kind)
	return
}

// ---------------------------------------------------------------- HAPPY: the slide on a hit

// RULE: a hit slides the defender by exactly the row's total (all of it on the defender), the attacker stays, and the slide is over before the stun is.
@(test)
test_pb_happy_a_hit_slides_the_defender_the_rows_total_and_the_attacker_not_at_all :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in PB_ROWS {
		row := attack_row(id)
		for att in 0 ..< 2 {
			tr, s := pb_play(id, att, false, PB_GAP, false)
			testing.expectf(t, tr.kind == .Hit, "row %d P%d: %v", id, att + 1, tr.kind)
			want := test_push_defender(row, .Hit)
			testing.expectf(t, tr.d_x[tr.n - 1] == want, "row %d P%d: defender slid %d, data %d", id, att + 1, tr.d_x[tr.n - 1], want)
			testing.expectf(t, tr.a_x[tr.n - 1] == 0, "row %d P%d: the attacker moved %d on a hit", id, att + 1, tr.a_x[tr.n - 1])
			testing.expectf(t, s.fighters[1 - att].push_left == 0, "row %d P%d: slide left over after %d steps", id, att + 1, tr.n)
		}
	}
}

// RULE: the slide eases out: each step moves at most PUSH_MAX, never more than the step before it (after the first), and it does not stop
// and start again (no step of 0 between two steps of more than 0).
@(test)
test_pb_happy_the_slide_is_an_ease_out_without_a_gap_in_it :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in PB_ROWS {
		tr, _ := pb_play(id, 0, false, PB_GAP, false)
		prev := Fixed(0)
		first := -1
		last := -1
		for i in 1 ..< tr.n {
			step_d := tr.d_x[i] - tr.d_x[i - 1]
			if step_d > 0 {
				if first < 0 {first = i}
				last = i
			}
		}
		testing.expectf(t, first >= 0, "row %d: nothing slid", id)
		if first < 0 {continue}
		prev = tr.d_x[first] - tr.d_x[first - 1]
		for i in first ..= last {
			s_i := tr.d_x[i] - tr.d_x[i - 1]
			testing.expectf(t, s_i > 0, "row %d: a standing-still step inside the slide (step %d)", id, i)
			testing.expectf(t, s_i <= Fixed(PUSH_MAX) && s_i <= prev, "row %d step %d: moved %d, previous %d, cap %d (not an ease-out)", id, i, s_i, prev, Fixed(PUSH_MAX))
			prev = s_i
		}
		// the slide is a slide, not a snap: no more than PUSH_MAX per step, so a 0.3 m slide lasts several frames
		testing.expectf(t, last - first + 1 >= 3 || tr.d_x[tr.n - 1] <= Fixed(PUSH_MAX) * 2, "row %d: the whole slide took %d steps", id, last - first + 1)
	}
}

// RULE: the jab (0.15 m) takes more than the old 3 frames and ends inside its hit stun; the heaviest row ends inside its stun too.
@(test)
test_pb_happy_every_slide_ends_inside_its_stun_and_the_jab_takes_more_than_3_frames :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in PB_ROWS {
		row := attack_row(id)
		for blocked in 0 ..< 2 {
			tr, _ := pb_play(id, 0, blocked == 1, PB_GAP, false)
			stun := blocked == 1 ? row.blockstun : row.hitstun
			// first and last step the defender moved while in the stun
			last := -1
			first := -1
			for i in 1 ..< tr.n {
				if tr.d_x[i] > tr.d_x[i - 1] && (tr.d_state[i] == .Hit_Stun || tr.d_state[i] == .Block_Stun) {
					if first < 0 {first = i}
					last = i
				}
			}
			if blocked == 1 && first < 0 {continue} // the blocker's own walk-back is not a slide
			testing.expectf(t, first >= 0, "row %d blocked=%d: no slide", id, blocked)
			if first < 0 {continue}
			testing.expectf(t, last - first + 1 <= int(stun), "row %d blocked=%d: slide of %d steps outlasts the %d stun", id, blocked, last - first + 1, stun)
			if id == 1 && blocked == 0 {
				testing.expectf(t, last - first + 1 >= 6, "jab slide is %d steps, the old one was 3", last - first + 1)
			}
		}
	}
}

// ---------------------------------------------------------------- BLOCK: shared between the two

// RULE: on a block the defender slides `block_split` % of the total and the attacker slides the rest, backwards; the gap grows by the total.
@(test)
test_pb_block_the_slide_is_shared_and_the_gap_grows_by_the_total :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in PB_ROWS {
		row := attack_row(id)
		if row.level == .Absolute {continue}
		for att in 0 ..< 2 {
			// stand guard blocks High and Mid; the lows need a crouch block: skip those rows here (test_pb_block_lows below)
			if row.level == .Low {continue}
			tr, _ := pb_play(id, att, true, PB_GAP, false)
			if tr.kind != .Blocked {
				testing.expectf(t, false, "row %d P%d: %v", id, att + 1, tr.kind)
				continue
			}
			// the defender's own back-walk before the block is part of d_x: measure from the block step instead
			k, e := -1, 0
			for i in 0 ..< tr.n {
				if tr.d_state[i] == .Block_Stun {
					if k < 0 {k = i}
					e = i
				}
			}
			dd := tr.d_x[e] - tr.d_x[k]
			aa := tr.a_x[tr.n - 1]
			wd := test_push_defender(row, .Blocked)
			wa := test_push_attacker(row)
			testing.expectf(t, aa == wa && wd + wa == test_push_total(row), "row %d P%d: attacker slid %d (data %d)", id, att + 1, aa, wa)
			testing.expectf(t, dd >= wd - FIXED_ONE / 50 && dd <= wd + FIXED_ONE / 50, "row %d P%d: defender slid %d (data %d, one step of the block step itself is allowed)", id, att + 1, dd, wd)
			testing.expectf(t, aa > 0, "row %d P%d: the attacker did not slide back", id, att + 1)
		}
	}
}

// RULE: a crouch block of a Low is shared the same way.
@(test)
test_pb_block_lows_on_a_crouch_block_are_shared_too :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	row := attack_row(25)
	s := pb_init(0, PB_GAP, false)
	x0 := fixed_neg(s.fighters[0].pos.x)
	inject_attack(&s.fighters[0], 25)
	for _ in 0 ..< 70 {
		step(&s, {{}, {.Down, .Right}})
	}
	testing.expect_value(t, Hit_Kind(s.fighters[0].out_kind), Hit_Kind.Blocked)
	testing.expect_value(t, fixed_neg(s.fighters[0].pos.x) - x0, test_push_attacker(row))
}

// RULE: the split is data: a row with block_split 100 gives the attacker nothing, 0 % gives the defender nothing.
@(test)
test_pb_block_the_split_is_data :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	r := attack_row(1)
	for split in ([?]u8{100, 50, 1}) {
		r.block_split = split
		wd := test_push_defender(r, .Blocked)
		wa := test_push_attacker(r)
		testing.expect_value(t, wd + wa, test_push_total(r))
		testing.expectf(t, wd == test_push_total(r) * Fixed(split) / 100, "split %d: %d", split, wd)
	}
	r.block_split = 100
	testing.expect_value(t, test_push_attacker(r), Fixed(0))
	r.push_pct = 300
	testing.expect_value(t, test_push_total(r), r.pushback * 3)
}

// ---------------------------------------------------------------- WALL / CORNER

// RULE: against the wall the defender stays inside the arena, the attacker slides back by more than its normal share (it takes part of
// what the wall stopped), the gap never closes under the pushbox and the total gap growth is bounded by the total slide.
@(test)
test_pb_wall_the_corner_defender_stays_in_and_the_attacker_takes_part_of_the_remainder :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in ([?]i32{1, 9, 22, 52}) {
		row := attack_row(id)
		for att in 0 ..< 2 {
			for blocked in 0 ..< 2 {
				if blocked == 1 && row.level == .Low {continue}
				tr, s := pb_play(id, att, blocked == 1, PB_GAP, true)
				testing.expectf(t, tr.kind == (blocked == 1 ? Hit_Kind.Blocked : Hit_Kind.Hit), "row %d: %v", id, tr.kind)
				d := &s.fighters[1 - att]
				testing.expectf(t, vec2_length(d.pos) <= ARENA_RADIUS + FIXED_ONE / 256, "row %d: the defender left the arena", id)
				total := test_push_total(row)
				gap_growth := tr.gap[tr.n - 1] - PB_GAP
				testing.expectf(t, gap_growth <= total + FIXED_ONE / 100, "row %d blocked=%d: the gap grew %d, total slide %d", id, blocked, gap_growth, total)
				testing.expectf(t, tr.gap[tr.n - 1] >= PUSHBOX_MIN_DIST - FIXED_ONE / 256, "row %d: pushboxes overlap", id)
				if blocked == 1 {
					// the attacker takes its own share AND part of the wall's remainder
					testing.expectf(t, tr.a_x[tr.n - 1] > test_push_attacker(row), "row %d: the attacker slid %d, not more than its share %d", id, tr.a_x[tr.n - 1], test_push_attacker(row))
				} else {
					testing.expectf(t, tr.a_x[tr.n - 1] > 0, "row %d: a hit into the wall did not push the attacker back", id)
				}
			}
		}
	}
}

// RULE: nothing sticks: from the corner the pair separates and nobody is left inside the pushbox, over a long block string.
@(test)
test_pb_wall_a_blocked_string_in_the_corner_never_overlaps_or_leaves_the_arena :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for att in 0 ..< 2 {
		s := pb_init(att, PB_GAP, true)
		for i in 0 ..< 200 {
			in2: [2]Input
			d := 1 - att
			in2[d] = d == 1 ? Input{.Right} : mirror(Input{.Right})
			if i % 30 == 2 {in2[att] = att == 0 ? Input{.B4, .Right} : mirror(Input{.B4, .Right})}
			step(&s, in2)
			msg := check_invariants(&s, -1)
			testing.expectf(t, msg == "", "P%d step %d: %s", att + 1, i, msg)
		}
	}
}

// ---------------------------------------------------------------- MIRROR

@(test)
test_pb_sync_p1_and_p2_give_mirrored_slides :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in PB_ROWS {
		row := attack_row(id)
		for blocked in 0 ..< 2 {
			if blocked == 1 && row.level == .Low {continue}
			for corner in 0 ..< 2 {
				a, _ := pb_play(id, 0, blocked == 1, PB_GAP, corner == 1)
				b, _ := pb_play(id, 1, blocked == 1, PB_GAP, corner == 1)
				testing.expectf(t, a.n == b.n, "row %d: traces differ in length", id)
				same := true
				for i in 0 ..< min(a.n, b.n) {
					same &&= a.a_x[i] == b.a_x[i] && a.d_x[i] == b.d_x[i] && a.gap[i] == b.gap[i] && a.d_state[i] == b.d_state[i]
				}
				testing.expectf(t, same, "row %d blocked=%d corner=%d: P1 and P2 slides differ", id, blocked, corner)
			}
		}
	}
}

// ---------------------------------------------------------------- FRAME DATA UNCHANGED

// RULE: the slide changes no number of the frame data: the stun length, the first free step of both fighters and so the advantage are the data's.
@(test)
test_pb_sync_frame_advantage_and_stun_lengths_are_the_data_with_the_slide :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in ([?]i32{1, 2, 9, 12, 22, 28}) {
		row := attack_row(id)
		for blocked in 0 ..< 2 {
			s := pb_init(0, PB_GAP, false)
			inject_attack(&s.fighters[0], id)
			a_free, d_free := -1, -1
			stun := i32(0)
			for i in 0 ..< 100 {
				step(&s, {{}, blocked == 1 ? Input{.Right} : Input{}})
				a, d := &s.fighters[0], &s.fighters[1]
				if d.state == .Hit_Stun || d.state == .Block_Stun {stun = max(stun, d.stun_len)}
				if a_free < 0 && a.state != .Attack && a.has_hit == 0 && i > 3 {a_free = i}
				if a_free < 0 && s.fighters[0].state != .Attack && i > 3 {a_free = i}
				if d_free < 0 && stun > 0 && d.state != .Hit_Stun && d.state != .Block_Stun {d_free = i}
			}
			want := blocked == 1 ? row.blockstun : row.hitstun
			testing.expectf(t, stun == want, "row %d blocked=%d: stun %d, data %d", id, blocked, stun, want)
			adv := d_free - a_free
			want_adv := int(frame_advantage(row, blocked == 1 ? Hit_Kind.Blocked : Hit_Kind.Hit))
			testing.expectf(t, adv == want_adv, "row %d blocked=%d: measured advantage %d, data %d", id, blocked, adv, want_adv)
		}
	}
}

// ---------------------------------------------------------------- SAD / POISON / ZERO

// RULE: a whiff slides nobody; an attacker that is hit in the same step as it blocks keeps the slide of its own stun.
@(test)
test_pb_sad_a_whiff_slides_nobody_and_a_trade_keeps_each_fighters_own_slide :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	s := pb_init(0, FIXED_ONE * 3, false)
	inject_attack(&s.fighters[0], 4)
	for _ in 0 ..< 60 {step(&s, {})}
	testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(FIXED_ONE * 3 / 2))
	testing.expect_value(t, s.fighters[1].pos.x, FIXED_ONE * 3 / 2)
	testing.expect_value(t, s.fighters[0].push_left, Fixed(0))
	// a trade: both jab on the same step, both are in Hit_Stun and each slid its own total
	s = pb_init(0, FIXED_ONE * 9 / 10, false)
	inject_attack(&s.fighters[0], 1)
	inject_attack(&s.fighters[1], 1)
	for _ in 0 ..< 3 {step(&s, {})}
	for i in 0 ..< 2 {testing.expect_value(t, s.fighters[i].state, Fighter_State.Hit_Stun)}
	for _ in 0 ..< 40 {step(&s, {})}
	want := test_push_defender(attack_row(1), .Hit)
	testing.expect_value(t, s.fighters[1].pos.x - FIXED_ONE * 45 / 100, want)
	testing.expect_value(t, fixed_neg(s.fighters[0].pos.x) - FIXED_ONE * 45 / 100, want)
}

// RULE: the attacker's slide ends the moment it is no longer in its move (a state change never carries a slide into a walk or a jump).
@(test)
test_pb_sad_the_attackers_slide_is_dropped_when_it_leaves_its_move :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	s := pb_init(0, PB_GAP, false)
	x_start := s.fighters[0].pos.x
	s.fighters[0].state = .Neutral
	s.fighters[0].push_left = FIXED_ONE / 2
	step(&s, {})
	testing.expect_value(t, s.fighters[0].push_left, Fixed(0))
	testing.expect_value(t, s.fighters[0].pos.x, x_start)
	s.fighters[0].state = .Walk_F
	s.fighters[0].push_left = FIXED_ONE / 2
	step(&s, {})
	testing.expect_value(t, s.fighters[0].push_left, Fixed(0))
}

@(test)
test_pb_poison_hostile_push_left_is_clamped_and_never_moves_a_fighter_out_or_in :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	vals := [?]Fixed{FIXED_MAX, FIXED_MIN, -1, FIXED_ONE * 100, FIXED_ONE + 1}
	for v in vals {
		for st in ([?]Fighter_State{.Attack, .Hit_Stun, .Block_Stun, .Neutral, .Jump}) {
			s := pb_init(0, PB_GAP, false)
			s.fighters[0].state = st
			s.fighters[0].atk = st == .Attack ? 1 : 0
			s.fighters[0].stun_len = (st == .Hit_Stun || st == .Block_Stun) ? 9 : 0
			s.fighters[0].push_left = v
			for _ in 0 ..< 40 {
				step(&s, {})
				msg := check_invariants(&s, -1)
				testing.expectf(t, msg == "", "push_left %d state %v: %s", v, st, msg)
			}
			testing.expectf(t, s.fighters[0].push_left >= 0 && s.fighters[0].push_left <= FIXED_ONE, "push_left %d state %v: %d", v, st, s.fighters[0].push_left)
		}
	}
}

@(test)
test_pb_zero_a_row_without_pushback_slides_nobody_and_the_data_is_never_negative :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	r := Move_Def{}
	testing.expect_value(t, test_push_total(r), Fixed(0))
	testing.expect_value(t, test_push_defender(r, .Blocked), Fixed(0))
	testing.expect_value(t, test_push_attacker(r), Fixed(0))
	for id in 1 ..= i32(ATTACK_ROWS) {
		row := attack_row(id)
		testing.expectf(t, row.pushback >= 0 && test_push_total(row) >= 0 && test_push_total(row) <= FIXED_ONE, "row %d", id)
		testing.expectf(t, test_push_defender(row, .Hit) == test_push_total(row), "row %d: a hit gives the defender all of it", id)
		testing.expectf(t, test_push_defender(row, .Blocked) + test_push_attacker(row) == test_push_total(row), "row %d: the shares do not add up", id)
		testing.expectf(t, test_push_defender(row, .Blocked) >= test_push_attacker(row) || row.block_split != 0, "row %d: the attacker slides more than the defender", id)
	}
}

// RULE: the total slide of a move stays within the bound the arena and the reach allow: at most 1 m, and a string link keeps its old distance.
@(test)
test_pb_zero_total_pushback_is_bounded_per_row_and_string_rows_keep_their_old_distance :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in 1 ..= i32(ATTACK_ROWS) {
		row := attack_row(id)
		if row.knockdown {continue}
		testing.expectf(t, test_push_total(row) <= FIXED_ONE * 7 / 10, "row %d: total %d", id, test_push_total(row))
		if (.String_Link in row.flags || row.link_to != 0) && row.push_pct == 0 {
			testing.expectf(t, test_push_total(row) == row.pushback, "row %d: a string row slides %d, data %d", id, test_push_total(row), row.pushback)
		}
	}
}

// ---------------------------------------------------------------- SYNC / CHAOS

// RULE: rollback in the middle of a slide: restoring a snapshot taken during the slide and replaying the same inputs is bit identical.
@(test)
test_pb_sync_rollback_in_the_middle_of_a_slide_is_bit_identical :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for corner in 0 ..< 2 {
		for blocked in 0 ..< 2 {
			ref, _ := pb_play(22, 0, blocked == 1, PB_GAP, corner == 1, 60)
			_ = ref
			for at in ([?]int{1, 2, 3, 4, 6, 9, 14}) {
				s := pb_init(0, PB_GAP, corner == 1)
				inject_attack(&s.fighters[0], 22)
				inputs: [40][2]Input
				for i in 0 ..< len(inputs) {inputs[i][1] = blocked == 1 ? Input{.Right} : Input{}}
				snap: Game_State
				for i in 0 ..< len(inputs) {
					if i == at {snap = s}
					step(&s, inputs[i])
				}
				a := s
				s = snap
				for i in at ..< len(inputs) {step(&s, inputs[i])}
				testing.expectf(t, s == a && state_hash(&s) == state_hash(&a), "corner %d blocked %d: rollback from step %d diverged", corner, blocked, at)
				// and the snapshot really was taken inside a slide for the early points
				if at <= 4 {testing.expectf(t, snap.fighters[0].push_left > 0 || snap.fighters[1].push_left > 0 || snap.fighters[1].state != .Hit_Stun, "snapshot at %d holds no slide", at)}
			}
		}
	}
}

@(test)
test_pb_sync_two_runs_of_the_same_inputs_are_identical :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for att in 0 ..< 2 {
		_, a := pb_play(22, att, true, PB_GAP, true)
		_, b := pb_play(22, att, true, PB_GAP, true)
		testing.expect(t, a == b)
	}
}

// RULE: under random play the pair never overlaps, never leaves the arena, push_left stays in range, and the slide only exists in the states
// that own one.
@(test)
test_pb_chaos_random_fights_keep_the_pushback_invariants_every_step :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	slid := 0
	for sd in 0 ..< chaos_seeds() {
		r := rng_seed(u64(35000 + sd))
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		if sd % 2 == 1 { // half of the seeds start in the corner
			s.fighters[0].pos = {Fixed(ARENA_RADIUS) - PB_GAP, 0}
			s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
			update_facing(&s)
		}
		for i in 0 ..< 1500 {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			msg := check_invariants(&s, -1)
			if msg != "" {
				testing.expectf(t, false, "seed %d step %d: %s", sd, i, msg)
				break
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				owns := f.state == .Hit_Stun || f.state == .Block_Stun || f.state == .Attack || wake_attack_id(f.state) != 0
				if f.push_left > 0 {
					slid += 1
					testing.expectf(t, owns || f.state == .Air_Hit || f.state == .Neutral, "seed %d step %d: push_left %d in %v", sd, i, f.push_left, f.state)
				}
			}
		}
	}
	testing.expectf(t, slid > 100, "the fuzz never slid anybody (%d)", slid)
}

// ---------------------------------------------------------------- numbers (printed for the ADR / sheets)

@(test)
test_pb_happy_print_the_slide_numbers_per_move_class :: proc(t: ^testing.T) {
	if !PUSHBACK_FEEL {return} // ablation build (-define:PUSHBACK_FEEL=false): the old slide, nothing of this category applies
	for id in ([?]i32{1, 2, 3, 9, 12, 22, 21, 52, 53, 16, 42}) {
		row := attack_row(id)
		fmt.printfln("[pb] row %2d %-32s base %.2f total %.3f hit def %.3f | block def %.3f atk %.3f", id, row.name, f32(row.pushback) / 65536, f32(test_push_total(row)) / 65536, f32(test_push_defender(row, .Hit)) / 65536, f32(test_push_defender(row, .Blocked)) / 65536, f32(test_push_attacker(row)) / 65536)
	}
}
