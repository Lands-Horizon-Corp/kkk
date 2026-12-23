// Procedural humanoid rig (ADR 0008). RENDER-ONLY: reads a sim.Fighter, returns joint positions.
// Floats are allowed here (never in src/sim). No sokol imports, no state: pose_for is a PURE FUNCTION
// of the fighter's sim fields, so replays / rollback / LOW LATENCY vs SMOOTH all draw the same figure.
//
// Coordinates: WORLD = sim space (x, y up, z); the renderer maps (x, y, z) -> (x, y, -z).
// LOCAL (used while building) = (forward along face, left, up); left = perp(face) = (-face.z, face.x).
package anim

import "core:math"
import "core:math/linalg"
import "../sim"

V3 :: [3]f32

Side :: enum u8 {
	L,
	R,
}

// Attack buttons: B1 = left hand, B2 = right hand, B3 = left foot, B4 = right foot.
Limb :: enum u8 {
	Hand_L,
	Hand_R,
	Foot_L,
	Foot_R,
}

// ---- Fixed bone lengths (metres). A standing figure is ~1.8 m tall (matches HURT_STAND_H). ----
TORSO_LEN :: 0.56 // pelvis -> chest (shoulder line centre)
NECK_LEN :: 0.12 // chest -> neck
HEAD_LEN :: 0.14 // neck -> head centre
HEAD_RADIUS :: 0.11
SHOULDER_HALF :: 0.20 // chest -> each shoulder
HIP_HALF :: 0.10 // pelvis -> each hip
UPPER_ARM :: 0.31
FOREARM :: 0.29
THIGH :: 0.45
SHIN :: 0.45
FOOT_REST :: 0.045 // foot joint (ankle) height when planted
STAND_H :: 0.88 // pelvis height, standing

Pose :: struct {
	pelvis, chest, neck, head: V3,
	shoulder, elbow, hand:     [Side]V3,
	hip, knee, foot:           [Side]V3,
	planted:                   [Side]bool, // foot is in ground contact (stance), not swinging / airborne
	striking:                  [Limb]bool, // this limb's hit volume is live (sim attack_active)
	phase:                     f32, // stride phase in cycles [0,1) for gait states, else 0
	gait:                      bool, // a walk/run/side cycle is driving the feet
}

// Everything the solver needs, in LOCAL coordinates (forward, left, up).
@(private)
Spec :: struct {
	pelvis:                 V3,
	lean_f, lean_l, twist:  f32, // torso lean forward / left (rad), shoulder yaw (rad, + = left shoulder forward)
	tilt:                   f32, // whole torso chain rotated about the left axis (rad): +pi/2 = head forward and horizontal, -pi/2 = head back
	roll:                   f32, // whole torso chain (and the shoulder / hip lines) rotated about the forward axis (rad): + = head toward the left
	foot, hand:             [Side]V3,
	planted:                [Side]bool,
	striking:               [Limb]bool,
	phase:                  f32,
	gait:                   bool,
	knee_out:               f32, // extra outward knee pole (0 = the walking default): a wide squat points the knees over the toes, not at the camera
	elbow_out:              f32, // extra outward elbow pole (0 = the default, pointing down and back): arms that hang straight down (a tucked ball) must not flip
	pole_pitch:             f32, // 0..1: share of the tilt that the followed poles turn by (a log roll turns them about the forward axis only)
	pole_follow:            f32, // 0..1: the elbow / knee poles turn with the body (tilt, roll) instead of staying in the upright frame (rolls: the knees must not flip as the body goes over)
	leg_fix:                f32, // 0..1: stabilise the knee pole when the leg points nearly along it (crouch dash lunge); blended like any field
}

@(private)
fx :: #force_inline proc "contextless" (x: sim.Fixed) -> f32 {
	return f32(i32(x)) / 65536
}

@(private)
smooth :: #force_inline proc "contextless" (t_in: f32) -> f32 {
	t := clamp(t_in, 0, 1)
	return t * t * (3 - 2 * t)
}

@(private)
lerp :: #force_inline proc "contextless" (a, b: $T, t: f32) -> T {
	return a + (b - a) * t
}

