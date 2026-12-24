// Dev tooling (not game code): `transitions latency` prints the per-state INPUT LATENCY table (Phase 5, ADR 0033) that
// scripts/transitions.py wraps into docs/systems/input-latency.md. For every Fighter_State, placed as the trans tests place it
// (`tt_place`: entered with state_frame 0, opponent idle 4 m away, nothing held), three presses are probed through the real sim:
//   Attack  = a 2 step tap of `1`           -> entry into Attack
//   Jump    = a 2 step tap of `u`           -> entry into Pre_Jump
//   Dash    = `f`, one step off, `f` (2 steps) -> entry into Dash_F (E counts the step of the SECOND f)
// E = the first press step that starts the move on that same step (latency 0), `-` = never within SCAN steps.
// K = the deepest buffer: a press 1..K steps before E still starts the move at E (probed to KMAX_ATTACK / KMAX_MOVE).
// Lost = the press steps t0 before E whose press changes nothing at all (same state sequence as no press): the press is dropped.
// tests/sim/sim_suite_p5_test.odin re-derives every number independently and pins the generated page to it.
package transitions

import "core:fmt"
import "core:strings"
import sim "../../src/sim"

LAT_SCAN :: 80
LAT_KMAX_ATTACK :: 5 // 4 = the attack buffer, 5 proves it ends there
LAT_KMAX_MOVE :: 10 // 8 = MOVE_BUFFER_FRAMES, 10 proves it ends there

Lat_Kind :: enum {
	Attack,
	Jump,
	Dash,
}

lat_place :: proc(st: State) -> (s: Game) {
	sim.init(&s)
	f := &s.fighters[0]
	o := &s.fighters[1]
	#partial switch st {
	case .Hit_Stun, .Block_Stun:
		sim.test_enter_stun(f, st, 12, 0, 0)
	case .Air_Hit:
		sim.test_knock_down(f, o.pos, .FUFT, sim.GROUNDED_MAX_FRAMES)
	case:
		sim.test_enter_state(f, st)
	}
	#partial switch st {
	case .Jump:
		f.vy = sim.JUMP_VY
	case .Attack:
		f.atk = 1
	case .Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch:
		f.face = sim.vec2_neg(f.face)
	}
	return
}

// Entry step of the probed move for a press whose (final) press step is t0, or -1.
lat_entry :: proc(st: State, kind: Lat_Kind, t0: int) -> int {
	s := lat_place(st)
	f := &s.fighters[0]
	for n in 1 ..= t0 + 24 {
		pad: Input
		switch kind {
		case .Attack:
			if n >= t0 && n < t0 + 2 {pad = B1}
		case .Jump:
			if n >= t0 && n < t0 + 2 {pad = U}
		case .Dash:
			if n == t0 - 2 || n == t0 || n == t0 + 1 {pad = F}
		}
		ps, pa := f.state, f.atk
		sim.step(&s, {pad, {}})
		switch kind {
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

// Does the press at t0 change the fighter's state sequence at all (against the same run with no press)? A press that does nothing
// is a lost press; one that starts something else (a sidestep out of a Run for `u`) is not lost, it is another command.
lat_reacts :: proc(st: State, kind: Lat_Kind, t0: int) -> bool {
	a := lat_place(st)
	b := lat_place(st)
	for n in 1 ..= t0 + 24 {
		pad: Input
		switch kind {
		case .Attack:
			if n >= t0 && n < t0 + 2 {pad = B1}
		case .Jump:
			if n >= t0 && n < t0 + 2 {pad = U}
		case .Dash:
			if n == t0 - 2 || n == t0 || n == t0 + 1 {pad = F}
		}
		sim.step(&a, {pad, {}})
		sim.step(&b, {{}, {}})
		if a.fighters[0].state != b.fighters[0].state || a.fighters[0].atk != b.fighters[0].atk {return true}
	}
	return false
}

Lat_Cell :: struct {
	e, k, lost: int,
}

lat_cell :: proc(st: State, kind: Lat_Kind) -> (c: Lat_Cell) {
	first := kind == .Dash ? 3 : 1
	c.e = -1
	for t0 in first ..= LAT_SCAN {
		if lat_entry(st, kind, t0) == t0 {
			c.e = t0
			break
		}
	}
	if c.e < 0 {return}
	kmax := kind == .Attack ? LAT_KMAX_ATTACK : LAT_KMAX_MOVE
	for j in 1 ..= kmax {
		t0 := c.e - j
		if t0 < first {break}
		if lat_entry(st, kind, t0) != c.e {break}
		c.k = j
	}
	for t0 in first ..< c.e {
		if lat_reacts(st, kind, t0) == false {c.lost += 1}
	}
	return
}

lat_text :: proc(c: Lat_Cell) -> string {
	if c.e < 0 {return "-"}
	return fmt.tprintf("%d", c.e)
}

lat_buf :: proc(c: Lat_Cell) -> string {
	if c.e < 0 {return "-"}
	return fmt.tprintf("%d", c.k)
}

latency_main :: proc() {
	out := strings.builder_make()
	w :: proc(b: ^strings.Builder, format: string, args: ..any) {
		fmt.sbprintf(b, format, ..args)
	}
	w(&out, "| State | Attack E | Attack buffer | Jump E | Jump buffer | Dash E | Dash buffer | Lost press steps (attack / jump / dash) |\n| --- | --- | --- | --- | --- | --- | --- | --- |\n")
	for st in State {
		a, j, d := lat_cell(st, .Attack), lat_cell(st, .Jump), lat_cell(st, .Dash)
		w(&out, "| %v | %s | %s | %s | %s | %s | %s | %d / %d / %d |\n", st, lat_text(a), lat_buf(a), lat_text(j), lat_buf(j), lat_text(d), lat_buf(d), a.e < 0 ? 0 : a.lost, j.e < 0 ? 0 : j.lost, d.e < 0 ? 0 : d.lost)
	}
	fmt.println(strings.trim_right_space(strings.to_string(out)))
}
