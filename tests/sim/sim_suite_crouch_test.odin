package sim_tests

// CATEGORY: CROUCH. Crouch movement (ADR 0012, docs/systems/movement.md): d/f = Crouch_Walk, d/b = Crouch_Block that
// does NOT move, and the crouch dash f, n, d, d/f = Crouch_Dash. Happy / sad / poison / zero / chaos / sync tests all
// carry the `test_crouch_` prefix so one command runs them: make test-cat CAT=crouch
//
// Conventions: inputs are written for P1 and mirrored for P2 (wk_step), the other fighter is idle. Step 0 = the first
// step after the setup. P1 forward = Right, so d/f = {Down, Right}.

import "core:fmt"
import "core:testing"

DF :: Input{.Down, .Right} // P1 d/f
CR_FAR :: Fixed(FIXED_ONE * 8) // 8 m apart: nothing pushes

cr_init :: proc(gap := CR_FAR) -> (s: Game_State) {
	init(&s)
	s.fighters[0].pos = {fixed_neg(gap / 2), 0}
	s.fighters[1].pos = {gap / 2, 0}
	update_facing(&s)
	return
}

Cr_Tr :: struct {
	st: [WK_TR_MAX]Fighter_State,
	sf: [WK_TR_MAX]i32,
	p:  [WK_TR_MAX]Vec2,
	n:  int,
}

cr_play :: proc(s: ^Game_State, idx: int, b: ^Segs, tr: ^Cr_Tr) {
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {
			wk_step(s, idx, g.inp)
			f := &s.fighters[idx]
			if tr.n < WK_TR_MAX {
				tr.st[tr.n], tr.sf[tr.n], tr.p[tr.n] = f.state, f.state_frame, f.pos
				tr.n += 1
			}
		}
	}
}

cr_first :: proc(tr: ^Cr_Tr, st: Fighter_State, from := 0) -> int {
	for i in from ..< tr.n {
		if tr.st[i] == st {return i}
	}
	return -1
}

cr_runs :: proc(tr: ^Cr_Tr) -> string {
	out := ""
	i := 0
	for i < tr.n {
		j := i
		for j < tr.n && tr.st[j] == tr.st[i] {j += 1}
		out = fmt.tprintf("%s %v@%d x%d", out, tr.st[i], i, j - i)
		i = j
	}
	return out
}

// Signed forward distance gained on step i (P1 forward = +x, P2 forward = -x).
cr_adv :: proc(tr: ^Cr_Tr, idx: int, i: int, start: Vec2) -> Fixed {
	prev := i == 0 ? start : tr.p[i - 1]
	d := tr.p[i].x - prev.x
	return idx == 0 ? d : fixed_neg(d)
}

// f(a) n(b) d(c) then `tail` held: the crouch dash motion, d/f arrives on step a + b + c.
cr_motion :: proc(a, b, c: int, tail := DF, tail_n := 40) -> (sg_: Segs) {
	sg(&sg_, FWD, a)
	sg(&sg_, {}, b)
	sg(&sg_, KD, c)
	sg(&sg_, tail, tail_n)
	return
}

// ---------------------------------------------------------------- HAPPY: crouch walk (d/f)

// d/f is instant (no pending window), slow (CROUCH_WALK_SPEED, slower than walk_f), keeps the crouch hurt volume.
@(test)
test_crouch_happy_d_f_walks_forward_slowly_at_once :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := cr_init()
		start := s.fighters[idx].pos
		b: Segs
		sg(&b, DF, 60)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		w := fmt.tprintf("P%d", idx + 1)
		testing.expect_value(t, tr.st[0], Fighter_State.Crouch_Walk) // on the very first d/f step, no 8 f pending
		for i in 0 ..< 60 {
			testing.expectf(t, tr.st[i] == .Crouch_Walk, "%s step %d is %v", w, i, tr.st[i])
			testing.expectf(t, cr_adv(&tr, idx, i, start) == CROUCH_WALK_SPEED, "%s step %d advanced %d, want %d", w, i, cr_adv(&tr, idx, i, start), CROUCH_WALK_SPEED)
		}
		testing.expect(t, CROUCH_WALK_SPEED < WALK_F_SPEED)
		_, _, y0, y1 := hurt_volume(&s.fighters[idx])
		testing.expect_value(t, y1 - y0, Fixed(HURT_CROUCH_H)) // still ducks highs
		testing.expect(t, y1 < BAND_HIGH_LO)
		testing.expect_value(t, s.fighters[idx].hist_n, i32(60))
	}
}

