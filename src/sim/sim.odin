package sim

// Deterministic 60 Hz movement sim (graybox part 1). See docs/systems/sim.md.
// Imports nothing. All procs contextless. All state fields are 4 bytes.

// ---- Movement_Tuning: placeholder constants. Units: world units (1.0 = 1 m) per frame. ----
WALK_F_SPEED :: FIXED_ONE * 45 / 1000 // 0.045
WALK_B_SPEED :: FIXED_ONE * 35 / 1000 // 0.035
SIDESTEP_FRAMES :: 18
SIDESTEP_DISTANCE :: FIXED_ONE // 1.0
SIDESTEP_SPEED :: SIDESTEP_DISTANCE / SIDESTEP_FRAMES
SIDEWALK_SPEED :: FIXED_ONE * 30 / 1000 // 0.030
DASH_FRAMES :: 14
DASH_SPEED :: FIXED_ONE * 108 / 1000 // 0.108 = 2.4x walk_f
BACKDASH_FRAMES :: 18
BACKDASH_SPEED :: FIXED_ONE * 91 / 1000 // 0.091 = 2.6x walk_b
RUN_SPEED :: FIXED_ONE * 126 / 1000 // 0.126 = 2.8x walk_f
DOUBLE_TAP_WINDOW :: 10 // frames between the two presses (inclusive) for f,f / b,b
DOUBLE_TAP_WINDOW_VERT :: 12 // d,d and crouch-release->d window (press-to-press)
UP_DOUBLETAP_WINDOW :: 12 // u,u window (press-to-press); independent of PREJUMP_FRAMES (late cancel snaps a hop back)
TAP_MAX_FRAMES :: 6 // 2nd press held <= 6 frames = tap, >= 7 = hold (sidestep vs sidewalk, dash vs run)
DASH_RUN_CHECK_FRAME :: 12 // dash frame where a held 2nd press is evaluated ONCE for Run
RUN_MIN_DIST :: FIXED_ONE * 5 / 2 // 2.5: Run only if farther than this at the check
RUN_STOP_DIST :: FIXED_ONE * 12 / 10 // 1.2: Run auto-exits at/below this
WR_GRACE_FRAMES :: 6 // counter set on Run auto-exit; reserved for Phase 2 (decrements, no effect)
RISING_FRAMES :: 8 // Crouch/Crouch_Block release -> Rising -> Neutral
VERT_PENDING_DOWN :: 8 // first Down press from standing: crouch starts only after Down held this long
PUSHBOX_RADIUS :: FIXED_ONE * 45 / 100 // 0.45 (0.90 m apart)
PUSHBOX_MIN_DIST :: PUSHBOX_RADIUS * 2
WALL_TOL :: FIXED_ONE / 1024 // later wall passes stop once overlap <= this (documented tolerance is 1/256 m)
WALL_ITERS :: 6 // bounded clamp/separate passes after the pushbox step (wall overlap convergence)
PUSH_DEFENDER_PCT :: 85 // share of the overlap a Walk_F shove puts on the non-walking fighter (pusher gets the rest)
ARENA_RADIUS :: FIXED_ONE * 8 // 8.0
START_X :: FIXED_ONE * 2 // fighters start at x = -2 / +2
START_HEALTH :: 100
PREJUMP_FRAMES :: 8 // grounded frames before takeoff of a plain Up (tuning knob; not coupled to the u,u window)
SIDEWAYS_CHAIN_FRAMES :: 12 // after leaving Sidestep/Sidewalk, a plain Up/Down press this soon re-Sidesteps (no pending)
PREJUMP_DIAG_FRAMES :: 3 // pre-jump length when f/b is already held on the Up press frame (no sidestep cancel)
GRAVITY :: FIXED_ONE * 64 / 10000 // 0.00640 per frame^2
JUMP_VY :: GRAVITY * 25 / 2 // 12.5 * g -> 26 frames airtime, apex ~0.54 m
JUMP_F_SPEED :: WALK_F_SPEED // horizontal speed locked at takeoff (u/f)
JUMP_B_SPEED :: WALK_B_SPEED // (u/b)
STATE_FRAME_CAP :: 100000 // state_frame saturates here
RE_JUMP_FRAMES :: 3 // grounded Pre_Jump after landing while Up is still held (no pending, no sidestep cancel)
GUARD_FRAMES :: 8 // standing guard stance reached by a cancel (state only, no blocking yet)
CANCEL_BUFFER_FRAMES :: 6 // a cancel input pressed up to this many frames BEFORE it becomes eligible still fires
HIST_LEN :: 16 // input ring buffer depth (frames)
JUMP_Y_CAP :: FIXED_ONE * 2 // sanitize bound for y in Jump (real apex ~0.54 m)
STATE_FRAME_FLOOR :: -64 // sanitize lower bound (tests inject slightly negative frames to land on a chosen frame)
HIST_N_CAP :: 0x3FFFFFFF // sanitize bound for hist_n (~207 days of frames)

