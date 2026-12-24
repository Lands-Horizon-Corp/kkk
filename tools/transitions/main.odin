// Dev tooling (not game code): the transition audit. Drives the REAL sim (src/sim) and builds the matrix
// "every Fighter_State x every input class -> target state, kind (cancel / buffer / hold-only / ignore), latency",
// plus the per-state duration, the lockout length and the flags DEAD FRAME, FLICKER, STUCK, ASYMMETRY.
// `make transitions` (scripts/transitions.py) writes the full matrix to docs/systems/transitions.md and a summary to
// docs/systems/movement.md. Usage: transitions full | summary. Nothing here is hand-typed except the recipes (how to
// reach each state through the real step) and the input classes.
package transitions

import "core:fmt"
import "core:os"
import "core:strings"
import sim "../../src/sim"

Fixed :: sim.Fixed
Input :: sim.Input
State :: sim.Fighter_State
Game :: sim.Game_State
Vec2 :: sim.Vec2

N_STEPS :: 130 // probe length after the snapshot
LONG_STEPS :: 700 // idle / stuck runs
SCAN_MAX :: 80 // latest press step scanned for the first eligible frame
TAP_HOLD :: 2 // a "tap" is down for this many steps

// ---- relative inputs (P1 convention: f = Right; fighter 1 swaps Left / Right) ----
F :: Input{.Right}
B :: Input{.Left}
U :: Input{.Up}
D :: Input{.Down}
B1 :: Input{.B1}
B2 :: Input{.B2}
B3 :: Input{.B3}
B4 :: Input{.B4}

abs_in :: proc(idx: int, rel: Input) -> Input {
	if idx == 0 {return rel}
	r := rel - {.Left, .Right}
	if .Left in rel {r += {.Right}}
	if .Right in rel {r += {.Left}}
	return r
}

// ---- input classes ----
Cls :: struct {
	name: string,
	seq:  [6]Input,
	n:    int, // steps of the sequence; the last one is held for "press"
	last: int, // index of the final press step (the step whose edge decides; latency is counted from it)
}

CLASSES := [?]Cls {
	{"none", {}, 1, 0},
	{"f", {F, {}, {}, {}, {}, {}}, 1, 0},
	{"b", {B, {}, {}, {}, {}, {}}, 1, 0},
	{"u", {U, {}, {}, {}, {}, {}}, 1, 0},
	{"d", {D, {}, {}, {}, {}, {}}, 1, 0},
	{"u/f", {U | F, {}, {}, {}, {}, {}}, 1, 0},
	{"u/b", {U | B, {}, {}, {}, {}, {}}, 1, 0},
	{"d/f", {D | F, {}, {}, {}, {}, {}}, 1, 0},
	{"d/b", {D | B, {}, {}, {}, {}, {}}, 1, 0},
	{"u,u", {{}, U, {}, U, {}, {}}, 4, 3},
	{"d,d", {{}, D, {}, D, {}, {}}, 4, 3},
	{"f,f", {{}, F, {}, F, {}, {}}, 4, 3},
	{"b,b", {{}, B, {}, B, {}, {}}, 4, 3},
	{"f,n,d,d/f", {{}, F, {}, D, D | F, {}}, 5, 4},
	{"1", {B1, {}, {}, {}, {}, {}}, 1, 0},
	{"2", {B2, {}, {}, {}, {}, {}}, 1, 0},
	{"3", {B3, {}, {}, {}, {}, {}}, 1, 0},
	{"4", {B4, {}, {}, {}, {}, {}}, 1, 0},
	{"1+2", {B1 | B2, {}, {}, {}, {}, {}}, 1, 0},
	{"3+4", {B3 | B4, {}, {}, {}, {}, {}}, 1, 0},
	{"d+1", {D | B1, {}, {}, {}, {}, {}}, 1, 0},
	{"f+3+4", {F | B3 | B4, {}, {}, {}, {}, {}}, 1, 0},
}

// ---- recipes: how the real sim reaches each state ----
Seg :: struct {
	inp: Input,
	n:   int,
}