// Entering Crouch_Walk from every free ground state, by pressing the missing half of d/f.
@(test)
test_crouch_happy_d_f_from_every_ground_state :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		pre:  Input, // held for 20 steps first
		want: Fighter_State, // state before d/f
	}
	cases := [?]Case{{"Neutral", {}, .Neutral}, {"Walk_F (f held, d added)", FWD, .Walk_F}, {"Walk_B -> d/f", BACK, .Walk_B}, {"Crouch", KD, .Crouch}, {"Crouch_Block", DB, .Crouch_Block}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := cr_init()
			b: Segs
			sg(&b, c.pre, 20)
			sg(&b, DF, 3)
			tr: Cr_Tr
			cr_play(&s, idx, &b, &tr)
			testing.expectf(t, tr.st[19] == c.want, "P%d %s: before d/f %v, want %v", idx + 1, c.name, tr.st[19], c.want)
			testing.expectf(t, tr.st[20] == .Crouch_Walk && tr.st[22] == .Crouch_Walk, "P%d %s: d/f gave %v:%s", idx + 1, c.name, tr.st[20], cr_runs(&tr))
		}
	}
}

// Releasing f returns to Crouch at once; releasing d goes through Rising (as a crouch always does) and then walks / idles.
@(test)
test_crouch_happy_release_f_returns_to_crouch_release_d_to_rising :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := cr_init()
		b: Segs
		sg(&b, DF, 10)
		sg(&b, KD, 10) // f released
		sg(&b, DF, 10)
		sg(&b, FWD, 30) // d released, f kept
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		start := s.fighters[idx].pos
		_ = start
		for i in 10 ..< 20 {
			testing.expectf(t, tr.st[i] == .Crouch, "P%d step %d is %v after releasing f:%s", idx + 1, i, tr.st[i], cr_runs(&tr))
		}
		for i in 20 ..< 30 {
			testing.expect_value(t, tr.st[i], Fighter_State.Crouch_Walk)
		}
		for i in 30 ..< 30 + RISING_FRAMES {
			testing.expectf(t, tr.st[i] == .Rising, "P%d step %d is %v after releasing d:%s", idx + 1, i, tr.st[i], cr_runs(&tr))
		}
		testing.expectf(t, tr.st[30 + RISING_FRAMES] == .Walk_F, "P%d after Rising %v:%s", idx + 1, tr.st[30 + RISING_FRAMES], cr_runs(&tr))
		// nothing moved while the key was d only
		testing.expect_value(t, tr.p[19].x, tr.p[10].x)
	}
}

// d/b is Crouch_Block and NEVER moves backward (blocking replaces back movement while crouching).
@(test)
test_crouch_happy_d_b_blocks_and_does_not_move_back :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for pre in ([?]Input{{}, BACK, FWD, KD}) {
			s := cr_init()
			b: Segs
			sg(&b, pre, 15)
			sg(&b, DB, 90)
			tr: Cr_Tr
			cr_play(&s, idx, &b, &tr)
			w := fmt.tprintf("P%d after %v", idx + 1, pre)
			testing.expectf(t, tr.st[15] == .Crouch_Block, "%s: d/b gave %v", w, tr.st[15])
			for i in 15 ..< 105 {
				testing.expectf(t, tr.st[i] == .Crouch_Block, "%s step %d is %v", w, i, tr.st[i])
				testing.expectf(t, tr.p[i] == tr.p[15], "%s step %d: position changed while d/b was held", w, i)
			}
		}
	}
}

// A crouch walk never drifts backward either: d/b held from a crouch walk stops the very step it is pressed.
@(test)
test_crouch_happy_d_f_to_d_b_stops_at_once :: proc(t: ^testing.T) {
	s := cr_init()
	b: Segs
	sg(&b, DF, 20)
	sg(&b, DB, 20)
	tr: Cr_Tr
	cr_play(&s, 0, &b, &tr)
	testing.expect_value(t, tr.st[20], Fighter_State.Crouch_Block)
	for i in 20 ..< 40 {
		testing.expect_value(t, tr.p[i], tr.p[19])
	}
}

// ---------------------------------------------------------------- HAPPY: crouch dash (f, n, d, d/f)

