package sim_tests

// CATEGORY: KD. The knockdown loop (ADR 0009, docs/systems/grounded.md): Air_Hit -> Kd_Bounce ->
// FUFA / FDFT / FUFT / FDFA -> Wake_Stand -> Neutral. Happy / sad / poison / zero / chaos / sync tests
// of the loop all carry the `test_kd_` prefix so one command runs them: make test-cat CAT=kd

import "core:fmt"
import "core:testing"

// Loop length of a ground knockdown, from the hit step (Air_Hit state_frame 0) to the first Neutral step.
KD_AIR_FRAMES :: 23 // hit step + 22 integrated steps (y returns to exactly 0 on the 23rd step)
KD_LOOP_FRAMES :: KD_AIR_FRAMES + KD_BOUNCE_FRAMES + GROUNDED_MAX_FRAMES + WAKE_STAND_FRAMES
// Same for force_knockdown (debug harness): the stay-down cap is KD_STAY_DEBUG_FRAMES.
KD_FORCED_LOOP_FRAMES :: KD_AIR_FRAMES + KD_BOUNCE_FRAMES + KD_STAY_DEBUG_FRAMES + WAKE_STAND_FRAMES

// Puts `f` into knockdown-loop state `st` the way the sim would have (orientation stored consistently).
kd_put :: proc(f: ^Fighter, st: Fighter_State, orient := Fighter_State.FUFT) {
	enter_state(f, st)
	f.kd_orient = i32(is_grounded_state(st) ? st : orient)
	f.kd_stay = GROUNDED_MAX_FRAMES
}

// P1 swings the Absolute at P2 (1.2 m apart, P2 idle): returns the state right after the hit step.
kd_duel_hit :: proc(s: ^Game_State) {
	duel_init(s)
	inject_attack(&s.fighters[0], ROW_ABS)
	step(s, {{}, {}})
}

// Steps until fighter `idx` is out of the loop again (max 800); records its state after every step.
Kd_Trace :: struct {
	st: [800]Fighter_State,
	n:  int,
}

kd_follow :: proc(s: ^Game_State, idx: int, tr: ^Kd_Trace, inp: [2]Input = {}) {
	tr.st[0] = s.fighters[idx].state
	tr.n = 1
	for tr.n < len(tr.st) {
		step(s, inp)
		if msg := check_invariants(s, -1); msg != "" {
			fmt.eprintln("invariant", msg, "at trace step", tr.n)
			tr.st[tr.n] = Fighter_State(-1)
			tr.n += 1
			return
		}
		tr.st[tr.n] = s.fighters[idx].state
		tr.n += 1
		if !is_knockdown_state(s.fighters[idx].state) {return} // out of the loop (Neutral, or Crouch if Down is held)
	}
}

kd_count :: proc(tr: ^Kd_Trace, st: Fighter_State) -> (n: int) {
	for i in 0 ..< tr.n {
		if tr.st[i] == st {n += 1}
	}
	return
}

// ---- HAPPY: the full loop with exact frame counts ----

@(test)
test_kd_happy_absolute_standing_full_loop :: proc(t: ^testing.T) {
	s: Game_State
	kd_duel_hit(&s)
	d := &s.fighters[1]
	testing.expect_value(t, d.state, Fighter_State.Air_Hit)
	testing.expect_value(t, d.state_frame, 0)
	testing.expect_value(t, d.kd_orient, i32(Fighter_State.FUFT))
	testing.expect_value(t, s.fighters[0].out_kind, i32(Hit_Kind.Hit))
	tr: Kd_Trace
	kd_follow(&s, 1, &tr)
	testing.expect_value(t, kd_count(&tr, .Air_Hit), KD_AIR_FRAMES)
	testing.expect_value(t, kd_count(&tr, .Kd_Bounce), KD_BOUNCE_FRAMES)
	testing.expect_value(t, kd_count(&tr, .FUFT), GROUNDED_MAX_FRAMES)
	testing.expect_value(t, kd_count(&tr, .Wake_Stand), WAKE_STAND_FRAMES)
	testing.expect_value(t, kd_count(&tr, .Neutral), 1)
	testing.expect_value(t, tr.n, KD_LOOP_FRAMES + 1)
	// order: Air_Hit x23, Kd_Bounce x7, FUFT x60, Wake_Stand x16, Neutral
	want := [?]struct {
		st: Fighter_State,
		n:  int,
	}{{.Air_Hit, KD_AIR_FRAMES}, {.Kd_Bounce, KD_BOUNCE_FRAMES}, {.FUFT, GROUNDED_MAX_FRAMES}, {.Wake_Stand, WAKE_STAND_FRAMES}, {.Neutral, 1}}
	i := 0
	for w in want {
		for _ in 0 ..< w.n {
			testing.expectf(t, tr.st[i] == w.st, "trace[%d] = %v, want %v", i, tr.st[i], w.st)
			i += 1
		}
	}
	testing.expect_value(t, d.kd_orient, i32(0))
	testing.expect_value(t, d.y, Fixed(0))
}