Setup :: enum {
	Plain, // P1 at -2, P2 at +2 (distance 4)
	Close, // 0.9 m apart
	Wall, // acting fighter against the arena wall, opponent 0.9 m in front
	Knock, // force_knockdown(orient)
	Bt, // opponent on a circle behind the acting fighter (bt_deg from its facing)
}

Recipe :: struct {
	setup:  Setup,
	orient: State, // Knock: the grounded orientation
	wait:   State, // idle until the acting fighter is in this state (.Neutral = no wait)
	pre:    [6]Seg, // then these inputs, in order (n == 0 ends the list)
	tail:   Input, // then this input until the target state is entered
	hold:   Input, // baseline after the snapshot (what keeps the state going; {} for timed states)
	opp:    [3]Seg, // the other fighter's inputs from the first step on
}

idle :: proc(n: int) -> Seg {return {{}, n}}

recipe_of :: proc(st: State) -> (r: Recipe) {
	#partial switch st {
	case .Neutral:
	case .Walk_F: r.tail, r.hold = F, F
	case .Walk_B: r.tail, r.hold = B, B
	case .Sidestep: r.pre = {{U, 1}, {{}, 1}, {U, 1}, {}, {}, {}}
	case .Sidewalk: r.pre = {{U, 1}, {{}, 1}, {U, 1}, {}, {}, {}}; r.tail, r.hold = U, U
	case .Dash_F: r.pre = {{F, 1}, {{}, 1}, {F, 1}, {}, {}, {}}
	case .Run: r.pre = {{F, 1}, {{}, 1}, {F, 1}, {}, {}, {}}; r.tail, r.hold = F, F
	case .Backdash: r.pre = {{B, 1}, {{}, 1}, {B, 1}, {}, {}, {}}
	case .Crouch: r.tail, r.hold = D, D
	case .Pre_Jump, .Jump, .Landing: r.pre = {{U, 1}, {}, {}, {}, {}, {}}
	case .Crouch_Block: r.tail, r.hold = D | B, D | B
	case .Rising: r.pre = {{D, 26}, {}, {}, {}, {}, {}}
	case .Guard: r.pre = {{D, 10}, {}, {}, {}, {}, {}}; r.tail = B
	case .Attack: r.pre = {{B1, 1}, {}, {}, {}, {}, {}}
	case .Hit_Stun: r.setup = .Close; r.opp = {{B1, 1}, {}, {}}
	case .Block_Stun: r.setup = .Wall; r.tail, r.hold = B, B; r.opp = {{B1, 1}, {}, {}}
	case .Air_Hit, .Kd_Bounce: r.setup, r.orient = .Knock, .FUFT
	case .FUFA, .FDFT, .FUFT, .FDFA: r.setup, r.orient = .Knock, st
	case .Wake_Stand: r.setup, r.orient = .Knock, .FUFT
	case .Wake_Crouch: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{D, 1}, {}, {}, {}, {}, {}}
	case .Roll_F: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{F, 1}, {}, {}, {}, {}, {}}
	case .Roll_B: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{B, 1}, {}, {}, {}, {}, {}}
	case .Roll_FL: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{U | F, 1}, {}, {}, {}, {}, {}}
	case .Roll_FR: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{D | F, 1}, {}, {}, {}, {}, {}}
	case .Side_Roll_L: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{U, 1}, {}, {}, {}, {}, {}}
	case .Side_Roll_R: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{D | B1, 1}, {}, {}, {}, {}, {}}
	case .Wake_Backdash: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{B, 1}, {{}, 1}, {B, 10}, {}, {}, {}}
	case .Tech_Roll_L: r.setup, r.orient, r.wait = .Knock, .FUFT, .Kd_Bounce; r.pre = {{B1, 1}, {}, {}, {}, {}, {}}
	case .Tech_Roll_R: r.setup, r.orient, r.wait = .Knock, .FUFT, .Kd_Bounce; r.pre = {{B3, 1}, {}, {}, {}, {}, {}}
	case .Quick_Back_Roll: r.setup, r.orient, r.wait = .Knock, .FUFT, .Kd_Bounce; r.pre = {{B, 1}, {}, {}, {}, {}, {}}
	case .Quick_Stand: r.setup, r.orient, r.wait = .Knock, .FUFT, .Kd_Bounce; r.pre = {{U, 1}, {}, {}, {}, {}, {}}
	case .Wake_Low_Kick: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{B3, 1}, {}, {}, {}, {}, {}}
	case .Wake_Mid_Kick: r.setup, r.orient, r.wait = .Knock, .FUFT, .FUFT; r.pre = {{B4, 1}, {}, {}, {}, {}, {}}
	case .Toe_Kick: r.setup, r.orient, r.wait = .Knock, .FUFA, .FUFA; r.pre = {{D | B3, 1}, {}, {}, {}, {}, {}}
	case .Spring_Kick: r.setup, r.orient, r.wait = .Knock, .FUFA, .FUFA; r.pre = {{F | B3 | B4, 1}, {}, {}, {}, {}, {}}
	case .Crouch_Walk: r.tail, r.hold = D | F, D | F
	case .Crouch_Dash: r.pre = {{F, 1}, {{}, 1}, {D, 1}, {D | F, 1}, {}, {}}
	case .Bt_Neutral: r.setup = .Bt
	case .Bt_Walk_Away: r.setup = .Bt; r.pre = {{{}, 1}, {}, {}, {}, {}, {}}; r.tail, r.hold = F, F
	case .Bt_Turn: r.setup = .Bt; r.tail = B
	case .Bt_Crouch: r.setup = .Bt; r.tail, r.hold = D, D
	}
	return
}