// The motion at several speeds (press-to-press span 3 .. CROUCH_DASH_WINDOW): Crouch_Dash on the d/f step,
// CROUCH_DASH_FRAMES long, CROUCH_DASH_SPEED per frame, then Crouch_Walk (d/f still held) with no dead frame.
@(test)
test_crouch_happy_motion_starts_the_dash_then_walks_on :: proc(t: ^testing.T) {
	Case :: struct {
		a, b, c: int,
	}
	cases := [?]Case{{1, 1, 1}, {2, 2, 2}, {3, 1, 2}, {1, 1, 10}, {8, 1, 3}, {1, 10, 1}, {4, 4, 4}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := cr_init()
			start := s.fighters[idx].pos
			b := cr_motion(c.a, c.b, c.c)
			tr: Cr_Tr
			cr_play(&s, idx, &b, &tr)
			E := c.a + c.b + c.c // the d/f step
			w := fmt.tprintf("P%d f%d n%d d%d", idx + 1, c.a, c.b, c.c)
			testing.expectf(t, tr.st[E] == .Crouch_Dash && tr.sf[E] == 0, "%s: step %d is %v:%s", w, E, tr.st[E], cr_runs(&tr))
			testing.expectf(t, cr_first(&tr, .Crouch_Dash) == E, "%s: dash started early (step %d)", w, cr_first(&tr, .Crouch_Dash))
			for i in E ..< E + CROUCH_DASH_FRAMES {
				testing.expectf(t, tr.st[i] == .Crouch_Dash, "%s step %d is %v", w, i, tr.st[i])
				testing.expectf(t, cr_adv(&tr, idx, i, start) == CROUCH_DASH_SPEED, "%s step %d advanced %d", w, i, cr_adv(&tr, idx, i, start))
			}
			// no dead frame: the walk takes over on the step after the last dash frame and moves at once
			N := E + CROUCH_DASH_FRAMES
			testing.expectf(t, tr.st[N] == .Crouch_Walk && tr.sf[N] == 0, "%s: after the dash %v", w, tr.st[N])
			testing.expect_value(t, cr_adv(&tr, idx, N, start), Fixed(CROUCH_WALK_SPEED))
			testing.expect_value(t, cr_adv(&tr, idx, N + 10, start), Fixed(CROUCH_WALK_SPEED))
			_, _, y0, y1 := hurt_volume(&s.fighters[idx])
			testing.expect_value(t, y1 - y0, Fixed(HURT_CROUCH_H))
		}
	}
	testing.expect(t, CROUCH_DASH_SPEED < DASH_SPEED && CROUCH_DASH_SPEED > WALK_F_SPEED)
}

// The dash keeps the crouch hurt volume on every frame (it crushes highs) and is a plain Crouch for blocking.
@(test)
test_crouch_happy_dash_keeps_the_crouch_hurt_volume_and_blocks_nothing :: proc(t: ^testing.T) {
	s := cr_init()
	b := cr_motion(2, 2, 2, DF, 1)
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {step(&s, {g.inp, {}})}
	}
	f := &s.fighters[0]
	testing.expect_value(t, f.state, Fighter_State.Crouch_Dash)
	for _ in 0 ..< CROUCH_DASH_FRAMES {
		_, _, y0, y1 := hurt_volume(f)
		testing.expect_value(t, y1 - y0, Fixed(HURT_CROUCH_H))
		testing.expect_value(t, guard_kind(f), Guard_Kind.None)
		step(&s, {DF, {}})
	}
	testing.expect_value(t, f.state, Fighter_State.Crouch_Walk)
	testing.expect_value(t, guard_kind(f), Guard_Kind.None)
}

// How the dash ends depends on what is held on its last frame.
@(test)
test_crouch_happy_dash_end_follows_the_held_keys :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		tail: Input,
		want: Fighter_State, // state on the step after the last dash frame
	}
	cases := [?]Case{{"d/f", DF, .Crouch_Walk}, {"d", KD, .Crouch}, {"d/b", DB, .Crouch_Block}, {"nothing (d released)", {}, .Rising}}
	for c in cases {
		for idx in 0 ..< 2 {
			s := cr_init()
			b := cr_motion(2, 2, 2, DF, CROUCH_DASH_FRAMES) // d/f held through the dash...
			sg(&b, c.tail, 20) // ...then the tail (decided on the step after the last dash frame)
			tr: Cr_Tr
			cr_play(&s, idx, &b, &tr)
			N := 6 + CROUCH_DASH_FRAMES
			testing.expectf(t, tr.st[N - 1] == .Crouch_Dash && tr.st[N] == c.want, "P%d %s: step %d is %v, want %v:%s", idx + 1, c.name, N, tr.st[N], c.want, cr_runs(&tr))
		}
	}
}

// d, f pressed in the "wrong" mix never matters: the dash fires only for the full motion; d/f without it is the plain crouch walk.
@(test)
test_crouch_happy_motion_does_not_start_other_moves :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := cr_init()
		b := cr_motion(2, 2, 2)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		for bad in ([?]Fighter_State{.Dash_F, .Run, .Sidestep, .Sidewalk, .Backdash, .Pre_Jump, .Jump, .Attack, .Crouch_Block}) {
			testing.expectf(t, cr_first(&tr, bad) < 0, "P%d: the motion produced %v:%s", idx + 1, bad, cr_runs(&tr))
		}
	}
}

