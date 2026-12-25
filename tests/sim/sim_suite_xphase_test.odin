package sim_tests

// CATEGORY: XPHASE. Cross-phase coverage (ADR 0026, docs/phase-workflow.md): the movement set and the Phase 1 (hand), Phase 2
// (leg) and Phase 3 (string) moves played TOGETHER through the real sim. (a) every command from every movement state starts the
// right row or is rejected by a documented rule; (b) long random mixed chains keep every invariant (state legal, arena and pushbox,
// no stuck fighter, one hit per active window, a buffered press fires once, a string link only from its parent, branch priority);
// (c) determinism, P1 / P2 mirror and rollback on the same streams; (d) the hit-level matrix of EVERY row against Guard,
// Crouch_Block, Crouch and Back-turned; (e) the frame-advantage table of movement.md against the data and the real sim;
// (f) crossings (hand > string > kick) and low / mid / high mixups on a guarding defender.
// Run only these: make test-cat CAT=xphase

import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:testing"
import "../combo"

XP_N :: 600 // frames of one random run

// ---------------------------------------------------------------- helpers

// Index of the family called `name` (-1 = none).
xp_fam :: proc(name: string) -> int {
	for f, i in combo.FAMILIES {
		if f.name == name {return i}
	}
	return -1
}

// Every command row: a move a press can start (not a wake row, not a string link), the graybox Absolute included.
xp_is_command :: proc(id: i32) -> bool {
	return is_move_row(id) && .String_Link not_in attack_row(id).flags
}

// The final row of a string family name: the command row of a plain move, the link row of a string.
XP_STRINGS := [?]struct {
	name: string,
	id:   i32,
} {
	{"1,2", 16}, {"2,1", 17}, {"d/b+2,2", 18}, {"b+2,1", 19}, {"d+3,3", 30}, {"d/f+3,3", 31}, {"f+3~3", 32}, {"1,3", 33}, {"1,d+3", 34},
	{"1,3,4", 35}, {"1,3,2", 36}, {"1,3,2,1", 37}, {"1,3,2,1,4", 38}, {"1,2,3", 39}, {"1,2,4", 40}, {"2,4", 41}, {"2,1,4", 42},
	{"d/f+1,4", 43}, {"d/b+2,3", 44}, {"d/b+2,2,3", 45}, {"3,1", 46}, {"3,1,4", 47},
}

// The chain of rows a family is meant to play: {id} for a plain move, the whole string for a link row.
xp_family_rows :: proc(name: string) -> (c: [8]i32, n: int) {
	for ch in ([?]struct {
		name: string,
		id:   i32,
	}{{"1+2", 48}, {"f+1+2", 49}, {"d/f+1+2", 50}, {"b+1+2", 51}, {"3+4", 52}, {"d+3+4", 53}, {"WS+1", 54}, {"WS+2", 55}, {"WS+4", 56}, {"FC.d/f+4", 57}}) {
		if ch.name == name {
			c[0] = ch.id
			return c, 1
		}
	}
	// the staggered families: the single starts on its press frame and the chord replaces it (no dead frame)
	if name == "1~2 (1 f)" {return {1, 48, 0, 0, 0, 0, 0, 0}, 2}
	if name == "3~4 (2 f)" {return {3, 52, 0, 0, 0, 0, 0, 0}, 2}
	if name == "1+3 (reserved)" || name == "2+4 (reserved)" {return {}, 0}
	for s in XP_STRINGS {
		if s.name == name {return p3_chain(s.id)}
	}
	for cl in T2_CLASSES {
		if cl.name == name {
			c[0] = move_for_command(cl.btn, cl.dir)
			return c, 1
		}
	}
	return
}

// A move entry on this step: Attack at frame 0 (also the same row again at the very step the previous one ends).
xp_entered :: proc(f: ^Fighter) -> bool {
	return f.state == .Attack && f.state_frame == 0
}

// Is any follow-up window of `row` open at its frame `n` (Tekken numbering)?
xp_window_open :: proc(row: Move_Def, n: i32) -> bool {
	for k in 0 ..< MAX_BRANCHES {
		b := row_branch(row, k)
		if b.to != 0 && n >= b.from && n <= b.until {return true}
	}
	return false
}

xp_free :: proc(st: Fighter_State) -> bool {
	return st in TT_FREE
}

// ---------------------------------------------------------------- coverage

// Every command row is reachable by some family; the 15 Phase 3 families play exactly the string they are named after (hit or whiff).
@(test)
test_xphase_families_reach_every_command_row_and_each_string_family_plays_its_chain :: proc(t: ^testing.T) {
	reached: [ATTACK_ROWS + 1]bool
	attack_families, string_ok := 0, 0
	for fam, fi in combo.FAMILIES {
		if !fam.atk {continue}
		attack_families += 1
		for close in 0 ..< 2 {
			s: Game_State
			init(&s)
			if close == 1 {
				s.fighters[0].pos = {fixed_neg(FIXED_ONE * 55 / 100), 0}
				s.fighters[1].pos = {FIXED_ONE * 55 / 100, 0}
				update_facing(&s)
			}
			pads := combo.build({fi}, {}, 40)
			defer delete(pads)
			got: [16]i32
			n := 0
			for p, i in pads {
				step(&s, {p, {}})
				if xp_entered(&s.fighters[0]) && n < len(got) {
					got[n] = s.fighters[0].atk
					n += 1
					reached[s.fighters[0].atk] = true
				}
				_ = i
			}
			want, wn := xp_family_rows(fam.name)
			if wn > 0 {
				ok := n == wn
				for k in 0 ..< min(n, wn) {
					ok &&= got[k] == want[k]
				}
				testing.expectf(t, ok, "family %q (%s): rows %v, want %v", fam.name, close == 1 ? "close" : "far", got[:n], want[:wn])
				if ok {string_ok += 1}
			}
		}
	}
	missing := 0
	for id in 1 ..= ATTACK_ROWS {
		if is_move_row(i32(id)) && !reached[id] {
			missing += 1
			testing.expectf(t, false, "row %d (%s) is reachable by no family", id, attack_row(i32(id)).name)
		}
	}
	rows := 0
	for id in 1 ..= ATTACK_ROWS {
		if is_move_row(i32(id)) {rows += 1}
	}
	fmt.printfln("[xphase] %d families (%d attack families), %d of %d move rows reachable, %d family x range runs matched their chain", len(combo.FAMILIES), attack_families, rows - missing, rows, string_ok)
}

