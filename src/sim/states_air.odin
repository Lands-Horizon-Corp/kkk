package sim

// Pre_Jump (grounded takeoff delay) and Jump (ballistic arc with horizontal velocity locked at takeoff).

// Pre_Jump: after prejump_len frames take off. Direction is captured from what is held now and
// the velocity is locked. A plain hop keeps prejump_len == PREJUMP_FRAMES as the late-cancel marker
// (see INTERRUPT_TABLE) until it lands.
@(private)
pre_jump_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame < f.prejump_len {return}
	if f.prejump_len != PREJUMP_FRAMES {
		f.prejump_len = 0
	}
	f.jump_d = {}
	if c.dirs.fwd {
		f.jump_d = vec2_scale(c.toward, JUMP_F_SPEED)
	} else if c.dirs.back {
		f.jump_d = vec2_scale(c.toward, fixed_neg(JUMP_B_SPEED))
	}
	f.vy = JUMP_VY
	enter_state(f, .Jump)
}

// Jump: integrate the arc; on touchdown a held Up chains a short grounded Pre_Jump (no pending,
// no sidestep cancel), otherwise Neutral. jump_exit zeroes the airborne fields.
@(private)
jump_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	f.y += f.vy
	f.vy -= GRAVITY
	if f.y > 0 {return}
	if c.dirs.up {
		enter_state(f, .Pre_Jump)
		f.prejump_len = RE_JUMP_FRAMES
	} else {
		enter_state(f, .Neutral)
	}
}

// Leaving Jump (landing or a late sidestep cancel): back on the ground with no airborne velocity.
@(private)
jump_exit :: proc "contextless" (f: ^Fighter) {
	f.y = 0
	f.vy = 0
	f.jump_d = {}
	f.prejump_len = 0
}

@(private)
motion_jump :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	return f.jump_d, false
}
