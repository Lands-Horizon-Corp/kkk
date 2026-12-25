// Dev tooling (not game code): the ATTACK half of the transition audit (ADR 0022). Drives the real sim:
//  (a) attack-in  : every state x every attack input class -> first accepting press step, buffer depth, LOST PRESS / PHANTOM;
//  (b) attack-out : every move row (and string link row) x phase x movement class -> cancels, end-of-move exit state, buffered taps;
//  (c) stun-out   : Hit_Stun / Block_Stun exits with every held key;
//  (d) string link edges: which press step links, buffers, or starts a fresh move.
// `make transitions` writes the result to docs/systems/transitions-attacks.md. Modes: attacks | attacks-summary.
package transitions

import "core:fmt"
import "core:strings"
import sim "../../src/sim"

ACls :: struct {
	name: string,
	pad:  Input,
	btn:  sim.Button,
	dir:  sim.Cmd_Dir,
	chord: sim.Chord, // Phase 4: both buttons of the pad are pressed on one frame
}

ACLASSES := [?]ACls {
	{"1", B1, .B1, .Neutral, .None},
	{"2", B2, .B2, .Neutral, .None},
	{"f+2", F | B2, .B2, .F, .None},
	{"f+1", F | B1, .B1, .F, .None}, // no f+1 row: the neutral jab with f held (a running / walking jab)
	{"b+1", B | B1, .B1, .B, .None},
	{"b+2", B | B2, .B2, .B, .None},
	{"d+1", D | B1, .B1, .D, .None},
	{"d/f+1", D | F | B1, .B1, .DF, .None},
	{"d/f+2", D | F | B2, .B2, .DF, .None},
	{"d/b+2", D | B | B2, .B2, .DB, .None},
	{"3", B3, .B3, .Neutral, .None},
	{"4", B4, .B4, .Neutral, .None},
	{"f+3", F | B3, .B3, .F, .None}, // Phase 2 leg moves (ADR 0023)
	{"f+4", F | B4, .B4, .F, .None},
	{"b+3", B | B3, .B3, .B, .None},
	{"b+4", B | B4, .B4, .B, .None},
	{"d+3", D | B3, .B3, .D, .None},
	{"d+4", D | B4, .B4, .D, .None},
	{"d/f+3", D | F | B3, .B3, .DF, .None},
	{"d/f+4", D | F | B4, .B4, .DF, .None},
	{"d/b+4", D | B | B4, .B4, .DB, .None},
	{"d/b+3", D | B | B3, .B3, .DB, .None}, // the graybox Absolute (row 20)
	{"1+2", B1 | B2, .B1, .Neutral, .Hands}, // Phase 4 chords (ADR 0028)
	{"f+1+2", F | B1 | B2, .B1, .F, .Hands},
	{"d/f+1+2", D | F | B1 | B2, .B1, .DF, .Hands},
	{"b+1+2", B | B1 | B2, .B1, .B, .Hands},
	{"3+4", B3 | B4, .B3, .Neutral, .Legs},
	{"d+3+4", D | B3 | B4, .B3, .D, .Legs},
}

// Number of attack entries of a trace from step `from` (an entry = state Attack at state_frame 0, or a new row), the first one.
attack_entries :: proc(t: ^Trace, from: int) -> (first: int, row: i32, count: int) {
	first = -1
	for n in max(from, 1) ..= t.n {
		if t.st[n] == .Attack && t.sf[n] == 0 && (t.st[n - 1] != .Attack || t.atk[n] != t.atk[n - 1]) {
			count += 1
			if first < 0 {first, row = n, t.atk[n]}
		}
	}
	return
}

In_Cell :: struct {
	e:      int, // first press step accepted with latency 0 (-1 = none within SCAN_MAX)
	k:      int, // deepest buffer proven: presses 1..k steps before E all start the move at E (max 4 probed; 5 = beyond the buffer)
	lost:   int, // presses within the 4 f buffer before E that never fire at E
	late:   int,
	l1:     int, // latency of a tap at step 1 (-1 = never)
	buf5:   bool, // a press 5 steps before E still fires (buffer longer than 4)
	phantom: bool,
	wrong:  bool,
}

bt_states :: bit_set[State]{.Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch}
in_cells: [State][len(ACLASSES)]In_Cell
in_ok: [State]bool

pad_of :: proc(id: i32) -> Input {
	row := sim.attack_row(id)
	p := sim.attack_press(id)
	switch row.dir {
	case .Neutral:
	case .F: p += F
	case .B: p += B
	case .D: p += D
	case .DF: p += D | F
	case .DB: p += D | B
	}
	return p
}

