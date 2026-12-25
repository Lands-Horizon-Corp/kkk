// Dev tooling (not game code): drives the REAL sim (src/sim) with scripted inputs and prints the movement
// frame-data sheet as markdown on stdout. `make framedata` (scripts/framedata.py) writes it to
// docs/systems/movement.md (section 10). Nothing here is hand-typed except the scripts and the spec references.
package framedata

import "core:fmt"
import "core:math"
import "core:os"
import sim "../../src/sim"

Fixed :: sim.Fixed
Input :: sim.Input
State :: sim.Fighter_State

FWD :: Input{.Right}
BACK :: Input{.Left}
KU :: Input{.Up}
KD :: Input{.Down}
DB :: Input{.Down, .Left}

fm :: proc(x: Fixed) -> f64 {
	return f64(x) / 65536.0
}

// ---- script + trace ----
Seg :: struct {
	inp: Input,
	n:   int,
}
Script :: struct {
	a: [96]Seg,
	n: int,
}

add :: proc(sc: ^Script, i: Input, n := 1) {
	sc.a[sc.n] = {i, n}
	sc.n += 1
}

steps_of :: proc(sc: ^Script) -> (n: int) {
	for g in sc.a[:sc.n] {n += g.n}
	return
}

// Idle until the next queued step is `at`.
until :: proc(sc: ^Script, at: int) {
	if at > steps_of(sc) {add(sc, {}, at - steps_of(sc))}
}

TR_N :: 600
Rec :: struct {
	st: State,
	sf: i32,
	p:  sim.Vec2,
	y:  Fixed,
	lc: i32,
}
Trace :: struct {
	n:      int,
	start:  [2]sim.Vec2,
	r:      [2][TR_N]Rec,
	end:    sim.Game_State,
}

// P1 plays `sc`, P2 plays `p2` (idle by default). P1 at x=-p1x_abs.. both on the x axis, mirrored about 0.
play :: proc(sc: ^Script, half_dist: Fixed = 2 * sim.FIXED_ONE, tr: ^Trace, p2: Input = {}) {
	s: sim.Game_State
	sim.init(&s)
	s.fighters[0].pos = {sim.fixed_neg(half_dist), 0}
	s.fighters[1].pos = {half_dist, 0}
	tr.start = {s.fighters[0].pos, s.fighters[1].pos}
	tr.n = 0
	for g in sc.a[:sc.n] {
		for _ in 0 ..< g.n {
			sim.step(&s, {g.inp, p2})
			if tr.n < TR_N {
				for i in 0 ..< 2 {
					f := &s.fighters[i]
					tr.r[i][tr.n] = {f.state, f.state_frame, f.pos, f.y, f.last_cancel}
				}
				tr.n += 1
			}
		}
	}
	tr.end = s
}

// First run of `st` at or after `from`: (start step, length). start = -1 if never.
run_of :: proc(tr: ^Trace, st: State, from := 0) -> (start, length: int) {
	start = -1
	for i in from ..< tr.n {
		if tr.r[0][i].st == st {
			start = i
			for j := i; j < tr.n && tr.r[0][j].st == st; j += 1 {length += 1}
			return
		}
	}
	return
}

pos_before :: proc(tr: ^Trace, who, i: int) -> sim.Vec2 {
	return i == 0 ? tr.start[who] : tr.r[who][i - 1].p
}

Run_Stats :: struct {
	start, frames: int,
	dx, dz:        f64, // total displacement over the run (x = radial for P1, z = lateral)
	arc:           f64, // summed per-frame path length
	last_speed:    f64, // last frame's step length (steady-state speed)
	max_y:         f64,
}

stats :: proc(tr: ^Trace, st: State, from := 0) -> (rs: Run_Stats) {
	rs.start, rs.frames = run_of(tr, st, from)
	if rs.start < 0 {return}
	b := pos_before(tr, 0, rs.start)
	e := tr.r[0][rs.start + rs.frames - 1].p
	rs.dx, rs.dz = fm(e.x - b.x), fm(e.z - b.z)
	for i in rs.start ..< rs.start + rs.frames {
		pb := pos_before(tr, 0, i)
		p := tr.r[0][i].p
		dx, dz := fm(p.x - pb.x), fm(p.z - pb.z)
		sl := math.sqrt(dx * dx + dz * dz)
		rs.arc += sl
		rs.last_speed = sl
		rs.max_y = max(rs.max_y, fm(tr.r[0][i].y))
	}
	return
}

// ---- reusable scripts ----
dtap :: proc(sc: ^Script, d: Input, gap: int, hold2 := 1) {
	add(sc, d)
	if gap > 1 {add(sc, {}, gap - 1)}
	add(sc, d, hold2)
}

CANCEL_E :: 12 // step at which an injected cancel row first becomes eligible (1-based, as in the test suite)

// Press mapping of a cancel input (mirrors the test suite's harness).
row_press :: proc(c: sim.Cancel_Input) -> (inp: Input, double: bool) {
	switch c {
	case .Tap_F:
		return {.Right}, true
	case .Tap_B:
		return {.Left}, true
	case .Tap_U:
		return {.Up}, true
	case .Tap_D:
		return {.Down}, true
	case .Back_Press, .Back_Raw, .Back_Hold:
		return {.Left}, false
	case .Down_Back:
		return {.Down, .Left}, false
	case .Press_U:
		return {.Up}, false
	case .Press_D:
		return {.Down}, false
	case .Press_U_F:
		return {.Up, .Right}, false
	case .Press_D_F:
		return {.Down, .Right}, false
	case .Crouch_Motion:
		return {.Down, .Right}, false // the last frame of f, n, d, d/f (row_fires adds the earlier frames)
	}
	return {}, false
}

input_name :: proc(c: sim.Cancel_Input) -> string {
	switch c {
	case .Tap_F:
		return "f,f"
	case .Tap_B:
		return "b,b"
	case .Tap_U:
		return "u,u"
	case .Tap_D:
		return "d,d"
	case .Back_Press:
		return "b (press)"
	case .Down_Back:
		return "d/b"
	case .Press_U:
		return "u (single press)"
	case .Press_D:
		return "d (single press)"
	case .Press_U_F:
		return "u (single, f held)"
	case .Press_D_F:
		return "d (single, f held)"
	case .Back_Raw:
		return "b (press, f may be held)"
	case .Crouch_Motion:
		return "f,n,d,d/f"
	case .Back_Hold:
		return "b (held 2 f)"
	}
	return "?"
}

