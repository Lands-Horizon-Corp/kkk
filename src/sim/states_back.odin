package sim

// Back-turned stance (ADR 0014): Bt_Neutral, Bt_Walk_Away, Bt_Turn, Bt_Crouch. A fighter whose facing is kept while
// the opponent orbits behind it (dot(face, toward opponent) below cos 122 deg) turns back-turned and cannot Guard or
// Crouch_Block. In the stance f / b are relative to the FACING (f = along the facing, away from the opponent;
// b = toward the opponent). Everything here is pure fixed-point and contextless.

// dot(unit face, toward) in 16.16. ok = false when either vector is zero (nothing is judged then).
@(private)
bt_dot :: proc "contextless" (face, toward: Vec2) -> (d: Fixed, ok: bool) {
	if toward.x == 0 && toward.z == 0 {return}
	fn := vec2_normalize(face)
	if fn.x == 0 && fn.z == 0 {return}
	return Fixed((i64(fn.x) * i64(toward.x) + i64(fn.z) * i64(toward.z)) >> FIXED_SHIFT), true
}

// Runs at the end of every fighter update (also after a cancel): idle states with a kept facing turn back-turned
// when the opponent is clearly behind (dot strictly below BT_ENTER_DOT) and return when it is clearly in front again
// (dot strictly above BT_EXIT_DOT). The 4 deg band between them is the hysteresis: nobody flickers on the 120 deg
// edge. Leaving the stance never snaps the facing.
@(private)
bt_gate :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	d, ok := bt_dot(f.face, c.toward)
	if !ok {return}
	behind := d < BT_ENTER_DOT
	front := d > BT_EXIT_DOT
	#partial switch f.state {
	case .Neutral, .Walk_B, .Guard:
		if behind {
			enter_state(f, .Bt_Neutral)
		}
	case .Crouch, .Crouch_Block:
		if behind {
			enter_state(f, .Bt_Crouch)
		}
	case .Bt_Neutral, .Bt_Walk_Away:
		if front {
			enter_state(f, .Neutral)
		}
	case .Bt_Crouch:
		if front {
			enter_state(f, .Crouch)
		}
	}
}

// Bt_Neutral / Bt_Walk_Away: u,u / d,d sidestep (orbit tangent, the face is not snapped while back-turned);
// d = Bt_Crouch (no pending window), b = Bt_Turn, f = Bt_Walk_Away, nothing = Bt_Neutral. No attacks from the stance.
@(private)
bt_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if bt_sidestep(f, c) {return}
	switch {
	case c.dirs.down:
		enter_state(f, .Bt_Crouch)
	case c.dirs.back:
		enter_state(f, .Bt_Turn)
	case c.dirs.fwd:
		enter_if_changed(f, .Bt_Walk_Away)
	case:
		enter_if_changed(f, .Bt_Neutral)
	}
}

// Bt_Crouch: d held stays; release returns to Bt_Neutral and the standing rules run this step.
@(private)
bt_crouch_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if bt_sidestep(f, c) {return}
	if !c.dirs.down {
		enter_state(f, .Bt_Neutral)
		bt_control(f, c)
	}
}

@(private)
bt_sidestep :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	switch {
	case c.taps.d:
		consume_inputs(f)
		start_sidestep(f, -1)
		return true
	case c.taps.u:
		consume_inputs(f)
		start_sidestep(f, 1)
		return true
	}
	return false
}

// Bt_Turn: the face rotates BT_TURN_COS / SIN (18 deg) per frame toward the opponent, shortest way; on the last
// frame the held keys pick the next state FIRST (b = Guard, d/b = Crouch_Block, ...), then the face is set exactly
// at the opponent, so a held b guards the new front and never walks forward or eats a hit.
@(private)
bt_turn_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if c.toward.x == 0 && c.toward.z == 0 {return}
	if f.state_frame >= BT_TURN_FRAMES {
		recover_free(f, c, false)
		f.face = c.toward
		return
	}
	fn := vec2_normalize(f.face)
	if fn.x == 0 && fn.z == 0 {
		f.face = c.toward
		return
	}
	dot := Fixed((i64(fn.x) * i64(c.toward.x) + i64(fn.z) * i64(c.toward.z)) >> FIXED_SHIFT)
	if dot >= BT_TURN_COS {
		f.face = c.toward
		return
	}
	cross := i64(fn.x) * i64(c.toward.z) - i64(fn.z) * i64(c.toward.x)
	sn := Fixed(cross >= 0 ? BT_TURN_SIN : -BT_TURN_SIN)
	cs := Fixed(BT_TURN_COS)
	f.face = vec2_normalize({fixed_mul(fn.x, cs) - fixed_mul(fn.z, sn), fixed_mul(fn.x, sn) + fixed_mul(fn.z, cs)})
}

// Bt_Walk_Away: slow walk along the facing (away from the opponent).
@(private)
motion_bt_walk :: proc "contextless" (f: ^Fighter, _, toward: Vec2) -> (d: Vec2, orbit: bool) {
	fn := vec2_normalize(f.face)
	if fn.x == 0 && fn.z == 0 {
		fn = vec2_neg(toward)
	}
	return vec2_scale(fn, BT_WALK_SPEED), false
}
