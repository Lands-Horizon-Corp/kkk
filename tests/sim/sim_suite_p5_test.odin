package sim_tests

// CATEGORY: P5. Roadmap Phase 5, the core attack verification gate (ADR 0033). No new moves and no sim change: this file proves, for
// EVERY attack row (1..53), the things the earlier phases proved for samples. Controls first: every check that touches a press also
// states its press-to-action latency and what a lost press costs.
//   (a) press -> first active frame == data startup (+ the documented chord gap), from a free state and out of a buffered stun exit
//   (b) multi-frame active dedup for every row, one hit per move instance
//   (c) P1 / P2 mirror for every row, and the documented one-sided Homing tracking
//   (d) counter-hit advantage for every row, hit-level matrix extension (crouch walk, forced crouch), the punish floor played by the sim
//   (e) rollback at every window boundary (stun, string link, chord, buffered movement) and same-frame trades with boundary offsets
//   (f) hitstop is NOT built: documented absent, rollback-inside-hitstop is a pending placeholder that turns red when it is built
//   (g) the allow-list discipline of the Jin deviations, the framedata page and the input-latency page pinned to the sim
// Run only these: make test-cat CAT=p5

import "core:encoding/json"
import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:testing"

FRAMEDATA_DOC :: #load("../../docs/systems/framedata.md", string)
INPUT_LATENCY_DOC :: #load("../../docs/systems/input-latency.md", string)
DEVIATIONS_JSON :: #load("../../assets/moves/reference/deviations.json", string)

// Every row a press can start or a string can reach (rows 1..4, 9..53; the wake rows 5..8 belong to the knockdown chain). The stance rows
// of Phase 6a (54.. : WS / FC, ADR 0034) need a stance before the press and are verified by category p6a with the same checks.
p5_rows :: proc() -> (ids: [dynamic]i32) {
	ids = make([dynamic]i32, context.temp_allocator)
	for id in 1 ..= i32(ATTACK_ROWS) {
		if is_move_row(id) && attack_row(id).stance == .Any {append(&ids, id)}
	}
	return
}

// Index of the first step whose P1 (or P2 when `who` = 1) attack is active, -1 = never.
p5_first_active :: proc(tr: ^P3_Trace, who: int) -> int {
	for i in 0 ..< tr.n {
		if tr.s[i].active[who] {return i}
	}
	return -1
}

// A string link whose hit is ducked by the forced crouch of an earlier hit of its string (d/f+3,3: Mid then High): it whiffs a standing
// defender by design (framedata.md `n/a (ducked)`), so a "must connect" check skips it.
p5_ducked :: proc(id: i32) -> bool {
	chain, n := p3_chain(id)
	for k in 0 ..< n - 1 {
		if .Forced_Crouch in attack_row(chain[k]).flags && attack_row(id).level == .High {return true}
	}
	return false
}

// ---------------------------------------------------------------- (a) press -> first active frame

// RULE: from a free state the press step is frame 1, so the first active step is press + startup - 1, for EVERY row (a string link counts
// from its own press: the press that opens its window), P1 and P2 alike. Latency of the press itself: 0 steps (the move starts on the
// press step). A chord pressed on one step has the same startup from that step.
@(test)
test_p5_input_press_to_first_active_frame_equals_data_startup_for_every_row_both_sides :: proc(t: ^testing.T) {
	rows := p5_rows()
	checked := 0
	for id in rows {
		row := attack_row(id)
		_, n := p3_chain(id)
		s1, press := p3_script(id)
		s2, _ := strings.replace_all(s1, "P1", "P2", context.temp_allocator)
		a, ok1 := p3_run(s1, "", int(press[n - 1]) + int(row.startup) + 10)
		b, ok2 := p3_run("", s2, int(press[n - 1]) + int(row.startup) + 10, swap = true)
		testing.expect(t, ok1 && ok2)
		want := int(press[n - 1]) + int(row.startup) - 1
		// the last row of the string: the first active step belonging to it (the starters of a string are active earlier)
		got1, got2 := -1, -1
		for i in 0 ..< a.n {
			if a.s[i].active[0] && a.s[i].atk[0] == id {got1 = i;break}
		}
		for i in 0 ..< b.n {
			if b.s[i].active[1] && b.s[i].atk[1] == id {got2 = i;break}
		}
		testing.expectf(t, got1 == want, "row %d %s: P1 first active step %d, want press %d + startup %d - 1 = %d", id, row.name, got1, press[n - 1], row.startup, want)
		testing.expectf(t, got2 == want, "row %d %s: P2 first active step %d, want %d", id, row.name, got2, want)
		// the move entry itself is on the press step: zero steps of press latency
		entry := -1
		for i in 0 ..< a.n {
			if a.s[i].st[0] == .Attack && a.s[i].sf[0] == 0 && a.s[i].atk[0] == id {entry = i;break}
		}
		testing.expectf(t, entry == int(press[n - 1]), "row %d: entered the move at step %d, the press was step %d (latency %d)", id, entry, press[n - 1], entry - int(press[n - 1]))
		checked += 2
	}
	fmt.printfln("[p5] (a) %d press -> first-active checks (every move row x P1 / P2)", checked)
	testing.expect(t, checked >= 2 * 49)
}

// RULE (documented chord gap, ADR 0028): the single starts on the first press frame, the chord replaces it on the second press frame
// (gap 0, 1 or 2 frames) and its startup counts from the CHORD frame: press -> first active = startup + gap, for every chord row in
// both press orders. A gap of 3 or more is NOT a chord (the input-spacing rule): two presses that must stay separate need >= 3 frames.
@(test)
test_p5_input_chord_gap_adds_exactly_the_gap_and_three_frames_apart_is_no_chord_for_every_chord_row :: proc(t: ^testing.T) {
	cases := 0
	for id in i32(48) ..= i32(53) {
		row := attack_row(id)
		pre := ""
		#partial switch row.dir {
		case .F: pre = "f+"
		case .B: pre = "b+"
		case .D: pre = "d+"
		case .DF: pre = "d/f+"
		case .DB: pre = "d/b+"
		}
		a, b := row.chord == .Hands ? "1" : "3", row.chord == .Hands ? "2" : "4"
		for order in 0 ..< 2 {
			x, y := order == 0 ? a : b, order == 0 ? b : a
			for gap in 0 ..= CHORD_WINDOW_FRAMES + 3 {
				script: string
				if gap == 0 {
					script = fmt.tprintf("2 P1 %s%s+%s\n3 P1 n", pre, a, b)
				} else {
					script = fmt.tprintf("2 P1 %s%s\n3 P1 n\n%d P1 %s%s\n%d P1 n", pre, x, 2 + gap, pre, y, 3 + gap)
				}
				tr, ok := p3_run(script, "", 90, far = true)
				testing.expect(t, ok)
				entered_chord := -1
				for i in 0 ..< tr.n {
					if tr.s[i].st[0] == .Attack && tr.s[i].sf[0] == 0 && tr.s[i].atk[0] == id {entered_chord = i;break}
				}
				if gap <= CHORD_WINDOW_FRAMES {
					testing.expectf(t, entered_chord == 2 + gap, "chord row %d, %s then %s, gap %d: chord entered at step %d, want %d", id, x, y, gap, entered_chord, 2 + gap)
					active := p5_first_active(&tr, 0)
					testing.expectf(t, active == 2 + int(row.startup) - 1 + gap, "chord row %d gap %d: press -> first active %d steps, want startup %d + gap %d", id, gap, active - 2 + 1, row.startup, gap)
				} else {
					testing.expectf(t, entered_chord < 0, "chord row %d: presses %d apart still formed the chord (spacing rule: >= 3 frames is two presses)", id, gap)
				}
				cases += 1
			}
		}
	}
	fmt.printfln("[p5] (a) %d chord spacing cases (6 chord rows x 2 orders x gaps 0..%d)", cases, CHORD_WINDOW_FRAMES + 3)
}