// Inject row.from at frame row.from_frame-CANCEL_E, press `early` frames before CANCEL_E; returns true if the
// row fired exactly at CANCEL_E (and not earlier).
row_fires :: proc(row: sim.Cancel_Row, early: int) -> bool {
	s: sim.Game_State
	sim.init(&s)
	for &f in s.fighters {
		f.state = row.from
		f.state_frame = row.from_frame - CANCEL_E
	}
	pinp, dbl := row_press(row.input)
	last := CANCEL_E - early
	fired_at := -1
	for k in 1 ..= CANCEL_E + 2 {
		inp: Input
		if row.input == .Crouch_Motion {
			switch k - last {
			case 0:
				inp = pinp
			case -1:
				inp = {.Down}
			case -3:
				inp = {.Right}
			}
		} else if row.input == .Back_Hold {
			if k >= last - 1 {inp = pinp} // b held on this frame and the one before: down from the frame before `last` on
		} else if k == last || (dbl && k == last - 2) {
			inp = pinp
		}
		sim.step(&s, {inp, {}})
		if fired_at < 0 && s.fighters[0].state == row.to && s.fighters[0].last_cancel != 0 {fired_at = k}
	}
	return fired_at == CANCEL_E
}

out :: fmt.printf

// Earliest from_frame of any CANCEL_TABLE row leaving `st`.
min_from :: proc(st: State) -> i32 {
	best := i32(max(i32))
	rows := sim.CANCEL_TABLE
	for r in rows {
		if r.from == st {best = min(best, r.from_frame)}
	}
	return best
}

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "rows" {
		rows_main()
		return
	}
	tr: Trace
	sc: Script

	out("### 10.1 Constants (read from `src/sim/fighter.odin` at build time)\n\n")
	out("| Constant | Value |\n| --- | --- |\n")
	out("| WALK_F_SPEED / WALK_B_SPEED | %.4f / %.4f m/f |\n", fm(sim.WALK_F_SPEED), fm(sim.WALK_B_SPEED))
	out("| DASH_FRAMES / DASH_SPEED | %d / %.4f m/f |\n", sim.DASH_FRAMES, fm(sim.DASH_SPEED))
	out("| BACKDASH_FRAMES / BACKDASH_SPEED | %d / %.4f m/f |\n", sim.BACKDASH_FRAMES, fm(sim.BACKDASH_SPEED))
	out("| RUN_SPEED | %.4f m/f |\n", fm(sim.RUN_SPEED))
	out("| SIDESTEP_FRAMES / SIDESTEP_DISTANCE | %d / %.3f m |\n", sim.SIDESTEP_FRAMES, fm(sim.SIDESTEP_DISTANCE))
	out("| SIDEWALK_SPEED | %.4f m/f |\n", fm(sim.SIDEWALK_SPEED))
	out("| DOUBLE_TAP_WINDOW / DOUBLE_TAP_WINDOW_VERT | %d / %d f |\n", sim.DOUBLE_TAP_WINDOW, sim.DOUBLE_TAP_WINDOW_VERT)
	out("| TAP_MAX_FRAMES | %d f |\n", sim.TAP_MAX_FRAMES)
	out("| UP_DOUBLETAP_WINDOW / VERT_PENDING_DOWN | %d / %d f |\n", sim.UP_DOUBLETAP_WINDOW, sim.VERT_PENDING_DOWN)
	out("| PREJUMP_FRAMES / PREJUMP_DIAG_FRAMES / RE_JUMP_FRAMES | %d / %d / %d f |\n", sim.PREJUMP_FRAMES, sim.PREJUMP_DIAG_FRAMES, sim.RE_JUMP_FRAMES)
	out("| RISING_FRAMES (= WS_WINDOW_FRAMES) / GUARD_FRAMES | %d / %d f |\n", sim.RISING_FRAMES, sim.GUARD_FRAMES)
	out("| LANDING_FRAMES / FULL_CROUCH_FRAMES | %d / %d f |\n", sim.LANDING_FRAMES, sim.FULL_CROUCH_FRAMES)
	out("| BT_ENTER_DOT / BT_EXIT_DOT (cos 122 / cos 118 deg) | %.4f / %.4f |\n", fm(sim.BT_ENTER_DOT), fm(sim.BT_EXIT_DOT))
	out("| BT_TURN_FRAMES / BT_WALK_SPEED | %d f / %.4f m/f |\n", sim.BT_TURN_FRAMES, fm(sim.BT_WALK_SPEED))
	out("| SIDEWALK_EASE_FRAMES / CROUCH_DASH_CHAIN_FRAME | %d f / f%d |\n", sim.SIDEWALK_EASE_FRAMES, sim.CROUCH_DASH_CHAIN_FRAME)
	out("| SIDEWAYS_CHAIN_FRAMES | %d f |\n", sim.SIDEWAYS_CHAIN_FRAMES)
	out("| CANCEL_BUFFER_FRAMES / HIST_LEN | %d / %d f |\n", sim.CANCEL_BUFFER_FRAMES, sim.HIST_LEN)
	out("| DASH_RUN_CHECK_FRAME / RUN_MIN_DIST / RUN_STOP_DIST | %d f / %.2f m / %.2f m |\n", sim.DASH_RUN_CHECK_FRAME, fm(sim.RUN_MIN_DIST), fm(sim.RUN_STOP_DIST))
	out("| PUSHBOX_RADIUS / PUSHBOX_MIN_DIST | %.2f / %.2f m |\n", fm(sim.PUSHBOX_RADIUS), fm(sim.PUSHBOX_MIN_DIST))
	out("| PUSH_DEFENDER_PCT | %d %% |\n", sim.PUSH_DEFENDER_PCT)
	out("| ARENA_RADIUS | %.1f m |\n", fm(sim.ARENA_RADIUS))
	out("| CROUCH_WALK_SPEED | %.4f m/f |\n", fm(sim.CROUCH_WALK_SPEED))
	out("| CROUCH_DASH_FRAMES / CROUCH_DASH_SPEED / CROUCH_DASH_WINDOW | %d f / %.4f m/f / %d f |\n", sim.CROUCH_DASH_FRAMES, fm(sim.CROUCH_DASH_SPEED), sim.CROUCH_DASH_WINDOW)
	out("| ROLL_CHAIN_MAX / ROLL_CHAIN_MIN_ROOM | %d rolls / %.2f m |\n", sim.ROLL_CHAIN_MAX, fm(sim.ROLL_CHAIN_MIN_ROOM))
	out("| GRAVITY / JUMP_VY | %.5f / %.5f m/f(^2) |\n\n", fm(sim.GRAVITY), fm(sim.JUMP_VY))

	// ------------------------------------------------------------------ measurements
	// Walk
	sc = {}
	add(&sc, FWD, 30)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	walk_f := stats(&tr, .Walk_F)
	sc = {}
	add(&sc, BACK, 30)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	walk_b := stats(&tr, .Walk_B)

	// Dash_F (tap)
	sc = {}
	add(&sc, FWD)
	add(&sc, {})
	add(&sc, FWD)
	add(&sc, {}, 40)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	dash := stats(&tr, .Dash_F)

	// Run: f,f(hold) from 8 m
	sc = {}
	add(&sc, FWD)
	add(&sc, {})
	add(&sc, FWD, 120)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	runs := stats(&tr, .Run)
	run_exit_frame := runs.start + runs.frames // first step after Run
	run_total_m := fm(tr.r[0][run_exit_frame - 1].p.x - tr.start[0].x)

	// Backdash
	sc = {}
	add(&sc, BACK)
	add(&sc, {})
	add(&sc, BACK)
	add(&sc, {}, 40)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	bd := stats(&tr, .Backdash)

	// Sidestep (u,u tap) at 3 m
	sc = {}
	dtap(&sc, KU, 2)
	add(&sc, {}, 40)
	play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
	ss_u := stats(&tr, .Sidestep)
	sc = {}
	dtap(&sc, KD, 2)
	add(&sc, {}, 40)
	play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
	ss_d := stats(&tr, .Sidestep)

	// Sidewalk (u,u hold)
	sc = {}
	dtap(&sc, KU, 2, 60)
	play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
	sw := stats(&tr, .Sidewalk)
	sw_ss, _ := run_of(&tr, .Sidestep)
	sw_entry := sw.start - sw_ss

	// Crouch delay / Rising / Crouch_Block / Guard
	sc = {}
	add(&sc, KD, 20)
	add(&sc, {}, 20)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	crouch_at, _ := run_of(&tr, .Crouch)
	rising := stats(&tr, .Rising)
	sc = {}
	add(&sc, DB, 12)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	cb_at, _ := run_of(&tr, .Crouch_Block)
	sc = {}
	dtap(&sc, KU, 2)
	until(&sc, 2 + 6)
	add(&sc, BACK)
	add(&sc, {}, 20)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	guard := stats(&tr, .Guard)

	// Crouch walk (d/f) and crouch dash (f, n, d, d/f)
	DF :: Input{.Down, .Right}
	sc = {}
	add(&sc, DF, 40)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	cw := stats(&tr, .Crouch_Walk)
	cw_at, _ := run_of(&tr, .Crouch_Walk)
	sc = {}
	add(&sc, DB, 40)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	cb_walk := stats(&tr, .Crouch_Block)
	cd_win := 0 // widest f-press-to-d/f span that still dashes (f 1, n >= 1, d 1)
	for span in 3 ..= 15 {
		sc = {}
		add(&sc, FWD)
		add(&sc, {}, span - 2)
		add(&sc, KD)
		add(&sc, DF, 40)
		play(&sc, 4 * sim.FIXED_ONE, &tr)
		if s, _ := run_of(&tr, .Crouch_Dash); s >= 0 {cd_win = span}
	}
	sc = {}
	add(&sc, FWD, 2)
	add(&sc, {}, 2)
	add(&sc, KD, 2)
	add(&sc, DF, 60)
	play(&sc, 6 * sim.FIXED_ONE, &tr)
	cd := stats(&tr, .Crouch_Dash)
	cd_after := tr.r[0][cd.start + cd.frames].st

	// Rolls on the ground: a double tap (taps 3 f apart) or a plain hold of the direction (lying FUFA, 6 m apart)
	roll_chain :: proc(roll: State, key: Input, hold: bool) -> (rolls: int, total: f64) {
		s: sim.Game_State
		sim.init(&s)
		s.fighters[0].pos = {sim.fixed_neg(3 * sim.FIXED_ONE), 0}
		s.fighters[1].pos = {3 * sim.FIXED_ONE, 0}
		sim.force_knockdown(&s, 0, .FUFA)
		for _ in 0 ..< 60 { // fall, bounce, settle: the roll keys must not land in the tech window
			sim.step(&s, {{}, {}})
		}
		p0 := s.fighters[0].pos
		prev := State.Neutral
		last_roll_pos := p0
		for i in 0 ..< 70 {
			inp := Input{}
			if hold {
				inp = key // key down from the first step: one roll, the stand-up, then the held key acts
			} else if i == 0 || i == 3 {
				inp = key // tap, 2 idle steps, tap: two rolls
			}
			sim.step(&s, {inp, {}})
			f := &s.fighters[0]
			if f.state == roll && (prev != roll || f.state_frame == 0) {rolls += 1}
			if f.state == roll {last_roll_pos = f.pos}
			prev = f.state
		}
		total = fm(sim.vec2_length(sim.vec2_sub(last_roll_pos, p0)))
		return
	}
	rc_f, rc_f_m := roll_chain(.Roll_F, FWD, false)
	rc_b, rc_b_m := roll_chain(.Roll_B, BACK, false)
	rc_l, rc_l_m := roll_chain(.Side_Roll_L, KU, false)
	rc_r, rc_r_m := roll_chain(.Side_Roll_R, Input{.Down, .B1}, false)
	rc_fl, rc_fl_m := roll_chain(.Roll_FL, Input{.Up, .Right}, false)
	rc_fr, rc_fr_m := roll_chain(.Roll_FR, Input{.Down, .Right}, false)
	rh_f, _ := roll_chain(.Roll_F, FWD, true)
	rh_b, _ := roll_chain(.Roll_B, BACK, true)
	rh_l, _ := roll_chain(.Side_Roll_L, KU, true)
	rh_r, _ := roll_chain(.Side_Roll_R, Input{.Down, .B1}, true)
	rh_fl, _ := roll_chain(.Roll_FL, Input{.Up, .Right}, true)
	rh_fr, _ := roll_chain(.Roll_FR, Input{.Down, .Right}, true)

	// Jumps
	sc = {}
	add(&sc, KU)
	add(&sc, {}, 60)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	pj_u := stats(&tr, .Pre_Jump)
	jump_u := stats(&tr, .Jump)
	sc = {}
	add(&sc, FWD + KU)
	add(&sc, FWD, 40)
	play(&sc, 4 * sim.FIXED_ONE, &tr)
	pj_f := stats(&tr, .Pre_Jump)
	jump_f := stats(&tr, .Jump)
	sc = {}
	add(&sc, BACK + KU)
	add(&sc, BACK, 40)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	pj_b := stats(&tr, .Pre_Jump)
	_ = pj_b
	jump_b := stats(&tr, .Jump)
	// hop cycle: Up held
	sc = {}
	add(&sc, KU, 200)
	play(&sc, 2 * sim.FIXED_ONE, &tr)
	j1, _ := run_of(&tr, .Jump)
	j2, _ := run_of(&tr, .Jump, j1 + 27)
	hop_cycle := j2 - j1
	rejump := stats(&tr, .Pre_Jump, j1 + 20)

	// Window probes (press-to-press gap), tap vs hold, pending
	probe_dt :: proc(d: Input, want: State, gap: int, hold2 := 1) -> bool {
		sc: Script
		tr: Trace
		dtap(&sc, d, gap, hold2)
		add(&sc, {}, 4)
		play(&sc, 2 * sim.FIXED_ONE, &tr)
		s, _ := run_of(&tr, want)
		return s >= 0
	}
	max_gap :: proc(d: Input, want: State) -> int {
		g := 0
		for gap in 2 ..= 16 {
			if probe_dt(d, want, gap) {g = gap}
		}
		return g
	}
	win_f := max_gap(FWD, .Dash_F)
	win_b := max_gap(BACK, .Backdash)
	win_u := max_gap(KU, .Sidestep)
	win_d := max_gap(KD, .Sidestep)
	// crouch-release re-tap: REMOVED (user: not Tekken-like); measured to prove it stays 0
	win_cr := 0
	for g in 1 ..= 16 {
		sc = {}
		add(&sc, KD, 10)
		add(&sc, {}, g)
		add(&sc, KD, 2)
		add(&sc, {}, 4)
		play(&sc, 2 * sim.FIXED_ONE, &tr)
		s, _ := run_of(&tr, .Sidestep)
		if s >= 0 {win_cr = g}
	}
	// hold threshold: smallest 2nd-press hold that yields Sidewalk (u,u) / smallest down-hold giving Crouch
	hold_sw := 0
	for h in 1 ..= 12 {
		sc = {}
		dtap(&sc, KU, 2, h)
		add(&sc, {}, 30)
		play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
		s, _ := run_of(&tr, .Sidewalk)
		if s >= 0 {hold_sw = h;break}
	}
	hold_crouch := 0
	for h in 1 ..= 12 {
		sc = {}
		add(&sc, KD, h)
		add(&sc, {}, 6)
		play(&sc, 2 * sim.FIXED_ONE, &tr)
		s, _ := run_of(&tr, .Crouch)
		if s >= 0 {hold_crouch = h;break}
	}
	// chain grace: after Sidestep ends (step e = first non-Sidestep), plain Up at e+g re-sidesteps?
	chain_max := 0
	{
		sc = {}
		dtap(&sc, KU, 2)
		add(&sc, {}, 40)
		play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
		st0, len0 := run_of(&tr, .Sidestep)
		e := st0 + len0
		for g in 1 ..= 16 {
			sc = {}
			dtap(&sc, KU, 2)
			until(&sc, e + g)
			add(&sc, KU)
			add(&sc, {}, 4)
			play(&sc, 3 * sim.FIXED_ONE / 2, &tr)
			// a chained re-sidestep enters Sidestep exactly on the press step
			if tr.r[0][e + g].st == .Sidestep && tr.r[0][e + g - 1].st != .Sidestep {chain_max = g}
		}
	}
	// cancel buffer: how many frames BEFORE eligibility may the input be pressed
	buf_max := 0
	{
		rows := sim.CANCEL_TABLE
		for row in rows {
			if row.name == "BD>CrouchBlock (KBD)" {
				for n in 0 ..= 12 {
					if row_fires(row, n) {buf_max = n}
				}
			}
		}
	}
	// body push split: P1 (Walk_F) walks into touching idle P2
	push_def, push_walk: f64
	{
		s: sim.Game_State
		sim.init(&s)
		s.fighters[0].pos = {sim.fixed_neg(sim.PUSHBOX_RADIUS), 0}
		s.fighters[1].pos = {sim.PUSHBOX_RADIUS, 0}
		b0, b1 := s.fighters[0].pos, s.fighters[1].pos
		sim.step(&s, {FWD, {}})
		w := fm(s.fighters[0].pos.x - b0.x)
		d := fm(s.fighters[1].pos.x - b1.x)
		step_len := fm(sim.WALK_F_SPEED) // the walker advanced this far into the overlap before resolution
		push_def, push_walk = d / step_len * 100, (step_len - w) / step_len * 100
	}

	// ------------------------------------------------------------------ output
	out("### 10.2 State sheet (measured)\n\n")
	out("Frame convention: `state_frame` is 0 on the entry step; durations count steps spent in the state. Displacement = position change over the whole run incl. the entry step (x = toward/away from the opponent, z = lateral). Speeds are per frame (60 Hz); x60 = m/s.\n\n")
	out("| State | Duration (f) | Displacement (m) | Speed (m/f) | Entry | Exit |\n| --- | --- | --- | --- | --- | --- |\n")
	out("| Neutral | until input | 0 | 0 | no input; auto-faces opponent | any input |\n")
	out("| Walk_F | while `f` held | %.3f over %d f | %.4f | `f` held | release / SOCD |\n", walk_f.dx, walk_f.frames, walk_f.last_speed)
	out("| Walk_B | while `b` held | %.3f over %d f | %.4f | `b` held | release |\n", walk_b.dx, walk_b.frames, walk_b.last_speed)
	out("| Dash_F | %d | %.3f | %.4f | `f,f` (2nd press <= %d f after 1st) | timeout; cancel from f%d |\n", dash.frames, dash.dx, dash.last_speed, win_f, min_from(.Dash_F))
	out("| Run | while `f` held and dist > %.1f m | steady %.3f / 60 f | %.4f | `f,f` held through dash f%d, dist > %.1f m | `f` release, dist <= %.1f m, cancel row |\n", fm(sim.RUN_STOP_DIST), runs.last_speed * 60, runs.last_speed, sim.DASH_RUN_CHECK_FRAME, fm(sim.RUN_MIN_DIST), fm(sim.RUN_STOP_DIST))
	out("| Backdash | %d | %.3f | %.4f | `b,b` (<= %d f) | timeout; cancel from f%d |\n", bd.frames, bd.dx, bd.last_speed, win_b, min_from(.Backdash))
	out("| Sidestep (u) | %d | lateral %.3f, x %.3f, arc %.3f | %.4f | `u,u` (<= %d f) or chain press | timeout (-> Sidewalk if direction held) |\n", ss_u.frames, ss_u.dz, ss_u.dx, ss_u.arc, ss_u.last_speed, win_u)
	out("| Sidestep (d) | %d | lateral %.3f, x %.3f, arc %.3f | %.4f | `d,d` (<= %d f) or chain press | same, opposite side |\n", ss_d.frames, ss_d.dz, ss_d.dx, ss_d.arc, ss_d.last_speed, win_d)
	out("| Sidewalk | while vertical held | %.3f / 60 f (arc) | %.4f | 2nd press held >= %d f, or direction held at Sidestep end | release |\n", sw.last_speed * 60, sw.last_speed, hold_sw)
	out("| Crouch | while `d` held | 0 | 0 | `d` held %d f (no pending with d/b) | release -> Rising |\n", hold_crouch)
	out("| Crouch_Block | while `d/b` held | 0 | 0 | `d/b` (first frame) | release -> Rising |\n")
	out("| Rising | %d | 0 | 0 | release of Crouch / Crouch_Block | timeout; cancels from f0 |\n", rising.frames)
	out("| Crouch_Walk | while `d/f` held | %.3f over %d f | %.4f | `d/f` (entered on frame %d, no pending) | release f -> Crouch, release d -> Rising |\n", cw.dx, cw.frames, cw.last_speed, cw_at)
	out("| Crouch_Block (d/b held) | while `d/b` held | %.3f over %d f (it never moves) | 0 | `d/b` | release -> Rising |\n", cb_walk.dx, cb_walk.frames)
	out("| Crouch_Dash | %d | %.3f | %.4f | `f, n, d, d/f` (f press to d/f <= %d f) | timeout -> %v (d/f held) |\n", cd.frames, cd.dx, cd.last_speed, cd_win, cd_after)
	out("| Double-tap roll (lying, taps 3 f apart) | Roll_F %d / Roll_B %d / Side_L %d / Side_R (d+1) %d / Roll_FL %d / Roll_FR %d rolls (cap %d); the same key HELD: %d / %d / %d / %d / %d / %d roll | %.2f / %.2f / %.2f / %.2f / %.2f / %.2f m (to the last roll's end) | | tap, release, tap again within 10 f | a 3rd tap, a slow 2nd tap, no room (pushbox / wall) = 1 roll |\n", rc_f, rc_b, rc_l, rc_r, rc_fl, rc_fr, sim.ROLL_CHAIN_MAX, rh_f, rh_b, rh_l, rh_r, rh_fl, rh_fr, rc_f_m, rc_b_m, rc_l_m, rc_r_m, rc_fl_m, rc_fr_m)
	out("| Pre_Jump (u) | %d | 0 | 0 | `u` from a free ground state | takeoff; 2nd `u` within it -> Sidestep |\n", pj_u.frames)
	out("| Pre_Jump (u/f, u/b) | %d | 0 | 0 | `u` pressed with `f`/`b` already held | takeoff (no sidestep cancel) |\n", pj_f.frames)
	out("| Pre_Jump (re-jump) | %d | 0 | 0 | landing with `u` still held | takeoff |\n", rejump.frames)
	out("| Jump (u) | %d | up %.3f | - | after Pre_Jump | landing -> Landing (then Neutral / re-jump) |\n", jump_u.frames, jump_u.max_y)
	out("| Jump (u/f) | %d | fwd %.3f, up %.3f | %.4f | | |\n", jump_f.frames, jump_f.dx, jump_f.max_y, jump_f.dx / f64(jump_f.frames))
	out("| Jump (u/b) | %d | back %.3f, up %.3f | %.4f | | |\n", jump_b.frames, jump_b.dx, jump_b.max_y, jump_b.dx / f64(jump_b.frames))
	out("| Guard | %d | 0 | 0 | cancel rows only (b press) | timeout |\n", guard.frames)
	out("| Landing | %d | 0 | 0 | every jump touchdown | last frame: held keys pick Guard / Crouch_Block / Crouch / Walk_F / Pre_Jump / Neutral (no dead frame) |\n", sim.LANDING_FRAMES)
	out("| Bt_Neutral / Bt_Walk_Away / Bt_Crouch | while back-turned | Bt_Walk_Away %.4f m/f along the facing | %.4f | opponent beyond 122 deg of the facing (idle / Walk_B / Guard / crouch) | opponent back inside 118 deg: Neutral / Crouch, no face snap |\n", fm(sim.BT_WALK_SPEED), fm(sim.BT_WALK_SPEED))
	out("| Bt_Turn | %d | 0 | 0 | b while back-turned | rotates the face 18 deg / f, last frame: held keys (b = Guard) then the exact new facing |\n", sim.BT_TURN_FRAMES)
	out("| Sidewalk ease-out | %d | %.3f m in total (speed ramps from 5/6 of the walking speed to 0) | | release of the held u / d | any other input leaves it the same frame (chain grace, Guard, ground rules) |\n\n", sim.SIDEWALK_EASE_FRAMES, fm(sim.SIDEWALK_SPEED) * 2.5)

	out("### 10.3 Derived numbers\n\n")
	out("| Quantity | Value |\n| --- | --- |\n")
	out("| Dash distance | %.3f m in %d f (%.3f m/s) |\n", dash.dx, dash.frames, dash.dx * 60 / f64(dash.frames))
	out("| Backdash distance | %.3f m in %d f |\n", -bd.dx, bd.frames)
	out("| Sidestep arc length / lateral offset / x change along the start line (at 3.0 m; the orbit keeps the distance constant) | %.3f / %.3f / %.3f m |\n", ss_u.arc, ss_u.dz, ss_u.dx)
	out("| Sidewalk speed | %.4f m/f = %.2f m/s |\n", sw.last_speed, sw.last_speed * 60)
	out("| Run speed / distance per 60 f | %.4f m/f / %.2f m |\n", runs.last_speed, runs.last_speed * 60)
	out("| Dash + Run from 8.0 m to auto-exit | %d f, %.2f m travelled (Run %d f) |\n", run_exit_frame, run_total_m, runs.frames)
	out("| Walk_F / Walk_B per 60 f | %.2f / %.2f m |\n", walk_f.last_speed * 60, walk_b.last_speed * 60)
	out("| Jump airtime / apex | %d f / %.3f m |\n", jump_u.frames, jump_u.max_y)
	out("| Jump horizontal distance u / u,f / u,b | %.3f / %.3f / %.3f m |\n", jump_u.dx, jump_f.dx, jump_b.dx)
	out("| Hop cycle (Up held) | %d f (= %d landing + %d re-jump + %d air) |\n", hop_cycle, sim.LANDING_FRAMES, rejump.frames, jump_u.frames)
	out("| Pre-jump latency (press -> airborne, press frame = 0) | u: %d f, u/f u/b: %d f |\n", pj_u.frames, pj_f.frames)
	out("| Crouch delay (press -> Crouch, press frame = 0) | d: %d f, d/b: %d f |\n", crouch_at, cb_at)
	out("| Double-tap window, press-to-press (measured max gap) | f,f %d, b,b %d, u,u %d, d,d %d, crouch-release re-tap %d (0 = none: d after a crouch release never sidesteps) |\n", win_f, win_b, win_u, win_d, win_cr)
	out("| Tap/hold threshold (2nd press held at least) | %d f -> Sidewalk, starts %d f after the Sidestep entry |\n", hold_sw, sw_entry)
	out("| Sidestep chain grace (plain u/d press after leaving Sidestep) | %d f |\n", chain_max)
	out("| Cancel input buffer (press this many f before eligibility still fires) | %d f |\n", buf_max)
	out("| Body push split (Walk_F into idle, defender / walker) | %.1f %% / %.1f %% |\n", push_def, push_walk)
	out("| Pushbox distance | %.2f m (radius %.2f each) |\n", fm(sim.PUSHBOX_MIN_DIST), fm(sim.PUSHBOX_RADIUS))
	out("| Arena radius | %.1f m (start separation %.1f m) |\n\n", fm(sim.ARENA_RADIUS), fm(sim.START_X) * 2)

	out("### 10.4 Cancel windows (CANCEL_TABLE, verified by driving the sim)\n\n")
	out("A row fires on the first step where `state_frame >= from_frame` and its input was pressed up to %d f earlier (unconsumed). Lockout left = source duration - from_frame (the part of the source skipped). `verified` = the row fired exactly on its from_frame when injected (and %d f early); `n/a` = source state runs ground logic every frame (dedicated tests).\n\n", sim.CANCEL_BUFFER_FRAMES, sim.CANCEL_BUFFER_FRAMES)
	out("| # | Row | From @ frame | To | Input | Source length | Frames skipped | Target lockout | Buffered | Verified |\n| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |\n")
	rows := sim.CANCEL_TABLE
	for row, i in rows {
		src_len: string
		skipped: string
		#partial switch row.from {
		case .Backdash:
			src_len, skipped = fmt.tprintf("%d", sim.BACKDASH_FRAMES), fmt.tprintf("%d", sim.BACKDASH_FRAMES - int(row.from_frame))
		case .Sidestep:
			src_len, skipped = fmt.tprintf("%d", sim.SIDESTEP_FRAMES), fmt.tprintf("%d", sim.SIDESTEP_FRAMES - int(row.from_frame))
		case .Dash_F:
			src_len, skipped = fmt.tprintf("%d", sim.DASH_FRAMES), fmt.tprintf("%d", sim.DASH_FRAMES - int(row.from_frame))
		case .Rising:
			src_len, skipped = fmt.tprintf("%d", sim.RISING_FRAMES), fmt.tprintf("%d", sim.RISING_FRAMES - int(row.from_frame))
		case .Crouch_Dash:
			src_len, skipped = fmt.tprintf("%d", sim.CROUCH_DASH_FRAMES), fmt.tprintf("%d", sim.CROUCH_DASH_FRAMES - int(row.from_frame))
		case:
			src_len, skipped = "open", "-"
		}
		target: string
		#partial switch row.to {
		case .Sidestep:
			target = fmt.tprintf("%d", sim.SIDESTEP_FRAMES)
		case .Dash_F:
			target = fmt.tprintf("%d", sim.DASH_FRAMES)
		case .Backdash:
			target = fmt.tprintf("%d", sim.BACKDASH_FRAMES)
		case .Guard:
			target = fmt.tprintf("%d", sim.GUARD_FRAMES)
		case .Crouch_Dash:
			target = fmt.tprintf("%d", sim.CROUCH_DASH_FRAMES)
		case:
			target = "while held"
		}
		verified := "n/a"
		if row.from != .Run && row.from != .Crouch && row.from != .Crouch_Block {
			// Back_Hold needs b down on the frame before the eligible one too (latency 1), so its window is shifted by one
			sh := row.input == .Back_Hold ? 1 : 0
			ok := row_fires(row, 0) && row_fires(row, sim.CANCEL_BUFFER_FRAMES - sh) && !row_fires(row, sim.CANCEL_BUFFER_FRAMES + 3 - sh)
			verified = ok ? "yes" : "FAIL"
		}
		out("| %d | %s | %v @ %d | %v | %s | %s | %s | %s | yes (%d f) | %s |\n", i + 1, row.name, row.from, row.from_frame, row.to, input_name(row.input), src_len, skipped, target, sim.CANCEL_BUFFER_FRAMES, verified)
	}
	out("\nBuffering: edge inputs pressed after a state is entered count up to %d f early; plain ground actions (dash/jump/crouch started from Neutral/Walk) are NOT buffered (they need a live edge on the frame).\n\n", sim.CANCEL_BUFFER_FRAMES)

	out("### 10.5 Reaction / feel flags\n\n")
	out("Numbers likely to be felt as sluggish in play. Reference = our own spec history (docs/systems/movement.md decision log), not any other game. `SLOW?` = candidate to lower when play-testing; `ok` = matches our spec.\n\n")
	out("| Number | Now | Our spec reference | Flag |\n| --- | --- | --- | --- |\n")
	out("| Jump latency (u -> airborne) | %d f | spec v1: 6 f; v2 answer: 8 f; user: 8 f kept, u,u window decoupled (late cancel) | tuning knob |\n", pj_u.frames)
	out("| Diagonal jump latency (u/f, u/b) | %d f | addendum: default 3 (interpretation, tunable) | ok |\n", pj_f.frames)
	out("| Crouch delay (d -> Crouch) | %d f standing first | spec v1: immediate; patch: VERT_PENDING_DOWN 8 f, 'feel risk' noted | tuning knob (lower VERT_PENDING_DOWN alone if sluggish) |\n", crouch_at)
	out("| Crouch_Block (d/b) | %d f | patch: d/b bypasses pending, instant | ok |\n", cb_at)
	out("| Rising (release -> Neutral) | %d f | v2: 8 f | ok |\n", rising.frames)
	out("| Sidestep length | %d f | v2: 18 f | ok |\n", ss_u.frames)
	out("| Sidestep -> Sidewalk threshold | %d f hold | v2: tap <= 6, hold >= 7 | ok |\n", hold_sw)
	out("| Dash_F | %d f | v2: 14 f | ok |\n", dash.frames)
	out("| Backdash | %d f | v2: 18 f | ok |\n", bd.frames)
	out("| Backdash recovery before cancel | f%d of %d | spec: backdash cancel 8+ | ok |\n", min_from(.Backdash), sim.BACKDASH_FRAMES)
	out("| Double-tap window f,f / b,b | %d f | v2: 10 f | ok |\n", win_f)
	out("| Double-tap window d,d | %d f | v1: 12 f, v2: 10 f, user picked 12 f | ok |\n", win_d)
	out("| Double-tap window u,u | %d f | user: decoupled from jump startup (UP_DOUBLETAP_WINDOW 12; late cancel snaps a hop back) | ok |\n", win_u)
	out("| Guard lockout | %d f | none in spec (placeholder stance) | placeholder |\n", guard.frames)
	out("| Sidestep chain grace | %d f | addendum: continuous sideways rule | ok |\n", chain_max)
	out("| Run start (2nd `f` press -> Run) | %d f | v2: RUN checked once at dash f%d | ok |\n", runs.start - 2, sim.DASH_RUN_CHECK_FRAME)

	attack_section()
	stance_section()
}

