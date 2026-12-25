package sim_tests

// CATEGORY: TRANS2. Attack <-> movement integration (ADR 0022, docs/systems/transitions-attacks.md): every movement state x
// every hand-move input (the press starts the move, a press up to 4 f early is honoured and 5 f early is not, P1 = P2), every
// move row and stun x every movement key (no cancel out of a move, no dead Neutral frame at its end), the string link
// windows, and COMBINATION FUZZ: every ordered pair of the action families (movement and attacks), random triples and
// quadruples with a fixed seed, and attacker x defender interaction sequences. Each run checks the invariants every frame,
// no dead Neutral frame under a steady pad, no PHANTOM attack (a move starts only from a fresh unconsumed press of its
// button), no STUCK fighter, P1 / P2 mirror, and a rollback from the middle of the sequence. `make test-cat CAT=trans2`.

import "core:fmt"
import "core:testing"
import "../combo"

// ---------------------------------------------------------------- helpers

T2_Class :: struct {
	name: string,
	pad:  Input,
	btn:  Button,
	dir:  Cmd_Dir,
}

T2_CLASSES := [?]T2_Class {
	{"1", {.B1}, .B1, .Neutral},
	{"2", {.B2}, .B2, .Neutral},
	{"f+1", {.Right, .B1}, .B1, .F},
	{"f+2", {.Right, .B2}, .B2, .F},
	{"b+1", {.Left, .B1}, .B1, .B},
	{"b+2", {.Left, .B2}, .B2, .B},
	{"d+1", {.Down, .B1}, .B1, .D},
	{"d/f+1", {.Down, .Right, .B1}, .B1, .DF},
	{"d/f+2", {.Down, .Right, .B2}, .B2, .DF},
	{"d/b+2", {.Down, .Left, .B2}, .B2, .DB},
	{"3", {.B3}, .B3, .Neutral},
	{"4", {.B4}, .B4, .Neutral},
	{"f+3", {.Right, .B3}, .B3, .F},
	{"f+4", {.Right, .B4}, .B4, .F},
	{"b+3", {.Left, .B3}, .B3, .B},
	{"b+4", {.Left, .B4}, .B4, .B},
	{"d+3", {.Down, .B3}, .B3, .D},
	{"d+4", {.Down, .B4}, .B4, .D},
	{"d/f+3", {.Down, .Right, .B3}, .B3, .DF},
	{"d/f+4", {.Down, .Right, .B4}, .B4, .DF},
	{"d/b+4", {.Down, .Left, .B4}, .B4, .DB},
	{"d/b+3", {.Down, .Left, .B3}, .B3, .DB}, // the graybox Absolute
}

// States with no attack at all by design: airborne reaction, back-turned (Phase 6 kit), the move itself.
T2_NO_ATTACK :: bit_set[Fighter_State]{.Air_Hit, .Kd_Bounce, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch, .Attack}

// Steps of a held `d` that make a FULL crouch from a stand: the pending window of the first Down press, then the posture time (+ margin).
T2_FULL_CROUCH_STEPS :: VERT_PENDING_DOWN + FULL_CROUCH_FRAMES + 3

// The row the command table picks for class `c` pressed in the placed state `st` (ADR 0034). A Rising fighter is in the WS window. The
// end of a crouch dash leaves a full crouch (the posture counter runs through the dash): a pad with Down is FC, a plain button with no
// direction is released into Rising (WS), anything else is the plain command. `buffered` = the press was made BEFORE the fighter turned
// actionable: an Unbufferable stance row is then skipped and the plain row of the command starts. Every other placed state has no stance.
t2_want :: proc(st: Fighter_State, c: T2_Class, buffered := false) -> i32 {
	stance := Move_Stance.Any
	#partial switch st {
	case .Rising:
		stance = .Rising
	case .Crouch_Dash:
		if .Down in c.pad {
			stance = .Full_Crouch
		} else if c.dir == .Neutral {
			stance = .Rising
		}
	}
	return move_for_command(c.btn, c.dir, stance, buffered)
}

t2_pad :: proc(who: int, rel: Input) -> Input {
	return who == 0 ? rel : mirror(rel)
}

// An attack entry on step `n`: the fighter is in Attack at state_frame 0 and was not in this move before.
t2_entered :: proc(f: ^Fighter, prev_state: Fighter_State, prev_atk: i32) -> bool {
	return f.state == .Attack && f.state_frame == 0 && (prev_state != .Attack || prev_atk != f.atk)
}

// Places `st`, presses `pad` (relative) for `padn` steps from step t0 (nothing before and after), steps up to `steps`;
// returns the first attack entry step (-1 none) and its row.
t2_press :: proc(st: Fighter_State, who: int, pad: Input, t0, padn, steps: int) -> (entry: int, row: i32) {
	s := tt_place(st, who)
	f := &s.fighters[who]
	for n in 1 ..= steps {
		ps, pa := f.state, f.atk
		inp: Input
		if n >= t0 && n < t0 + padn {inp = pad}
		step(&s, tt_in(who, inp))
		if t2_entered(f, ps, pa) {return n, f.atk}
	}
	return -1, 0
}

