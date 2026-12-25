package sim_tests

import "core:log"
import "core:testing"

// ADR 0034 (Phase 6a): the golden of ADR 0031 (0x8e6798163062e162) is kept as the hash of the PRE-0034 LAYOUT (header + the first 192 bytes of each fighter,
// sim.test_legacy_hash). It is unchanged, which proves the trajectory of the golden script is bit-identical to HEAD 5db0304 for all 900 frames: the 48 ring and
// free_mark are the only new bytes, and the hash below moves by the layout alone (Fighter 192 -> 292 B, Game_State 392 -> 592 B).
when PUSHBACK_FEEL {
	LEGACY_HASH_900: u64 : 0x2c69beb97e712ec0 // ADR 0035: moves with the pushback feel (push_left sits in the legacy bytes): see GOLDEN_HASH_900
} else {
	LEGACY_HASH_900: u64 : 0x8e6798163062e162 // ADR 0031 golden: the ablation build reproduces it exactly
}

when PUSHBACK_FEEL {
	// ADR 0035 (pushback feel): first divergence from GOLDEN_HASH_900_NOPB is tick 182 (the first slide step after the first hit at tick 181, P2 hit by
	// the jab, row 1); no stun state exists before it. PROOF: per-tick dump (state, atk, state_frame, pos, push_left, stun_len, has_hit, out_kind of both
	// fighters, 900 ticks) with -define:PUSHBACK_FEEL=true vs false: lines 1..365 of 1800 identical; with the switch false the hash is GOLDEN_HASH_900_NOPB.
	GOLDEN_HASH_900: u64 : 0xbc28ffc32d3cb865
} else {
	GOLDEN_HASH_900: u64 : GOLDEN_HASH_900_NOPB
}
GOLDEN_HASH_900_NOPB: u64 : 0xe0477ccb2020223f // ADR 0034 (Phase 6a): LAYOUT CHANGE ONLY (Fighter 192 -> 292 B: input_hist48 + free_mark appended LAST; Game_State 392 -> 592 B), so the hash moves by size alone. PROOF: sim.test_legacy_hash (header + the first 192 bytes of each fighter = the pre-0034 layout) of this script equals the ADR 0031 golden (LEGACY_HASH_900, asserted in test_determinism_and_golden), i.e. the trajectory of all 900 frames is bit-identical to HEAD 5db0304; this script never releases a full crouch with a button. Previous value 0x8e6798163062e162 (ADR 0031 layout). Older note: ADR 0031 (control feel: buffered movement, held-crouch hurt cylinder, clean reserved-chord cancel). LAYOUT: Fighter 164 -> 192 B (Resume, btn_mark), Game_State 336 -> 392 B, so every hash changes by size alone. PROOF per script (tests/sim zz dump, removed after use): per-frame dump of EVERY Fighter field except the two new ones, old tree = HEAD 53412d1 vs new tree. (1) With -define:CTRL_BUFFER=false CTRL_CROUCH_START=false CTRL_CLEAN_CANCEL=false the new tree is IDENTICAL to the old one for every frame of this script (and of the other two golden scripts). (2) Lockstep: the OLD trajectory (every tick's full Game_State + both pads recorded from the ablated tree) is replayed one step at a time by the NEW code, so every tick starts from an identical state; only 5 of 1800 fighter-ticks differ, all the same rule: a recovery ends (Attack end or Hit_Stun end) with an Up press inside the last 8 frames, old = Neutral / Guard / Crouch_Walk / Walk_B / Walk_F (the press was lost, ticks 332 P1, 340 P2, 428 P2, 817 P2, 863 P1), new = Pre_Jump. In the free-running dumps the first differing index is 332 (P1: Attack 26 ends with Up pressed 2 frames earlier, old Neutral, new Pre_Jump prejump_len 8) and every later difference follows from that jump moving the fighters' paths (568 of 900 frames differ afterwards). Held-crouch start and clean cancel alone: identical for all 900 frames (never triggered by this script). Previous value 0x1ca0f1345e2e5078. Older note: ADR 0022 (attack / movement integration): per-frame dumps (every field, 900 frames, old tree = HEAD b4ba26e vs new) are IDENTICAL until frame index 206 and differ first at index 207: P2's Hit_Stun ends at index 207 with b held and a buffered B1 press (b+1, row 13) inside the 4 f buffer: old tree Guard 0 (locked 8 f, the press expires), new tree Attack row 13 on the exit step (enter_guard gives the buffered press its chance the same step); 693 of 900 frames differ afterwards. Ablation: with the Guard attack rule off the new tree is IDENTICAL to the old one for all 900 frames; the stance-key gating, the Run attack and the Sidewalk attack never trigger in this script. Old 0x1c9172deca0e0060. Before that: ADR 0019 (Phase 1 hand moves): the script presses {Right, B1} (a jab with f held). Per-frame dumps (every Fighter field of both fighters, 900 frames, old tree = HEAD vs new) are IDENTICAL until frame index 181 (sim frame 182): the first B1 press edge is at index 172 (P1 f+1, no f+1 row so the neutral jab starts, same startup 10 in both trees), the jab is active and lands at index 181 and P2 gets stun_len 26 instead of 24 (jab hitstun 24 -> 26, recovery 12 -> 15, active 3 -> 2); 719 of 900 frames differ afterwards. With the hand moves ablated (rows 1 and 2 back to the old data, direction selection off, string links off) the new tree is IDENTICAL to the old one for all 900 frames. Old 0x770c841c5b4b4397. Before that: ADR 0017 (stun exit through recover_free, STUN_RECOVER_FREE flag removed): per-frame dumps (every Fighter field, both fighters, 900 frames) with the old exit (Neutral + ground rules) vs the new one are IDENTICAL for frames 0..204 and differ first at step 205 (frame counter 206): P2 Hit_Stun ends with b held, old Walk_B, new Guard; 695 of 900 frames differ afterwards (the fighters' paths diverge). The old exit reproduces the old golden. Old 0x2fc70488ac676a43. Older history: ADR 0015 (smooth transitions): per-frame dumps (every Fighter field, both fighters, 900 frames) are IDENTICAL to the pre-ADR-0015 tree for every frame with the four SMOOTH_* switches off; Run pass and one-helper recovery never trigger in this script; buffered recovery rows alone first diverge at frame 340 (P2 Guard frame 4 + a buffered u press -> Pre_Jump), held-Up Landing cancel alone at frame 454. Old 0xa63d89b1e7e53c36. ADR 0014 (back-turned, landing, rise window, wall slide, sidewalk ease, crouch-dash chain): per-frame dumps (all Fighter fields, hold_age zeroed in crouch posture / Sidewalk states) are IDENTICAL to the pre-ADR-0014 tree for every frame with all six features ablated; each feature switched on alone: back-turned / wall slide / chain never trigger in this script, landing first diverges at frame 149, rise window at frame 110, sidewalk ease at frame 70. Old 0xe44850d696a04c1d. ADR 0012 crouch walk (old 0xf38263daccc7c433): per-frame hashes identical to the pre-ADR-0012 tree until the first frame a fighter holds d/f (frame 330, P2: Walk_F became Crouch_Walk), and identical for all 900 frames with the crouch_walk / crouch_dash rows switched off. Earlier: ADR 0011 facing change (idle fighters keep their facing): hash differs from 0x3e623f790af7bada ONLY through `face`; positions/states proved equal while both face each other. Earlier: layout change only: Fighter 156 -> 164 B (kd_orient + kd_stay appended, always 0 here). Field-for-field identical to the previous state (proved against the pre-knockdown tree, ADR 0009); old value 0x632e158e47c2f3da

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
	run(&s, {}, {}, UP_DOUBLETAP_WINDOW)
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
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk) // eases out (SIDEWALK_EASE_FRAMES), not an instant stop
	run(&s, {}, {}, SIDEWALK_EASE_FRAMES)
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
	// pending: Down from standing stays standing for VERT_PENDING_DOWN-1 steps, crouch on the 8th
	run(&s, {.Down}, {}, VERT_PENDING_DOWN - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	run(&s, {.Down}, {}, 40)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	// Down + fwd while crouching is the crouch walk (ADR 0012): slow forward shuffle, still crouching
	run(&s, {.Down, .Right}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Walk)
	testing.expect(t, s.fighters[0].pos.x > fixed_neg(START_X), "crouch walk moves forward")
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	// release -> Rising for RISING_FRAMES -> Neutral
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	run(&s, {}, {}, RISING_FRAMES - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	// Rising is a lockout: held forward does not walk until it ends
	init(&s)
	run(&s, {.Down}, {}, 20)
	run(&s, FWD, {}, RISING_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Rising)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	run(&s, FWD, {}, 2)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	// f,f dashes cannot start from crouch (d/f taps are a crouch walk, never a Dash_F)
	init(&s)
	run(&s, {.Down}, {}, 20)
	run(&s, {.Down, .Right}, {}, 1)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Right}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Walk)
}