// ---------------------------------------------------------------- SAD: near misses never dash

@(test)
test_crouch_sad_near_misses_do_not_dash :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		b:    Segs,
	}
	mk :: proc(parts: ..Seg) -> (b: Segs) {
		for p in parts {sg(&b, p.inp, p.n)}
		sg(&b, DF, 40)
		return
	}
	cases := [?]Case {
		{"f, d, d/f (no neutral)", mk({FWD, 2}, {KD, 2})},
		{"d, d/f (no f)", mk({{}, 2}, {KD, 2})},
		{"n, d, d/f (no f at all)", mk({{}, 3}, {KD, 3})},
		{"f, n, d/f chord (no d step)", mk({FWD, 2}, {{}, 2})},
		{"f, n, d, n, d/f (d released)", mk({FWD, 2}, {{}, 2}, {KD, 2}, {{}, 2})},
		{"f, n, d, f (d released, f alone)", mk({FWD, 2}, {{}, 2}, {KD, 2}, {FWD, 2}, {{}, 2})},
		{"f held, d added (d/f by a d press)", mk({FWD, 6})},
		{"f, n, u, d, d/f (up in the middle)", mk({FWD, 2}, {{}, 2}, {KU, 1}, {KD, 2})},
		{"f, n, d+u, d/f (d+u is neutral: no d step; ADR 0018)", mk({FWD, 2}, {{}, 2}, {{.Up, .Down}, 2})},
		{"f, b, d, d/f (b is not neutral)", mk({FWD, 2}, {BACK, 2}, {KD, 2})},
		{"f, n, d(1), d/f too slow (13 f)", mk({FWD, 4}, {{}, 4}, {KD, 5})},
		{"f held 10, n, d, d/f (slow)", mk({FWD, 10}, {{}, 2}, {KD, 2})},
		{"d/f, n, d/f (already walking)", mk({DF, 3}, {{}, 2})},
	}
	for c in cases {
		for idx in 0 ..< 2 {
			s := cr_init()
			cc := c
			tr: Cr_Tr
			cr_play(&s, idx, &cc.b, &tr)
			testing.expectf(t, cr_first(&tr, .Crouch_Dash) < 0, "P%d %s: dashed:%s", idx + 1, c.name, cr_runs(&tr))
			testing.expectf(t, check_invariants(&s, -1) == "", "P%d %s: %s", idx + 1, c.name, check_invariants(&s, -1))
		}
	}
}

// The window: f press to d/f is at most CROUCH_DASH_WINDOW steps (inclusive); one more and it is a plain crouch walk.
@(test)
test_crouch_sad_window_boundary :: proc(t: ^testing.T) {
	for span in 3 ..= CROUCH_DASH_WINDOW + 3 {
		for idx in 0 ..< 2 {
			s := cr_init()
			a := 1
			c := 1
			b := cr_motion(a, span - a - c, c)
			tr: Cr_Tr
			cr_play(&s, idx, &b, &tr)
			dashed := cr_first(&tr, .Crouch_Dash) >= 0
			testing.expectf(t, dashed == (span <= CROUCH_DASH_WINDOW), "P%d span %d: dashed=%v", idx + 1, span, dashed)
			testing.expectf(t, cr_first(&tr, .Crouch_Walk) >= 0 || dashed, "P%d span %d: no walk either:%s", idx + 1, span, cr_runs(&tr))
		}
	}
}

// Only a fighter that can act starts it: no dash from a state that is locked (the motion is simply read as inputs).
@(test)
test_crouch_sad_no_dash_out_of_locked_states :: proc(t: ^testing.T) {
	locked := [?]Fighter_State{.Rising, .Guard, .Backdash, .Hit_Stun, .Block_Stun, .Wake_Stand, .Pre_Jump}
	for st in locked {
		s := cr_init()
		f := &s.fighters[0]
		enter_state(f, st)
		f.state_frame = -50
		if st == .Hit_Stun || st == .Block_Stun {f.stun_len = 100}
		if st == .Wake_Stand {
			f.kd_orient = i32(Fighter_State.FUFA)
			f.kd_stay = 30
		}
		b := cr_motion(2, 2, 2, DF, 10)
		for g in b.a[:b.n] {
			for _ in 0 ..< g.n {
				step(&s, {g.inp, {}})
				testing.expectf(t, s.fighters[0].state != .Crouch_Dash, "%v: dashed out of a locked state", st)
			}
		}
	}
}