// ---------------------------------------------------------------- attack-in

// RULE: from every state that can attack, a hand-move press starts the move with the row the command table picks (P1 and P2
// identical), the first accepting step E is found, a press 1..4 steps before E starts the move at E (the 4 f buffer, nothing is
// lost), and a press 5 steps before E does not (the buffer is exactly 4). Back-turned, Air_Hit and Kd_Bounce never attack.
@(test)
test_trans2_attack_in_every_state_every_class_buffer_exact_and_mirrored :: proc(t: ^testing.T) {
	cells := 0
	for st in Fighter_State {
		if st in T2_NO_ATTACK {continue}
		for c in T2_CLASSES {
			want := t2_want(st, c)
			e_who: [2]int
			for who in 0 ..< 2 {
				padn := st == .Crouch_Dash ? 20 : 2 // a released `d` at the end of a crouch dash leads to the Rising window (WS moves are Phase 6)
				e := -1
				for t0 in 1 ..= 100 {
					n, row := t2_press(st, who, c.pad, t0, padn, t0 + 12)
					if n == t0 {
						e = t0
						testing.expectf(t, row == want, "%v P%d %s: started row %d, the command table says %d", st, who + 1, c.name, row, want)
						break
					}
				}
				e_who[who] = e
				testing.expectf(t, e > 0, "%v P%d %s never starts a move within 100 steps", st, who + 1, c.name)
				if e < 0 {continue}
				for k in 1 ..= 5 {
					if e - k < 1 {break}
					n, _ := t2_press(st, who, c.pad, e - k, padn, e + 6)
					if k <= ATTACK_BUFFER_FRAMES {
						testing.expectf(t, n >= 0 && n <= e, "%v P%d %s: a press %d steps before step %d (first accepting) is LOST (started at %d)", st, who + 1, c.name, k, e, n)
					} else {
						testing.expectf(t, n != e, "%v P%d %s: a press %d steps early still fires (the buffer is %d)", st, who + 1, c.name, k, ATTACK_BUFFER_FRAMES)
					}
				}
				cells += 1
			}
			testing.expectf(t, e_who[0] == e_who[1], "%v %s: P1 first accepting step %d, P2 %d", st, c.name, e_who[0], e_who[1])
		}
	}
	testing.expect(t, cells >= 40 * 12 * 2, "too few cells checked")
}

// The four named gaps of the user's list: Run / Guard / Sidewalk / Crouch start attacks directly (no lockout, 0 f latency).
@(test)
test_trans2_run_guard_sidewalk_and_crouch_attack_on_the_press_step :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for st in ([?]Fighter_State{.Run, .Guard, .Sidewalk, .Crouch, .Crouch_Block, .Crouch_Walk, .Walk_F, .Walk_B, .Neutral}) {
			for c in T2_CLASSES {
				n, row := t2_press(st, who, c.pad, 1, 2, 4)
				testing.expectf(t, n == 1, "%v P%d %s starts at step %d (want 1)", st, who + 1, c.name, n)
				testing.expectf(t, row == move_for_command(c.btn, c.dir), "%v P%d %s row %d", st, who + 1, c.name, row)
			}
		}
	}
}

// RULE (roadmap input priority 5 over 7): a stance key pressed together with an attack button is part of the command and is
// not eaten by a guard / crouch cancel: b+1 out of Sidestep / Dash_F / Backdash / Run / Crouch_Dash starts the backsway row.
@(test)
test_trans2_stance_key_with_an_attack_button_is_not_eaten_by_the_cancel_table :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		for st in ([?]Fighter_State{.Sidestep, .Dash_F, .Backdash, .Run, .Crouch_Dash, .Rising}) {
			for c in T2_CLASSES {
				if c.dir == .Neutral {continue}
				padn := st == .Crouch_Dash ? 20 : 2
				e := -1
				for t0 in 7 ..= 40 { // after every cancel row is eligible
					n, _ := t2_press(st, who, c.pad, t0, padn, t0 + 8)
					if n == t0 {e = t0; break}
				}
				testing.expectf(t, e > 0, "%v P%d %s never starts", st, who + 1, c.name)
				if e < 0 {continue}
				for k in 0 ..= ATTACK_BUFFER_FRAMES {
					if e - k < 1 {continue}
					n, row := t2_press(st, who, c.pad, e - k, padn, e + 8)
					testing.expectf(t, n >= 0 && n <= e && row == t2_want(st, c, k > 0), "%v P%d %s pressed %d early: start %d row %d", st, who + 1, c.name, k, n, row)
				}
			}
		}
	}
}