// Fighter `st` placed as the trans tests place it, a tap of `pad` at step t0: the step the move entered and the first active step.
p5_entry_active :: proc(st: Fighter_State, id: i32, t0: int) -> (entry, active: int) {
	s := tt_place(st, 0)
	f := &s.fighters[0]
	entry, active = -1, -1
	pad := t2_pad_of(id)
	for n in 1 ..= t0 + 80 {
		inp: Input
		if n >= t0 && n < t0 + 2 {inp = pad}
		step(&s, tt_in(0, inp))
		if entry < 0 && f.state == .Attack && f.state_frame == 0 && f.atk == id {entry = n}
		if entry >= 0 && active < 0 && attack_active(f) {active = n}
	}
	return
}

// RULE (lost-press cost): a press made up to ATTACK_BUFFER_FRAMES (4) steps before a hit / block stun ends starts the move on the very step
// the stun ends (no extra step), so its first active frame is E + startup - 1 whatever the press time inside the buffer; a press 5 steps
// before is LOST (nothing starts, by design: the buffer is 4). Every command row.
@(test)
test_p5_input_buffered_press_out_of_stun_starts_on_the_free_step_and_a_press_five_early_is_lost_for_every_command_row :: proc(t: ^testing.T) {
	cases := 0
	for id in p5_rows() {
		if .String_Link in attack_row(id).flags {continue}
		row := attack_row(id)
		for st in ([?]Fighter_State{.Hit_Stun, .Block_Stun}) {
			e0, _ := p5_entry_active(st, id, 40) // far too late for the 12 step stun: the free step is the press step
			testing.expectf(t, e0 == 40, "row %d out of %v: a late press entered at %d", id, st, e0)
			// the first free step of the 12 step stun
			free := -1
			{
				s := tt_place(st, 0)
				for n in 1 ..= 30 {
					step(&s, tt_in(0, {}))
					if s.fighters[0].state != st {free = n;break}
				}
			}
			testing.expect(t, free > 5)
			for k in 0 ..= ATTACK_BUFFER_FRAMES {
				entry, active := p5_entry_active(st, id, free - k)
				testing.expectf(t, entry == free, "row %d out of %v: a press %d steps early entered at %d, want the free step %d", id, st, k, entry, free)
				testing.expectf(t, active == free + int(row.startup) - 1, "row %d out of %v, press %d early: first active %d, want %d", id, st, k, active, free + int(row.startup) - 1)
				cases += 1
			}
			lost, _ := p5_entry_active(st, id, free - ATTACK_BUFFER_FRAMES - 1)
			testing.expectf(t, lost > free || lost < 0, "row %d out of %v: a press %d steps early still started the move at %d", id, st, ATTACK_BUFFER_FRAMES + 1, lost)
			if lost > free {
				testing.expectf(t, false, "row %d out of %v: a press 5 early fired LATE at %d", id, st, lost)
			}
		}
	}
	fmt.printfln("[p5] (a) %d buffered-press cases (command rows x Hit_Stun / Block_Stun x press 0..4 early), a 5-early press is lost", cases)
}

// ---------------------------------------------------------------- (b) multi-frame active dedup, every row

// RULE (ADR 0017 / p0): a move is ONE hit per instance whatever its active length. The defender stays hittable on every active frame
// (idle or in the stun the first hit gave it), so a missing dedup would re-enter its stun on the second active frame. For every row:
// the defender's stun / knockdown is entered exactly once per row of the string, and has_hit never rises twice for one row.
@(test)
test_p5_happy_every_row_hits_exactly_once_over_its_whole_active_window :: proc(t: ^testing.T) {
	rows := p5_rows()
	multi := 0
	for id in rows {
		row := attack_row(id)
		if row.level == .Absolute {continue}
		_, n := p3_chain(id)
		script, press := p3_script(id)
		for def in ([?]string{DEF_NONE, DEF_STAND, DEF_CROUCH}) {
			tr, ok := p3_run(script, def, int(press[n - 1]) + int(row.startup) + 40)
			testing.expect(t, ok)
			events, ne := p3_events(&tr)
			_ = events
			entries := 0
			for i in 1 ..< tr.n {
				cur, prev := tr.s[i].st[1], tr.s[i - 1].st[1]
				in_stun := cur == .Hit_Stun || cur == .Block_Stun || cur == .Air_Hit
				if in_stun && (prev != cur || tr.s[i].sf[1] == 0) {entries += 1}
			}
			testing.expectf(t, entries <= ne, "row %d vs %q: the defender entered a stun %d times for %d hit events (a multi-frame window hit twice)", id, def, entries, ne)
			// every hit event is one row of the chain at most once
			seen: [ATTACK_ROWS + 1]int
			for k in 0 ..< ne {seen[events[k][0]] += 1}
			for r in 1 ..= ATTACK_ROWS {
				testing.expectf(t, seen[r] <= 1, "row %d vs %q: row %d hit %d times", id, def, r, seen[r])
			}
			// the last row connects unless it is ducked / blocked into nothing: with the stand idle defender it MUST connect once
			if def == DEF_NONE && !p5_ducked(id) {
				testing.expectf(t, ne >= 1 && seen[id] == 1, "row %d vs idle: %d hit events, row hit %d times", id, ne, seen[id])
			}
		}
		if row.active > 1 {multi += 1}
	}
	fmt.printfln("[p5] (b) %d multi-frame rows x 3 defences: one hit per row instance", multi)
	testing.expect(t, multi >= 48)
}

// ---------------------------------------------------------------- (c) mirror

// RULE: P1 and P2 are mirrors for EVERY row (every per-step field of both fighters), against an idle, a standing-block and a crouch-block
// defender. Homing (row 4) is one-sided only with a LATERAL offset (button 4 tracks the attacker's left, Phase 8 makes it symmetric):
// on the shared axis it mirrors like every other row, and the one-sided case is documented below.
@(test)
test_p5_sync_p1_p2_mirror_for_every_row_on_the_shared_axis :: proc(t: ^testing.T) {
	rows := p5_rows()
	cells := 0
	for id in rows {
		_, n := p3_chain(id)
		s1, press := p3_script(id)
		s2, _ := strings.replace_all(s1, "P1", "P2", context.temp_allocator)
		for def in ([?]string{DEF_NONE, DEF_STAND, DEF_CROUCH}) {
			d2, _ := strings.replace_all(def, "P2", "P1", context.temp_allocator)
			frames := int(press[n - 1]) + 100
			a, ok1 := p3_run(s1, def, frames)
			b, ok2 := p3_run(d2, s2, frames, swap = true)
			testing.expect(t, ok1 && ok2)
			testing.expect_value(t, a.n, b.n)
			for i in 0 ..< min(a.n, b.n) {
				same := true
				for k in 0 ..< 2 {
					j := 1 - k
					same &&= a.s[i].st[k] == b.s[i].st[j] && a.s[i].atk[k] == b.s[i].atk[j] && a.s[i].sf[k] == b.s[i].sf[j] && a.s[i].stun[k] == b.s[i].stun[j] && a.s[i].has_hit[k] == b.s[i].has_hit[j] && a.s[i].kind[k] == b.s[i].kind[j] && a.s[i].active[k] == b.s[i].active[j]
				}
				if !same {
					testing.expectf(t, false, "row %d vs %q: the two sides differ at step %d", id, def, i)
					break
				}
			}
			cells += 1
		}
	}
	fmt.printfln("[p5] (c) %d row x defence mirror traces equal step for step", cells)
}