fx :: proc(v: f64) -> Fixed {
	return Fixed(i64(v * f64(sim.FIXED_ONE) + (v < 0 ? -0.5 : 0.5)))
}

step_with :: proc(s: ^Game, who: int, mine, theirs: Input) {
	in2: [2]Input
	in2[who] = abs_in(who, mine)
	in2[1 - who] = abs_in(1 - who, theirs)
	sim.step(s, in2)
}

// Builds the snapshot: the acting fighter `who` has just entered `target` (state_frame 0, the entry step).
build :: proc(target: State, who: int) -> (snap: Game, hold: Input, ok: bool) {
	r := recipe_of(target)
	s: Game
	sim.init(&s)
	sgn: Fixed = who == 0 ? 1 : -1
	me, ot := &s.fighters[who], &s.fighters[1 - who]
	place :: proc(me, ot: ^sim.Fighter, sgn: Fixed, mx, ox: f64) {
		me.pos = {fx(mx) * sgn, 0}
		ot.pos = {fx(ox) * sgn, 0}
		toward := sim.vec2_normalize(sim.vec2_sub(ot.pos, me.pos))
		me.face = toward
		ot.face = sim.vec2_neg(toward)
	}
	switch r.setup {
	case .Plain:
	case .Close: place(me, ot, sgn, -0.45, 0.45)
	case .Wall: place(me, ot, sgn, -7.9, -7.0)
	case .Knock:
		sim.force_knockdown(&s, who, r.orient)
		me.kd_stay = sim.GROUNDED_MAX_FRAMES
	case .Bt:
		// the opponent on a circle of radius 3 at 150 degrees from the facing (behind the acting fighter)
		me.pos = {fx(-2) * sgn, 0}
		me.face = {sim.FIXED_ONE * sgn, 0}
		ot.pos = {me.pos.x + fx(3 * -0.8660254) * sgn, fx(3 * 0.5)}
		ot.face = sim.vec2_normalize(sim.vec2_sub(me.pos, ot.pos))
	}
	oi := 0
	oleft := r.opp[0].n
	next_opp :: proc(r: ^Recipe, oi: ^int, oleft: ^int) -> Input {
		if oi^ >= len(r.opp) {return {}}
		inp := r.opp[oi^].inp
		oleft^ -= 1
		if oleft^ <= 0 {
			oi^ += 1
			if oi^ < len(r.opp) {oleft^ = r.opp[oi^].n}
		}
		return inp
	}
	steps := 0
	stepper :: proc(s: ^Game, who: int, mine: Input, r: ^Recipe, oi: ^int, oleft: ^int, n: ^int) {
		step_with(s, who, mine, next_opp(r, oi, oleft))
		n^ += 1
	}
	if r.wait != .Neutral {
		for me.state != r.wait && steps < 300 {
			stepper(&s, who, {}, &r, &oi, &oleft, &steps)
		}
		if me.state != r.wait {return}
		if me.state == target {return s, r.hold, true}
	}
	for sg in r.pre {
		for _ in 0 ..< sg.n {
			stepper(&s, who, sg.inp, &r, &oi, &oleft, &steps)
			if me.state == target {return s, r.hold, true}
		}
	}
	for steps < 600 {
		stepper(&s, who, r.tail, &r, &oi, &oleft, &steps)
		if me.state == target {return s, r.hold, true}
	}
	return
}