// The arc numbers documented in grounded.md: 23 f in the air, apex ~0.42 m, knockback 22 x 0.028 m = 0.616 m.
@(test)
test_kd_happy_arc_numbers :: proc(t: ^testing.T) {
	s: Game_State
	kd_duel_hit(&s)
	d := &s.fighters[1]
	x0 := d.pos.x
	apex := Fixed(0)
	air := 1
	for d.state == .Air_Hit {
		step(&s, {})
		apex = max(apex, d.y)
		if d.state == .Air_Hit {air += 1}
	}
	testing.expect_value(t, air, KD_AIR_FRAMES)
	testing.expect_value(t, d.state, Fighter_State.Kd_Bounce)
	testing.expect_value(t, d.state_frame, 0)
	testing.expect_value(t, d.y, Fixed(0))
	testing.expectf(t, apex >= FIXED_ONE * 3 / 10 && apex <= FIXED_ONE / 2, "apex %d", apex)
	testing.expect_value(t, apex, GRAVITY * 66)
	knock := d.pos.x - x0
	testing.expect_value(t, knock, Fixed(22 * (AIR_HIT_KNOCK_SPEED)))
	testing.expectf(t, knock >= FIXED_ONE / 2 && knock <= FIXED_ONE * 8 / 10, "knockback %d", knock)
	testing.expect_value(t, d.pos.z, Fixed(0))
	// settled flat in place: nothing moves while grounded, bounce included
	x1 := d.pos.x
	run(&s, {}, {}, KD_BOUNCE_FRAMES + GROUNDED_MAX_FRAMES - 2)
	testing.expect_value(t, d.pos.x, x1)
	testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(GAP_STD / 2)) // the attacker is not pushed
}

@(test)
test_kd_happy_crouching_defender :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	enter_state(&s.fighters[1], .Crouch)
	inject_attack(&s.fighters[0], ROW_ABS)
	step(&s, {{}, {.Down}})
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Air_Hit)
	tr: Kd_Trace
	kd_follow(&s, 1, &tr, {{}, {}}) // (Down held on the ground is Wake_Crouch since ADR 0010: wake tests)
	testing.expect_value(t, tr.n, KD_LOOP_FRAMES + 1)
	testing.expect_value(t, kd_count(&tr, .FUFT), GROUNDED_MAX_FRAMES)
}

@(test)
test_kd_happy_airborne_defender :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	d := &s.fighters[1]
	d.state = .Jump
	d.y = FIXED_ONE / 4
	d.vy = 0
	d.jump_d = {FIXED_ONE / 50, 0}
	inject_attack(&s.fighters[0], ROW_ABS)
	step(&s, {{}, {}})
	testing.expect_value(t, d.state, Fighter_State.Air_Hit)
	testing.expect_value(t, d.y, FIXED_ONE / 4) // the arc starts at the current height
	testing.expect_value(t, d.vy, Fixed(AIR_HIT_VY))
	testing.expect_value(t, d.jump_d, Vec2{AIR_HIT_KNOCK_SPEED, 0}) // the old jump velocity is replaced
	tr: Kd_Trace
	kd_follow(&s, 1, &tr)
	testing.expect(t, kd_count(&tr, .Air_Hit) > KD_AIR_FRAMES, "starts higher, flies longer")
	testing.expect_value(t, kd_count(&tr, .Kd_Bounce), KD_BOUNCE_FRAMES)
	testing.expect_value(t, kd_count(&tr, .FUFT), GROUNDED_MAX_FRAMES)
	testing.expect_value(t, kd_count(&tr, .Wake_Stand), WAKE_STAND_FRAMES)
	testing.expect_value(t, d.y, Fixed(0))
}

// A non-knockdown attack on an airborne fighter is still record-only (juggle stays backlog).
@(test)
test_kd_happy_other_attacks_keep_old_air_behaviour :: proc(t: ^testing.T) {
	for atk in ([?]i32{1, 9}) {
		s: Game_State
		duel_init(&s)
		d := &s.fighters[1]
		d.state = .Jump
		d.y = FIXED_ONE / 4
		inject_attack(&s.fighters[0], atk)
		step(&s, {{}, {}})
		testing.expect_value(t, s.fighters[0].out_kind, i32(Hit_Kind.Hit))
		testing.expect_value(t, d.state, Fighter_State.Jump)
	}
}

@(test)
test_kd_happy_states_have_the_documented_constants :: proc(t: ^testing.T) {
	testing.expect(t, KD_BOUNCE_FRAMES >= 6 && KD_BOUNCE_FRAMES <= 8)
	testing.expect_value(t, GROUNDED_MAX_FRAMES, 60)
	testing.expect(t, WAKE_STAND_FRAMES >= 14 && WAKE_STAND_FRAMES <= 18)
	testing.expect_value(t, HURT_GROUND_H, FIXED_ONE * 3 / 10)
	row := attack_row(ROW_ABS)
	testing.expect(t, row.knockdown && row.orient == .FUFT, "Absolute knocks down, default FUFT")
	for r in ATTACKS {
		testing.expectf(t, (r.id == ROW_ABS) == r.knockdown, "%s: only the Absolute knocks down", r.name)
	}
	testing.expect(t, is_grounded_state(attack_row(ROW_ABS).orient))
}

// ---- orientation ----

