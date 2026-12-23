package anim_tests

import "core:math"
import "core:math/linalg"
import "core:testing"
import "game:sim"
import "game:anim"

// ---- helpers ----
@(private = "file")
fixed :: proc(v: f32) -> sim.Fixed {
	return sim.Fixed(i32(v * 65536))
}

@(private = "file")
mk :: proc(st: sim.Fighter_State, sf: i32, atk: i32 = 0) -> sim.Fighter {
	f: sim.Fighter
	f.face = {sim.FIXED_ONE, 0}
	f.state = st
	f.state_frame = sf
	f.atk = atk
	f.stun_len = 20
	f.prejump_len = sim.PREJUMP_FRAMES
	f.side_dir = 1
	return f
}

@(private = "file")
Rnd :: struct {
	s: u64,
}

@(private = "file")
rnd :: proc(r: ^Rnd) -> u64 {
	x := r.s
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	r.s = x
	return x * 0x2545F4914F6CDD1D
}

@(private = "file")
rnd_below :: proc(r: ^Rnd, n: int) -> int {
	return int((rnd(r) >> 20) % u64(n))
}

@(private = "file")
rnd_unit :: proc(r: ^Rnd) -> f32 {
	return f32(rnd(r) >> 40) / f32(1 << 24)
}

@(private = "file")
rand_fighter :: proc(r: ^Rnd) -> sim.Fighter {
	states := [?]sim.Fighter_State {
		.Neutral, .Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Run, .Backdash, .Crouch, .Pre_Jump, .Jump,
		.Crouch_Block, .Rising, .Guard, .Attack, .Hit_Stun, .Block_Stun, .Crouch_Walk, .Crouch_Dash, .Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch, .Landing,
	}
	f := mk(rand_state(r, states[:]), i32(rnd_below(r, 80)), i32(1 + rnd_below(r, 4)))
	a := rnd_unit(r) * 2 * math.PI
	f.face = {fixed(math.cos(a)), fixed(math.sin(a))}
	f.pos = {fixed((rnd_unit(r) - 0.5) * 16), fixed((rnd_unit(r) - 0.5) * 16)}
	f.side_dir = rnd_below(r, 2) == 0 ? 1 : -1
	f.stun_len = i32(1 + rnd_below(r, 40))
	f.block_stance = i32(rnd_below(r, 2))
	f.prejump_len = i32(1 + rnd_below(r, 8))
	if f.state == .Jump {
		f.y = fixed(rnd_unit(r) * 0.55)
		f.vy = fixed((rnd_unit(r) - 0.5) * 0.16)
	}
	return f
}

@(private = "file")
rand_state :: proc(r: ^Rnd, s: []sim.Fighter_State) -> sim.Fighter_State {
	return s[rnd_below(r, len(s))]
}

@(private = "file")
joints :: proc(p: ^Pose) -> (j: [16]V3) {
	j[0], j[1], j[2], j[3] = p.pelvis, p.chest, p.neck, p.head
	for s, i in Side {
		j[4 + i * 6 + 0] = p.shoulder[s]
		j[4 + i * 6 + 1] = p.elbow[s]
		j[4 + i * 6 + 2] = p.hand[s]
		j[4 + i * 6 + 3] = p.hip[s]
		j[4 + i * 6 + 4] = p.knee[s]
		j[4 + i * 6 + 5] = p.foot[s]
	}
	return
}

@(private = "file")
finite :: proc(p: ^Pose) -> bool {
	j := joints(p)
	for v in j {
		for c in v {
			if math.is_nan(c) || math.is_inf(c) {return false}
		}
	}
	return !math.is_nan(p.phase) && !math.is_inf(p.phase)
}

// Largest deviation of any bone from its fixed length.
@(private = "file")
bone_err :: proc(p: ^Pose) -> f32 {
	e: f32
	chk :: proc(e: ^f32, a, b: V3, l: f32) {
		e^ = max(e^, abs(linalg.length(a - b) - l))
	}
	chk(&e, p.pelvis, p.chest, TORSO_LEN)
	chk(&e, p.chest, p.neck, NECK_LEN)
	chk(&e, p.neck, p.head, HEAD_LEN)
	for s in Side {
		chk(&e, p.chest, p.shoulder[s], SHOULDER_HALF)
		chk(&e, p.shoulder[s], p.elbow[s], UPPER_ARM)
		chk(&e, p.elbow[s], p.hand[s], FOREARM)
		chk(&e, p.pelvis, p.hip[s], HIP_HALF)
		chk(&e, p.hip[s], p.knee[s], THIGH)
		chk(&e, p.knee[s], p.foot[s], SHIN)
	}
	return e
}

@(private = "file")
rot180 :: proc(v: V3) -> V3 {
	return {-v.x, v.y, -v.z}
}

@(private = "file")
ALL_STATES :: [?]sim.Fighter_State {
	.Neutral, .Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Run, .Backdash, .Crouch, .Pre_Jump, .Jump,
	.Crouch_Block, .Rising, .Guard, .Attack, .Hit_Stun, .Block_Stun, .Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT,
	.FDFA, .Wake_Stand, .Wake_Crouch, .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L,
	.Tech_Roll_R, .Quick_Back_Roll, .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Crouch_Walk, .Crouch_Dash, .Quick_Stand,
	.Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch, .Landing,
}

// ---- tests ----