@(test)
test_crouch_block_and_pending :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// d/b bypasses the pending window: Crouch_Block on frame 1
	run(&s, {.Down, .Left}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	// release back, Down still held -> Crouch (no delay), then back again -> Crouch_Block
	// (waits past the b,b window: a quick b,b from a crouch is the KBD backdash cancel now)
	run(&s, {.Down}, {}, 12)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	run(&s, {.Down, .Left}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
	run(&s, {.Left}, {}, 1) // Down released with back held: Guard at once (ADR 0014), not the Rising window
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	// P2 uses Right as back
	init(&s)
	run(&s, {}, {.Down, .Right}, 1)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Crouch_Block)
	// plain d then d/b added before the pending ends: instant block
	init(&s)
	run(&s, {.Down}, {}, 3)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	run(&s, {.Down, .Left}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
	// a short Down tap (< pending) never crouches
	init(&s)
	run(&s, {.Down}, {}, VERT_PENDING_DOWN - 1)
	run(&s, {}, {}, 20)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// Run a P1 script of (input, frames) pairs (P2 mirrors), recording every state P1 enters.
Seg :: struct {
	inp: Input,
	n:   int,
}

run_segs :: proc(s: ^Game_State, segs: []Seg) -> (seen: bit_set[Fighter_State]) {
	for g in segs {
		for _ in 0 ..< g.n {
			step(s, {g.inp, mirror(g.inp)})
			seen += {s.fighters[0].state}
		}
	}
	return
}

@(test)
test_crouch_release_sidestep :: proc(t: ^testing.T) {
	// crouched, release, press d again `gap` steps after the release step: NEVER a sidestep
	// (user: not Tekken-like). Plain d = normal pending (8 f) then Crouch again; d/b = Crouch_Block.
	for gap in 1 ..= DOUBLE_TAP_WINDOW_VERT + 3 {
		for held in ([2]int{9, 20}) {
			s: Game_State
			init(&s)
			run(&s, {.Down}, {}, held) // crouched
			run(&s, {}, {}, 1) // release step
			run(&s, {}, {}, gap - 1)
			any_side := false
			for _ in 0 ..< 40 {
				step(&s, {{.Down}, {}})
				if s.fighters[0].state == .Sidestep {any_side = true}
			}
			testing.expectf(t, !any_side, "held %d gap %d: sidestepped", held, gap)
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
		}
	}
}

@(test)
test_pending_no_crouch_no_jump :: proc(t: ^testing.T) {
	// d,d from standing: no Crouch, no Pre_Jump, no Jump
	s: Game_State
	init(&s)
	seen := run_segs(&s, {{{.Down}, 1}, {{}, 2}, {{.Down}, 1}, {{}, 40}})
	testing.expect(t, seen == {.Neutral, .Sidestep})
	testing.expect(t, s.fighters[0].pos.z < 0)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	// u,u: never Crouch/Jump (Pre_Jump is the pending window itself), y stays 0
	init(&s)
	seen = run_segs(&s, {{{.Up}, 1}, {{}, 2}, {{.Up}, 1}, {{}, 40}})
	testing.expect(t, seen <= {.Neutral, .Pre_Jump, .Sidestep})
	testing.expect(t, .Sidestep in seen)
	testing.expect(t, s.fighters[0].pos.z > 0)
	// d,d window: gap 10 sidesteps, 11 does not
	for gap in 10 ..= 13 {
		init(&s)
		run(&s, {.Down}, {}, 1)
		run(&s, {}, {}, gap - 1)
		run(&s, {.Down}, {}, 1)
		if gap <= DOUBLE_TAP_WINDOW_VERT {
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
		} else {
			testing.expect(t, s.fighters[0].state != .Sidestep)
		}
	}
}

@(test)
test_diagonal_jump_bypasses_pending :: proc(t: ^testing.T) {
	// u/f: f already held on the Up press frame -> takeoff after PREJUMP_DIAG_FRAMES
	for mirrored in 0 ..< 2 {
		for dirb in ([2]Input{FWD, BACK}) {
			s: Game_State
			init(&s)
			in1 := dirb + {.Up}
			for _ in 0 ..< PREJUMP_DIAG_FRAMES {
				step(&s, mirrored == 0 ? [2]Input{in1, mirror(in1)} : [2]Input{mirror(in1), in1})
			}
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
			testing.expect_value(t, s.fighters[1].state, Fighter_State.Pre_Jump)
			step(&s, mirrored == 0 ? [2]Input{in1, mirror(in1)} : [2]Input{mirror(in1), in1})
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
			testing.expect_value(t, s.fighters[1].state, Fighter_State.Jump)
		}
	}
	// plain u waits PREJUMP_FRAMES
	s: Game_State
	init(&s)
	run(&s, {.Up}, {.Up}, PREJUMP_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
	run(&s, {.Up}, {.Up}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	// f held late (after the Up press) does not bypass
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {.Up, .Right}, {}, PREJUMP_DIAG_FRAMES + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
	run(&s, {.Up, .Right}, {}, PREJUMP_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	// diagonal takeoff direction is the held f
	init(&s)
	x0 := s.fighters[0].pos.x
	run(&s, {.Up, .Right}, {}, PREJUMP_DIAG_FRAMES + 20)
	testing.expect(t, s.fighters[0].pos.x - x0 > FIXED_ONE / 4)
	// diagonal jump has no sidestep cancel: 2nd Up inside the pre-jump just stays
	init(&s)
	run(&s, {.Up, .Right}, {}, 1)
	run(&s, {.Right}, {}, 1)
	run(&s, {.Up, .Right}, {}, 1)
	testing.expect(t, s.fighters[0].state != .Sidestep)
}

@(test)
test_continuous_sideways :: proc(t: ^testing.T) {
	for key in ([2]Button{.Up, .Down}) {
		sgn: Fixed = key == .Up ? 1 : -1
		// tap-tap-tap every 4 frames for 60+ frames: never Neutral/Crouch/Pre_Jump/Jump
		s: Game_State
		init(&s)
		seen: bit_set[Fighter_State]
		segs := make([dynamic]Seg, context.temp_allocator)
		append(&segs, Seg{{key}, 1}, Seg{{}, 2}, Seg{{key}, 1}) // d,d / u,u
		for _ in 0 ..< 16 {
			append(&segs, Seg{{}, 3}, Seg{{key}, 1})
		}
		for g in segs {
			for _ in 0 ..< g.n {
				step(&s, {g.inp, mirror(g.inp)})
				if s.frame > 4 {
					seen += {s.fighters[0].state}
				}
				testing.expect_value(t, s.fighters[1].state, s.fighters[0].state)
			}
		}
		testing.expect(t, seen <= {.Sidestep, .Sidewalk})
		testing.expect(t, .Sidestep in seen)
		testing.expect(t, s.fighters[0].pos.z * sgn > FIXED_ONE) // kept sliding well past one arc
		testing.expect(t, s.fighters[0].pos.z == s.fighters[1].pos.z)
		// a re-trigger restarts the full arc
		init(&s)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, 2)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, 10)
		run(&s, {key}, {}, 1)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
		testing.expect_value(t, s.fighters[0].state_frame, i32(0))
		// press just after the sidestep ended (within the window) chains, no pending/jump/crouch
		init(&s)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, 2)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, SIDESTEP_FRAMES + 3)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
		run(&s, {key}, {}, 1)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
		// ... but after the window it is an ordinary first press again
		init(&s)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, 2)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, SIDESTEP_FRAMES + DOUBLE_TAP_WINDOW_VERT + 3)
		run(&s, {key}, {}, 1)
		testing.expect(t, s.fighters[0].state != .Sidestep)
		// mid-Sidewalk presses never start a pending window
		init(&s)
		run(&s, {key}, {}, 1)
		run(&s, {}, {}, 2)
		run(&s, {key}, {}, 40)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
		// opposite direction held reverses the orbit (existing rule)
		opp: Button = key == .Up ? .Down : .Up
		run(&s, {opp}, {}, 5)
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
		testing.expect_value(t, s.fighters[0].side_dir, i32(-sgn))
	}
}