// ---------------------------------------------------------------- (a) every command from every movement state

// Rule of rejection. A press is rejected only while the fighter is locked out for LONGER than the 4 f buffer (a dash, a backdash,
// a rise, a landing, a jump, a back-turn, a hit reaction ...): it is lost, not stuck, so a press at a LATER step of the same run
// must start the move (checked below). These states take a press on the very step (no lockout, trans2 pins the exact buffer):
// Exception 2: a press whose direction key completes a double tap (b, b+1 = backdash, f, f+1 = dash) becomes the motion.
// Exception 1 (removed by ADR 0034, Phase 6a): out of a FULL crouch (11 f of posture) a press WITHOUT Down releases the crouch into Rising
// (7 f, the WS window) and now starts the WS move on that very step (row 54 / 55 / 56, else the plain row); nothing is lost any more.
// A stance row (rows 54..57, ADR 0034) may start only after a crouch family (the full crouch is the only way into the stance), with
// the button and direction of the command: `xp_stance_ok`.
XP_NEVER_REJECT :: bit_set[Fighter_State]{.Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Run, .Sidewalk, .Guard}
XP_CROUCH_POSTURE :: bit_set[Fighter_State]{.Crouch, .Crouch_Block, .Crouch_Walk}

@(test)
test_xphase_a_every_command_from_every_movement_state_starts_or_is_rejected_by_rule :: proc(t: ^testing.T) {
	xp_a_run(t, T2_CLASSES[:], proc(c: T2_Class) -> i32 {return move_for_command(c.btn, c.dir)}, 15000)
}

// Phase 4 (ADR 0028): the same rule for the six chord rows, after every movement family (the press is both buttons on one frame).
@(test)
test_xphase_a_every_chord_from_every_movement_state_starts_or_is_rejected_by_rule :: proc(t: ^testing.T) {
	classes: [len(P4_CHORDS)]T2_Class
	for c, i in P4_CHORDS {
		classes[i] = {c.note, c.pad, .B1, .Neutral}
	}
	xp_a_run(t, classes[:], proc(c: T2_Class) -> i32 {
		for k in P4_CHORDS {
			if k.note == c.name {return k.id}
		}
		return 0
	}, 1500)
}

// ADR 0034: a started stance row is correct when it is the stance row of the command itself (same button, same direction) and the prefix
// family leaves the fighter in a full crouch (crouch, crouch_walk, crouch_block, crouch_dash all hold the posture >= 11 frames).
xp_stance_ok :: proc(fam: string, c: T2_Class, row: i32) -> bool {
	r := attack_row(row)
	if r.stance == .Any || r.button != c.btn || r.dir != c.dir {return false}
	return fam == "crouch" || fam == "crouch_walk" || fam == "crouch_block" || fam == "crouch_dash"
}

xp_a_run :: proc(t: ^testing.T, classes: []T2_Class, want_of: proc(c: T2_Class) -> i32, min_starts: int) {
	rejected: [Fighter_State]int
	seen: [Fighter_State]int
	starts, rejects := 0, 0
	Prefix :: struct {
		name: string,
		pads: [dynamic]Input,
	}
	prefixes: [dynamic]Prefix
	defer {
		for p in prefixes {delete(p.pads)}
		delete(prefixes)
	}
	for fam, fi in combo.FAMILIES {
		if !fam.atk {append(&prefixes, Prefix{fam.name, combo.build({fi}, {}, 0)})}
	}
	// Guard is entered by `b` out of a cancellable state (a sidestep, a dash), not by a plain walk back: build it that way
	for src in ([?]string{"sidestep_u", "dash_f", "backdash"}) {
		pads := combo.build({xp_fam(src)}, {}, 0)
		for _ in 0 ..< 6 {append(&pads, BACK)}
		append(&prefixes, Prefix{fmt.tprintf("%s>guard", src), pads})
	}
	for pre in prefixes {
		fam := pre.name
		base := pre.pads[:]
		for c in classes {
			want := want_of(c)
			for who in 0 ..< 2 {
				accepted := make([dynamic]bool)
				press_st := make([dynamic]Fighter_State)
				ws_lost := make([dynamic]bool)
				defer {delete(accepted); delete(press_st); delete(ws_lost)}
				for o := 1; o < len(base) + 60; o += 2 {
					s: Game_State
					init(&s)
					fl := &s.fighters[who]
					entry, row := -1, i32(0)
					st_press: Fighter_State
					ws := false
					total := o + 12 + 120
					for i in 0 ..< total {
						rel := i < len(base) ? base[i] : Input{}
						if i == o || i == o + 1 {rel = c.pad}
						if i == o {
							st_press = fl.state
						}
						step(&s, tt_in(who, rel))
						if msg := check_invariants(&s, i + 1); msg != "" {
							testing.expectf(t, false, "%s then %s at step %d P%d: invariant %s", fam, c.name, o, who + 1, msg)
							break
						}
						if i == o && c.pad - {.B1, .B2, .B3, .B4} != {} && fl.state_frame == 0 {
							// the press frame completed a double-tap motion (b,b+1 = backdash, f,f+1 = dash ...): the motion wins, the press is spent
							#partial switch fl.state {
							case .Backdash, .Dash_F, .Sidestep, .Run, .Crouch_Dash, .Guard:
								ws = true
							}
						}
						if entry < 0 && i >= o && i < o + 12 && xp_entered(fl) {entry, row = i, fl.atk}
					}
					seen[st_press] += 1
					append(&accepted, entry >= 0)
					append(&press_st, st_press)
					append(&ws_lost, ws)
					if entry >= 0 {
						starts += 1
						testing.expectf(t, row == want || xp_stance_ok(fam, c, row), "%s then %s at %d P%d (%v): started row %d, the table says %d", fam, c.name, o, who + 1, st_press, row, want)
					} else {
						rejects += 1
						rejected[st_press] += 1
					}
					// ends legal and not stuck: the idle tail returns to a resting state
					testing.expectf(t, fl.state == .Neutral || fl.state == .Bt_Neutral, "%s then %s at %d P%d: STUCK in %v after the idle tail", fam, c.name, o, who + 1, fl.state)
				}
				for ok, k in accepted {
					if ok {continue}
					later := false
					for j in k + 1 ..< len(accepted) {
						later ||= accepted[j]
					}
					testing.expectf(t, press_st[k] not_in XP_NEVER_REJECT || ws_lost[k], "%s then %s (offset %d) P%d: rejected in %v, which takes a press at once", fam, c.name, 1 + 2 * k, who + 1, press_st[k])
					testing.expectf(t, later, "%s then %s (offset %d) P%d: rejected in %v and never accepted afterwards (STUCK)", fam, c.name, 1 + 2 * k, who + 1, press_st[k])
				}
			}
		}
	}
	fmt.printfln("[xphase] (a) %d presses started the right row, %d were buffer-lost lockout presses (by state: %v)", starts, rejects, rejected)
	testing.expect(t, starts > min_starts, "too few cells")
	for st in ([?]Fighter_State{.Neutral, .Walk_F, .Walk_B, .Dash_F, .Backdash, .Run, .Sidestep, .Sidewalk, .Crouch, .Crouch_Walk, .Crouch_Dash, .Guard, .Crouch_Block, .Rising, .Landing}) {
		testing.expectf(t, seen[st] > 0, "state %v was never visited by a press", st)
	}
}

