package sim

import "core:testing"

GOLDEN_HASH_900: u64 : 0xd8aaadd338e18a2a

mirror :: proc(i: Input) -> Input {
	o := i - {.Left, .Right}
	if .Left in i {o += {.Right}}
	if .Right in i {o += {.Left}}
	return o
}

dist :: proc(s: ^Game_State) -> Fixed {
	return vec2_length(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
}

// P1 forward input (Right).
FWD :: Input{.Right}
BACK :: Input{.Left}

run :: proc(s: ^Game_State, p1, p2: Input, n: int) {
	for _ in 0 ..< n {
		step(s, {p1, p2})
	}
}

abs_diff :: proc(a, b: Fixed) -> Fixed {
	return fixed_abs(a - b)
}

@(test)
test_fixed_basic :: proc(t: ^testing.T) {
	testing.expect_value(t, fixed_mul(FIXED_ONE * 3, FIXED_ONE / 2), FIXED_ONE * 3 / 2)
	// round toward zero, symmetric
	testing.expect_value(t, fixed_mul(Fixed(-3), Fixed(1) * 32768), Fixed(-1))
	testing.expect_value(t, fixed_mul(Fixed(3), Fixed(1) * 32768), Fixed(1))
	testing.expect_value(t, fixed_div(FIXED_ONE, FIXED_ONE * 3), Fixed(21845))
	testing.expect_value(t, fixed_div(-FIXED_ONE, FIXED_ONE * 3), Fixed(-21845))
	testing.expect_value(t, fixed_mul(FIXED_MAX, FIXED_MAX), FIXED_MAX)
	testing.expect_value(t, fixed_mul(FIXED_MIN, FIXED_MAX), FIXED_MIN)
	testing.expect_value(t, fixed_div(FIXED_ONE, 0), FIXED_MAX)
	testing.expect_value(t, fixed_div(-FIXED_ONE, 0), FIXED_MIN)
	testing.expect_value(t, fixed_div(0, 0), Fixed(0))
	testing.expect_value(t, fixed_abs(FIXED_MIN), FIXED_MAX)
	testing.expect_value(t, fixed_to_int(Fixed(-1)), i32(-1))
}

@(test)
test_isqrt_normalize :: proc(t: ^testing.T) {
	testing.expect_value(t, isqrt(0), u64(0))
	testing.expect_value(t, isqrt(1), u64(1))
	testing.expect_value(t, isqrt(15), u64(3))
	testing.expect_value(t, isqrt(16), u64(4))
	testing.expect_value(t, isqrt(1 << 62), u64(1 << 31))
	testing.expect_value(t, isqrt(max(u64)), u64(max(u32)))
	testing.expect_value(t, vec2_length({fixed_from_int(3), fixed_from_int(4)}), fixed_from_int(5))
	testing.expect_value(t, vec2_length({fixed_from_int(-3), fixed_from_int(-4)}), fixed_from_int(5))
	testing.expect_value(t, vec2_length({FIXED_MAX, FIXED_MAX}), FIXED_MAX) // saturates
	z := vec2_normalize({})
	testing.expect_value(t, z, Vec2{})
	n := vec2_normalize({fixed_from_int(-10), 0})
	testing.expect_value(t, n, Vec2{-FIXED_ONE, 0})
	n = vec2_normalize({fixed_from_int(-3), fixed_from_int(-4)})
	testing.expect(t, abs_diff(n.x, -FIXED_ONE * 6 / 10) <= 2)
	testing.expect(t, abs_diff(n.z, -FIXED_ONE * 8 / 10) <= 2)
	// symmetry under negation
	p := vec2_normalize({Fixed(12345), Fixed(-6789)})
	q := vec2_normalize({Fixed(-12345), Fixed(6789)})
	testing.expect_value(t, q, vec2_neg(p))
}

@(test)
test_init_facing :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	testing.expect_value(t, s.fighters[0].face, Vec2{FIXED_ONE, 0})
	testing.expect_value(t, s.fighters[1].face, Vec2{-FIXED_ONE, 0})
	testing.expect_value(t, s.fighters[0].health, i32(START_HEALTH))
}