#assert(PREJUMP_FRAMES > 0)

Button :: enum u8 {
	Up,
	Down,
	Left,
	Right,
	B1, // LP
	B2, // RP
	B3, // LK
	B4, // RK
}
Input :: bit_set[Button;u16]

Fighter_State :: enum i32 {
	Neutral,
	Walk_F,
	Walk_B,
	Sidestep,
	Sidewalk,
	Dash_F,
	Run,
	Backdash,
	Crouch,
	Pre_Jump,
	Jump,
	Crouch_Block, // Down + Back held (state only; no blocking yet)
	Rising, // RISING_FRAMES after releasing Down from a crouch
	Guard, // standing guard stance (cancel target); GUARD_FRAMES lockout, state only (no blocking yet)
}

// last tap direction for double-tap detection
TAP_NONE :: 0
TAP_FWD :: 1
TAP_BACK :: 2
TAP_UP :: 3
TAP_DOWN :: 4

ALL_BUTTONS_MASK :: 0xFF // the 8 defined Button bits

Fighter :: struct {
	pos:         Vec2, // ground plane
	y:           Fixed, // height above ground; 0 = grounded
	face:        Vec2, // unit vector toward opponent
	state:       Fighter_State,
	state_frame: i32, // frames since entering state; entry frame reads 0
	health:      i32,
	tap_dir:     i32,
	tap_timer:   i32,
	prev_input:  u32, // last frame's raw Input bits
	side_dir:    i32, // +1 = into screen (Up), -1 = toward camera (Down)
	vy:          Fixed, // vertical speed per frame (Jump only)
	jump_d:      Vec2, // horizontal velocity locked at takeoff (Jump only)
	wr_grace_frames: i32, // set on Run auto-exit; decrements; Phase 2 while-running window
	hold_age:    i32, // frames the 2nd press of a double-tap has been held continuously (0 = not tracking)
	prejump_len: i32, // takeoff delay chosen at the Up press (PREJUMP_FRAMES or PREJUMP_DIAG_FRAMES)
	side_chain:  i32, // grace counter armed on leaving Sidestep/Sidewalk; >0 = chain active
	down_held:   i32, // consecutive frames Down held, capped at VERT_PENDING_DOWN
	input_hist:  [HIST_LEN]u16, // masked raw Input bits of the last 16 frames (ring); slot hist_n & 15 = this frame
	hist_n:      i32, // total frames pushed (ring head = hist_n & 15)
	cancel_mark: i32, // hist_n value when a cancel/dash/sidestep last consumed buffered inputs
	last_cancel: i32, // 1 + CANCEL_TABLE index of the last cancel taken (0 = none); debug/tests
	cancel_n:    i32, // hist_n of the step that cancel happened on (debug overlay marks it)
}

Game_State :: struct {
	frame:    u32,
	rng:      u32,
	fighters: [2]Fighter,
}

#assert(size_of(Fighter) == 128)
#assert(size_of(Game_State) == 264)

RNG_DEFAULT_SEED :: 0x9E3779B9

init :: proc "contextless" (s: ^Game_State) {
	s^ = {}
	s.rng = RNG_DEFAULT_SEED
	s.fighters[0].pos = {fixed_neg(START_X), 0}
	s.fighters[1].pos = {START_X, 0}
	for &f in s.fighters {
		f.health = START_HEALTH
	}
	update_facing(s)
}

rng_next :: proc "contextless" (s: ^Game_State) -> u32 {
	x := s.rng == 0 ? u32(RNG_DEFAULT_SEED) : s.rng
	x ~= x << 13
	x ~= x >> 17
	x ~= x << 5
	s.rng = x
	return x
}

state_hash :: proc "contextless" (s: ^Game_State) -> u64 {
	h: u64 = 0xcbf29ce484222325
	bytes := ([^]u8)(s)[:size_of(Game_State)]
	for b in bytes {
		h ~= u64(b)
		h *= 0x100000001b3
	}
	return h
}

@(private)
Dirs :: struct {
	fwd, back, up, down: bool,
}

// SOCD: opposing directions cancel. P1 forward = Right, P2 forward = Left.
@(private)
read_dirs :: proc "contextless" (idx: int, inp: Input) -> Dirs {
	l := .Left in inp
	r := .Right in inp
	if l && r {
		l, r = false, false
	}
	u := .Up in inp
	d := .Down in inp
	if u && d {
		u, d = false, false
	}
	return {fwd = idx == 0 ? r : l, back = idx == 0 ? l : r, up = u, down = d}
}

@(private)
enter :: proc "contextless" (f: ^Fighter, st: Fighter_State) {
	f.state = st
	f.state_frame = 0
}

@(private)
set_state :: proc "contextless" (f: ^Fighter, st: Fighter_State) {
	if f.state != st {
		enter(f, st)
	}
}