// A string link row is never started by a press from any state (only from its parent, inside the window).
@(test)
test_xphase_a_link_rows_are_never_started_from_a_movement_state :: proc(t: ^testing.T) {
	for fam, fi in combo.FAMILIES {
		if fam.atk {continue}
		base := combo.build({fi}, {}, 0)
		defer delete(base)
		for id in 1 ..= i32(ATTACK_ROWS) {
			if .String_Link not_in attack_row(id).flags {continue}
			pad := t2_pad_of(id)
			for o := 1; o < len(base) + 8; o += 3 {
				s: Game_State
				init(&s)
				for i in 0 ..< o + 40 {
					rel := i < len(base) ? base[i] : Input{}
					if i == o || i == o + 1 {rel = pad}
					step(&s, {rel, {}})
					testing.expectf(t, !(s.fighters[0].state == .Attack && s.fighters[0].atk == id), "%s then row %d pad: the link row started from %v", fam.name, id, s.fighters[0].state)
				}
			}
		}
	}
}

// ---------------------------------------------------------------- (b), (c) random mixed chains

XP_Trace :: struct {
	hash: [XP_N]u64,
	st:   [2][XP_N]Fighter_State,
	sf:   [2][XP_N]i32,
	atk:  [2][XP_N]i32,
	px:   [2][XP_N]Fixed,
	pz:   [2][XP_N]Fixed,
	hits: [2]int, // hits registered by the fighter
	moves: [2]int, // attack entries
	links: [2]int,
	seen: bit_set[Fighter_State],
	end:  Game_State,
}

// Start geometry. 0 = default 4 m, 1 = 1.1 m, 2 = P2 against the +x wall (P1 1.2 m in front), 3 = the mirror of 2.
xp_init :: proc(s: ^Game_State, start: int) {
	init(s)
	switch start {
	case 1:
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 55 / 100), 0}
		s.fighters[1].pos = {FIXED_ONE * 55 / 100, 0}
	case 2:
		s.fighters[0].pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
		s.fighters[1].pos = {Fixed(ARENA_RADIUS), 0}
	case 3:
		s.fighters[0].pos = {fixed_neg(Fixed(ARENA_RADIUS)), 0}
		s.fighters[1].pos = {fixed_neg(Fixed(ARENA_RADIUS)) + GAP_STD, 0}
	}
	update_facing(s)
}

xp_mirror_start :: proc(start: int) -> int {
	switch start {
	case 2: return 3
	case 3: return 2
	}
	return start
}

// The relative pad streams of a seed (P1 convention, P2 is mirrored when played). Seeds with seed % 4 == 3 use raw random pads.
xp_streams :: proc(seed: int) -> (pads: [2][XP_N]Input) {
	rng := combo.Rng{0x9E3779B97F4A7C15 * u64(seed + 1) + 0x1234567}
	for _ in 0 ..< 4 {combo.rng_next(&rng)}
	gaps_list := [?]int{0, 0, 1, 2, 3, 5, 8}
	for k in 0 ..< 2 {
		n := 0
		if seed % 4 == 3 {
			for n < XP_N {
				r := combo.rng_next(&rng)
				p := Input{}
				if r & 1 != 0 {p += {.Right}}
				if r & 2 != 0 {p += {.Left}}
				if r & 4 != 0 {p += {.Up}}
				if r & 8 != 0 {p += {.Down}}
				if r & 16 != 0 && (r >> 8) % 3 == 0 {p += {.B1}}
				if r & 32 != 0 && (r >> 8) % 3 == 1 {p += {.B2}}
				if r & 64 != 0 && (r >> 8) % 3 == 2 {p += {.B3}}
				if r & 128 != 0 && (r >> 12) % 5 == 0 {p += {.B4}}
				hold := 1 + int((r >> 20) % 6)
				for _ in 0 ..< hold {
					if n < XP_N {
						pads[k][n] = p
						n += 1
					}
				}
			}
			continue
		}
		for n < XP_N {
			fi := combo.rng_below(&rng, combo.FAMILY_COUNT)
			for sg in combo.FAMILIES[fi].segs {
				for _ in 0 ..< sg.n {
					if n < XP_N {
						pads[k][n] = sg.inp
						n += 1
					}
				}
			}
			g := gaps_list[combo.rng_below(&rng, len(gaps_list))]
			for _ in 0 ..< g {
				if n < XP_N {n += 1} // Input{} (zero value)
			}
		}
	}
	return
}

