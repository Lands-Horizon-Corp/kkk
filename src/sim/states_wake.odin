package sim

// Getting up from the ground (ADR 0010, docs/systems/grounded.md): the input rules of the four grounded
// states, Wake_Crouch, the rolls, Wake_Backdash, the landing tech rolls and the wake attacks.
// Priority lives in WAKE_RULES (first applicable row wins), checked against sim.md by a test.
// Everything here is chain state (is_knockdown_state): kd_orient / kd_stay ride along and are wiped by
// enter_state when the fighter leaves the chain.

// One row of the grounded decision list (same shape as GROUND_RULES).
@(private)
Wake_Rule :: struct {
	name:    string,
	applies: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool,
	run:     proc "contextless" (f: ^Fighter, c: ^Step_Ctx),
}

// Priority, highest first (documented in docs/systems/sim.md, checked by a test). Wake attacks beat
// rolls, rolls beat the plain stand-up so `u,u` / `d,d` never flicker through Wake_Stand / Wake_Crouch.
@(private, rodata)
WAKE_RULES := [?]Wake_Rule {
	{"spring_kick", rule_spring_applies, rule_spring_run}, // f/b + 3+4, FUFA / FDFT only
	{"toe_kick", rule_toe_applies, rule_toe_run}, // d + 3 / 4, FUFA / FUFT only
	{"wake_low_kick", rule_low_kick_applies, rule_low_kick_run}, // 3
	{"wake_mid_kick", rule_mid_kick_applies, rule_mid_kick_run}, // 4
	{"side_roll_r", rule_side_r_applies, rule_side_r_run}, // d+1: foreground (-z)
	{"roll_fl", rule_roll_fl_applies, rule_roll_fl_run}, // u/f (both within 1 frame): diagonal forward + background
	{"roll_fr", rule_roll_fr_applies, rule_roll_fr_run}, // d/f (both within 1 frame): diagonal forward + foreground
	{"side_roll_l", rule_side_l_applies, rule_side_l_run}, // u (tapped or held, also u/b), or 1: background (+z)
	{"wake_crouch", rule_wake_crouch_applies, rule_wake_crouch_run}, // d or d/b (tapped or held): rise into a crouch
	{"roll_f", rule_roll_f_applies, rule_roll_f_run}, // f alone: Roll_F
	{"roll_b", rule_roll_b_applies, rule_roll_b_run}, // b alone: Roll_B
}

// FUFA / FDFT / FUFT / FDFA: lie flat, read the wake rules, auto-rise after kd_stay frames.
@(private)
grounded_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	for r in WAKE_RULES {
		if r.applies(f, c) {
			r.run(f, c)
			return
		}
	}
	if f.state_frame >= f.kd_stay {
		enter_state(f, .Wake_Stand)
	}
}

// ---- shared helpers ----

// A button press edge `ago` frames back that no earlier action has consumed.
@(private)
button_edge_at :: proc "contextless" (f: ^Fighter, b: Button, ago: int) -> bool {
	return live(f, ago) && b in hist_input(f, ago) && b not_in hist_input(f, ago + 1)
}

// What the fighter does when a wake move ends: rise into a jump if Up is still held, else guard when
// back (d/b = crouch block) is held (no dead Neutral frame), else Neutral with the ground rules running
// the same step (update hands over to control).
@(private)
recover_free :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx, jump: bool) {
	switch {
	case jump && c.dirs.up:
		enter_state(f, .Pre_Jump)
		f.prejump_len = (c.dirs.fwd || c.dirs.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES
	case c.dirs.down && c.dirs.back:
		enter_state(f, .Crouch_Block)
	case c.dirs.back:
		enter_state(f, .Guard)
	case:
		enter_state(f, .Neutral)
	}
}

// Enters a move out of the grounded states: the inputs read so far are spent.
@(private)
begin_wake :: proc "contextless" (f: ^Fighter, st: Fighter_State) {
	consume_inputs(f)
	f.hold_age = 0
	enter_state(f, st)
}

// Wake kick presses resolve WAKE_KICK_DELAY frames late so a 3+4 chord pressed a frame apart is read as a chord.
// Returns which kick buttons have a matured press and whether both buttons were down in the last two frames.
@(private)
read_kicks :: proc "contextless" (f: ^Fighter) -> (k3, k4, chord: bool) {
	k3 = button_edge_at(f, .B3, WAKE_KICK_DELAY)
	k4 = button_edge_at(f, .B4, WAKE_KICK_DELAY)
	if !k3 && !k4 {return}
	h0, h1 := hist_input(f, 0), hist_input(f, 1)
	chord = (.B3 in h0 || .B3 in h1) && (.B4 in h0 || .B4 in h1)
	return
}

// A direction held now or on the frame before (the chord grace delays the kick by WAKE_KICK_DELAY frames).
@(private)
held_recently :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	return rel_active(idx, hist_input(f, 0), d) || rel_active(idx, hist_input(f, 1), d)
}