@(test)
test_walk :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	d0 := dist(&s)
	run(&s, FWD, {}, 20)
	d1 := dist(&s)
	testing.expect(t, d1 < d0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	run(&s, BACK, {}, 40)
	testing.expect(t, dist(&s) > d1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_B)
	// P2 forward = Left
	init(&s)
	run(&s, {}, {.Left}, 20)
	testing.expect(t, dist(&s) < d0)
}

// Double-tap a direction button: press, release 1 frame, press (then caller holds/releases).
dtap :: proc(s: ^Game_State, p1: Input, p2: Input = {}) {
	run(s, p1, p2, 1)
	run(s, {}, {}, 1)
	run(s, p1, p2, 1)
}

@(test)
test_sidestep :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	d0 := dist(&s)
	dtap(&s, {.Up})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	run(&s, {}, {}, SIDESTEP_FRAMES - 1) // release: sidestep still completes
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	run(&s, {}, {}, 1)
	z := s.fighters[0].pos.z
	testing.expect(t, z > 0) // Up = into screen = +z
	testing.expect(t, abs_diff(z, SIDESTEP_DISTANCE) < FIXED_ONE / 8)
	testing.expect(t, abs_diff(dist(&s), d0) < FIXED_ONE / 32)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].y, Fixed(0)) // never jumped

	// Down double-tap goes toward the camera; holding after = sidewalk
	init(&s)
	dtap(&s, {.Down})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	run(&s, {.Down}, {}, 25)
	testing.expect(t, s.fighters[0].pos.z < 0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)

	// P2 uses the same z sign
	init(&s)
	dtap(&s, {}, {.Up})
	run(&s, {}, {}, SIDESTEP_FRAMES)
	testing.expect(t, s.fighters[1].pos.z > 0)

	// single taps never sidestep
	init(&s)
	run(&s, {.Down}, {}, 1)
	run(&s, {}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].pos.z, Fixed(0))
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, 60)
	testing.expect_value(t, s.fighters[0].pos.z, Fixed(0))

	// second Up too late (after pre-jump ended): jump, no sidestep
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, PREJUMP_FRAMES + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
}

@(test)
test_sidewalk_keeps_distance :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	d0 := dist(&s)
	dtap(&s, {.Up})
	run(&s, {.Up}, {}, SIDESTEP_FRAMES + 60)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	testing.expect(t, s.fighters[0].pos.z > SIDESTEP_DISTANCE)
	testing.expect(t, abs_diff(dist(&s), d0) < FIXED_ONE / 16)
	// facing stays unit length-ish and points at opponent
	f := s.fighters[0].face
	testing.expect(t, abs_diff(vec2_length(f), FIXED_ONE) <= 4)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_sidewalk_reversal_and_lockout_hold :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	dtap(&s, {.Up})
	run(&s, {.Up}, {}, SIDESTEP_FRAMES + 10)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	z1 := s.fighters[0].pos.z
	// reverse: Down held (Up released) switches orbit direction, stays Sidewalk
	run(&s, {.Down}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	testing.expect_value(t, s.fighters[0].side_dir, i32(-1))
	testing.expect(t, s.fighters[0].pos.z < z1)

	// Opposite direction already held when the sidestep expires -> Sidewalk that way
	init(&s)
	dtap(&s, {.Up})
	run(&s, {.Down}, {}, SIDESTEP_FRAMES + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	testing.expect_value(t, s.fighters[0].side_dir, i32(-1))

	// Held through the sidestep lockout without any fresh edge
	init(&s)
	dtap(&s, {.Up})
	run(&s, {.Up}, {}, SIDESTEP_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
}

@(test)
test_crouch :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	run(&s, {.Down}, {}, 40)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	// walking disabled while crouching
	run(&s, {.Down, .Right}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	// dashes cannot start from crouch
	init(&s)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Right}, {}, 1)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Right}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
}