// A lone stance key still cancels (the gate only yields to an attack press): b in Sidestep > Guard, d/b > Crouch_Block.
@(test)
test_trans2_a_lone_stance_key_still_cancels_without_an_attack_press :: proc(t: ^testing.T) {
	for who in 0 ..< 2 {
		s := tt_place(.Sidestep, who)
		tt_step(&s, who, {}, 8)
		tt_step(&s, who, BACK, 1)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Guard)
		s = tt_place(.Sidestep, who)
		tt_step(&s, who, {}, 8)
		tt_step(&s, who, Input{.Down, .Left}, 1)
		testing.expect_value(t, s.fighters[who].state, Fighter_State.Crouch_Block)
	}
}

// RULE: one press starts at most one move (no double fire), the attack out of a Guard consumes the press.
@(test)
test_trans2_one_press_one_move :: proc(t: ^testing.T) {
	for st in Fighter_State {
		if st in T2_NO_ATTACK {continue}
		for who in 0 ..< 2 {
			s := tt_place(st, who)
			f := &s.fighters[who]
			starts := 0
			for n in 1 ..= 160 {
				ps, pa := f.state, f.atk
				step(&s, tt_in(who, n == 1 ? Input{.B1} : Input{}))
				if t2_entered(f, ps, pa) {starts += 1}
			}
			testing.expectf(t, starts <= 1, "%v P%d: one press started %d moves", st, who + 1, starts)
		}
	}
}

// ---------------------------------------------------------------- attack-out / stun-out

// The state a held mask must give at the end of a lockout (Attack or a stun) whatever the key, no dead Neutral frame.
t2_expected_end :: proc(mask: Input, stun: bool, crouch_ok: bool) -> Fighter_State {
	switch mask {
	case Input{.Right}, Input{.Up, .Right}:
		return .Walk_F
	case Input{.Left}, Input{.Up, .Left}:
		return stun ? .Guard : .Walk_B
	case Input{.Down, .Right}:
		return .Crouch_Walk
	case Input{.Down, .Left}:
		return .Crouch_Block
	case Input{.Down}:
		return crouch_ok ? .Crouch : .Neutral
	}
	return .Neutral
}

T2_MOVE_MASKS :: [?]Input{{}, {.Right}, {.Left}, {.Up}, {.Down}, {.Up, .Right}, {.Up, .Left}, {.Down, .Right}, {.Down, .Left}}

t2_dir_keys :: proc(d: Cmd_Dir) -> Input {
	#partial switch d {
	case .F: return {.Right}
	case .B: return {.Left}
	case .D: return {.Down}
	case .DF: return {.Down, .Right}
	case .DB: return {.Down, .Left}
	}
	return {}
}

t2_pad_of :: proc(id: i32) -> Input {
	row := attack_row(id)
	return attack_press(id) + t2_dir_keys(row.dir)
}

// The pad of the follow-up press that takes branch `to` of row `parent` (its button plus the branch direction).
t2_branch_pad :: proc(parent, to: i32) -> Input {
	p := Input{attack_row(to).button}
	for k in 0 ..< MAX_BRANCHES {
		if b := row_branch(attack_row(parent), k); b.to == to {p += t2_dir_keys(b.dir)}
	}
	return p
}

// Real-sim builder: fighter `who` in Attack with row `id` at state_frame `sf`, the opponent idle 4 m away (the move whiffs).
t2_row :: proc(id: i32, who: int, sf: int) -> (s: Game_State, ok: bool) {
	row := attack_row(id)
	init(&s)
	me := &s.fighters[who]
	if .String_Link in row.flags {
		chain: [8]i32 // the link rows from `id` back to the first move
		n := 0
		cur := id
		for (cur != 0 && .String_Link in attack_row(cur).flags && n < len(chain)) {
			chain[n] = cur
			n += 1
			cur = link_parent(cur)
		}
		step(&s, tt_in(who, t2_pad_of(cur)))
		for k := n - 1; k >= 0; k -= 1 {
			target := chain[k]
			pad := t2_branch_pad(link_parent(target), target)
			for _ in 0 ..< CHORD_WINDOW_FRAMES + 1 {
				step(&s, tt_in(who, {})) // the follow-up press is more than a chord window after the previous press (else it is a chord, ADR 0028)
			}
			for _ in 0 ..< 40 {
				if me.state == .Attack && me.atk == target {break}
				step(&s, tt_in(who, pad))
				if me.state == .Attack && me.atk == target {break}
				step(&s, tt_in(who, {}))
			}
		}
	} else {
		if row.stance != .Any { // ADR 0034: the stance first: a held full crouch (WS: released with the press, FC: kept)
			for _ in 0 ..< T2_FULL_CROUCH_STEPS {
				step(&s, tt_in(who, {.Down}))
			}
		}
		step(&s, tt_in(who, t2_pad_of(id)))
	}
	for _ in 0 ..< sf {
		step(&s, tt_in(who, {}))
	}
	ok = me.state == .Attack && me.atk == id && int(me.state_frame) == sf
	return
}