@(test)
test_anim_bone_lengths_constant_all_states :: proc(t: ^testing.T) {
	worst: f32
	for st in ALL_STATES {
		for sf in 0 ..< 70 {
			for atk in 1 ..= sim.ATTACK_ROWS { // every move row (a wake row in Attack poses as the jab)
				f := mk(st, i32(sf), i32(atk))
				f.y = st == .Jump ? fixed(0.3) : 0
				p := pose_for(&f, 0)
				worst = max(worst, bone_err(&p))
			}
		}
	}
	testing.expectf(t, worst < 2e-3, "worst bone length error %v", worst)
}

@(test)
test_anim_bone_lengths_constant_random_5000 :: proc(t: ^testing.T) {
	r := Rnd{0x9E3779B97F4A7C15}
	worst: f32
	for _ in 0 ..< 5000 {
		f := rand_fighter(&r)
		p := pose_for(&f, rnd_below(&r, 2))
		testing.expect(t, finite(&p))
		worst = max(worst, bone_err(&p))
	}
	testing.expectf(t, worst < 2e-3, "worst bone length error %v", worst)
}

@(test)
test_anim_poisoned_fields_never_nan :: proc(t: ^testing.T) {
	r := Rnd{0xC0FFEE123456789}
	for i in 0 ..< 20000 {
		f: sim.Fighter
		raw := cast(^[size_of(sim.Fighter) / 4]i32)&f
		for k in 0 ..< len(raw) {
			// mix of full-range garbage and extreme sentinels
			switch rnd_below(&r, 4) {
			case 0:
				raw[k] = i32(rnd(&r))
			case 1:
				raw[k] = max(i32)
			case 2:
				raw[k] = min(i32)
			case:
				raw[k] = 0
			}
		}
		if i % 3 == 0 {
			f.state = sim.Fighter_State(rnd_below(&r, 17))
		}
		p := pose_for(&f, int(rnd(&r) & 1))
		if !finite(&p) {
			testing.expectf(t, false, "non-finite pose for poisoned fighter %v", f)
			return
		}
	}
	// zero face vector falls back to +x
	f := mk(.Walk_F, 3)
	f.face = {}
	p := pose_for(&f, 0)
	testing.expect(t, finite(&p))
}

@(test)
test_anim_p1_p2_mirror_symmetry :: proc(t: ^testing.T) {
	r := Rnd{0xABCDEF987}
	worst: f32
	for _ in 0 ..< 3000 {
		a := rand_fighter(&r)
		b := a
		b.pos = {-a.pos.x, -a.pos.z}
		b.face = {-a.face.x, -a.face.z}
		b.side_dir = -a.side_dir // the shared orbit tangent flips relative to the facing
		pa := pose_for(&a, 0)
		pb := pose_for(&b, 1)
		ja, jb := joints(&pa), joints(&pb)
		for k in 0 ..< len(ja) {
			worst = max(worst, linalg.length(rot180(ja[k]) - jb[k]))
		}
		testing.expect(t, pa.planted == pb.planted && pa.striking == pb.striking)
	}
	testing.expectf(t, worst < 1e-3, "P1/P2 pose mismatch %v", worst)
}

@(test)
test_anim_walk_alternates_feet_with_expected_stride :: proc(t: ^testing.T) {
	speed := anim.test_fx(sim.WALK_F_SPEED)
	last_lift: [Side]i32 = {.L = -1, .R = -1}
	prev_pl: [Side]bool
	order: [dynamic]Side
	defer delete(order)
	gaps: [dynamic]f32
	defer delete(gaps)
	for sf in 0 ..< 600 {
		f := mk(.Walk_F, i32(sf))
		f.pos.x = fixed(speed * f32(sf))
		p := pose_for(&f, 0)
		testing.expect(t, p.gait)
		testing.expect(t, abs(p.phase - (speed * f32(sf) / anim.test_walk_f_stride() - math.floor(speed * f32(sf) / anim.test_walk_f_stride()))) < 1e-3)
		if sf >= 6 {
			for s in Side {
				if prev_pl[s] && !p.planted[s] {
					append(&order, s)
					if last_lift[s] >= 0 {
						append(&gaps, f32(i32(sf) - last_lift[s]) * speed)
					}
					last_lift[s] = i32(sf)
				}
			}
		}
		prev_pl = p.planted
	}
	testing.expect(t, len(order) >= 20)
	for i in 1 ..< len(order) {
		testing.expectf(t, order[i] != order[i - 1], "feet did not alternate at liftoff %d", i)
	}
	for g in gaps {
		testing.expectf(t, abs(g - anim.test_walk_f_stride()) < 0.06, "same-foot stride %v, expected %v", g, anim.test_walk_f_stride())
	}
}

@(private = "file")
Slide_Case :: struct {
	st:    sim.Fighter_State,
	vel:   [2]f32, // sim-space metres per frame (face = +x, left = +z)
	side:  i32,
}

