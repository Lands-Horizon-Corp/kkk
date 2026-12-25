package sim_tests

// CATEGORY: P3 (+ XPHASE). High-crush windows vs the squat pose (ADR 0027): every Low crushes highs for the frames its squat is
// visible (rows 23, 24, 25 whole move, string lows 33 / 34 / 35 / 47 from the frame the body is down to the frame it has risen,
// the carry-over frame of 30 / 36); the shallow down moves (d+1, d/b+2, d/f+3, d/f+4 ...) never crush, so a High still hits them.
// The window frames are the numbers measured from the render pose by tests/anim/squat_test.odin; this file proves the SIM side:
// a High whiffs inside the window and hits on the frames just outside, mids and lows hit inside, P1 and P2, rollback, determinism.
// Run only these: make test-cat CAT=p3 (names test_p3_crush_*) / CAT=xphase (names test_xphase_crush_*)

import "core:strings"
import "core:testing"

ROW_JAB :: 1 // the High that probes the window
ROW_MID_PUNCH :: 9 // d/f+1: a Mid (i15)

// Everything a crush probe needs: the attacker `a` is injected into row `id` so that its frame `n` is the contact step, the
// defender `1 - a` throws `probe` (active on that step). Returns whether the defender's move connected and the state after.
Crush_Obs :: struct {
	hit:       bool, // the defender's probe connected: the attacker is in Hit_Stun
	att_state: Fighter_State,
	att_frame: i32, // attacker's frame number (state_frame + 1) after the step
	atk:       i32, // the row the attacker runs after the step
	crushing:  bool, // in_high_crush(attacker) after the step
}

crush_probe :: proc(a: int, id: i32, n: i32, probe: i32) -> (obs: Crush_Obs, s: Game_State) {
	duel_init(&s)
	d := 1 - a
	s.fighters[a].state = .Attack
	s.fighters[a].atk = id
	s.fighters[a].has_hit = 0
	s.fighters[a].state_frame = n - 2
	inject_attack(&s.fighters[d], probe)
	step(&s, {{}, {}})
	obs.hit = s.fighters[a].state == .Hit_Stun
	obs.att_state = s.fighters[a].state
	obs.att_frame = s.fighters[a].state_frame + 1
	obs.atk = s.fighters[a].atk
	obs.crushing = in_high_crush(&s.fighters[a])
	return
}

// Is frame `n` of row `id` one of its own active frames? A probe that lands there is a trade (both are hit), not a crush test.
own_active :: proc(id: i32, n: i32) -> bool {
	return attack_active(&Fighter{state = .Attack, atk = id, state_frame = n - 1})
}

crush_rows :: proc() -> (ids: [16]i32, n: int) {
	for r in ATTACKS {
		if .High_Crush in r.flags && n < len(ids) {
			ids[n] = r.id
			n += 1
		}
	}
	return
}

// ---------------------------------------------------------------- HAPPY: the window against a High

@(test)
test_p3_crush_a_high_whiffs_inside_the_window_and_hits_just_outside_for_p1_and_p2 :: proc(t: ^testing.T) {
	ids, cnt := crush_rows()
	testing.expect_value(t, cnt, 11) // 23 24 25 30 33 34 35 36 47, the chord 53 (ADR 0028) and FC.d/f+4 (57, ADR 0034)
	for k in 0 ..< cnt {
		row := attack_row(ids[k])
		total := attack_total(row)
		for a in 0 ..< 2 {
			for n in i32(2) ..= total {
				obs, _ := crush_probe(a, row.id, n, ROW_JAB)
				inside := n >= row.crush_from && n <= row.crush_until
				if own_active(row.id, n) {continue} // a trade at the attacker's active frame: both are hit
				testing.expectf(t, obs.crushing == inside, "%s P%d frame %d: in_high_crush %v, window %d..%d", row.name, a + 1, n, obs.crushing, row.crush_from, row.crush_until)
				testing.expectf(t, obs.hit == !inside, "%s P%d frame %d: a High %s (window %d..%d)", row.name, a + 1, n, obs.hit ? "hit" : "whiffed", row.crush_from, row.crush_until)
				if inside {testing.expect(t, obs.att_state == .Attack && obs.att_frame == n, "a crushed High left the move running")}
			}
		}
	}
}