// RULE: nothing cancels a move (no cancel row out of Attack: strings are the only continuation), whatever key is held in
// any phase; at its end the held keys decide the state the same step (no dead Neutral frame), P1 and P2 alike.
@(test)
test_trans2_attack_out_no_cancel_and_no_dead_frame_for_every_row_phase_and_key :: proc(t: ^testing.T) {
	rows := ATTACKS
	cells := 0
	for r in rows {
		if !is_move_row(r.id) {continue}
		total := int(attack_total(r))
		phases := [?]int{0, int(r.startup) - 1, int(r.startup + r.active) - 1, max(total - 7, 1), total - 1}
		for sf in phases {
			for m in T2_MOVE_MASKS {
				ends: [2]Fighter_State
				for who in 0 ..< 2 {
					s, ok := t2_row(r.id, who, sf)
					testing.expectf(t, ok, "row %d P%d phase %d not reachable", r.id, who + 1, sf)
					if !ok {continue}
					f := &s.fighters[who]
					end := -1
					for n in 1 ..= total + 4 {
						step(&s, tt_in(who, m))
						if f.state != .Attack {
							end = n
							break
						}
						if f.atk != r.id {
							testing.expectf(t, false, "row %d P%d phase %d mask %v: the move changed to row %d (a cancel)", r.id, who + 1, sf, m, f.atk)
							break
						}
					}
					testing.expectf(t, end == total - sf, "row %d P%d phase %d mask %v: ended at step %d, want %d", r.id, who + 1, sf, m, end, total - sf)
					ends[who] = f.state
					// the held key decides at once, except `d` held less than the 8 f crouch pending window (standing stays standing)
					crouch_ok := sf == 0 || total - sf >= VERT_PENDING_DOWN
					// an Up pressed up to MOVE_BUFFER_FRAMES before the exit step is a jump on the exit step (ADR 0031: buffered movement);
					// an Up pressed earlier in the move was out of the window and is lost
					want := t2_expected_end(m, false, crouch_ok)
					if total - sf - 1 <= MOVE_BUFFER_FRAMES && .Up in m {want = .Pre_Jump}
					if sf == 0 || m != (Input{.Down}) {
						testing.expectf(t, f.state == want, "row %d P%d phase %d mask %v: end state %v, want %v", r.id, who + 1, sf, m, f.state, want)
					}
					cells += 1
				}
				testing.expectf(t, ends[0] == ends[1], "row %d phase %d mask %v: P1 ends %v, P2 %v", r.id, sf, m, ends[0], ends[1])
			}
		}
	}
	testing.expect(t, cells > 800, "too few cells")
}

// RULE: Hit_Stun / Block_Stun end through recover_free: held keys pick the state on the exit step (b = Guard), an attack
// pressed 0..4 steps before the exit starts on the exit step, 5 steps before it is lost.
@(test)
test_trans2_stun_out_every_key_and_the_attack_buffer :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Hit_Stun, .Block_Stun}) {
		for who in 0 ..< 2 {
			for m in T2_MOVE_MASKS {
				s := tt_place(st, who)
				f := &s.fighters[who]
				end := -1
				for n in 1 ..= 20 {
					step(&s, tt_in(who, m))
					if f.state != st {end = n; break}
				}
				testing.expectf(t, end == 12, "%v P%d mask %v exits at step %d (stun_len 12)", st, who + 1, m, end)
				testing.expectf(t, f.state == t2_expected_end(m, true, true), "%v P%d mask %v exits to %v", st, who + 1, m, f.state)
			}
			for k in 0 ..= ATTACK_BUFFER_FRAMES + 1 {
				s := tt_place(st, who)
				f := &s.fighters[who]
				started := -1
				for n in 1 ..= 30 {
					ps, pa := f.state, f.atk
					inp: Input
					if n == 12 - k {inp = {.B1}}
					step(&s, tt_in(who, inp))
					if started < 0 && t2_entered(f, ps, pa) {started = n}
				}
				if k <= ATTACK_BUFFER_FRAMES {
					testing.expectf(t, started == 12, "%v P%d: jab pressed %d steps before the exit started at %d (want 12)", st, who + 1, k, started)
				} else {
					testing.expectf(t, started < 0 || started > 12, "%v P%d: jab %d steps early must be lost (started %d)", st, who + 1, k, started)
				}
			}
		}
	}
}

// ---------------------------------------------------------------- string link windows