@(test)
test_anim_planted_foot_does_not_slide :: proc(t: ^testing.T) {
	cases := [?]Slide_Case {
		{.Walk_F, {anim.test_fx(sim.WALK_F_SPEED), 0}, 1},
		{.Walk_B, {-anim.test_fx(sim.WALK_B_SPEED), 0}, 1},
		{.Dash_F, {anim.test_fx(sim.DASH_SPEED), 0}, 1},
		{.Run, {anim.test_fx(sim.RUN_SPEED), 0}, 1},
		{.Sidewalk, {0, anim.test_fx(sim.SIDEWALK_SPEED)}, 1},
		{.Sidewalk, {0, -anim.test_fx(sim.SIDEWALK_SPEED)}, -1},
		{.Crouch_Walk, {anim.test_fx(sim.CROUCH_WALK_SPEED), 0}, 1},
	}
	for c in cases {
		prev: Pose
		have := false
		worst: f32
		for sf in 0 ..< 200 {
			f := mk(c.st, i32(sf))
			f.side_dir = c.side
			f.pos = {fixed(c.vel.x * f32(sf)), fixed(c.vel.y * f32(sf))}
			p := pose_for(&f, 0)
			if sf >= 8 && have {
				for s in Side {
					if p.planted[s] && prev.planted[s] {
						worst = max(worst, linalg.length(p.foot[s] - prev.foot[s]))
					}
				}
			}
			prev, have = p, true
		}
		testing.expectf(t, worst < 0.012, "%v (dir %v): planted foot slid %v m in one frame", c.st, c.side, worst)
	}
}

@(test)
test_anim_ik_reaches_targets :: proc(t: ^testing.T) {
	for st in ALL_STATES {
		worst: f32
		worst_atk, worst_sf := 0, 0
		for sf in 0 ..< 70 {
			for atk in 1 ..= sim.ATTACK_ROWS { // every move row (a wake row in Attack poses as the jab)
				f := mk(st, i32(sf), i32(atk))
				f.y = st == .Jump ? fixed(0.3) : 0
				if m := anim.test_ik_miss(&f, 0); m > worst {
					worst, worst_atk, worst_sf = m, atk, sf
				}
			}
		}
		testing.expectf(t, worst < 0.01, "%v: an effector missed its target by %v m (unreachable pose; move row %d, frame %d)", st, worst, worst_atk, worst_sf)
	}
}

@(test)
test_anim_strike_tip_matches_sim_hit_volume :: proc(t: ^testing.T) {
	limbs := [4]Limb{.Hand_L, .Hand_R, .Foot_L, .Foot_R}
	for id in 1 ..= sim.ATTACK_ROWS {
		if !sim.is_move_row(i32(id)) {continue}
		row := sim.attack_row(i32(id))
		limb := limbs[int(row.button) - int(sim.Button.B1)] // 1-moves strike with the left hand, 2-moves with the right hand, 3 / 4 with the feet
		total := sim.attack_total(row)
		for sf in 0 ..< total {
			f := mk(.Attack, sf, i32(id))
			f.pos = {fixed(1.25), fixed(-0.75)}
			f.face = {fixed(0.6), fixed(0.8)}
			p := pose_for(&f, 0)
			tip := limb_tip(&p, limb)
			if row.chord != .None { // a chord strikes with both limbs of its pair: the MIDPOINT of the two tips is the hit-volume centre (ADR 0028)
				other := limbs[int(row.button) - int(sim.Button.B1) + 1] // the chord's lower button is B1 / B3, its partner is the next limb
				tip = (tip + limb_tip(&p, other)) * 0.5
			}
			centre := [2]f32{anim.test_fx(f.pos.x) + anim.test_fx(f.face.x) * anim.test_fx(row.reach), anim.test_fx(f.pos.z) + anim.test_fx(f.face.z) * anim.test_fx(row.reach)}
			dh := math.sqrt((tip.x - centre.x) * (tip.x - centre.x) + (tip.z - centre.y) * (tip.z - centre.y))
			if c, _, y0, y1, ok := sim.attack_volume(&f); ok {
				cx, cz := anim.test_fx(c.x), anim.test_fx(c.z)
				dh = math.sqrt((tip.x - cx) * (tip.x - cx) + (tip.z - cz) * (tip.z - cz))
				testing.expectf(t, dh < 0.05, "atk %d sf %d: tip %v m from the hit-volume centre", id, sf, dh)
				testing.expectf(t, tip.y >= anim.test_fx(y0) - 0.005 && tip.y <= anim.test_fx(y1) + 0.005, "atk %d sf %d: tip height %v outside band", id, sf, tip.y)
				for l in Limb {
					pair := row.chord == .Hands ? (l == .Hand_L || l == .Hand_R) : (l == .Foot_L || l == .Foot_R)
					testing.expect_value(t, p.striking[l], row.chord != .None ? pair : l == limb)
				}
			} else {
				testing.expectf(t, !p.striking[limb], "atk %d sf %d striking flagged outside active frames", id, sf)
				if sf == 0 || sf == total - 1 {
					testing.expectf(t, dh > 0.2, "atk %d sf %d: limb should be home, tip is %v m from the volume centre", id, sf, dh) // 0.2: a crouched guard hand (d+1, d/b+2) starts 0.28 m from the centre
				}
			}
		}
	}
}

@(test)
test_anim_crouch_lower_than_stand :: proc(t: ^testing.T) {
	n := mk(.Neutral, 0)
	pn := pose_for(&n, 0)
	for st in ([?]sim.Fighter_State{.Crouch, .Crouch_Block, .Crouch_Walk, .Crouch_Dash}) {
		c := mk(st, 5)
		pc := pose_for(&c, 0)
		testing.expectf(t, pc.head.y < pn.head.y - 0.55, "%v head %v vs stand %v", st, pc.head.y, pn.head.y)
		testing.expect(t, pc.head.y < 1.15)
	}
	testing.expect(t, pn.head.y + HEAD_RADIUS > 1.74 && pn.head.y + HEAD_RADIUS < 1.86)
	// Rising climbs from crouch to stand
	prev: f32 = -1
	for sf in 0 ..< i32(sim.RISING_FRAMES) {
		r := mk(.Rising, sf)
		p := pose_for(&r, 0)
		testing.expect(t, p.head.y >= prev)
		prev = p.head.y
	}
}

