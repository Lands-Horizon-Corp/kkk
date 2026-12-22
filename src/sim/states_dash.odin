package sim

// Dash_F and Backdash (timed, fixed speed). Run itself is a free ground state (states_ground.odin);
// Dash_F is where a held 2nd press becomes Run.

// Dash_F: a held 2nd press is judged ONCE at DASH_RUN_CHECK_FRAME (Run only if far enough),
// otherwise the dash times out into Neutral after DASH_FRAMES.
@(private)
dash_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.hold_age > 0 && f.state_frame == DASH_RUN_CHECK_FRAME {
		f.hold_age = 0
		enter_state(f, c.dist > RUN_MIN_DIST ? .Run : .Neutral)
	} else if f.state_frame >= DASH_FRAMES {
		enter_state(f, .Neutral)
	}
}

// Backdash times out into Neutral after BACKDASH_FRAMES.
@(private)
backdash_update :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	expire_to_neutral(f, BACKDASH_FRAMES)
}

// Crouch_Dash: CROUCH_DASH_FRAMES, then Crouch_Walk while d/f is still held, Crouch_Block on d/b, else Crouch
// (whose control, run the same step, starts Rising if Down was released too).
@(private)
crouch_dash_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame < CROUCH_DASH_FRAMES {return}
	switch {
	case c.dirs.down && c.dirs.fwd:
		enter_state(f, .Crouch_Walk)
	case c.dirs.down && c.dirs.back:
		enter_state(f, .Crouch_Block)
	case:
		enter_state(f, .Crouch)
	}
}

@(private)
motion_crouch_dash :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, CROUCH_DASH_SPEED), false
}

@(private)
motion_dash :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, DASH_SPEED), false
}

@(private)
motion_backdash :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return along_dir(toward, fixed_neg(BACKDASH_SPEED)), false
}