// A buffered attack press beats the dash (attack_start is the top ground rule).
@(test)
test_crouch_sad_attack_press_beats_the_dash :: proc(t: ^testing.T) {
	s := cr_init()
	b: Segs
	sg(&b, FWD, 2)
	sg(&b, {}, 2)
	sg(&b, KD, 2)
	sg(&b, Input{.Down, .Right, .B1}, 1)
	tr: Cr_Tr
	cr_play(&s, 0, &b, &tr)
	testing.expect_value(t, tr.st[6], Fighter_State.Attack)
	testing.expect(t, cr_first(&tr, .Crouch_Dash) < 0)
}

// ---------------------------------------------------------------- INTEGRATION: other inputs are untouched

@(test)
test_crouch_integ_f_f_d_d_and_u_u_still_work :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		// f,f -> Dash_F
		s := cr_init()
		b: Segs
		sg(&b, FWD)
		sg(&b, {})
		sg(&b, FWD, 3)
		sg(&b, {}, 30)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		testing.expect_value(t, tr.st[2], Fighter_State.Dash_F)
		testing.expect(t, cr_first(&tr, .Crouch_Dash) < 0)
		// d,d -> Sidestep
		s = cr_init()
		b = {}
		sg(&b, KD)
		sg(&b, {})
		sg(&b, KD, 2)
		sg(&b, {}, 30)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expect_value(t, tr.st[2], Fighter_State.Sidestep)
		testing.expect(t, cr_first(&tr, .Crouch_Dash) < 0)
		// u,u -> Sidestep
		s = cr_init()
		b = {}
		sg(&b, KU)
		sg(&b, {})
		sg(&b, KU, 2)
		sg(&b, {}, 30)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expect(t, cr_first(&tr, .Sidestep) >= 0 && cr_first(&tr, .Crouch_Dash) < 0)
		// f, n, d, d: the second d is a d,d sidestep, not a crouch dash
		s = cr_init()
		b = {}
		sg(&b, FWD, 2)
		sg(&b, {}, 2)
		sg(&b, KD, 1)
		sg(&b, {}, 1)
		sg(&b, KD, 2)
		sg(&b, {}, 30)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expectf(t, cr_first(&tr, .Sidestep) >= 0 && cr_first(&tr, .Crouch_Dash) < 0, "f,n,d,d:%s", cr_runs(&tr))
		// f, f then n, d, d/f: the f,f is a dash and the rest of the motion is read from a fighter that is not free
		s = cr_init()
		b = {}
		sg(&b, FWD)
		sg(&b, {})
		sg(&b, FWD)
		sg(&b, {}, 2)
		sg(&b, KD, 2)
		sg(&b, DF, 40)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expect_value(t, tr.st[2], Fighter_State.Dash_F)
		testing.expectf(t, check_invariants(&s, -1) == "", "%s", check_invariants(&s, -1))
	}
}

// The tap tracker does not see an f,f in f, n, d, d/f (a d press in between voids the pair): no Dash_F, ever.
@(test)
test_crouch_integ_the_motion_leaves_no_f_f_tap_behind :: proc(t: ^testing.T) {
	s := cr_init()
	b := cr_motion(1, 1, 1, DF, 1)
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {step(&s, {g.inp, {}})}
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Dash)
	testing.expect_value(t, s.fighters[0].tap_dir, i32(TAP_FWD)) // the d/f press is only a FIRST tap
}

// Crouch walking never starts a dash by tapping f (f,f needs a standing fighter); Up + Down cancel (no jump), attacks start.
@(test)
test_crouch_integ_crouch_walk_does_not_dash_and_can_jump_or_attack :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := cr_init()
		b: Segs
		sg(&b, KD, 20)
		sg(&b, DF)
		sg(&b, KD)
		sg(&b, DF)
		sg(&b, KD)
		sg(&b, DF, 3)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		testing.expect(t, cr_first(&tr, .Dash_F) < 0)
		// Up + Down cancel (SOCD), so a crouch walk can never jump: the crouch simply ends
		s = cr_init()
		b = {}
		sg(&b, DF, 10)
		sg(&b, Input{.Down, .Right, .Up}, 1)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expect(t, cr_first(&tr, .Pre_Jump) < 0 && cr_first(&tr, .Jump) < 0)
		// an attack from a crouch walk starts the move
		s = cr_init()
		b = {}
		sg(&b, DF, 10)
		sg(&b, Input{.Down, .Right, .B1}, 1)
		tr = {}
		cr_play(&s, idx, &b, &tr)
		testing.expect_value(t, tr.st[10], Fighter_State.Attack)
	}
}

// ---------------------------------------------------------------- INTEGRATION: bodies, facing, combat