@(test)
test_anim_jump_follows_y_and_tucks :: proc(t: ^testing.T) {
	ground := mk(.Jump, 3)
	pg := pose_for(&ground, 0)
	high := mk(.Jump, 10)
	high.y = fixed(0.5)
	high.vy = fixed(0.02)
	ph := pose_for(&high, 0)
	testing.expect(t, abs((ph.head.y - pg.head.y) - 0.5) < 0.12)
	testing.expect(t, ph.foot[.L].y > 0.3 && ph.foot[.R].y > 0.25)
	testing.expect(t, !ph.planted[.L] && !ph.planted[.R])
	// feet are tucked up relative to the pelvis
	testing.expect(t, ph.pelvis.y - ph.foot[.L].y < pg.pelvis.y - pg.foot[.L].y)
}

@(test)
test_anim_guard_poses :: proc(t: ^testing.T) {
	n := pose_for(&{face = {sim.FIXED_ONE, 0}}, 0)
	for st in ([?]sim.Fighter_State{.Guard, .Block_Stun}) {
		f := mk(st, 4)
		p := pose_for(&f, 0)
		testing.expectf(t, p.hand[.L].y > n.hand[.L].y + 0.05, "%v: hands should be raised for a High/Mid guard", st)
	}
	wb := mk(.Walk_B, 20)
	pw := pose_for(&wb, 0)
	testing.expect(t, pw.hand[.L].y > n.hand[.L].y)
	low := mk(.Crouch_Block, 4)
	pl := pose_for(&low, 0)
	crouch := mk(.Crouch, 4)
	pc := pose_for(&crouch, 0)
	testing.expect(t, pl.hand[.L].y < pc.hand[.L].y - 0.1, "low guard sits lower than a plain crouch")
	cb := mk(.Block_Stun, 4)
	cb.block_stance = 1
	pcb := pose_for(&cb, 0)
	testing.expect(t, pcb.head.y < 1.15)
}

@(test)
test_anim_sidestep_cross_steps_and_backdash_hops :: proc(t: ^testing.T) {
	// feet swap lateral order during a sidewalk (cross-step)
	swapped := false
	prev_order := true
	for sf in 8 ..< 80 {
		f := mk(.Sidewalk, i32(sf))
		p := pose_for(&f, 0)
		order := p.foot[.L].z > p.foot[.R].z
		if order != prev_order && sf > 8 {swapped = true}
		prev_order = order
	}
	testing.expect(t, swapped, "feet never crossed during Sidewalk")
	// backdash: both feet airborne mid-hop
	f := mk(.Backdash, sim.BACKDASH_FRAMES / 2)
	p := pose_for(&f, 0)
	testing.expect(t, !p.planted[.L] && !p.planted[.R])
	testing.expect(t, p.foot[.L].y > 0.15)
	// run leans forward more than walk, dash strides longer than walk
	w := mk(.Walk_F, 20)
	r := mk(.Run, 20)
	pw, pr := pose_for(&w, 0), pose_for(&r, 0)
	testing.expect(t, pr.head.x - pr.pelvis.x > pw.head.x - pw.pelvis.x)
}

@(test)
test_anim_pose_is_pure :: proc(t: ^testing.T) {
	r := Rnd{777}
	for _ in 0 ..< 500 {
		f := rand_fighter(&r)
		who := rnd_below(&r, 2)
		a := pose_for(&f, who)
		b := pose_for(&f, who)
		testing.expect(t, a == b)
	}
}

@(test)
test_anim_every_state_has_a_pose :: proc(t: ^testing.T) {
	// build_spec has no default case, so a new Fighter_State is a compile error. This also checks every
	// enum value yields a finite pose, and that no state other than Neutral silently falls back to idle.
	idle := mk(.Neutral, 5)
	pn := pose_for(&idle, 0)
	count := 0
	for st in sim.Fighter_State {
		count += 1
		f := mk(st, 5, 1)
		f.state_frame = st == .Attack ? 12 : 5
		p := pose_for(&f, 0)
		testing.expectf(t, finite(&p), "%v produced a non-finite pose", st)
		if st != .Neutral {
			testing.expectf(t, p != pn, "%v has no pose of its own (identical to Neutral)", st)
		}
	}
	testing.expect_value(t, count, len(ALL_STATES))
}

// ---- knockdown loop poses (sim states_knockdown.odin; geometry in docs/systems/grounded.md) ----

@(private = "file")
KD_STATES :: [?]sim.Fighter_State{.Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand}

@(private = "file")
GROUNDED :: [?]sim.Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}

// head direction along the facing (+1 toward the opponent, face = +x here) and face-up flag per orientation
@(private = "file")
want_head :: proc(st: sim.Fighter_State) -> f32 {
	return (st == .FUFA || st == .FDFA) ? 1 : -1
}

@(private = "file")
mk_kd :: proc(st: sim.Fighter_State, sf: i32, orient: sim.Fighter_State) -> sim.Fighter {
	f := mk(st, sf)
	f.kd_orient = i32(orient)
	return f
}