// Tap vs hold on the 2nd vertical press: held for `held` frames then released.
@(test)
test_tap_vs_hold_sidestep :: proc(t: ^testing.T) {
	for held in 1 ..= TAP_MAX_FRAMES + 2 {
		for key in ([2]Button{.Up, .Down}) {
			s: Game_State
			init(&s)
			run(&s, {key}, {}, 1)
			run(&s, {}, {}, 2)
			run(&s, {key}, {}, held)
			if held <= TAP_MAX_FRAMES {
				run(&s, {}, {}, 1) // released: stays a plain sidestep
			}
			want := held >= TAP_MAX_FRAMES + 1 ? Fighter_State.Sidewalk : Fighter_State.Sidestep
			testing.expectf(t, s.fighters[0].state == want, "held %d: got %v want %v", held, s.fighters[0].state, want)
		}
	}
	// held exactly 7 switches on the 7th step (immediately), and keeps orbiting while held
	s: Game_State
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, {.Up}, {}, TAP_MAX_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	z := s.fighters[0].pos.z
	run(&s, {.Up}, {}, 30)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
	testing.expect(t, s.fighters[0].pos.z > z)
	// tap keeps the full arc (~1.0 m)
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, {.Up}, {}, TAP_MAX_FRAMES)
	run(&s, {}, {}, SIDESTEP_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect(t, abs_diff(s.fighters[0].pos.z, SIDESTEP_DISTANCE) < FIXED_ONE / 8)
}

@(test)
test_dash_vs_run :: proc(t: ^testing.T) {
	// far (4.0 > 2.5): hold -> Run at dash frame 12
	s: Game_State
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, DASH_RUN_CHECK_FRAME)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Run)
	x0 := s.fighters[0].pos.x
	run(&s, FWD, {}, 1)
	testing.expect(t, abs_diff(s.fighters[0].pos.x - x0, RUN_SPEED) <= 2)
	// stays Run until dist <= 1.2, then auto-exits to Walk_F (f held) with grace 6
	for s.fighters[0].state == .Run {
		step(&s, {FWD, {}})
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	testing.expect_value(t, s.fighters[0].wr_grace_frames, i32(WR_GRACE_FRAMES))
	testing.expect(t, dist(&s) <= RUN_STOP_DIST)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].wr_grace_frames, i32(WR_GRACE_FRAMES - 1))
	run(&s, FWD, {}, 10)
	testing.expect_value(t, s.fighters[0].wr_grace_frames, i32(0))
	// auto-exit with f released at the exit frame -> Neutral
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, DASH_RUN_CHECK_FRAME + 1)
	for s.fighters[0].state == .Run && dist(&s) > RUN_STOP_DIST + RUN_SPEED {
		step(&s, {FWD, {}})
	}
	for s.fighters[0].state == .Run {
		step(&s, {}, )
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)

	// close (dist 2.4 at the press, < 2.5 at frame 12): hold -> Walk_F, no Run
	init(&s)
	s.fighters[0].pos.x = fixed_neg(FIXED_ONE * 12 / 10)
	s.fighters[1].pos.x = FIXED_ONE * 12 / 10
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, DASH_RUN_CHECK_FRAME + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)

	// boundary: pre-step dist exactly 2.5 is NOT > 2.5 -> Walk_F; just above -> Run
	for off in 0 ..< 2 {
		init(&s)
		run(&s, FWD, {}, 1)
		run(&s, {}, {}, 2)
		run(&s, FWD, {}, DASH_RUN_CHECK_FRAME)
		s.fighters[1].pos.x = s.fighters[0].pos.x + RUN_MIN_DIST + Fixed(off)
		run(&s, FWD, {}, 1)
		want := off == 0 ? Fighter_State.Walk_F : Fighter_State.Run
		testing.expect_value(t, s.fighters[0].state, want)
	}

	// tap (release within 6f): dash lasts DASH_FRAMES then Neutral
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, TAP_MAX_FRAMES)
	run(&s, {}, {}, DASH_FRAMES - TAP_MAX_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	// tap but f re-held at the end -> Walk_F, never Run
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 3)
	run(&s, FWD, {}, DASH_FRAMES - 4)
	run(&s, FWD, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	// released after hold age 7 but before frame 12 -> no Run
	init(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, FWD, {}, 8)
	run(&s, {}, {}, DASH_FRAMES)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// P1 touching a standing P2 at exactly the pushbox distance.
push_setup :: proc(s: ^Game_State) {
	init(s)
	s.fighters[0].pos.x = fixed_neg(PUSHBOX_MIN_DIST / 2)
	s.fighters[1].pos.x = PUSHBOX_MIN_DIST / 2
	update_facing(s)
}

@(test)
test_body_push_bias :: proc(t: ^testing.T) {
	// walker (P1) shoves a Neutral P2: overlap == one walk step; 85% goes to P2, 15% back to P1
	s: Game_State
	push_setup(&s)
	x0, x1 := s.fighters[0].pos.x, s.fighters[1].pos.x
	step(&s, {FWD, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Neutral) // shoved state unchanged
	moved1 := s.fighters[1].pos.x - x1
	net0 := s.fighters[0].pos.x - x0
	testing.expect(t, abs_diff(moved1, WALK_F_SPEED * 85 / 100) <= 2)
	testing.expect(t, abs_diff(net0, WALK_F_SPEED - WALK_F_SPEED * 15 / 100) <= 2)
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 1)

	// mirror: P2 is the walker and P1 the defender
	m: Game_State
	push_setup(&m)
	step(&m, {{}, {.Left}})
	testing.expect_value(t, m.fighters[0].pos.x, fixed_neg(s.fighters[1].pos.x))
	testing.expect_value(t, m.fighters[1].pos.x, fixed_neg(s.fighters[0].pos.x))

	// both walking into each other: 50/50, symmetric
	push_setup(&s)
	step(&s, {FWD, {.Left}})
	testing.expect_value(t, s.fighters[1].pos.x, fixed_neg(s.fighters[0].pos.x))
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 1)

	// wall: defender pinned at the arena edge, all overlap goes back onto the walker
	init(&s)
	s.fighters[1].pos.x = ARENA_RADIUS
	s.fighters[0].pos.x = ARENA_RADIUS - PUSHBOX_MIN_DIST
	update_facing(&s)
	for _ in 0 ..< 60 {
		step(&s, {FWD, {}})
		testing.expect(t, vec2_length(s.fighters[1].pos) <= ARENA_RADIUS + 2)
		testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 2)
	}
	testing.expect(t, abs_diff(s.fighters[0].pos.x, ARENA_RADIUS - PUSHBOX_MIN_DIST) <= 8)
}

