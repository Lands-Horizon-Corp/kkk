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

// Sidewalk follows the currently held vertical direction (reversing switches the orbit).
// Releasing it arms the chain grace, returns to Neutral and lets the ground rules run this frame.
@(private)
sidewalk_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	switch {
	case c.dirs.up:
		f.side_dir = 1
	case c.dirs.down:
		f.side_dir = -1
	case:
		chain_side(f)
		enter_state(f, .Neutral)
		ground_control(f, c)
	}
}

@(private)
motion_sidestep :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_scale(tangent, SIDESTEP_SPEED * Fixed(f.side_dir)), true
}

@(private)
motion_sidewalk :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return vec2_scale(tangent, SIDEWALK_SPEED * Fixed(f.side_dir)), true
}
