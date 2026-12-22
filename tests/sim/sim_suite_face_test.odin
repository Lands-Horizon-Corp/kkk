package sim_tests

// CATEGORY: FACE. Facing and realignment (ADR 0011, docs/systems/facing.md): `face` is no longer re-aimed
// every step. A fighter turns to the opponent (instant snap) only while it walks forward, dashes, runs,
// sidesteps or sidewalks (the mover always faces the opponent), and once when an attack starts. Everything
// else keeps its facing. make test-cat CAT=face

import "core:testing"

FACE_STALE :: Vec2{0, FIXED_ONE} // an old facing 90 degrees off the opponent line (opponent on the x axis)

face_toward :: proc(s: ^Game_State, idx: int) -> Vec2 {
	d := vec2_normalize(vec2_sub(s.fighters[1 - idx].pos, s.fighters[idx].pos))
	return d
}

face_duel :: proc() -> (s: Game_State) {
	duel_init(&s)
	return
}

// Runs fighter `idx` with a P1-style input (mirrored for P2), the other idle.
face_step :: proc(s: ^Game_State, idx: int, inp: Input) {
	in2: [2]Input
	in2[idx] = idx == 0 ? inp : mirror(inp)
	step(s, in2)
}

// P1 sidesteps (u,u) and keeps holding up = sidewalk around P2: P1 faces P2 on every tick it moves sideways,
// idle P2 never turns, and the orbit really goes around (many degrees).
@(test)
test_face_happy_orbiting_mover_faces_opponent_idle_one_does_not_turn :: proc(t: ^testing.T) {
	for dir in 0 ..< 2 { // 0 = u (background), 1 = d (foreground)
		for idx in 0 ..< 2 {
			s := face_duel()
			p2_face := s.fighters[1 - idx].face
			key := dir == 0 ? KU : KD
			moved := 0
			max_ang: f32
			start := vec2_sub(s.fighters[idx].pos, s.fighters[1 - idx].pos)
			for i in 0 ..< 700 {
				inp: Input = {}
				if i == 0 || i == 2 {inp = key} else if i > 2 {inp = key}
				face_step(&s, idx, inp)
				f := &s.fighters[idx]
				if f.state == .Sidestep || f.state == .Sidewalk {
					moved += 1
					testing.expectf(t, f.face == face_toward(&s, idx), "mover faces the opponent every tick (P%d step %d %v)", idx + 1, i, f.state)
				}
				testing.expect_value(t, s.fighters[1 - idx].face, p2_face)
				cur := vec2_sub(f.pos, s.fighters[1 - idx].pos)
				dot := f32(i64(cur.x) * i64(start.x) + i64(cur.z) * i64(start.z)) / (65536.0 * 65536.0)
				max_ang = max(max_ang, 1 - dot / (vec2_length_f(cur) * vec2_length_f(start)))
			}
			testing.expect(t, moved > 200, "the orbit ran")
			testing.expectf(t, max_ang > 1.5, "orbited far around the opponent (1 - cos = %v)", max_ang)
		}
	}
}

vec2_length_f :: proc(v: Vec2) -> f32 {
	x, z := f32(v.x) / 65536.0, f32(v.z) / 65536.0
	return max(f32(sqrt_f(x * x + z * z)), 1e-6)
}

sqrt_f :: proc(x: f32) -> f32 {
	r := x
	if r <= 0 {return 0}
	for _ in 0 ..< 20 {
		r = 0.5 * (r + x / r)
	}
	return r
}

// An idle fighter keeps whatever facing it had, for every number of steps and wherever the opponent goes.
@(test)
test_face_happy_idle_keeps_its_facing_while_the_other_orbits :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		s := face_duel()
		s.fighters[1 - idx].face = FACE_STALE
		for i in 0 ..< 300 {
			face_step(&s, idx, i < 2 || i == 2 ? KU : KU)
			testing.expect_value(t, s.fighters[1 - idx].face, FACE_STALE)
			testing.expect_value(t, s.fighters[1 - idx].state, Fighter_State.Neutral)
		}
	}
}

