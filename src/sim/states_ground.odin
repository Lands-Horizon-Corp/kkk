package sim

// Free ground states: Neutral, Walk_F/B, Run, Crouch, Crouch_Block, Rising, Guard.
// `ground_control` is the ONE ordered decision list for every free ground state; the order of
// GROUND_RULES is the priority (first applicable rule wins, nothing later can override it).

// One row of the ground decision list. `applies` reads the current state, so rows can limit
// themselves to walking / crouching / running fighters.
@(private)
Ground_Rule :: struct {
	name:    string,
	applies: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool,
	run:     proc "contextless" (f: ^Fighter, c: ^Step_Ctx),
}

// Priority, highest first (documented in docs/systems/sim.md, checked by a test).
@(private, rodata)
GROUND_RULES := [?]Ground_Rule {
	{"attack_start", rule_attack_applies, rule_attack_run}, // a buffered attack button beats every movement input
	{"dash_f", rule_dash_f_applies, rule_dash_f_run}, // f,f
	{"backdash", rule_backdash_applies, rule_backdash_run}, // b,b (also from Run)
	{"crouch_dash", rule_crouch_dash_applies, rule_crouch_dash_run}, // f, n, d, d/f (history ring)
	{"chain_up", rule_chain_up_applies, rule_chain_up_run}, // sideways chain grace: plain Up re-Sidesteps
	{"chain_down", rule_chain_down_applies, rule_chain_down_run},
	{"sidestep_down", rule_dd_applies, rule_dd_run}, // d,d
	{"sidestep_up", rule_uu_applies, rule_uu_run}, // u,u
	{"jump", rule_jump_applies, rule_jump_run}, // single Up press: Pre_Jump (no pending window for jumps)
	{"crouch_block", rule_crouch_block_applies, rule_crouch_block_run}, // d/b skips the Down pending window
	{"crouch_walk", rule_crouch_walk_applies, rule_crouch_walk_run}, // d/f: instant like d/b, moves forward slowly
	{"crouch", rule_crouch_applies, rule_crouch_run}, // Down held >= VERT_PENDING_DOWN, or already crouched
	{"run_hold", rule_run_hold_applies, rule_keep_state}, // Run keeps running while forward is held
	{"walk_f", rule_walk_f_applies, rule_walk_f_run},
	{"walk_b", rule_walk_b_applies, rule_walk_b_run},
	{"idle", rule_always, rule_idle_run}, // nothing held: Neutral
}

@(private)
is_walking :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Neutral || f.state == .Walk_F || f.state == .Walk_B
}

@(private)
is_crouching :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Crouch || f.state == .Crouch_Block || f.state == .Crouch_Walk
}

// Control of Neutral / Walk_F / Walk_B (and the tail of Run, Crouch, Sidewalk): first applicable rule wins.
@(private)
ground_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	for r in GROUND_RULES {
		if r.applies(f, c) {
			r.run(f, c)
			return
		}
	}
}

// Crouch / Crouch_Block / Crouch_Walk: releasing Down leaves the crouch posture (ADR 0014). From a FULL crouch
// (is_full_crouch, counted in hold_age) the fighter enters the Rising window (WS_WINDOW_FRAMES) unless back is held
// (Guard at once); from a partial crouch there is no window: b = Guard, otherwise Neutral with the ground rules run
// this step (f held walks, a jump press jumps), so no dead frame either way. hold_age already counts THIS step,
// so the frames spent in the posture are hold_age - 1.
@(private)
crouch_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if !c.dirs.down {
		full := f.hold_age - 1 >= FULL_CROUCH_FRAMES
		switch {
		case c.dirs.back:
			enter_guard(f, c) // b+1 / b+2 while releasing the crouch: the attack press still wins this step (ADR 0022)
		case full:
			enter_state(f, .Rising)
			if RISING_ATTACK {guard_attack(f, c)} // a button pressed with the release of the full crouch is a WS move on this very step (ADR 0034)
		case:
			enter_state(f, .Neutral)
			ground_control(f, c)
		}
		return
	}
	ground_control(f, c)
}

// THE end-of-recovery rule (ADR 0015), shared by every timed state that hands over to the held keys (Landing, Bt_Turn, the
// wake moves): u (only when `jump`) = Pre_Jump, d/b = Crouch_Block, b = Guard, d = Crouch, else Neutral, and the ground rules
// run the same step (update hands over to control), so there is no dead Neutral frame and f / attacks / taps keep their
// priority. `landing` = the jump out of a Landing is the short re-jump (RE_JUMP_FRAMES, no pending, no sidestep cancel);
// every other recovery takes the normal takeoff delay (diagonal when f / b is held).
@(private)
recover_free :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx, jump: bool, landing := false) {
	// ADR 0031: a movement press made up to MOVE_BUFFER_FRAMES before this step fires now (an attack press still wins; a Landing has its
	// own buffered cancel rows). The held keys below decide only when nothing was buffered.
	if !landing && buffered_move_start(f, c, f.state == .Hit_Stun || f.state == .Block_Stun) {return}
	switch {
	case jump && c.dirs.up:
		enter_state(f, .Pre_Jump)
		f.prejump_len = landing ? RE_JUMP_FRAMES : ((c.dirs.fwd || c.dirs.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES)
	case c.dirs.down && c.dirs.back:
		enter_state(f, .Crouch_Block)
	case c.dirs.back:
		enter_guard(f, c)
	case c.dirs.down && (landing || SMOOTH_RECOVER):
		enter_state(f, .Crouch)
	case c.dirs.fwd && landing && !SMOOTH_RECOVER:
		enter_state(f, .Walk_F)
	case:
		enter_state(f, .Neutral)
	}
}

// Run: closing in to RUN_STOP_DIST ends it (and arms wr_grace_frames), then ground rules decide.
@(private)
running_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	was_run := f.state == .Run
	if c.dist <= RUN_STOP_DIST {
		f.wr_grace_frames = WR_GRACE_FRAMES
		enter_state(f, .Neutral)
	}
	ground_control(f, c)
	// the key was released: the idle / walk rule above only ENTERED Neutral / Walk_B; the Neutral rules (a buffered attack,
	// d/b, taps) still run this step instead of one step late (a dead Neutral frame)
	if SMOOTH_RUN && was_run && f.state != .Run && is_walking(f) {
		ground_control(f, c)
	}
}

