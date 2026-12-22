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

// Jump: integrate the arc; on touchdown the fighter lands into Landing (LANDING_FRAMES, then recover_free; a held Up
// chains a short grounded Pre_Jump there). jump_exit zeroes the airborne fields.
@(private)
jump_update :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	f.y += f.vy
	f.vy -= GRAVITY
	if f.y > 0 {return}
	enter_state(f, .Landing)
}

// Landing: a short recovery. A held Up (no fresh edge) hops again from frame LANDING_REJUMP_FROM, the buffered CANCEL_TABLE rows
// take taps, then at the end the held keys decide through recover_free (no dead Neutral frame).
@(private)
landing_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	rejump := SMOOTH_REJUMP && c.dirs.up && !c.edges.up && f.state_frame >= LANDING_REJUMP_FROM // a HELD Up (no fresh press: that is a jump press or a u,u tap) hops again without waiting out the landing
	if f.state_frame >= LANDING_FRAMES || rejump {
		recover_free(f, c, true, true)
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