// Registers a press. Returns true if it completes a double-tap.
@(private)
register_tap :: proc "contextless" (f: ^Fighter, dir: i32) -> bool {
	if f.tap_dir == dir {
		f.tap_dir = TAP_NONE
		f.tap_timer = 0
		return true
	}
	f.tap_dir = dir
	switch dir {
	case TAP_UP:
		f.tap_timer = UP_DOUBLETAP_WINDOW
	case TAP_DOWN:
		f.tap_timer = DOUBLE_TAP_WINDOW_VERT
	case:
		f.tap_timer = DOUBLE_TAP_WINDOW
	}
	return false
}

// ---- Input ring buffer helpers (pure). Directions are RELATIVE to the fighter (idx maps P1/P2). ----
Rel_Dir :: enum u8 {
	Fwd,
	Back,
	Up,
	Down,
}

@(private)
rel_active :: proc "contextless" (idx: int, inp: Input, d: Rel_Dir) -> bool {
	c := read_dirs(idx, inp)
	switch d {
	case .Fwd:
		return c.fwd
	case .Back:
		return c.back
	case .Up:
		return c.up
	case .Down:
		return c.down
	}
	return false
}

@(private)
rel_button :: proc "contextless" (idx: int, d: Rel_Dir) -> Button {
	switch d {
	case .Fwd:
		return idx == 0 ? .Right : .Left
	case .Back:
		return idx == 0 ? .Left : .Right
	case .Up:
		return .Up
	case .Down:
		return .Down
	}
	return .Up
}

// Input `ago` frames back (0 = this frame, up to 15). Older / not yet recorded = empty.
hist_input :: proc "contextless" (f: ^Fighter, ago: int) -> Input {
	if ago < 0 || ago >= HIST_LEN {return {}}
	return transmute(Input)f.input_hist[(int(f.hist_n) - ago) & (HIST_LEN - 1)]
}

// Press edge `ago` frames back (raw button newly down AND post-SOCD direction active).
// The oldest slot (15) has no predecessor, so it can't be judged: false.
dir_pressed_at :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, ago: int) -> bool {
	if ago < 0 || ago > HIST_LEN - 2 {return false}
	cur := hist_input(f, ago)
	prev := hist_input(f, ago + 1)
	b := rel_button(idx, d)
	return rel_active(idx, cur, d) && b in cur && b not_in prev
}

dir_released_at :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, ago: int) -> bool {
	if ago < 0 || ago > HIST_LEN - 2 {return false}
	return rel_active(idx, hist_input(f, ago + 1), d) && !rel_active(idx, hist_input(f, ago), d)
}

// Any press edge of a direction OTHER than `d` `ago` frames back (breaks a pending double-tap of `d`).
other_dir_pressed_at :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, ago: int) -> bool {
	for o in Rel_Dir {
		if o != d && dir_pressed_at(f, idx, o, ago) {return true}
	}
	return false
}

// True if no other-direction press edge happened on frames lo..hi (ago, inclusive).
@(private)
no_other_press :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, lo, hi: int) -> bool {
	for j in lo ..= hi {
		if other_dir_pressed_at(f, idx, d, j) {return false}
	}
	return true
}

// "Within n frames" = this frame and the n-1 before it.
pressed_within :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, n: int) -> bool {
	for k in 0 ..< min(n, HIST_LEN) {
		if dir_pressed_at(f, idx, d, k) {return true}
	}
	return false
}

released_within :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, n: int) -> bool {
	for k in 0 ..< min(n, HIST_LEN) {
		if dir_released_at(f, idx, d, k) {return true}
	}
	return false
}

// Raw (non-directional) button, e.g. attack buttons.
button_pressed_within :: proc "contextless" (f: ^Fighter, btn: Button, n: int) -> bool {
	for k in 0 ..< min(n, HIST_LEN - 1) {
		if btn in hist_input(f, k) && btn not_in hist_input(f, k + 1) {return true}
	}
	return false
}

// Held on each of the last n frames (n <= 16).
held_for :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, n: int) -> bool {
	if n <= 0 || n > HIST_LEN {return false}
	for k in 0 ..< n {
		if !rel_active(idx, hist_input(f, k), d) {return false}
	}
	return true
}

// Second press of a double-tap happening THIS frame: a press now plus an earlier press
// 1..window frames back (press-to-press gap, inclusive). Max detectable window = 14.
double_tap :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, window: int) -> bool {
	if !dir_pressed_at(f, idx, d, 0) {return false}
	for k in 1 ..= window {
		// a different direction pressed anywhere from the 1st tap to the 2nd (inclusive) voids the pair
		if dir_pressed_at(f, idx, d, k) && no_other_press(f, idx, d, 0, k) {return true}
	}
	return false
}