@(test)
test_kd_happy_force_knockdown_each_orientation :: proc(t: ^testing.T) {
	for o in ([?]Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}) {
		for idx in 0 ..< 2 {
			s: Game_State
			init(&s)
			force_knockdown(&s, idx, o)
			f := &s.fighters[idx]
			testing.expect_value(t, f.state, Fighter_State.Air_Hit)
			testing.expect_value(t, f.kd_orient, i32(o))
			tr: Kd_Trace
			kd_follow(&s, idx, &tr)
			testing.expect_value(t, kd_count(&tr, o), KD_STAY_DEBUG_FRAMES)
			testing.expect_value(t, tr.n, KD_FORCED_LOOP_FRAMES + 1)
			for other in ([?]Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}) {
				if other != o {testing.expect_value(t, kd_count(&tr, other), 0)}
			}
		}
	}
}

// Anything that is not one of the four grounded states falls back to FUFT.
@(test)
test_kd_sad_force_knockdown_bad_orientation_is_fuft :: proc(t: ^testing.T) {
	for bad in ([?]i32{0, 1, 10, 17, 23, -1, 1000, min(i32), max(i32)}) {
		s: Game_State
		init(&s)
		force_knockdown(&s, 1, Fighter_State(bad))
		testing.expectf(t, s.fighters[1].kd_orient == i32(Fighter_State.FUFT), "orientation %d -> %d", bad, s.fighters[1].kd_orient)
	}
	// bad index is ignored (no write, no crash)
	s: Game_State
	init(&s)
	ref := s
	force_knockdown(&s, 2, .FDFA)
	force_knockdown(&s, -1, .FDFA)
	testing.expect(t, s == ref)
}

// Debug-key geometry (grounded.md): key 2 = fall FORWARD = FDFA, key 3 = fall BACKWARD = FUFT. The body is
// thrown AWAY from the opponent and its facing (toward the opponent) stays locked for the whole loop.
@(test)
test_kd_happy_debug_key_geometry_p1_and_p2_mirrored :: proc(t: ^testing.T) {
	for o in ([?]Fighter_State{.FDFA, .FUFT}) {
		a, b: Game_State
		init(&a)
		init(&b)
		force_knockdown(&a, 1, o) // P2 is the target
		force_knockdown(&b, 0, o) // P1 is the target (Shift)
		x0 := a.fighters[1].pos.x
		for _ in 0 ..< KD_FORCED_LOOP_FRAMES {
			step(&a, {})
			step(&b, {})
			p, q := &a.fighters[1], &b.fighters[0]
			testing.expect_value(t, q.pos.x, fixed_neg(p.pos.x))
			testing.expect_value(t, q.pos.z, p.pos.z)
			testing.expect_value(t, q.state, p.state)
			testing.expect_value(t, q.y, p.y)
			// facing locked toward the opponent for the whole loop (a: P2 faces -x, b: P1 faces +x)
			if is_knockdown_state(p.state) {
				testing.expect_value(t, p.face, Vec2{fixed_neg(FIXED_ONE), 0})
				testing.expect_value(t, q.face, Vec2{FIXED_ONE, 0})
			}
		}
		testing.expect_value(t, a.fighters[1].pos.x - x0, Fixed(22 * AIR_HIT_KNOCK_SPEED)) // away from P1 = +x
	}
}

// The facing is the one at impact, relative to the attacker, and does not follow a sidestepping opponent.
@(test)
test_kd_happy_facing_locked_through_the_loop :: proc(t: ^testing.T) {
	s: Game_State
	kd_duel_hit(&s)
	d := &s.fighters[1]
	face0 := d.face
	for i in 0 ..< KD_LOOP_FRAMES - WAKE_STAND_FRAMES {
		step(&s, {i % 30 < 15 ? Input{.Up} : Input{.Down}, {}}) // P1 circles around
		testing.expect_value(t, d.face, face0)
	}
}

// ---- hurt volume: grounded 0.3 m, High / Mid whiff, Low / Absolute hit ----

@(test)
test_kd_happy_grounded_hurt_volume_matrix :: proc(t: ^testing.T) {
	want := [4]Hit_Kind{.Whiff, .Whiff, .Hit, .Hit} // High, Mid, Low, Absolute
	for st in ([?]Fighter_State{.Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA}) {
		for atk in LEVEL_ROWS {
			s: Game_State
			duel_init(&s)
			kd_put(&s.fighters[1], st)
			_, _, y0, y1 := hurt_volume(&s.fighters[1])
			testing.expect_value(t, y1 - y0, Fixed(HURT_GROUND_H))
			inject_attack(&s.fighters[0], atk)
			step(&s, {{}, {}})
			got := Hit_Kind(s.fighters[0].out_kind)
			if got == .None {got = .Whiff} // a move that never reached the volume records nothing yet
			testing.expectf(t, got == want[int(attack_row(atk).level)], "%v vs atk %d: %v want %v", st, atk, got, want[int(attack_row(atk).level)])
			// hits on a downed body are lockouts: no reaction, no re-knockdown, no stun
			testing.expect_value(t, s.fighters[1].state, st)
			testing.expect_value(t, s.fighters[1].state_frame, 1)
			testing.expect_value(t, s.fighters[1].stun_len, i32(0))
		}
	}
}