// The pad that starts move row `id` as P1 (P1 forward = Right): its button plus the direction of its `dir`.
move_pad :: proc(id: i32) -> Input {
	m := sim.attack_row(id)
	p := sim.attack_press(id)
	switch m.dir {
	case .Neutral:
	case .F:
		p += {.Right}
	case .B:
		p += {.Left}
	case .D:
		p += {.Down}
	case .DF:
		p += {.Down, .Right}
	case .DB:
		p += {.Down, .Left}
	}
	return p
}

// The row whose branch leads to link row `id` (0 = `id` is not a link).
starter_of :: proc(id: i32) -> i32 {
	if id == 0 {return 0}
	return sim.link_parent(id)
}

// The string from its first move to `id` (root first): 1,3,2 -> {1, 33, 36}. Returns the number of rows.
chain_of :: proc(id: i32, buf: ^[8]i32) -> int {
	n := 0
	cur := id
	for cur != 0 && n < len(buf) {
		buf[n] = cur
		n += 1
		cur = starter_of(cur)
	}
	for i in 0 ..< n / 2 {
		buf[i], buf[n - 1 - i] = buf[n - 1 - i], buf[i]
	}
	return n
}

// The branch of `parent` that leads to link row `to`.
branch_to :: proc(parent, to: i32) -> sim.Branch {
	for k in 0 ..< sim.MAX_BRANCHES {
		if b := sim.row_branch(sim.attack_row(parent), k); b.to == to {return b}
	}
	return {}
}