// The first press of an Up/Down pair must have been a TAP: the key was released within
// TAP_MAX_FRAMES of its press edge and before the second press. `k2` / `k` = frames ago of the
// first / second press edge. A held key (crouch, hop) is never the first tap of u,u / d,d.
@(private)
first_tap_quick :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, k2, k: int) -> bool {
	for j in max(k + 1, k2 - TAP_MAX_FRAMES) ..< k2 {
		if !rel_active(idx, hist_input(f, j), d) {return true}
	}
	return false
}

// Live second press of Up/Down this frame: the tracker pair must also have a quick first tap.
@(private)
vert_pair_ok :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, window: int) -> bool {
	for k2 in 1 ..= window {
		if dir_pressed_at(f, idx, d, k2) {return first_tap_quick(f, idx, d, k2, 0)}
	}
	return false // tracker claims a pair but the ring shows no first press (corrupt / injected state)
}

// ---- Cancel buffering: events that happened up to CANCEL_BUFFER_FRAMES ago and were not consumed. ----
@(private)
live :: proc "contextless" (f: ^Fighter, ago: int) -> bool {
	return int(f.hist_n) - ago > int(f.cancel_mark)
}

@(private)
buffered_press :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if live(f, k) && dir_pressed_at(f, idx, d, k) {return true}
	}
	return false
}

// A double-tap whose second press is within the buffer window; both presses must be unconsumed.
@(private)
buffered_double_tap :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, window: int) -> bool {
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if !live(f, k) || !dir_pressed_at(f, idx, d, k) {continue}
		for k2 in k + 1 ..= k + window {
			if live(f, k2) && dir_pressed_at(f, idx, d, k2) && no_other_press(f, idx, d, k, k2) {
				if (d == .Up || d == .Down) && !first_tap_quick(f, idx, d, k2, k) {continue}
				return true
			}
		}
	}
	return false
}

// Down+Back: held now, or the combo became active inside the buffer window (and may be released again).
@(private)
buffered_down_back :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	both :: proc "contextless" (idx: int, inp: Input) -> bool {
		return rel_active(idx, inp, .Down) && rel_active(idx, inp, .Back)
	}
	if both(idx, hist_input(f, 0)) {return true}
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if live(f, k) && both(idx, hist_input(f, k)) && !both(idx, hist_input(f, k + 1)) {return true}
	}
	return false
}

// Buffered press edge of `d` that happened while forward was held (the Run / dash-hold candidate).
@(private)
buffered_press_fwd :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if live(f, k) && dir_pressed_at(f, idx, d, k) && rel_active(idx, hist_input(f, k), .Fwd) {return true}
	}
	return false
}

// Raw back button newly down (SOCD ignored: still counts while forward is held).
@(private)
buffered_raw_back :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	b := rel_button(idx, .Back)
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if live(f, k) && b in hist_input(f, k) && b not_in hist_input(f, k + 1) {return true}
	}
	return false
}

@(private)
consume_inputs :: proc "contextless" (f: ^Fighter) {
	f.cancel_mark = f.hist_n
}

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
}

// Live double-tap flags from the tracker (also cover the synthetic d tap armed by a crouch release).
@(private)
Taps :: struct {
	f, b, u, d: bool,
}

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
	}
	return false
}

// Takes the first eligible cancel row, starting the target fresh (own duration/lockout).
@(private)
try_cancel :: proc "contextless" (f: ^Fighter, idx: int, taps: Taps) -> bool {
	rows := CANCEL_TABLE
	for row, i in rows {
		if f.state != row.from || f.state_frame < row.from_frame {continue}
		if !cancel_input_ok(f, idx, taps, row.input) {continue}
		f.hold_age = 0
		#partial switch row.to {
		case .Sidestep:
			f.side_dir = (row.input == .Tap_U || row.input == .Press_U || row.input == .Press_U_F) ? 1 : -1
			f.hold_age = 1
		case .Dash_F:
			f.hold_age = 1
		}
		enter(f, row.to)
		consume_inputs(f)
		f.last_cancel = i32(i + 1)
		f.cancel_n = f.hist_n
		return true
	}
	return false
}

// Leaving a sideways move (end of Sidestep, Sidewalk release) arms a grace counter. While
// it is > 0 a plain Up/Down press (no fwd/back held) starts a new Sidestep immediately,
// bypassing the pending windows / pre-jump / crouch. The +1 offsets the per-step decrement
// so a press `g` steps after the leaving step works for g <= SIDEWAYS_CHAIN_FRAMES.
@(private)
chain_side :: proc "contextless" (f: ^Fighter) {
	f.side_chain = SIDEWAYS_CHAIN_FRAMES + 1
}

