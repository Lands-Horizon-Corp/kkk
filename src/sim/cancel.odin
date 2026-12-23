package sim

// Cancel table (data) and interrupt table: the two ordered rule lists that run BEFORE a state's
// own update. Order = priority. See the step order in docs/systems/sim.md.

// ---- Cancel table (data). Frame semantics: `state_frame` as seen by update_fighter, i.e. the
// entry step is frame 0 and each later step adds 1; a row is eligible when state_frame >= from_frame. ----
Cancel_Input :: enum u8 {
	Tap_F, // f,f (buffered double-tap, or the live tracker flag)
	Tap_B, // b,b
	Tap_U, // u,u
	Tap_D, // d,d
	Back_Press, // back press edge (standing guard)
	Down_Back, // d/b held, or pressed inside the buffer window
	Press_U, // single Up press edge (buffered); used by Run, where Up never jumps
	Press_D, // single Down press edge (buffered)
	Press_U_F, // single Up press edge made while forward was held (Dash_F with f held = Run candidate)
	Press_D_F, // single Down press edge made while forward was held
	Back_Raw, // raw back press edge: wins over a still-held forward (SOCD ignored); Run stop
	Crouch_Motion, // f, n, d, d/f completed inside the buffer window and not consumed (Crouch_Dash chain)
	Back_Hold, // back press edge in the buffer AND back held on this frame and the one before: a b,b tap is not a guard (Rising)
}

Cancel_Row :: struct {
	name:       string,
	from:       Fighter_State,
	from_frame: i32,
	to:         Fighter_State,
	input:      Cancel_Input,
}