@(test)
test_body_push_no_leftover_overlap :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	for _ in 0 ..< 600 {
		step(&s, {FWD, {.Left}}) // both walk in
		testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 2)
	}
	init(&s)
	for _ in 0 ..< 600 {
		step(&s, {FWD, {}}) // walker shoves a standing opponent into the wall
		testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 2)
		for f in s.fighters {
			testing.expect(t, vec2_length(f.pos) <= ARENA_RADIUS + FIXED_ONE / 256)
		}
	}
	init(&s)
	for _ in 0 ..< 600 {
		step(&s, {{}, {.Left}}) // P2 is the walker
		testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - 2)
	}
}

@(test)
test_run_ineligible_in_contact :: proc(t: ^testing.T) {
	// forced Run while touching: exits at once (<= RUN_STOP_DIST), grace set, becomes Walk_F
	s: Game_State
	push_setup(&s)
	s.fighters[0].state = .Run
	step(&s, {FWD, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)
	testing.expect_value(t, s.fighters[0].wr_grace_frames, i32(WR_GRACE_FRAMES))
	// dash-hold in contact range never becomes Run
	push_setup(&s)
	run(&s, FWD, {}, 1)
	run(&s, {}, {}, 2)
	for _ in 0 ..< 30 {
		step(&s, {FWD, {}})
		testing.expect(t, s.fighters[0].state != .Run)
	}
}

@(test)
test_air_facing_lock :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	run(&s, {.Up}, {}, PREJUMP_FRAMES + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	face0 := s.fighters[0].face
	// opponent ends up on the other side mid-air (as if it crossed): face stays locked
	s.fighters[1].pos = {fixed_neg(START_X) - FIXED_ONE * 2, FIXED_ONE}
	run(&s, {}, {}, 5)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
	testing.expect_value(t, s.fighters[0].face, face0)
	// the grounded idle opponent does NOT re-aim (ADR 0011): it keeps its start facing
	testing.expect_value(t, s.fighters[1].face, Vec2{fixed_neg(FIXED_ONE), 0})
	// after landing the facing is still the takeoff one (no auto-tracking). The opponent is now behind P1 (ADR 0014):
	// the fighter is back-turned, b turns it (Bt_Turn rotates the face to the opponent, ADR 0014; before the
	// back-turned rules a walk forward realigned it).
	for s.fighters[0].state == .Jump {
		step(&s, {{}, {}})
	}
	testing.expect_value(t, s.fighters[0].face, face0)
	run(&s, {}, {}, LANDING_FRAMES + 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Bt_Neutral)
	testing.expect_value(t, s.fighters[0].face, face0)
	run(&s, {.Left}, {}, BT_TURN_FRAMES + 1)
	dd := vec2_normalize(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	testing.expect_value(t, s.fighters[0].face, dd)
}

// Mirror a P1 segment script on both sides; positions/state must mirror exactly.
check_mirror :: proc(t: ^testing.T, name: string, segs: []Seg) {
	s: Game_State
	init(&s)
	for g in segs {
		for _ in 0 ..< g.n {
			step(&s, {g.inp, mirror(g.inp)})
			p1, p2 := s.fighters[0], s.fighters[1]
			if p2.pos.x != fixed_neg(p1.pos.x) || p2.pos.z != p1.pos.z || p1.y != p2.y || p1.state != p2.state {
				testing.expectf(t, false, "%s: asymmetry at frame %d", name, s.frame)
				return
			}
		}
	}
}

@(test)
test_v2_mirror_symmetry :: proc(t: ^testing.T) {
	check_mirror(t, "run", {{FWD, 1}, {{}, 2}, {FWD, 80}, {{}, 5}})
	check_mirror(t, "dash tap", {{FWD, 1}, {{}, 2}, {FWD, 3}, {{}, 30}})
	check_mirror(t, "sidewalk", {{{.Up}, 1}, {{}, 2}, {{.Up}, 50}, {{.Down}, 30}})
	check_mirror(t, "sidestep tap", {{{.Down}, 1}, {{}, 2}, {{.Down}, 4}, {{}, 30}})
	check_mirror(t, "crouch rise", {{{.Down, .Left}, 12}, {{.Down}, 5}, {{}, 12}, {{.Down}, 1}, {{}, 30}})
	check_mirror(t, "jump", {{{.Up, .Right}, 40}, {{}, 10}, {{.Up, .Left}, 40}, {{}, 10}, {{.Up}, 40}})
	check_mirror(t, "walk push", {{FWD, 200}, {BACK, 50}})
	check_mirror(t, "sideways chain", {{{.Up}, 1}, {{}, 2}, {{.Up}, 1}, {{}, 30}, {{.Down}, 1}, {{}, 8}, {{.Up, .Right}, 20}, {{}, 40}})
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
	testing.expect(t, apex > FIXED_ONE / 4 && apex < FIXED_ONE * 3 / 4) // low short hop
	testing.expect(t, air >= 25 && air <= 27) // ~26f airtime
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Landing) // touchdown starts the landing recovery (ADR 0014)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0}) // straight up: no drift
	s3 := s
	run(&s3, {}, {}, LANDING_FRAMES + 1)
	testing.expect_value(t, s3.fighters[0].state, Fighter_State.Neutral)

	// deterministic repeat
	s2: Game_State
	init(&s2)
	run(&s2, {.Up}, {}, 1)
	run(&s2, {}, {}, PREJUMP_FRAMES + air)
	testing.expect(t, s == s2)

	// holding Up keeps hopping now (see test_hold_up_rejump)
	init(&s)
	run(&s, {.Up}, {}, 200)
	testing.expect(t, s.fighters[0].state == .Jump || s.fighters[0].state == .Pre_Jump || s.fighters[0].state == .Landing)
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

	// one frame later: the hop already left the ground; late cancel snaps it back to a Sidestep
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, PREJUMP_FRAMES)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))

	// double-tap Down: first press stays standing, second cancels to -z sidestep
	init(&s)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	run(&s, {}, {}, 1)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].side_dir, i32(-1))

	// Up window boundary: 2nd press at gap 12 sidesteps (late cancel), gap 13 does not
	for gap in UP_DOUBLETAP_WINDOW - 1 ..= UP_DOUBLETAP_WINDOW + 2 {
		init(&s)
		run(&s, {.Up}, {}, 1)
		run(&s, {}, {}, gap - 1)
		run(&s, {.Up}, {}, 1)
		if gap <= UP_DOUBLETAP_WINDOW {
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
		} else {
			testing.expect_value(t, s.fighters[0].state, Fighter_State.Jump)
		}
	}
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
	// holding forward through the dash: no re-dash, Run at frame 12
	run(&s, FWD, {}, DASH_RUN_CHECK_FRAME - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
	run(&s, FWD, {}, 2)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Run)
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
	testing.expect(t, seen_a >= {.Sidestep, .Sidewalk, .Dash_F, .Backdash, .Crouch, .Pre_Jump, .Jump, .Landing})
	testing.expect_value(t, seen_a, seen_b)
	testing.expectf(t, state_hash(&a) == GOLDEN_HASH_900, "golden hash changed: 0x%x", state_hash(&a))
	testing.expectf(t, legacy_hash(&a) == LEGACY_HASH_900, "ADR 0034: the pre-0034 layout of the golden script changed: 0x%x", legacy_hash(&a))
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