@(private)
update_fighter :: proc "contextless" (f: ^Fighter, idx: int, inp: Input, dist: Fixed) {
	if f.state_frame < STATE_FRAME_CAP {
		f.state_frame += 1
	}
	if f.wr_grace_frames > 0 {
		f.wr_grace_frames -= 1
	}
	if f.side_chain > 0 {
		f.side_chain -= 1
	}
	if f.tap_dir != TAP_NONE {
		if f.tap_timer == 0 {
			f.tap_dir = TAP_NONE
		} else {
			f.tap_timer -= 1
		}
	}

	f.hist_n += 1
	f.input_hist[int(f.hist_n) & (HIST_LEN - 1)] = transmute(u16)inp

	cur := read_dirs(idx, inp)
	prev_inp := transmute(Input)u16(f.prev_input)
	f.prev_input = u32(transmute(u16)inp)

	// Tap/hold tracking of the 2nd press (only Sidestep and Dash_F use it).
	if f.hold_age > 0 {
		held := false
		#partial switch f.state {
		case .Sidestep:
			held = f.side_dir > 0 ? cur.up : cur.down
		case .Dash_F:
			held = cur.fwd
		}
		f.hold_age = held ? f.hold_age + 1 : 0
	}
	f.down_held = cur.down ? min(f.down_held + 1, VERT_PENDING_DOWN) : 0

	// Press edges come from the RAW newly-pressed button, qualified by the
	// post-SOCD direction being active. A direction that merely re-emerges after
	// SOCD (hold R, tap L, release L) has no raw edge and never counts as a tap.
	newly := inp - prev_inp
	fwd_btn: Button = idx == 0 ? .Right : .Left
	back_btn: Button = idx == 0 ? .Left : .Right
	fwd_edge := cur.fwd && fwd_btn in newly
	back_edge := cur.back && back_btn in newly
	up_edge := cur.up && .Up in newly
	down_edge := cur.down && .Down in newly

	dash_f := fwd_edge && register_tap(f, TAP_FWD)
	dash_b := back_edge && register_tap(f, TAP_BACK)
	up_dbl := up_edge && register_tap(f, TAP_UP)
	down_dbl := down_edge && register_tap(f, TAP_DOWN)
	// A held first press (hop / crouch) is not a tap: this press becomes the new first tap.
	if up_dbl && !vert_pair_ok(f, idx, .Up, UP_DOUBLETAP_WINDOW) {
		up_dbl = false
		f.tap_dir = TAP_UP
		f.tap_timer = UP_DOUBLETAP_WINDOW
	}
	if down_dbl && !vert_pair_ok(f, idx, .Down, DOUBLE_TAP_WINDOW_VERT) {
		down_dbl = false
		f.tap_dir = TAP_DOWN
		f.tap_timer = DOUBLE_TAP_WINDOW_VERT
	}
	// A chord (two direction presses on one frame) is never part of a double-tap: it voids
	// any pending tap and starts none.
	if int(fwd_edge) + int(back_edge) + int(up_edge) + int(down_edge) > 1 {
		dash_f, dash_b, up_dbl, down_dbl = false, false, false, false
		f.tap_dir = TAP_NONE
		f.tap_timer = 0
	}

	// Cancel table: buffered inputs may fire the first eligible frame; a cancel ends this step's logic.
	if try_cancel(f, idx, Taps{dash_f, dash_b, up_dbl, down_dbl}) {
		return
	}

	// A second Up press during Pre_Jump cancels the jump into a +z Sidestep.
	// Checked before the pre-jump expires, so the last pre-jump frame still counts.
	if f.state == .Pre_Jump && up_dbl && f.prejump_len == PREJUMP_FRAMES {
		f.side_dir = 1
		f.hold_age = 1
		enter(f, .Sidestep)
		consume_inputs(f)
	}
	// Late cancel: the 2nd Up press landed after a plain hop already took off (gap
	// PREJUMP_FRAMES+1 ..= UP_DOUBLETAP_WINDOW). Snap back to the ground and Sidestep.
	// prejump_len stays == PREJUMP_FRAMES through a plain Up jump as the marker (diagonal /
	// re-jump hops keep their own length and are never snapped).
	if f.state == .Jump && up_dbl && f.prejump_len == PREJUMP_FRAMES && f.state_frame <= UP_DOUBLETAP_WINDOW - PREJUMP_FRAMES {
		f.y = 0
		f.vy = 0
		f.jump_d = {}
		f.prejump_len = 0
		f.side_dir = 1
		f.hold_age = 1
		enter(f, .Sidestep)
		consume_inputs(f)
	}

	// Timed / physical states advance.
	#partial switch f.state {
	case .Sidestep:
		if (f.side_dir > 0 && up_edge) || (f.side_dir < 0 && down_edge) {
			// Same direction tapped again mid-orbit: restart the full arc (no pending window).
			f.hold_age = 1
			enter(f, .Sidestep)
		} else if f.hold_age > TAP_MAX_FRAMES {
			// 2nd press still held at hold age 7: orbit continues as Sidewalk.
			f.hold_age = 0
			enter(f, .Sidewalk)
		} else if f.state_frame >= SIDESTEP_FRAMES {
			// Any held vertical direction (even the opposite one) continues as Sidewalk.
			if cur.up {
				f.side_dir = 1
				enter(f, .Sidewalk)
			} else if cur.down {
				f.side_dir = -1
				enter(f, .Sidewalk)
			} else {
				chain_side(f)
				enter(f, .Neutral)
			}
		}
	case .Dash_F:
		if f.hold_age > 0 && f.state_frame == DASH_RUN_CHECK_FRAME {
			// Held 2nd press: distance is evaluated ONCE here.
			f.hold_age = 0
			enter(f, dist > RUN_MIN_DIST ? .Run : .Neutral)
		} else if f.state_frame >= DASH_FRAMES {
			enter(f, .Neutral)
		}
	case .Backdash:
		if f.state_frame >= BACKDASH_FRAMES {
			enter(f, .Neutral)
		}
	case .Rising:
		if f.state_frame >= RISING_FRAMES {
			enter(f, .Neutral)
		}
	case .Guard:
		if f.state_frame >= GUARD_FRAMES {
			enter(f, .Neutral)
		}
	case .Pre_Jump:
		if f.state_frame >= f.prejump_len {
			// a plain hop keeps prejump_len as the late-cancel marker until it lands
			if f.prejump_len != PREJUMP_FRAMES {
				f.prejump_len = 0
			}
			// Direction is captured here from what is held; velocity is locked.
			f.jump_d = {}
			if cur.fwd {
				f.jump_d = vec2_scale(f.face, JUMP_F_SPEED)
			} else if cur.back {
				f.jump_d = vec2_scale(f.face, fixed_neg(JUMP_B_SPEED))
			}
			f.vy = JUMP_VY
			enter(f, .Jump)
		}
	case .Jump:
		f.y += f.vy
		f.vy -= GRAVITY
		if f.y <= 0 {
			f.y = 0
			f.vy = 0
			f.jump_d = {}
			f.prejump_len = 0
			if cur.up {
				// Held Up keeps hopping: short grounded Pre_Jump, no pending, no sidestep cancel.
				f.prejump_len = RE_JUMP_FRAMES
				enter(f, .Pre_Jump)
			} else {
				enter(f, .Neutral)
			}
		}
	}

	#partial switch f.state {
	case .Neutral, .Walk_F, .Walk_B, .Run, .Crouch, .Crouch_Block, .Rising, .Sidewalk, .Guard:
		if f.state == .Sidewalk {
			// Sidewalk follows the currently held vertical direction (so reversing
			// switches the orbit); releasing it falls through to normal ground logic.
			if cur.up {
				f.side_dir = 1
				return
			} else if cur.down {
				f.side_dir = -1
				return
			}
			chain_side(f)
			enter(f, .Neutral)
		}
		st := f.state
		if st == .Rising || st == .Guard {
			return // locked; Rising exits via the cancel table (d,d / u,u / f,f / b,b) or timeout
		}
		crouching := st == .Crouch || st == .Crouch_Block
		if crouching && !cur.down {
			// Releasing Down arms no tap: a d press after a crouch follows the normal pending rules.
			enter(f, .Rising)
			return
		}
		if st == .Run && dist <= RUN_STOP_DIST {
			f.wr_grace_frames = WR_GRACE_FRAMES
			enter(f, .Neutral)
			st = .Neutral
		}
		walking := st == .Neutral || st == .Walk_F || st == .Walk_B
		switch {
		case dash_f && walking:
			consume_inputs(f)
			f.hold_age = 1
			enter(f, .Dash_F)
		case dash_b && (walking || st == .Run):
			consume_inputs(f)
			enter(f, .Backdash)
		case f.side_chain > 0 && up_edge && !cur.fwd && !cur.back:
			f.side_dir = 1
			f.hold_age = 1
			enter(f, .Sidestep)
		case f.side_chain > 0 && down_edge && !cur.fwd && !cur.back:
			f.side_dir = -1
			f.hold_age = 1
			enter(f, .Sidestep)
		case down_dbl:
			consume_inputs(f)
			f.side_dir = -1
			f.hold_age = 1
			enter(f, .Sidestep)
		case up_dbl:
			consume_inputs(f)
			f.side_dir = 1
			f.hold_age = 1
			enter(f, .Sidestep)
		case up_edge:
			// f/b already held on the press frame: diagonal jump skips the pending window.
			f.prejump_len = (cur.fwd || cur.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES
			enter(f, .Pre_Jump)
		case cur.down && cur.back:
			set_state(f, .Crouch_Block) // d/b bypasses the Down pending window
		case cur.down && (crouching || f.down_held >= VERT_PENDING_DOWN):
			set_state(f, .Crouch)
		case st == .Run && cur.fwd:
		case cur.fwd:
			set_state(f, .Walk_F)
		case cur.back:
			set_state(f, .Walk_B)
		case:
			set_state(f, .Neutral)
		}
	}
}