// The pad of the follow-up press into link row `to` (its button plus the direction of the branch).
link_pad :: proc(parent, to: i32) -> Input {
	p := Input{sim.attack_button(to)}
	#partial switch branch_to(parent, to).dir {
	case .D:
		p += {.Down}
	case .F:
		p += {.Right}
	case .B:
		p += {.Left}
	case .DF:
		p += {.Down, .Right}
	case .DB:
		p += {.Down, .Left}
	}
	return p
}

// Measured frame advantage of attack row `id`: P1 swings once, P2 holds `def` (a blocking pose or nothing) or, with `ch`,
// starts its own 40 f Absolute so the hit lands in its startup (a counter-hit). A string link (`1,2`) is measured from its own
// start: P1 presses the starter at step 2 and the follow-up button as the window opens, both are blocked / hit, and the
// advantage is read at the end of the link. The defender stands at the wall behind it so a held back cannot walk out of range.
// Returns the steps by which the attacker is free before the defender (attacker leaves Attack / defender leaves its stun),
// the stun kind seen, and whether the hit registered. Drives the real sim (no private access needed).
measure_advantage :: proc(id: i32, def: Input, ch := false) -> (adv: int, kind: sim.Hit_Kind, ok: bool) {
	// ADR 0034: a stance row needs its stance first: P1 holds `d` until it is a FULL crouch (the pending window of the first Down press,
	// then FULL_CROUCH_FRAMES of posture); the press then comes with the release (WS) or with d/f (FC), so every step index shifts by `lead`
	lead := sim.attack_row(id).stance == .Any ? 0 : int(sim.VERT_PENDING_DOWN + sim.FULL_CROUCH_FRAMES) + 3
	s: sim.Game_State
	sim.init(&s)
	s.fighters[0].pos = {sim.ARENA_RADIUS - sim.FIXED_ONE * 12 / 10, 0}
	s.fighters[1].pos = {sim.ARENA_RADIUS, 0}
	chain: [8]i32
	cn := chain_of(id, &chain)
	press: [8]int // the step each row of the chain is pressed: the first move at step 2, a follow-up on the first step its window opens (the press step is frame 1 of the link)
	press[0] = 2 + lead
	for k in 1 ..< cn {
		press[k] = press[k - 1] + int(branch_to(chain[k - 1], chain[k]).from) - 1
	}
	a_free, d_free := -1, -1
	was_a, was_d := false, false
	for i in 0 ..< 220 + lead {
		p1, p2 := Input{}, def
		if i < press[0] && lead > 0 {p1 = {.Down}} // the stance: `d` held right up to the press step
		for k in 0 ..< cn {
			if i == press[k] {p1 = k == 0 ? move_pad(chain[0]) : link_pad(chain[k - 1], chain[k])}
		}
		if ch && i == press[0] {p2 = {.Down, .Right, .B3}} // P2 d/b+3 = the graybox Absolute (row 20, 40 f startup)
		sim.step(&s, {p1, p2})
		a, d := &s.fighters[0], &s.fighters[1]
		in_a := a.state == .Attack
		in_d := d.state == .Hit_Stun || d.state == .Block_Stun
		if was_a && !in_a && a_free < 0 {a_free = i}
		if was_d && !in_d && d_free < 0 {d_free = i}
		was_a, was_d = was_a || in_a, was_d || in_d
		if a_free >= 0 && d_free >= 0 {break}
	}
	kind = sim.Hit_Kind(s.fighters[0].out_kind)
	return d_free - a_free, kind, a_free >= 0 && d_free >= 0
}