@(private)
may_spring :: proc "contextless" (st: Fighter_State) -> bool {
	return st == .FUFA || st == .FDFT
}

@(private)
may_toe :: proc "contextless" (st: Fighter_State) -> bool {
	return st == .FUFA || st == .FUFT
}

// ---- grounded rules ----

@(private)
rule_spring_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	k3, k4, chord := read_kicks(f)
	return (k3 || k4) && chord && (held_recently(f, c.idx, .Fwd) || held_recently(f, c.idx, .Back)) && may_spring(f.state)
}

@(private)
rule_spring_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Spring_Kick)
}

@(private)
rule_toe_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	k3, k4, _ := read_kicks(f)
	return (k3 || k4) && held_recently(f, c.idx, .Down) && may_toe(f.state)
}

@(private)
rule_toe_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Toe_Kick)
}

@(private)
rule_low_kick_applies :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) -> bool {
	k3, _, _ := read_kicks(f)
	return k3
}

@(private)
rule_low_kick_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Wake_Low_Kick)
}

@(private)
rule_mid_kick_applies :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) -> bool {
	_, k4, _ := read_kicks(f)
	return k4
}

@(private)
rule_mid_kick_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Wake_Mid_Kick)
}

// Direction timing (ADR 0012). A direction counts as "recent" when it is down now or was down one frame ago, so two
// keys pressed within 1 frame of each other are one chord. A PLAIN direction (u, d, f, b alone) fires one frame
// after its press edge (or at once for a key already down when the body settles), which is the time the second
// key of a diagonal has to arrive; a diagonal fires on the first frame both of its keys are recent.
@(private)
dir_recent :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	return held_recently(f, idx, d)
}

@(private)
dir_fire :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	now := rel_active(idx, hist_input(f, 0), d)
	return (now && !dir_pressed_at(f, idx, d, 0)) || dir_pressed_at(f, idx, d, 1)
}

// d+1 only (plain d is Wake_Crouch now): the button is the press, no delay.
@(private)
rule_side_r_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.dirs.down && button_edge_at(f, .B1, 0)
}

@(private)
rule_side_r_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Side_Roll_R)
}

@(private)
rule_roll_fl_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return dir_recent(f, c.idx, .Up) && dir_recent(f, c.idx, .Fwd) && !c.dirs.down && !kick_maturing(f)
}

@(private)
rule_roll_fl_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Roll_FL)
}

@(private)
rule_roll_fr_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return dir_recent(f, c.idx, .Down) && dir_recent(f, c.idx, .Fwd) && !c.dirs.up && !kick_maturing(f)
}

@(private)
rule_roll_fr_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Roll_FR)
}

@(private)
rule_side_l_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return button_edge_at(f, .B1, 0) || (dir_fire(f, c.idx, .Up) && !dir_recent(f, c.idx, .Fwd) && !kick_maturing(f))
}

@(private)
rule_side_l_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Side_Roll_L)
}

// A 3 / 4 press that has not matured yet (WAKE_KICK_DELAY): the direction keys of the same chord must not
// start a roll before the kick rules can read them (f + 3 + 4 spring kick, d + 3 toe kick).
@(private)
kick_maturing :: proc "contextless" (f: ^Fighter) -> bool {
	for k in 0 ..< WAKE_KICK_DELAY {
		if button_edge_at(f, .B3, k) || button_edge_at(f, .B4, k) {return true}
	}
	return false
}

// d or d/b while lying (tapped or held, not d/f): rise into a crouch (Wake_Crouch, then Crouch / Crouch_Block while
// held). Down is the low shield, never a roll.
@(private)
rule_wake_crouch_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return dir_fire(f, c.idx, .Down) && !dir_recent(f, c.idx, .Fwd) && !kick_maturing(f)
}

@(private)
rule_wake_crouch_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Wake_Crouch)
}

