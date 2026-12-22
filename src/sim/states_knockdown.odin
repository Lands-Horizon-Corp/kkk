package sim

// Knockdown loop (ADR 0009): Air_Hit -> Kd_Bounce -> FUFA / FDFT / FUFT / FDFA -> Wake_Stand -> Neutral.
// Every state here is a LOCKOUT: no input is read, no juggle, no second knockdown. The trigger is an
// attack row with `knockdown` (combat.odin) or the debug harness `force_knockdown` (sim.odin).

// The four flat orientations. They behave identically in the sim; the render rig and later wakeup
// attacks tell them apart.
is_grounded_state :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .FUFA, .FDFT, .FUFT, .FDFA:
		return true
	}
	return false
}

// Every state of the knockdown -> wakeup chain: the fighter carries kd_orient / kd_stay in all of them and
// both are wiped when the chain ends (enter_state clears them for any state outside it).
is_knockdown_state :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand, .Wake_Crouch,
	     .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash,
	     .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Quick_Stand,
	     .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick:
		return true
	}
	return false
}

// The four chainable rolls (hold-to-keep-rolling). Tech rolls and Quick_Back_Roll are NOT in it.
is_roll_state :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R:
		return true
	}
	return false
}

// The lockout part of the chain: a hit on these is recorded on the attacker and does nothing to the
// defender (no juggle, no second knockdown, no stun) and their facing is locked. Rolls, tech rolls,
// Wake_Backdash and the wake attacks are NOT lockouts: a hit that reaches them interrupts them.
is_lockout_state :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand, .Wake_Crouch, .Quick_Stand:
		return true
	}
	return false
}

// The grounded orientation of a chain fighter without the KD_NO_TECH flag.
kd_orientation :: proc "contextless" (f: ^Fighter) -> Fighter_State {
	return Fighter_State(f.kd_orient & ~i32(KD_NO_TECH))
}

// Can this knockdown be teched in the Kd_Bounce window? (the attack row's `can_tech`, stored at impact)
kd_can_tech :: proc "contextless" (f: ^Fighter) -> bool {
	return f.kd_orient & KD_NO_TECH == 0
}

// Launches `d` away from `attacker` (radial axis) into Air_Hit. Works from the ground and from the
// air (the arc starts at the fighter's current height). The facing is re-aimed at the attacker and
// stays locked for the whole loop, so the orientation is relative to the attacker at impact.
// `tech` = the Kd_Bounce window accepts a tech roll (the attack row's can_tech).
@(private)
knock_down :: proc "contextless" (d: ^Fighter, attacker: Vec2, orient: Fighter_State, stay: i32, tech := true) {
	away := vec2_normalize(vec2_sub(d.pos, attacker))
	if away.x == 0 && away.z == 0 {
		away = vec2_neg(d.face)
	}
	if away.x == 0 && away.z == 0 {
		away = {FIXED_ONE, 0}
	}
	y := d.y // the old state's exit hook (Jump) zeroes it; an airborne victim keeps its height
	d.hold_age, d.prejump_len, d.push_left = 0, 0, 0
	enter_state(d, .Air_Hit)
	d.y = y
	d.vy = AIR_HIT_VY
	d.jump_d = vec2_scale(away, AIR_HIT_KNOCK_SPEED)
	d.face = vec2_neg(away)
	d.kd_orient = i32(is_grounded_state(orient) ? orient : Fighter_State.FUFT) | (tech ? 0 : KD_NO_TECH)
	d.kd_stay = stay
}

// Air_Hit: integrate the arc like Jump; touching the floor starts the bounce.
@(private)
air_hit_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	f.y += f.vy
	f.vy -= GRAVITY
	if f.y > 0 {return}
	enter_state(f, .Kd_Bounce)
	try_tech(f, c) // the landing step is bounce frame 0 of the tech window
}

// Leaving Air_Hit: on the floor with no airborne velocity (kd_orient survives into Kd_Bounce).
@(private)
air_hit_exit :: proc "contextless" (f: ^Fighter) {
	f.y = 0
	f.vy = 0
	f.jump_d = {}
}

@(private)
motion_air_hit :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return f.jump_d, false
}

// Kd_Bounce: KD_BOUNCE_FRAMES (frames 0..6 = the tech window, see try_tech), then settle into the
// orientation chosen at impact. A press on frame 7 or later is a normal grounded input.
@(private)
kd_bounce_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame < KD_BOUNCE_FRAMES {
		try_tech(f, c)
		return
	}
	o := kd_orientation(f)
	enter_state(f, is_grounded_state(o) ? o : Fighter_State.FUFT)
}

// Hostile-state clamp (called from sanitize_combat; a no-op for sim-produced state). The orientation
// exists only inside the loop and must name one of the four grounded states (a grounded state IS its own).
@(private)
sanitize_knockdown :: proc "contextless" (f: ^Fighter) {
	switch {
	case is_grounded_state(f.state):
		f.kd_orient = i32(f.state)
	case f.state == .Air_Hit || f.state == .Kd_Bounce:
		// the only states that may carry KD_NO_TECH; anything else that is not a grounded orientation is FUFT
		if !is_grounded_state(kd_orientation(f)) {
			f.kd_orient = i32(Fighter_State.FUFT)
		}
	case is_knockdown_state(f.state):
		f.kd_orient &= ~i32(KD_NO_TECH)
		if !is_grounded_state(Fighter_State(f.kd_orient)) {
			f.kd_orient = i32(Fighter_State.FUFT)
		}
	case:
		f.kd_orient = 0
	}
	if is_roll_state(f.state) {
		f.kd_stay = clamp(f.kd_stay, 1, ROLL_CHAIN_MAX) // which roll of the chain this is
	} else if is_knockdown_state(f.state) {
		f.kd_stay = f.kd_stay <= 0 ? GROUNDED_MAX_FRAMES : min(f.kd_stay, KD_STAY_DEBUG_FRAMES)
	} else {
		f.kd_stay = 0
	}
}