// ---- probes ----
Kind :: enum {
	Hold, // the baseline input only
	Press, // class sequence from t0, last step held
	Tap, // class sequence from t0, the last step held TAP_HOLD steps, then released
	Release, // baseline input until t0, nothing after
	Const, // one constant input from step 1 (stuck test)
	Pad, // `hold` until t0, then `pad` for 2 steps (a tap with its direction), then nothing (attack probes)
}

Plan :: struct {
	kind: Kind,
	cls:  int,
	t0:   int,
	hold: Input,
	cin:  Input,
	pad:  Input,
	padn: int, // steps the pad is held (0 = 2)
}

plan_input :: proc(p: ^Plan, n: int) -> Input {
	switch p.kind {
	case .Hold: return p.hold
	case .Const: return p.cin
	case .Release: return n < p.t0 ? p.hold : {}
	case .Pad: return n < p.t0 ? p.hold : (n < p.t0 + (p.padn > 0 ? p.padn : 2) ? p.pad : {})
	case .Press, .Tap:
		if n < p.t0 {return p.hold}
		c := &CLASSES[p.cls]
		i := n - p.t0
		if p.kind == .Press {return c.seq[min(i, c.n - 1)]}
		if i < c.n {return c.seq[i]}
		if i < c.n + TAP_HOLD - 1 {return c.seq[c.n - 1]}
		return {}
	}
	return {}
}

Trace :: struct {
	n:    int,
	st:   [LONG_STEPS + 1]State,
	sf:   [LONG_STEPS + 1]i32,
	inp:  [LONG_STEPS + 1]Input, // relative input of the step that produced entry n
	pos:  [LONG_STEPS + 1]Vec2,
	face: [LONG_STEPS + 1]Vec2,
	atk:  [LONG_STEPS + 1]i32,
}

run :: proc(tr: ^Trace, snap: Game, who: int, p: ^Plan, steps: int) {
	s := snap
	tr.n = steps
	f := &s.fighters[who]
	tr.st[0], tr.sf[0], tr.pos[0], tr.face[0], tr.atk[0] = f.state, f.state_frame, f.pos, f.face, f.atk
	for n in 1 ..= steps {
		in_ := plan_input(p, n)
		step_with(&s, who, in_, {})
		tr.st[n], tr.sf[n], tr.pos[n], tr.face[n], tr.inp[n], tr.atk[n] = f.state, f.state_frame, f.pos, f.face, in_, f.atk
	}
}

React :: struct {
	ok:  bool,
	lat: int,
	at:  int,
	to:  State,
}

reaction :: proc(t, base: ^Trace, t0: int, tp := -1) -> (r: React) {
	tp := tp < 0 ? t0 : tp
	for n in t0 ..= t.n {
		if t.st[n] != base.st[n] {
			return {true, n - tp, n, t.st[n]}
		}
	}
	return
}