// Order = priority (first eligible row wins): taps, then d/b, then a lone back press (guard).
CANCEL_TABLE :: [?]Cancel_Row {
	{"BD>Sidestep U (BDC)", .Backdash, 8, .Sidestep, .Tap_U},
	{"BD>Sidestep D (BDC)", .Backdash, 8, .Sidestep, .Tap_D},
	{"BD>CrouchBlock (KBD)", .Backdash, 8, .Crouch_Block, .Down_Back},
	{"SS>Dash_F", .Sidestep, 6, .Dash_F, .Tap_F},
	{"SS>Backdash", .Sidestep, 6, .Backdash, .Tap_B},
	{"SS>CrouchBlock", .Sidestep, 6, .Crouch_Block, .Down_Back},
	{"SS>Guard", .Sidestep, 6, .Guard, .Back_Press},
	{"DF>Sidestep U", .Dash_F, 5, .Sidestep, .Tap_U},
	{"DF>Sidestep D", .Dash_F, 5, .Sidestep, .Tap_D},
	{"DF>CrouchBlock", .Dash_F, 5, .Crouch_Block, .Down_Back},
	{"DF>Guard", .Dash_F, 5, .Guard, .Back_Press},
	{"Run>Sidestep U", .Run, 0, .Sidestep, .Press_U},
	{"Run>Sidestep D", .Run, 0, .Sidestep, .Press_D},
	{"Run>Guard", .Run, 0, .Guard, .Back_Raw},
	{"CB>Backdash (KBD)", .Crouch_Block, 0, .Backdash, .Tap_B},
	{"Crouch>Backdash (KBD)", .Crouch, 0, .Backdash, .Tap_B},
	{"Rising>Backdash (KBD)", .Rising, 0, .Backdash, .Tap_B},
	{"Rising>Dash_F", .Rising, 0, .Dash_F, .Tap_F},
	{"Rising>Sidestep U", .Rising, 0, .Sidestep, .Tap_U},
	{"Rising>Sidestep D", .Rising, 0, .Sidestep, .Tap_D},
	// appended last: same source as the DF rows above (they keep priority), indices of older rows unchanged
	{"DF(f held)>Sidestep U", .Dash_F, 5, .Sidestep, .Press_U_F},
	{"DF(f held)>Sidestep D", .Dash_F, 5, .Sidestep, .Press_D_F},
	// rise window of a full crouch (ADR 0014): taps (rows above) win, then d/b, b, d
	{"Rising>CrouchBlock", .Rising, 0, .Crouch_Block, .Down_Back},
	{"Rising>Guard", .Rising, 0, .Guard, .Back_Hold},
	{"Rising>Crouch", .Rising, 0, .Crouch, .Press_D},
	// Crouch_Dash chain (ADR 0014), from CROUCH_DASH_CHAIN_FRAME: the motion again, then f,f / u,u / d,d, then d/b and b
	{"CD>CrouchDash", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Crouch_Dash, .Crouch_Motion},
	{"CD>Dash_F", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Dash_F, .Tap_F},
	{"CD>Sidestep U", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Sidestep, .Tap_U},
	{"CD>Sidestep D", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Sidestep, .Tap_D},
	{"CD>CrouchBlock", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Crouch_Block, .Down_Back},
	{"CD>Guard", .Crouch_Dash, CROUCH_DASH_CHAIN_FRAME, .Guard, .Back_Press},
	// ---- buffered recovery rows (ADR 0015): from the frame a timed state hands over (or, for Guard / Rising, earlier) the
	// movement edges pressed up to CANCEL_BUFFER_FRAMES before it fire at once: u,u / d,d Sidestep, f,f Dash_F, b,b Backdash,
	// f,n,d,d/f Crouch_Dash, and a single u press (jump). Only the free movement states have them (Landing, Guard, Backdash,
	// Dash_F, Rising); the knockdown / wake chain stays a lockout without cancel rows (ADR 0010, test wake_happy_no_cancel_row...). ----
	{"Landing>Sidestep U (buf)", .Landing, LANDING_FRAMES, .Sidestep, .Tap_U},
	{"Landing>Sidestep D (buf)", .Landing, LANDING_FRAMES, .Sidestep, .Tap_D},
	{"Landing>Dash_F (buf)", .Landing, LANDING_FRAMES, .Dash_F, .Tap_F},
	{"Landing>Backdash (buf)", .Landing, LANDING_FRAMES, .Backdash, .Tap_B},
	{"Landing>CrouchDash (buf)", .Landing, LANDING_FRAMES, .Crouch_Dash, .Crouch_Motion},
	{"Landing>Jump (buf)", .Landing, LANDING_FRAMES, .Pre_Jump, .Press_U},
	{"Guard>Sidestep U (buf)", .Guard, GUARD_CANCEL_FRAME, .Sidestep, .Tap_U},
	{"Guard>Sidestep D (buf)", .Guard, GUARD_CANCEL_FRAME, .Sidestep, .Tap_D},
	{"Guard>Dash_F (buf)", .Guard, GUARD_CANCEL_FRAME, .Dash_F, .Tap_F},
	{"Guard>Backdash (buf)", .Guard, GUARD_CANCEL_FRAME, .Backdash, .Tap_B},
	{"Guard>CrouchDash (buf)", .Guard, GUARD_CANCEL_FRAME, .Crouch_Dash, .Crouch_Motion},
	{"Guard>Jump (buf)", .Guard, GUARD_CANCEL_FRAME, .Pre_Jump, .Press_U},
	{"Backdash>Dash_F (buf)", .Backdash, BACKDASH_FRAMES, .Dash_F, .Tap_F},
	{"Backdash>CrouchDash (buf)", .Backdash, BACKDASH_FRAMES, .Crouch_Dash, .Crouch_Motion},
	{"Backdash>Jump (buf)", .Backdash, BACKDASH_FRAMES, .Pre_Jump, .Press_U},
	{"Dash_F>CrouchDash (buf)", .Dash_F, DASH_FRAMES, .Crouch_Dash, .Crouch_Motion},
	{"Dash_F>Jump (buf)", .Dash_F, DASH_FRAMES, .Pre_Jump, .Press_U},
	{"Rising>Jump (buf)", .Rising, 0, .Pre_Jump, .Press_U},
}

LEGACY_ROWS :: 31 // rows before ADR 0015; SMOOTH_ROWS = false stops the table there