// Per-frame displacement for the fighter's current state.
// `tangent` = into-screen axis (perp of the P1->P2 direction), shared by both fighters.
@(private)
motion :: proc "contextless" (f: ^Fighter, tangent: Vec2) -> (d: Vec2, orbit: bool) {
	switch f.state {
	case .Neutral, .Crouch, .Crouch_Block, .Rising, .Pre_Jump, .Guard:
	case .Jump:
		d = f.jump_d
	case .Walk_F:
		d = vec2_scale(f.face, WALK_F_SPEED)
	case .Walk_B:
		d = vec2_scale(f.face, fixed_neg(WALK_B_SPEED))
	case .Sidestep:
		d = vec2_scale(tangent, SIDESTEP_SPEED * Fixed(f.side_dir))
		orbit = true
	case .Sidewalk:
		d = vec2_scale(tangent, SIDEWALK_SPEED * Fixed(f.side_dir))
		orbit = true
	case .Dash_F:
		d = vec2_scale(f.face, DASH_SPEED)
	case .Run:
		d = vec2_scale(f.face, RUN_SPEED)
	case .Backdash:
		d = vec2_scale(f.face, fixed_neg(BACKDASH_SPEED))
	}
	return
}

// Re-project `p` onto the circle around `center` with the radius of `from`.
// Keeps sidestep/sidewalk distance constant (orbit). Uses pre-step positions.
@(private)
orbit_project :: proc "contextless" (from, center, p: Vec2) -> Vec2 {
	r := vec2_length(vec2_sub(from, center))
	if r == 0 {return p}
	n := vec2_normalize(vec2_sub(p, center))
	return vec2_add(center, vec2_scale(n, r))
}