// DOCUMENTED EXCEPTION: Homing (button 4, row 4) re-aims at a defender on the attacker's LEFT only (track_left 15, track_right 0, ADR 0023).
// With the defender stepping off the axis the two sides are NOT mirrors. This test pins the asymmetry so Phase 8 (symmetric homing) turns
// it red on purpose: then delete it and remove the Homing exclusion from the xphase / ctrl mirror comparisons.
@(test)
test_p5_documented_homing_tracking_is_one_sided_until_phase_8 :: proc(t: ^testing.T) {
	row := attack_row(4)
	testing.expect_value(t, row.track_left, i32(15))
	testing.expect_value(t, row.track_right, i32(0))
	// every other row has no tracking data at all
	for id in p5_rows() {
		r := attack_row(id)
		if id == 4 {continue}
		testing.expectf(t, .Homing not_in r.flags && r.track_left == 0 && r.track_right == 0, "row %d declares tracking: update the one-sided Homing note (ADR 0033) and the mirror exclusion", id)
	}
	// behaviour (p2_lateral places the defender 0.9 m off the axis after the facing is locked): the left side is tracked, the right is not
	off := Fixed(FIXED_ONE * 9 / 10)
	_, left := p2_lateral(4, off, false)
	_, right := p2_lateral(4, fixed_neg(off), false)
	fmt.printfln("[p5] (c) Homing row 4 at 0.9 m lateral: left hit %v, right hit %v (documented one-sided tracking, Phase 8)", left, right)
	testing.expectf(t, left && !right, "Homing is no longer one-sided (left %v, right %v): remove this documented exception and the mirror exclusions (Phase 8)", left, right)
}

// ---------------------------------------------------------------- (d) counter-hit advantage, matrix extension, punish floor

// RULE: counter-hit advantage of every row. A row with ch_hitstun > 0 gives frame_advantage(.Hit, counter) from that number, every other
// row gives its hit advantage; the real sim measures it when the defender starts its own slow move (the hit lands in ITS startup).
@(test)
test_p5_happy_counter_hit_advantage_of_every_row_is_the_data_and_the_real_sim :: proc(t: ^testing.T) {
	measured := 0
	for id in p5_rows() {
		row := attack_row(id)
		if row.level == .Absolute || p5_ducked(id) {continue}
		want := int(frame_advantage(row, .Hit, true))
		if row.ch_hitstun == 0 {
			testing.expectf(t, want == int(frame_advantage(row, .Hit)), "row %d: no ch_hitstun but CH advantage differs from the hit advantage", id)
		} else {
			testing.expectf(t, row.ch_hitstun > row.hitstun, "row %d: ch_hitstun %d is not larger than hitstun %d", id, row.ch_hitstun, row.hitstun)
		}
		// sim: P2 starts the 40 f graybox Absolute (d/b+3) at step 2 so the first hit of P1's move lands in its startup
		script, press := p3_script(id)
		_, n := p3_chain(id)
		tr, ok := p3_run(script, "2 P2 d/b+3\n3 P2 n", int(press[n - 1]) + 100)
		testing.expect(t, ok)
		// the CH mark is on the FIRST hit of the string; the advantage is read from the first row's own hit when the row is a single
		a_free, d_free := -1, -1
		for i in 0 ..< tr.n {
			if tr.s[i].st[0] == .Attack {a_free = i + 1}
			if tr.s[i].st[1] == .Hit_Stun {d_free = i + 1}
		}
		if n == 1 {
			testing.expectf(t, d_free - a_free == want, "row %d: counter-hit advantage measured %+d, data %+d", id, d_free - a_free, want)
			measured += 1
		} else {
			// a string: the CH belongs to the starter (a later hit lands on a defender already in Hit_Stun), so the end of the string equals the plain hit advantage
			testing.expectf(t, d_free - a_free == int(frame_advantage(row, .Hit)), "row %d (string): advantage after the string measured %+d, data %+d", id, d_free - a_free, frame_advantage(row, .Hit))
			measured += 1
		}
	}
	fmt.printfln("[p5] (d) %d rows: counter-hit advantage measured in the real sim", measured)
	testing.expect(t, measured >= 47)
}

P5_Pose :: enum {
	Crouch_Walk,
	Forced_Crouch_Stun,
}

// What a level does to a defender in `pose`: High is ducked by both (a 1.0 m cylinder), Mid / Low / Absolute connect.
p5_expected :: proc(level: Hit_Level) -> Hit_Kind {
	switch level {
	case .High: return .Whiff
	case .Mid, .Low, .Absolute: return .Hit
	}
	return .None
}

// RULE (ADR 0027 / 0031): the crouch cylinder (1.0 m) of EVERY row's defender. Two poses the xphase matrix (Guard, Crouch_Block, Crouch,
// Back-turned, Bt_Crouch) does not play: walking crouched (d/f held) and a crouching Hit_Stun left by a Forced_Crouch hit. A High whiffs
// over both, Mid / Low / Absolute connect.
@(test)
test_p5_happy_hit_level_matrix_of_every_row_against_the_crouch_walk_and_the_forced_crouch_stun :: proc(t: ^testing.T) {
	cells := 0
	for id in p5_rows() {
		row := attack_row(id)
		for pose in P5_Pose {
			s, built := t2_row(id, 0, 0)
			testing.expect(t, built)
			a, d := &s.fighters[0], &s.fighters[1]
			d.pos = {Fixed(ARENA_RADIUS), 0}
			a.pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
			update_facing(&s)
			pad: Input
			switch pose {
			case .Crouch_Walk:
				enter_state(d, .Crouch_Walk)
				pad = {.Down, .Right} // P1 frame: d/f
			case .Forced_Crouch_Stun:
				enter_stun(d, .Hit_Stun, 90, STANCE_FORCED_CROUCH, 0)
			}
			kind := Hit_Kind.Whiff
			for _ in 0 ..< int(row.startup + row.active) + 4 {
				step(&s, {{}, mirror(pad)})
				if d.state == .Hit_Stun && d.stun_len != 90 || d.state == .Air_Hit {
					kind = .Hit
					break
				}
				if d.state == .Block_Stun {
					kind = .Blocked
					break
				}
			}
			testing.expectf(t, kind == p5_expected(row.level), "row %d (%s, %v) vs %v: %v, want %v", id, row.name, row.level, pose, kind, p5_expected(row.level))
			cells += 1
		}
	}
	fmt.printfln("[p5] (d) %d row x pose cells (Crouch_Walk, forced-crouch stun)", cells)
}

// Real-sim punish: P1 plays the whole string of row `id` against a blocking P2 and then holds back; P2 taps `punisher` timed to start on
// its first free step. Returns (punished, defender free step, attacker free step).
p5_punish :: proc(id: i32, pose: string, punisher: string) -> (punished: bool, d_free, a_free: int, ok: bool) {
	script, press := p3_script(id)
	_, n := p3_chain(id)
	frames := int(press[n - 1]) + 90
	dry, ok1 := p3_run(script, pose, frames)
	if !ok1 {return}
	for i in 0 ..< dry.n {
		if dry.s[i].st[0] == .Attack {a_free = i + 1}
		if dry.s[i].st[1] == .Block_Stun {d_free = i + 1}
	}
	if a_free <= 0 || d_free <= 0 {return}
	// P1 holds back from the end of its move (so a free attacker blocks), P2 releases its block and taps the punisher so that it starts on d_free
	p1 := fmt.tprintf("%s\n%d P1 b", script, a_free - 3)
	pre := pose == DEF_CROUCH ? "d/b" : "b"
	p2 := fmt.tprintf("0 P2 %s\n%d P2 n\n%d P2 %s\n%d P2 n", pre, d_free - 6, d_free - 3, punisher, d_free - 2)
	tr, ok2 := p3_run(p1, p2, frames + 40)
	if !ok2 {return}
	for i in 0 ..< tr.n {
		if i > press[0] && (tr.s[i].st[0] == .Hit_Stun || tr.s[i].st[0] == .Air_Hit) {punished = true}
	}
	ok = true
	return
}