// The pad of the follow-up press into link row `to` of row `parent`: its button plus the direction of the branch.
link_pad_of :: proc(parent, to: i32) -> Input {
	p := Input{sim.attack_row(to).button}
	for k in 0 ..< sim.MAX_BRANCHES {
		b := sim.row_branch(sim.attack_row(parent), k)
		if b.to != to {continue}
		switch b.dir {
		case .Neutral:
		case .F: p += F
		case .B: p += B
		case .D: p += D
		case .DF: p += D | F
		case .DB: p += D | B
		}
	}
	return p
}

probe_attack_in :: proc(st: State) {
	snaps: [2]Game
	holds: [2]Input
	for who in 0 ..< 2 {
		ok: bool
		snaps[who], holds[who], ok = build(st, who)
		if !ok {return}
	}
	in_ok[st] = true
	// ADR 0034: a Rising window accepts an attack press at once, so every state is probed with the same 2 f tap
	padn := 2
	tr := new(Trace)
	defer free(tr)
	for c, ci in ACLASSES {
		cell := &in_cells[st][ci]
		cell.e = -1
		want := c.chord != .None ? sim.chord_for_command(c.chord, c.dir) : sim.move_for_command(c.btn, c.dir, st == .Rising ? .Rising : .Any)
		pr: [2]^Trace
		for who in 0 ..< 2 {
			pr[who] = new(Trace)
			p := Plan{kind = .Pad, t0 = 1, hold = holds[who], pad = c.pad}
			run(pr[who], snaps[who], who, &p, N_STEPS)
		}
		compare(pr[0], pr[1], st, fmt.aprintf("attack %s", c.name))
		scan_flags(pr[0], st, fmt.aprintf("attack %s", c.name))
		first, row, count := attack_entries(pr[0], 1)
		cell.l1 = first < 0 ? -1 : first - 1
		if count > 1 {
			cell.phantom = true
			flag("PHANTOM", st, "%s: one press started %d attacks", c.name, count)
		}
		if first >= 0 && row != want {
			cell.wrong = true
			flag("PHANTOM", st, "%s: started row %d, expected %d", c.name, row, want)
		}
		free(pr[0])
		free(pr[1])
		for t0 in 1 ..= SCAN_MAX {
			p := Plan{kind = .Pad, t0 = t0, hold = holds[0], pad = c.pad, padn = padn}
			run(tr, snaps[0], 0, &p, min(N_STEPS, t0 + 16))
			n, _, _ := attack_entries(tr, t0)
			if n == t0 {
				cell.e = t0
				break
			}
		}
		if cell.e < 0 {
			// back-turned fighters have no normals (roadmap Phase 6 back-turned kit), by design
			if st in FREE_STATES && !(st in bt_states) {flag("BLOCKS ATTACK", st, "%s never starts a move (held key / free state)", c.name)}
			continue
		}
		ok_run := true
		for k in 1 ..= 5 {
			t0 := cell.e - k
			if t0 < 1 {break}
			p := Plan{kind = .Pad, t0 = t0, hold = holds[0], pad = c.pad, padn = padn}
			run(tr, snaps[0], 0, &p, min(N_STEPS, cell.e + 8))
			n, _, _ := attack_entries(tr, t0)
			honoured := n >= 0 && n <= cell.e
			// the f of f+<button> pressed after CROUCH_DASH_CHAIN_FRAME is the CD>Dash_F cancel (a double-tap of f), not a lost press
			if !honoured && st == .Crouch_Dash && tr.st[min(t0 + 1, tr.n)] == .Dash_F {honoured = true}
			if k <= 4 {
				if honoured && ok_run {cell.k = k} else {ok_run = false}
				if !honoured {
					cell.lost += 1
				}
			} else {
				cell.buf5 = honoured
			}
		}
		if cell.lost > 0 {
			flag("LOST PRESS", st, "%s: %d of the presses 1-%d steps before the first accepting step %d never fire", c.name, cell.lost, min(4, cell.e - 1), cell.e)
		}
	}
}

// ---------------------------------------------------------------- attack-out