// Pushbox: a crouch walk shoves like Walk_F (85 / 15), the dash separates symmetrically; nothing ends inside 0.90 m.
@(test)
test_crouch_integ_pushbox_and_body_push :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := cr_init(FIXED_ONE * 11 / 10)
		o0 := s.fighters[1 - idx].pos
		b: Segs
		sg(&b, DF, 90)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		testing.expectf(t, dist(&s) >= Fixed(PUSHBOX_MIN_DIST) - 64, "P%d crouch walk: dist %d", idx + 1, dist(&s))
		moved := abs(i64(s.fighters[1 - idx].pos.x - o0.x))
		testing.expectf(t, moved > i64(FIXED_ONE / 2), "P%d crouch walk did not shove the opponent (%d)", idx + 1, moved)
		// dash into a close opponent
		s = cr_init(FIXED_ONE * 14 / 10)
		o0 = s.fighters[1 - idx].pos
		bd := cr_motion(1, 1, 1, DF, 1)
		tr = {}
		cr_play(&s, idx, &bd, &tr)
		for i in 0 ..< CROUCH_DASH_FRAMES {
			wk_step(&s, idx, DF)
			testing.expectf(t, dist(&s) >= Fixed(PUSHBOX_MIN_DIST) - 64, "P%d dash step %d: dist %d inside the pushbox", idx + 1, i, dist(&s))
		}
		testing.expect(t, s.fighters[1 - idx].pos != o0, "the symmetric dash push moves both fighters")
	}
}

// Both are forward-moving states: the facing snaps to the opponent every step (like Walk_F); a plain Crouch does not.
@(test)
test_crouch_integ_facing_snaps_to_the_opponent :: proc(t: ^testing.T) {
	stale := Vec2{FIXED_ONE * 866 / 1000, FIXED_ONE / 2} // a sane unit vector, 30 degrees off
	for idx in 0 ..< 2 {
		// Crouch_Walk
		s := cr_init(FIXED_ONE * 3)
		b: Segs
		sg(&b, KD, 20)
		tr: Cr_Tr
		cr_play(&s, idx, &b, &tr)
		s.fighters[idx].face = idx == 0 ? stale : vec2_neg(stale)
		wk_step(&s, idx, KD)
		testing.expect(t, s.fighters[idx].face != (idx == 0 ? Vec2{FIXED_ONE, 0} : Vec2{fixed_neg(FIXED_ONE), 0}), "an idle crouch must keep its facing")
		wk_step(&s, idx, DF)
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Crouch_Walk)
		want := Vec2{FIXED_ONE, 0}
		testing.expect_value(t, s.fighters[idx].face, idx == 0 ? want : vec2_neg(want))
		// Crouch_Dash: stale facing before the d/f step
		s = cr_init(FIXED_ONE * 3)
		bm := cr_motion(2, 2, 2, DF, 0)
		tr = {}
		cr_play(&s, idx, &bm, &tr)
		// the motion's last step was d (c=2): redo with the stale facing set just before d/f
		s = cr_init(FIXED_ONE * 3)
		bm2 := cr_motion(2, 2, 2, DF, 0)
		n := 0
		for g in bm2.a[:bm2.n] {
			for _ in 0 ..< g.n {
				if n == 5 {s.fighters[idx].face = idx == 0 ? stale : vec2_neg(stale)}
				wk_step(&s, idx, g.inp)
				n += 1
			}
		}
		wk_step(&s, idx, DF)
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Crouch_Dash)
		testing.expect_value(t, s.fighters[idx].face, idx == 0 ? want : vec2_neg(want))
	}
}

// Crouching and walking forward is a plain Crouch for blocking: a Low connects, d/b blocks it.
@(test)
test_crouch_integ_crouch_walk_does_not_block_a_low :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		for st in ([?]Fighter_State{.Crouch_Walk, .Crouch_Dash}) {
			s: Game_State
			duel_init(&s)
			d := &s.fighters[idx]
			enter_state(d, st)
			inject_attack(&s.fighters[1 - idx], ROW_LOW) // Low
			step(&s, {})
			testing.expectf(t, Hit_Kind(s.fighters[1 - idx].out_kind) == .Hit, "P%d %v vs Low: %v, want Hit", idx + 1, st, Hit_Kind(s.fighters[1 - idx].out_kind))
			testing.expect_value(t, d.state, Fighter_State.Hit_Stun) // not a lockout: the hit interrupts it
		}
		// the d/b contrast: a Crouch_Block blocks the same Low
		s: Game_State
		duel_init(&s)
		enter_state(&s.fighters[idx], .Crouch_Block)
		inject_attack(&s.fighters[1 - idx], ROW_LOW)
		in2: [2]Input
		in2[idx] = idx == 0 ? DB : mirror(DB)
		step(&s, in2)
		testing.expect_value(t, Hit_Kind(s.fighters[1 - idx].out_kind), Hit_Kind.Blocked)
	}
}

// ---------------------------------------------------------------- POISON (hostile fields)