@(private)
lerp_spec :: proc "contextless" (a, b: Spec, t_in: f32) -> Spec {
	t := clamp(t_in, 0, 1)
	s := b
	s.pelvis = lerp(a.pelvis, b.pelvis, t)
	s.lean_f = lerp(a.lean_f, b.lean_f, t)
	s.lean_l = lerp(a.lean_l, b.lean_l, t)
	s.twist = lerp(a.twist, b.twist, t)
	s.tilt = lerp(a.tilt, b.tilt, t)
	s.roll = lerp(a.roll, b.roll, t)
	s.leg_fix = lerp(a.leg_fix, b.leg_fix, t)
	s.pole_follow = lerp(a.pole_follow, b.pole_follow, t)
	s.pole_pitch = lerp(a.pole_pitch, b.pole_pitch, t)
	s.elbow_out = lerp(a.elbow_out, b.elbow_out, t)
	s.knee_out = lerp(a.knee_out, b.knee_out, t)
	for side in Side {
		s.foot[side] = lerp(a.foot[side], b.foot[side], t)
		s.hand[side] = lerp(a.hand[side], b.hand[side], t)
		s.planted[side] = t >= 0.5 ? b.planted[side] : a.planted[side]
	}
	return s
}

// Rotation about the left axis (pitch): +a tips the up vector toward the front (same convention as Spec.tilt).
@(private)
rot_pitch :: proc "contextless" (v: V3, a: f32) -> V3 {
	c, sn := math.cos(a), math.sin(a)
	return {v.x * c + v.z * sn, v.y, -v.x * sn + v.z * c}
}

// Rotation about the forward axis (roll): +a tips the up vector toward the LEFT (same convention as Spec.roll).
@(private)
rot_roll :: proc "contextless" (v: V3, a: f32) -> V3 {
	c, sn := math.cos(a), math.sin(a)
	return {v.x, v.y * c + v.z * sn, -v.y * sn + v.z * c}
}

// Torso chain in local space. Bone lengths are exact: each step is a unit direction times a constant.
@(private)
torso_pts :: proc "contextless" (s: ^Spec) -> (chest, neck, head: V3) {
	dir :: proc "contextless" (lf, ll, tilt, roll: f32) -> V3 {
		d := linalg.normalize(V3{math.sin(lf), math.sin(ll), 1})
		c, sn := math.cos(tilt), math.sin(tilt)
		return rot_roll({d.x * c + d.z * sn, d.y, -d.x * sn + d.z * c}, roll)
	}
	chest = s.pelvis + dir(s.lean_f, s.lean_l, s.tilt, s.roll) * TORSO_LEN
	neck = chest + dir(s.lean_f * 0.7, s.lean_l * 0.7, s.tilt, s.roll) * NECK_LEN
	head = neck + dir(s.lean_f * 0.35, s.lean_l * 0.35, s.tilt, s.roll) * HEAD_LEN
	return
}

// Two-bone IK. Returns the middle joint (elbow / knee) and the end effector. If the target is
// out of reach it is clamped to the reachable shell, so bone lengths NEVER change.
@(private)
ik2 :: proc "contextless" (a, t, pole: V3, l1, l2: f32, fix: f32 = 0) -> (mid, end: V3) {
	d := t - a
	dist := linalg.length(d)
	dir := dist > 1e-5 ? d / dist : V3{0, 0, -1}
	dc := clamp(dist, abs(l1 - l2) + 1e-3, l1 + l2 - 1e-3)
	end = a + dir * dc
	aa := (l1 * l1 - l2 * l2 + dc * dc) / (2 * dc)
	h := math.sqrt(max(l1 * l1 - aa * aa, 0))
	p := pole - dir * linalg.dot(pole, dir)
	pl := linalg.length(p)
	// The pole nearly parallel to the limb direction (a back foot of a lunge: crouch dash, deep crouch) leaves a tiny, jumpy
	// projection and the knee flips from one tick to the next. Below half the pole's length a sagittal perpendicular (forward,
	// away from the lateral axis) is mixed in, continuously, so the knee keeps bending forward (ADR 0022).
	plen := linalg.length(pole)
	w := clamp((-dir.z - 0.1) / 0.3, 0, 1) * fix // Spec.leg_fix: only the crouch dash lunge (and its blends) uses it; arms and every other pose keep the authored pole
	if pl < 0.5 * plen && w > 0 {
		q := linalg.cross(V3{0, 1, 0}, dir)
		if q.x < 0 {q = -q}
		ql := linalg.length(q)
		if ql > 1e-4 {
			p += q / ql * ((0.5 * plen - pl) * w)
			pl = linalg.length(p)
		}
	}
	if pl < 1e-4 {
		p = linalg.cross(dir, V3{0, 0, 1})
		pl = linalg.length(p)
		if pl < 1e-4 {
			p = linalg.cross(dir, V3{1, 0, 0})
			pl = linalg.length(p)
		}
	}
	mid = a + dir * aa + p / pl * h
	return
}