// Real-sim builder: fighter `who` in Attack with row `id` at state_frame `sf` (opponent idle 4 m away: the move whiffs).
build_row :: proc(id: i32, who: int, sf: int) -> (g: Game, ok: bool) {
	row := sim.attack_row(id)
	s: Game
	sim.init(&s)
	me := &s.fighters[who]
	if .String_Link in row.flags {
		chain: [8]i32 // the rows from `id` back to the first move
		n := 0
		cur := id
		for (cur != 0 && .String_Link in sim.attack_row(cur).flags && n < len(chain)) {
			chain[n] = cur
			n += 1
			cur = sim.link_parent(cur)
		}
		step_with(&s, who, pad_of(cur), {})
		if me.state != .Attack || me.atk != cur {return}
		for k := n - 1; k >= 0; k -= 1 {
			target := chain[k]
			pad := link_pad_of(sim.link_parent(target), target)
			for _ in 0 ..< sim.CHORD_WINDOW_FRAMES + 1 {
				step_with(&s, who, {}, {}) // a follow-up press must be more than a chord window after the previous press (ADR 0028)
			}
			for _ in 0 ..< 40 {
				if me.state == .Attack && me.atk == target {break}
				step_with(&s, who, pad, {})
				if me.state == .Attack && me.atk == target {break}
				step_with(&s, who, {}, {})
			}
		}
		if me.state != .Attack || me.atk != id || me.state_frame != 0 {return}
	} else {
		// ADR 0034: a stance row (WS / FC) is pressed out of a held full crouch (8 f pending + 11 f full + margin)
		if row.stance != .Any {
			for _ in 0 ..< 30 {
				step_with(&s, who, D, {})
			}
		}
		step_with(&s, who, pad_of(id), {})
		if me.state != .Attack || me.atk != id {return}
	}
	for _ in 0 ..< sf {
		step_with(&s, who, {}, {})
	}
	if me.state != .Attack || me.atk != id || int(me.state_frame) != sf {return}
	return s, true
}

Out_Cell :: struct {
	cancel:  string, // state a movement class cancelled the move into (empty = none)
	held:    State, // state at the exit step with the key held the whole move
	held_n:  int,
	last6:   State, // the exit state when the class is pressed 6 steps before the end and held
	tap6:    string, // result of a 2-step tap 6 steps before the end ("-" = lost)
}

Subject :: struct {
	name:   string,
	row:    i32, // 0 = a stun
	stun:   State,
	crouch: bool,
}

out_text: strings.Builder

first_exit :: proc(t: ^Trace, st: State, from := 1) -> int {
	for n in from ..= t.n {
		if t.st[n] != st {return n}
	}
	return -1
}

probe_out :: proc(sub: Subject, b: ^strings.Builder) {
	subst: State = sub.row != 0 ? .Attack : sub.stun
	total: int
	if sub.row != 0 {
		total = int(sim.attack_total(sim.attack_row(sub.row)))
	} else {
		sn, _, ok := build(sub.stun, 0)
		if !ok {return}
		total = int(sn.fighters[0].stun_len)
	}
	// phases: state_frame of the snapshot
	phases := [?]int{0, max(total - 7, 1), total - 1}
	fmt.sbprintf(b, "### %s (%d f)\n\n", sub.name, total)
	fmt.sbprintf(b, "| Input | Cancels during the move | Held from the start: state at the exit step | Pressed 6 f before the end and held | 2 f tap 6 f before the end |\n| --- | --- | --- | --- | --- |\n")
	tr0 := new(Trace)
	tr1 := new(Trace)
	base := new(Trace)
	defer {free(tr0); free(tr1); free(base)}
	for ci in 1 ..= 13 { // the movement classes of CLASSES (none excluded)
		c := CLASSES[ci]
		cell: Out_Cell
		cell.held, cell.last6 = .Neutral, .Neutral
		cell.tap6 = "-"
		for pi in 0 ..< len(phases) {
			sf := phases[pi]
			snaps: [2]Game
			okk := true
			for who in 0 ..< 2 {
				ok: bool
				if sub.row != 0 {
					snaps[who], ok = build_row(sub.row, who, sf)
				} else {
					sn, _, ok2 := build(sub.stun, who)
					ok = ok2
					snaps[who] = sn
					for _ in 0 ..< sf {step_with(&snaps[who], who, {}, {})}
				}
				if !ok {okk = false}
			}
			if !okk {
				flag("RECIPE", subst, "%s phase %d not reachable", sub.name, sf)
				continue
			}
			pb := Plan{kind = .Hold}
			run(base, snaps[0], 0, &pb, 140)
			ex := first_exit(base, subst)
			if ex < 0 {
				flag("STUCK", subst, "%s phase %d: no exit in 140 steps", sub.name, sf)
				continue
			}
			p0 := Plan{kind = .Press, cls = ci, t0 = 1}
			for who in 0 ..< 2 {
				run(who == 0 ? tr0 : tr1, snaps[who], who, &p0, 140)
			}
			compare(tr0, tr1, subst, fmt.aprintf("%s phase %d press %s", sub.name, sf, c.name))
			// a `d` pressed late waits out the 8 f crouch pending window (movement.md section 3): one Neutral step by design
			if !(pi == 1 && c.name == "d") {
				scan_flags(tr0, subst, fmt.aprintf("%s phase %d press %s", sub.name, sf, c.name))
			}
			pe := first_exit(tr0, subst)
			if pe >= 0 && pe < ex && cell.cancel == "" {
				cell.cancel = fmt.aprintf("%v (phase %d, step %d)", tr0.st[pe], sf, pe)
			}
			if pi == 0 && pe >= 0 {
				cell.held, cell.held_n = tr0.st[pe], pe
			}
			if pi == 1 {
				if pe >= 0 {cell.last6 = tr0.st[pe]}
				pt := Plan{kind = .Tap, cls = ci, t0 = 1}
				run(tr1, snaps[0], 0, &pt, 140)
				r := reaction(tr1, base, 1, 1 + c.last)
				if r.ok {cell.tap6 = fmt.aprintf("%v (step %d, exit %d)", r.to, r.at, ex)}
			}
		}
		can := cell.cancel == "" ? "-" : cell.cancel
		fmt.sbprintf(b, "| %s | %s | %v | %v | %s |\n", c.name, can, cell.held, cell.last6, cell.tap6)
		if cell.cancel != "" {flag("CANCELS", subst, "%s: %s cancels into %s", sub.name, c.name, cell.cancel)}
	}
	fmt.sbprintf(b, "\n")
}