// Frame 1 of the move (the press step itself): inside the window of every row that opens it at frame 1, outside for the others.
@(test)
test_p3_crush_the_window_edge_frames_of_the_string_lows :: proc(t: ^testing.T) {
	// 3,1,4 crushes frames 6..29: frame 5 and 30 are hit, 6 and 29 whiff
	for a in 0 ..< 2 {
		for e in ([?][2]i32{{47, 5}, {47, 6}, {47, 29}, {47, 30}, {33, 5}, {33, 6}, {33, 26}, {33, 27}, {34, 5}, {34, 29}, {34, 30}}) {
			row := attack_row(e[0])
			obs, _ := crush_probe(a, e[0], e[1], ROW_JAB)
			want_whiff := e[1] >= row.crush_from && e[1] <= row.crush_until
			testing.expectf(t, obs.hit != want_whiff, "%s P%d frame %d: High %s", row.name, a + 1, e[1], obs.hit ? "hit" : "whiffed")
		}
	}
}

// ---------------------------------------------------------------- HAPPY: mids and lows still hit a crusher

@(test)
test_p3_crush_mids_and_lows_hit_a_crushing_attacker_on_every_frame_of_its_window :: proc(t: ^testing.T) {
	ids, cnt := crush_rows()
	for probe in ([?]i32{ROW_MID_PUNCH, 24}) { // d/f+1 (Mid), d+4 (Low sweep)
		for k in 0 ..< cnt {
			row := attack_row(ids[k])
			for a in 0 ..< 2 {
				for n in row.crush_from ..= row.crush_until {
					if n < 2 {continue}
					obs, _ := crush_probe(a, row.id, n, probe)
					if own_active(row.id, n) {continue} // a trade at the attacker's own active frame
					testing.expectf(t, obs.hit, "%s P%d frame %d: %s did not connect with a crushing attacker", row.name, a + 1, n, attack_row(probe).name)
				}
			}
		}
	}
}

// ---------------------------------------------------------------- SAD: the shallow moves are never crushers

SHALLOW_ROWS :: [?]i32{14, 15, 28, 29, 9, 10, 20, 18, 31, 43, 44, 45, 48, 49, 50, 51, 52} // d+1 d/b+2 d/f+3 d/f+4 d/f+1 d/f+2 d/b+3(graybox), the strings after them and the standing chords (Phase 4)

@(test)
test_p3_crush_a_high_still_hits_the_shallow_down_moves_on_every_frame :: proc(t: ^testing.T) {
	for id in SHALLOW_ROWS {
		row := attack_row(id)
		testing.expectf(t, .High_Crush not_in row.flags && row.crush_from == 0 && row.crush_until == 0, "%s carries a crush window", row.name)
		for a in 0 ..< 2 {
			for n in i32(2) ..= attack_total(row) {
				obs, _ := crush_probe(a, id, n, ROW_JAB)
				if own_active(id, n) {continue}
				testing.expectf(t, obs.hit && !obs.crushing, "%s P%d frame %d: a High %s a non-crusher", row.name, a + 1, n, obs.hit ? "hit" : "whiffed")
			}
		}
	}
}