// f / b alone while lying: a roll on the press (see the timing note above). u or d recent belongs to the rows above.
// Wake_Backdash is not a lying input; it is the roll_tap_watch cancel of Roll_B (second b held, see below).
@(private)
rule_roll_f_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return dir_fire(f, c.idx, .Fwd) && !dir_recent(f, c.idx, .Up) && !dir_recent(f, c.idx, .Down) && !kick_maturing(f)
}

@(private)
rule_roll_f_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Roll_F)
}

@(private)
rule_roll_b_applies :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return dir_fire(f, c.idx, .Back) && !dir_recent(f, c.idx, .Up) && !dir_recent(f, c.idx, .Down) && !kick_maturing(f)
}

@(private)
rule_roll_b_run :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	begin_wake(f, .Roll_B)
}

// ---- Wake_Stand / Wake_Crouch ----

// Wake_Stand: WAKE_STAND_FRAMES, then the recovery rule (u held = Pre_Jump, d/b = Crouch_Block, b = Guard, else Neutral).
@(private)
wake_stand_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame >= WAKE_STAND_FRAMES {
		recover_free(f, c, true)
	}
}

// Wake_Crouch: WAKE_CROUCH_FRAMES, then Crouch / Crouch_Block while Down is still held, else a normal recovery.
@(private)
wake_crouch_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame < WAKE_CROUCH_FRAMES {return}
	switch {
	case c.dirs.down && c.dirs.back:
		enter_state(f, .Crouch_Block)
	case c.dirs.down:
		enter_state(f, .Crouch)
	case:
		recover_free(f, c, false)
	}
}

// ---- rolls (Roll_F / Roll_B / Side_Roll_L / Side_Roll_R): no cancel row has them as a source ----

// End of a roll (all four share it): a 2nd tap of the roll's direction during the first roll (roll_tap_watch)
// chains exactly one more roll of the same kind (ROLL_CHAIN_MAX = 2, room check in roll_chain_ok); holding the
// key never chains. Otherwise the fighter stands up (Wake_Stand ends in recover_free: a key still held then
// walks / guards / crouches). The 2nd roll is re-entered through enter_state (restart: exit + enter hooks),
// with no frame in between; kd_stay carries the ordinal.
@(private)
roll_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	length: i32 = ROLL_FRAMES
	if f.state == .Side_Roll_L || f.state == .Side_Roll_R {
		length = SIDE_ROLL_FRAMES
	}
	roll_tap_watch(f, c)
	if f.state == .Wake_Backdash {return}
	if f.state_frame < length {return}
	queued := f.hold_age > 0 && f.kd_stay == 1 // a 2nd tap landed inside the double-tap window
	if queued && roll_chain_ok(f, c) {
		n := f.kd_stay + 1
		enter_state(f, f.state)
		f.kd_stay = n // enter_roll_first / enter_side_roll_* reset it to 1; the chain count rides on through the restart
		f.hold_age = 0 // the queued tap is spent
		return
	}
	enter_state(f, .Wake_Stand)
}

// All four rolls, first roll of a chain only: a 2nd press of the roll's direction inside DOUBLE_TAP_WINDOW queues
// exactly one more roll (hold_age > 0 = queued; read_step_input counts it on, the cap of 2 for taps is the
// kd_stay == 1 test, a 3rd tap changes nothing). If that 2nd b is still held TAP_MAX_FRAMES + 1 frames later on
// Roll_B, the roll is cancelled into Wake_Backdash (the old "b,b held" input, now judged inside the first roll).
@(private)
roll_tap_watch :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.kd_stay != 1 {return}
	if f.hold_age == 0 {
		// the plain keys start one frame after their press (timing note above), so their limit is one frame shorter
		limit: i32 = DOUBLE_TAP_WINDOW
		if f.state == .Roll_F || f.state == .Roll_B || f.state == .Side_Roll_L {limit -= 1}
		if f.state_frame <= limit && live(f, 0) && roll_retap(f, c.idx) {
			f.hold_age = 1
		}
		return
	}
	if f.state != .Roll_B || !live(f, TAP_MAX_FRAMES) || !dir_pressed_at(f, c.idx, .Back, TAP_MAX_FRAMES) {return}
	for k in 0 ..= TAP_MAX_FRAMES {
		if !rel_active(c.idx, hist_input(f, k), .Back) {return}
	}
	begin_wake(f, .Wake_Backdash)
}