@(test)
test_anim_kd_grounded_head_and_feet_point_the_right_way :: proc(t: ^testing.T) {
	for st in GROUNDED {
		f := mk(st, 10)
		p := pose_for(&f, 0)
		head := p.head.x - p.pelvis.x
		feet := (p.foot[.L].x + p.foot[.R].x) * 0.5 - p.pelvis.x
		h := want_head(st)
		testing.expectf(t, head * h > 0.5, "%v: head offset %v, want sign %v", st, head, h)
		testing.expectf(t, feet * h < -0.5, "%v: feet offset %v, want sign %v", st, feet, -h)
		// flat: every joint within 0.35 m of the floor and never below it
		for v, k in joints(&p) {
			testing.expectf(t, v.y >= -0.01 && v.y <= 0.35, "%v: joint %d at height %v", st, k, v.y)
		}
		testing.expect(t, finite(&p))
	}
}

// Key 2 (fall forward) = FDFA: head toward the opponent, face down. Key 3 (fall backward) = FUFT: head away.
@(test)
test_anim_kd_debug_key_poses_fdfa_and_fuft :: proc(t: ^testing.T) {
	a, b := mk(.FDFA, 10), mk(.FUFT, 10)
	pa, pb := pose_for(&a, 0), pose_for(&b, 0)
	testing.expect(t, pa.head.x > pa.pelvis.x && pb.head.x < pb.pelvis.x)
	// face down: hands thrown out past the head (same side as the head); face up: hands at the sides, near the pelvis line
	testing.expect(t, pa.hand[.L].x > pa.head.x)
	testing.expect(t, abs(pb.hand[.L].x - pb.pelvis.x) < 0.5)
	testing.expect(t, pa != pb)
	// FU vs FD at the same head direction differ in the arms only
	fua, fda := mk(.FUFA, 10), mk(.FDFA, 10)
	p1, p2 := pose_for(&fua, 0), pose_for(&fda, 0)
	testing.expect(t, p1.head == p2.head && p1.pelvis == p2.pelvis && p1.hand != p2.hand)
	// P2 faces the other way: the same orientation mirrors (head still toward the opponent)
	m := mk(.FDFA, 10)
	m.face = {-sim.FIXED_ONE, 0}
	pm := pose_for(&m, 1)
	testing.expect(t, pm.head.x < pm.pelvis.x)
}

@(test)
test_anim_kd_bone_lengths_finite_and_mirror_all_states_and_orientations :: proc(t: ^testing.T) {
	worst, mworst: f32
	for st in KD_STATES {
		for o in GROUNDED {
			for sf in 0 ..< 130 {
				f := mk_kd(st, i32(sf), o)
				if st == .Air_Hit {
					f.y = fixed(f32(max(0, 23 - sf)) * 0.02)
				}
				p := pose_for(&f, 0)
				testing.expect(t, finite(&p))
				worst = max(worst, bone_err(&p))
				// P1 / P2 mirror: rotated state gives the 180-degree rotated pose
				g := f
				g.pos = {-f.pos.x, -f.pos.z}
				g.face = {-f.face.x, -f.face.z}
				pg := pose_for(&g, 1)
				ja, jb := joints(&p), joints(&pg)
				for k in 0 ..< len(ja) {
					mworst = max(mworst, linalg.length(rot180(ja[k]) - jb[k]))
				}
				testing.expect(t, p.planted == pg.planted)
			}
		}
	}
	testing.expectf(t, worst < 2e-3, "bone length error %v", worst)
	testing.expectf(t, mworst < 1e-3, "mirror error %v", mworst)
}

@(test)
test_anim_kd_air_hit_rotates_down_and_follows_y :: proc(t: ^testing.T) {
	f0 := mk_kd(.Air_Hit, 0, .FUFT)
	f1 := mk_kd(.Air_Hit, 22, .FUFT)
	p0, p1 := pose_for(&f0, 0), pose_for(&f1, 0)
	testing.expect(t, p0.head.y - p0.pelvis.y > 0.5, "launch starts upright-ish")
	testing.expect(t, abs(p1.head.y - p1.pelvis.y) < 0.1, "ends flat")
	testing.expect(t, p1.head.x < p1.pelvis.x, "FUFT: head away from the opponent at the end")
	// the whole body rides on y
	hi := f0
	hi.y = fixed(0.4)
	ph := pose_for(&hi, 0)
	testing.expect(t, abs((ph.pelvis.y - p0.pelvis.y) - 0.4) < 2e-3)
	// limbs flail: the hands move between frames
	f2 := mk_kd(.Air_Hit, 3, .FUFT)
	f3 := mk_kd(.Air_Hit, 6, .FUFT)
	pa, pb := pose_for(&f2, 0), pose_for(&f3, 0)
	testing.expect(t, pa.hand[.L] != pb.hand[.L])
}

@(test)
test_anim_kd_bounce_squashes_then_settles_and_wake_rises :: proc(t: ^testing.T) {
	lo, hi: f32 = 99, -99
	for sf in 0 ..= sim.KD_BOUNCE_FRAMES {
		f := mk_kd(.Kd_Bounce, i32(sf), .FUFT)
		p := pose_for(&f, 0)
		lo, hi = min(lo, p.pelvis.y), max(hi, p.pelvis.y)
		testing.expect(t, p.pelvis.y >= 0.09, "pelvis never sinks into the floor")
	}
	testing.expect(t, hi - lo > 0.05, "visible bounce")
	last := mk_kd(.Kd_Bounce, sim.KD_BOUNCE_FRAMES, .FUFT)
	flat := mk(.FUFT, 0)
	pl, pf := pose_for(&last, 0), pose_for(&flat, 0)
	testing.expect(t, abs(pl.pelvis.y - pf.pelvis.y) < 0.02, "bounce ends at the lying height")
	// Wake_Stand: starts lying, ends standing
	w0 := mk_kd(.Wake_Stand, 0, .FUFT)
	w1 := mk_kd(.Wake_Stand, sim.WAKE_STAND_FRAMES, .FUFT)
	pw0, pw1 := pose_for(&w0, 0), pose_for(&w1, 0)
	testing.expect(t, abs(pw0.pelvis.y - pf.pelvis.y) < 1e-3 && pw0.head == pf.head)
	testing.expect(t, pw1.head.y > 1.4, "standing at the end of the rise")
	prev: f32 = -1
	for sf in 0 ..= sim.WAKE_STAND_FRAMES {
		f := mk_kd(.Wake_Stand, i32(sf), .FUFT)
		p := pose_for(&f, 0)
		testing.expect(t, p.head.y >= prev - 1e-4, "head height rises monotonically during the rise")
		prev = p.head.y
	}
}