Kind_Cell :: enum {
	Same, // nothing changes (the input is the baseline, or means nothing here)
	Cancel, // the new state starts on the press step
	Buffer, // starts later AND survives a tap: the input is remembered
	Hold_Only, // starts later only while the key is still held at the end of the lockout
	Ignore, // lockout: nothing happens at the press step; E gives the first step that is accepted
}

Cell :: struct {
	kind:  Kind_Cell,
	press: React,
	tap:   React,
	e:     int, // first press step with latency 0 (-1 = none within SCAN_MAX)
	e_to:  State,
	lb:    int, // look-back: a 2-frame tap this many steps before step e still fires at step e (0 = none)
}

Flag :: struct {
	kind:  string,
	state: State,
	text:  string,
}

flags: [dynamic]Flag
seen: map[string]bool

flag :: proc(kind: string, st: State, format: string, args: ..any) {
	text := fmt.aprintf(format, ..args)
	key := fmt.aprintf("%s|%v|%s", kind, st, text)
	if key in seen {return}
	seen[key] = true
	append(&flags, Flag{kind, st, text})
}

seq_text :: proc(t: ^Trace, from, to: int) -> string {
	b: strings.Builder
	strings.builder_init(&b)
	i := from
	for i <= to {
		j := i
		for j + 1 <= to && t.st[j + 1] == t.st[i] {j += 1}
		fmt.sbprintf(&b, "%s%v(%d)", i > from ? ">" : "", t.st[i], j - i + 1)
		i = j + 1
	}
	return strings.to_string(b)
}

// DEAD FRAME / FLICKER on a trace (steady input only, so a deliberate input change never counts).
scan_flags :: proc(t: ^Trace, st: State, what: string) {
	for n in 2 ..< t.n {
		// a single step in Neutral between two other states while the input did not change
		if t.st[n] == .Neutral && t.st[n - 1] != .Neutral && t.st[n + 1] != .Neutral && t.inp[n] == t.inp[n + 1] {
			flag("DEAD FRAME", st, "%s: %s", what, seq_text(t, n - 1, n + 1))
		}
		// a state lasting one step that returns to the previous one
		if t.st[n] != t.st[n - 1] && t.st[n + 1] == t.st[n - 1] && t.inp[n] == t.inp[n + 1] {
			flag("FLICKER", st, "%s: %s", what, seq_text(t, n - 1, n + 1))
		}
	}
}

mirror_v :: proc(v: Vec2) -> Vec2 {
	return {sim.fixed_neg(v.x), v.z}
}

// Compare a fighter-0 trace with the fighter-1 trace of the same probe: states, mirrored positions and faces.
compare :: proc(a, b: ^Trace, st: State, what: string) {
	for n in 0 ..= a.n {
		if a.st[n] != b.st[n] {
			flag("ASYMMETRY", st, "%s: state differs at step %d (P1 %v, P2 %v)", what, n, a.st[n], b.st[n])
			return
		}
		if a.pos[n] != mirror_v(b.pos[n]) {
			flag("ASYMMETRY", st, "%s: position differs at step %d in %v (P1 %v, P2 mirrored %v)", what, n, a.st[n], a.pos[n], mirror_v(b.pos[n]))
			return
		}
		if a.face[n] != mirror_v(b.face[n]) {
			flag("ASYMMETRY", st, "%s: facing differs at step %d in %v", what, n, a.st[n])
			return
		}
	}
}

FREE_STATES :: bit_set[State]{.Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Run, .Sidewalk, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch}

State_Info :: struct {
	ok:        bool,
	dur:       int, // idle duration (state_frame at exit under the baseline input); -1 = no exit
	exit_to:   State,
	lockout:   int, // steps before the first class is accepted with latency 0
	lost_taps: int, // classes that react while held but are lost as a tap
	lost_edge: int, // the same for the EDGE classes only (u, u/f, u/b, u,u d,d f,f b,b f,n,d,d/f): the real buffer gap
	ignored:   int, // classes never accepted within SCAN_MAX
	cells:     [len(CLASSES)]Cell,
	rel:       React, // release of the baseline input at step 1
	has_rel:   bool,
	has_timer: bool, // the state ends on its own (a timed lockout)
}