// RULE: the follow-up press links on Tekken frames cancel_from..cancel_until (press step = frame - 1), a press up to 4 steps
// before the window is buffered to its first step, a later press inside the parent's last 4 steps starts a fresh move at its
// end, and the press in between does nothing. Only through the first move's link_to, never from a press out of Neutral.
@(test)
test_trans2_string_link_window_edges_for_every_link :: proc(t: ^testing.T) {
	rows := ATTACKS
	links := 0
	for r in rows {
		for k in 0 ..< MAX_BRANCHES {
			b := row_branch(r, k)
			if b.to == 0 {continue}
			link := attack_row(b.to)
			pad := t2_branch_pad(r.id, b.to)
			fresh := move_for_command(link.button, b.dir) // what the same press is once the move is over
			total := int(attack_total(r))
			from, until := int(b.from), int(b.until)
			for who in 0 ..< 2 {
				for tp in 1 ..= total + 4 {
					s, ok := t2_row(r.id, who, 0)
					testing.expect(t, ok)
					f := &s.fighters[who]
					entry, row := -1, i32(0)
					for n in 1 ..= total + 20 {
						ps, pa := f.state, f.atk
						inp: Input
						if n == tp || n == tp + 1 {inp = pad}
						step(&s, tt_in(who, inp))
						if entry < 0 && t2_entered(f, ps, pa) {entry, row = n, f.atk}
					}
					switch {
					case tp >= from - 1 - ATTACK_BUFFER_FRAMES && tp <= from - 2:
						testing.expectf(t, entry == from - 1 && row == b.to, "row %d -> %d P%d press %d: want a buffered link at %d, got %d row %d", r.id, b.to, who + 1, tp, from - 1, entry, row)
					case tp >= from - 1 && tp <= until - 1:
						testing.expectf(t, entry == tp && row == b.to, "row %d -> %d P%d press %d: want the link at %d, got %d row %d", r.id, b.to, who + 1, tp, tp, entry, row)
					case tp >= until && tp <= total - 1 - ATTACK_BUFFER_FRAMES:
						testing.expectf(t, entry < 0, "row %d -> %d P%d press %d (window closed, move not over): started row %d at %d", r.id, b.to, who + 1, tp, row, entry)
					case tp >= total - ATTACK_BUFFER_FRAMES && tp <= total:
						testing.expectf(t, entry == total && row != b.to && row == fresh, "row %d -> %d P%d press %d: want a fresh move at %d, got %d row %d", r.id, b.to, who + 1, tp, total, entry, row)
					case tp > total:
						testing.expectf(t, entry == tp && row != b.to, "row %d -> %d P%d press %d (free): got %d row %d", r.id, b.to, who + 1, tp, entry, row)
					}
				}
			}
			links += 1
		}
	}
	testing.expect_value(t, links, 22) // Phase 1: 4 links, Phase 2: 3, Phase 3: 15 (every link row has exactly one branch leading to it)
}

// A link row is never started by a press: the follow-up button out of Neutral is the plain neutral move.
@(test)
test_trans2_string_link_rows_are_never_started_by_a_press :: proc(t: ^testing.T) {
	for b in ATTACK_BUTTONS {
		for d in Cmd_Dir {
			row := move_for_command(b, d)
			testing.expect(t, row >= 1 && !(.String_Link in attack_row(row).flags), "a command resolved to a link row")
		}
	}
}

// ---------------------------------------------------------------- combination fuzz

T2_Run :: struct {
	st:   [dynamic]Fighter_State,
	sf:   [dynamic]i32,
	atk:  [dynamic]i32,
	px:   [dynamic]Fixed,
	pz:   [dynamic]Fixed,
	pad:  [dynamic]Input, // absolute pad of the step
}

t2_run_free :: proc(r: ^[2]T2_Run) {
	for &x in r {
		delete(x.st); delete(x.sf); delete(x.atk); delete(x.px); delete(x.pz); delete(x.pad)
	}
}

T2_Edge :: struct {
	step: int,
	btn:  Button,
}

T2_Setup :: struct {
	close: bool, // fighters 1.1 m apart (hits land) instead of 4 m
}

t2_rest :: proc(st: Fighter_State) -> bool {
	return st == .Neutral || st == .Bt_Neutral
}