// Garbage in the 16-frame ring (junk bits, every pattern) cannot crash the reader, it does not change the fighter
// and answers the same twice.
@(test)
test_crouch_poison_corrupted_history_ring :: proc(t: ^testing.T) {
	r := rng_seed(777)
	hits := 0
	for _ in 0 ..< 20000 {
		f: Fighter
		for &h in f.input_hist {h = u16(su_rand(&r))}
		f.hist_n = i32(su_rand(&r)) // any value, also negative
		before := f
		for idx in 0 ..< 2 {
			a := crouch_dash_input(&f, idx)
			b := crouch_dash_input(&f, idx)
			testing.expect_value(t, a, b)
			if a {hits += 1}
		}
		testing.expect(t, f == before, "crouch_dash_input mutated the fighter")
	}
	// and the real motion IS recognised through the same reader (sanity: the test is not vacuous)
	s := cr_init()
	b := cr_motion(2, 2, 2, DF, 0)
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {step(&s, {g.inp, {}})}
	}
	step(&s, {DF, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Dash)
	_ = hits
}

// Hostile counters in the two new states: nothing sticks, nothing overflows, chain data is wiped.
@(test)
test_crouch_poison_hostile_fields_in_the_new_states :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Crouch_Walk, .Crouch_Dash}) {
		for k in 0 ..< 8 {
			s := cr_init(FIXED_ONE * 2)
			f := &s.fighters[0]
			enter_state(f, st)
			switch k {
			case 0:
				f.state_frame = max(i32)
			case 1:
				f.state_frame = min(i32)
			case 2:
				f.kd_stay, f.kd_orient = 77, i32(Fighter_State.FUFA)
			case 3:
				f.hist_n = max(i32)
			case 4:
				f.pos = {FIXED_MAX, FIXED_MIN}
			case 5:
				f.face = {}
			case 6:
				f.cancel_mark, f.cancel_n, f.last_cancel = max(i32), min(i32), max(i32)
			case 7:
				f.hold_age, f.side_chain, f.down_held, f.tap_timer = 99, 99, 99, 99
			}
			for i in 0 ..< 120 {
				step(&s, {i % 3 == 0 ? KD : DF, {}})
				if msg := check_invariants(&s, -1); msg != "" && k != 4 {
					testing.expectf(t, false, "%v poison %d: %s at step %d", st, k, msg, i)
					return
				}
			}
			testing.expect_value(t, s.fighters[0].kd_stay, i32(0))
			testing.expect_value(t, s.fighters[0].kd_orient, i32(0))
		}
	}
}

// ---------------------------------------------------------------- ZERO / ABSENCE

@(test)
test_crouch_zero_value_fighter_and_stacked_bodies :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Crouch_Walk, .Crouch_Dash}) {
		for inp in ([?]Input{{}, DF, KD, DB}) {
			s: Game_State
			init(&s)
			s.fighters[0] = {}
			s.fighters[1] = {}
			s.fighters[0].state = st
			s.fighters[1].state = st
			for i in 0 ..< 80 {
				step(&s, {inp, mirror(inp)})
				if msg := check_invariants(&s, -1); msg != "" {
					testing.expectf(t, false, "%v %v: %s at %d", st, inp, msg, i)
					return
				}
			}
		}
	}
	// nothing held: a dash plays its full length, then the fighter rises
	s := cr_init()
	b := cr_motion(2, 2, 2, DF, 1)
	sg(&b, {}, 40)
	tr: Cr_Tr
	cr_play(&s, 0, &b, &tr)
	E := 6
	for i in E ..< E + CROUCH_DASH_FRAMES {
		testing.expect_value(t, tr.st[i], Fighter_State.Crouch_Dash)
	}
	testing.expect_value(t, tr.st[E + CROUCH_DASH_FRAMES], Fighter_State.Rising)
}

// ---------------------------------------------------------------- SYNC / ROLLBACK

@(test)
test_crouch_sync_rollback_through_the_motion_and_the_dash :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		b := cr_motion(3, 2, 3, DF, 12)
		sg(&b, KD, 6)
		sg(&b, DB, 6)
		sg(&b, DF, 6)
		inputs: [64]Input
		n := 0
		for g in b.a[:b.n] {
			for _ in 0 ..< g.n {
				if n < len(inputs) {
					inputs[n] = g.inp
					n += 1
				}
			}
		}
		s := cr_init(FIXED_ONE * 3)
		snaps := make([]Game_State, len(inputs) + 1, context.temp_allocator)
		snaps[0] = s
		for i in 0 ..< len(inputs) {
			wk_step(&s, idx, inputs[i])
			snaps[i + 1] = s
		}
		final := state_hash(&s)
		for at in 0 ..< len(inputs) {
			w := snaps[at]
			for i in at ..< len(inputs) {
				wk_step(&w, idx, inputs[i])
			}
			testing.expectf(t, state_hash(&w) == final, "P%d: restore at step %d diverged", idx + 1, at)
		}
	}
}