// RULE (roadmap goals, Phase 1): an i10 punishes a block advantage of -10 or worse and -9 is safe; an i15 launcher punishes -15 or worse
// (-14 is not). Played by the real sim for EVERY blockable row (string chains whose pose cannot block every hit are skipped, as in the
// framedata tool): P2 blocks, releases, taps the punisher so it starts on its first free step; P1 holds back once its move ends.
@(test)
test_p5_happy_the_i10_and_i15_punish_floors_hold_for_every_blockable_row :: proc(t: ^testing.T) {
	rows := p5_rows()
	played, skipped, out_of_range := 0, 0, 0
	for id in rows {
		row := attack_row(id)
		if row.level == .Absolute {continue}
		// the pose that blocks every hit of the string (stand for High / Mid, crouch for Low); mixed strings are n/a
		chain, n := p3_chain(id)
		has_low, has_stand := false, false
		for k in 0 ..< n {
			if attack_row(chain[k]).level == .Low {has_low = true} else {has_stand = true}
		}
		if has_low && has_stand {skipped += 1;continue}
		pose := has_low ? DEF_CROUCH : DEF_STAND
		adv := int(frame_advantage(row, .Blocked))
		for pun in ([?]struct {
			note:    string,
			startup: int,
		}{{"1", 10}, {"d/f+2", 15}}) {
			punished, d_free, a_free, ok := p5_punish(id, pose, pun.note)
			testing.expectf(t, ok, "row %d: the punish script did not run", id)
			if !ok {continue}
			testing.expectf(t, d_free - a_free == adv, "row %d: measured block advantage %+d, data %+d", id, d_free - a_free, adv)
			want := adv <= -pun.startup
			if punished != want {
				// the only legal exception: the High jab is crushed by the attacker's own high-crush window (ADR 0027 squat pose) that still
				// covers the move's last frames; an i15 Mid puncher punishes the same rows
				out_of_range += 1
				testing.expectf(t, want && pun.startup == 10 && .High_Crush in row.flags, "row %d: punisher i%d punished %v, frames say %v, and it is not a high-crush window", id, pun.startup, punished, want)
				fmt.printfln("[p5] (d) row %d (%+d on block) vs i%d: the i10 jab is high-crushed (crush window to frame %d of %d): frames say punish", id, adv, pun.startup, row.crush_until, attack_total(row))
			}
			testing.expectf(t, punished == want || (!punished && want), "row %d (%+d on block) vs i%d: punished %v, want %v", id, adv, pun.startup, punished, want)
			played += 1
		}
	}
	fmt.printfln("[p5] (d) punish floor: %d row x puncher runs in the real sim, %d strings skipped (mixed stance), %d punishes out of range", played, skipped, out_of_range)
	testing.expect(t, played >= 80)
}

// ---------------------------------------------------------------- (f) hitstop is not built

// DECISION (user, ADR 0033): hitstop is NOT built. `Move_Def.hitstop` is data only. This test documents it: no row declares hitstop, and
// a hit never freezes either fighter (state_frame advances on every step of the contact), so the day hitstop exists the pending test
// below turns red until the rollback tests for it are written.
p5_hitstop_in_sim :: proc() -> bool {
	for id in p5_rows() {
		if attack_row(id).hitstop != 0 {return true}
	}
	// observable: on the hit step both fighters keep advancing their frame counters
	s: Game_State
	duel_init(&s)
	prev_a, prev_d: i32
	frozen := false
	for i in 0 ..< 40 {
		step(&s, {i == 2 ? Input{.B1} : Input{}, {}})
		a, d := &s.fighters[0], &s.fighters[1]
		if i > 12 && a.state == .Attack && d.state == .Hit_Stun && a.state_frame == prev_a && d.state_frame == prev_d {frozen = true}
		prev_a, prev_d = a.state_frame, d.state_frame
	}
	return frozen
}

@(test)
test_p5_documented_hitstop_is_absent_in_the_sim_and_in_the_data :: proc(t: ^testing.T) {
	testing.expect(t, !p5_hitstop_in_sim(), "hitstop appears to exist: write the rollback-inside-hitstop tests (ADR 0033) and replace the pending test")
}

// PENDING (skipped by design while hitstop is absent). When hitstop is built this test FAILS on purpose: replace it with a rollback from
// every tick of the freeze, the freeze boundaries (+-2 around the first and last frozen tick), P1 / P2 mirror and the buffered input during
// the freeze (what ADR 0033 lists as touched by hitstop).
@(test)
test_p5_pending_rollback_inside_hitstop_turns_red_when_hitstop_is_built :: proc(t: ^testing.T) {
	if !p5_hitstop_in_sim() {
		fmt.println("[p5] (f) PENDING: rollback inside hitstop skipped, hitstop is not built (ADR 0033, decision left to the user)")
		return
	}
	testing.expect(t, false, "hitstop exists now: this placeholder must be replaced by real rollback-inside-hitstop tests")
}

// ---------------------------------------------------------------- (e) rollback at every window boundary

P5_EDGES :: [?]int{-2, -1, 0, 1, 2} // ticks around a boundary: two before, one before, AT the edge, one after, two after

// Wall duel as p3_run builds it.
p5_start :: proc(s: ^Game_State) {
	duel_init(s)
	s.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
	s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
	update_facing(s)
}

// Plays the two notation scripts once, keeping the hash after every step and a snapshot (state + script cursor) before every step; then
// rolls back to each tick in `ticks` (snapshot before step T), first re-simulating a WRONG input for a few steps on a copy (a mispredicted
// rollback), then replaying the real inputs and comparing every later hash with the original run. Returns how many rollbacks matched.
p5_rollback :: proc(t: ^testing.T, what: string, p1, p2: string, frames: int, ticks: []int) -> int {
	sc, ok := note_make(p1, p2, frames)
	defer note_free(&sc)
	testing.expectf(t, ok, "%s: script did not parse", what)
	if !ok {return 0}
	hashes := make([dynamic]u64, 0, frames, context.temp_allocator)
	snaps := make([dynamic]Game_State, 0, frames, context.temp_allocator)
	cursors := make([dynamic]Note_Script, 0, frames, context.temp_allocator)
	s: Game_State
	p5_start(&s)
	for {
		append(&snaps, s)
		append(&cursors, sc)
		if !note_step(&sc, &s) {
			pop(&snaps)
			pop(&cursors)
			break
		}
		append(&hashes, state_hash(&s))
	}
	good := 0
	for tick in ticks {
		if tick < 0 || tick >= len(hashes) {continue}
		// misprediction: the same snapshot, garbage pads for 4 steps, thrown away
		junk := snaps[tick]
		for k in 0 ..< 4 {
			step(&junk, {{.Left, .B1, .B3}, {.Down, .Right, .B2}})
			_ = k
		}
		r, rc := snaps[tick], cursors[tick]
		diverged := -1
		for i in tick ..< len(hashes) {
			if !note_step(&rc, &r) {break}
			if state_hash(&r) != hashes[i] {
				diverged = i
				break
			}
		}
		testing.expectf(t, diverged < 0, "%s: rollback to tick %d diverged at step %d", what, tick, diverged)
		if diverged < 0 {good += 1}
	}
	return good
}

p5_add_edges :: proc(ticks: ^[dynamic]int, at: int) {
	for d in P5_EDGES {
		append(ticks, at + d)
	}
}

P5_Counts :: struct {
	stun, block, link, chord, move_buffer: int, // window EDGES rolled back (start and end, 5 ticks each)
	runs:                                  int,
}

// The step index range (first, last) a defender is in Hit_Stun / Block_Stun / Air_Hit in a trace, -1 = never.
p5_stun_window :: proc(tr: ^P3_Trace) -> (first, last: int) {
	first, last = -1, -1
	for i in 0 ..< tr.n {
		st := tr.s[i].st[1]
		if st == .Hit_Stun || st == .Block_Stun || st == .Air_Hit {
			if first < 0 {first = i}
			last = i
		}
	}
	return
}