attack_section :: proc() {
	out("\n### 10.6 Attack frame data (Move_Def, ADR 0017 / 0019)\n\n")
	out("Data from `sim.ATTACKS`; `adv` columns are `sim.frame_advantage` (defender stun after the hit frame minus attacker active + recovery) and `sim` is the same number MEASURED by stepping the real sim (P1 swings at 1.2 m with the defender at the wall; block = back held, Low = d/b; CH = the defender starts its own 40 f Absolute (`d/b+3`, row 20), so the hit lands in its startup; a string link is measured from its own start after the starter, ADR 0019). `damage`, `chip` and `hitstop` are data only (health-free game, hitstop not applied). The Absolute knocks down, so it has no hit advantage. `src` = where the numbers come from (`Jin_TK8` = startup and advantage adopted from the reference list, `Placeholder` = our own, `Graybox` = the pre-Phase-1 test rows).\n\n")
	out("| Row | Input | Level | Startup | Active | Recovery | Total | Blockstun | Hitstun | CH hitstun | adv block | sim block | adv hit | sim hit | adv CH | sim CH | src | Verified |\n")
	out("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |\n")
	fails := 0
	rows := sim.ATTACKS
	for m in rows {
		if !sim.is_move_row(m.id) || m.stance != .Any {continue} // the stance rows (54.. , ADR 0034) have their own table below
		id := m.id
		block_pose := m.level == .Low ? Input{.Down, .Right} : Input{.Right} // P2 faces left: back = Right
		input := string_input(id)
		ch := m.ch_hitstun > 0 ? fmt.tprintf("%d", m.ch_hitstun) : "-"
		if m.level == .Absolute {
			out("| %s | %s | %v | %d | %d | %d | %d | %d | %d | %s | n/a (unblockable) | n/a | n/a (knockdown) | n/a | n/a | n/a | %v | yes |\n", m.name, input, m.level, m.startup, m.active, m.recovery, sim.attack_total(m), m.blockstun, m.hitstun, ch, m.source)
			continue
		}
		ab, hb, cb := sim.frame_advantage(m, .Blocked), sim.frame_advantage(m, .Hit), sim.frame_advantage(m, .Hit, true)
		// A link row of a string whose first hit decides the second: a Low starter is not blocked by the stand guard that blocks the
		// Mid link (and the crouch guard does not block a Mid), and a forced-crouch hit ducks a High link. Those cells have no measurement.
		na_block, na_hit := false, false
		{
			chain: [8]i32
			cn := chain_of(id, &chain)
			for k in 0 ..< cn - 1 {
				st := sim.attack_row(chain[k])
				// the pose that blocks `m` (stand for High / Mid, crouch for Low) must also block (or duck) every earlier hit of the string
				na_block = na_block || (m.level == .Low ? st.level == .Mid : st.level == .Low)
				na_hit = na_hit || (.Forced_Crouch in st.flags && m.level == .High)
			}
		}
		sb, kb, okb := measure_advantage(id, block_pose)
		sh, kh, okh := measure_advantage(id, {})
		sc, kc, okc := measure_advantage(id, {}, true)
		verified := "yes"
		if !na_block && (!okb || kb != .Blocked || sb != int(ab)) {verified = "FAIL"}
		if !na_hit && (!okh || kh != .Hit || sh != int(hb)) {verified = "FAIL"}
		if !na_hit && (!okc || kc != .Hit || sc != int(cb)) {verified = "FAIL"}
		if verified == "FAIL" {fails += 1}
		sbs := na_block ? "n/a" : fmt.tprintf("%+d", sb)
		shs := na_hit ? "n/a (ducked)" : fmt.tprintf("%+d", sh)
		scs := na_hit ? "n/a (ducked)" : fmt.tprintf("%+d", sc)
		out("| %s | %s | %v | %d | %d | %d | %d | %d | %d | %s | %+d | %s | %+d | %s | %+d | %s | %v | %s |\n", m.name, input, m.level, m.startup, m.active, m.recovery, sim.attack_total(m), m.blockstun, m.hitstun, ch, ab, sbs, hb, shs, cb, scs, m.source, verified)
	}
	out("\nAttack rows that did not verify: %d. Hand rows 9..15 are the singles, 16..19 the hand string links; rows 21..29 are the Phase 2 leg singles (row 20 is the graybox Absolute `d/b+3`, the only knockdown) and 30..32 the leg string links (advantage measured from the link). Rows 48..53 are the Phase 4 chords (ADR 0028: `1+2` `f+1+2` `d/f+1+2` `b+1+2` `3+4` `d+3+4`, one hit each; `d/f+1+2` and `3+4` are Placeholder rows, Jin has neither). Rows 33..47 are the Phase 3 hand + foot string links (ADR 0024: `1,3` `1,d+3` `1,3,4` `1,3,2` `1,3,2,1` `1,3,2,1,4` `1,2,3` `1,2,4` `2,4` `2,1,4` `d/f+1,4` `d/b+2,3` `d/b+2,2,3` `3,1` `3,1,4`), each measured from its own start after the whole chain; a cell is `n/a` when an earlier hit of the string is not blocked by the pose that blocks the link (a Low earlier in the string vs a stand guard). `d/f+2` / `f+4` declare `Launches_On_CH` and `b+3` / `b+4` `Crumple_On_CH`: only their `ch_hitstun` applies (juggles are Phase 10). `4` is Homing (tracking tested in `p2`, not part of the advantage). WS+1 / WS+2 / WS+4 (out of the crouch rise) are Phase 6, not built.\n", fails)
}