XP_Edge :: struct {
	step: int,
	btn:  Button,
}

// One run of the real sim with both relative streams: every per-frame rule of group (b) is checked here when `t` is set.
// `snap_at` >= 0 stores the state before that step in `snap`.
xp_play :: proc(t: ^testing.T, name: string, pads: ^[2][XP_N]Input, start: int, tr: ^XP_Trace, snap_at := -1, snap: ^Game_State = nil) {
	s := &tr.end
	xp_init(s, start)
	edges: [2][dynamic]XP_Edge
	defer for &e in edges {delete(e)}
	prev_pad: [2]Input
	my_mark: [2]int
	entry_id: [2]int
	hit_entry: [2]int // entry_id of the move that registered its hit (-1 none yet)
	prev_has_hit: [2]i32
	hit_entry = {-1, -1}
	failed := false
	fail :: proc(t: ^testing.T, failed: ^bool, name: string, i: int, msg: string) {
		if !failed^ && t != nil {
			testing.expectf(t, false, "%s: step %d: %s", name, i + 1, msg)
		}
		failed^ = true
	}
	for i in 0 ..< XP_N {
		if i == snap_at && snap != nil {snap^ = s^}
		var_pads: [2]Input
		for k in 0 ..< 2 {var_pads[k] = t2_pad(k, pads[k][i])}
		before: [2]struct {
			st:  Fighter_State,
			atk: i32,
			sf:  i32,
		}
		for k in 0 ..< 2 {
			f := &s.fighters[k]
			before[k] = {f.state, f.atk, f.state_frame}
		}
		step(s, var_pads)
		if msg := check_invariants(s, i + 1); msg != "" {fail(t, &failed, name, i, msg)}
		tr.hash[i] = state_hash(s)
		for k in 0 ..< 2 {
			f := &s.fighters[k]
			tr.st[k][i], tr.sf[k][i], tr.atk[k][i], tr.px[k][i], tr.pz[k][i] = f.state, f.state_frame, f.atk, f.pos.x, f.pos.z
			tr.seen += {f.state}
			for b in ATTACK_BUTTONS {
				if (b in var_pads[k]) && !(b in prev_pad[k]) {append(&edges[k], XP_Edge{i + 1, b})}
			}
			// stuck: a timed state never outlives a generous bound (free states and the held guard have none)
			if !xp_free(f.state) && f.state != .Guard && f.state != .Bt_Neutral && f.state_frame > 300 {
				fail(t, &failed, name, i, fmt.tprintf("P%d STUCK in %v for %d frames", k + 1, f.state, f.state_frame))
			}
			if xp_entered(f) {
				tr.moves[k] += 1
				entry_id[k] += 1
				want := attack_button(f.atk)
				found: Maybe(XP_Edge)
				if attack_row(f.atk).chord != .None {
					// a chord (ADR 0028): both buttons have an edge inside buffer + chord window, at least one of them unconsumed
					all, fresh := true, false
					for b in ATTACK_BUTTONS {
						if b not_in attack_press(f.atk) {continue}
						has := false
						for e in edges[k] {
							if e.btn == b && e.step >= i + 1 - ATTACK_BUFFER_FRAMES - CHORD_WINDOW_FRAMES {
								has = true
								fresh ||= e.step > my_mark[k]
								found = e
							}
						}
						all &&= has
					}
					if !(all && fresh) {found = nil}
				} else {
					for e in edges[k] {
						if e.btn == want && e.step >= i + 1 - ATTACK_BUFFER_FRAMES && e.step > my_mark[k] {found = e}
					}
				}
				if found == nil {
					fail(t, &failed, name, i, fmt.tprintf("P%d row %d fired without a fresh press of %v (double fire or phantom)", k + 1, f.atk, want))
				} else {
					my_mark[k] = i + 1 // every press up to now is consumed
				}
				row := attack_row(f.atk)
				if before[k].st == .Attack {
					// from inside a move only a string link of THAT move (branch priority below); a plain move waits for the end
					if .String_Link in row.flags {
						tr.links[k] += 1
						if link_parent(f.atk) != before[k].atk {
							fail(t, &failed, name, i, fmt.tprintf("P%d link row %d entered from row %d (parent is %d)", k + 1, f.atk, before[k].atk, link_parent(f.atk)))
						}
						// branch priority: 1,d+3 (34) needs Down on the press frame, 1,3 (33) wins when it is not held
						if e, ok := found.?; ok && link_parent(f.atk) == 1 {
							d_held := .Down in t2_pad(k, pads[k][e.step - 1])
							if f.atk == 34 && !d_held {
								fail(t, &failed, name, i, "1,d+3 started without d held on the press frame")
							}
							if f.atk == 33 && d_held && (var_pads[k] - {.B1, .B2, .B3, .B4}) == {.Down} {
								fail(t, &failed, name, i, "1,3 started although d was held on the press frame (1,d+3 is more specific)")
							}
						}
					} else if row.chord != .None && attack_row(before[k].atk).chord == .None && before[k].sf + 1 < attack_row(before[k].atk).startup {
						// a chord REPLACES a single still in its startup (chord forgiveness, ADR 0028)
					} else if row.chord != .None && xp_window_open(attack_row(before[k].atk), before[k].sf + 2) {
						// a chord pressed inside an open link window takes the link's place (ADR 0028)
					} else if before[k].sf + 1 < attack_total(attack_row(before[k].atk)) {
						fail(t, &failed, name, i, fmt.tprintf("P%d plain row %d started inside row %d at frame %d (move not over)", k + 1, f.atk, before[k].atk, before[k].sf + 1))
					}
				} else if .String_Link in row.flags {
					fail(t, &failed, name, i, fmt.tprintf("P%d link row %d started from %v (not from its parent)", k + 1, f.atk, before[k].st))
				}
			}
			// one hit per active window: has_hit rises once per move entry
			if f.has_hit == 1 && prev_has_hit[k] == 0 {
				tr.hits[k] += 1
				if hit_entry[k] == entry_id[k] {
					fail(t, &failed, name, i, fmt.tprintf("P%d registered a second hit inside one move (row %d)", k + 1, f.atk))
				}
				hit_entry[k] = entry_id[k]
			}
			if f.has_hit == 0 && prev_has_hit[k] == 1 && f.state == .Attack && before[k].st == .Attack && before[k].atk == f.atk && f.state_frame > 0 {
				fail(t, &failed, name, i, fmt.tprintf("P%d has_hit dropped inside row %d", k + 1, f.atk))
			}
			prev_has_hit[k] = f.has_hit
			prev_pad[k] = var_pads[k]
		}
	}
}