// The standing cylinder, lifted by y, is the Air_Hit rule; Wake_Stand is a standing cylinder (documented).
@(test)
test_kd_happy_air_hit_and_wake_stand_use_the_standing_volume :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Air_Hit, .Wake_Stand}) {
		for atk in LEVEL_ROWS {
			s: Game_State
			duel_init(&s)
			kd_put(&s.fighters[1], st)
			_, _, y0, y1 := hurt_volume(&s.fighters[1])
			testing.expect_value(t, y1 - y0, Fixed(HURT_STAND_H))
			inject_attack(&s.fighters[0], atk)
			if st == .Air_Hit {s.fighters[1].y = FIXED_ONE / 5; s.fighters[1].vy = 0}
			step(&s, {{}, {}})
			if st == .Air_Hit {
				// the arc integrates one step first; Low (band to 5 cm) cannot reach a body 20 cm up
				want: Hit_Kind = atk == ROW_LOW ? .None : .Hit
				testing.expect_value(t, Hit_Kind(s.fighters[0].out_kind), want)
			} else {
				testing.expect_value(t, Hit_Kind(s.fighters[0].out_kind), Hit_Kind.Hit)
			}
			testing.expect_value(t, s.fighters[1].stun_len, i32(0)) // lockout either way: no Hit_Stun
			testing.expect(t, s.fighters[1].state == st || (st == .Air_Hit && s.fighters[1].state == .Air_Hit), "no reaction")
		}
	}
}

// ---- lockouts: no input moves a downed fighter, no juggle ----

KD_ALL_STATES :: [?]Fighter_State{.Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand}

@(test)
test_kd_happy_no_input_changes_anything_while_down :: proc(t: ^testing.T) {
	// Air_Hit and Wake_Stand only: Kd_Bounce reads tech inputs and the grounded states read wake inputs (ADR 0010, wake tests)
	for st in ([?]Fighter_State{.Air_Hit, .Wake_Stand}) {
		ref: Game_State
		duel_init(&ref)
		ref.fighters[1].pos = {FIXED_ONE * 5, 0} // far from the opponent: no pushbox / attack interplay
		update_facing(&ref)
		force_knockdown(&ref, 1, .FUFT)
		kd_put(&ref.fighters[1], st)
		if st == .Air_Hit {ref.fighters[1].y = FIXED_ONE / 4; ref.fighters[1].vy = AIR_HIT_VY}
		for mask in 0 ..< 256 {
			a, b := ref, ref
			inp := transmute(Input)u16(mask)
			// 4 frames of the mask, P2 side: mirrored so left/right is not special
			for _ in 0 ..< 4 {
				step(&a, {{}, {}})
				step(&b, {{}, inp})
			}
			fa, fb := &a.fighters[1], &b.fighters[1]
			same := fa.state == fb.state && fa.state_frame == fb.state_frame && fa.pos == fb.pos && fa.y == fb.y
			same &&= fa.vy == fb.vy && fa.kd_orient == fb.kd_orient && fa.face == fb.face && fa.jump_d == fb.jump_d
			testing.expectf(t, same, "%v: input mask %08b changed the downed fighter", st, mask)
			if !same {return}
		}
	}
}

// Button spam through the air arc: it never leaves Air_Hit and the loop still ends on time
// (buffered presses may make the rise earlier, never later: ADR 0010; the wake tests cover the inputs themselves).
@(test)
test_kd_sad_button_spam_while_grounded_does_nothing :: proc(t: ^testing.T) {
	r := rng_seed(99)
	s: Game_State
	kd_duel_hit(&s)
	d := &s.fighters[1]
	for i in 0 ..< KD_AIR_FRAMES - 1 {
		step(&s, {{}, transmute(Input)(u16(su_rand(&r)) & ALL_BUTTONS_MASK)})
		testing.expectf(t, d.state == .Air_Hit, "step %d: left the arc to %v", i, d.state)
	}
	for i in 0 ..< KD_LOOP_FRAMES {
		step(&s, {{}, {}})
		if msg := check_invariants(&s, -1); msg != "" {
			testing.expectf(t, false, "invariant %s at %d", msg, i)
			return
		}
	}
	testing.expect(t, !is_knockdown_state(d.state), "still in the loop after KD_LOOP_FRAMES")
}

@(test)
test_kd_happy_no_juggle_hits_during_the_loop_change_nothing :: proc(t: ^testing.T) {
	for st in KD_ALL_STATES {
		for atk in LEVEL_ROWS {
			a, b: Game_State
			duel_init(&a)
			kd_put(&a.fighters[0], .Neutral)
			force_knockdown(&a, 1, is_grounded_state(st) ? st : .FUFT)
			// advance to the middle of `st` (bounded: the loop always passes through it)
			for n := 0; a.fighters[1].state != st && n < 800; n += 1 {step(&a, {{}, {}})}
			testing.expectf(t, a.fighters[1].state == st, "never reached %v", st)
			run(&a, {}, {}, 1)
			b = a
			inject_attack(&b.fighters[0], atk)
			step(&a, {{}, {}})
			step(&b, {{}, {}})
			fa, fb := &a.fighters[1], &b.fighters[1]
			// the target's own fields are identical with and without the hit (the hit is recorded on the attacker only)
			same := fa.state == fb.state && fa.state_frame == fb.state_frame && fa.pos == fb.pos && fa.y == fb.y && fa.vy == fb.vy
			same &&= fa.kd_orient == fb.kd_orient && fa.stun_len == fb.stun_len
			testing.expectf(t, same, "%v vs atk %d: the hit changed the downed fighter", st, atk)
		}
	}
}

// ---- space: pushbox, arena, direction ----