// The non-mover realigns on the actions of the list.
@(test)
test_face_happy_realign_on_walk_forward_dash_run_and_attack_start :: proc(t: ^testing.T) {
	for idx in 0 ..< 2 {
		// Walk_F
		s := face_duel()
		s.fighters[idx].face = FACE_STALE
		face_step(&s, idx, Input{.Right})
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Walk_F)
		testing.expect_value(t, s.fighters[idx].face, face_toward(&s, idx))
		// Dash_F (f,f)
		s = face_duel()
		s.fighters[idx].face = FACE_STALE
		face_step(&s, idx, Input{.Right})
		face_step(&s, idx, {})
		face_step(&s, idx, Input{.Right})
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Dash_F)
		testing.expect_value(t, s.fighters[idx].face, face_toward(&s, idx))
		// Run (f,f hold)
		s = face_duel()
		s.fighters[idx].pos.x = idx == 0 ? fixed_neg(FIXED_ONE * 3) : FIXED_ONE * 3
		s.fighters[1 - idx].pos.x = idx == 0 ? FIXED_ONE * 3 : fixed_neg(FIXED_ONE * 3)
		s.fighters[idx].face = FACE_STALE
		face_step(&s, idx, Input{.Right})
		face_step(&s, idx, {})
		ran := false
		for _ in 0 ..< 40 {
			face_step(&s, idx, Input{.Right})
			if s.fighters[idx].state == .Run {
				ran = true
				testing.expect_value(t, s.fighters[idx].face, face_toward(&s, idx))
			}
		}
		testing.expect(t, ran)
		// attack start: aimed once at the start-of-step opponent position, then locked
		s = face_duel()
		s.fighters[idx].face = FACE_STALE
		face_step(&s, idx, Input{.B1})
		testing.expect_value(t, s.fighters[idx].state, Fighter_State.Attack)
		aim := s.fighters[idx].face
		testing.expect(t, aim != FACE_STALE && aim.x != 0)
		s.fighters[1 - idx].pos.z = FIXED_ONE // the opponent steps aside: the attacker keeps the aim
		for _ in 0 ..< 3 {
			face_step(&s, idx, {})
			testing.expect_value(t, s.fighters[idx].face, aim)
		}
	}
}

// States that keep the facing (spec 1.2): nothing turns them.
@(test)
test_face_happy_locked_states_keep_the_stale_facing :: proc(t: ^testing.T) {
	Case :: struct {
		name: string,
		want: Fighter_State,
		seq:  [4]Input,
		n:    int,
	}
	cases := [?]Case {
		{"Walk_B", .Walk_B, {Input{.Left}, {}, {}, {}}, 1},
		{"Crouch", .Crouch, {KD, {}, {}, {}}, 1},
		{"Crouch_Block", .Crouch_Block, {DB, {}, {}, {}}, 1},
		{"Backdash", .Backdash, {Input{.Left}, {}, Input{.Left}, {}}, 3},
		{"Jump", .Jump, {KU, {}, {}, {}}, 1},
	}
	for c in cases {
		for idx in 0 ..< 2 {
			s := face_duel()
			s.fighters[idx].face = FACE_STALE
			seen := false
			for i in 0 ..< 120 {
				inp: Input = {}
				if i < c.n {inp = c.seq[i]} else if c.want == .Walk_B || c.want == .Crouch || c.want == .Crouch_Block || c.want == .Jump {inp = c.seq[0]}
				if c.want == .Jump && i > PREJUMP_FRAMES + 2 {inp = {}}
				face_step(&s, idx, inp)
				if s.fighters[idx].state == c.want {
					seen = true
					testing.expectf(t, s.fighters[idx].face == FACE_STALE, "%s keeps its facing (P%d step %d)", c.name, idx + 1, i)
				}
			}
			testing.expectf(t, seen, "%s was reached", c.name)
		}
	}
	// knockdown family and rolls
	for idx in 0 ..< 2 {
		s := wk_lie(idx, .FUFT)
		s.fighters[idx].face = FACE_STALE
		for i in 0 ..< 40 {
			wk_step(&s, idx, i < 8 ? Input{.Right} : Input{})
			testing.expectf(t, s.fighters[idx].face == FACE_STALE, "grounded / roll states keep the facing (P%d step %d %v)", idx + 1, i, s.fighters[idx].state)
		}
	}
}

// P1 / P2 mirror: mirrored inputs give mirrored positions and faces, including the stale one.
@(test)
test_face_happy_mirror_symmetry :: proc(t: ^testing.T) {
	a, b := face_duel(), face_duel()
	seq := [?]Input{KU, {}, KU, KU, KU, {}, Input{.Right}, Input{.Right}, {}, Input{.Right}, Input{.B2}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}}
	for k in 0 ..< 200 {
		inp := seq[k % len(seq)]
		step(&a, {inp, {}})
		step(&b, {{}, mirror(inp)})
		pa, pb := a.fighters[0], b.fighters[1]
		testing.expectf(t, pa.state == pb.state && pa.pos.x == fixed_neg(pb.pos.x) && pa.pos.z == pb.pos.z, "state / position mirror at %d", k)
		testing.expectf(t, pa.face.x == fixed_neg(pb.face.x) && pa.face.z == pb.face.z, "face mirror at %d: %v vs %v", k, pa.face, pb.face)
	}
}