info: [State]State_Info

probe_state :: proc(st: State) {
	si := &info[st]
	snaps: [2]Game
	holds: [2]Input
	for who in 0 ..< 2 {
		ok: bool
		snaps[who], holds[who], ok = build(st, who)
		if !ok {
			flag("RECIPE", st, "could not reach the state through the real sim (side P%d)", who + 1)
			return
		}
	}
	si.ok = true
	hold := holds[0]
	bases: [2]Trace
	p_hold := Plan{kind = .Hold, hold = hold}
	for who in 0 ..< 2 {
		run(&bases[who], snaps[who], who, &p_hold, N_STEPS)
	}
	compare(&bases[0], &bases[1], st, "baseline")
	scan_flags(&bases[0], st, "baseline")
	// idle duration
	{
		tr: ^Trace = new(Trace)
		defer free(tr)
		p := Plan{kind = .Hold, hold = hold}
		run(tr, snaps[0], 0, &p, LONG_STEPS)
		si.dur = -1
		si.has_timer = !(st in FREE_STATES) && st != .FUFA && st != .FDFT && st != .FUFT && st != .FDFA
		for n in 1 ..= LONG_STEPS {
			if tr.st[n] != st {
				si.dur, si.exit_to = int(tr.sf[n - 1]) + 1, tr.st[n]
				break
			}
		}
		if hold == {} && si.dur < 0 && st != .Neutral && st != .Bt_Neutral {
			flag("STUCK", st, "no exit in %d idle steps", LONG_STEPS)
		}
		// every constant held input: a timed state must always be left
		if !(st in FREE_STATES) {
			masks := [?]Input{{}, F, B, U, D, U | F, U | B, D | F, D | B, B1, B2, B3, B4}
			for m in masks {
				pc := Plan{kind = .Const, cin = m}
				run(tr, snaps[0], 0, &pc, LONG_STEPS)
				left := false
				for n in 1 ..= LONG_STEPS {
					if tr.st[n] != st {left = true; break}
				}
				if !left {flag("STUCK", st, "never left while %v is held for %d steps", m, LONG_STEPS)}
			}
		}
	}
	// the release of the baseline input
	if hold != {} {
		si.has_rel = true
		for t0 in 1 ..= 1 {
			p := Plan{kind = .Release, t0 = t0, hold = hold}
			tr: Trace
			run(&tr, snaps[0], 0, &p, N_STEPS)
			si.rel = reaction(&tr, &bases[0], t0)
			scan_flags(&tr, st, "release")
		}
	}
	// the matrix
	e_min := 1000
	for c, ci in CLASSES {
		cell: Cell
		pr: [2]Trace
		tp: [2]Trace
		for who in 0 ..< 2 {
			p1 := Plan{kind = .Press, cls = ci, t0 = 1, hold = holds[who]}
			p2 := Plan{kind = .Tap, cls = ci, t0 = 1, hold = holds[who]}
			run(&pr[who], snaps[who], who, &p1, N_STEPS)
			run(&tp[who], snaps[who], who, &p2, N_STEPS)
		}
		compare(&pr[0], &pr[1], st, fmt.aprintf("press %s", c.name))
		compare(&tp[0], &tp[1], st, fmt.aprintf("tap %s", c.name))
		scan_flags(&pr[0], st, fmt.aprintf("press %s", c.name))
		scan_flags(&tp[0], st, fmt.aprintf("tap %s", c.name))
		tp1 := 1 + c.last
		cell.press = reaction(&pr[0], &bases[0], 1, tp1)
		defer {
			if cell.e > 1 {
				for k in 1 ..< cell.e - c.last {
					p := Plan{kind = .Tap, cls = ci, t0 = cell.e - c.last - k, hold = hold}
					tr: Trace
					run(&tr, snaps[0], 0, &p, min(N_STEPS, cell.e + 6))
					r := reaction(&tr, &bases[0], p.t0, cell.e - k)
					if r.ok && r.at == cell.e && r.to == cell.e_to {cell.lb = k} else {break}
				}
			}
			if cell.kind == .Hold_Only || cell.kind == .Ignore {si.lost_taps += 1}
			defer_edge := false
			switch c.name {
			case "u", "u/f", "u/b", "u,u", "d,d", "f,f", "b,b", "f,n,d,d/f": defer_edge = true
			}
			if defer_edge && (cell.kind == .Hold_Only || cell.kind == .Ignore) && cell.lb == 0 && si.has_timer {si.lost_edge += 1}
			si.cells[ci] = cell
		}
		cell.tap = reaction(&tp[0], &bases[0], 1, tp1)
		for pair in ([?]struct {r: ^React, t: ^Trace}{{&cell.press, &pr[0]}, {&cell.tap, &tp[0]}}) {
			// a multi-press class: the target is the state its FINAL press reaches, not the first step that differs
			if pair.r.ok && pair.r.lat < 0 && pair.t.st[tp1] != bases[0].st[tp1] {
				pair.r.to, pair.r.lat, pair.r.at = pair.t.st[tp1], 0, tp1
			}
		}
		cell.e = -1
		for t0 in 1 ..= SCAN_MAX {
			p := Plan{kind = .Press, cls = ci, t0 = t0, hold = hold}
			tr: Trace
			run(&tr, snaps[0], 0, &p, min(N_STEPS, t0 + 12 + c.last))
			r := reaction(&tr, &bases[0], t0, t0 + c.last)
			if r.ok && r.lat == 0 {
				cell.e, cell.e_to = t0 + c.last, r.to
				break
			}
		}
		switch {
		case !cell.press.ok && cell.e < 0:
			cell.kind = .Same
		case cell.press.ok && cell.press.lat <= 0:
			cell.kind = .Cancel
		case cell.press.ok && cell.tap.ok:
			cell.kind = .Buffer
		case cell.press.ok:
			cell.kind = .Hold_Only
		case:
			cell.kind = .Ignore
		}
		if cell.e > 0 && cell.kind != .Same && cell.e < e_min && c.name != "none" {e_min = cell.e}
		if cell.kind == .Ignore && cell.e < 0 {si.ignored += 1}
	}
	si.lockout = e_min == 1000 ? -1 : e_min - 1
}