@(test)
test_kd_happy_knockback_is_radial_away_from_the_attacker :: proc(t: ^testing.T) {
	// attacker off the x axis: the fighter moves along (def - att), not along x
	s: Game_State
	init(&s)
	s.fighters[0].pos = {fixed_neg(FIXED_ONE), FIXED_ONE / 2}
	s.fighters[1].pos = {FIXED_ONE / 5, fixed_neg(FIXED_ONE / 3)}
	update_facing(&s)
	p0 := s.fighters[1].pos
	a0 := s.fighters[0].pos
	force_knockdown(&s, 1, .FUFT)
	run(&s, {}, {}, KD_AIR_FRAMES)
	d := vec2_sub(s.fighters[1].pos, p0)
	axis := vec2_normalize(vec2_sub(p0, a0))
	along := i64(d.x) * i64(axis.x) / i64(FIXED_ONE) + i64(d.z) * i64(axis.z) / i64(FIXED_ONE)
	across := i64(d.x) * i64(axis.z) / i64(FIXED_ONE) - i64(d.z) * i64(axis.x) / i64(FIXED_ONE)
	testing.expectf(t, abs(along - i64(22 * AIR_HIT_KNOCK_SPEED)) < 64, "along-axis displacement %d", along)
	testing.expectf(t, abs(across) < 64, "off-axis displacement %d", across)
	testing.expect(t, check_invariants(&s, -1) == "")
}

// Grounded fighters keep their pushbox: a walking opponent shoves the pair apart, nobody teleports,
// the 0.90 m minimum distance and the arena hold for the whole loop.
@(test)
test_kd_happy_pushbox_and_arena_hold_while_grounded :: proc(t: ^testing.T) {
	for dir in 0 ..< 2 {
		s: Game_State
		duel_init(&s)
		force_knockdown(&s, 1, dir == 0 ? .FUFT : .FDFA)
		run(&s, {}, {}, KD_AIR_FRAMES + KD_BOUNCE_FRAMES)
		prev := s.fighters[1].pos
		worst_jump := Fixed(0)
		for i in 0 ..< GROUNDED_MAX_FRAMES - 4 {
			// P1 walks (and dashes) into the body the whole time
			step(&s, {i % 20 < 10 ? FWD : (dir == 0 ? Input{.Right, .Up} : FWD), {}})
			testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256, "bodies overlap")
			testing.expect(t, vec2_length(s.fighters[1].pos) <= ARENA_RADIUS + 4, "left the arena")
			testing.expect(t, vec2_length(s.fighters[0].pos) <= ARENA_RADIUS + 4, "attacker left the arena")
			worst_jump = max(worst_jump, vec2_length(vec2_sub(s.fighters[1].pos, prev)))
			prev = s.fighters[1].pos
			if msg := check_invariants(&s, -1); msg != "" {
				testing.expectf(t, false, "invariant: %s", msg)
				return
			}
		}
		testing.expectf(t, worst_jump <= FIXED_ONE / 4, "a grounded body jumped %d in one step", worst_jump)
	}
}

// Knocked into the wall: stays inside, never overlaps the attacker, loop still completes.
@(test)
test_kd_happy_knockdown_at_the_wall :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {ARENA_RADIUS - GAP_STD, 0}
	s.fighters[1].pos = {ARENA_RADIUS, 0}
	update_facing(&s)
	force_knockdown(&s, 1, .FUFT) // thrown straight into the wall
	tr: Kd_Trace
	kd_follow(&s, 1, &tr)
	testing.expect_value(t, tr.n, KD_FORCED_LOOP_FRAMES + 1)
	testing.expect(t, vec2_length(s.fighters[1].pos) <= ARENA_RADIUS + 4)
	testing.expect(t, dist(&s) >= PUSHBOX_MIN_DIST - FIXED_ONE / 256)
}

// ---- sad: nothing stops the Absolute knockdown, but it can still be avoided ----

@(test)
test_kd_sad_blocking_cannot_stop_the_knockdown :: proc(t: ^testing.T) {
	for st in ([?]Stance{.Standing_Back, .Crouch_Block, .Guard, .Rising, .Run}) {
		r := duel_run(ROW_ABS, st)
		testing.expectf(t, r.kind == .Hit && !r.saw_block, "%v: %v", st, r.kind)
		testing.expectf(t, is_knockdown_state(r.s.fighters[1].state), "%v ended in %v, not in the loop", st, r.s.fighters[1].state)
	}
}

@(test)
test_kd_sad_evaded_absolute_does_not_knock_down :: proc(t: ^testing.T) {
	for st in ([?]Stance{.Sidestep, .Backdash}) {
		r := duel_run(ROW_ABS, st)
		testing.expect_value(t, r.kind, Hit_Kind.Whiff)
		testing.expectf(t, !is_knockdown_state(r.s.fighters[1].state) && r.s.fighters[1].kd_orient == 0, "%v: %v", st, r.s.fighters[1].state)
	}
	// out of range
	s: Game_State
	init(&s)
	inject_attack(&s.fighters[0], ROW_ABS) // 4 m apart
	run(&s, {}, {}, 10)
	testing.expect(t, !is_knockdown_state(s.fighters[1].state))
}

// The three weaker attacks never launch anybody, hit or not.
@(test)
test_kd_sad_other_attacks_never_knock_down :: proc(t: ^testing.T) {
	for atk in ([?]i32{1, 9, 3}) {
		s: Game_State
		duel_init(&s)
		inject_attack(&s.fighters[0], atk)
		step(&s, {{}, {}})
		testing.expect(t, !is_knockdown_state(s.fighters[1].state))
		testing.expect_value(t, s.fighters[1].kd_orient, i32(0))
	}
}