@(test)
test_jump :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
	run(&s, {}, {}, PREJUMP_FRAMES - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	apex: Fixed
	air := 0
	for s.fighters[0].state == .Jump && air < 200 {
		step(&s, {{}, {}})
		apex = max(apex, s.fighters[0].y)
		air += 1
	}
	testing.expect(t, apex > FIXED_ONE / 2)
	testing.expect(t, air > 20 && air < 100)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0}) // straight up: no drift

	// deterministic repeat
	s2: Game_State
	init(&s2)
	run(&s2, {.Up}, {}, 1)
	run(&s2, {}, {}, PREJUMP_FRAMES + air)
	testing.expect(t, s == s2)

	// holding Up does not bunny-hop
	init(&s)
	run(&s, {.Up}, {}, 200)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
}

// Jump with `p1`/`p2` held at takeoff; returns x travel of both at landing.
jump_travel :: proc(p1, p2: Input) -> (dx1, dx2: Fixed, s: Game_State) {
	init(&s)
	x1, x2 := s.fighters[0].pos.x, s.fighters[1].pos.x
	run(&s, p1, p2, PREJUMP_FRAMES + 1) // held through takeoff
	for s.fighters[0].state == .Jump || s.fighters[1].state == .Jump {
		step(&s, {{}, {}})
	}
	return s.fighters[0].pos.x - x1, s.fighters[1].pos.x - x2, s
}

@(test)
test_jump_directions_symmetric :: proc(t: ^testing.T) {
	// u/f
	dx1, dx2, s := jump_travel({.Up, .Right}, {.Up, .Left})
	testing.expect(t, dx1 > FIXED_ONE / 2)
	testing.expect_value(t, dx2, fixed_neg(dx1))
	testing.expect_value(t, s.fighters[1].pos.x, fixed_neg(s.fighters[0].pos.x))
	// u/b
	dx1, dx2, s = jump_travel({.Up, .Left}, {.Up, .Right})
	testing.expect(t, dx1 < -FIXED_ONE / 2)
	testing.expect_value(t, dx2, fixed_neg(dx1))
	// u: neutral
	dx1, dx2, s = jump_travel({.Up}, {.Up})
	testing.expect_value(t, dx1, Fixed(0))
	testing.expect_value(t, dx2, Fixed(0))
	// velocity locked: releasing / reversing in the air changes nothing
	a, _, _ := jump_travel({.Up, .Right}, {})
	s2: Game_State
	init(&s2)
	x0 := s2.fighters[0].pos.x
	run(&s2, {.Up, .Right}, {}, PREJUMP_FRAMES + 1)
	for s2.fighters[0].state == .Jump {
		step(&s2, {BACK, {}})
	}
	// only the landing frame may differ (it already walks back on that step)
	testing.expect(t, abs_diff(s2.fighters[0].pos.x - x0, a) <= WALK_B_SPEED + 8)
}

@(test)
test_jump_cancel_to_sidestep :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// press, release, press again inside the pre-jump window (min gap)
	dtap(&s, {.Up})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].side_dir, i32(1))
	run(&s, {}, {}, 80)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	testing.expect(t, s.fighters[0].pos.z > 0)

	// the latest legal second press (gap == PREJUMP_FRAMES) still cancels
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, PREJUMP_FRAMES - 1)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)

	// one frame later: jump already left the ground
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, PREJUMP_FRAMES)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)

	// double-tap Down: first press crouches immediately, second cancels to -z sidestep
	init(&s)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	run(&s, {}, {}, 1)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].side_dir, i32(-1))
}

@(test)
test_socd_no_phantom_edge :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// hold forward, tap back (SOCD cancels), release back, forward re-emerges: no dash
	run(&s, FWD, {}, 1)
	run(&s, FWD + BACK, {}, 1)
	run(&s, FWD, {}, 1)
	testing.expect(t, s.fighters[0].state != .Dash_F && s.fighters[0].state != .Run)
	// and a real tap right after is only the first tap of a pair... still no dash
	run(&s, FWD, {}, 20)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)

	// vertical: hold Down (crouch), tap Up (cancel), release Up -> Down re-emerges: no sidestep
	init(&s)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Up}, {}, 1)
	run(&s, {.Down}, {}, 1)
	testing.expect(t, s.fighters[0].state != .Sidestep)
	// hold Up through: tap Down, release Down: no jump from phantom Up edge
	init(&s)
	run(&s, {.Up, .Down}, {}, 1)
	run(&s, {.Up}, {}, 1)
	testing.expect(t, s.fighters[0].state != .Pre_Jump)
}