@(private)
clamp_arena :: proc "contextless" (p: Vec2) -> Vec2 {
	if vec2_length(p) <= ARENA_RADIUS {return p}
	return vec2_scale(vec2_normalize(p), ARENA_RADIUS)
}

// Push the pair apart along their connecting line. Weights are in
// {0, 1, 2} halves: (1,1) = symmetric split, (2,0) = only a moves, etc.
@(private)
separate :: proc "contextless" (a, b: ^Vec2, wa, wb: i64) {
	delta := vec2_sub(b^, a^)
	dist := vec2_length(delta)
	min_dist := Fixed(PUSHBOX_MIN_DIST)
	if dist >= min_dist {return}
	n := vec2_normalize(delta)
	if n.x == 0 && n.z == 0 {
		n = {FIXED_ONE, 0}
	}
	overlap := i64(min_dist - dist)
	half := (overlap + 1) / 2 // round up so rounding never leaves overlap
	a^ = vec2_sub(a^, vec2_scale(n, fixed_sat(half * wa)))
	b^ = vec2_add(b^, vec2_scale(n, fixed_sat(half * wb)))
}

// Body push: `a_pusher` says which fighter is the Walk_F walker. The overlap is split
// PUSH_DEFENDER_PCT / rest along r (role based, never by player index); the walker takes
// the remainder so the overlap is fully resolved.
@(private)
separate_push :: proc "contextless" (a, b: ^Vec2, a_pusher: bool) {
	delta := vec2_sub(b^, a^)
	dist := vec2_length(delta)
	min_dist := Fixed(PUSHBOX_MIN_DIST)
	if dist >= min_dist {return}
	n := vec2_normalize(delta)
	if n.x == 0 && n.z == 0 {
		n = {FIXED_ONE, 0}
	}
	overlap := i64(min_dist - dist)
	defender := overlap * PUSH_DEFENDER_PCT / 100
	pusher := overlap - defender
	sa := a_pusher ? pusher : defender
	sb := a_pusher ? defender : pusher
	a^ = vec2_sub(a^, vec2_scale(n, fixed_sat(sa)))
	b^ = vec2_add(b^, vec2_scale(n, fixed_sat(sb)))
}

