package sim_tests

// CATEGORY 3 (POISON PILL) and 8 (ZERO / ABSENCE / DANGLING).
// Hostile input and corrupted/absent state must never crash or hang `step`, and the state must come back
// within documented bounds (the sim sanitizes corrupted fields at the top of `step`).
// Run only these: make test-cat CAT=poison   /   make test-cat CAT=zero

import "base:runtime"
import "core:fmt"
import "core:testing"

POISON_SEEDS :: 4

// Steps `n` frames of seeded random raw 16-bit inputs (junk bits included).
poison_steps :: proc(t: ^testing.T, s: ^Game_State, rng: ^Rng, seed: u64, n: int, settle: int, what: string) -> bool {
	for i in 0 ..< n {
		step(s, {transmute(Input)u16(su_rand(rng)), transmute(Input)u16(su_rand(rng))})
		if i >= settle {
			if msg := check_invariants(s, -1); msg != "" {
				su_fail(t, fmt.tprintf("%s: %s", what, msg), seed, i, s)
				return false
			}
		}
	}
	return true
}

@(test)
test_poison_all_input_bits_set :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	for i in 0 ..< 600 {
		step(&s, {transmute(Input)u16(0xFFFF), transmute(Input)u16(0xFFFF)})
		if msg := check_invariants(&s, i + 1); msg != "" {
			su_fail(t, msg, 0, i, &s)
			return
		}
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral) // all dirs cancel by SOCD
}