// One run through the real sim with both pads (relative P1 convention, P2 mirrored), every check of the category. `pads` = the
// two relative pad streams (equal length). Returns the traces for the mirror comparison. The tail is idle.
t2_check :: proc(t: ^testing.T, name: string, rel: [2][]Input, su: T2_Setup, tail: int) -> (tr: [2]T2_Run) {
	n_active := len(rel[0])
	total := n_active + tail
	s: Game_State
	init(&s)
	if su.close {
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 55 / 100), 0}
		s.fighters[1].pos = {FIXED_ONE * 55 / 100, 0}
		update_facing(&s)
	}
	snap: Game_State
	snap_at := n_active / 2
	edges: [2][dynamic]T2_Edge
	defer for &e in edges {delete(e)}
	prev_pad: [2]Input
	failed := false
	for i in 0 ..< total {
		if i == snap_at {snap = s}
		var_pads: [2]Input
		for k in 0 ..< 2 {
			if i < n_active {var_pads[k] = t2_pad(k, rel[k][i])}
		}
		before: [2]struct {
			st:   Fighter_State,
			atk:  i32,
			mark: i32,
		}
		for k in 0 ..< 2 {
			f := &s.fighters[k]
			before[k] = {f.state, f.atk, f.cancel_mark}
		}
		step(&s, var_pads)
		if msg := check_invariants(&s, i + 1); msg != "" && !failed {
			testing.expectf(t, false, "%s: step %d invariant: %s", name, i + 1, msg)
			failed = true
		}
		for k in 0 ..< 2 {
			f := &s.fighters[k]
			append(&tr[k].st, f.state)
			append(&tr[k].sf, f.state_frame)
			append(&tr[k].atk, f.atk)
			append(&tr[k].px, f.pos.x)
			append(&tr[k].pz, f.pos.z)
			append(&tr[k].pad, var_pads[k])
			for b in ATTACK_BUTTONS {
				if (b in var_pads[k]) && !(b in prev_pad[k]) {
					append(&edges[k], T2_Edge{i + 1, b})
				}
			}
			if t2_entered(f, before[k].st, before[k].atk) {
				// PHANTOM: a move starts only from a press edge of ITS button, at most ATTACK_BUFFER_FRAMES old, not consumed before
				want := attack_button(f.atk)
				found := false
				if attack_row(f.atk).chord != .None {
					// a chord (ADR 0028): each of its buttons has a press edge inside buffer + chord window, at least one of them unconsumed
					found = true
					fresh := false
					for b in ATTACK_BUTTONS {
						if b not_in attack_press(f.atk) {continue}
						has := false
						for e in edges[k] {
							if e.btn == b && e.step >= i + 1 - ATTACK_BUFFER_FRAMES - CHORD_WINDOW_FRAMES {
								has = true
								fresh ||= e.step > int(before[k].mark)
							}
						}
						found &&= has
					}
					found &&= fresh
				}
				for e in edges[k] {
					if attack_row(f.atk).chord == .None && e.btn == want && e.step >= i + 1 - ATTACK_BUFFER_FRAMES && e.step > int(before[k].mark) {found = true}
				}
				testing.expectf(t, found, "%s: PHANTOM attack row %d on P%d at step %d (no fresh press of %v)", name, f.atk, k + 1, i + 1, want)
			}
			prev_pad[k] = var_pads[k]
		}
	}
	// no dead Neutral frame / flicker under a steady pad
	for k in 0 ..< 2 {
		x := &tr[k]
		for n in 1 ..< len(x.st) - 1 {
			// a lone `d` waits out the 8 f crouch pending window (standing stays standing, movement.md section 3): by design
			pending_d := x.st[n + 1] == .Crouch && x.pad[n] - {.B1, .B2, .B3, .B4} == {.Down}
			// a hit lands on the free step (the opponent's move, not a hand-over): stuns and the air hit are external events
			external := x.st[n + 1] == .Hit_Stun || x.st[n + 1] == .Block_Stun || x.st[n + 1] == .Air_Hit
			if x.st[n] == .Neutral && !external && x.st[n - 1] != .Neutral && x.st[n + 1] != .Neutral && x.pad[n] == x.pad[n + 1] && !pending_d {
				testing.expectf(t, false, "%s: P%d DEAD FRAME at step %d: %v > Neutral > %v under %v", name, k + 1, n + 1, x.st[n - 1], x.st[n + 1], x.pad[n])
				break
			}
		}
		// STUCK: the idle tail must end at rest
		testing.expectf(t, t2_rest(x.st[len(x.st) - 1]), "%s: P%d STUCK: %v after %d idle steps", name, k + 1, x.st[len(x.st) - 1], tail)
	}
	// rollback: restore the snapshot taken at snap_at and replay the same pads
	{
		a := s
		b := snap
		for i in snap_at ..< total {
			var_pads: [2]Input
			for k in 0 ..< 2 {
				if i < n_active {var_pads[k] = t2_pad(k, rel[k][i])}
			}
			step(&b, var_pads)
		}
		testing.expectf(t, a == b && state_hash(&a) == state_hash(&b), "%s: rollback from step %d diverged", name, snap_at)
	}
	return
}