// Rollback inside Hit_Stun, Block_Stun, every string link window, the chord window and the buffered-movement window (ADR 0031) for EVERY
// attack row, from two ticks before to two ticks after BOTH edges of each window and AT the edge, with a mispredicted detour each time.
@(test)
test_p5_sync_rollback_at_every_window_boundary_of_every_row :: proc(t: ^testing.T) {
	counts: P5_Counts
	for id in p5_rows() {
		row := attack_row(id)
		chain, n := p3_chain(id)
		script, press := p3_script(id)
		frames := int(press[n - 1]) + int(row.startup) + 60
		if frames > 200 {frames = 200}
		// hit and block (a crouch block for a pure Low string)
		pose := DEF_STAND
		if attack_row(chain[0]).level == .Low {pose = DEF_CROUCH}
		for def in ([?]string{DEF_NONE, pose}) {
			tr, ok := p3_run(script, def, frames)
			testing.expect(t, ok)
			ticks := make([dynamic]int, context.temp_allocator)
			first, last := p5_stun_window(&tr)
			stun_edges := 0
			if first >= 0 {
				p5_add_edges(&ticks, first)
				p5_add_edges(&ticks, last + 1)
				stun_edges = 2
			}
			link_edges := 0
			for k in 1 ..< n {
				parent := chain[k - 1]
				b := p3_branch(parent, chain[k])
				entry := -1
				for i in 0 ..< tr.n {
					if tr.s[i].st[0] == .Attack && tr.s[i].sf[0] == 0 && tr.s[i].atk[0] == parent {entry = i;break}
				}
				if entry < 0 {continue}
				p5_add_edges(&ticks, entry + int(b.from) - 1)
				p5_add_edges(&ticks, entry + int(b.until) - 1)
				link_edges += 2
			}
			counts.runs += p5_rollback(t, fmt.tprintf("row %d vs %q", id, def), script, def, frames, ticks[:])
			if def == DEF_NONE {counts.stun += stun_edges} else {counts.block += stun_edges}
			counts.link += link_edges
		}
		// chord window: the press of the last row, a partner button 1 and 2 frames later (chord, reserved cancel or nothing)
		last_btn := int(attack_row(id).button) - int(Button.B1) + 1
		partner := last_btn == 1 ? 2 : last_btn == 2 ? 1 : last_btn == 3 ? 4 : 3
		for gap in 1 ..= CHORD_WINDOW_FRAMES {
			p := int(press[n - 1])
			s := fmt.tprintf("%s\n%d P1 %d\n%d P1 n", script, p + gap, partner, p + gap + 1)
			ticks := make([dynamic]int, context.temp_allocator)
			p5_add_edges(&ticks, p)
			p5_add_edges(&ticks, p + CHORD_WINDOW_FRAMES)
			p5_add_edges(&ticks, p + gap)
			counts.runs += p5_rollback(t, fmt.tprintf("row %d + partner %d frames later", id, gap), s, "", frames, ticks[:])
			counts.chord += 2
		}
		// buffered movement window: `f,f` whose second press is exactly MOVE_BUFFER_FRAMES (8) before the exit step, and one step outside
		dry, _ := p3_run(script, "", frames)
		x := -1
		for i in 0 ..< dry.n {
			if dry.s[i].st[0] == .Attack {x = i + 1}
		}
		if x > 12 {
			for out in 0 ..< 2 {
				p2nd := x - MOVE_BUFFER_FRAMES - out
				s := fmt.tprintf("%s\n%d P1 f\n%d P1 n\n%d P1 f\n%d P1 n", script, p2nd - 2, p2nd - 1, p2nd, p2nd + 3)
				ticks := make([dynamic]int, context.temp_allocator)
				p5_add_edges(&ticks, x - MOVE_BUFFER_FRAMES)
				p5_add_edges(&ticks, x)
				counts.runs += p5_rollback(t, fmt.tprintf("row %d f,f %d steps before the exit", id, MOVE_BUFFER_FRAMES + out), s, "", frames, ticks[:])
				counts.move_buffer += 2
			}
		}
	}
	fmt.printfln("[p5] (e) rollback: %d resims at 5 ticks per edge; edges: stun %d, block %d, string link %d, chord %d, buffered movement %d", counts.runs, counts.stun, counts.block, counts.link, counts.chord, counts.move_buffer)
	testing.expect(t, counts.stun >= 90 && counts.block >= 90 && counts.link >= 60 && counts.chord >= 190 && counts.move_buffer >= 190, "a window kind was barely covered")
}

// ---------------------------------------------------------------- (e) same-frame trades, every pair, boundary offsets

P5_Trade :: struct {
	a_stunned, b_stunned: int, // first step each fighter is in a stun, -1 never
	a_len, b_len:         i32, // its stun length on that step
	trace:                P3_Trace,
}

p5_stunned :: proc(st: Fighter_State) -> bool {
	return st == .Hit_Stun || st == .Air_Hit
}

// P1 plays row `a`, P2 row `b`; the first ACTIVE steps of the two moves differ by `delta` (P2 later when positive).
p5_trade :: proc(a, b: i32, delta: int, swap: bool) -> (r: P5_Trade, pa, pb: int) {
	ra, rb := attack_row(a), attack_row(b)
	pa = 2
	pb = 2 + int(ra.startup) - int(rb.startup) + delta
	if pb < 2 {
		pa += 2 - pb
		pb = 2
	}
	sa := fmt.tprintf("%d P1 %s\n%d P1 n", pa, move_note(a), pa + 1)
	sb := fmt.tprintf("%d P2 %s\n%d P2 n", pb, move_note(b), pb + 1)
	frames := max(pa, pb) + 60
	ok: bool
	if swap {
		sa2, _ := strings.replace_all(sa, "P1", "P2", context.temp_allocator)
		sb2, _ := strings.replace_all(sb, "P2", "P1", context.temp_allocator)
		r.trace, ok = p3_run(sb2, sa2, frames, swap = true)
	} else {
		r.trace, ok = p3_run(sa, sb, frames)
	}
	if !ok {return}
	// a_* describe fighter A (the owner of row a), b_* fighter B, whichever side they are on
	r.a_stunned, r.b_stunned = -1, -1
	for i in 0 ..< r.trace.n {
		sa_i := swap ? 1 : 0
		sb_i := swap ? 0 : 1
		if r.a_stunned < 0 && p5_stunned(r.trace.s[i].st[sa_i]) {r.a_stunned, r.a_len = i, r.trace.s[i].stun[sa_i]}
		if r.b_stunned < 0 && p5_stunned(r.trace.s[i].st[sb_i]) {r.b_stunned, r.b_len = i, r.trace.s[i].stun[sb_i]}
	}
	return
}

// Does A's row, played alone against an idle B at the duel spacing, connect (the data's reach, no stun involved)?
p5_connects_alone :: proc(id: i32) -> bool {
	tr, ok := p3_run(fmt.tprintf("2 P1 %s\n3 P1 n", move_note(id)), "", 90)
	if !ok {return false}
	_, n := p3_events(&tr)
	return n > 0
}