@(test)
test_anim_kd_poisoned_orientation_never_nan :: proc(t: ^testing.T) {
	r := Rnd{0xBADC0DE}
	for _ in 0 ..< 5000 {
		f: sim.Fighter
		raw := cast(^[size_of(sim.Fighter) / 4]i32)&f
		for k in 0 ..< len(raw) {
			raw[k] = rnd_below(&r, 3) == 0 ? max(i32) : (rnd_below(&r, 2) == 0 ? i32(rnd(&r)) : min(i32))
		}
		ks := KD_STATES
		f.state = rand_state(&r, ks[:])
		p := pose_for(&f, int(rnd(&r) & 1))
		testing.expect(t, finite(&p))
	}
}

// ---- wakeup poses (sim states_wake.odin, ADR 0010) ----

@(private = "file")
WAKE_STATES :: [?]sim.Fighter_State {
	.Wake_Stand, .Wake_Crouch, .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R,
	.Quick_Back_Roll, .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Quick_Stand,
}

@(private = "file")
state_len :: proc(st: sim.Fighter_State) -> i32 {
	#partial switch st {
	case .Wake_Stand:
		return sim.WAKE_STAND_FRAMES
	case .Quick_Stand:
		return sim.QUICK_STAND_FRAMES
	case .Wake_Crouch:
		return sim.WAKE_CROUCH_FRAMES
	case .Roll_F, .Roll_B:
		return sim.ROLL_FRAMES
	case .Side_Roll_L, .Side_Roll_R:
		return sim.SIDE_ROLL_FRAMES
	case .Wake_Backdash:
		return sim.WAKE_BACKDASH_FRAMES
	case .Tech_Roll_L, .Tech_Roll_R:
		return sim.TECH_ROLL_FRAMES
	case .Quick_Back_Roll:
		return sim.QUICK_BACK_ROLL_FRAMES
	}
	return sim.attack_total(sim.attack_row(sim.wake_attack_id(st)))
}

// The state a mirrored (rotated 180 degrees) P2 shows for the same MOVE: the left / right rolls swap.
@(private = "file")
mirror_state :: proc(st: sim.Fighter_State) -> sim.Fighter_State {
	#partial switch st {
	case .Side_Roll_L:
		return .Side_Roll_R
	case .Side_Roll_R:
		return .Side_Roll_L
	case .Roll_FL:
		return .Roll_FR
	case .Roll_FR:
		return .Roll_FL
	case .Tech_Roll_L:
		return .Tech_Roll_R
	case .Tech_Roll_R:
		return .Tech_Roll_L
	}
	return st
}

@(test)
test_anim_wake_states_finite_bones_constant_floor_and_mirror :: proc(t: ^testing.T) {
	worst, mworst, floor_worst: f32 = 0, 0, 99
	for st in WAKE_STATES {
		for o in GROUNDED {
			for sf in 0 ..< state_len(st) + 2 {
				f := mk_kd(st, i32(sf), o)
				f.atk = sim.wake_attack_id(st)
				p := pose_for(&f, 0)
				testing.expectf(t, finite(&p), "%v sf %d non-finite", st, sf)
				worst = max(worst, bone_err(&p))
				for j in joints(&p) {
					floor_worst = min(floor_worst, j.y)
				}
				g := f
				g.state = mirror_state(st)
				g.pos = {-f.pos.x, -f.pos.z}
				g.face = {-f.face.x, -f.face.z}
				pg := pose_for(&g, 1)
				ja, jb := joints(&p), joints(&pg)
				for k in 0 ..< len(ja) {
					mworst = max(mworst, linalg.length(rot180(ja[k]) - jb[k]))
				}
			}
		}
	}
	testing.expectf(t, worst < 2e-3, "bone length error %v", worst)
	testing.expectf(t, mworst < 1e-3, "P1/P2 mirror error %v", mworst)
	testing.expectf(t, floor_worst > -0.02, "a joint sank %v m below the floor", floor_worst)
}

@(test)
test_anim_wake_rise_is_monotonic_and_ends_standing_or_crouched :: proc(t: ^testing.T) {
	for st in ([?]sim.Fighter_State{.Wake_Stand, .Wake_Crouch, .Quick_Stand}) {
		prev: f32 = -1
		for sf in 0 ..= state_len(st) {
			f := mk_kd(st, sf, .FDFA)
			p := pose_for(&f, 0)
			testing.expectf(t, p.head.y >= prev - 1e-4, "%v: head height must rise monotonically (sf %d)", st, sf)
			prev = p.head.y
		}
		end := mk_kd(st, state_len(st), .FDFA)
		pe := pose_for(&end, 0)
		if st == .Wake_Stand || st == .Quick_Stand {
			testing.expect(t, pe.head.y > 1.4)
		} else {
			testing.expect(t, pe.head.y > 0.9 && pe.head.y < 1.35, "ends in the crouch")
		}
		// a kneel in the middle: higher than lying, lower than the end
		mid := mk_kd(st, state_len(st) / 2, .FDFA)
		pm := pose_for(&mid, 0)
		testing.expect(t, pm.head.y > 0.3 && pm.head.y < pe.head.y)
	}
}

