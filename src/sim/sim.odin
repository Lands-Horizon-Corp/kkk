package sim

// Deterministic 60 Hz fighting sim. See docs/systems/sim.md and ADR 0007.
// Imports nothing. All procs contextless. All state fields are 4 bytes.
//
// File map: fighter.odin (data, tuning) | input.odin (buttons, history, taps, Step_Ctx) |
// state.odin (STATE_TABLE, enter_state) | cancel.odin (cancel + interrupt tables) |
// states_ground / _dash / _side / _air / _combat / _knockdown.odin (the state handlers) |
// combat.odin (attack table, hit resolution) | push.odin (bodies, wall, facing) | sim.odin (this file).

init :: proc "contextless" (s: ^Game_State) {
	s^ = {}
	s.rng = RNG_DEFAULT_SEED
	s.fighters[0].pos = {fixed_neg(START_X), 0}
	s.fighters[1].pos = {START_X, 0}
	update_facing(s)
}

// Debug / test harness (NOT part of the input stream, never recorded for replay): puts fighter `idx`
// into Air_Hit as if the other fighter's knockdown attack had just hit it. `orientation` must be one
// of FUFA / FDFT / FUFT / FDFA (anything else becomes FUFT). The whole loop then plays out through
// step(). The fighter stays down KD_STAY_DEBUG_FRAMES (600 f), not GROUNDED_MAX_FRAMES, so the harness
// can lie there while wakeups are tested. Rollback code that wants this in a replay must record it itself.
force_knockdown :: proc "contextless" (s: ^Game_State, idx: int, orientation: Fighter_State) {
	if idx < 0 || idx > 1 {return}
	knock_down(&s.fighters[idx], s.fighters[1 - idx].pos, orientation, KD_STAY_DEBUG_FRAMES)
}

// Debug / test harness: back to the start state (exactly init).
reset_match :: proc "contextless" (s: ^Game_State) {
	init(s)
}

rng_next :: proc "contextless" (s: ^Game_State) -> u32 {
	x := s.rng == 0 ? u32(RNG_DEFAULT_SEED) : s.rng
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	s.rng = x
	return x
}

// FNV-1a over the raw bytes of the whole Game_State (rollback / desync check).
state_hash :: proc "contextless" (s: ^Game_State) -> u64 {
	h: u64 = 0xcbf29ce484222325
	bytes := ([^]u8)(s)[:size_of(Game_State)]
	for b in bytes {
		h ~= u64(b)
		h *= 0x100000001b3
	}
	return h
}

// The stages of update_fighter, in order. Documentation data: a test checks the names appear in this
// order in docs/systems/sim.md (section "Step order and rule priority").
@(private)
STEP_STAGES :: [?]string{"read_input", "cancel_table", "interrupt_table", "state_update", "state_control"}

// One fighter's logic for one step. THE ORDER BELOW IS THE RULE PRIORITY (docs/systems/sim.md):
//   1-3 read input (timers, history ring, hold tracking, press edges, tap tracker)
//   4   cancel table      (first eligible row wins; a cancel ends this step's logic)
//   5   interrupt table   (inline cancels; the step continues)
//   6   state.update      (timers / physics of the CURRENT state)
//   7   state.control     (input decisions of the state update left behind; ground rule list)
//   8   bt_gate           (idle states <-> back-turned states, hysteresis; runs after a cancel too)
@(private)
update_fighter :: proc "contextless" (f: ^Fighter, idx: int, inp: Input, dist: Fixed, toward: Vec2) -> (owed: i32) {
	c := read_step_input(f, idx, inp, dist)
	c.toward = toward
	if !try_cancel(f, idx, c.taps) {
		try_interrupt(f, &c)
		run_update(f, &c)
		run_control(f, &c)
	}
	bt_gate(f, &c)
	return c.owed
}