XP_SEEDS :: 60

@(test)
test_xphase_b_random_mixed_chains_keep_every_invariant :: proc(t: ^testing.T) {
	moves, hits, links := 0, 0, 0
	seen: bit_set[Fighter_State]
	for seed in 0 ..< XP_SEEDS {
		pads := xp_streams(seed)
		tr := new(XP_Trace)
		defer free(tr)
		xp_play(t, fmt.tprintf("seed %d start %d", seed, seed % 4), &pads, seed % 4, tr)
		moves += tr.moves[0] + tr.moves[1]
		hits += tr.hits[0] + tr.hits[1]
		links += tr.links[0] + tr.links[1]
		seen += tr.seen
	}
	fmt.printfln("[xphase] (b) %d seeds x %d frames x 2 players: %d moves started, %d string links, %d hits, %d of %d states visited", XP_SEEDS, XP_N, moves, links, hits, card(seen), len(Fighter_State))
	testing.expect(t, moves > 1500 && links > 100 && hits > 100, "the random runs barely fight")
}

@(test)
test_xphase_c_same_pad_stream_twice_is_bit_identical_and_p1_p2_mirror :: proc(t: ^testing.T) {
	for seed in 0 ..< XP_SEEDS {
		pads := xp_streams(seed)
		start := seed % 4
		a, b, m := new(XP_Trace), new(XP_Trace), new(XP_Trace)
		defer {free(a); free(b); free(m)}
		xp_play(nil, "", &pads, start, a)
		xp_play(nil, "", &pads, start, b)
		for i in 0 ..< XP_N {
			if a.hash[i] != b.hash[i] {
				testing.expectf(t, false, "seed %d: the same stream gave different hashes at step %d", seed, i + 1)
				break
			}
		}
		swapped := [2][XP_N]Input{pads[1], pads[0]}
		xp_play(nil, "", &swapped, xp_mirror_start(start), m)
		// A Homing row tracks ONE side (track_left, ADR 0023; roadmap Phase 8 makes it symmetric): with a lateral offset an x-mirror is not
		// a symmetry of the game, so the comparison ends at the first step a fighter is in a Homing attack at an offset (same rule as
		// t2_mirror). ADR 0031: buffered sidesteps make this offset reachable in more random runs than before.
		stop := XP_N
		for i in 0 ..< XP_N {
			if a.pz[0][i] == a.pz[1][i] {continue}
			for k in 0 ..< 2 {
				if a.st[k][i] == .Attack && .Homing in attack_row(a.atk[k][i]).flags {stop = min(stop, i)}
			}
		}
		for k in 0 ..< 2 {
			for i in 0 ..< stop {
				j := 1 - k
				if a.st[k][i] != m.st[j][i] || a.sf[k][i] != m.sf[j][i] || a.atk[k][i] != m.atk[j][i] || a.px[k][i] != fixed_neg(m.px[j][i]) || a.pz[k][i] != m.pz[j][i] {
					testing.expectf(t, false, "seed %d: ASYMMETRY at step %d fighter %d: %v/%d/%d x%v vs %v/%d/%d x%v", seed, i + 1, k + 1, a.st[k][i], a.sf[k][i], a.atk[k][i], a.px[k][i], m.st[j][i], m.sf[j][i], m.atk[j][i], m.px[j][i])
					break
				}
			}
		}
	}
}

@(test)
test_xphase_c_rollback_from_a_random_frame_resimulates_to_the_same_hash :: proc(t: ^testing.T) {
	rng := combo.Rng{0xC0FFEE}
	for seed in 0 ..< XP_SEEDS {
		pads := xp_streams(seed)
		snap_at := 30 + combo.rng_below(&rng, XP_N - 60)
		a := new(XP_Trace)
		defer free(a)
		snap: Game_State
		xp_play(nil, "", &pads, seed % 4, a, snap_at, &snap)
		b := snap
		for i in snap_at ..< XP_N {
			var_pads: [2]Input
			for k in 0 ..< 2 {var_pads[k] = t2_pad(k, pads[k][i])}
			step(&b, var_pads)
			if state_hash(&b) != a.hash[i] {
				testing.expectf(t, false, "seed %d: resim from step %d diverged at step %d", seed, snap_at, i + 1)
				break
			}
		}
		testing.expectf(t, b == a.end, "seed %d: final state after the resim from %d differs", seed, snap_at)
	}
}