// Notation of a whole string: the first move, then each follow-up press (`1,d+3`, `d/b+2,2,3`).
string_input :: proc(id: i32) -> string {
	chain: [8]i32
	cn := chain_of(id, &chain)
	out := row_input(chain[0])
	for k in 1 ..< cn {
		b := branch_to(chain[k - 1], chain[k])
		pre := b.dir == .D ? "d+" : ""
		out = fmt.tprintf("%s,%s%d", out, pre, int(sim.attack_button(chain[k])) - int(sim.Button.B1) + 1)
	}
	return out
}

// Notation of the input of row `id` (`d/f+2`, `1`).
row_input :: proc(id: i32) -> string {
	m := sim.attack_row(id)
	pre: string
	switch m.dir {
	case .Neutral:
		pre = ""
	case .F:
		pre = "f+"
	case .B:
		pre = "b+"
	case .D:
		pre = "d+"
	case .DF:
		pre = "d/f+"
	case .DB:
		pre = "d/b+"
	}
	#partial switch m.chord {
	case .Hands:
		return fmt.tprintf("%s1+2", pre)
	case .Legs:
		return fmt.tprintf("%s3+4", pre)
	}
	n := int(sim.attack_button(id)) - int(sim.Button.B1) + 1
	switch m.stance { // ADR 0034: the reference notation (`ws1`, `FC.df+4`)
	case .Rising:
		return fmt.tprintf("ws%d", n)
	case .Full_Crouch:
		return fmt.tprintf("FC.%s%d", pre, n)
	case .Any:
	}
	return fmt.tprintf("%s%d", pre, n)
}