// Rule of the data: every Low carries a window (its squat is the full crouch) and no non-Low row except the carry-over frames does.
@(test)
test_p3_crush_every_low_row_crushes_and_only_the_listed_rows_do :: proc(t: ^testing.T) {
	for r in ATTACKS {
		if !is_move_row(r.id) {continue} // the wake rows 5..8 belong to their own states
		listed := r.id == 23 || r.id == 24 || r.id == 25 || r.id == 30 || r.id == 33 || r.id == 34 || r.id == 35 || r.id == 36 || r.id == 47 || r.id == 53 || r.id == 57
		testing.expectf(t, (.High_Crush in r.flags) == listed, "%s: High_Crush %v", r.name, .High_Crush in r.flags)
		if r.level == .Low {testing.expectf(t, .High_Crush in r.flags, "%s: a Low without a window", r.name)}
	}
	// the numbers measured from the pose (squat_test.odin)
	want := [?][3]i32{{23, 1, 44}, {24, 1, 46}, {25, 1, 49}, {30, 1, 1}, {33, 6, 26}, {34, 6, 29}, {35, 1, 29}, {36, 1, 1}, {47, 6, 29}, {53, 1, 53}, {57, 1, 57}}
	for w in want {
		r := attack_row(w[0])
		testing.expectf(t, r.crush_from == w[1] && r.crush_until == w[2], "%s: window %d..%d, want %d..%d", r.name, r.crush_from, r.crush_until, w[1], w[2])
	}
}

// ---------------------------------------------------------------- XPHASE: the real string, real inputs, every contact step

// What the attacker would be after step `k` WITHOUT the probe: the row it runs and its frame number at the contact step.
crush_ghost :: proc(g: Game_State, sc: Note_Script, a: int) -> Crush_Obs {
	g, sc := g, sc
	_ = note_step(&sc, &g)
	f := &g.fighters[a]
	return {att_state = f.state, att_frame = f.state_frame + 1, atk = f.atk, crushing = in_high_crush(f)}
}

// Plays row `id`'s chain with the attacker (P1 or P2) at the wall's opposite side and throws the High probe so that it is active `k`
// steps in. `hit` = the probe connected (the attacker is in Hit_Stun). The other fields come from the same step without the probe.
// `snap_at >= 0` rolls the sim back to that step and replays (the result must be the same).
crush_chain :: proc(a: int, id: i32, k: int, snap_at := -1) -> (obs: Crush_Obs, s: Game_State) {
	script, _ := p3_script(id)
	p1, p2 := script, ""
	if a == 1 {
		swapped, _ := strings.replace_all(script, "P1", "P2", context.temp_allocator)
		p1, p2 = "", swapped
	}
	N :: 120
	sc, ok := note_make(p1, p2, N)
	if !ok {return}
	defer note_free(&sc)
	// the defender stands at the wall, so the pushback of the string cannot take it out of the probe's range
	duel_init(&s)
	if a == 0 {
		s.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
		s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
	} else {
		s.fighters[1].pos = {fixed_neg(Fixed(ARENA_RADIUS)) + GAP_STD, 0}
		s.fighters[0].pos = {fixed_neg(Fixed(ARENA_RADIUS)), 0}
	}
	update_facing(&s)
	snap_s: Game_State
	snap_sc: Note_Script
	d := 1 - a
	for i in 0 ..< k {
		if i == snap_at {snap_s, snap_sc = s, sc}
		if !note_step(&sc, &s) {break}
	}
	if k == snap_at {snap_s, snap_sc = s, sc}
	if snap_at >= 0 { // roll back and replay to the same step
		s, sc = snap_s, snap_sc
		for _ in snap_at ..< k {
			_ = note_step(&sc, &s)
		}
	}
	obs = crush_ghost(s, sc, a)
	inject_attack(&s.fighters[d], ROW_JAB)
	_ = note_step(&sc, &s)
	obs.hit = s.fighters[a].state == .Hit_Stun
	return
}