@(private)
Frame :: struct {
	o, f, l: V3, // world origin (feet on the ground under the fighter), forward, left
}

@(private)
to_world :: #force_inline proc "contextless" (fr: Frame, v: V3) -> V3 {
	return fr.o + fr.f * v.x + fr.l * v.y + V3{0, v.z, 0}
}

@(private)
solve :: proc "contextless" (s: ^Spec, fr: Frame) -> (p: Pose) {
	chest, neck, head := torso_pts(s)
	p.pelvis = to_world(fr, s.pelvis)
	p.chest = to_world(fr, chest)
	p.neck = to_world(fr, neck)
	p.head = to_world(fr, head)
	shoulder_axis := rot_roll(V3{math.sin(s.twist), math.cos(s.twist), 0} * SHOULDER_HALF, s.roll)
	for side in Side {
		sg: f32 = side == .L ? 1 : -1
		sh := chest + shoulder_axis * sg
		hp := s.pelvis + rot_roll(V3{0, HIP_HALF * sg, 0}, s.roll)
		ep, kp := V3{-0.3, (0.6 + 1.4 * s.elbow_out) * sg, -1 + 0.98 * s.elbow_out}, V3{0.8, (0.1 + s.knee_out) * sg, 0.4}
		if s.pole_follow > 0 {
			ep = lerp(ep, body_rot(ep, s.tilt * s.pole_pitch, s.roll), s.pole_follow)
			kp = lerp(kp, body_rot(kp, s.tilt * s.pole_pitch, s.roll), s.pole_follow)
		}
		el, hd := ik2(sh, s.hand[side], ep, UPPER_ARM, FOREARM)
		kn, ft := ik2(hp, s.foot[side], kp, THIGH, SHIN, s.leg_fix)
		p.shoulder[side] = to_world(fr, sh)
		p.elbow[side] = to_world(fr, el)
		p.hand[side] = to_world(fr, hd)
		p.hip[side] = to_world(fr, hp)
		p.knee[side] = to_world(fr, kn)
		p.foot[side] = to_world(fr, ft)
	}
	p.planted = s.planted
	p.striking = s.striking
	p.phase = s.phase
	p.gait = s.gait
	return
}

// The tip of a limb (hand or foot joint).
limb_tip :: proc "contextless" (p: ^Pose, l: Limb) -> V3 {
	switch l {
	case .Hand_L:
		return p.hand[.L]
	case .Hand_R:
		return p.hand[.R]
	case .Foot_L:
		return p.foot[.L]
	case .Foot_R:
		return p.foot[.R]
	}
	return {}
}

// World frame of a fighter: ground origin under its feet (sim y included) and the facing / left axes.
@(private)
frame_of :: proc "contextless" (f: ^sim.Fighter) -> Frame {
	fwd := [2]f32{fx(f.face.x), fx(f.face.z)}
	fl := math.sqrt(fwd.x * fwd.x + fwd.y * fwd.y)
	fwd = fl > 1e-4 ? fwd / fl : [2]f32{1, 0}
	return Frame {
		o = {fx(f.pos.x), clamp(fx(f.y), 0, 8), fx(f.pos.z)},
		f = {fwd.x, 0, fwd.y},
		l = {-fwd.y, 0, fwd.x},
	}
}

// Pose of one fighter from sim state ONLY. `who` = 0 for P1, 1 for P2 (only used to orient the
// shared orbit tangent in Sidestep / Sidewalk; facing already points at the opponent via `face`).
// Never returns NaN / Inf, whatever the fighter fields contain. The renderer draws through `blend_pose`
// (blend.odin), which wraps this pose function with a short ease at state changes and measured gait travel.
pose_for :: proc "contextless" (f: ^sim.Fighter, who: int) -> Pose {
	s := build_spec(f, who)
	return solve(&s, frame_of(f))
}