// Realistic keyboard double-taps: press 3f, release, 2nd press held 2f or 12f.
// Documents where u,u / d,d stop working (pure window timing, no FSM routing bug).
@(test)
test_realistic_double_tap_table :: proc(t: ^testing.T) {
	for key in ([2]Button{.Up, .Down}) {
		for hold2 in ([2]int{2, 12}) {
			for gap in 4 ..= 14 {
				s: Game_State
				init(&s)
				p := min(3, gap - 1)
				seen: bit_set[Fighter_State]
				for seg in ([?]Seg{{{key}, p}, {{}, gap - p}, {{key}, hold2}}) {
					for _ in 0 ..< seg.n {
						step(&s, {seg.inp, mirror(seg.inp)})
						seen += {s.fighters[0].state}
						testing.expect_value(t, s.fighters[1].state, s.fighters[0].state)
					}
				}
				at := s.fighters[0].state
				limit := key == .Up ? UP_DOUBLETAP_WINDOW : DOUBLE_TAP_WINDOW_VERT
				if gap <= limit {
					want := hold2 >= 7 ? Fighter_State.Sidewalk : Fighter_State.Sidestep
					testing.expectf(t, at == want, "%v gap %d hold %d: %v", key, gap, hold2, at)
					testing.expect(t, (key == .Up || .Jump not_in seen) && .Crouch not_in seen)
				} else if key == .Up {
					testing.expectf(t, at == .Jump, "Up gap %d: %v", gap, at)
				} else {
					want := hold2 >= 7 ? Fighter_State.Crouch : Fighter_State.Neutral
					testing.expectf(t, at == want && .Sidestep not_in seen, "Down gap %d hold %d: %v", gap, hold2, at)
				}
			}
		}
	}
}