// P1 / P2 mirror: fighter k of run X equals fighter 1-k of run Y (roles swapped): states, frames, rows, mirrored x, equal z.
t2_mirror :: proc(t: ^testing.T, name: string, x, y: ^[2]T2_Run) {
	// A Homing row tracks ONE side (track_left, ADR 0023): with a lateral offset an x-mirror is not a symmetry of the game (the
	// defender is on the other side), so the comparison ends at the first step a fighter is in a Homing attack at an offset.
	stop := len(x[0].st)
	for n in 0 ..< len(x[0].st) {
		if x[0].pz[n] == x[1].pz[n] {continue}
		for k in 0 ..< 2 {
			if x[k].st[n] == .Attack && .Homing in attack_row(x[k].atk[n]).flags {stop = min(stop, n)}
		}
	}
	for k in 0 ..< 2 {
		a, b := &x[k], &y[1 - k]
		for n in 0 ..< stop {
			if a.st[n] != b.st[n] || a.sf[n] != b.sf[n] || a.atk[n] != b.atk[n] || a.px[n] != fixed_neg(b.px[n]) || a.pz[n] != b.pz[n] {
				testing.expectf(t, false, "%s: ASYMMETRY at step %d fighter %d: %v/%d/%d vs %v/%d/%d", name, n + 1, k + 1, a.st[n], a.sf[n], a.atk[n], b.st[n], b.sf[n], b.atk[n])
				return
			}
		}
	}
}

// One chain of families played by P1 (and, in the swapped run, by P2) with P2 idle: every check + mirror.
t2_chain :: proc(t: ^testing.T, chain: []int, gaps: []int, close := false) {
	pads := combo.build(chain, gaps, 0)
	defer delete(pads)
	idle := make([]Input, len(pads))
	defer delete(idle)
	name := t2_name(chain, gaps)
	x := t2_check(t, name, {pads[:], idle}, {close}, 160)
	defer t2_run_free(&x)
	y := t2_check(t, name, {idle, pads[:]}, {close}, 160)
	defer t2_run_free(&y)
	t2_mirror(t, name, &x, &y)
}

t2_name :: proc(chain: []int, gaps: []int) -> string {
	s := ""
	for fi, k in chain {
		g := k < len(gaps) ? gaps[k] : 0
		s = fmt.tprintf("%s%s%s", s, k > 0 ? fmt.tprintf(" -%d- ", gaps[k - 1]) : "", combo.FAMILIES[fi].name)
		_ = g
	}
	return s
}

// Every ordered pair of the action families, three gaps (back to back, 2 f, 7 f), P1 and P2 alike, mirrored.
@(test)
test_trans2_combo_every_ordered_pair_of_action_families :: proc(t: ^testing.T) {
	gaps_list := [?]int{0, 2, 7}
	n := 0
	for a in 0 ..< combo.FAMILY_COUNT {
		for b in 0 ..< combo.FAMILY_COUNT {
			for g in gaps_list {
				t2_chain(t, {a, b}, {g})
				n += 1
			}
		}
	}
	fmt.printfln("[trans2] %d ordered pairs of %d families x 3 gaps = %d chains, each run for P1 and for P2 (%d runs, 6 per family pair)", combo.FAMILY_COUNT * combo.FAMILY_COUNT, combo.FAMILY_COUNT, n, n * 2)
	testing.expect_value(t, n, combo.FAMILY_COUNT * combo.FAMILY_COUNT * 3)
}

// Random triples and quadruples with fixed seeds (also at 1.1 m so some moves hit and the stun / wake chain runs).
@(test)
test_trans2_combo_random_triples_and_quadruples :: proc(t: ^testing.T) {
	rng := combo.Rng{0x2545F4914F6CDD1D}
	gaps_list := [?]int{0, 1, 3, 6}
	runs := 0
	for len_ in 3 ..= 4 {
		for _ in 0 ..< clamp(FUZZ_ITERS / 15, 1500, 20000) {
			chain: [4]int
			gaps: [4]int
			for k in 0 ..< len_ {
				chain[k] = combo.rng_below(&rng, combo.FAMILY_COUNT)
				gaps[k] = gaps_list[combo.rng_below(&rng, len(gaps_list))]
			}
			t2_chain(t, chain[:len_], gaps[:len_ - 1], combo.rng_below(&rng, 4) == 0)
			runs += 1
		}
	}
	fmt.printfln("[trans2] %d random triples / quadruples (fixed seed), each for P1 and P2", runs)
	testing.expect(t, runs >= 3000)
}

// The sequence of the user's brief, in one go: dash, d/f+1, backdash, 1,2, sidestep, b+2,1, crouch, d+1, stand, jump, land, 2.
@(test)
test_trans2_combo_the_named_long_sequence :: proc(t: ^testing.T) {
	names := [?]string{"dash_f", "d/f+1", "backdash", "1,2", "sidestep_u", "b+2,1", "crouch", "d+1", "idle", "jump", "idle", "2"}
	chain: [len(names)]int
	for nm, i in names {
		for f, fi in combo.FAMILIES {
			if f.name == nm {chain[i] = fi}
		}
	}
	for g in ([?]int{0, 1, 4, 9}) {
		gaps: [len(names)]int
		for i in 0 ..< len(names) {gaps[i] = g}
		t2_chain(t, chain[:], gaps[:])
		t2_chain(t, chain[:], gaps[:], true)
	}
}