@(test)
test_poison_random_16bit_inputs :: proc(t: ^testing.T) {
	per := max(FUZZ_ITERS / POISON_SEEDS, 1000)
	for sd in 0 ..< POISON_SEEDS {
		seed := u64(0xC0FFEE + sd)
		r := rng_seed(seed)
		s: Game_State
		init(&s)
		for i in 0 ..< per {
			step(&s, {transmute(Input)u16(su_rand(&r)), transmute(Input)u16(su_rand(&r))})
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
}

// Bits above the 8 buttons never reach state: an all-junk run hashes like an idle run.
@(test)
test_poison_junk_bits_only :: proc(t: ^testing.T) {
	a, b: Game_State
	init(&a)
	init(&b)
	r := rng_seed(77)
	for _ in 0 ..< 500 {
		junk := transmute(Input)(u16(su_rand(&r)) & 0xFF00)
		step(&a, {junk, junk})
		step(&b, {{}, {}})
	}
	testing.expect(t, a == b)
	testing.expect_value(t, state_hash(&a), state_hash(&b))
}

Mutation :: struct {
	name: string,
	f:    proc(f: ^Fighter),
}

poison_mutations :: proc() -> [dynamic]Mutation {
	m := make([dynamic]Mutation, context.temp_allocator)
	add :: proc(m: ^[dynamic]Mutation, name: string, f: proc(f: ^Fighter)) {
		append(m, Mutation{name, f})
	}
	add(&m, "pos.x=MAX", proc(f: ^Fighter) {f.pos.x = FIXED_MAX})
	add(&m, "pos.x=MIN", proc(f: ^Fighter) {f.pos.x = FIXED_MIN})
	add(&m, "pos.z=MAX", proc(f: ^Fighter) {f.pos.z = FIXED_MAX})
	add(&m, "pos.z=MIN", proc(f: ^Fighter) {f.pos = {FIXED_MIN, FIXED_MIN}})
	add(&m, "pos=(MAX,MAX)", proc(f: ^Fighter) {f.pos = {FIXED_MAX, FIXED_MAX}})
	add(&m, "y=MAX", proc(f: ^Fighter) {f.y = FIXED_MAX})
	add(&m, "y=MIN", proc(f: ^Fighter) {f.y = FIXED_MIN})
	add(&m, "y=-1", proc(f: ^Fighter) {f.y = -1})
	add(&m, "y=1000m", proc(f: ^Fighter) {f.y = fixed_from_int(1000)})
	add(&m, "vy=MAX", proc(f: ^Fighter) {f.vy = FIXED_MAX})
	add(&m, "vy=MIN", proc(f: ^Fighter) {f.vy = FIXED_MIN})
	add(&m, "Jump y=MAX vy=MAX", proc(f: ^Fighter) {f.state = .Jump; f.y = FIXED_MAX; f.vy = FIXED_MAX})
	add(&m, "Jump y=1 vy=MAX", proc(f: ^Fighter) {f.state = .Jump; f.y = 1; f.vy = FIXED_MAX})
	add(&m, "Jump y=100m vy=0", proc(f: ^Fighter) {f.state = .Jump; f.y = fixed_from_int(100); f.vy = 0})
	add(&m, "Jump jump_d=MAX", proc(f: ^Fighter) {f.state = .Jump; f.y = 1; f.vy = JUMP_VY; f.jump_d = {FIXED_MAX, FIXED_MIN}})
	add(&m, "state_frame=-1", proc(f: ^Fighter) {f.state_frame = -1})
	add(&m, "state_frame=MIN", proc(f: ^Fighter) {f.state_frame = min(i32)})
	add(&m, "state_frame=MAX", proc(f: ^Fighter) {f.state_frame = max(i32)})
	add(&m, "state_frame=1e9", proc(f: ^Fighter) {f.state_frame = 1_000_000_000})
	add(&m, "tap_dir=-5", proc(f: ^Fighter) {f.tap_dir = -5})
	add(&m, "tap_dir=99", proc(f: ^Fighter) {f.tap_dir = 99})
	add(&m, "tap_dir=up tap_timer=MAX", proc(f: ^Fighter) {f.tap_dir = TAP_UP; f.tap_timer = max(i32)})
	add(&m, "tap_dir=fwd tap_timer=MAX", proc(f: ^Fighter) {f.tap_dir = TAP_FWD; f.tap_timer = max(i32)})
	add(&m, "tap_timer=MIN", proc(f: ^Fighter) {f.tap_dir = TAP_BACK; f.tap_timer = min(i32)})
	add(&m, "hold_age=MAX", proc(f: ^Fighter) {f.hold_age = max(i32)})
	add(&m, "hold_age=MIN", proc(f: ^Fighter) {f.hold_age = min(i32)})
	add(&m, "prejump_len=MAX", proc(f: ^Fighter) {f.state = .Pre_Jump; f.prejump_len = max(i32)})
	add(&m, "prejump_len=MIN", proc(f: ^Fighter) {f.state = .Pre_Jump; f.prejump_len = min(i32)})
	add(&m, "side_chain=MAX", proc(f: ^Fighter) {f.side_chain = max(i32)})
	add(&m, "side_chain=MIN", proc(f: ^Fighter) {f.side_chain = min(i32)})
	add(&m, "down_held=MAX", proc(f: ^Fighter) {f.down_held = max(i32)})
	add(&m, "down_held=MIN", proc(f: ^Fighter) {f.down_held = min(i32)})
	add(&m, "wr_grace=MAX", proc(f: ^Fighter) {f.wr_grace_frames = max(i32)})
	add(&m, "hist_n=MAX", proc(f: ^Fighter) {f.hist_n = max(i32)})
	add(&m, "hist_n=MIN", proc(f: ^Fighter) {f.hist_n = min(i32)})
	add(&m, "hist_n=17 cancel_mark=MAX", proc(f: ^Fighter) {f.hist_n = 17; f.cancel_mark = max(i32)})
	add(&m, "cancel_mark=MIN", proc(f: ^Fighter) {f.cancel_mark = min(i32)})
	add(&m, "cancel_n=MAX", proc(f: ^Fighter) {f.cancel_n = max(i32)})
	add(&m, "last_cancel=-1", proc(f: ^Fighter) {f.last_cancel = -1})
	add(&m, "last_cancel=9999", proc(f: ^Fighter) {f.last_cancel = 9999})
	add(&m, "side_dir=MAX", proc(f: ^Fighter) {f.side_dir = max(i32)})
	add(&m, "side_dir=MIN", proc(f: ^Fighter) {f.side_dir = min(i32)})
	add(&m, "side_dir=0 Sidewalk", proc(f: ^Fighter) {f.side_dir = 0; f.state = .Sidewalk})
	add(&m, "prev_input=all ones", proc(f: ^Fighter) {f.prev_input = max(u32)})
	add(&m, "input_hist=all ones", proc(f: ^Fighter) {f.input_hist = max(u16)})
	add(&m, "input_hist48=all ones", proc(f: ^Fighter) {f.input_hist48 = max(u16)}) // ADR 0034
	add(&m, "free_mark=MAX", proc(f: ^Fighter) {f.free_mark = max(i32)})
	add(&m, "free_mark=MIN", proc(f: ^Fighter) {f.free_mark = min(i32)})
	add(&m, "state=-1", proc(f: ^Fighter) {f.state = Fighter_State(-1)})
	add(&m, "state=len", proc(f: ^Fighter) {f.state = Fighter_State(int(max(Fighter_State)) + 1)})
	add(&m, "state=1000", proc(f: ^Fighter) {f.state = Fighter_State(1000)})
	add(&m, "state=MIN", proc(f: ^Fighter) {f.state = Fighter_State(min(i32))})
	add(&m, "state=MAX", proc(f: ^Fighter) {f.state = Fighter_State(max(i32))})
	add(&m, "face=0", proc(f: ^Fighter) {f.face = {}})
	add(&m, "face=(MAX,MAX)", proc(f: ^Fighter) {f.face = {FIXED_MAX, FIXED_MAX}})
	add(&m, "face=(MIN,0)", proc(f: ^Fighter) {f.face = {FIXED_MIN, 0}})
	add(&m, "Jump face=0", proc(f: ^Fighter) {f.state = .Jump; f.y = 1; f.vy = JUMP_VY; f.face = {}})
	add(&m, "Jump face=(MAX,MAX)", proc(f: ^Fighter) {f.state = .Jump; f.y = 1; f.vy = JUMP_VY; f.face = {FIXED_MAX, FIXED_MAX}})
	return m
}

@(test)
test_poison_corrupted_fields_every_state :: proc(t: ^testing.T) {
	muts := poison_mutations()
	reps := max(FUZZ_ITERS / 30000, 1)
	for m, mi in muts {
		for base in Fighter_State {
			for target in 0 ..< 3 { // P1, P2, both
				for rep in 0 ..< reps {
					seed := u64(mi * 1000 + int(base) * 10 + target + rep * 7919)
					r := rng_seed(seed)
					s: Game_State
					init(&s)
					for i in 0 ..< 2 {
						if target == i || target == 2 {
							s.fighters[i].state = base
							m.f(&s.fighters[i])
						}
					}
					if !poison_steps(t, &s, &r, seed, 120, 6, m.name) {break}
				}
			}
		}
	}
}

@(test)
test_poison_identical_positions_and_frame_wrap :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[1].pos = s.fighters[0].pos
	step(&s, {{}, {}})
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
	// both at the arena wall, same point
	init(&s)
	s.fighters[0].pos = {ARENA_RADIUS, 0}
	s.fighters[1].pos = {ARENA_RADIUS, 0}
	run(&s, {}, {}, 5)
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
	// frame counter wraps
	init(&s)
	s.frame = max(u32)
	step(&s, {{}, {}})
	testing.expect_value(t, s.frame, u32(0))
	// rng = 0 never sticks at 0
	s.rng = 0
	v := rng_next(&s)
	testing.expect(t, v != 0 && s.rng != 0)
}

// ---- ZERO / ABSENCE / DANGLING ----

@(test)
test_zero_value_state_steps_without_init :: proc(t: ^testing.T) {
	s: Game_State // never init()ed: both fighters at the origin, face = 0
	r := rng_seed(5)
	for i in 0 ..< 600 {
		step(&s, {transmute(Input)(u16(su_rand(&r)) & 0xFF), transmute(Input)(u16(su_rand(&r)) & 0xFF)})
		if i >= 3 {
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, 5, i, &s)
				return
			}
		}
	}
	// result is documented: the fighters are pushed apart along +x (P1 left of P2)
	z: Game_State
	step(&z, {{}, {}})
	testing.expect(t, z.fighters[0].pos.x < z.fighters[1].pos.x)
	testing.expect(t, dist(&z) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
}