// The stance rows (Phase 6a, ADR 0034): WS (the Rising window after releasing a full crouch) and FC (a full crouch). Measured with the
// same driver as the table above after P1 has held `d` into a full crouch; the data columns are `sim.frame_advantage`.
stance_section :: proc() {
	out("\n### 10.7 Stance attack rows (Move_Def.stance, ADR 0034)\n\n")
	out("Rows whose command needs a stance: `WS` = the Rising window (a button pressed with or after the release of a FULL crouch), `FC` = a full crouch (11 f of posture). Measured like 10.6 after P1 held `d` into a full crouch (the press then comes with the release or with d/f); all four are `Unbufferable` (never started from a press made before the fighter was actionable, ADR 0034).\n\n")
	out("| Row | Input | Level | Startup | Active | Recovery | Total | Blockstun | Hitstun | adv block | sim block | adv hit | sim hit | src | Verified |\n")
	out("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |\n")
	fails := 0
	rows := sim.ATTACKS
	for m in rows {
		if !sim.is_move_row(m.id) || m.stance == .Any {continue}
		block_pose := m.level == .Low ? Input{.Down, .Right} : Input{.Right}
		ab, hb := sim.frame_advantage(m, .Blocked), sim.frame_advantage(m, .Hit)
		sb, kb, okb := measure_advantage(m.id, block_pose)
		sh, kh, okh := measure_advantage(m.id, {})
		verified := "yes"
		if !okb || kb != .Blocked || sb != int(ab) || !okh || kh != .Hit || sh != int(hb) {
			verified = "FAIL"
			fails += 1
		}
		out("| %s | %s | %v | %d | %d | %d | %d | %d | %d | %+d | %+d | %+d | %+d | %v | %s |\n", m.name, row_input(m.id), m.level, m.startup, m.active, m.recovery, sim.attack_total(m), m.blockstun, m.hitstun, ab, sb, hb, sh, m.source, verified)
	}
	out("\nStance rows that did not verify: %d.\n", fails)
}