// ---------------------------------------------------------------- (d) hit level matrix, every row, every guard pose

XP_Pose :: enum {
	Guard,
	Crouch_Block,
	Crouch,
	Back_Turned,
	Bt_Crouch,
}

// What a row of `level` does to a defender in `pose`: Hit, Blocked or Whiff (ducked a High).
xp_expected :: proc(level: Hit_Level, pose: XP_Pose) -> Hit_Kind {
	switch pose {
	case .Guard:
		switch level {
		case .High, .Mid: return .Blocked
		case .Low, .Absolute: return .Hit
		}
	case .Crouch_Block:
		switch level {
		case .High: return .Whiff
		case .Mid, .Absolute: return .Hit
		case .Low: return .Blocked
		}
	case .Crouch, .Bt_Crouch:
		switch level {
		case .High: return .Whiff
		case .Mid, .Low, .Absolute: return .Hit
		}
	case .Back_Turned:
		return .Hit
	}
	return .None
}

xp_row_vs :: proc(id: i32, pose: XP_Pose) -> (kind: Hit_Kind, ok: bool) {
	s, built := t2_row(id, 0, 0)
	if !built {return .None, false}
	a := &s.fighters[0]
	d := &s.fighters[1]
	d.pos = {Fixed(ARENA_RADIUS), 0} // against the wall: a held back cannot walk out of reach of a 40 f move
	a.pos = {Fixed(ARENA_RADIUS) - GAP_STD, 0}
	update_facing(&s)
	pad: Input
	switch pose {
	case .Guard:
		enter_state(d, .Guard)
		pad = BACK
	case .Crouch_Block:
		enter_state(d, .Crouch_Block)
		pad = {.Down, .Left}
	case .Crouch:
		enter_state(d, .Crouch)
		pad = {.Down}
	case .Back_Turned:
		enter_state(d, .Bt_Neutral)
		d.face = vec2_neg(d.face)
	case .Bt_Crouch:
		enter_state(d, .Bt_Crouch)
		d.face = vec2_neg(d.face)
		pad = {.Down}
	}
	row := attack_row(id)
	kind = .Whiff
	for _ in 0 ..< int(row.startup + row.active) + 4 {
		step(&s, {{}, mirror(pad)})
		#partial switch d.state {
		case .Block_Stun:
			return .Blocked, true
		case .Hit_Stun, .Air_Hit:
			return .Hit, true
		}
	}
	return kind, true
}

@(test)
test_xphase_d_hit_level_matrix_for_every_row_against_guard_crouch_block_and_back_turned :: proc(t: ^testing.T) {
	cells := 0
	for id in 1 ..= i32(ATTACK_ROWS) {
		if !is_move_row(id) {continue}
		row := attack_row(id)
		for pose in XP_Pose {
			kind, ok := xp_row_vs(id, pose)
			testing.expectf(t, ok, "row %d: could not build the attack", id)
			want := xp_expected(row.level, pose)
			testing.expectf(t, kind == want, "row %d (%s, %v) vs %v: %v, want %v", id, row.name, row.level, pose, kind, want)
			cells += 1
		}
	}
	fmt.printfln("[xphase] (d) %d row x pose cells", cells)
	testing.expect(t, cells >= 43 * 5)
}

// ---------------------------------------------------------------- (e) the frame-advantage table

xp_cell :: proc(cells: []string, k: int) -> string {
	return k < len(cells) ? strings.trim_space(cells[k]) : ""
}

xp_int :: proc(s: string) -> (v: int, ok: bool) {
	return strconv.parse_int(s)
}

