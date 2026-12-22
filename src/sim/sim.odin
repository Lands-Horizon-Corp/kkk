package sim

// Deterministic 60 Hz movement sim (graybox part 1). See docs/systems/sim.md.
// Imports nothing. All procs contextless. All state fields are 4 bytes.

// ---- Movement_Tuning: placeholder constants. Units: world units (1.0 = 1 m) per frame. ----
WALK_F_SPEED :: FIXED_ONE * 45 / 1000 // 0.045
WALK_B_SPEED :: FIXED_ONE * 35 / 1000 // 0.035
SIDESTEP_FRAMES :: 20
SIDESTEP_DISTANCE :: FIXED_ONE // 1.0
SIDESTEP_SPEED :: SIDESTEP_DISTANCE / SIDESTEP_FRAMES
SIDEWALK_SPEED :: FIXED_ONE * 30 / 1000 // 0.030
DASH_FRAMES :: 16
DASH_SPEED :: FIXED_ONE * 120 / 1000 // 0.120
BACKDASH_FRAMES :: 18
BACKDASH_SPEED :: FIXED_ONE * 90 / 1000 // 0.090
RUN_SPEED :: FIXED_ONE * 100 / 1000 // 0.100
DOUBLE_TAP_WINDOW :: 12 // frames between the two presses (inclusive)
PUSHBOX_RADIUS :: FIXED_ONE * 4 / 10 // 0.4
ARENA_RADIUS :: FIXED_ONE * 8 // 8.0
START_X :: FIXED_ONE * 2 // fighters start at x = -2 / +2
START_HEALTH :: 100
PREJUMP_FRAMES :: 6 // grounded frames before takeoff; a 2nd Up press in here cancels into Sidestep
JUMP_VY :: FIXED_ONE * 120 / 1000 // 0.120 initial upward speed per frame
GRAVITY :: FIXED_ONE * 6 / 1000 // 0.006 per frame^2 -> apex ~1.2, ~40 frames airtime
JUMP_F_SPEED :: WALK_F_SPEED // horizontal speed locked at takeoff (u/f)
JUMP_B_SPEED :: WALK_B_SPEED // (u/b)
STATE_FRAME_CAP :: 100000 // state_frame saturates here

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
}

Game_State :: struct {
	frame:    u32,
	rng:      u32,
	fighters: [2]Fighter,
}

#assert(size_of(Fighter) == 60)
#assert(size_of(Game_State) == 128)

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
	f.tap_timer = DOUBLE_TAP_WINDOW
	return false
}

@(private)
update_fighter :: proc "contextless" (f: ^Fighter, idx: int, inp: Input) {
	if f.state_frame < STATE_FRAME_CAP {
		f.state_frame += 1
	}
	if f.tap_dir != TAP_NONE {
		if f.tap_timer == 0 {
			f.tap_dir = TAP_NONE
		} else {
			f.tap_timer -= 1
		}
	}

	cur := read_dirs(idx, inp)
	prev_inp := transmute(Input)u16(f.prev_input)
	f.prev_input = u32(transmute(u16)inp)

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

	// A second Up press during Pre_Jump cancels the jump into a +z Sidestep.
	// Checked before the pre-jump expires, so the last pre-jump frame still counts.
	if f.state == .Pre_Jump && up_dbl {
		f.side_dir = 1
		enter(f, .Sidestep)
	}

	// Timed / physical states advance.
	#partial switch f.state {
	case .Sidestep:
		if f.state_frame >= SIDESTEP_FRAMES {
			// Any held vertical direction (even the opposite one) continues as Sidewalk.
			if cur.up {
				f.side_dir = 1
				enter(f, .Sidewalk)
			} else if cur.down {
				f.side_dir = -1
				enter(f, .Sidewalk)
			} else {
				enter(f, .Neutral)
			}
		}
	case .Dash_F:
		if f.state_frame >= DASH_FRAMES {
			enter(f, cur.fwd ? .Run : .Neutral)
		}
	case .Backdash:
		if f.state_frame >= BACKDASH_FRAMES {
			enter(f, .Neutral)
		}
	case .Pre_Jump:
		if f.state_frame >= PREJUMP_FRAMES {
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
			enter(f, .Neutral)
		}
	}

	#partial switch f.state {
	case .Neutral, .Walk_F, .Walk_B, .Run, .Crouch, .Sidewalk:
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
			enter(f, .Neutral)
		}
		st := f.state
		walking := st == .Neutral || st == .Walk_F || st == .Walk_B
		switch {
		case dash_f && walking:
			enter(f, .Dash_F)
		case dash_b && (walking || st == .Run):
			enter(f, .Backdash)
		case down_dbl:
			f.side_dir = -1
			enter(f, .Sidestep)
		case up_dbl:
			f.side_dir = 1
			enter(f, .Sidestep)
		case up_edge:
			enter(f, .Pre_Jump)
		case cur.down:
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
// `tangent` = into-screen axis (perp of P1's facing), shared by both fighters.
@(private)
motion :: proc "contextless" (f: ^Fighter, tangent: Vec2) -> (d: Vec2, orbit: bool) {
	switch f.state {
	case .Neutral, .Crouch, .Pre_Jump:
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
	min_dist := PUSHBOX_RADIUS * 2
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

@(private)
update_facing :: proc "contextless" (s: ^Game_State) {
	d := vec2_normalize(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	if d.x == 0 && d.z == 0 {
		d = {FIXED_ONE, 0}
	}
	s.fighters[0].face = d
	s.fighters[1].face = vec2_neg(d)
}

step :: proc "contextless" (s: ^Game_State, raw_inputs: [2]Input) {
	// Junk bits above the 8 defined buttons never enter state/hash.
	inputs: [2]Input
	for i in 0 ..< 2 {
		inputs[i] = transmute(Input)(transmute(u16)raw_inputs[i] & ALL_BUTTONS_MASK)
	}
	old := [2]Vec2{s.fighters[0].pos, s.fighters[1].pos}
	tangent := vec2_perp(s.fighters[0].face)
	np: [2]Vec2

	// All motion is computed from pre-step positions so P1/P2 are symmetric.
	for i in 0 ..< 2 {
		f := &s.fighters[i]
		update_fighter(f, i, inputs[i])
		d, orbit := motion(f, tangent)
		p := vec2_add(old[i], d)
		if orbit {
			p = orbit_project(old[i], old[1 - i], p)
		}
		np[i] = p
	}

	// Pushbox, then arena, then resolve any overlap the wall re-created by
	// moving only the fighter nearer the center.
	separate(&np[0], &np[1], 1, 1)
	np[0] = clamp_arena(np[0])
	np[1] = clamp_arena(np[1])
	l0 := vec2_length(np[0])
	l1 := vec2_length(np[1])
	if l0 < l1 {
		separate(&np[0], &np[1], 2, 0)
	} else if l1 < l0 {
		separate(&np[0], &np[1], 0, 2)
	} else {
		separate(&np[0], &np[1], 1, 1)
	}
	np[0] = clamp_arena(np[0])
	np[1] = clamp_arena(np[1])

	s.fighters[0].pos = np[0]
	s.fighters[1].pos = np[1]
	update_facing(s)
	s.frame += 1
}