// Hostile facing: zero or huge vectors are re-aimed at the opponent, never propagate.
@(test)
test_face_poison_zero_and_huge_face_are_reaimed :: proc(t: ^testing.T) {
	bad := [?]Vec2{{0, 0}, {max(Fixed), max(Fixed)}, {min(Fixed), 7}, {FIXED_ONE * 5, 0}, {1, 1}}
	for v in bad {
		for idx in 0 ..< 2 {
			s := face_duel()
			s.fighters[idx].face = v
			face_step(&s, idx, {})
			g := s.fighters[idx].face
			l2 := i64(g.x) * i64(g.x) + i64(g.z) * i64(g.z)
			one := i64(FIXED_ONE) * i64(FIXED_ONE)
			testing.expectf(t, g == face_toward(&s, idx) || (l2 >= one * 9 / 10 && l2 <= one * 11 / 10), "face %v not sane after a step: %v", v, g)
		}
	}
	// zero-value fighters keep stepping with a sane facing
	s: Game_State
	for _ in 0 ..< 5 {
		step(&s, {})
	}
	for i in 0 ..< 2 {
		f := s.fighters[i].face
		l2 := i64(f.x) * i64(f.x) + i64(f.z) * i64(f.z)
		testing.expect(t, l2 > i64(FIXED_ONE) * i64(FIXED_ONE) * 9 / 10)
	}
}

// Chaos: random inputs for both fighters, the facing is always a unit vector, pushes / walls unaffected (check_invariants).
@(test)
test_face_chaos_facing_stays_unit_length_under_fuzz :: proc(t: ^testing.T) {
	r := rng_seed(777)
	fz := atk_fuzz_pair()
	s := face_duel()
	for k in 0 ..< 20000 {
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
		for i in 0 ..< 2 {
			f := s.fighters[i].face
			l2 := i64(f.x) * i64(f.x) + i64(f.z) * i64(f.z)
			one := i64(FIXED_ONE) * i64(FIXED_ONE)
			if l2 < one * 98 / 100 || l2 > one * 102 / 100 {
				testing.expectf(t, false, "face length^2 %d at %d (P%d %v)", l2, k, i + 1, s.fighters[i].state)
				return
			}
		}
		if msg := check_invariants(&s, k + 1); len(msg) > 0 {
			testing.expectf(t, false, "invariant: %s", msg)
			return
		}
	}
}

// Rollback with the orbit inside the rewound window: snapshot in the middle of the orbit, replay, same hash.
@(test)
test_face_sync_rollback_with_the_orbit_inside_the_window :: proc(t: ^testing.T) {
	s := face_duel()
	snap: Game_State
	inputs: [400][2]Input
	for k in 0 ..< len(inputs) {
		inputs[k] = {k < 2 || k == 2 ? KU : KU, k > 200 && k < 215 ? Input{.Left} : Input{}}
	}
	for k in 0 ..< len(inputs) {
		if k == 100 {snap = s}
		step(&s, inputs[k])
	}
	end := state_hash(&s)
	s = snap
	for k in 100 ..< len(inputs) {
		step(&s, inputs[k])
	}
	testing.expect_value(t, state_hash(&s), end)
}

// Hit geometry from the side after the orbit: a fighter that kept its old facing is still hit (the hurt volume
// is a cylinder), and its own attack goes where it aimed at the start.
@(test)
test_face_happy_hit_from_the_side_after_the_orbit :: proc(t: ^testing.T) {
	s := face_duel()
	// P1 orbits to the side of P2 (P2 idle, still facing -x)
	for i in 0 ..< 120 {
		step(&s, {KU, {}})
		_ = i
	}
	testing.expect(t, s.fighters[1].face == Vec2{fixed_neg(FIXED_ONE), 0})
	step(&s, {{}, {}})
	for s.fighters[0].state != .Neutral {
		step(&s, {{}, {}})
	}
	// P1 attacks: aimed at P2 at the start; the hit connects although P2 faces away from P1
	hit := false
	for i in 0 ..< 40 {
		step(&s, {i == 0 ? Input{.B2} : Input{}, {}})
		if s.fighters[1].state == .Hit_Stun || s.fighters[1].state == .Block_Stun {hit = true}
	}
	testing.expect(t, hit, "the attack connected from the side")
}