// P1 and P2 are exact mirrors for every crouch input; two runs agree byte for byte.
@(test)
test_crouch_sync_mirror_and_replay :: proc(t: ^testing.T) {
	scripts := [?]Segs{cr_motion(2, 2, 2), cr_motion(1, 1, 1, DB), cr_motion(3, 3, 3, KD)}
	for sc in scripts {
		a, b, c := cr_init(FIXED_ONE * 3), cr_init(FIXED_ONE * 3), cr_init(FIXED_ONE * 3)
		x := sc
		ta, tb, tc: Cr_Tr
		cr_play(&a, 0, &x, &ta)
		cr_play(&b, 0, &x, &tb)
		cr_play(&c, 1, &x, &tc)
		testing.expect_value(t, state_hash(&a), state_hash(&b))
		for i in 0 ..< ta.n {
			testing.expectf(t, ta.st[i] == tc.st[i] && ta.sf[i] == tc.sf[i], "step %d: P1 %v/%d vs P2 %v/%d", i, ta.st[i], ta.sf[i], tc.st[i], tc.sf[i])
			testing.expect_value(t, ta.p[i].x, fixed_neg(tc.p[i].x))
		}
	}
}

// ---------------------------------------------------------------- CHAOS

// A fuzzer that loves the motion: crouch dash patterns with random jitter and near misses mixed with random holds,
// d/f / d/b holds and attacks.
cr_fuzz :: proc(w: ^Wk_Fuzz, r: ^Rng) -> (in2: [2]Input) {
	for k in 0 ..< 2 {
		if w.i[k] >= w.n[k] {
			w.i[k], w.n[k] = 0, 0
			fwd: Input = k == 0 ? Input{.Right} : Input{.Left}
			back: Input = k == 0 ? Input{.Left} : Input{.Right}
			df := fwd + Input{.Down}
			db := back + Input{.Down}
			switch su_below(r, 12) {
			case 0 ..< 4: // the motion, jittered (sometimes too slow / missing a step)
				wk_fz_push(w, k, fwd, 1 + su_below(r, 4))
				if su_chance(r, 90) {wk_fz_push(w, k, {}, 1 + su_below(r, 4))}
				wk_fz_push(w, k, {.Down}, 1 + su_below(r, 5))
				wk_fz_push(w, k, df, 1 + su_below(r, 30))
			case 4 ..< 6:
				wk_fz_push(w, k, df, 1 + su_below(r, 40))
			case 6:
				wk_fz_push(w, k, db, 1 + su_below(r, 40))
			case 7:
				wk_fz_push(w, k, {.Down}, 1 + su_below(r, 20))
			case 8:
				wk_fz_push(w, k, {.B1})
			case 9:
				wk_fz_push(w, k, df + Input{.B3})
			case 10:
				wk_fz_push(w, k, {.Up})
			case:
				wk_fz_push(w, k, {}, 1 + su_below(r, 6))
			}
		}
		in2[k] = w.q[k][w.i[k]]
		w.i[k] += 1
	}
	return
}

@(test)
test_crouch_chaos_invariants_and_both_states_reached :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	for sd in 0 ..< chaos_seeds() {
		seed := u64(16000 + sd)
		r := rng_seed(seed)
		fz: Wk_Fuzz
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			step(&s, cr_fuzz(&fz, &r))
			seen += {s.fighters[0].state, s.fighters[1].state}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	testing.expectf(t, seen >= {.Crouch_Walk, .Crouch_Dash}, "crouch fuzz never reached %v", bit_set[Fighter_State]{.Crouch_Walk, .Crouch_Dash} - seen)
}

@(test)
test_crouch_chaos_mirror_symmetry :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(16500 + sd)
		r := rng_seed(seed)
		fz: Wk_Fuzz
		a, b: Game_State
		init(&a)
		init(&b)
		for i in 0 ..< CHAOS_SEG {
			in2 := cr_fuzz(&fz, &r)
			step(&a, in2)
			step(&b, {mirror(in2[1]), mirror(in2[0])})
			for k in 0 ..< 2 {
				fa, fb := &a.fighters[k], &b.fighters[1 - k]
				if fa.state != fb.state || fa.state_frame != fb.state_frame || fa.pos.x != fixed_neg(fb.pos.x) || fa.pos.z != fb.pos.z {
					su_fail(t, "mirror broke", seed, i, &a)
					return
				}
			}
		}
	}
}