// One Absolute = one knockdown (one hit per move): hits keep the loop on its schedule.
@(test)
test_kd_happy_one_hit_one_knockdown_and_trade_is_symmetric :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], ROW_ABS)
	inject_attack(&s.fighters[1], ROW_ABS)
	for i in 0 ..< KD_LOOP_FRAMES + 3 {
		step(&s, {{}, {}})
		p1, p2 := &s.fighters[0], &s.fighters[1]
		same := p2.pos.x == fixed_neg(p1.pos.x) && p2.pos.z == p1.pos.z && p1.state == p2.state && p1.y == p2.y
		same &&= p1.state_frame == p2.state_frame && p1.kd_orient == p2.kd_orient && p1.vy == p2.vy
		if !same {
			su_fail(t, "kd mirror asymmetry (trade)", 0, i, &s)
			return
		}
		if msg := check_invariants(&s, -1); msg != "" {
			su_fail(t, msg, 0, i, &s)
			return
		}
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
}

// ---- poison / zero: the clamp and the finite-timer proofs ----

@(test)
test_kd_poison_corrupted_kd_fields_clamp_and_finish :: proc(t: ^testing.T) {
	orients := [?]i32{min(i32), -1, 0, 1, int(Fighter_State.Jump) > 0 ? i32(Fighter_State.Jump) : 0, i32(Fighter_State.Wake_Stand), 9999, max(i32), i32(Fighter_State.FDFA)}
	ys := [?]Fixed{FIXED_MIN, -1, 0, 1, FIXED_ONE, FIXED_MAX}
	sfs := [?]i32{min(i32), -64, 0, 5, 59, 60, 61, max(i32)}
	n := 0
	for st in KD_ALL_STATES {
		for o in orients {
			for y in ys {
				for sf in sfs {
					s: Game_State
					duel_init(&s)
					f := &s.fighters[1]
					f.state = st
					f.kd_orient = o
					f.y = y
					f.vy = y // vy poison alongside y
					f.state_frame = sf
					f.jump_d = {y, y}
					steps := 0
					for f.state != .Neutral && steps < 400 {
						step(&s, {{}, {}})
						steps += 1
						if msg := check_invariants(&s, -1); msg != "" {
							testing.expectf(t, false, "%v o=%d y=%d sf=%d: %s after %d steps", st, o, y, sf, msg, steps)
							return
						}
					}
					if f.state != .Neutral {
						testing.expectf(t, false, "%v o=%d y=%d sf=%d never reached Neutral in 400 steps (%v)", st, o, y, sf, f.state)
						return
					}
					n += 1
				}
			}
		}
	}
	testing.expect(t, n > 1000)
}

// kd_orient outside the loop is never carried: it is wiped on the first step.
@(test)
test_kd_poison_orient_outside_the_loop_is_wiped :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Neutral, .Walk_F, .Jump, .Attack, .Hit_Stun, .Crouch}) {
		s: Game_State
		duel_init(&s)
		s.fighters[1].state = st
		s.fighters[1].kd_orient = i32(Fighter_State.FDFA)
		if st == .Hit_Stun {s.fighters[1].stun_len = 9}
		if st == .Attack {s.fighters[1].atk = 1}
		step(&s, {{}, {}})
		testing.expectf(t, s.fighters[1].kd_orient == 0, "%v kept kd_orient", st)
	}
	// and a grounded state IS its own orientation
	s: Game_State
	duel_init(&s)
	s.fighters[1].state = .FDFT
	s.fighters[1].kd_orient = i32(Fighter_State.FUFA)
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[1].kd_orient, i32(Fighter_State.FDFT))
}

// Finite-timer proofs: each loop state ends in a bounded number of steps whatever its fields hold.
// Worst case for Air_Hit is the sanitize cap (y = JUMP_Y_CAP, vy = +2*JUMP_VY).
@(test)
test_kd_poison_every_loop_state_has_a_finite_bound :: proc(t: ^testing.T) {
	worst: [Fighter_State]int
	for st in KD_ALL_STATES {
		s: Game_State
		duel_init(&s)
		f := &s.fighters[1]
		f.state = st
		f.kd_orient = i32(is_grounded_state(st) ? st : Fighter_State.FUFT)
		f.kd_stay = KD_STAY_DEBUG_FRAMES // the longest legal stay
		f.state_frame = STATE_FRAME_FLOOR // the most delayed legal counter
		if st == .Air_Hit {
			f.y = JUMP_Y_CAP
			f.vy = 2 * JUMP_VY
		}
		n := 0
		for f.state != .Neutral && n < 2000 {
			step(&s, {{}, {}})
			n += 1
		}
		worst[st] = n
		testing.expectf(t, f.state == .Neutral, "%v did not finish within 1000 steps", st)
	}
	// documented bound: -STATE_FRAME_FLOOR + the state's own length (+ the rest of the chain)
	testing.expect(t, worst[.Kd_Bounce] <= 64 + KD_BOUNCE_FRAMES + KD_STAY_DEBUG_FRAMES + WAKE_STAND_FRAMES + 2)
	testing.expect(t, worst[.FUFT] <= 64 + KD_STAY_DEBUG_FRAMES + WAKE_STAND_FRAMES + 2)
	testing.expect(t, worst[.Wake_Stand] <= 64 + WAKE_STAND_FRAMES + 2)
	testing.expect(t, worst[.Air_Hit] < 250 + KD_BOUNCE_FRAMES + KD_STAY_DEBUG_FRAMES + WAKE_STAND_FRAMES, "capped Air_Hit arc lands in a bounded time")
	fmt.printf("[kd bounds] worst steps to Neutral: Air_Hit %d Kd_Bounce %d FUFT %d Wake_Stand %d\n", worst[.Air_Hit], worst[.Kd_Bounce], worst[.FUFT], worst[.Wake_Stand])
}