// RULE (roadmap Phase 5, same-frame trade): for EVERY ordered pair of command rows, with the two first active frames 2, 1, 0, -1, +2
// frames apart: at 0 both fighters connect exactly when the data says (reach, level against the other's crush window) and each takes the
// OTHER move's plain hitstun (a trade is never a counter-hit); at any other offset the earlier move that connects interrupts the later one
// during its startup: the later fighter takes a counter-hit stun and never hits back; the swapped-sides run mirrors the first.
@(test)
test_p5_sad_same_frame_trade_and_offset_by_one_or_two_for_every_pair_of_command_rows :: proc(t: ^testing.T) {
	ids := make([dynamic]i32, context.temp_allocator)
	for id in p5_rows() {
		if .String_Link not_in attack_row(id).flags {append(&ids, id)}
	}
	reach: [ATTACK_ROWS + 1]bool
	for id in ids {reach[id] = p5_connects_alone(id)}
	pairs, trades, interrupts, mirrored := 0, 0, 0, 0
	for a in ids {
		for b in ids {
			ra, rb := attack_row(a), attack_row(b)
			for delta in -2 ..= 2 {
				r, pa, pb := p5_trade(a, b, delta, false)
				tick_a := pa + int(ra.startup) - 1
				tick_b := pb + int(rb.startup) - 1
				// can A hit B at its tick? its reach, and B's own high-crush window at that tick
				crush :: proc(row: Move_Def, frame: int) -> bool {
					return .High_Crush in row.flags && frame >= int(row.crush_from) && frame <= int(row.crush_until)
				}
				a_can := reach[a] && !(ra.level == .High && crush(rb, tick_a - pb + 1))
				b_can := reach[b] && !(rb.level == .High && crush(ra, tick_b - pa + 1))
				what := fmt.tprintf("rows %d (%s) vs %d (%s), offset %+d", a, ra.name, b, rb.name, delta)
				// the stun steps are those the hit lands on: A's hit stuns B (b_stunned), B's hit stuns A (a_stunned)
				switch {
				case tick_a == tick_b:
					testing.expectf(t, (r.b_stunned >= 0) == a_can, "%s: B stunned %v, data says A connects %v", what, r.b_stunned >= 0, a_can)
					testing.expectf(t, (r.a_stunned >= 0) == b_can, "%s: A stunned %v, data says B connects %v", what, r.a_stunned >= 0, b_can)
					if a_can && b_can {
						trades += 1
						if !ra.knockdown {testing.expectf(t, r.b_len == ra.hitstun || ra.knockdown, "%s: B took stun %d, A's plain hitstun is %d (a trade is not a CH)", what, r.b_len, ra.hitstun)}
						if !rb.knockdown {testing.expectf(t, r.a_len == rb.hitstun, "%s: A took stun %d, B's plain hitstun is %d (a trade is not a CH)", what, r.a_len, rb.hitstun)}
					}
				case tick_a < tick_b:
					if a_can {
						testing.expectf(t, r.b_stunned >= 0 && r.b_stunned == tick_a, "%s: A was due at step %d, B stunned at %d", what, tick_a, r.b_stunned)
						testing.expectf(t, r.a_stunned < 0, "%s: B hit back after being interrupted in its startup", what)
						if !ra.knockdown {testing.expectf(t, r.b_len == hit_stun_length(ra, true), "%s: the interrupted B took stun %d, A's counter-hit stun is %d", what, r.b_len, hit_stun_length(ra, true))}
						interrupts += 1
					}
				case:
					if b_can {
						testing.expectf(t, r.a_stunned >= 0 && r.a_stunned == tick_b, "%s: B was due at step %d, A stunned at %d", what, tick_b, r.a_stunned)
						testing.expectf(t, r.b_stunned < 0, "%s: A hit back after being interrupted in its startup", what)
						if !rb.knockdown {testing.expectf(t, r.a_len == hit_stun_length(rb, true), "%s: the interrupted A took stun %d, B's counter-hit stun is %d", what, r.a_len, hit_stun_length(rb, true))}
						interrupts += 1
					}
				}
				pairs += 1
				// the mirrored duel (B on the left, A on the right) gives the same outcome for the same fighters
				if delta == 0 || delta == 1 {
					m, _, _ := p5_trade(a, b, delta, true)
					same := m.a_stunned == r.a_stunned && m.b_stunned == r.b_stunned && m.a_len == r.a_len && m.b_len == r.b_len
					testing.expectf(t, same, "%s: the mirrored sides differ (A %d/%d vs %d/%d, B %d/%d vs %d/%d)", what, m.a_stunned, m.a_len, r.a_stunned, r.a_len, m.b_stunned, m.b_len, r.b_stunned, r.b_len)
					mirrored += 1
				}
			}
		}
	}
	fmt.printfln("[p5] (e) %d pair x offset runs (%d row pairs): %d real trades, %d interrupted startups (counter-hit), %d mirrored runs", pairs, len(ids) * len(ids), trades, interrupts, mirrored)
	testing.expect(t, trades > 200 && interrupts > 500)
}

// ---------------------------------------------------------------- (g) allow-list discipline, framedata page, input-latency page

P5_GENERIC_REASONS :: [?]string{"", "misc", "todo", "tbd", "n/a", "na", "none", "other", "various", "fixme", "wip", "same", "ok", "differs", "placeholder", "deferred", "later"}

// Problems of a deviations.json text (empty = every entry has a concrete reason that names its phase or source). Mirrors
// scripts/framedata_attacks.py validate_allow so the gate and the tests cannot disagree.
p5_allow_problems :: proc(text: string) -> (problems: [dynamic]string) {
	problems = make([dynamic]string, context.temp_allocator)
	val, err := json.parse(transmute([]byte)text, parse_integers = true, allocator = context.temp_allocator)
	if err != .None {
		append(&problems, "deviations.json does not parse")
		return
	}
	arr, is_arr := val.(json.Array)
	if !is_arr {
		append(&problems, "deviations.json is not an array")
		return
	}
	seen := make(map[string]bool, allocator = context.temp_allocator)
	for item, i in arr {
		obj, is_obj := item.(json.Object)
		if !is_obj {
			append(&problems, fmt.tprintf("entry %d is not an object", i))
			continue
		}
		for key in ([?]string{"row", "field", "ours", "ref", "reason", "phase"}) {
			if key not_in obj {append(&problems, fmt.tprintf("entry %d: missing %q", i, key))}
		}
		reason, _ := obj["reason"].(json.String)
		phase, _ := obj["phase"].(json.String)
		low := strings.to_lower(strings.trim(reason, " ."), context.temp_allocator)
		for g in P5_GENERIC_REASONS {
			if low == g {append(&problems, fmt.tprintf("entry %d: generic reason %q", i, reason))}
		}
		if len(reason) < 25 {append(&problems, fmt.tprintf("entry %d: reason shorter than 25 characters (%q)", i, reason))}
		anchored := false
		low_r := strings.to_lower(reason, context.temp_allocator)
		for a in ([?]string{"phase 5", "phase 6", "phase 7", "phase 8", "phase 9", "phase 10", "phase 11", "phase 12", "phase 13", "placeholder", "graybox", "archetype", "adr 00", "user decision", "jin_tk8 reference"}) {
			if strings.contains(low_r, a) {anchored = true}
		}
		if !anchored {append(&problems, fmt.tprintf("entry %d: the reason names no phase, source tag, ADR or design rule (%q)", i, reason))}
		if strings.trim_space(phase) == "" {append(&problems, fmt.tprintf("entry %d: empty phase", i))}
		row, _ := obj["row"].(json.Integer)
		field, _ := obj["field"].(json.String)
		if row < 1 || row > ATTACK_ROWS {append(&problems, fmt.tprintf("entry %d: row %d is not an attack row", i, row))}
		key := fmt.tprintf("%d/%s", row, field)
		if seen[key] {append(&problems, fmt.tprintf("entry %d: duplicate (row, field) %s", i, key))}
		seen[key] = true
	}
	return
}

