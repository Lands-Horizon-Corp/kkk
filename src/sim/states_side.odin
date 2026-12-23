package sim

// Sidestep (tap, fixed arc) and Sidewalk (held, follows the vertical direction), plus the
// sideways chain grace armed when either one ends.

// Leaving a sideways move (end of Sidestep, Sidewalk release) arms a grace counter. While it is
// > 0 a plain Up/Down press (no fwd/back held) starts a new Sidestep immediately, bypassing the
// pending windows / pre-jump / crouch. The +1 offsets the per-step decrement so a press `g` steps
// after the leaving step works for g <= SIDEWAYS_CHAIN_FRAMES.
@(private)
chain_side :: proc "contextless" (f: ^Fighter) {
	f.side_chain = SIDEWAYS_CHAIN_FRAMES + 1
}

// Starts a fresh Sidestep toward `dir` (+1 = into screen, -1 = toward camera). Sidestep's enter
// hook starts the 2nd-press hold tracking.
@(private)
start_sidestep :: proc "contextless" (f: ^Fighter, dir: i32) {
	f.side_dir = dir
	enter_state(f, .Sidestep)
}

// Sidestep: same direction tapped again restarts the arc; a held 2nd press (hold age > TAP_MAX_FRAMES)
// continues as Sidewalk; at SIDESTEP_FRAMES any held vertical direction continues as Sidewalk,
// otherwise the chain grace is armed and the fighter returns to Neutral.
@(private)
sidestep_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if (f.side_dir > 0 && c.edges.up) || (f.side_dir < 0 && c.edges.down) {
		enter_state(f, .Sidestep)
	} else if f.hold_age > TAP_MAX_FRAMES {
		f.hold_age = 0
		enter_state(f, .Sidewalk)
	} else if f.state_frame >= SIDESTEP_FRAMES {
		switch {
		case c.dirs.up:
			f.side_dir = 1
			enter_state(f, .Sidewalk)
		case c.dirs.down:
			f.side_dir = -1
			enter_state(f, .Sidewalk)
		case:
			chain_side(f)
			enter_state(f, .Neutral)
		}
	}
}

// Entering Sidewalk: hold_age is the ease-out counter here, 0 = the key is still held (Sidestep leaves its hold count behind).
@(private)
enter_sidewalk :: proc "contextless" (f: ^Fighter) {
	f.hold_age = 0
}

// Leaves Sidewalk for the ground: arms the chain grace (a fresh u/d press re-sidesteps), Neutral, ground rules this step.
@(private)
sidewalk_leave :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	chain_side(f)
	enter_state(f, .Neutral)
	ground_control(f, c)
}

// Sidewalk follows the currently held vertical direction (reversing switches the orbit). Releasing it does NOT
// stop dead: hold_age counts the ease-out frames (1 .. SIDEWALK_EASE_FRAMES) while the orbit speed ramps down to
// zero (motion_sidewalk). The ease is never a lockout: any other input leaves it on the same step (a fresh u/d
// press re-sidesteps through the chain grace, b = Guard, d/b / f / jump / attack through the ground rules); keeping
// the key (or pressing it again without an edge) resumes the walk. Ending the ease arms the chain grace and returns
// to Neutral with the ground rules run this step.
@(private)
sidewalk_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	easing := f.hold_age > 0
	atk := attack_buffered(f, c.idx) != 0
	other := c.dirs.fwd || c.dirs.back
	switch {
	case atk: // an attack press beats every movement key (d+1 / d/f+1 from a sidewalk are not a reversal; ADR 0022)
		sidewalk_leave(f, c)
	case easing && (c.edges.up || c.edges.down):
		sidewalk_leave(f, c)
	case c.dirs.up:
		f.side_dir = 1
		f.hold_age = 0
	case c.dirs.down:
		f.side_dir = -1
		f.hold_age = 0
	case easing && c.dirs.back && !c.dirs.fwd:
		chain_side(f)
		enter_state(f, .Guard)
	case other || (easing && f.hold_age >= SIDEWALK_EASE_FRAMES):
		sidewalk_leave(f, c)
	case !easing:
		f.hold_age = 1
	}
}

@(private)
motion_sidestep :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_scale(tangent, SIDESTEP_SPEED * Fixed(f.side_dir)), true
}

@(private)
motion_sidewalk :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	speed := Fixed(SIDEWALK_SPEED)
	if f.hold_age > 0 { // ease-out after the release: (EASE - e) / EASE of the walking speed, e = 1 .. EASE
		e := clamp(f.hold_age, 1, SIDEWALK_EASE_FRAMES)
		speed = Fixed(i64(SIDEWALK_SPEED) * i64(SIDEWALK_EASE_FRAMES - e) / SIDEWALK_EASE_FRAMES)
	}
	return vec2_scale(tangent, speed * Fixed(f.side_dir)), true
}