// Every row of the movement.md table equals the data (frame_advantage) and the number MEASURED here by the real sim (block and hit);
// a cell is skipped only where the doc says n/a (an earlier hit of the string decides it).
@(test)
test_xphase_e_frame_advantage_table_matches_the_data_and_the_real_sim_for_every_row :: proc(t: ^testing.T) {
	lines := strings.split_lines(MOVEMENT_DOC)
	defer delete(lines)
	seen: [ATTACK_ROWS + 1]bool
	measured := 0
	for line in lines {
		if !strings.has_prefix(line, "| ") {continue}
		cells := strings.split(line, "|")
		defer delete(cells)
		if len(cells) < 19 {continue}
		first, _, _ := strings.partition(xp_cell(cells, 1), " ")
		id64, is_id := xp_int(first)
		if !is_id || id64 < 1 || id64 > ATTACK_ROWS {continue}
		id := i32(id64)
		m := attack_row(id)
		if xp_cell(cells, 1) != m.name || m.stance != .Any {continue}
		seen[id] = true
		testing.expectf(t, xp_cell(cells, 18) == "yes", "row %d: framedata verified column is %q", id, xp_cell(cells, 18))
		testing.expect_value(t, xp_cell(cells, 3), fmt.tprintf("%v", m.level))
		want := [?]int{int(m.startup), int(m.active), int(m.recovery), int(attack_total(m)), int(m.blockstun), int(m.hitstun)}
		for w, k in want {
			v, ok := xp_int(xp_cell(cells, 4 + k))
			testing.expectf(t, ok && v == w, "row %d: table column %d is %q, data %d", id, 4 + k, xp_cell(cells, 4 + k), w)
		}
		if m.level == .Absolute {continue}
		// data columns
		ab, ok1 := xp_int(xp_cell(cells, 11))
		hb, ok2 := xp_int(xp_cell(cells, 13))
		cb, ok3 := xp_int(xp_cell(cells, 15))
		testing.expectf(t, ok1 && ab == int(frame_advantage(m, .Blocked)), "row %d: table block %q vs data %d", id, xp_cell(cells, 11), frame_advantage(m, .Blocked))
		testing.expectf(t, ok2 && hb == int(frame_advantage(m, .Hit)), "row %d: table hit %q vs data %d", id, xp_cell(cells, 13), frame_advantage(m, .Hit))
		testing.expectf(t, ok3 && cb == int(frame_advantage(m, .Hit, true)), "row %d: table CH %q vs data %d", id, xp_cell(cells, 15), frame_advantage(m, .Hit, true))
		// measured columns: re-measured here in the real sim with the notation driver of p3
		_, press := p3_script(id)
		c, n := p3_chain(id)
		script, _ := p3_script(id)
		for k in 0 ..< 2 {
			col := k == 0 ? 12 : 14
			cell := xp_cell(cells, col)
			if strings.has_prefix(cell, "n/a") {continue}
			def := k == 1 ? DEF_NONE : (m.level == .Low ? DEF_CROUCH : DEF_STAND)
			doc_v, okd := xp_int(cell)
			testing.expectf(t, okd, "row %d column %d: %q", id, col, cell)
			tr, ok := p3_run(script, def, int(press[n - 1]) + 120)
			testing.expect(t, ok)
			a_free, d_free := -1, -1
			for i in 0 ..< tr.n {
				if tr.s[i].st[0] == .Attack {a_free = i + 1}
				if tr.s[i].st[1] == .Hit_Stun || tr.s[i].st[1] == .Block_Stun {d_free = i + 1}
			}
			want_kind := k == 1 ? Hit_Kind.Hit : Hit_Kind.Blocked
			testing.expectf(t, Hit_Kind(tr.s[tr.n - 1].kind[0]) == want_kind, "row %d vs %q: last hit %v, want %v", id, def, Hit_Kind(tr.s[tr.n - 1].kind[0]), want_kind)
			testing.expectf(t, d_free - a_free == doc_v, "row %d vs %q: measured %+d, table %+d", id, def, d_free - a_free, doc_v)
			measured += 1
		}
		_ = c
	}
	rows := 0
	for id in 1 ..= ATTACK_ROWS {
		if !is_move_row(i32(id)) || attack_row(i32(id)).stance != .Any {continue} // the wake rows 5..8 have their own table (grounded.md); the stance rows 54.. are measured by p6a (ADR 0034)
		rows += 1
		testing.expectf(t, seen[id], "row %d is missing from the movement.md attack table", id)
	}
	fmt.printfln("[xphase] (e) %d move rows found in the movement.md table, %d advantage cells re-measured in the real sim", rows, measured)
	testing.expect(t, measured > 60)
}

// ---------------------------------------------------------------- (f) crossings and mixups

XP_Event :: struct {
	row:  i32,
	kind: Hit_Kind,
}

// Plays the families in order on a duel at the +x wall: each starts when P1 AND P2 are free again (no chain by accident), the
// defender holds `def_pad` (relative, P2 mirrored). Returns the rows P1 entered and the hit events.
xp_drive :: proc(fams: []string, def_pad: Input) -> (entered: [dynamic]i32, events: [dynamic]XP_Event, ok: bool) {
	s: Game_State
	xp_init(&s, 2)
	p1 := &s.fighters[0]
	p2 := &s.fighters[1]
	prev_hit: i32
	tick :: proc(s: ^Game_State, p1pad: Input, def_pad: Input, entered: ^[dynamic]i32, events: ^[dynamic]XP_Event, prev_hit: ^i32) {
		p1 := &s.fighters[0]
		step(s, {p1pad, t2_pad(1, def_pad)})
		if xp_entered(p1) {append(entered, p1.atk)}
		if p1.has_hit == 1 && prev_hit^ == 0 {append(events, XP_Event{p1.atk, Hit_Kind(p1.out_kind)})}
		prev_hit^ = p1.has_hit
	}
	ok = true
	for name in fams {
		fi := xp_fam(name)
		if fi < 0 {return entered, events, false}
		waited := 0
		far := proc(a, b: ^Fighter) -> bool {return vec2_length(vec2_sub(b.pos, a.pos)) > FIXED_ONE * 12 / 10}
		for !(xp_free(p1.state) && xp_free(p2.state) || (p2.state == .Guard && def_pad == BACK)) || p1.state == .Attack || far(p1, p2) {
			// ADR 0035: a blocked move slides the attacker back too (more so at the wall), so a real player walks back in between moves
			gap := vec2_length(vec2_sub(p2.pos, p1.pos))
			tick(&s, gap > FIXED_ONE * 11 / 10 ? Input{.Right} : Input{}, def_pad, &entered, &events, &prev_hit)
			waited += 1
			if waited > 400 {return entered, events, false}
		}
		for sg in combo.FAMILIES[fi].segs {
			for _ in 0 ..< sg.n {
				tick(&s, sg.inp, def_pad, &entered, &events, &prev_hit)
			}
		}
	}
	for _ in 0 ..< 120 {
		tick(&s, {}, def_pad, &entered, &events, &prev_hit)
	}
	return
}

@(test)
test_xphase_f_hand_into_string_into_kick_plays_every_row_in_order :: proc(t: ^testing.T) {
	seqs := [?][]string {
		{"1", "1,3,2", "f+4"},
		{"2", "2,4", "d+3"},
		{"d/f+1", "d/f+1,4", "b+3"},
		{"3", "3,1,4", "d/b+4"},
		{"1,2", "1,2,3", "d/f+3"},
		{"d/b+2", "d/b+2,2,3", "f+3"},
		{"1,3,2,1,4", "d+4", "2,1,4", "b+4"},
		{"f+2", "1,d+3", "d/f+4", "1,3,4"},
	}
	for seq in seqs {
		want: [dynamic]i32
		defer delete(want)
		for name in seq {
			c, n := xp_family_rows(name)
			testing.expectf(t, n > 0, "no rows known for %q", name)
			for k in 0 ..< n {append(&want, c[k])}
		}
		for def_pad in ([?]Input{{}, BACK}) {
			got, ev, ok := xp_drive(seq, def_pad)
			defer {delete(got); delete(ev)}
			testing.expectf(t, ok, "%v: the driver timed out waiting for both fighters to be free", seq)
			testing.expectf(t, len(got) == len(want), "%v (defender %v): entered %v, want %v", seq, def_pad, got[:], want[:])
			for k in 0 ..< min(len(got), len(want)) {
				testing.expectf(t, got[k] == want[k], "%v (defender %v): move %d is row %d, want %d", seq, def_pad, k, got[k], want[k])
			}
		}
	}
}