// A new tap of the roll's own input this frame: the direction key's press edge (Roll_F f, Roll_B b, Side_Roll_L u
// or 1, Side_Roll_R the 1 of d+1), or for a diagonal a press edge of either key while the other is recent (the same u/f or d/f chord).
@(private)
roll_retap :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	edge :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
		return dir_pressed_at(f, idx, d, 0)
	}
	#partial switch f.state {
	case .Roll_F:
		return edge(f, idx, .Fwd)
	case .Roll_B:
		return edge(f, idx, .Back)
	case .Side_Roll_L:
		return edge(f, idx, .Up) || (button_edge_at(f, .B1, 0) && !dir_recent(f, idx, .Down))
	case .Side_Roll_R:
		return button_edge_at(f, .B1, 0) && dir_recent(f, idx, .Down) // d+1 again
	case .Roll_FL:
		return (edge(f, idx, .Fwd) && dir_recent(f, idx, .Up)) || (edge(f, idx, .Up) && dir_recent(f, idx, .Fwd))
	case .Roll_FR:
		return (edge(f, idx, .Fwd) && dir_recent(f, idx, .Down)) || (edge(f, idx, .Down) && dir_recent(f, idx, .Fwd))
	}
	return false
}

// Is there room for the queued 2nd roll? The room is measured the way step() moves the roll:
// the proposed end point goes through the same orbit projection / arena clamp, and a roll that could travel less
// than ROLL_CHAIN_MIN_ROOM (pushbox in front, wall behind or around) drops the 2nd roll: the fighter just stands up.
@(private)
roll_chain_ok :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	if f.kd_stay < 1 || f.kd_stay >= ROLL_CHAIN_MAX {return false}
	dir := c.idx == 0 ? c.toward : vec2_neg(c.toward) // unit vector P1 -> P2
	room: Fixed
	#partial switch f.state {
	case .Roll_F:
				room = c.dist - PUSHBOX_MIN_DIST
	case .Roll_B:
				room = vec2_length(vec2_sub(clamp_arena(vec2_add(f.pos, along_dir(c.toward, fixed_neg(ROLL_DISTANCE)))), f.pos))
	case .Roll_FL, .Roll_FR:
		// forward part against the pushbox, the whole diagonal against the arena clamp; both must leave >= MIN_ROOM
		p := vec2_add(f.pos, vec2_scale(c.toward, ROLL_DIAG_SPEED * ROLL_FRAMES))
		p = vec2_add(p, vec2_scale(vec2_perp(dir), ROLL_DIAG_SPEED * ROLL_FRAMES * roll_sign(f.state)))
		room = min(c.dist - PUSHBOX_MIN_DIST, vec2_length(vec2_sub(clamp_arena(p), f.pos)))
	case .Side_Roll_L, .Side_Roll_R:
				p := vec2_add(f.pos, vec2_scale(vec2_perp(dir), SIDE_ROLL_DISTANCE * roll_sign(f.state)))
		p = orbit_project(f.pos, vec2_add(f.pos, vec2_scale(c.toward, c.dist)), p)
		room = vec2_length(vec2_sub(clamp_arena(p), f.pos))
	case:
		return false
	}
	return room >= ROLL_CHAIN_MIN_ROOM
}

// A roll that ends in Wake_Stand marks it (kd_stay) so the rig rises from a crouch instead of from lying.
// A hit that interrupts the roll leaves the chain and enter_state wipes the marker with the rest.
@(private)
roll_exit :: proc "contextless" (f: ^Fighter) {
	f.kd_stay = KD_STAY_AFTER_ROLL
}

// The first roll of a chain starts the count (a chained roll sets it again after the restart, see roll_update).
@(private)
enter_roll_first :: proc "contextless" (f: ^Fighter) {
	f.kd_stay = 1
}

@(private)
enter_side_roll_l :: proc "contextless" (f: ^Fighter) {
	enter_roll_l(f)
	f.kd_stay = 1
}

@(private)
enter_side_roll_r :: proc "contextless" (f: ^Fighter) {
	enter_roll_r(f)
	f.kd_stay = 1
}

// Side rolls and tech rolls: L = background (+z, side_dir +1), R = foreground (-z, side_dir -1), like Sidestep.
@(private)
enter_roll_l :: proc "contextless" (f: ^Fighter) {
	f.side_dir = 1
}

@(private)
enter_roll_r :: proc "contextless" (f: ^Fighter) {
	f.side_dir = -1
}

