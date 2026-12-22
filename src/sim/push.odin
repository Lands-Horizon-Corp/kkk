package sim

// Space: orbit projection, body push (pushbox), arena wall and facing. All fixed-point, pure.

// Re-project `p` onto the circle around `center` with the radius of `from`.
// Keeps sidestep/sidewalk distance constant (orbit). Uses pre-step positions.
@(private)
orbit_project :: proc "contextless" (from, center, p: Vec2) -> Vec2 {
	r := vec2_length(vec2_sub(from, center))
	if r == 0 {return p}
	n := vec2_normalize(vec2_sub(p, center))
	return vec2_add(center, vec2_scale(n, r))
}

// Wall slide (ADR 0014): a Sidestep / Sidewalk step that ends outside the arena keeps only the part of its velocity
// that runs along the boundary (the outward normal component is removed), then the chord overshoot is projected back
// onto ARENA_RADIUS. Nothing leaves the arena, nothing divides by zero, and the pushbox solver still runs afterwards.
@(private)
wall_slide :: proc "contextless" (from, p: Vec2) -> Vec2 {
	if vec2_length(p) <= ARENA_RADIUS {return p}
	n := vec2_normalize(p) // |p| > ARENA_RADIUS > 0 here, so n is a unit vector
	v := vec2_sub(p, from)
	outward := (i64(v.x) * i64(n.x) + i64(v.z) * i64(n.z)) >> FIXED_SHIFT
	if outward > 0 {
		v = vec2_sub(v, vec2_scale(n, fixed_sat(outward)))
	}
	return clamp_arena(vec2_add(from, v))
}

@(private)
clamp_arena :: proc "contextless" (p: Vec2) -> Vec2 {
	if vec2_length(p) <= ARENA_RADIUS {return p}
	return vec2_scale(vec2_normalize(p), ARENA_RADIUS)
}

// Pushbox overlap of the pair: unit axis a -> b (falls back to +x when stacked) and how deep
// they overlap. ok = false when they do not overlap.
@(private)
overlap_axis :: proc "contextless" (a, b: Vec2) -> (n: Vec2, overlap: i64, ok: bool) {
	delta := vec2_sub(b, a)
	dist := vec2_length(delta)
	min_dist := Fixed(PUSHBOX_MIN_DIST)
	if dist >= min_dist {return}
	n = vec2_normalize(delta)
	if n.x == 0 && n.z == 0 {
		n = {FIXED_ONE, 0}
	}
	return n, i64(min_dist - dist), true
}

// Push the pair apart along their connecting line. Weights are in
// {0, 1, 2} halves: (1,1) = symmetric split, (2,0) = only a moves, etc.
@(private)
separate :: proc "contextless" (a, b: ^Vec2, wa, wb: i64) {
	n, overlap, ok := overlap_axis(a^, b^)
	if !ok {return}
	half := (overlap + 1) / 2 // round up so rounding never leaves overlap
	a^ = vec2_sub(a^, vec2_scale(n, fixed_sat(half * wa)))
	b^ = vec2_add(b^, vec2_scale(n, fixed_sat(half * wb)))
}

// Body push: `a_pusher` says which fighter is the Walk_F walker. The overlap is split
// PUSH_DEFENDER_PCT / rest along r (role based, never by player index); the walker takes
// the remainder so the overlap is fully resolved.
@(private)
separate_push :: proc "contextless" (a, b: ^Vec2, a_pusher: bool) {
	n, overlap, ok := overlap_axis(a^, b^)
	if !ok {return}
	defender := overlap * PUSH_DEFENDER_PCT / 100
	pusher := overlap - defender
	sa := a_pusher ? pusher : defender
	sb := a_pusher ? defender : pusher
	a^ = vec2_sub(a^, vec2_scale(n, fixed_sat(sa)))
	b^ = vec2_add(b^, vec2_scale(n, fixed_sat(sb)))
}

// Rolls and the spring kick move a body INTO the other one on purpose; they yield the whole overlap.
@(private)
yields_to_pushbox :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Spring_Kick:
		return true
	}
	return false
}

// Walk_F and Crouch_Walk are the two body-pushing walks (the 85 / 15 shove). Dashes separate symmetrically.
@(private)
is_walker :: proc "contextless" (st: Fighter_State) -> bool {
	return st == .Walk_F || st == .Crouch_Walk
}