@(test)
test_junk_bits_ignored :: proc(t: ^testing.T) {
	a, b: Game_State
	init(&a)
	init(&b)
	junk := transmute(Input)u16(0xFF00)
	for fr in 0 ..< 100 {
		in1 := Input{.Right} if fr % 7 < 3 else Input{}
		step(&a, {in1, {.Up}})
		step(&b, {in1 + junk, {.Up} + junk})
		testing.expect_value(t, state_hash(&a), state_hash(&b))
	}
}

@(test)
test_state_frame_saturates :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].state_frame = STATE_FRAME_CAP
	run(&s, {}, {}, 5)
	testing.expect_value(t, s.fighters[0].state_frame, i32(STATE_FRAME_CAP))
}

@(test)
test_dash_double_tap :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// tap, release 3, tap -> dash
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 3)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
	testing.expect_value(t, s.fighters[0].state_frame, i32(0))

	// window edge: second press exactly WINDOW frames after first is OK
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, DOUBLE_TAP_WINDOW - 1)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)

	// one frame too late: no dash
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, DOUBLE_TAP_WINDOW)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)

	// single tap and hold never dash
	init(&s)
	for _ in 0 ..< 120 {
		step(&s, {FWD, {}})
		testing.expect(t, s.fighters[0].state != .Dash_F && s.fighters[0].state != .Run)
	}

	// backdash
	init(&s)
	run(&s, BACK, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, BACK, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Backdash)
	x0 := s.fighters[0].pos.x
	run(&s, {}, {}, BACKDASH_FRAMES) // lockout then neutral
	testing.expect(t, s.fighters[0].pos.x < x0)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)

	// P2 dash uses Left
	init(&s)
	run(&s, {}, {.Left}, 1)
	run(&s, {}, {}, 2)
	run(&s, {}, {.Left}, 1)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Dash_F)
}

@(test)
test_dash_lockout_and_run :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, 1) // dash starts
	// holding forward through the dash: no re-dash, then Run
	run(&s, FWD, {}, DASH_FRAMES - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Run)
	run(&s, FWD, {}, 10)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Run)
	x0 := s.fighters[0].pos.x
	run(&s, FWD, {}, 1)
	testing.expect(t, s.fighters[0].pos.x - x0 > WALK_F_SPEED)
	// release -> neutral
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)

	// released during dash: neutral after dash
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, DASH_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

@(test)
test_pushbox_and_arena :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// both back away into the walls
	for _ in 0 ..< 600 {
		step(&s, {BACK, {.Right}})
		for f in s.fighters {
			testing.expect(t, vec2_length(f.pos) <= ARENA_RADIUS + FIXED_ONE / 256)
		}
	}
	// P2 pinned at wall, P1 chases and pushes
	init(&s)
	min_d := FIXED_MAX
	for _ in 0 ..< 600 {
		step(&s, {FWD, {.Right}})
		min_d = min(min_d, dist(&s))
		for f in s.fighters {
			testing.expect(t, vec2_length(f.pos) <= ARENA_RADIUS + FIXED_ONE / 256)
		}
	}
	testing.expect(t, min_d >= PUSHBOX_RADIUS * 2 - FIXED_ONE / 256)

	// head-on walk: never overlap
	init(&s)
	for _ in 0 ..< 200 {
		step(&s, {FWD, {.Left}})
		testing.expect(t, dist(&s) >= PUSHBOX_RADIUS * 2 - FIXED_ONE / 256)
	}

	// identical positions get separated deterministically
	init(&s)
	s.fighters[1].pos = s.fighters[0].pos
	step(&s, {{}, {}})
	testing.expect(t, dist(&s) >= PUSHBOX_RADIUS * 2 - FIXED_ONE / 256)
}