@(test)
test_anim_rolls_rotate_the_whole_body_about_the_right_axis :: proc(t: ^testing.T) {
	// Tumbles (Roll_F / Roll_B / Roll_FL / Roll_FR / Quick_Back_Roll): the head-pelvis vector turns through the vertical (head below the pelvis
	// at some point) in the forward-up plane. Log rolls (side / tech rolls, ADR 0032): the body lies along the forward axis and the shoulder
	// line turns through the vertical (one shoulder above the other, then the other way round) in the left-up plane. Face = +x, left = +z.
	for st in ([?]sim.Fighter_State{.Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll}) {
		minv, maxv: f32 = 99, -99
		minx, maxx, minz, maxz: f32 = 99, -99, 99, -99
		mins, maxs: f32 = 99, -99 // shoulder line: left minus right shoulder height
		n := state_len(st)
		for sf in n / 5 ..= n * 4 / 5 { // the turn itself (not the lying start / upright end)
			f := mk_kd(st, sf, .FUFT)
			p := pose_for(&f, 0)
			d := p.head - p.pelvis
			minv, maxv = min(minv, d.y), max(maxv, d.y)
			minx, maxx, minz, maxz = min(minx, d.x), max(maxx, d.x), min(minz, d.z), max(maxz, d.z)
			sh := p.shoulder[.L].y - p.shoulder[.R].y
			mins, maxs = min(mins, sh), max(maxs, sh)
		}
		log_roll := st == .Side_Roll_L || st == .Side_Roll_R || st == .Tech_Roll_L || st == .Tech_Roll_R
		if log_roll {
			testing.expectf(t, mins < -0.2 && maxs > 0.2, "%v: the shoulder line must turn over %v %v", st, mins, maxs)
			continue
		}
		testing.expectf(t, minv < -0.2 && maxv - minv > 0.4, "%v: the head must go over (upside down at some point) %v %v", st, minv, maxv)
		if st == .Roll_FL || st == .Roll_FR {
			testing.expectf(t, maxx - minx > 0.3 && maxz - minz > 0.3, "%v: tumbles diagonally (x range %v, z range %v)", st, maxx - minx, maxz - minz)
		} else {
			testing.expectf(t, maxx - minx > maxz - minz + 0.3, "%v: tumbles in the forward plane (x range %v, z range %v)", st, maxx - minx, maxz - minz)
		}
	}
	// Roll_F vs Roll_B turn opposite ways: head passes forward first for F, backward first for B
	a, b := mk_kd(.Roll_F, 9, .FUFT), mk_kd(.Roll_B, 9, .FUFT)
	pa, pb := pose_for(&a, 0), pose_for(&b, 0)
	testing.expect(t, (pa.head.x - pa.pelvis.x) * (pb.head.x - pb.pelvis.x) < 0)
	// Side_Roll_L vs R: opposite lateral direction (the shoulder line turns the other way)
	l, r := mk_kd(.Side_Roll_L, 9, .FUFT), mk_kd(.Side_Roll_R, 9, .FUFT)
	pl, pr := pose_for(&l, 0), pose_for(&r, 0)
	testing.expect(t, (pl.shoulder[.L].y - pl.shoulder[.R].y) * (pr.shoulder[.L].y - pr.shoulder[.R].y) < 0)
}

@(test)
test_anim_wake_attack_tip_matches_sim_hit_volume :: proc(t: ^testing.T) {
	limbs := [sim.Fighter_State]Limb{}
	_ = limbs
	for st in ([?]sim.Fighter_State{.Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick}) {
		id := sim.wake_attack_id(st)
		row := sim.attack_row(id)
		limb: Limb = st == .Wake_Mid_Kick || st == .Spring_Kick ? .Foot_R : .Foot_L
		for facing in ([?][2]f32{{0.6, 0.8}, {0, -1}, {-1, 0}}) {
			for sf in 0 ..< sim.attack_total(row) {
				f := mk_kd(st, sf, .FUFA)
				f.atk = id
				f.pos = {fixed(1.25), fixed(-0.75)}
				f.face = {fixed(facing.x), fixed(facing.y)} // not necessarily toward any opponent
				p := pose_for(&f, 0)
				tip := limb_tip(&p, limb)
				if c, _, y0, y1, ok := sim.attack_volume(&f); ok {
					dh := math.sqrt((tip.x - anim.test_fx(c.x)) * (tip.x - anim.test_fx(c.x)) + (tip.z - anim.test_fx(c.z)) * (tip.z - anim.test_fx(c.z)))
					testing.expectf(t, dh < 0.05, "%v sf %d: tip %v m from the hit-volume centre", st, sf, dh)
					testing.expectf(t, tip.y >= anim.test_fx(y0) - 0.005 && tip.y <= anim.test_fx(y1) + 0.005, "%v sf %d: tip height %v outside band", st, sf, tip.y)
					testing.expect(t, p.striking[limb])
				} else {
					testing.expectf(t, !p.striking[limb], "%v sf %d striking flagged outside the active frames", st, sf)
				}
			}
		}
	}
}