// Attacker family x defender family (block, duck, sidestep, backdash, jump, trade) at 1.1 m, the defender starts 0 / 6 / 13 f
// in: invariants, no phantom, no dead frame, no stuck fighter after the idle tail (the knockdown chain runs out), mirror, rollback.
@(test)
test_trans2_interaction_attacker_x_defender :: proc(t: ^testing.T) {
	offsets := [?]int{0, 6, 13}
	runs := 0
	for a in 0 ..< combo.FAMILY_COUNT {
		if !combo.FAMILIES[a].atk {continue}
		for d in combo.DEFENCES {
			for off in offsets {
				pa := combo.build({a}, {}, 0)
				pd_raw := combo.build({d}, {}, 0)
				n := max(len(pa), len(pd_raw) + off)
				att := make([]Input, n)
				def := make([]Input, n)
				copy(att, pa[:])
				copy(def[off:], pd_raw[:])
				name := fmt.tprintf("%s vs %s +%d", combo.FAMILIES[a].name, combo.FAMILIES[d].name, off)
				x := t2_check(t, name, {att, def}, {true}, 900)
				y := t2_check(t, name, {def, att}, {true}, 900)
				t2_mirror(t, name, &x, &y)
				t2_run_free(&x)
				t2_run_free(&y)
				delete(pa); delete(pd_raw); delete(att); delete(def)
				runs += 1
			}
		}
	}
	fmt.printfln("[trans2] %d attacker x defender sequences (%d attacker families x %d defences x 3 offsets), each with the roles swapped", runs, runs / (len(combo.DEFENCES) * 3), len(combo.DEFENCES))
	testing.expect(t, runs >= 28 * 11 * 3 - 20)
}

// A sanity check that the interaction sequences actually reach hits, blocks and knockdowns (otherwise they prove little).
@(test)
test_trans2_interaction_sequences_reach_hit_block_and_knockdown :: proc(t: ^testing.T) {
	hit, block, kd := 0, 0, 0
	for a in 0 ..< combo.FAMILY_COUNT {
		if !combo.FAMILIES[a].atk {continue}
		for d in ([?]int{0, 2, 9}) {
			pa := combo.build({a}, {}, 0)
			pd := combo.build({d}, {}, 0)
			defer {delete(pa); delete(pd)}
			n := max(len(pa), len(pd))
			att := make([]Input, n)
			def := make([]Input, n)
			defer {delete(att); delete(def)}
			copy(att, pa[:])
			copy(def, pd[:])
			s: Game_State
			init(&s)
			s.fighters[0].pos = {fixed_neg(FIXED_ONE * 55 / 100), 0}
			s.fighters[1].pos = {FIXED_ONE * 55 / 100, 0}
			update_facing(&s)
			for i in 0 ..< n + 60 {
				step(&s, {i < n ? att[i] : Input{}, i < n ? mirror(def[i]) : Input{}})
				#partial switch s.fighters[1].state {
				case .Hit_Stun: hit += 1
				case .Block_Stun: block += 1
				case .Air_Hit: kd += 1
				}
			}
		}
	}
	testing.expect(t, hit > 0 && block > 0 && kd > 0, "the interaction set never produced a hit, a block and a knockdown")
}

// ---------------------------------------------------------------- chaos fuzz with attacks

// Random pads (movement keys and all four buttons, holds of 1-6 f) for both fighters at 1.1 m and 4 m: invariants, no phantom,
// no stuck fighter at the end (idle tail), rollback from the middle.
@(test)
test_trans2_chaos_random_movement_and_attack_pads :: proc(t: ^testing.T) {
	rng := combo.Rng{0x9E3779B97F4A7C15}
	runs := clamp(FUZZ_ITERS / 300, 60, 1000)
	for run in 0 ..< runs {
		n := 240
		rel: [2][]Input
		for k in 0 ..< 2 {
			rel[k] = make([]Input, n)
			cur: Input
			left := 0
			for i in 0 ..< n {
				if left <= 0 {
					bits := u16(combo.rng_next(&rng) & 0x3F) // 4 dirs + B1 B2, B3 / B4 rarely
					cur = transmute(Input)bits
					if combo.rng_below(&rng, 6) == 0 {cur += {.B3}}
					if combo.rng_below(&rng, 9) == 0 {cur += {.B4}}
					cur = canonical_input(cur)
					left = 1 + combo.rng_below(&rng, 6)
				}
				rel[k][i] = cur
				left -= 1
			}
		}
		name := fmt.tprintf("chaos %d", run)
		x := t2_check(t, name, rel, {run % 2 == 0}, 900)
		y := t2_check(t, name, {rel[1], rel[0]}, {run % 2 == 0}, 900)
		t2_mirror(t, name, &x, &y)
		t2_run_free(&x)
		t2_run_free(&y)
		delete(rel[0])
		delete(rel[1])
	}
}