@(test)
test_late_second_down_after_crouch_started :: proc(t: ^testing.T) {
	// first Down held 9f (Crouch already started at 8) is not a tap: released, 2nd press 12f after
	// the first press is NOT a sidestep (held first press / crouch release is not a d,d)
	s: Game_State
	init(&s)
	run(&s, {.Down}, {}, 9)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch)
	run(&s, {}, {}, 2)
	run(&s, {.Down}, {}, 1)
	testing.expect(t, s.fighters[0].state != .Sidestep)
	// a first press held exactly TAP_MAX_FRAMES then released still pairs (gap 8)
	init(&s)
	run(&s, {.Down}, {}, TAP_MAX_FRAMES)
	run(&s, {}, {}, 2)
	run(&s, {.Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	// held TAP_MAX_FRAMES + 1 does not
	init(&s)
	run(&s, {.Down}, {}, TAP_MAX_FRAMES + 1)
	run(&s, {}, {}, 2)
	run(&s, {.Down}, {}, 1)
	testing.expect(t, s.fighters[0].state != .Sidestep)
}

// Press gap (steps after the step that LEFT Sidestep/Sidewalk) vs SIDEWAYS_CHAIN_FRAMES.
@(test)
test_sideways_chain_table :: proc(t: ^testing.T) {
	for from_walk in ([2]bool{false, true}) {
		for key in ([2]Button{.Up, .Down}) {
			for press in ([2]Button{.Up, .Down}) {
				for gap in 1 ..= 30 {
					s: Game_State
					init(&s)
					run(&s, {key}, {}, 1)
					run(&s, {}, {}, 2)
					if from_walk {
						run(&s, {key}, {}, 30) // Sidewalk
						testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
						for s.fighters[0].state == .Sidewalk { // release starts the ease-out; the step that ENDS it is the leaving step
			step(&s, {{}, {}})
		}
					} else {
						run(&s, {key}, {}, 1)
						for s.fighters[0].state == .Sidestep {
							step(&s, {{}, {}})
						}
					}
					testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
					seen: bit_set[Fighter_State]
					for _ in 0 ..< gap - 1 {
						step(&s, {{}, {}})
						seen += {s.fighters[0].state}
					}
					step(&s, {{press}, {press}})
					seen += {s.fighters[0].state}
					want_dir := press == .Up ? i32(1) : i32(-1)
					if gap <= SIDEWAYS_CHAIN_FRAMES {
						testing.expectf(t, s.fighters[0].state == .Sidestep && s.fighters[0].side_dir == want_dir, "walk %v %v->%v gap %d: %v", from_walk, key, press, gap, s.fighters[0].state)
						testing.expect(t, .Jump not_in seen && .Crouch not_in seen && .Pre_Jump not_in seen)
					} else if press == .Up {
						testing.expectf(t, s.fighters[0].state == .Pre_Jump, "gap %d: %v", gap, s.fighters[0].state)
					} else {
						testing.expectf(t, s.fighters[0].state == .Neutral, "gap %d: %v", gap, s.fighters[0].state)
					}
				}
			}
		}
	}
	// diagonal jump still wins when f is held with Up inside the grace
	s: Game_State
	init(&s)
	run(&s, {.Up}, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, {.Up}, {}, 1)
	for s.fighters[0].state == .Sidestep {
		step(&s, {{}, {}})
	}
	run(&s, {.Right}, {}, 1)
	run(&s, {.Up, .Right}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
	testing.expect_value(t, s.fighters[0].prejump_len, i32(PREJUMP_DIAG_FRAMES))
}

// ===================== Phase 2: input ring buffer, cancel table, re-jump =====================

@(test)
test_input_ring_buffer :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// 40 frames wraps the 16-slot ring twice: slot contents must match the last 16 inputs.
	for k in 0 ..< 40 {
		inp := k % 3 == 0 ? Input{.Right} : Input{}
		step(&s, {inp, mirror(inp)})
	}
	f0, f1 := &s.fighters[0], &s.fighters[1]
	testing.expect_value(t, f0.hist_n, i32(40))
	for ago in 0 ..< HIST_LEN {
		k := 39 - ago
		want := k % 3 == 0 ? Input{.Right} : Input{}
		testing.expect_value(t, hist_input(f0, ago), want)
		testing.expect_value(t, hist_input(f1, ago), mirror(want))
	}
	testing.expect_value(t, hist_input(f0, 16), Input{}) // beyond the 16-frame limit

	// pressed_within boundaries, P1 and mirrored P2 (idx maps forward to Left for P2)
	for ago in 0 ..< 8 {
		init(&s)
		run(&s, {}, {}, 20)
		run(&s, FWD, mirror(FWD), 1)
		run(&s, {}, {}, ago)
		testing.expect(t, pressed_within(&s.fighters[0], 0, .Fwd, ago + 1))
		testing.expect(t, pressed_within(&s.fighters[1], 1, .Fwd, ago + 1))
		testing.expect(t, !pressed_within(&s.fighters[0], 0, .Back, 16))
		if ago > 0 {
			testing.expect(t, !pressed_within(&s.fighters[0], 0, .Fwd, ago))
			testing.expect(t, !pressed_within(&s.fighters[1], 1, .Fwd, ago))
		}
	}
	// the 16-frame limit: a press `ago` frames back is visible up to ago 14 (ago 15 has no predecessor)
	for ago in 12 ..= 18 {
		init(&s)
		run(&s, {}, {}, 20)
		run(&s, FWD, {}, 1)
		run(&s, {}, {}, ago)
		testing.expectf(t, pressed_within(&s.fighters[0], 0, .Fwd, 16) == (ago <= 14), "ago %d", ago)
	}
	// released_within / held_for
	init(&s)
	run(&s, {}, {}, 20)
	run(&s, FWD, {}, 5)
	testing.expect(t, held_for(&s.fighters[0], 0, .Fwd, 5))
	testing.expect(t, !held_for(&s.fighters[0], 0, .Fwd, 6))
	run(&s, {}, {}, 2)
	testing.expect(t, released_within(&s.fighters[0], 0, .Fwd, 2))
	testing.expect(t, !released_within(&s.fighters[0], 0, .Fwd, 1))
	testing.expect(t, !held_for(&s.fighters[0], 0, .Fwd, 1))
	init(&s)
	run(&s, FWD, {}, 20)
	testing.expect(t, held_for(&s.fighters[0], 0, .Fwd, 16))
	testing.expect(t, !held_for(&s.fighters[0], 0, .Fwd, 17)) // deeper than the buffer
	// double_tap: press-to-press gap <= window, evaluated on the 2nd press
	for gap in 1 ..= 12 {
		init(&s)
		run(&s, {}, {}, 20)
		run(&s, FWD, mirror(FWD), 1)
		run(&s, {}, {}, gap - 1)
		run(&s, FWD, mirror(FWD), 1)
		testing.expectf(t, double_tap(&s.fighters[0], 0, .Fwd, 10) == (gap >= 2 && gap <= 10), "gap %d", gap)
		testing.expectf(t, double_tap(&s.fighters[1], 1, .Fwd, 10) == (gap >= 2 && gap <= 10), "p2 gap %d", gap)
	}
	// SOCD: Left+Right is not a press of either; button edges
	init(&s)
	run(&s, {.Left, .Right}, {}, 1)
	testing.expect(t, !pressed_within(&s.fighters[0], 0, .Fwd, 4) && !pressed_within(&s.fighters[0], 0, .Back, 4))
	run(&s, {.B1}, {}, 1)
	testing.expect(t, button_pressed_within(&s.fighters[0], .B1, 1))
	testing.expect(t, !button_pressed_within(&s.fighters[0], .B2, 4))
	// junk bits never reach the buffer
	init(&s)
	raw := transmute(Input)(u16(0xAB00) | transmute(u16)Input{.Right, .B2})
	step(&s, {raw, raw})
	testing.expect_value(t, hist_input(&s.fighters[0], 0), Input{.Right, .B2})
	for w in s.fighters[0].input_hist {
		testing.expect(t, w & 0xFF00 == 0)
	}
}

// ---- cancel table harness: inject the source state, drive a scripted press, trace both fighters ----
CANCEL_E :: 12 // step at which an injected row first becomes eligible (first step = 1)
TRACE_N :: 24

Row_Trace :: struct {
	st:  [2][TRACE_N + 1]Fighter_State,
	lc:  [2][TRACE_N + 1]i32,
	end: Game_State,
}

row_press :: proc(c: Cancel_Input) -> (inp: Input, double: bool) {
	switch c {
	case .Tap_F:
		return {.Right}, true
	case .Tap_B:
		return {.Left}, true
	case .Tap_U:
		return {.Up}, true
	case .Tap_D:
		return {.Down}, true
	case .Back_Press:
		return {.Left}, false
	case .Down_Back:
		return {.Down, .Left}, false
	case .Press_U:
		return {.Up}, false
	case .Press_D:
		return {.Down}, false
	case .Press_U_F:
		return {.Up, .Right}, false
	case .Press_D_F:
		return {.Down, .Right}, false
	case .Back_Raw:
		return {.Left}, false
	case .Back_Hold:
		return {.Left}, false // (row_trace holds it from the press on)
	case .Crouch_Motion:
		return {.Down, .Right}, false // the last frame of f, n, d, d/f (the harness adds the earlier frames)
	}
	return {}, false
}

// last_press = step of the (second) press; the state is injected so its frame equals row.from_frame at step CANCEL_E.
row_trace :: proc(row: Cancel_Row, last_press: int, state: Fighter_State) -> (tr: Row_Trace) {
	s: Game_State
	init(&s)
	for &f in s.fighters {
		f.state = state
		f.state_frame = row.from_frame - CANCEL_E
	}
	pinp, dbl := row_press(row.input)
	for k in 1 ..= TRACE_N {
		inp: Input
		if row.input == .Crouch_Motion {
			switch k - last_press {
			case 0:
				inp = pinp
			case -1:
				inp = {.Down}
			case -3:
				inp = {.Right}
			}
		} else if k == last_press || (dbl && k == last_press - 2) {
			inp = pinp
		}
		step(&s, {inp, mirror(inp)})
		for i in 0 ..< 2 {
			tr.st[i][k] = s.fighters[i].state
			tr.lc[i][k] = s.fighters[i].last_cancel
		}
	}
	tr.end = s
	return
}

row_untestable :: proc(row: Cancel_Row) -> bool {
	// these run the ground logic every frame (it changes state on its own): dedicated tests instead.
	// Back_Hold needs b held two frames (latency 1 by design, test_rise_happy_cancels_out_of_rising).
	// The buffered recovery rows of ADR 0015 (name suffix "(buf)") sit at the END of timed states that also run their own
	// update / re-jump / chain rules; the `trans` category (sim_suite_trans_test.odin) walks them state by state.
	return row.from == .Run || row.from == .Crouch || row.from == .Crouch_Block || row.input == .Back_Hold
}

@(test)
test_cancel_rows_boundary_and_mirror :: proc(t: ^testing.T) {
	rows := CANCEL_TABLE
	tested := 0
	for row, i in rows {
		if row_untestable(row) {continue}
		tested += 1
		for variant in 0 ..< 2 {
			late := variant // 0: press on the eligible step; 1: one step before (buffered)
			tr := row_trace(row, CANCEL_E - late, row.from)
			for k in 1 ..< CANCEL_E {
				// frame == from_frame-1 at step E-1: rejected, still in the source state
				testing.expectf(t, tr.st[0][k] == row.from && tr.lc[0][k] == 0, "%s v%d step %d fired early", row.name, variant, k)
			}
			testing.expectf(t, tr.st[0][CANCEL_E] == row.to && tr.lc[0][CANCEL_E] == i32(i + 1), "%s v%d: no cancel at from_frame (state %v lc %d)", row.name, variant, tr.st[0][CANCEL_E], tr.lc[0][CANCEL_E])
			// P2 (mirrored) behaves identically, step by step
			for k in 1 ..= TRACE_N {
				testing.expectf(t, tr.st[1][k] == tr.st[0][k] && tr.lc[1][k] == tr.lc[0][k], "%s mirror step %d", row.name, k)
			}
		}
		// never fires from any other state
		for st in Fighter_State {
			if st == row.from {continue}
			tr := row_trace(row, CANCEL_E, st)
			for k in 1 ..= TRACE_N {
				testing.expectf(t, tr.lc[0][k] != i32(i + 1), "%s fired from wrong state %v", row.name, st)
			}
		}
	}
	testing.expect(t, tested >= 14)
}

@(test)
test_cancel_buffer_window :: proc(t: ^testing.T) {
	rows := CANCEL_TABLE
	for row, i in rows {
		if row_untestable(row) {continue}
		for n in 0 ..= CANCEL_BUFFER_FRAMES + 1 {
			tr := row_trace(row, CANCEL_E - n, row.from)
			if n <= CANCEL_BUFFER_FRAMES {
				// fires exactly on the first eligible step, never before
				testing.expectf(t, tr.st[0][CANCEL_E] == row.to && tr.lc[0][CANCEL_E] == i32(i + 1), "%s: input %d frames early did not fire", row.name, n)
				testing.expectf(t, tr.st[0][CANCEL_E - 1] == row.from, "%s: fired before from_frame (n=%d)", row.name, n)
			} else {
				// pressed (and released) one frame beyond the buffer: lost
				for k in 1 ..= CANCEL_E + 4 {
					testing.expectf(t, tr.lc[0][k] == 0, "%s: stale input fired (step %d)", row.name, k)
				}
			}
		}
	}
}

@(test)
test_cancel_consumes_input :: proc(t: ^testing.T) {
	// d/b pressed early fires Backdash > Crouch_Block once; the buffered edge is consumed
	rows := CANCEL_TABLE
	row: Cancel_Row
	idx := 0
	for r, i in rows {
		if r.name == "BD>CrouchBlock (KBD)" {
			row = r
			idx = i
		}
	}
	tr := row_trace(row, CANCEL_E - 3, .Backdash)
	f := &tr.end.fighters[0]
	testing.expect_value(t, tr.st[0][CANCEL_E], Fighter_State.Crouch_Block)
	testing.expect_value(t, f.last_cancel, i32(idx + 1))
	// the press was consumed at the cancel: nothing buffered is live any more
	testing.expect(t, !buffered_press(f, 0, .Down))
	testing.expect(t, !buffered_press(f, 0, .Back))
	testing.expect(t, f.cancel_mark > 0 && f.cancel_mark <= f.hist_n)
	// consumed d,d: a buffered double-tap cannot fire a second row
	s: Game_State
	init(&s)
	s.fighters[0].state = .Backdash
	s.fighters[0].state_frame = 8 - CANCEL_E
	for k in 1 ..= 16 {
		inp: Input = (k == 4 || k == 6) ? {.Up} : {}
		step(&s, {inp, {}})
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep) // fired once, then Sidestep runs on
	testing.expect_value(t, s.fighters[0].last_cancel, i32(1))
}

@(test)
test_cancel_run_rows :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].state = .Run
	s.fighters[0].state_frame = 5
	run(&s, FWD, {}, 3)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Run)
	// (u,u from Run is not reachable: the first Up with f held is already a diagonal jump)
	run(&s, {.Down, .Right}, {}, 1)
	run(&s, {.Right}, {}, 1)
	run(&s, {.Down, .Right}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidestep)
	testing.expect_value(t, s.fighters[0].last_cancel, i32(13)) // Run>Sidestep D
	// stop-guard: f released and b pressed on the same frame
	init(&s)
	s.fighters[0].state = .Run
	s.fighters[0].state_frame = 5
	run(&s, FWD, {}, 3)
	run(&s, BACK, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	run(&s, {}, {}, GUARD_FRAMES - 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Guard)
	run(&s, {}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// ---- KBD ----
KBD_MAX :: 220
Script :: struct {
	inp: [KBD_MAX]Input,
	n:   int,
}

script_push :: proc(k: ^Script, i: Input, n := 1) {
	for _ in 0 ..< n {
		k.inp[k.n] = i
		k.n += 1
	}
}

// b,b (entry step is the last push), then `cycles` x [d/b -> b,b]. `early` = frames before
// Backdash frame 8 at which d/b is pressed in the first cycle (sloppy timing).
kbd_script :: proc(cycles, early: int) -> (k: Script) {
	DB :: Input{.Down, .Left}
	script_push(&k, BACK)
	script_push(&k, {})
	script_push(&k, BACK) // Backdash frame 0
	for c in 0 ..< cycles {
		if c == 0 {
			script_push(&k, BACK, 7 - early) // frames 1 .. 7-early
			script_push(&k, DB, early + 3) // frames 8-early .. 10
		} else {
			script_push(&k, DB, 10)
		}
		script_push(&k, Input{.Down}) // release b: Crouch
		script_push(&k, DB) // press 1
		script_push(&k, Input{.Down})
		script_push(&k, DB) // press 2 -> Backdash
	}
	script_push(&k, DB, 12) // last backdash reaches Crouch_Block
	return
}

kbd_run :: proc(t: ^testing.T, k: ^Script) -> (s: Game_State, backdashes: int, order: [64]Fighter_State, nord: int) {
	init(&s)
	prev := Fighter_State.Neutral
	started := false
	for i in 0 ..< k.n {
		step(&s, {k.inp[i], {}})
		st := s.fighters[0].state
		if st != prev {
			if st == .Backdash {
				backdashes += 1
				started = true
			}
			if started && nord < 64 {
				order[nord] = st
				nord += 1
			}
			prev = st
		}
	}
	return
}

@(test)
test_kbd_loop :: proc(t: ^testing.T) {
	for early in ([?]int{0, 2, 5}) {
		k := kbd_script(3, early)
		s, bds, order, nord := kbd_run(t, &k)
		testing.expectf(t, bds == 4, "early %d: expected 4 backdashes (b,b + 3 KBD cycles), got %d", early, bds)
		// after the first Backdash only these states may occur; every Backdash is followed by Crouch_Block
		for i in 0 ..< nord {
			st := order[i]
			testing.expectf(t, st == .Backdash || st == .Crouch_Block || st == .Crouch, "early %d: unexpected %v", early, st)
			if st == .Backdash && i + 1 < nord {
				testing.expect_value(t, order[i + 1], Fighter_State.Crouch_Block)
			}
		}
		testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
		// the Backdash->Crouch_Block hand-offs were cancels (KBD row), not timeouts
		testing.expect(t, s.fighters[0].last_cancel != 0)
	}
	// determinism
	k := kbd_script(3, 3)
	a, _, _, _ := kbd_run(t, &k)
	b, _, _, _ := kbd_run(t, &k)
	testing.expect(t, a == b)
	testing.expect_value(t, state_hash(&a), state_hash(&b))
}

@(test)
test_kbd_vs_raw_backdash :: proc(t: ^testing.T) {
	k := kbd_script(3, 0)
	s, _, _, _ := kbd_run(t, &k)
	kbd_x := fixed_to_int(fixed_mul(fixed_neg(s.fighters[0].pos.x) - START_X, 1000 * FIXED_ONE)) // millimetres retreated by P1
	// raw: four b,b backdashes back to back over the same number of frames
	r: Game_State
	init(&r)
	for i in 0 ..< k.n {
		j := i % 20
		inp: Input = (j == 0 || j == 2) ? BACK : Input{}
		step(&r, {inp, {}})
	}
	raw_x := fixed_to_int(fixed_mul(fixed_neg(r.fighters[0].pos.x) - START_X, 1000 * FIXED_ONE))
	log.info("KBD-vs-raw frames:", k.n, "KBD x3 retreat mm:", kbd_x, "raw b,b blocks:", (k.n + 19) / 20, "raw retreat mm:", raw_x)
	testing.expect(t, kbd_x > 0 && raw_x > 0)
}

@(test)
test_kbd_mirror_and_snapshot :: proc(t: ^testing.T) {
	k := kbd_script(3, 4)
	segs: [KBD_MAX]Seg
	for i in 0 ..< k.n {
		segs[i] = {k.inp[i], 1}
	}
	check_mirror(t, "kbd", segs[:k.n])
	// snapshot mid-loop (buffer + marks are part of the state) and replay both ways
	s: Game_State
	init(&s)
	half := k.n / 2
	for i in 0 ..< half {
		step(&s, {k.inp[i], mirror(k.inp[i])})
	}
	snap := s
	testing.expect(t, s.fighters[0].hist_n > 0)
	for i in half ..< k.n {
		step(&s, {k.inp[i], mirror(k.inp[i])})
		step(&snap, {k.inp[i], mirror(k.inp[i])})
	}
	testing.expect(t, s == snap)
	testing.expect_value(t, state_hash(&s), state_hash(&snap))
}

// ---- held Up re-jump ----
@(test)
test_hold_up_rejump :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	jumps := 0
	prev := Fighter_State.Neutral
	gap := 0
	first_gap := -1
	air_len := 0
	cycle_starts: [8]int
	for k in 0 ..< 200 {
		step(&s, {{.Up}, mirror({.Up})})
		f := s.fighters[0]
		testing.expect(t, f.y >= 0)
		testing.expect(t, s.fighters[1].y == f.y && s.fighters[1].state == f.state) // mirror
		if f.state == .Jump && prev != .Jump {
			if jumps < 8 {cycle_starts[jumps] = k}
			jumps += 1
			if jumps >= 3 {
				testing.expect_value(t, gap, RE_JUMP_FRAMES + LANDING_REJUMP_FROM) // grounded steps between hops (Landing until the held Up cancels it, then Pre_Jump)
			}
		}
		if f.state == .Jump {
			gap = 0
		} else {
			gap += 1
		}
		prev = f.state
		if prev != .Jump && prev != .Pre_Jump && prev != .Landing {
			first_gap = k
		}
	}
	testing.expect(t, jumps >= 5)
	testing.expect_value(t, first_gap, -1) // never fell to Neutral / sidestepped
	cycle := cycle_starts[3] - cycle_starts[2]
	log.info("re-jump cycle frames:", cycle, "first jump at frame:", cycle_starts[0])
	_ = air_len

	// release stops the loop after landing
	init(&s)
	run(&s, {.Up}, {}, 100)
	run(&s, {}, {}, 80)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	testing.expect_value(t, s.fighters[0].y, Fixed(0))

	// hold Up then add Right: forward hops, and Up alone stays in place
	init(&s)
	run(&s, {.Up}, {}, 100)
	x0 := s.fighters[0].pos.x
	run(&s, {.Up, .Right}, {}, 100)
	testing.expect(t, s.fighters[0].pos.x > x0 + FIXED_ONE / 2)
	init(&s)
	run(&s, {.Up}, {}, 200)
	testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(START_X))

	// mirror + determinism
	check_mirror(t, "hold up fwd", {{{.Up}, 60}, {{.Up, .Right}, 80}, {{}, 60}})
	a, b: Game_State
	init(&a)
	init(&b)
	run(&a, {.Up, .Right}, {.Up}, 150)
	run(&b, {.Up, .Right}, {.Up}, 150)
	testing.expect(t, a == b)
}