@(test)
test_anim_fighter_not_facing_the_opponent_is_drawn_along_face :: proc(t: ^testing.T) {
	// ADR 0011: the pose depends on `face` only. A fighter facing +z (away from an opponent on the x axis) has its
	// forward / left axes rotated with it; the head sits over the pelvis and the feet point along face.
	f := mk(.Neutral, 0)
	f.face = {0, sim.FIXED_ONE}
	f.pos = {fixed(-1), 0}
	p := pose_for(&f, 0)
	testing.expect(t, abs(p.head.x - p.pelvis.x) < 0.2, "upright")
	testing.expect(t, p.hand[.L].z > p.pelvis.z, "guard hands are in front of the pelvis along +z")
	testing.expect(t, abs(p.foot[.L].x - p.foot[.R].x) > 0.2, "feet are spread across the facing axis (x)")
	g := f
	g.face = {sim.FIXED_ONE, 0}
	pg := pose_for(&g, 0)
	testing.expect(t, abs(pg.foot[.L].z - pg.foot[.R].z) > 0.2)
	// finite for a zero / huge face
	f.face = {}
	pz := pose_for(&f, 0)
	testing.expect(t, finite(&pz))
	f.face = {max(sim.Fixed), min(sim.Fixed)}
	ph := pose_for(&f, 0)
	testing.expect(t, finite(&ph))
}

@(test)
test_anim_state_notes_cover_the_wake_states :: proc(t: ^testing.T) {
	for st in WAKE_STATES {
		f := mk(st, 3)
		testing.expectf(t, len(state_note(&f)) > 0, "%v has no on-screen note", st)
	}
	for st in GROUNDED {
		f := mk(st, 3)
		testing.expect(t, len(state_note(&f)) > 0)
	}
}

// ---- crouch movement poses (sim Crouch_Walk / Crouch_Dash, ADR 0012) ----

@(test)
test_anim_crouch_walk_alternates_low_feet_and_keeps_the_crouch_height :: proc(t: ^testing.T) {
	crouch := mk(.Crouch, 5)
	pc := pose_for(&crouch, 0)
	speed := anim.test_fx(sim.CROUCH_WALK_SPEED)
	prev_pl: [Side]bool
	last: Side
	lifts := 0
	for sf in 0 ..< 300 {
		f := mk(.Crouch_Walk, i32(sf))
		f.pos.x = fixed(speed * f32(sf))
		p := pose_for(&f, 0)
		testing.expect(t, p.gait || sf < 4)
		testing.expectf(t, abs(p.head.y - pc.head.y) < 0.08, "sf %d head %v vs crouch %v: the walk must stay as low as a crouch", sf, p.head.y, pc.head.y)
		testing.expect(t, p.head.y < 1.15)
		if sf >= 6 {
			for s in Side {
				testing.expectf(t, p.foot[s].y < FOOT_REST + 0.08, "sf %d: a crouch-walk foot lifted to %v m", sf, p.foot[s].y)
				if prev_pl[s] && !p.planted[s] {
					if lifts > 0 {testing.expectf(t, s != last, "feet did not alternate at lift %d", lifts)}
					last = s
					lifts += 1
				}
			}
		}
		prev_pl = p.planted
	}
	testing.expect(t, lifts >= 10)
}

@(test)
test_anim_crouch_dash_lunges_low_and_returns_to_the_crouch :: proc(t: ^testing.T) {
	crouch := mk(.Crouch, 5)
	pc := pose_for(&crouch, 0)
	mid := mk(.Crouch_Dash, sim.CROUCH_DASH_FRAMES / 2)
	pm := pose_for(&mid, 0)
	testing.expect(t, pm.head.y < 1.15, "the dash keeps the crouch height (it crushes highs)")
	testing.expect(t, pm.foot[.L].x > pc.foot[.L].x + 0.20, "front foot reaches forward") // measured 0.22 / 0.14 m; 0.25 / 0.20 before ADR 0025 (the old kneeling lunge)
	testing.expect(t, pm.foot[.R].x < pc.foot[.R].x - 0.12, "back foot trails")
	testing.expect(t, !pm.planted[.L] && !pm.planted[.R], "mid-slide nothing is planted")
	for sf in ([?]i32{0, sim.CROUCH_DASH_FRAMES}) {
		e := mk(.Crouch_Dash, sf)
		pe := pose_for(&e, 0)
		testing.expectf(t, linalg.length(pe.head - pc.head) < 0.02, "sf %d: the dash starts / ends in the crouch", sf)
	}
	for sf in i32(0) ..= sim.CROUCH_DASH_FRAMES + 3 { // out-of-range frames stay finite
		f := mk(.Crouch_Dash, sf)
		p := pose_for(&f, 1)
		testing.expect(t, finite(&p))
	}
}

@(test)
test_anim_state_notes_cover_the_crouch_movement_states :: proc(t: ^testing.T) {
	for st in ([?]sim.Fighter_State{.Crouch_Walk, .Crouch_Dash}) {
		f := mk(st, 3)
		testing.expectf(t, len(state_note(&f)) > 0, "%v has no on-screen note", st)
	}
}

@(test)
test_anim_state_notes_cover_the_back_turned_and_landing_states :: proc(t: ^testing.T) {
	for st in ([?]sim.Fighter_State{.Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch, .Landing}) {
		f := mk(st, 0, 1)
		testing.expectf(t, len(state_note(&f)) > 0, "%v has no on-screen note", st)
	}
}
