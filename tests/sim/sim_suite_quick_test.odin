package sim_tests

// QUICKSTAND (ADR 0012): `u` in the Kd_Bounce tech window (frames 0 .. KD_BOUNCE_FRAMES-1, attack row `can_tech`)
// skips the grounded state and rises in QUICK_STAND_FRAMES with no roll. Tech buttons (1 2 3 4 b) win on the same
// frame. Tests carry the `test_wake_quick_` prefix so `make test-cat CAT=wake` runs them.

import "core:fmt"
import "core:testing"

// Plays `inp` held for `n` steps on fighter `idx`, returns the state after the last one.
wq_hold :: proc(s: ^Game_State, idx: int, inp: Input, n: int) -> Fighter_State {
	for _ in 0 ..< n {wk_step(s, idx, inp)}
	return s.fighters[idx].state
}

@(test)
test_wake_quick_happy_u_in_the_window_rises_in_quick_stand_frames :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for k in 0 ..< KD_BOUNCE_FRAMES {
			s := wk_bounce_press(idx, k, KU)
			f := &s.fighters[idx]
			w := fmt.tprintf("P%d bounce frame %d", idx + 1, k)
			testing.expectf(t, f.state == .Quick_Stand && f.state_frame == 0, "%s: %v", w, f.state)
			testing.expect_value(t, f.kd_orient != 0, true) // still in the chain until it ends
			p0 := f.pos
			for i in 1 ..< QUICK_STAND_FRAMES {
				wk_step(&s, idx, {})
				testing.expectf(t, f.state == .Quick_Stand && f.state_frame == i32(i), "%s: step %d is %v", w, i, f.state)
			}
			testing.expect_value(t, f.pos, p0) // no movement
			wk_step(&s, idx, {})
			testing.expectf(t, f.state == .Neutral, "%s: ends in %v", w, f.state)
			testing.expect_value(t, f.kd_orient, i32(0))
			testing.expect_value(t, f.kd_stay, i32(0))
		}
	}
	testing.expect(t, QUICK_STAND_FRAMES < WAKE_STAND_FRAMES)
}

@(test)
test_wake_quick_sad_window_edges_and_no_tech :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for k in KD_BOUNCE_FRAMES ..< KD_BOUNCE_FRAMES + 4 { // frame 7 and later: a grounded input, never a quickstand
			s := wk_bounce_press(idx, k, KU)
			testing.expectf(t, s.fighters[idx].state != .Quick_Stand, "P%d frame %d quickstood", idx + 1, k)
		}
		for k in 0 ..< KD_BOUNCE_FRAMES { // the attack row forbids tech: no quickstand either
			s := wk_bounce_press(idx, k, KU, false)
			testing.expectf(t, s.fighters[idx].state != .Quick_Stand, "P%d frame %d without can_tech quickstood", idx + 1, k)
		}
	}
}

// Tech buttons win on the same frame as u; back too.
@(test)
test_wake_quick_integ_tech_buttons_beat_u :: proc(t: ^testing.T) {
	cases := [?]struct {
		inp:  Input,
		want: Fighter_State,
	}{{{.Up, .B1}, .Tech_Roll_L}, {{.Up, .B2}, .Tech_Roll_L}, {{.Up, .B3}, .Tech_Roll_R}, {{.Up, .B4}, .Tech_Roll_R}, {{.Up, .Left}, .Quick_Back_Roll}}
	for c in cases {
		for idx in 0 ..< 2 {
			for k in 0 ..< KD_BOUNCE_FRAMES {
				s := wk_bounce_press(idx, k, c.inp)
				testing.expectf(t, s.fighters[idx].state == c.want, "P%d frame %d %v: %v want %v", idx + 1, k, c.inp, s.fighters[idx].state, c.want)
			}
		}
	}
}

// After the rise the held keys decide (recover_free): b Guard, d/b Crouch_Block, d Crouch, u Pre_Jump, nothing Neutral.
@(test)
test_wake_quick_happy_recovery_follows_the_held_keys :: proc(t: ^testing.T) {
	cases := [?]struct {
		hold: Input,
		want: Fighter_State,
	}{{{.Left}, .Guard}, {DB, .Crouch_Block}, {KD, .Crouch}, {KU, .Pre_Jump}, {{}, .Neutral}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := wk_bounce_press(idx, 2, KU)
			st := wq_hold(&s, idx, c.hold, QUICK_STAND_FRAMES - 1)
			testing.expectf(t, st == .Quick_Stand, "P%d %v: left early (%v)", idx + 1, c.hold, st)
			wk_step(&s, idx, c.hold)
			testing.expectf(t, s.fighters[idx].state == c.want, "P%d %v: %v want %v", idx + 1, c.hold, s.fighters[idx].state, c.want)
		}
	}
}

