package sim

// CATEGORY 4: CHAOS. Long seeded fuzz of both fighters' inputs (taps, double taps at the window edges,
// chords, holds, mashes, d/b toggles, attack buttons) with per-frame invariants.
// Iterations scale with -define:FUZZ_ITERS=n (`make fuzz`).
// Run only these: make test-cat CAT=chaos

import "core:log"
import "core:testing"

CHAOS_SEG :: 3000 // frames per seed before re-init (so openings are fuzzed too)

chaos_seeds :: proc(mult: int = 1) -> int {
	return max(FUZZ_ITERS * mult / CHAOS_SEG, 1)
}

@(test)
test_chaos_invariants_every_frame :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	max_overlap := Fixed(0)
	defer log.info("max pushbox overlap observed (raw 1/65536 m):", max_overlap)
	for sd in 0 ..< chaos_seeds() {
		seed := u64(1 + sd)
		r := rng_seed(seed)
		fz: [2]Fuzzer
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			seen += {s.fighters[0].state, s.fighters[1].state}
			max_overlap = max(max_overlap, PUSHBOX_MIN_DIST - dist(&s))
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	// the fuzzer must actually exercise the movement set (otherwise the invariants prove nothing)
	want := bit_set[Fighter_State]{.Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Backdash, .Crouch, .Pre_Jump, .Jump, .Crouch_Block, .Rising, .Guard}
	testing.expectf(t, seen >= want, "fuzz never reached %v", want - seen)
}

// P1 fuzz, P2 = mirrored P1: positions mirror (p2.x == -p1.x, same z), states/y equal, every frame.
@(test)
test_chaos_mirror_symmetry :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(100 + sd)
		r := rng_seed(seed)
		fz: Fuzzer
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			a := fz_next(&fz, &r)
			step(&s, {a, mirror(a)})
			p1, p2 := s.fighters[0], s.fighters[1]
			if p2.pos.x != fixed_neg(p1.pos.x) || p2.pos.z != p1.pos.z || p1.state != p2.state || p1.y != p2.y || p1.state_frame != p2.state_frame || p1.last_cancel != p2.last_cancel {
				su_fail(t, "mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}

@(test)
test_chaos_hash_deterministic :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(200 + sd)
		ra, rb := rng_seed(seed), rng_seed(seed)
		fa, fb: [2]Fuzzer
		a, b: Game_State
		init(&a)
		init(&b)
		for i in 0 ..< CHAOS_SEG {
			step(&a, {fz_next(&fa[0], &ra), fz_next(&fa[1], &ra)})
			step(&b, {fz_next(&fb[0], &rb), fz_next(&fb[1], &rb)})
			if state_hash(&a) != state_hash(&b) {
				su_fail(t, "hash diverged between identical runs", seed, i, &a)
				return
			}
		}
		testing.expect(t, a == b)
	}
}

// Damage-free sanity under chaos: nothing the movement sim does may ever touch health or rng.
@(test)
test_chaos_untouched_fields :: proc(t: ^testing.T) {
	seed := u64(300)
	r := rng_seed(seed)
	fz: [2]Fuzzer
	s: Game_State
	init(&s)
	rng0 := s.rng
	for i in 0 ..< CHAOS_SEG * chaos_seeds() {
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
		if s.rng != rng0 || s.fighters[0].health != START_HEALTH || s.fighters[1].health != START_HEALTH {
			su_fail(t, "rng/health mutated by movement", seed, i, &s)
			return
		}
	}
}

// Adversarial: both fighters hammer exactly-at-window taps from the wall (pushbox + arena + cancels).
@(test)
test_chaos_wall_pinned_pressure :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(400 + sd)
		r := rng_seed(seed)
		fz: [2]Fuzzer
		s: Game_State
		init(&s)
		s.fighters[0].pos = {fixed_neg(ARENA_RADIUS) + FIXED_ONE / 4, 0}
		s.fighters[1].pos = {fixed_neg(ARENA_RADIUS) + FIXED_ONE, 0}
		update_facing(&s)
		for i in 0 ..< CHAOS_SEG {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
}