// ---- a double-tap needs the SAME direction twice with no other direction press edge in between ----
seen_p1 :: proc(segs: []Seg) -> (a, b: bit_set[Fighter_State]) {
	s: Game_State
	init(&s)
	for g in segs {
		for _ in 0 ..< g.n {
			step(&s, {g.inp, mirror(g.inp)})
			a += {s.fighters[0].state}
			b += {s.fighters[1].state}
		}
	}
	return
}

@(test)
test_double_tap_needs_no_intervening_direction :: proc(t: ^testing.T) {
	// user repros: "down, right, down fast" must not sidestep
	a, b := seen_p1({{{.Down}, 4}, {{.Down, .Right}, 4}, {{.Down}, 4}, {{}, 4}, {{.Down}, 3}, {{}, 10}})
	testing.expect(t, .Sidestep not_in a && .Sidestep not_in b)
	a, b = seen_p1({{{.Down}, 20}, {{.Down, .Right}, 3}, {{}, 3}, {{.Down}, 3}, {{}, 10}})
	testing.expect(t, .Sidestep not_in a && .Sidestep not_in b)
	// crouch -> release -> d again never sidesteps (crouch-release synthetic tap removed)
	a, b = seen_p1({{{.Down}, 20}, {{}, 5}, {{.Down}, 3}, {{}, 10}})
	testing.expect(t, .Sidestep not_in a && .Sidestep not_in b)
	a, b = seen_p1({{{.Right}, 3}, {{}, 3}, {{.Down}, 20}, {{}, 5}, {{.Down}, 3}, {{}, 10}})
	testing.expect(t, .Sidestep not_in a)

	// matrix: kind x other direction x gap x position of the other press (separate and rolled)
	kinds := [4]Input{{.Right}, {.Left}, {.Up}, {.Down}}
	want := [4]Fighter_State{.Dash_F, .Backdash, .Sidestep, .Sidestep}
	for ki in 0 ..< 4 {
		window := ki < 2 ? DOUBLE_TAP_WINDOW : DOUBLE_TAP_WINDOW_VERT
		for gap in 2 ..= window {
			// control: the clean double-tap works
			segs: [2 * 20 + 40]Seg
			n := 0
			segs[n] = {kinds[ki], 1}; n += 1
			segs[n] = {{}, gap - 1}; n += 1
			segs[n] = {kinds[ki], 1}; n += 1
			segs[n] = {{}, 30}; n += 1
			a, b = seen_p1(segs[:n])
			testing.expectf(t, want[ki] in a && want[ki] in b, "control kind %d gap %d", ki, gap)
			for oi in 0 ..< 4 {
				if oi == ki {continue}
				for j in 0 ..= gap {
					// frames 0..gap: tap at 0 and gap, other direction pressed (1 frame) at j
					m := 0
					for fr in 0 ..= gap {
						inp: Input
						if fr == 0 || fr == gap {inp += kinds[ki]}
						if fr == j {inp += kinds[oi]}
						segs[m] = {inp, 1}; m += 1
					}
					segs[m] = {{}, 30}; m += 1
					a, b = seen_p1(segs[:m])
					testing.expectf(t, want[ki] not_in a && want[ki] not_in b, "kind %d other %d gap %d at %d fired", ki, oi, gap, j)
				}
			}
		}
	}

	// buffer helper and cancel row obey the same rule
	s: Game_State
	init(&s)
	run(&s, {}, {}, 20)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Right}, {}, 1) // Right press edge while Down held
	run(&s, {}, {}, 1)
	run(&s, {.Down}, {}, 1)
	testing.expect(t, !double_tap(&s.fighters[0], 0, .Down, 12))
	init(&s)
	run(&s, {}, {}, 20)
	run(&s, {.Down}, {}, 1)
	run(&s, {}, {}, 2)
	run(&s, {.Down}, {}, 1)
	testing.expect(t, double_tap(&s.fighters[0], 0, .Down, 12))
	init(&s)
	s.fighters[0].state = .Backdash
	s.fighters[0].state_frame = 8 - CANCEL_E
	for k in 1 ..= 16 {
		inp: Input = (k == 4 || k == 7) ? {.Down} : (k == 5 ? {.Right} : {})
		step(&s, {inp, {}})
	}
	testing.expect(t, s.fighters[0].state != .Sidestep)
}
