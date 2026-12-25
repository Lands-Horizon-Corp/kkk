package sim

// Input layer: buttons, SOCD directions, the 16-frame ring buffer queries, the double-tap tracker
// and the per-step Step_Ctx that state handlers read. Pure functions of Fighter + Input.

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

ALL_BUTTONS_MASK :: 0xFF // the 8 defined Button bits

// The pad as the sim sees it (ADR 0018): junk bits above the 8 defined buttons dropped, and opposite
// cardinals held together (Left+Right, Up+Down) both cleared = Neutral on that axis. Stateless (no
// last-wins / first-wins), directions only: B1..B4 are never touched, so chords 1+2 / 3+4 / 1+3 / 2+4
// pass through. Applied once at the input boundary in `step`, so the ring, prev_input, press edges and
// taps only ever see this value. Idempotent. The replay recorder stores the same value.
canonical_input :: proc "contextless" (inp: Input) -> Input {
	v := transmute(Input)(transmute(u16)inp & ALL_BUTTONS_MASK)
	if .Left in v && .Right in v {
		v -= {.Left, .Right}
	}
	if .Up in v && .Down in v {
		v -= {.Up, .Down}
	}
	return v
}

// Directions relative to the fighter (P1 forward = Right, P2 forward = Left).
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

// Raw press edges (button newly down AND post-SOCD direction active) of THIS frame.
@(private)
Press_Edges :: struct {
	fwd, back, up, down: bool,
}

// Live double-tap flags from the tracker (also cover the synthetic d tap armed by a crouch release).
@(private)
Taps :: struct {
	f, b, u, d: bool,
}

// Everything a state handler needs to know about this frame's input. Built once per fighter per
// step by read_step_input; never stored in Game_State.
@(private)
Step_Ctx :: struct {
	idx:   int, // 0 = P1, 1 = P2
	dist:  Fixed, // distance to the opponent at the start of the step
	toward: Vec2, // unit vector toward the opponent at the start of the step (the radial axis)
	dirs:  Dirs,
	edges: Press_Edges,
	taps:  Taps,
	owed:  i32, // ticks of the state's motion to pay back this step (a cancelled single stood still for them, ADR 0031)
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

// Start of every step: state_frame and the grace / tap counters advance by one.
@(private)
tick_timers :: proc "contextless" (f: ^Fighter) {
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
}

// Is the 2nd press of a double-tap still held? Only Sidestep and Dash_F track it (hold_age).
@(private)
second_press_held :: proc "contextless" (f: ^Fighter, d: Dirs) -> bool {
	#partial switch f.state {
	case .Sidestep:
		return f.side_dir > 0 ? d.up : d.down
	case .Dash_F:
		return d.fwd
	case .Sidewalk:
		return true // hold_age > 0 = frames since the held key was released (SIDEWALK_EASE_FRAMES ramp)
	case .Crouch, .Crouch_Block, .Crouch_Walk, .Crouch_Dash, .Bt_Crouch:
		return true // hold_age is the crouch-posture counter here (is_full_crouch): it runs on every frame of the posture
	case .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R:
		return true // the count runs on once a 2nd tap queued a roll (roll_tap_watch); 0 = nothing queued
	}
	return false
}