// ---------------------------------------------------------------- string link edges

probe_link_edges :: proc(parent: i32, br: sim.Branch, b: ^strings.Builder) {
	row := sim.attack_row(parent)
	link := sim.attack_row(br.to)
	link_pad := link_pad_of(parent, br.to)
	total := int(sim.attack_total(row))
	g, ok := build_row(parent, 0, 0)
	if !ok {
		flag("RECIPE", .Attack, "link parent %d not reachable", parent)
		return
	}
	fmt.sbprintf(b, "### %s then %s (window Tekken frames %d..%d, parent %d f)\n\n", row.name, link.name, br.from, br.until, total)
	fmt.sbprintf(b, "| Press steps (button %v tapped 2 f) | Result | Move starts at step |\n| --- | --- | --- |\n", link.button)
	tr := new(Trace)
	defer free(tr)
	Key :: struct {
		kind: int, // 0 none, 1 link at L0, 2 link buffered, 3 fresh move
		row:  i32,
	}
	prev := Key{-1, 0}
	lo, hi, n_lo, n_hi := 0, 0, 0, 0
	emit :: proc(b: ^strings.Builder, k: Key, lo, hi, n_lo, n_hi: int) {
		if lo == 0 {return}
		what: string
		switch k.kind {
		case 0: what = "nothing (never starts)"
		case 1: what = "link on the press step"
		case 2: what = "link, buffered to the window"
		case 3: what = fmt.aprintf("fresh move row %d after the move ends", k.row)
		}
		fmt.sbprintf(b, "| %d..%d | %s | %d..%d |\n", lo, hi, what, n_lo, n_hi)
	}
	for t in 1 ..= total + 8 {
		p := Plan{kind = .Pad, t0 = t, hold = {}, pad = link_pad}
		run(tr, g, 0, &p, min(N_STEPS, total + 20))
		first, r, _ := attack_entries(tr, t)
		k: Key
		switch {
		case first < 0: k = {0, 0}
		case r == br.to && first == t: k = {1, r}
		case r == br.to: k = {2, r}
		case: k = {3, r}
		}
		if k != prev {
			emit(b, prev, lo, hi, n_lo, n_hi)
			prev, lo, n_lo = k, t, first
		}
		hi, n_hi = t, first
	}
	emit(b, prev, lo, hi, n_lo, n_hi)
	fmt.sbprintf(b, "\n")
}

// ---------------------------------------------------------------- output

cell_in :: proc(c: In_Cell) -> string {
	if c.e < 0 {return "-"}
	s := c.e == 1 ? "1" : fmt.aprintf("%d/b%d", c.e, c.k)
	if c.lost > 0 {s = strings.concatenate({s, "!"})}
	if c.wrong || c.phantom {s = strings.concatenate({s, "?"})}
	return s
}