@(private)
roll_sign :: proc "contextless" (st: Fighter_State) -> Fixed {
	return (st == .Side_Roll_L || st == .Tech_Roll_L || st == .Roll_FL) ? 1 : -1
}

@(private)
motion_roll_f :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, ROLL_SPEED), false
}

// Diagonal roll: the radial part of Roll_F and the tangent part of a side roll, each ROLL_DIAG_SPEED (total ROLL_SPEED).
// No orbit projection: the radial part really changes the distance (the pushbox stops it like Roll_F).
@(private)
motion_roll_diag :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_add(along_dir(toward, ROLL_DIAG_SPEED), vec2_scale(tangent, ROLL_DIAG_SPEED * roll_sign(f.state))), false
}

@(private)
motion_roll_b :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, fixed_neg(ROLL_SPEED)), false
}

@(private)
motion_side_roll :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_scale(tangent, SIDE_ROLL_SPEED * roll_sign(f.state)), true
}

// ---- Wake_Backdash ----

@(private)
wake_backdash_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame >= WAKE_BACKDASH_FRAMES {
		recover_free(f, c, false)
	}
}

@(private)
motion_wake_backdash :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	if f.state_frame < WAKE_BACKDASH_RISE {return}
	return along_dir(toward, fixed_neg(WAKE_BACKDASH_SPEED)), false
}

// ---- tech rolls (landing window = Kd_Bounce frames 0..KD_BOUNCE_FRAMES-1) ----

// 1 / 2 pressed this frame = Tech_Roll_L, 3 / 4 = Tech_Roll_R, back held = Quick_Back_Roll. Only when the
// knockdown row allows tech (kd_can_tech). A tech roll skips the grounded state completely.
@(private)
try_tech :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if !kd_can_tech(f) {return}
	pressed := hist_input(f, 0) - hist_input(f, 1)
	to: Fighter_State
	switch {
	case .B1 in pressed || .B2 in pressed:
		to = .Tech_Roll_L
	case .B3 in pressed || .B4 in pressed:
		to = .Tech_Roll_R
	case c.dirs.back:
		to = .Quick_Back_Roll
	case .Up in pressed && c.dirs.up: // a plain Up press; every tech button above wins on the same frame
		to = .Quick_Stand
	case:
		return
	}
	begin_wake(f, to)
}

// Quick_Stand: a lockout rise (QUICK_STAND_FRAMES) with no roll, then the usual end-of-recovery rule.
@(private)
quick_stand_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame >= QUICK_STAND_FRAMES {
		recover_free(f, c, true)
	}
}

// Tech rolls end standing: back / d/b held = Guard / Crouch_Block at once, else Neutral (ground rules run this step).
@(private)
tech_roll_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame >= TECH_ROLL_FRAMES {
		recover_free(f, c, false)
	}
}

@(private)
quick_back_roll_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame < QUICK_BACK_ROLL_FRAMES {return}
	enter_state(f, c.dirs.down && c.dirs.back ? Fighter_State.Crouch_Block : Fighter_State.Guard)
}

@(private)
motion_tech_roll :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_scale(tangent, TECH_ROLL_SPEED * roll_sign(f.state)), true
}

@(private)
motion_quick_back_roll :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, fixed_neg(QUICK_BACK_ROLL_SPEED)), false
}

// ---- wake attacks (rows 5..8 of ATTACKS; hit / block / stun / pushback = the normal resolve_combat) ----

// The state IS the row: enter seeds atk / has_hit, the shared Attack exit hook drops them.
@(private)
enter_wake_attack :: proc "contextless" (f: ^Fighter) {
	f.atk = wake_attack_id(f.state)
	f.has_hit = 0
}

// Locked for startup + active + recovery; a move that never connected is recorded as a whiff.
// Afterwards the fighter stands (guard buffering as everywhere else).
@(private)
wake_attack_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	row := attack_row(wake_attack_id(f.state))
	if f.state_frame < attack_total(row) {return}
	if f.has_hit == 0 {
		record_out(f, .Whiff, row.level)
	}
	recover_free(f, c, false)
}

// Spring_Kick springs ~1 m forward along its locked facing; the pushbox stops it at 0.90 m.
@(private)
motion_spring_kick :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	if f.state_frame >= SPRING_KICK_MOVE_FRAMES {return}
	return along_dir(toward, SPRING_KICK_SPEED), false
}