// Deterministic input script: explicit prefix then LCG-driven chunks.
script :: proc(frame: int, lcg: ^u32, hold: ^[2]Input, left: ^[2]int) -> [2]Input {
	if frame < 160 {
		// P1: dash, run, double-tap sidestep + sidewalk, crouch, u/f jump
		// P2: crouch, jump straight, sidestep down, backdash
		p1: Input
		p2: Input
		switch {
		case frame < 1:
			p1 = FWD
		case frame < 4:
		case frame < 30:
			p1 = FWD
		case frame < 31:
		case frame == 31 || frame == 33:
			p1 = {.Up}
		case frame >= 34 && frame < 70:
			p1 = {.Up}
		case frame >= 100 && frame < 110:
			p1 = {.Down}
		case frame >= 120 && frame < 130:
			p1 = {.Up, .Right}
		}
		switch {
		case frame >= 5 && frame < 12:
			p2 = {.Down}
		case frame >= 40 && frame < 41:
			p2 = {.Right}
		case frame >= 43 && frame < 44:
			p2 = {.Right}
		case frame >= 90 && frame < 92:
			p2 = {.Down}
		case frame >= 93 && frame < 95:
			p2 = {.Down}
		case frame >= 130 && frame < 132:
			p2 = {.Up}
		}
		return {p1, p2}
	}
	pool := [?]Input{{}, {.Right}, {.Left}, {.Up}, {.Down}, {.Right, .Up}, {.Left, .Down}, {.Right, .B1}}
	for i in 0 ..< 2 {
		if left[i] == 0 {
			lcg^ = lcg^ * 1664525 + 1013904223
			hold[i] = pool[(lcg^ >> 16) % len(pool)]
			left[i] = int((lcg^ >> 8) % 9) + 1
		}
		left[i] -= 1
	}
	return hold^
}

run_script :: proc(s: ^Game_State, frames: int) -> (seen: bit_set[Fighter_State]) {
	init(s)
	lcg: u32 = 12345
	hold: [2]Input
	left: [2]int
	for fr in 0 ..< frames {
		step(s, script(fr, &lcg, &hold, &left))
		seen += {s.fighters[0].state, s.fighters[1].state}
	}
	return
}

@(test)
test_determinism_and_golden :: proc(t: ^testing.T) {
	a, b: Game_State
	seen_a := run_script(&a, 900)
	seen_b := run_script(&b, 900)
	testing.expect_value(t, state_hash(&a), state_hash(&b))
	testing.expect(t, a == b)
	testing.expect(t, seen_a >= {.Sidestep, .Sidewalk, .Dash_F, .Backdash, .Crouch, .Pre_Jump, .Jump})
	testing.expect_value(t, seen_a, seen_b)
	testing.expectf(t, state_hash(&a) == GOLDEN_HASH_900, "golden hash changed: 0x%x", state_hash(&a))
}

@(test)
test_snapshot_restore :: proc(t: ^testing.T) {
	a, b: Game_State
	_ = run_script(&a, 300)
	snap := a
	lcg: u32 = 999
	hold: [2]Input
	left: [2]int
	for fr in 300 ..< 500 {
		step(&a, script(fr, &lcg, &hold, &left))
	}
	b = snap
	lcg = 999
	hold = {}
	left = {}
	for fr in 300 ..< 500 {
		step(&b, script(fr, &lcg, &hold, &left))
	}
	testing.expect(t, a == b)
	testing.expect_value(t, state_hash(&a), state_hash(&b))
}

@(test)
test_mirror_symmetry :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	lcg: u32 = 777
	hold: [2]Input
	left: [2]int
	for fr in 0 ..< 900 {
		in2 := script(fr, &lcg, &hold, &left)
		in2[1] = mirror(in2[0]) // P2 mirrors P1
		step(&s, in2)
		p1 := s.fighters[0].pos
		p2 := s.fighters[1].pos
		if p2.x != fixed_neg(p1.x) || p2.z != p1.z {
			testing.expectf(t, false, "asymmetry at frame %d: %v %v", fr, p1, p2)
			return
		}
		testing.expect_value(t, s.fighters[0].state, s.fighters[1].state)
	}
}

@(test)
test_rng :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	a := rng_next(&s)
	b := rng_next(&s)
	testing.expect(t, a != b)
	s.rng = 0
	testing.expect(t, rng_next(&s) != 0)
}