attack_main :: proc(summary: bool) {
	for st in State {
		if st == .Attack {continue}
		probe_attack_in(st)
	}
	out := strings.builder_make()
	w :: proc(b: ^strings.Builder, format: string, args: ..any) {
		fmt.sbprintf(b, format, ..args)
	}
	w(&out, "## Attack-in: every state x every attack class\n\n")
	w(&out, "Cell = the first press step that starts the move with latency 0 (`1` = the step right after entry, i.e. a free state), then `/bK` = the deepest buffer proven (a press up to K steps before that step still starts the move at it; the sim buffer is 4). `!` = a LOST PRESS (a press inside the 4 f buffer that never fires), `?` = PHANTOM / wrong row, `-` = never accepted within 80 steps. P1 and P2 are probed separately and compared (ASYMMETRY). The press is a 2 f tap of the class pad (direction + button) from step 1 on, replacing the state's baseline key.\n\n")
	hdr := strings.builder_make()
	w(&hdr, "| State |")
	for c in ACLASSES {w(&hdr, " %s |", c.name)}
	w(&hdr, "\n| --- |")
	for _ in ACLASSES {w(&hdr, " --- |")}
	w(&hdr, "\n")
	table := strings.to_string(hdr)
	w(&out, "%s", table)
	for st in State {
		if st == .Attack {
			w(&out, "| Attack | see attack-out |")
			for _ in 1 ..< len(ACLASSES) {w(&out, " |")}
			w(&out, "\n")
			continue
		}
		if !in_ok[st] {
			w(&out, "| %v | n/a |", st)
			for _ in 1 ..< len(ACLASSES) {w(&out, " |")}
			w(&out, "\n")
			continue
		}
		w(&out, "| %v |", st)
		for _, ci in ACLASSES {w(&out, " %s |", cell_in(in_cells[st][ci]))}
		w(&out, "\n")
	}
	w(&out, "\n")
	if !summary {
		// attack-out
		w(&out, "## Attack-out: every move row\n\n")
		w(&out, "The fighter is in Attack (row N, whiffing, the opponent idle 4 m away) at three phases (start, 6 f before the end, last frame). Each movement class is pressed on the next step and HELD (`Press`) or tapped for 2 f (`Tap`). **Cancels** = the move was left before its own end (there is no cancel row out of Attack: it must stay `-`). **Held from the start** = the state at the exit step when the key is held for the whole move (`recover_free`: no dead Neutral frame). **Pressed 6 f before the end** = same with the class pressed late. **2 f tap** = a tap that ends before the exit: `-` means the press is lost, a state means it was remembered (a double tap whose second press, or a single Up press, is at most `MOVE_BUFFER_FRAMES` 8 steps before the exit fires on the exit step, ADR 0031; the crouch dash motion is never buffered out of a recovery).\n\n")
		rows := sim.ATTACKS
		for r in rows {
			if !sim.is_move_row(r.id) {continue}
			probe_out({name = r.name, row = r.id}, &out)
		}
		w(&out, "## Stun-out: Hit_Stun and Block_Stun\n\n")
		for st in ([?]State{.Hit_Stun, .Block_Stun}) {
			probe_out({name = fmt.aprintf("%v (jab, 1.0 m recipe)", st), stun = st}, &out)
		}
		w(&out, "## String link edges\n\n")
		w(&out, "The first move is started on step 0; the follow-up button is tapped on step N (steps count after the first move's entry; Tekken frame = step + 1).\n\n")
		for r in rows {
			for k in 0 ..< sim.MAX_BRANCHES {
				if br := sim.row_branch(r, k); br.to != 0 {probe_link_edges(r.id, br, &out)}
			}
		}
	}
	// findings
	w(&out, "## Attack findings (flags)\n\n")
	kinds := [?]string{"RECIPE", "STUCK", "DEAD FRAME", "FLICKER", "ASYMMETRY", "LOST PRESS", "PHANTOM", "BLOCKS ATTACK", "CANCELS"}
	if len(flags) == 0 {
		w(&out, "No LOST PRESS, PHANTOM, BLOCKS ATTACK, DEAD FRAME, FLICKER, STUCK, ASYMMETRY or RECIPE flags in the attack probes.\n")
	} else {
		w(&out, "| Flag | State | Detail |\n| --- | --- | --- |\n")
		for kind in kinds {
			for fl in flags {
				if fl.kind == kind {w(&out, "| %s | %v | %s |\n", fl.kind, fl.state, fl.text)}
			}
		}
	}
	fmt.println(strings.trim_right_space(strings.to_string(out)))
}