// A lockout: a hit on it is recorded and does nothing (like Wake_Stand).
@(test)
test_wake_quick_integ_is_a_lockout :: proc(t: ^testing.T) {
	testing.expect(t, is_lockout_state(.Quick_Stand) && is_knockdown_state(.Quick_Stand))
	for idx in 0 ..< 2 {
		s := wk_bounce_press(idx, 2, KU)
		inject_attack(&s.fighters[1 - idx], ROW_LOW)
		o := &s.fighters[1 - idx]
		d := vec2_normalize(vec2_sub(s.fighters[idx].pos, o.pos))
		o.pos = vec2_sub(s.fighters[idx].pos, vec2_scale(d, FIXED_ONE * 95 / 100))
		o.face = d
		wk_step(&s, idx, {})
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Quick_Stand)
	}
}

@(test)
test_wake_quick_poison_hostile_fields :: proc(t: ^testing.T) {
	for k in 0 ..< 7 {
		s := wk_bounce_press(1, 2, KU)
		f := &s.fighters[1]
		switch k {
		case 0:
			f.state_frame = max(i32)
		case 1:
			f.state_frame = min(i32)
		case 2:
			f.kd_stay = min(i32)
		case 3:
			f.kd_stay = max(i32)
		case 4:
			f.kd_orient = max(i32)
		case 5:
			f.kd_orient = 0
		case 6:
			f.hist_n = max(i32)
		}
		for i in 0 ..< 200 {
			wk_step(&s, 1, {})
			if msg := check_invariants(&s, -1); msg != "" {
				testing.expectf(t, false, "poison %d: %s at %d", k, msg, i)
				return
			}
		}
		testing.expectf(t, f.state != .Quick_Stand, "poison %d: stuck in Quick_Stand", k)
	}
}

@(test)
test_wake_quick_zero_value_fighter :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0] = {}
	s.fighters[1] = {}
	s.fighters[0].state = .Quick_Stand
	s.fighters[1].state = .Quick_Stand
	for _ in 0 ..< 100 {
		step(&s, {})
		testing.expect(t, check_invariants(&s, -1) == "")
	}
	testing.expect(t, s.fighters[0].state != .Quick_Stand)
}

@(test)
test_wake_quick_sync_rollback_through_the_window :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for press in ([?]int{0, 3, 6, 9}) {
			inputs: [60]Input
			N := 60
			s0: Game_State
			init(&s0)
			s0.fighters[0].pos = {fixed_neg(GAP_STD / 2), 0}
			s0.fighters[1].pos = {GAP_STD / 2, 0}
			update_facing(&s0)
			knock_down(&s0.fighters[idx], s0.fighters[1 - idx].pos, .FUFT, KD_STAY_DEBUG_FRAMES, true)
			// the landing step is about 23 steps in; press `press` steps after it
			for i in 0 ..< N {inputs[i] = i == 23 + press ? KU : Input{}}
			s := s0
			snaps := make([]Game_State, N + 1, context.temp_allocator)
			snaps[0] = s
			for i in 0 ..< N {
				wk_step(&s, idx, inputs[i])
				snaps[i + 1] = s
			}
			for at in 0 ..< N {
				w := snaps[at]
				for i in at ..< N {wk_step(&w, idx, inputs[i])}
				testing.expectf(t, state_hash(&w) == state_hash(&s), "P%d press %d: restore at %d diverged", idx + 1, press, at)
			}
		}
	}
}

// Chaos: random Up / tech presses at random bounce frames of random knockdowns: invariants hold, Quick_Stand is reached.
@(test)
test_wake_quick_chaos_random_presses :: proc(t: ^testing.T) {
	seen := false
	os := WK_ORIENTS
	for sd in 0 ..< chaos_seeds() {
		seed := u64(17000 + sd)
		r := rng_seed(seed)
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 60 == 5 {force_knockdown(&s, su_below(&r, 2), os[su_below(&r, 4)])}
			in2: [2]Input
			for k in 0 ..< 2 {
				switch su_below(&r, 14) {
				case 0, 1, 2:
					in2[k] = KU
				case 3:
					in2[k] = {.Up, .B1}
				case 4:
					in2[k] = {.Left}
				case 5:
					in2[k] = {.Right}
				case:
				}
			}
			step(&s, in2)
			if s.fighters[0].state == .Quick_Stand || s.fighters[1].state == .Quick_Stand {seen = true}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	testing.expect(t, seen, "the fuzz never quickstood")
}
