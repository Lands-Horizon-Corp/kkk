package sim_tests

// CATEGORY: WALL. Wall slide (ADR 0014): Sidestep / Sidewalk against the arena edge keep only the tangential part of
// their velocity, are re-projected onto ARENA_RADIUS and then meet the 0.90 m pushbox solver. `make test-cat CAT=wall`.

import "core:math"
import "core:testing"

WL_R :: 7.99

// P1 on the boundary at angle `theta` degrees; P2 `gap` metres away, in the inward direction rotated by `phi` degrees.
wl_setup :: proc(theta, phi: f64, gap := 2.0) -> (s: Game_State) {
	init(&s)
	a := theta * math.PI / 180
	p1 := Vec2{nb_fix(WL_R * math.cos(a)), nb_fix(WL_R * math.sin(a))}
	b := (theta + 180 + phi) * math.PI / 180
	p2 := Vec2{p1.x + nb_fix(gap * math.cos(b)), p1.z + nb_fix(gap * math.sin(b))}
	s.fighters[0].pos = p1
	s.fighters[1].pos = p2
	s.fighters[0].face = nb_dir(p1, p2)
	s.fighters[1].face = nb_dir(p2, p1)
	return
}

wl_check :: proc(t: ^testing.T, s: ^Game_State, what: string, k: int) {
	TOL :: Fixed(FIXED_ONE / 256)
	for i in 0 ..< 2 {
		testing.expectf(t, vec2_length(s.fighters[i].pos) <= ARENA_RADIUS + TOL, "%s step %d: P%d outside the arena", what, k, i + 1)
	}
	d := vec2_length(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	testing.expectf(t, d >= PUSHBOX_MIN_DIST - TOL, "%s step %d: pushbox %d", what, k, d)
}

@(test)
test_wall_happy_sidestep_into_the_wall_slides_instead_of_stopping :: proc(t: ^testing.T) {
	for theta in 0 ..< 12 {
		for phi in ([?]f64{0, 30, 60, 80, -60}) {
			for key in ([2]Input{KU, KD}) {
				s := wl_setup(f64(theta) * 30, phi)
				start := s.fighters[0].pos
				prev := start
				nb_step(&s, key)
				nb_step(&s)
				nb_step(&s, key)
				for k in 0 ..< SIDESTEP_FRAMES {
					nb_step(&s)
					wl_check(t, &s, "sidestep", k)
					step_len := vec2_length(vec2_sub(s.fighters[0].pos, prev))
					testing.expectf(t, step_len <= 2 * SIDESTEP_SPEED + 16, "theta %d phi %v: a %d raw jump at step %d", theta * 30, phi, step_len, k)
					prev = s.fighters[0].pos
				}
				moved := vec2_length(vec2_sub(s.fighters[0].pos, start))
				testing.expectf(t, moved > FIXED_ONE / 10, "theta %d phi %v: stuck at the wall (moved %d)", theta * 30, phi, moved)
			}
		}
	}
}

@(test)
test_wall_happy_sidewalk_runs_around_the_perimeter :: proc(t: ^testing.T) {
	s := wl_setup(0, 20)
	nb_step(&s, KU)
	nb_step(&s)
	nb_step(&s, KU)
	start := s.fighters[0].pos
	far: Fixed
	path: i64
	prev := start
	for k in 0 ..< 240 {
		nb_step(&s, KU)
		wl_check(t, &s, "sidewalk", k)
		far = max(far, vec2_length(vec2_sub(s.fighters[0].pos, start)))
		path += i64(vec2_length(vec2_sub(s.fighters[0].pos, prev)))
		prev = s.fighters[0].pos
	}
	// it keeps walking the whole time (0.03 m/f): the path is ~7.2 m, never a stop at the wall
	testing.expect(t, path > i64(FIXED_ONE) * 6, "path length")
	testing.expect(t, far > FIXED_ONE * 2, "the fighter slid away from the wall point")
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Sidewalk)
}

@(test)
test_wall_sad_outward_motion_is_clamped_and_both_fighters_pinned_keep_the_pushbox :: proc(t: ^testing.T) {
	// both at the wall about 1.1 m apart; P1 sidesteps toward P2 and P2 toward P1: the pushbox solver keeps 0.90 m
	for key1 in ([2]Input{KU, KD}) {
		for key2 in ([2]Input{KU, KD}) {
			s: Game_State
			init(&s)
			a1, a2 := 0.0, 8.5 * math.PI / 180
			s.fighters[0].pos = {nb_fix(WL_R * math.cos(a1)), nb_fix(WL_R * math.sin(a1))}
			s.fighters[1].pos = {nb_fix(WL_R * math.cos(a2)), nb_fix(WL_R * math.sin(a2))}
			s.fighters[0].face = nb_dir(s.fighters[0].pos, s.fighters[1].pos)
			s.fighters[1].face = nb_dir(s.fighters[1].pos, s.fighters[0].pos)
			nb_step(&s, key1, key2)
			nb_step(&s)
			nb_step(&s, key1, key2)
			for k in 0 ..< 60 {
				nb_step(&s, key1, key2)
				wl_check(t, &s, "pinned pair", k)
			}
		}
	}
}

@(test)
test_wall_zero_fighter_at_the_origin_has_no_nan_or_jump :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {}
	s.fighters[1].pos = {FIXED_ONE * 2, 0}
	nb_step(&s, KU)
	nb_step(&s)
	nb_step(&s, KU)
	for k in 0 ..< 40 {
		nb_step(&s, KU)
		wl_check(t, &s, "origin", k)
	}
}

@(test)
test_wall_poison_positions_beyond_the_arena :: proc(t: ^testing.T) {
	for r in ([?]f64{8.0, 8.5, 8.99, 9.0, 40.0}) {
		s := wl_setup(45, 0)
		s.fighters[0].pos = {nb_fix(r * math.cos(0.8)), nb_fix(r * math.sin(0.8))}
		for k in 0 ..< 60 {
			nb_step(&s, k < 3 ? KU : KU)
			testing.expect_value(t, check_invariants(&s, -1) != "" && k > 5, false)
		}
	}
}

@(test)
test_wall_sync_determinism_and_rollback_at_the_wall :: proc(t: ^testing.T) {
	run_it :: proc(restore_at: int) -> Game_State {
		s := wl_setup(120, 40)
		snap: Game_State
		for k in 0 ..< 90 {
			if k == restore_at {snap = s}
			nb_step(&s, k % 40 < 30 ? KU : KD)
		}
		if restore_at >= 0 {
			s = snap
			for k in restore_at ..< 90 {
				nb_step(&s, k % 40 < 30 ? KU : KD)
			}
		}
		return s
	}
	a := run_it(-1)
	b := run_it(-1)
	testing.expect(t, a == b)
	for at in ([?]int{1, 5, 20, 33, 61} ) {
		testing.expect(t, run_it(at) == a, "rollback diverged")
	}
}

@(test)
test_wall_chaos_fuzz_both_fighters_at_the_wall_300_frames :: proc(t: ^testing.T) {
	for seed in 1 ..= 6 {
		r := rng_seed(u64(seed) * 101)
		fz: [2]Fuzzer
		s := wl_setup(f64(seed) * 50, 10, 1.3)
		for k in 0 ..< 300 {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			msg := check_invariants(&s, -1)
			testing.expectf(t, msg == "", "seed %d frame %d: %s", seed, k, msg)
			wl_check(t, &s, "chaos", k)
		}
	}
}