// Hostile / corrupted state (bad snapshot, bad packet, memory damage) is clamped back into the documented
// ranges at the top of every step, so nothing can get stuck forever (invalid enum, huge counters) or
// overflow. A strict no-op for every state the sim itself produces (golden hash unchanged).
@(private)
sanitize :: proc "contextless" (f: ^Fighter) {
	if !valid_state(f.state) {
		enter_state(f, .Neutral)
	}
	f.state_frame = clamp(f.state_frame, STATE_FRAME_FLOOR, STATE_FRAME_CAP)
	if f.tap_dir < TAP_NONE || f.tap_dir > TAP_DOWN {
		f.tap_dir = TAP_NONE
	}
	f.tap_timer = clamp(f.tap_timer, 0, max(DOUBLE_TAP_WINDOW_VERT, UP_DOUBLETAP_WINDOW))
	f.hold_age = clamp(f.hold_age, 0, 32)
	f.prejump_len = clamp(f.prejump_len, 0, PREJUMP_FRAMES)
	f.side_chain = clamp(f.side_chain, 0, SIDEWAYS_CHAIN_FRAMES + 1)
	f.down_held = clamp(f.down_held, 0, VERT_PENDING_DOWN)
	f.wr_grace_frames = clamp(f.wr_grace_frames, 0, WR_GRACE_FRAMES)
	if is_crouch_posture(f.state) && f.hold_age == 0 {
		f.hold_age = 1 // hostile / hand-built crouch with no counter: start counting
	}
	f.side_dir = clamp(f.side_dir, -1, 1)
	if f.hist_n < 0 || f.hist_n > HIST_N_CAP {
		f.hist_n = 0
	}
	f.cancel_mark = clamp(f.cancel_mark, 0, f.hist_n)
	f.cancel_n = clamp(f.cancel_n, 0, f.hist_n)
	f.btn_mark = clamp(f.btn_mark, 0, f.hist_n)
	f.last_cancel = clamp(f.last_cancel, 0, len(CANCEL_TABLE))
	sanitize_combat(f)
	f.prev_input &= ALL_BUTTONS_MASK
	for &h in f.input_hist {
		h &= ALL_BUTTONS_MASK
	}
	for &h in f.input_hist48 {
		h &= ALL_BUTTONS_MASK
	}
	f.free_mark = clamp(f.free_mark, 0, f.hist_n) // ADR 0034
	if f.state == .Jump || f.state == .Air_Hit { // the two airborne states share the bounds
		f.y = clamp(f.y, 0, JUMP_Y_CAP)
		f.vy = clamp(f.vy, -2 * JUMP_VY, 2 * JUMP_VY)
		f.jump_d = {clamp(f.jump_d.x, -FIXED_ONE, FIXED_ONE), clamp(f.jump_d.z, -FIXED_ONE, FIXED_ONE)}
	} else {
		f.y, f.vy, f.jump_d = 0, 0, {}
	}
	f.face = {clamp(f.face.x, -FIXED_ONE, FIXED_ONE), clamp(f.face.z, -FIXED_ONE, FIXED_ONE)}
	LIM :: ARENA_RADIUS + FIXED_ONE
	f.pos = {clamp(f.pos.x, -LIM, LIM), clamp(f.pos.z, -LIM, LIM)}
}

// Advances the whole game by one frame. Fighters are updated from pre-step positions so P1/P2 are symmetric.
step :: proc "contextless" (s: ^Game_State, raw_inputs: [2]Input) {
	sanitize(&s.fighters[0])
	sanitize(&s.fighters[1])
	// Input boundary (ADR 0018): junk bits dropped, opposite cardinals -> neutral; nothing else ever sees raw pads.
	inputs: [2]Input
	for i in 0 ..< 2 {
		inputs[i] = canonical_input(raw_inputs[i])
	}
	old := [2]Vec2{s.fighters[0].pos, s.fighters[1].pos}
	sep := vec2_sub(old[1], old[0])
	dist := vec2_length(sep)
	dir := vec2_normalize(sep)
	if dir.x == 0 && dir.z == 0 {
		dir = {FIXED_ONE, 0}
	}
	tangent := vec2_perp(dir)
	np: [2]Vec2
	pushed: [2]Fixed // how far each fighter's pushback asked to move it this step (ADR 0035)

	for i in 0 ..< 2 {
		f := &s.fighters[i]
		toward := i == 0 ? dir : vec2_neg(dir)
		owed := update_fighter(f, i, inputs[i], dist, toward)
		if starts_attack(f) { // the one realign of an attack: aim at the opponent as the move starts (ADR 0011)
			f.face = toward
		}
		d, orbit := run_motion(f, tangent, toward)
		if owed > 0 { // a cancelled single stood still for `owed` ticks: pay the restored state's motion back (ADR 0031)
			d = vec2_scale(d, FIXED_ONE * Fixed(1 + owed))
		}
		pb, amt := pushback_step(f, i, dir)
		pushed[i] = amt
		d = vec2_add(d, pb)
		p := vec2_add(old[i], d)
		if orbit {
			p = orbit_project(old[i], old[1 - i], p)
			if f.state == .Sidestep || f.state == .Sidewalk {
				p = wall_slide(old[i], p)
			}
		}
		np[i] = p
	}

	resolve_bodies(s, &np)
	if PUSHBACK_FEEL { // a defender the wall stopped hands what it could not slide to the attacker (it slides back instead of the defender sticking)
		for i in 0 ..< 2 {
			f := &s.fighters[i]
			if pushed[i] <= 0 || (f.state != .Hit_Stun && f.state != .Block_Stun) {continue}
			away := i == 0 ? vec2_neg(dir) : dir
			mv := vec2_sub(np[i], old[i])
			moved := Fixed((i64(mv.x) * i64(away.x) + i64(mv.z) * i64(away.z)) >> FIXED_SHIFT)
			short := (pushed[i] - clamp(moved, 0, pushed[i])) * WALL_SHARE_PCT / 100
			o := &s.fighters[1 - i]
			if short > 0 && slides_as_attacker(o) {
				o.push_left = min(o.push_left + short, FIXED_ONE)
			}
		}
	}
	s.fighters[0].pos = np[0]
	s.fighters[1].pos = np[1]
	resolve_combat(s) // hits use the final positions of this step; simultaneous and symmetric
	realign_facing(s)
	s.frame += 1
}