// Rising (the WS window of a full crouch) is locked for WS_WINDOW_FRAMES; the cancel table interrupts it (b, d, d/b, taps).
@(private)
rising_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	expire_to_neutral(f, RISING_FRAMES)
	if RISING_ATTACK && f.state == .Rising { // still inside the window: a button press is a WS move at once (ADR 0034); Neutral runs the ground rules
		guard_attack(f, c)
	}
}

// Guard is a locked stance for GUARD_FRAMES (blocks High/Mid); only the cancel table can interrupt it.
@(private)
guard_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	expire_to_neutral(f, GUARD_FRAMES)
	if f.state == .Guard { // still guarding: a buffered attack press starts its move at once (ADR 0022); Neutral runs the ground rules
		guard_attack(f, c)
	}
}

@(private)
motion_walk_f :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, WALK_F_SPEED), false
}

@(private)
motion_walk_b :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, fixed_neg(WALK_B_SPEED)), false
}

@(private)
motion_crouch_walk :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, CROUCH_WALK_SPEED), false
}

@(private)
motion_run :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, RUN_SPEED), false
}

// ---- rule predicates / actions (one pair per GROUND_RULES row, same order) ----

@(private)
rule_always :: proc "contextless" (_: ^Fighter, _: ^Step_Ctx) -> bool {
	return true
}

@(private)
rule_keep_state :: proc "contextless" (_: ^Fighter, _: ^Step_Ctx) {}

@(private)
rule_attack_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return can_start_attack(f) && attack_buffered(f, c.idx) != 0
}

// States a buffered attack press may start a move from: the walking and crouching ground states, Run (a held `f` no longer
// blocks it), Guard (a stance, not a lockout for attacks: blocked, then punish at once; ADR 0022) and Rising (the WS window, ADR 0034).
@(private)
can_start_attack :: proc "contextless" (f: ^Fighter) -> bool {
	return is_walking(f) || is_crouching(f) || f.state == .Run || f.state == .Guard || (RISING_ATTACK && f.state == .Rising)
}

// Enters Guard and gives a buffered attack press its chance on the SAME step (Guard has no control pass: it is a timed state).
@(private)
enter_guard :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	enter_state(f, .Guard)
	guard_attack(f, c)
}

// Guard and Rising: only the attack rule of the ground list (movement stays the cancel table's business).
@(private)
guard_attack :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if rule_attack_applies(f, c) {
		rule_attack_run(f, c)
	}
}

@(private)
rule_attack_run :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	start_attack(f, attack_buffered(f, c.idx))
}

@(private)
rule_dash_f_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.f && is_walking(f)
}

@(private)
rule_dash_f_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	consume_inputs(f)
	enter_state(f, .Dash_F)
}

@(private)
rule_backdash_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.b && (is_walking(f) || f.state == .Run)
}

@(private)
rule_backdash_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	consume_inputs(f)
	enter_state(f, .Backdash)
}

@(private)
rule_crouch_dash_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return (is_walking(f) || is_crouching(f)) && crouch_dash_input(f, c.idx)
}

@(private)
rule_crouch_dash_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	consume_inputs(f)
	enter_state(f, .Crouch_Dash)
}

@(private)
rule_chain_up_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return f.side_chain > 0 && c.edges.up && !c.dirs.fwd && !c.dirs.back
}

@(private)
rule_chain_up_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	start_sidestep(f, 1)
}

@(private)
rule_chain_down_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return f.side_chain > 0 && c.edges.down && !c.dirs.fwd && !c.dirs.back
}

@(private)
rule_chain_down_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	start_sidestep(f, -1)
}

@(private)
rule_dd_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.d
}

@(private)
rule_dd_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	consume_inputs(f)
	start_sidestep(f, -1)
}

@(private)
rule_uu_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.u
}

@(private)
rule_uu_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	consume_inputs(f)
	start_sidestep(f, 1)
}

@(private)
rule_jump_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.edges.up
}

@(private)
rule_jump_run :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	// f/b already held on the press frame: diagonal jump skips the pending window.
	f.prejump_len = (c.dirs.fwd || c.dirs.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES
	enter_state(f, .Pre_Jump)
}

@(private)
rule_crouch_block_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.down && c.dirs.back
}

@(private)
rule_crouch_block_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Crouch_Block)
}

@(private)
rule_crouch_walk_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.down && c.dirs.fwd && f.state != .Run // a running fighter keeps the run rules
}

@(private)
rule_crouch_walk_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Crouch_Walk)
}

@(private)
rule_crouch_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.down && (is_crouching(f) || f.down_held >= VERT_PENDING_DOWN)
}

@(private)
rule_crouch_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Crouch)
}

@(private)
rule_run_hold_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return f.state == .Run && c.dirs.fwd
}

@(private)
rule_walk_f_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.fwd
}

@(private)
rule_walk_f_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Walk_F)
}

@(private)
rule_walk_b_applies :: proc "contextless" (_: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.back
}

@(private)
rule_walk_b_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Walk_B)
}

@(private)
rule_idle_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	enter_if_changed(f, .Neutral)
}