// A zero-value Game_State (never init'ed) can be knocked down and steps without trouble.
@(test)
test_kd_zero_value_state_knockdown :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s: Game_State
		force_knockdown(&s, idx, .FDFT)
		f := &s.fighters[idx]
		testing.expect_value(t, f.state, Fighter_State.Air_Hit)
		testing.expect_value(t, f.jump_d, Vec2{AIR_HIT_KNOCK_SPEED, 0}) // stacked: fallback axis, no NaN-like zero
		for i in 0 ..< KD_FORCED_LOOP_FRAMES + 5 {
			step(&s, {{}, {}})
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, 0, i, &s)
				return
			}
		}
		testing.expect_value(t, f.state, Fighter_State.Neutral)
	}
}

// ---- chaos: the fuzzer with the Absolute on, invariants every frame, every new state reachable ----

kd_fuzz_inputs :: proc(fz: ^[2]Fuzzer, r: ^Rng, i: int) -> (in2: [2]Input) {
	in2 = {fz_next(&fz[0], r), fz_next(&fz[1], r)}
	// make sure the Absolute actually lands now and then: each side presses it on a different cadence
	if i % 43 == 7 {in2[0] = ABS_PAD_P1} // d/b+3 = the graybox Absolute (Phase 2 moved it off button 4)
	if i % 59 == 11 {in2[1] = mirror(ABS_PAD_P1)}
	return
}

@(test)
test_kd_chaos_invariants_and_every_state_reachable :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	kds := 0
	for sd in 0 ..< chaos_seeds(2) {
		seed := u64(9000 + sd)
		r := rng_seed(seed)
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			prev := [2]Fighter_State{s.fighters[0].state, s.fighters[1].state}
			step(&s, kd_fuzz_inputs(&fz, &r, i))
			for k in 0 ..< 2 {
				seen += {s.fighters[k].state}
				if s.fighters[k].state == .Air_Hit && prev[k] != .Air_Hit {kds += 1}
			}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	want := bit_set[Fighter_State]{.Air_Hit, .Kd_Bounce, .FUFT, .Wake_Stand}
	testing.expectf(t, seen >= want, "kd fuzz never reached %v", want - seen)
	fmt.printf("[chaos kd] knockdowns=%d seen=%v\n", kds, seen)
}

// All four orientations through the fuzzer: random force_knockdown calls (debug harness) every ~90 frames.
@(test)
test_kd_chaos_forced_knockdowns_every_orientation :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	os := [?]Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}
	for sd in 0 ..< chaos_seeds() {
		seed := u64(9500 + sd)
		r := rng_seed(seed)
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			if i % 90 == 45 {force_knockdown(&s, su_below(&r, 2), os[su_below(&r, 4)])}
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			seen += {s.fighters[0].state, s.fighters[1].state}
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
	}
	want := bit_set[Fighter_State]{.Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand}
	testing.expectf(t, seen >= want, "forced knockdowns never reached %v", want - seen)
}