@(private)
cancel_input_ok :: proc "contextless" (f: ^Fighter, idx: int, taps: Taps, c: Cancel_Input) -> bool {
	switch c {
	case .Tap_F:
		return taps.f || buffered_double_tap(f, idx, .Fwd, DOUBLE_TAP_WINDOW)
	case .Tap_B:
		return taps.b || buffered_double_tap(f, idx, .Back, DOUBLE_TAP_WINDOW)
	case .Tap_U:
		return taps.u || buffered_double_tap(f, idx, .Up, UP_DOUBLETAP_WINDOW)
	case .Tap_D:
		return taps.d || buffered_double_tap(f, idx, .Down, DOUBLE_TAP_WINDOW_VERT)
	case .Back_Press:
		return buffered_press(f, idx, .Back)
	case .Down_Back:
		return buffered_down_back(f, idx)
	case .Press_U:
		return buffered_press(f, idx, .Up)
	case .Press_D:
		return buffered_press(f, idx, .Down)
	case .Press_U_F:
		return buffered_press_fwd(f, idx, .Up)
	case .Press_D_F:
		return buffered_press_fwd(f, idx, .Down)
	case .Back_Raw:
		return buffered_raw_back(f, idx)
	case .Crouch_Motion:
		return buffered_crouch_dash(f, idx)
	case .Back_Hold:
		return buffered_press(f, idx, .Back) && held_for(f, idx, .Back, 2)
	}
	return false
}

@(private)
is_stance_input :: proc "contextless" (c: Cancel_Input) -> bool {
	#partial switch c {
	case .Back_Press, .Down_Back, .Press_D, .Press_D_F, .Tap_D, .Back_Hold, .Back_Raw:
		return true
	}
	return false
}

// Pipeline stage 4: takes the first eligible cancel row, starting the target fresh (own duration/lockout).
@(private)
try_cancel :: proc "contextless" (f: ^Fighter, idx: int, taps: Taps) -> bool {
	rows := CANCEL_TABLE
	for row, i in rows {
		if !SMOOTH_ROWS && i >= LEGACY_ROWS {break}
		if f.state != row.from || f.state_frame < row.from_frame {continue}
		if !cancel_input_ok(f, idx, taps, row.input) {continue}
		// roadmap input priority 5 over 7: a stance key (b, d/b, d) pressed together with an attack button is part of the
		// command (b+1, d/b+2 ...), it must not be eaten by the guard / crouch cancel (ADR 0022)
		if is_stance_input(row.input) && attack_buffered(f, idx) != 0 {continue}
		if !is_crouch_posture(f.state) {
			f.hold_age = 0 // Sidestep / Dash_F re-arm it in their enter hooks; the crouch-posture counter rides through posture -> posture cancels
		}
		if row.to == .Sidestep {
			f.side_dir = (row.input == .Tap_U || row.input == .Press_U || row.input == .Press_U_F) ? 1 : -1
		}
		enter_state(f, row.to)
		if row.to == .Pre_Jump { // a buffered jump press: the same takeoff delay a press on the ground would get
			d := read_dirs(idx, hist_input(f, 0))
			f.prejump_len = (d.fwd || d.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES
		}
		consume_inputs(f)
		f.last_cancel = i32(i + 1)
		f.cancel_n = f.hist_n
		return true
	}
	return false
}

// ---- Interrupt table: inline cancels that do not end the step ----
// Unlike a cancel row, an interrupt does not stop the step: the new state's update / control
// still run in the same frame (a restarted Sidestep sees the same Up edge).
@(private)
Interrupt_Row :: struct {
	name:    string,
	from:    Fighter_State,
	applies: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool,
}

// First applicable row wins (the rows have different `from`, so at most one can match).
@(private, rodata)
INTERRUPT_TABLE := [?]Interrupt_Row {
	// 2nd Up press while a plain hop is still grounded. Checked before the pre-jump expires, so the last pre-jump frame counts.
	{"Pre_Jump>Sidestep U", .Pre_Jump, interrupt_pre_jump},
	// 2nd Up press landed after a plain hop already took off (gap PREJUMP_FRAMES+1 ..= UP_DOUBLETAP_WINDOW): snap back to the ground.
	{"Jump>Sidestep U (late)", .Jump, interrupt_late_hop},
}

// prejump_len stays == PREJUMP_FRAMES through a plain Up jump as the marker; diagonal / re-jump
// hops keep their own length and are never snapped.
@(private)
interrupt_pre_jump :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.u && f.prejump_len == PREJUMP_FRAMES
}

@(private)
interrupt_late_hop :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	return c.taps.u && f.prejump_len == PREJUMP_FRAMES && f.state_frame <= UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES
}

// Pipeline stage 5: runs the first matching interrupt row (+z Sidestep; Jump's exit hook lands the fighter).
@(private)
try_interrupt :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	for row in INTERRUPT_TABLE {
		if f.state == row.from && row.applies(f, c) {
			start_sidestep(f, 1)
			consume_inputs(f)
			return
		}
	}
}