// RULE (user, Phase 5): every allow-listed deviation from the Jin reference has a concrete reason with the phase or source named; no
// blanket entries. The committed file is clean AND the validator really rejects bad entries (it is proved to fail on each bad shape).
@(test)
test_p5_gate_the_deviation_allow_list_has_a_concrete_reason_for_every_entry_and_rejects_generic_ones :: proc(t: ^testing.T) {
	good := p5_allow_problems(DEVIATIONS_JSON)
	for p in good {testing.expectf(t, false, "deviations.json: %s", p)}
	bads := [?]string {
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"misc","phase":"6"}]`,
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"","phase":"6"}]`,
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"todo","phase":"6"}]`,
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"the number is different from the reference somehow","phase":"6"}]`,
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"Phase 10 launches are not built yet here","phase":""}]`,
		`[{"row":99,"field":"hit","ours":"+8","ref":"+9","reason":"Phase 10 launches are not built yet here","phase":"10"}]`,
		`[{"row":1,"field":"hit","ours":"+8","reason":"Phase 10 launches are not built yet here","phase":"10"}]`,
		`[{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"Phase 10 launches are not built yet here","phase":"10"},{"row":1,"field":"hit","ours":"+8","ref":"+9","reason":"Phase 10 launches are not built yet here","phase":"10"}]`,
	}
	for b, i in bads {
		p := p5_allow_problems(b)
		testing.expectf(t, len(p) > 0, "bad allow-list %d was accepted: %s", i, b)
	}
	// and a well-formed entry passes
	ok := p5_allow_problems(`[{"row":44,"field":"hit_launch","ours":"x","ref":"y","reason":"airborne reactions are Phase 10 juggles, ADR 0024","phase":"10"}]`)
	testing.expectf(t, len(ok) == 0, "a good entry was rejected: %v", ok)
}

p5_cells :: proc(line: string) -> [dynamic]string {
	parts := strings.split(line, "|", context.temp_allocator)
	cells := make([dynamic]string, context.temp_allocator)
	for p, i in parts {
		if i == 0 || i == len(parts) - 1 {continue}
		append(&cells, strings.trim_space(p))
	}
	return cells
}

p5_int :: proc(s: string) -> (int, bool) {
	return strconv.parse_int(s)
}

// RULE: docs/systems/framedata.md lists EVERY row of the data (1..ATTACK_ROWS) with the numbers of the sim: startup / own startup,
// active, recovery, block / hit / CH advantage, crush window, homing, source; no UNEXPLAINED or STALE marker. Regenerate with `make framedata`.
@(test)
test_p5_gate_the_framedata_page_lists_every_row_with_the_numbers_of_the_sim :: proc(t: ^testing.T) {
	seen: [ATTACK_ROWS + 1]bool
	for line in strings.split_lines(FRAMEDATA_DOC, context.temp_allocator) {
		testing.expect(t, !strings.contains(line, "UNEXPLAINED") || strings.contains(line, "UNEXPLAINED, "), "the framedata page reports an UNEXPLAINED deviation")
		testing.expect(t, !strings.has_prefix(line, "STALE"), "the framedata page reports a stale allow-list entry")
		if !strings.has_prefix(line, "| ") {continue}
		c := p5_cells(line)
		if len(c) != 16 {continue}
		id, ok := p5_int(c[0])
		if !ok || id < 1 || id > ATTACK_ROWS {continue}
		row := attack_row(i32(id))
		seen[id] = true
		chain, _ := p3_chain(i32(id))
		start := row.level == .Absolute || !is_move_row(i32(id)) ? row.startup : attack_row(chain[0]).startup
		want := [?]int{int(start), int(row.startup), int(row.active), int(row.recovery)}
		for w, k in want {
			v, vok := p5_int(c[3 + k])
			testing.expectf(t, vok && v == w, "framedata row %d column %d: %q, data %d", id, 3 + k, c[3 + k], w)
		}
		if row.level != .Absolute {
			ab, ok1 := p5_int(c[7])
			hb, ok2 := p5_int(c[8])
			testing.expectf(t, ok1 && ab == int(frame_advantage(row, .Blocked)), "framedata row %d: block %q vs data %d", id, c[7], frame_advantage(row, .Blocked))
			testing.expectf(t, ok2 && hb == int(frame_advantage(row, .Hit)), "framedata row %d: hit %q vs data %d", id, c[8], frame_advantage(row, .Hit))
			if c[9] != "= hit" && is_move_row(i32(id)) {
				cb, ok3 := p5_int(c[9])
				testing.expectf(t, ok3 && cb == int(frame_advantage(row, .Hit, true)), "framedata row %d: CH %q vs data %d", id, c[9], frame_advantage(row, .Hit, true))
			}
		}
		crush := row.crush_from > 0 ? fmt.tprintf("%d..%d", row.crush_from, row.crush_until) : "-"
		testing.expectf(t, c[10] == crush, "framedata row %d: crush %q, data %q", id, c[10], crush)
		testing.expectf(t, (c[12] == "yes") == (.Homing in row.flags), "framedata row %d: homing %q", id, c[12])
		testing.expectf(t, c[15] == fmt.tprintf("%v", row.source), "framedata row %d: source %q, data %v", id, c[15], row.source)
	}
	for id in 1 ..= ATTACK_ROWS {
		testing.expectf(t, seen[id], "row %d is missing from docs/systems/framedata.md (run `make framedata`)", id)
	}
}

// ---- the independent re-derivation of the input-latency page (same method as tools/transitions latency, written again here) ----

P5_Press :: enum {
	Attack,
	Jump,
	Dash,
}

p5_press_pad :: proc(k: P5_Press, n, t0: int) -> Input {
	switch k {
	case .Attack:
		if n >= t0 && n < t0 + 2 {return {.B1}}
	case .Jump:
		if n >= t0 && n < t0 + 2 {return {.Up}}
	case .Dash:
		if n == t0 - 2 || n == t0 || n == t0 + 1 {return {.Right}}
	}
	return {}
}

// The step the probed move starts on for a press whose (final) press step is t0, -1 = never.
p5_lat_entry :: proc(st: Fighter_State, k: P5_Press, t0: int) -> int {
	s := tt_place(st, 0)
	f := &s.fighters[0]
	for n in 1 ..= t0 + 24 {
		ps, pa := f.state, f.atk
		step(&s, tt_in(0, p5_press_pad(k, n, t0)))
		switch k {
		case .Attack:
			if f.state == .Attack && f.state_frame == 0 && (ps != .Attack || pa != f.atk) {return n}
		case .Jump:
			if f.state == .Pre_Jump && ps != .Pre_Jump {return n}
		case .Dash:
			if f.state == .Dash_F && ps != .Dash_F {return n}
		}
	}
	return -1
}

p5_lat_reacts :: proc(st: Fighter_State, k: P5_Press, t0: int) -> bool {
	a, b := tt_place(st, 0), tt_place(st, 0)
	for n in 1 ..= t0 + 24 {
		step(&a, tt_in(0, p5_press_pad(k, n, t0)))
		step(&b, tt_in(0, {}))
		if a.fighters[0].state != b.fighters[0].state || a.fighters[0].atk != b.fighters[0].atk {return true}
	}
	return false
}

P5_Lat :: struct {
	e, k, lost: int,
}

p5_lat :: proc(st: Fighter_State, k: P5_Press) -> (c: P5_Lat) {
	first := k == .Dash ? 3 : 1
	c.e = -1
	for t0 in first ..= 80 {
		if p5_lat_entry(st, k, t0) == t0 {
			c.e = t0
			break
		}
	}
	if c.e < 0 {return}
	kmax := k == .Attack ? 5 : 10
	for j in 1 ..= kmax {
		if c.e - j < first || p5_lat_entry(st, k, c.e - j) != c.e {break}
		c.k = j
	}
	for t0 in first ..< c.e {
		if !p5_lat_reacts(st, k, t0) {c.lost += 1}
	}
	return
}

p5_lat_cell :: proc(c: P5_Lat, buf: bool) -> string {
	if c.e < 0 {return "-"}
	return fmt.tprintf("%d", buf ? c.k : c.e)
}

// The generated row text of a state (the same text `transitions latency` prints).
p5_lat_row :: proc(st: Fighter_State) -> string {
	a, j, d := p5_lat(st, .Attack), p5_lat(st, .Jump), p5_lat(st, .Dash)
	l :: proc(c: P5_Lat) -> int {return c.e < 0 ? 0 : c.lost}
	return fmt.tprintf("| %v | %s | %s | %s | %s | %s | %s | %d / %d / %d |", st, p5_lat_cell(a, false), p5_lat_cell(a, true), p5_lat_cell(j, false), p5_lat_cell(j, true), p5_lat_cell(d, false), p5_lat_cell(d, true), l(a), l(j), l(d))
}

// The table rows of a page: state name -> the exact row text. Only the lines of the table after its header.
p5_lat_doc_rows :: proc(doc: string) -> map[string]string {
	rows := make(map[string]string, allocator = context.temp_allocator)
	in_table := false
	for line in strings.split_lines(doc, context.temp_allocator) {
		if strings.has_prefix(line, "| State | Attack E |") {in_table = true;continue}
		if !in_table {continue}
		if !strings.has_prefix(line, "| ") {
			if len(rows) > 0 {break}
			continue
		}
		if strings.has_prefix(line, "| ---") {continue}
		c := p5_cells(line)
		if len(c) == 8 {rows[c[0]] = line}
	}
	return rows
}

// Problems between a page and the full state list: a state without a row, a row for no state, a number that differs from `derive`.
p5_lat_problems :: proc(doc: string, names: []string, derive: proc(name: string) -> string) -> (problems: [dynamic]string) {
	problems = make([dynamic]string, context.temp_allocator)
	rows := p5_lat_doc_rows(doc)
	for n in names {
		row, has := rows[n]
		if !has {
			append(&problems, fmt.tprintf("state %s has no row in input-latency.md (run `make latency`)", n))
			continue
		}
		if want := derive(n); row != want {
			append(&problems, fmt.tprintf("state %s: page %q, sim %q", n, row, want))
		}
	}
	for name in rows {
		found := false
		for n in names {
			if n == name {found = true}
		}
		if !found {append(&problems, fmt.tprintf("the page has a row for %q, which is not a state", name))}
	}
	return
}

p5_state_names :: proc() -> []string {
	names := make([]string, len(Fighter_State), context.temp_allocator)
	for st in Fighter_State {
		names[int(st)] = fmt.tprintf("%v", st)
	}
	return names
}

p5_derive_row :: proc(name: string) -> string {
	for st in Fighter_State {
		if fmt.tprintf("%v", st) == name {return p5_lat_row(st)}
	}
	return ""
}

// RULE (pinned page): docs/systems/input-latency.md has exactly one row per value of Fighter_State (the whole enum, not a hand-written
// list) and every number equals what the sim does now. A state added in Phase 6 / 7 (CD, WR, ZEN, BT variants ...) fails here until
// `make latency` has produced its row; a changed buffer or lockout fails here until the page is regenerated and reviewed.
@(test)
test_p5_gate_the_input_latency_page_has_a_row_for_every_state_and_equals_the_sim :: proc(t: ^testing.T) {
	names := p5_state_names()
	testing.expect_value(t, len(names), len(Fighter_State))
	problems := p5_lat_problems(INPUT_LATENCY_DOC, names, p5_derive_row)
	for p in problems {testing.expect(t, false, p)}
	rows := p5_lat_doc_rows(INPUT_LATENCY_DOC)
	testing.expectf(t, len(rows) == len(Fighter_State), "the page has %d state rows, the enum has %d values", len(rows), len(Fighter_State))
}

// The pin FAILS when it should: a page without a state's row, a page with an extra row, a changed number, and a state list longer than the
// page (a new enum value) are all reported. (If this test passes while the three bad pages are accepted, the pin above is worthless.)
@(test)
test_p5_gate_the_input_latency_pin_fails_for_a_missing_state_an_extra_row_a_changed_number_and_a_new_enum_value :: proc(t: ^testing.T) {
	names := p5_state_names()
	// missing: drop the Landing row
	lines := strings.split_lines(INPUT_LATENCY_DOC, context.temp_allocator)
	kept := make([dynamic]string, context.temp_allocator)
	for l in lines {
		if strings.has_prefix(l, "| Landing |") {continue}
		append(&kept, l)
	}
	missing := strings.join(kept[:], "\n", context.temp_allocator)
	p := p5_lat_problems(missing, names, p5_derive_row)
	testing.expectf(t, len(p) == 1 && strings.contains(p[0], "Landing"), "a missing state was not reported alone: %v", p)
	// extra: a row for a state that does not exist
	extra, _ := strings.replace(INPUT_LATENCY_DOC, "| Landing |", "| Crouch_Dash_Fake | 1 | 0 | 1 | 0 | 3 | 0 | 0 / 0 / 0 |\n| Landing |", 1, context.temp_allocator)
	p = p5_lat_problems(extra, names, p5_derive_row)
	testing.expectf(t, len(p) == 1 && strings.contains(p[0], "Crouch_Dash_Fake"), "an extra row was not reported: %v", p)
	// changed number: the Hit_Stun attack buffer
	changed := make([dynamic]string, context.temp_allocator)
	for l in lines {
		if strings.has_prefix(l, "| Hit_Stun |") {
			c := p5_cells(l)
			c[2] = "99"
			append(&changed, fmt.tprintf("| %s |", strings.join(c[:], " | ", context.temp_allocator)))
		} else {
			append(&changed, l)
		}
	}
	p = p5_lat_problems(strings.join(changed[:], "\n", context.temp_allocator), names, p5_derive_row)
	testing.expectf(t, len(p) == 1 && strings.contains(p[0], "Hit_Stun"), "a changed number was not reported: %v", p)
	// a new enum value: one more state name than the page knows
	more := make([dynamic]string, context.temp_allocator)
	append(&more, ..names)
	append(&more, "Crouch_Dash_Cancel_Phase_6")
	p = p5_lat_problems(INPUT_LATENCY_DOC, more[:], p5_derive_row)
	testing.expectf(t, len(p) == 1 && strings.contains(p[0], "Crouch_Dash_Cancel_Phase_6"), "a new state was not reported: %v", p)
}

// RULE (every state accepts a press or is listed): no state of the enum silently drops every press. The five states the page lists as
// taking no press (Air_Hit, Kd_Bounce, Bt_Neutral, Bt_Walk_Away, Bt_Crouch) are exactly the ones with no attack, no jump and no dash;
// every other state takes all three. Free states have E <= 3 and lose nothing; the attack buffer is exactly min(E - 1, 4) (Landing: its own
// 3 f of lockout); the buffered movement of ADR 0031 is exactly min(E - 1, 8) after every recovery, and the states of ADR 0031 section
// "Remaining lost presses" (5) are the only ones with a smaller movement buffer.
@(test)
test_p5_input_every_state_accepts_a_press_or_is_in_the_documented_no_press_list_and_the_buffers_are_the_constants :: proc(t: ^testing.T) {
	no_press := bit_set[Fighter_State]{.Air_Hit, .Kd_Bounce, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch}
	// ADR 0031 section 5: no hand-over rule for movement presses (their tail / airborne / wake-choice keys)
	no_handover := bit_set[Fighter_State]{.Sidestep, .Sidewalk, .Dash_F, .Backdash, .Crouch_Dash, .Jump, .Pre_Jump, .Rising, .Landing, .Guard, .Run, .Attack}
	free := bit_set[Fighter_State]{.Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Run, .Sidewalk, .Guard}
	for st in Fighter_State {
		a, j, d := p5_lat(st, .Attack), p5_lat(st, .Jump), p5_lat(st, .Dash)
		if st in no_press {
			testing.expectf(t, a.e < 0 && j.e < 0 && d.e < 0, "%v is listed as taking no press but accepts one (attack %d, jump %d, dash %d)", st, a.e, j.e, d.e)
			continue
		}
		testing.expectf(t, (a.e >= 0 || st == .Attack) && j.e >= 0 && d.e >= 0, "%v takes no press and is NOT in the documented list (attack %d, jump %d, dash %d): a silent lost press", st, a.e, j.e, d.e)
		if st in free {
			testing.expectf(t, a.e == 1 && a.lost == 0 && j.lost == 0 && d.lost == 0, "free state %v: attack E %d, lost %d / %d / %d", st, a.e, a.lost, j.lost, d.lost)
		}
		if st != .Attack && a.e > 0 {
			testing.expectf(t, a.k == min(a.e - 1, ATTACK_BUFFER_FRAMES), "%v: attack buffer %d, want min(E %d - 1, %d)", st, a.k, a.e, ATTACK_BUFFER_FRAMES)
		}
		if st not_in no_handover && j.e > 0 {
			// a dash needs three steps (f, off, f): its first possible press step is 3
			testing.expectf(t, j.k == min(j.e - 1, MOVE_BUFFER_FRAMES) && d.k == min(d.e - 3, MOVE_BUFFER_FRAMES), "%v: movement buffer jump %d / dash %d, want min(E - 1, %d)", st, j.k, d.k, MOVE_BUFFER_FRAMES)
		}
	}
}
