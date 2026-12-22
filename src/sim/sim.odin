package sim

Button :: enum u8 {
	Left,
	Right,
	Up,
	Down,
	Light,
	Medium,
	Heavy,
}

Input :: bit_set[Button;u16]

Facing :: enum i32 {
	Right,
	Left,
}

Fighter_State :: enum i32 {
	Idle,
	Walk,
	Jump,
}

// All fields 4 bytes: no padding, so byte comparison/hashing is exact.
Fighter :: struct {
	pos_x, pos_y:  Fixed,
	vel_x, vel_y:  Fixed,
	facing:        Facing,
	health:        i32,
	state:         Fighter_State,
	state_frame:   i32,
}

// Plain-old-data: no pointers, slices, dynamic arrays or strings.
Game_State :: struct {
	frame:    u32,
	rng:      u32,
	fighters: [2]Fighter,
}

MAX_HEALTH :: i32(1000)
STAGE_HALF_WIDTH :: Fixed(400 << FIXED_SHIFT)
START_OFFSET :: Fixed(100 << FIXED_SHIFT)
WALK_SPEED :: Fixed(3 << FIXED_SHIFT)
JUMP_VELOCITY :: Fixed(14 << FIXED_SHIFT)
GRAVITY :: Fixed(7 << (FIXED_SHIFT - 1)) // 3.5 units/frame^2
GROUND_Y :: Fixed(0)

init :: proc "contextless" (state: ^Game_State) {
	state^ = {}
	state.rng = RNG_DEFAULT_SEED
	state.fighters[0] = {pos_x = -START_OFFSET, facing = .Right, health = MAX_HEALTH}
	state.fighters[1] = {pos_x = START_OFFSET, facing = .Left, health = MAX_HEALTH}
}

step :: proc "contextless" (state: ^Game_State, inputs: [2]Input) {
	for i in 0 ..< 2 {
		update_fighter(&state.fighters[i], inputs[i])
	}
	for i in 0 ..< 2 {
		face_opponent(&state.fighters[i], state.fighters[1 - i])
	}
	state.frame += 1
}

@(private)
set_state :: proc "contextless" (f: ^Fighter, s: Fighter_State) {
	if f.state != s {
		f.state = s
		f.state_frame = 0
	}
}

@(private)
update_fighter :: proc "contextless" (f: ^Fighter, in_: Input) {
	grounded := f.state != .Jump
	if grounded {
		dir := 0
		if .Left in in_ {dir -= 1}
		if .Right in in_ {dir += 1}
		f.vel_x = Fixed(dir) * WALK_SPEED
		f.vel_y = 0
		if .Up in in_ {
			f.vel_y = JUMP_VELOCITY
			set_state(f, .Jump)
		} else {
			set_state(f, .Walk if dir != 0 else .Idle)
		}
	} else {
		f.vel_y -= GRAVITY
	}

	f.pos_x += f.vel_x
	f.pos_y += f.vel_y

	if f.state == .Jump && f.pos_y <= GROUND_Y && f.vel_y < 0 {
		f.pos_y = GROUND_Y
		f.vel_y = 0
		f.vel_x = 0
		set_state(f, .Idle)
	}
	f.pos_x = fixed_clamp(f.pos_x, -STAGE_HALF_WIDTH, STAGE_HALF_WIDTH)
	f.state_frame += 1
}

@(private)
face_opponent :: proc "contextless" (f: ^Fighter, other: Fighter) {
	if other.pos_x > f.pos_x {
		f.facing = .Right
	} else if other.pos_x < f.pos_x {
		f.facing = .Left
	}
}