@(test)
test_xphase_crush_the_real_strings_crush_exactly_on_their_window_at_every_contact_step :: proc(t: ^testing.T) {
	for id in ([?]i32{47, 35, 34, 33, 25}) {
		for a in 0 ..< 2 {
			whiffs, hits := 0, 0
			linked := false
			for k in 2 ..< 90 {
				obs, _ := crush_chain(a, id, k)
				if obs.att_state != .Attack || obs.atk == 0 {continue} // before the press / after the move
				if obs.atk == id {linked = true}
				r := attack_row(obs.atk)
				inside := .High_Crush in r.flags && obs.att_frame >= r.crush_from && obs.att_frame <= r.crush_until
				testing.expectf(t, obs.crushing == inside, "%s P%d step %d (row %d frame %d): in_high_crush %v, data %v", attack_row(id).name, a + 1, k, obs.atk, obs.att_frame, obs.crushing, inside)
				if own_active(obs.atk, obs.att_frame) {continue} // a probe on the attacker's own active frame is a trade
				testing.expectf(t, obs.hit == !inside, "%s P%d step %d (row %d frame %d): a High %s, the window says %s", attack_row(id).name, a + 1, k, obs.atk, obs.att_frame, obs.hit ? "hit" : "whiffed", inside ? "crush" : "open")
				if inside {whiffs += 1} else {hits += 1}
			}
			testing.expectf(t, linked, "%s P%d: the chain never reached the row", attack_row(id).name, a + 1)
			testing.expectf(t, whiffs > 0, "%s P%d: no step was ever crushed", attack_row(id).name, a + 1)
			// d/b+4 keeps the squat for the whole move (ADR 0027): no open frame inside it; the High hits the moment the move is over
			testing.expectf(t, (hits > 0) == (id != 25), "%s P%d: %d steps outside the window hit", attack_row(id).name, a + 1, hits)
		}
	}
}

// Rollback inside and around the window: snapshot at every step before the contact, replay, and the whole state is bit identical.
@(test)
test_xphase_crush_rollback_inside_the_window_restores_exactly_and_p1_p2_agree :: proc(t: ^testing.T) {
	for id in ([?]i32{47, 25}) {
		row := attack_row(id)
		for a in 0 ..< 2 {
			for k in ([?]int{10, 14, 20, 28, 34, 40}) {
				ref, ref_s := crush_chain(a, id, k)
				for at in 0 ..< k {
					got, got_s := crush_chain(a, id, k, at)
					testing.expectf(t, got == ref && got_s == ref_s && state_hash(&got_s) == state_hash(&ref_s), "%s P%d contact %d: rollback from %d diverged", row.name, a + 1, k, at)
					if got_s != ref_s {break}
				}
				// the same run twice is bit identical
				again, again_s := crush_chain(a, id, k)
				testing.expect(t, again == ref && state_hash(&again_s) == state_hash(&ref_s))
				// P1 and P2 mirror: the same chain played by the other side gives the same observation
				other, _ := crush_chain(1 - a, id, k)
				testing.expectf(t, other == ref, "%s contact %d: P1 / P2 observations differ %v vs %v", row.name, k, ref, other)
			}
		}
	}
}

// ADR 0031: a move started from a held crouch has the crouch hurt cylinder for its first CROUCH_START_HURT_FRAMES frames (the ticks the
// pose needs to rise out of the squat), so a High whiffs there even for the shallow moves that never crush; afterwards the move's own
// rules (the crush window of a Low, the standing cylinder of the shallow mids) decide. Every crouch-start row, both players.
@(test)
test_p3_crush_a_held_crouch_start_covers_exactly_the_first_frames_for_the_shallow_moves :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for m in CT_CROUCH_MOVES {
			row := attack_row(m.row)
			if .High_Crush in row.flags {continue}
			for n in 1 ..< 10 {
				if own_active(m.row, i32(n) + 1) {continue}
				hit, _, _ := ct_crouch_probe(who, m.hold, m.press, n, ROW_JAB)
				testing.expectf(t, hit == (n >= CROUCH_START_HURT_FRAMES), "%s P%d frame %d: a High %s", row.name, who + 1, n, hit ? "hit" : "whiffed")
			}
		}
	}
}