@(test)
test_zero_empty_input_forever :: proc(t: ^testing.T) {
	s, ref: Game_State
	init(&s)
	init(&ref)
	for i in 0 ..< 3000 {
		step(&s, {{}, {}})
		if i % 500 == 0 {
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, 0, i, &s)
				return
			}
		}
	}
	for &f, i in s.fighters {
		testing.expect_value(t, f.state, Fighter_State.Neutral)
		testing.expect_value(t, f.pos, ref.fighters[i].pos)
		testing.expect_value(t, f.input_hist, [HIST_LEN]u16{})
		testing.expect_value(t, f.input_hist48, [HIST48_LEN]u16{}) // ADR 0034
		testing.expect_value(t, f.free_mark, i32(0))
	}
}

@(test)
test_zero_length_face_and_same_coordinate :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].face = {}
	s.fighters[1].face = {}
	step(&s, {FWD, BACK})
	for f in s.fighters {
		fl := vec2_length(f.face)
		testing.expect(t, abs_diff(fl, FIXED_ONE) < FIXED_ONE / 32)
	}
	init(&s)
	s.fighters[0].pos = {FIXED_ONE, FIXED_ONE}
	s.fighters[1].pos = {FIXED_ONE, FIXED_ONE} // distance 0: normalization path returns the zero vector
	step(&s, {FWD, FWD})
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
	testing.expect(t, vec2_normalize({}) == Vec2{})
}

// Every state injected with all-zero counters and played with random inputs is safe.
@(test)
test_zero_all_counters_every_state :: proc(t: ^testing.T) {
	for st in Fighter_State {
		seed := u64(900 + int(st))
		r := rng_seed(seed)
		s: Game_State
		init(&s)
		for &f in s.fighters {
			f = Fighter{pos = f.pos, face = f.face, state = st}
		}
		if !poison_steps(t, &s, &r, seed, 200, 6, fmt.tprintf("zero counters in %v", st)) {return}
	}
}