// Reads this frame's input into the fighter (history ring, prev_input, hold / down counters, tap
// tracker) and returns the Step_Ctx the handlers use. Order matters: timers, ring, hold tracking,
// edges, tap registration.
@(private)
read_step_input :: proc "contextless" (f: ^Fighter, idx: int, inp: Input, dist: Fixed) -> Step_Ctx {
	tick_timers(f)
	f.hist_n += 1
	f.input_hist[int(f.hist_n) & (HIST_LEN - 1)] = transmute(u16)inp
	f.input_hist48[int(f.hist_n) % HIST48_LEN] = transmute(u16)inp // ADR 0034: the same canonical pad, 48 deep

	cur := read_dirs(idx, inp)
	prev_inp := transmute(Input)u16(f.prev_input)
	f.prev_input = u32(transmute(u16)inp)

	if f.hold_age > 0 {
		f.hold_age = second_press_held(f, cur) ? min(f.hold_age + 1, 32) : 0
	}
	f.down_held = cur.down ? min(f.down_held + 1, VERT_PENDING_DOWN) : 0

	// Press edges come from the RAW newly-pressed button, qualified by the post-SOCD direction
	// being active. A direction that merely re-emerges after SOCD (hold R, tap L, release L) has
	// no raw edge and never counts as a tap.
	newly := inp - prev_inp
	fwd_btn := rel_button(idx, .Fwd)
	back_btn := rel_button(idx, .Back)
	e := Press_Edges {
		fwd  = cur.fwd && fwd_btn in newly,
		back = cur.back && back_btn in newly,
		up   = cur.up && .Up in newly,
		down = cur.down && .Down in newly,
	}

	t: Taps
	t.f = e.fwd && register_tap(f, TAP_FWD)
	t.b = e.back && register_tap(f, TAP_BACK)
	t.u = e.up && register_tap(f, TAP_UP)
	t.d = e.down && register_tap(f, TAP_DOWN)
	// A held first press (hop / crouch) is not a tap: this press becomes the new first tap.
	if t.u && !vert_pair_ok(f, idx, .Up, UP_DOUBLETAP_WINDOW) {
		t.u = false
		f.tap_dir = TAP_UP
		f.tap_timer = UP_DOUBLETAP_WINDOW
	}
	if t.d && !vert_pair_ok(f, idx, .Down, DOUBLE_TAP_WINDOW_VERT) {
		t.d = false
		f.tap_dir = TAP_DOWN
		f.tap_timer = DOUBLE_TAP_WINDOW_VERT
	}
	// A chord (two direction presses on one frame) is never part of a double-tap: it voids any
	// pending tap and starts none.
	if int(e.fwd) + int(e.back) + int(e.up) + int(e.down) > 1 {
		t = {}
		f.tap_dir = TAP_NONE
		f.tap_timer = 0
	}
	return {idx = idx, dist = dist, dirs = cur, edges = e, taps = t}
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

// ---- The 48-tick direction history (ADR 0034). Same canonical (post-SOCD) pad as the 16 ring, read-only queries, pure, POD.
// `ago` 0 = this tick; a slot older than hist_n (not recorded yet) reads as empty. The 16 ring and its queries are unchanged. ----

// Input `ago` ticks back (0 = this tick, up to 47). Older / not yet recorded = empty.
hist48_input :: proc "contextless" (f: ^Fighter, ago: int) -> Input {
	if ago < 0 || ago >= HIST48_LEN || ago > int(f.hist_n) {return {}}
	return transmute(Input)f.input_hist48[(int(f.hist_n) - ago) % HIST48_LEN]
}

// Press edge of `d` `ago` ticks back (button newly down AND post-SOCD direction active), same rule as dir_pressed_at. The oldest slot
// (47) has no predecessor: false.
dir_pressed_at48 :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, ago: int) -> bool {
	if ago < 0 || ago > HIST48_LEN - 2 {return false}
	cur := hist48_input(f, ago)
	b := rel_button(idx, d)
	return rel_active(idx, cur, d) && b in cur && b not_in hist48_input(f, ago + 1)
}

// How many consecutive ticks `d` has been active, counting back from `ago` (0 = not active at `ago`; capped at what the ring still holds).
dir_hold_ticks_at :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, ago: int) -> int {
	n := 0
	for k in max(ago, 0) ..< HIST48_LEN {
		if !rel_active(idx, hist48_input(f, k), d) {break}
		n += 1
	}
	return n
}

// How long `d` has been held up to and including this tick (0 = not held now; at most 48).
dir_hold_ticks :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> int {
	return dir_hold_ticks_at(f, idx, d, 0)
}

// How many consecutive ticks no direction at all was held, counting back from `ago` (the `n` of f,n,d,d/f).
neutral_ticks_at :: proc "contextless" (f: ^Fighter, idx: int, ago: int) -> int {
	n := 0
	for k in max(ago, 0) ..< HIST48_LEN {
		cur := hist48_input(f, k)
		if rel_active(idx, cur, .Fwd) || rel_active(idx, cur, .Back) || rel_active(idx, cur, .Up) || rel_active(idx, cur, .Down) {break}
		n += 1
	}
	return n
}