// Low / mid / high mixups on a guarding defender (stand guard and crouch guard): every hit of every family is blocked, hit or
// ducked exactly as the level model of p3 says, and the hits of one family after the first landed hit all connect.
@(test)
test_xphase_f_low_mid_high_mixups_on_a_guarding_defender :: proc(t: ^testing.T) {
	fams := [?][]string {
		{"d+3", "d/f+1", "1"},
		{"1,3", "d/f+1,4", "d/b+2,3"},
		{"d/f+3", "1,2,3", "d+4"},
		{"3,1,4", "2,1,4", "d/b+4"},
		{"1,3,2,1,4", "f+4", "d+1"},
		{"b+3", "d/b+2,2,3", "1,d+3"},
	}
	for seq in fams {
		for crouch in 0 ..< 2 {
			def_pad := crouch == 1 ? Input{.Down, .Left} : BACK
			got, ev, ok := xp_drive(seq, def_pad)
			defer {delete(got); delete(ev)}
			testing.expectf(t, ok, "%v: driver timed out", seq)
			want: [dynamic]XP_Event
			defer delete(want)
			for name in seq {
				c, n := xp_family_rows(name)
				exp, m := p3_expected(c, n, crouch == 1 ? DEF_CROUCH : DEF_STAND)
				for k in 0 ..< m {append(&want, XP_Event{exp[k][0], Hit_Kind(exp[k][1])})}
			}
			testing.expectf(t, len(ev) == len(want), "%v vs %s: events %v, want %v", seq, crouch == 1 ? "crouch guard" : "stand guard", ev[:], want[:])
			for k in 0 ..< min(len(ev), len(want)) {
				testing.expectf(t, ev[k] == want[k], "%v vs %s: event %d is %v, want %v", seq, crouch == 1 ? "crouch guard" : "stand guard", k, ev[k], want[k])
			}
		}
	}
}

// The states the families cannot reach by pad alone (wake-up, rolls, knockdown, back-turned, landing, stuns), placed as if just
// entered: every command row starts in each of them (after the lockout) or, for the by-design no-attack states (Back-turned,
// Air_Hit, Kd_Bounce), never starts at all, whatever the press step.
@(test)
test_xphase_a_wake_up_back_turned_and_stun_states_start_every_command_or_never_by_rule :: proc(t: ^testing.T) {
	started, never := 0, 0
	for st in Fighter_State {
		if st == .Attack {continue}
		for c in T2_CLASSES {
			want := t2_want(st, c)
			for who in 0 ..< 2 {
				first := -1
				// a no-attack state is probed only while it lasts (its first 8 steps, the press watched for 2 steps): afterwards the
				// fighter has simply moved on to a state that attacks
				limit := st in T2_NO_ATTACK ? 8 : 100
				for t0 in 1 ..= limit {
					n, row := t2_press(st, who, c.pad, t0, st == .Crouch_Dash ? 20 : 2, t0 + (st in T2_NO_ATTACK ? 2 : 12))
					if n >= 0 {
						want = t2_want(st, c, n > t0) // a press that waited for the state to end was made before the fighter was actionable (Unbufferable rows skip)
						testing.expectf(t, st not_in T2_NO_ATTACK, "%v P%d %s: a no-attack state started row %d at press step %d", st, who + 1, c.name, row, t0)
						testing.expectf(t, row == want, "%v P%d %s: started row %d, the table says %d", st, who + 1, c.name, row, want)
						first = n
						break
					}
				}
				if st in T2_NO_ATTACK {
					never += 1
				} else {
					testing.expectf(t, first > 0, "%v P%d %s never starts within 100 press steps (STUCK)", st, who + 1, c.name)
					started += 1
				}
			}
		}
	}
	fmt.printfln("[xphase] (a) placed states: %d state x command cells start the right row, %d no-attack cells never start", started, never)
}

// ADR 0031: the 60 random mixed chains now fire buffered movement out of attack and stun recoveries; this proves the fuzz really reaches it
// (otherwise the invariants / mirror / rollback tests above would prove nothing about the new rule), and that it never starts a move twice.
@(test)
test_xphase_ctrl_random_chains_fire_buffered_movement_out_of_recoveries :: proc(t: ^testing.T) {
	fired := 0
	from: [Fighter_State]int
	for seed in 0 ..< XP_SEEDS {
		pads := xp_streams(seed)
		tr := new(XP_Trace)
		defer free(tr)
		xp_play(t, fmt.tprintf("seed %d start %d", seed, seed % 4), &pads, seed % 4, tr)
		for k in 0 ..< 2 {
			for i in 1 ..< XP_N {
				a, b := tr.st[k][i - 1], tr.st[k][i]
				if (a == .Attack || a == .Hit_Stun || a == .Block_Stun) && (b == .Dash_F || b == .Backdash || b == .Sidestep || b == .Pre_Jump) && tr.sf[k][i] == 0 {
					fired += 1
					from[a] += 1
				}
			}
		}
	}
	fmt.printfln("[xphase] (ctrl) %d buffered movements fired out of a recovery in the random chains (Attack %d, Hit_Stun %d, Block_Stun %d)", fired, from[.Attack], from[.Hit_Stun], from[.Block_Stun])
	testing.expect(t, fired > 15 && from[.Attack] > 0 && from[.Hit_Stun] > 0, "the random chains barely reach the buffered movement")
}