@(private)
update_facing :: proc "contextless" (s: ^Game_State) {
	d := vec2_normalize(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	if d.x == 0 && d.z == 0 {
		d = {FIXED_ONE, 0}
	}
	// Facing is locked while airborne (takeoff facing).
	if s.fighters[0].state != .Jump {
		s.fighters[0].face = d
	}
	if s.fighters[1].state != .Jump {
		s.fighters[1].face = vec2_neg(d)
	}
}

// Hostile / corrupted state (bad snapshot, bad packet, memory damage) is clamped back into the documented
// ranges at the top of every step, so nothing can get stuck forever (invalid enum, huge counters) or
// overflow. A strict no-op for every state the sim itself produces (golden hash unchanged).
@(private)
sanitize :: proc "contextless" (f: ^Fighter) {
	if int(f.state) < 0 || int(f.state) > int(max(Fighter_State)) {
		enter(f, .Neutral)
	}
	f.state_frame = clamp(f.state_frame, STATE_FRAME_FLOOR, STATE_FRAME_CAP)
	if f.tap_dir < TAP_NONE || f.tap_dir > TAP_DOWN {
		f.tap_dir = TAP_NONE
	}
	f.tap_timer = clamp(f.tap_timer, 0, max(DOUBLE_TAP_WINDOW_VERT, UP_DOUBLETAP_WINDOW))
	f.hold_age = clamp(f.hold_age, 0, 32)
	f.prejump_len = clamp(f.prejump_len, 0, PREJUMP_FRAMES)
	f.side_chain = clamp(f.side_chain, 0, SIDEWAYS_CHAIN_FRAMES + 1)
	f.down_held = clamp(f.down_held, 0, VERT_PENDING_DOWN)
	f.wr_grace_frames = clamp(f.wr_grace_frames, 0, WR_GRACE_FRAMES)
	f.side_dir = clamp(f.side_dir, -1, 1)
	if f.hist_n < 0 || f.hist_n > HIST_N_CAP {
		f.hist_n = 0
	}
	f.cancel_mark = clamp(f.cancel_mark, 0, f.hist_n)
	f.cancel_n = clamp(f.cancel_n, 0, f.hist_n)
	f.last_cancel = clamp(f.last_cancel, 0, len(CANCEL_TABLE))
	f.prev_input &= ALL_BUTTONS_MASK
	for &h in f.input_hist {
		h &= ALL_BUTTONS_MASK
	}
	if f.state == .Jump {
		f.y = clamp(f.y, 0, JUMP_Y_CAP)
		f.vy = clamp(f.vy, -2 * JUMP_VY, 2 * JUMP_VY)
		f.jump_d = {clamp(f.jump_d.x, -FIXED_ONE, FIXED_ONE), clamp(f.jump_d.z, -FIXED_ONE, FIXED_ONE)}
	} else {
		f.y, f.vy, f.jump_d = 0, 0, {}
	}
	f.face = {clamp(f.face.x, -FIXED_ONE, FIXED_ONE), clamp(f.face.z, -FIXED_ONE, FIXED_ONE)}
	LIM :: ARENA_RADIUS + FIXED_ONE
	f.pos = {clamp(f.pos.x, -LIM, LIM), clamp(f.pos.z, -LIM, LIM)}
}

step :: proc "contextless" (s: ^Game_State, raw_inputs: [2]Input) {
	sanitize(&s.fighters[0])
	sanitize(&s.fighters[1])
	// Junk bits above the 8 defined buttons never enter state/hash.
	inputs: [2]Input
	for i in 0 ..< 2 {
		inputs[i] = transmute(Input)(transmute(u16)raw_inputs[i] & ALL_BUTTONS_MASK)
	}
	old := [2]Vec2{s.fighters[0].pos, s.fighters[1].pos}
	sep := vec2_sub(old[1], old[0])
	dist := vec2_length(sep)
	dir := vec2_normalize(sep)
	if dir.x == 0 && dir.z == 0 {
		dir = {FIXED_ONE, 0}
	}
	tangent := vec2_perp(dir)
	np: [2]Vec2

	// All motion is computed from pre-step positions so P1/P2 are symmetric.
	for i in 0 ..< 2 {
		f := &s.fighters[i]
		update_fighter(f, i, inputs[i], dist)
		d, orbit := motion(f, tangent)
		p := vec2_add(old[i], d)
		if orbit {
			p = orbit_project(old[i], old[1 - i], p)
		}
		np[i] = p
	}

	// Pushbox, then arena, then resolve any overlap the wall re-created by
	// moving only the fighter nearer the center.
	w0 := s.fighters[0].state == .Walk_F
	w1 := s.fighters[1].state == .Walk_F
	switch {
	case w0 && !w1:
		separate_push(&np[0], &np[1], true)
	case w1 && !w0:
		separate_push(&np[0], &np[1], false)
	case:
		separate(&np[0], &np[1], 1, 1)
	}
	// Wall re-creation: bounded clamp/separate loop (the fighter nearer the center absorbs the
	// overlap; both at the same radius split it). Converges to <= 1/256 m in the same step.
	for iter in 0 ..< WALL_ITERS {
		np[0] = clamp_arena(np[0])
		np[1] = clamp_arena(np[1])
		// 1st pass always runs (as before); later passes only while overlap remains beyond the tolerance
		if iter > 0 && vec2_length(vec2_sub(np[1], np[0])) >= Fixed(PUSHBOX_MIN_DIST) - WALL_TOL {break}
		l0 := vec2_length(np[0])
		l1 := vec2_length(np[1])
		if l0 < l1 {
			separate(&np[0], &np[1], 2, 0)
		} else if l1 < l0 {
			separate(&np[0], &np[1], 0, 2)
		} else {
			separate(&np[0], &np[1], 1, 1)
		}
	}
	np[0] = clamp_arena(np[0])
	np[1] = clamp_arena(np[1])

	s.fighters[0].pos = np[0]
	s.fighters[1].pos = np[1]
	update_facing(s)
	s.frame += 1
}