// Pushbox, then arena, then resolve any overlap the wall re-created by moving only the fighter
// nearer the center. `np` = the proposed positions of this step (updated in place).
@(private)
resolve_bodies :: proc "contextless" (s: ^Game_State, np: ^[2]Vec2) {
	w0 := is_walker(s.fighters[0].state)
	w1 := is_walker(s.fighters[1].state)
	y0 := yields_to_pushbox(s.fighters[0].state)
	y1 := yields_to_pushbox(s.fighters[1].state)
	switch {
	case y0 && !y1: // a roller / springer never shoves the other body: it stops at the 0.90 m pushbox
		separate(&np[0], &np[1], 2, 0)
	case y1 && !y0:
		separate(&np[0], &np[1], 0, 2)
	case w0 && !w1:
		separate_push(&np[0], &np[1], true)
	case w1 && !w0:
		separate_push(&np[0], &np[1], false)
	case:
		separate(&np[0], &np[1], 1, 1)
	}
	// Wall re-creation: bounded clamp/separate loop (the fighter nearer the center absorbs the
	// overlap; both at the same radius split it). Converges to <= 1/256 m in the same step.
	for iter in 0 ..< WALL_ITERS {
		np[0] = clamp_arena(np[0])
		np[1] = clamp_arena(np[1])
		// 1st pass always runs; later passes only while overlap remains beyond the tolerance
		if iter > 0 && vec2_length(vec2_sub(np[1], np[0])) >= Fixed(PUSHBOX_MIN_DIST) - WALL_TOL {break}
		l0 := vec2_length(np[0])
		l1 := vec2_length(np[1])
		if l0 < l1 {
			separate(&np[0], &np[1], 2, 0)
		} else if l1 < l0 {
			separate(&np[0], &np[1], 0, 2)
		} else {
			separate(&np[0], &np[1], 1, 1)
		}
	}
	np[0] = clamp_arena(np[0])
	np[1] = clamp_arena(np[1])
}

// Facing is locked while airborne (takeoff facing), during a sane Attack (the hit volume
// follows the facing the move started with, so a sidestep / sidewalk can evade it) and through
// the whole knockdown loop (the orientation is relative to the attacker at impact).
@(private)
face_free :: proc "contextless" (f: ^Fighter) -> bool {
	if f.state == .Attack || wake_attack_id(f.state) != 0 || is_lockout_state(f.state) {
		// locked only while the stored facing is a sane unit vector (hostile / zero state re-aims)
		l2 := i64(f.face.x) * i64(f.face.x) + i64(f.face.z) * i64(f.face.z)
		one := i64(FIXED_ONE) * i64(FIXED_ONE)
		return l2 < one * 9 / 10 || l2 > one * 11 / 10
	}
	return f.state != .Jump
}

// Facing (ADR 0011, instant snap, no auto-tracking): in step() a fighter's `face` changes ONLY when
//  - it ends the step in Walk_F, Crouch_Walk, Crouch_Dash, Dash_F, Run, Sidestep or Sidewalk (every step: aimed at the opponent's final position;
//    the fighter who MOVES always faces the opponent, also while orbiting; a back-turned sidestepper keeps its facing, ADR 0014),
//  - an Attack / wake attack starts (once, aimed at the opponent's start-of-step position, see starts_attack),
//  - its stored face is not a sane unit vector (hostile / zero state: re-aimed).
// Everything else keeps its facing, so an idle fighter does not turn while the opponent orbits.
@(private)
realign_facing :: proc "contextless" (s: ^Game_State) {
	d := vec2_normalize(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	if d.x == 0 && d.z == 0 {
		d = {FIXED_ONE, 0}
	}
	for i in 0 ..< 2 {
		f := &s.fighters[i]
		l2 := i64(f.face.x) * i64(f.face.x) + i64(f.face.z) * i64(f.face.z)
		one := i64(FIXED_ONE) * i64(FIXED_ONE)
		insane := l2 < one * 9 / 10 || l2 > one * 11 / 10
		toward := i == 0 ? d : vec2_neg(d)
		mover := f.state == .Walk_F || f.state == .Crouch_Walk || f.state == .Crouch_Dash || f.state == .Dash_F || f.state == .Run
		// a sidestepper tracks the opponent, except one that started back-turned: it keeps its facing until the
		// opponent is back in the front hemisphere (dot above BT_EXIT_DOT), then the usual snap applies (ADR 0014)
		side := false
		if f.state == .Sidestep || f.state == .Sidewalk {
			dd, ok := bt_dot(f.face, toward)
			side = !ok || dd > BT_EXIT_DOT
		}
		if insane || mover || side {
			f.face = toward
		}
	}
}

// True on the step an Attack or wake attack was entered (state_frame is still 0): the facing is aimed
// once, then locked for the whole move.
@(private)
starts_attack :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state_frame == 0 && (f.state == .Attack || wake_attack_id(f.state) != 0)
}

// Aims each fighter at the other unless its facing is locked (init / tests / reset: NOT used by step).
@(private)
update_facing :: proc "contextless" (s: ^Game_State) {
	d := vec2_normalize(vec2_sub(s.fighters[1].pos, s.fighters[0].pos))
	if d.x == 0 && d.z == 0 {
		d = {FIXED_ONE, 0}
	}
	if face_free(&s.fighters[0]) {
		s.fighters[0].face = d
	}
	if face_free(&s.fighters[1]) {
		s.fighters[1].face = vec2_neg(d)
	}
}