short :: proc(st: State) -> string {
	return fmt.aprintf("%v", st)
}

cell_text :: proc(c: Cell) -> string {
	switch c.kind {
	case .Same: return "-"
	case .Cancel: return fmt.aprintf("**cancel** %v", c.press.to)
	case .Buffer: return fmt.aprintf("buffer %v (L%d, look-back %d)", c.press.to, c.press.lat, c.lb)
	case .Hold_Only: return fmt.aprintf("held-only %v (L%d)", c.press.to, c.press.lat)
	case .Ignore:
		if c.e < 0 {return "ignore (never)"}
		return fmt.aprintf("ignore (from f%d: %v, look-back %d)", c.e, c.e_to, c.lb)
	}
	return ""
}

tap_text :: proc(c: Cell) -> string {
	if !c.tap.ok {return "-"}
	return fmt.aprintf("%v (L%d)", c.tap.to, c.tap.lat)
}

main :: proc() {
	mode := len(os.args) > 1 ? os.args[1] : "full"
	if mode == "latency" {
		latency_main()
		return
	}
	if mode == "attacks" || mode == "attacks-summary" {
		attack_main(mode == "attacks-summary")
		return
	}
	summary := mode == "summary"
	for st in State {
		probe_state(st)
	}
	out := strings.builder_make()
	w :: proc(b: ^strings.Builder, format: string, args: ..any) {
		fmt.sbprintf(b, format, ..args)
	}
	// ---- per-state table ----
	w(&out, "## Per-state summary (idle duration, lockout, lost taps)\n\n")
	w(&out, "Duration = steps in the state under its baseline input (`-` = leaves only when the held key changes / stable idle). Lockout = steps after the entry step before ANY input class is accepted on its press step (0 = free state). Edge taps lost = of the 8 EDGE classes (`u`, `u/f`, `u/b`, `u,u`, `d,d`, `f,f`, `b,b`, `f,n,d,d/f`) the ones a timed state does not remember at all (no look-back before its first eligible frame) when they are pressed inside the lockout (the buffer gap that ADR 0015 closes for the free movement states; the knockdown / wake chain and the committed turn keep it by design). Lost taps (all) = every class that reacts only while HELD or never (walking and crouching read the held key, so most of these are by design; attacks have their own 4 f buffer).\n\n")
	w(&out, "| State | Duration | Exits to | Lockout | Edge taps lost | Lost taps (all) | Release of the held key |\n| --- | --- | --- | --- | --- | --- | --- |\n")
	for st in State {
		si := &info[st]
		if !si.ok {
			w(&out, "| %v | n/a | | | | | |\n", st)
			continue
		}
		dur := "-"
		to := "-"
		if si.dur > 0 {
			dur = fmt.aprintf("%d f", si.dur)
			to = fmt.aprintf("%v", si.exit_to)
		}
		rel := "n/a"
		if si.has_rel {
			rel = si.rel.ok ? fmt.aprintf("%v (L%d)", si.rel.to, si.rel.lat) : "-"
		}
		lk := si.lockout < 0 ? "none accepted" : fmt.aprintf("%d f", si.lockout)
		w(&out, "| %v | %s | %s | %s | %d | %d | %s |\n", st, dur, to, lk, si.lost_edge, si.lost_taps, rel)
	}
	w(&out, "\n")
	// ---- flags ----
	w(&out, "## Findings (flags)\n\n")
	counts := map[string]int{}
	for fl in flags {counts[fl.kind] += 1}
	if len(flags) == 0 {
		w(&out, "No DEAD FRAME, FLICKER, STUCK, ASYMMETRY or RECIPE flags.\n\n")
	} else {
		w(&out, "| Flag | State | Detail |\n| --- | --- | --- |\n")
		for kind in ([?]string{"RECIPE", "STUCK", "DEAD FRAME", "FLICKER", "ASYMMETRY"}) {
			for fl in flags {
				if fl.kind == kind {w(&out, "| %s | %v | %s |\n", fl.kind, fl.state, fl.text)}
			}
		}
		w(&out, "\n")
	}
	if !summary {
		w(&out, "### The matrix\n\n")
		w(&out, "Probe: the acting fighter has just entered the state (entry step = frame 0) and the input class is pressed on step 1 (the first step after entry); every other step plays the state's baseline input. **cancel** = the new state starts on the press step; **buffer** = starts later and a 2-frame tap is still remembered; **held-only** = starts later only if the key is still down (a tap is lost); **ignore (from fN: X)** = the press step does nothing, first accepted on step N giving X. `Lx` = latency in steps after the press step (press step = 0). P1 and P2 are probed separately; any difference in state, mirrored position or facing is an ASYMMETRY flag above.\n\n")
		for st in State {
			si := &info[st]
			w(&out, "#### %v\n\n", st)
			if !si.ok {
				w(&out, "(not reachable by the recipe)\n\n")
				continue
			}
			dur := si.dur > 0 ? fmt.aprintf("%d f then %v", si.dur, si.exit_to) : "no timed exit under its baseline input"
			w(&out, "Duration: %s. Lockout: %s.\n\n", dur, si.lockout < 0 ? "none accepted" : fmt.aprintf("%d f", si.lockout))
			w(&out, "| Input | Press (held) | Tap (2 f) |\n| --- | --- | --- |\n")
			for c, ci in CLASSES {
				cell := si.cells[ci]
				w(&out, "| %s | %s | %s |\n", c.name, cell_text(cell), tap_text(cell))
			}
			w(&out, "\n")
		}
	}
	fmt.println(strings.trim_right_space(strings.to_string(out))) // exactly one trailing newline (markdownlint MD012/MD047)
}