// Mirrored inputs give mirrored results with knockdowns in the stream.
@(test)
test_kd_chaos_mirror_symmetry :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(9100 + sd)
		r := rng_seed(seed)
		fz: Fuzzer
		fz.attacks = true
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			a := fz_next(&fz, &r)
			if i % 41 == 9 {a = ABS_PAD_P1}
			step(&s, {a, mirror(a)})
			p1, p2 := &s.fighters[0], &s.fighters[1]
			same := p2.pos.x == fixed_neg(p1.pos.x) && p2.pos.z == p1.pos.z && p1.state == p2.state && p1.y == p2.y
			same &&= p1.state_frame == p2.state_frame && p1.kd_orient == p2.kd_orient && p1.vy == p2.vy
			if !same {
				su_fail(t, "kd mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}

// ---- sync: replay, rollback across a knockdown, harness determinism ----

@(test)
test_kd_sync_rollback_with_knockdown_in_the_window :: proc(t: ^testing.T) {
	for sd in 0 ..< 6 {
		seed := u64(9200 + sd)
		r := rng_seed(seed)
		fz := atk_fuzz_pair()
		N :: 700
		inputs: [N][2]Input
		for i in 0 ..< N {
			inputs[i] = kd_fuzz_inputs(&fz, &r, i)
		}
		// straight run, remembering the first frame with a knocked-down fighter
		s: Game_State
		init(&s)
		hashes: [N + 1]u64
		snaps: [N + 1]Game_State
		first := -1
		hashes[0] = state_hash(&s)
		snaps[0] = s
		for i in 0 ..< N {
			step(&s, inputs[i])
			hashes[i + 1] = state_hash(&s)
			snaps[i + 1] = s
			if first < 0 && (s.fighters[0].state == .Air_Hit || s.fighters[1].state == .Air_Hit) {first = i}
		}
		if first < 0 {continue}
		// restore a few frames BEFORE the knockdown, resimulate with a WRONG prediction first, then the real inputs
		from := max(first - 5, 0)
		w := snaps[from]
		for _ in from ..< min(from + 30, N) {
			step(&w, {{}, {}}) // wrong guess
		}
		w = snaps[from]
		for i in from ..< N {
			step(&w, inputs[i])
			if state_hash(&w) != hashes[i + 1] {
				su_fail(t, "rollback resim diverged across a knockdown", seed, i, &w)
				return
			}
		}
		// restore INSIDE the loop (mid-air and mid-grounded)
		for off in ([?]int{3, 12, 30, 80}) {
			at := min(first + off, N - 1)
			w = snaps[at]
			for i in at ..< N {
				step(&w, inputs[i])
			}
			testing.expect(t, state_hash(&w) == hashes[N], "restore inside the loop diverged")
		}
	}
}

@(test)
test_kd_sync_force_knockdown_and_reset_are_deterministic :: proc(t: ^testing.T) {
	a, b: Game_State
	init(&a)
	init(&b)
	r := rng_seed(77)
	fz: [2]Fuzzer
	for i in 0 ..< 600 {
		in2 := [2]Input{fz_next(&fz[0], &r), fz_next(&fz[1], &r)}
		if i == 200 {
			force_knockdown(&a, 1, .FDFA)
			force_knockdown(&b, 1, .FDFA)
		}
		if i == 400 {
			force_knockdown(&a, 0, .FUFA)
			force_knockdown(&b, 0, .FUFA)
		}
		step(&a, in2)
		step(&b, in2)
		if state_hash(&a) != state_hash(&b) {
			su_fail(t, "force_knockdown diverged between identical runs", 77, i, &a)
			return
		}
	}
	// reset_match == init, from any state, including a zero-value one
	fresh: Game_State
	init(&fresh)
	reset_match(&a)
	testing.expect(t, a == fresh && state_hash(&a) == state_hash(&fresh))
	z: Game_State
	reset_match(&z)
	testing.expect(t, z == fresh)
	// the harness is not an input: force on a copy leaves the original untouched, the hash differs
	c := fresh
	force_knockdown(&c, 1, .FUFT)
	testing.expect(t, state_hash(&c) != state_hash(&fresh))
	testing.expect(t, fresh.fighters[1].state == .Neutral)
}

// The sim itself is a pure function: same inputs after force_knockdown give the same hash as the
// frame-by-frame replay from a snapshot taken right after the force.
@(test)
test_kd_sync_snapshot_after_force_replays :: proc(t: ^testing.T) {
	a: Game_State
	init(&a)
	force_knockdown(&a, 1, .FDFT)
	snap := a
	run(&a, {}, {}, 100)
	b := snap
	run(&b, {}, {}, 100)
	testing.expect(t, a == b)
}

// ---- debug harness: long stay-down, P2 untouched when P1 is the target ----

@(test)
test_kd_happy_force_uses_the_long_stay_and_real_hits_the_short_one :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	force_knockdown(&s, 0, .FUFT)
	testing.expect_value(t, s.fighters[0].kd_stay, i32(KD_STAY_DEBUG_FRAMES))
	testing.expect_value(t, KD_STAY_DEBUG_FRAMES, 600)
	n := 0
	for s.fighters[0].state != .FUFT {step(&s, {}); n += 1}
	m := 0
	for s.fighters[0].state == .FUFT {step(&s, {}); m += 1}
	testing.expect_value(t, m, 600)
	// a real Absolute hit: 60
	r: Game_State
	kd_duel_hit(&r)
	testing.expect_value(t, r.fighters[1].kd_stay, i32(GROUNDED_MAX_FRAMES))
}

// Key 2 / 3 default target = P1: the other fighter is exactly the start state, idle, untouched.
@(test)
test_kd_happy_target_p1_leaves_p2_untouched :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s, ref: Game_State
		init(&ref)
		init(&s)
		force_knockdown(&s, idx, .FDFA)
		o := 1 - idx
		for _ in 0 ..< 200 {
			step(&s, {{}, {}})
			step(&ref, {{}, {}})
			f, g := &s.fighters[o], &ref.fighters[o]
			testing.expect(t, f.state == .Neutral && f.pos == g.pos && f.y == 0 && f.kd_orient == 0 && f.kd_stay == 0)
		}
		testing.expect(t, is_knockdown_state(s.fighters[idx].state))
	}
}

@(test)
test_kd_poison_kd_stay_is_clamped :: proc(t: ^testing.T) {
	for v in ([?]i32{min(i32), -1, 0, 1, 59, 601, max(i32)}) {
		s: Game_State
		duel_init(&s)
		kd_put(&s.fighters[1], .FUFT)
		s.fighters[1].kd_stay = v
		step(&s, {{}, {}})
		k := s.fighters[1].kd_stay
		testing.expectf(t, k >= 1 && k <= KD_STAY_DEBUG_FRAMES, "kd_stay %d -> %d", v, k)
	}
	s: Game_State
	duel_init(&s)
	s.fighters[1].kd_stay = 77 // outside the loop: wiped
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[1].kd_stay, i32(0))
}