// Ticks since the `nth` newest (0 = newest) press edge of `d`, searched over the whole 48 ring; -1 = none. The edge ticks of a
// motion (f,n,d,d/f: the f edge, the d edge) are read this way, `nth` 1 = the one before.
press_ago48 :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, nth := 0) -> int {
	seen := 0
	for k in 0 ..= HIST48_LEN - 2 {
		if dir_pressed_at48(f, idx, d, k) {
			if seen == nth {return k}
			seen += 1
		}
	}
	return -1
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

// The crouch dash motion f, n, d, d/f, judged on the frame d/f ARRIVES (fwd press edge now, down held, nothing
// else). Reading the ring newest to oldest from the f press (at most CROUCH_DASH_WINDOW frames back) to the
// frame before now, the frames must go: f only ... neutral ... down only, each stage at least one frame and no
// stage skipped (f, d without the neutral is NOT the motion; a chord d+f is not either). Pure, deterministic.
@(private)
crouch_dash_input :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	return crouch_dash_input_at(f, idx, 0, false)
}

// The same motion judged on the frame `off` frames ago (the d/f arrival frame is `off` back). `need_live` also
// requires the f press of the motion to be unconsumed (newer than cancel_mark): a motion that already started a
// dash / chain can never fire a second time (the Crouch_Dash chain rows use it, with a buffer look-back).
@(private)
crouch_dash_input_at :: proc "contextless" (f: ^Fighter, idx: int, off: int, need_live: bool) -> bool {
	now := read_dirs(idx, hist_input(f, off))
	if !(now.down && now.fwd) || now.up || !dir_pressed_at(f, idx, .Fwd, off) {return false}
	k1 := 0
	for k in 1 ..= CROUCH_DASH_WINDOW {
		if dir_pressed_at(f, idx, .Fwd, off + k) {
			k1 = k
			break
		}
	}
	if k1 == 0 {return false}
	if need_live && !live(f, off + k1) {return false}
	stage := 0 // 0 = f only, 1 = neutral, 2 = down only
	for ago := k1; ago >= 1; ago -= 1 {
		d := read_dirs(idx, hist_input(f, off + ago))
		cls: int
		switch {
		case d.fwd && !d.back && !d.up && !d.down:
			cls = 0
		case !d.fwd && !d.back && !d.up && !d.down:
			cls = 1
		case d.down && !d.fwd && !d.back && !d.up:
			cls = 2
		case:
			return false
		}
		if cls == stage + 1 {
			stage = cls
		} else if cls != stage {
			return false
		}
	}
	return stage == 2
}

// The crouch-dash motion completed inside the cancel buffer window and not yet consumed.
@(private)
buffered_crouch_dash :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	for k in 0 ..= CANCEL_BUFFER_FRAMES {
		if crouch_dash_input_at(f, idx, k, true) {return true}
	}
	return false
}

// ---- Cancel buffering: events that happened up to CANCEL_BUFFER_FRAMES ago and were not consumed. ----
@(private)
live :: proc "contextless" (f: ^Fighter, ago: int) -> bool {
	return int(f.hist_n) - ago > int(f.cancel_mark)
}

// An attack-button edge: unconsumed (cancel_mark) and not spent by a cancelled single (btn_mark, ADR 0031).
@(private)
live_btn :: proc "contextless" (f: ^Fighter, ago: int) -> bool {
	return int(f.hist_n) - ago > max(int(f.cancel_mark), int(f.btn_mark))
}

@(private)
buffered_press :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, buf := CANCEL_BUFFER_FRAMES) -> bool {
	for k in 0 ..= buf {
		if live(f, k) && dir_pressed_at(f, idx, d, k) {return true}
	}
	return false
}

// A double-tap whose second press is within the buffer window; both presses must be unconsumed.
@(private)
buffered_double_tap :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir, window: int, buf := CANCEL_BUFFER_FRAMES) -> bool {
	for k in 0 ..= buf {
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

// Marks every input seen so far as spent: buffered scans only look at newer presses.
@(private)
consume_inputs :: proc "contextless" (f: ^Fighter) {
	f.cancel_mark = f.hist_n
}