// Dangling-pointer-proof by construction: Game_State is plain data. Walk the type info.
no_indirection :: proc(ti: ^runtime.Type_Info, path: string) -> string {
	base := runtime.type_info_base(ti)
	#partial switch v in base.variant {
	case ^runtime.Type_Info_Integer, ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Enum, ^runtime.Type_Info_Bit_Set, ^runtime.Type_Info_Float:
		return ""
	case ^runtime.Type_Info_Array:
		return no_indirection(v.elem, fmt.tprintf("%s[]", path))
	case ^runtime.Type_Info_Struct:
		for i in 0 ..< int(v.field_count) {
			if msg := no_indirection(v.types[i], fmt.tprintf("%s.%s", path, v.names[i])); msg != "" {
				return msg
			}
		}
		return ""
	case ^runtime.Type_Info_Pointer:
		return fmt.tprintf("%s is a pointer", path)
	case ^runtime.Type_Info_Multi_Pointer:
		return fmt.tprintf("%s is a multi-pointer", path)
	case ^runtime.Type_Info_Slice:
		return fmt.tprintf("%s is a slice", path)
	case ^runtime.Type_Info_Dynamic_Array:
		return fmt.tprintf("%s is a dynamic array", path)
	case ^runtime.Type_Info_Map:
		return fmt.tprintf("%s is a map", path)
	case ^runtime.Type_Info_String:
		return fmt.tprintf("%s is a string/cstring", path)
	case ^runtime.Type_Info_Procedure:
		return fmt.tprintf("%s is a procedure", path)
	case ^runtime.Type_Info_Any:
		return fmt.tprintf("%s is an any", path)
	case ^runtime.Type_Info_Union:
		return fmt.tprintf("%s is a union", path)
	}
	return fmt.tprintf("%s has unexpected type %v", path, ti)
}

@(test)
test_zero_no_pointers_in_game_state :: proc(t: ^testing.T) {
	msg := no_indirection(type_info_of(Game_State), "Game_State")
	testing.expectf(t, msg == "", "%s", msg)
	// the checker itself catches offenders
	Bad :: struct {
		a: int,
		b: []u8,
	}
	testing.expect(t, no_indirection(type_info_of(Bad), "Bad") != "")
	Bad2 :: struct {
		p: ^int,
	}
	testing.expect(t, no_indirection(type_info_of(Bad2), "Bad2") != "")
	Bad3 :: struct {
		r: rawptr,
	}
	testing.expect(t, no_indirection(type_info_of(Bad3), "Bad3") != "")
	Bad4 :: struct {
		s: string,
		c: cstring,
	}
	testing.expect(t, no_indirection(type_info_of(Bad4), "Bad4") != "")
	Bad5 :: struct {
		d: [dynamic]int,
		m: map[int]int,
	}
	testing.expect(t, no_indirection(type_info_of(Bad5), "Bad5") != "")
	Bad6 :: struct {
		f: proc(),
	}
	testing.expect(t, no_indirection(type_info_of(Bad6), "Bad6") != "")
	// and the total size is the documented flat layout
	testing.expect_value(t, size_of(Game_State), 592) // ADR 0034: Fighter 192 -> 292 B (input_hist48 + free_mark)
}

// Snapshot is a value copy: no aliasing between the original, the snapshot and a restore.
@(test)
test_zero_snapshot_copy_independence :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	r := rng_seed(31)
	fz: [2]Fuzzer
	for _ in 0 ..< 200 {
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
	}
	snap := s
	h0 := state_hash(&snap)
	// mutate EVERYTHING reachable in the original, including the ring arrays
	for &f in s.fighters {
		f.input_hist = max(u16)
		f.pos = {1, 2}
		f.state = .Guard
	}
	s.rng = 7
	s.frame = 9
	testing.expect_value(t, state_hash(&snap), h0)
	restored := snap
	testing.expect_value(t, state_hash(&restored), h0)
	// stepping the restore does not touch the snapshot
	step(&restored, {FWD, BACK})
	testing.expect_value(t, state_hash(&snap), h0)
}

// The result of step does not depend on where the state lives: stack, heap or a global.
heap_global: Game_State

@(test)
test_zero_stack_vs_heap_vs_global :: proc(t: ^testing.T) {
	stack: Game_State
	heap := new(Game_State)
	defer free(heap)
	init(&stack)
	init(heap)
	init(&heap_global)
	r := rng_seed(404)
	fz: [2]Fuzzer
	for _ in 0 ..< 2000 {
		in2 := [2]Input{fz_next(&fz[0], &r), fz_next(&fz[1], &r)}
		step(&stack, in2)
		step(heap, in2)
		step(&heap_global, in2)
	}
	testing.expect_value(t, state_hash(&stack), state_hash(heap))
	testing.expect_value(t, state_hash(&stack), state_hash(&heap_global))
	testing.expect(t, stack == heap^)
}
