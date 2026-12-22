package anim

// Wakeup poses (sim states_wake.odin, ADR 0010): the rise from the ground, the tumbling rolls, the
// landing tech rolls, Wake_Backdash and the four wake attacks. LOCAL coords: forward, left, up.
// Every proc is a pure function of the fighter fields (state, state_frame, kd_orient, kd_stay, side_dir).
import "../sim"
import "core:math"

BALL_FLOOR :: 0.10 // lowest body point of a tumbling figure (head sphere included) is at least this high

@(private)
body_rot :: #force_inline proc "contextless" (v: V3, pitch, roll: f32) -> V3 {
	return rot_roll(rot_pitch(v, pitch), roll)
}

// A tucked body rotated by `pitch` (about the lateral axis, + = head forward) and `roll` (about the
// forward axis, + = head toward the left) around the pelvis, lifted so the lowest point is BALL_FLOOR high.
@(private)
ball_spec :: proc "contextless" (pitch, roll: f32) -> (s: Spec) {
	s.lean_f = 1.2
	s.tilt = pitch
	s.roll = roll
	feet := [Side]V3{.L = {0.22, 0.12, -0.14}, .R = {0.22, -0.12, -0.14}}
	hands := [Side]V3{.L = {0.40, 0.22, 0.10}, .R = {0.40, -0.22, 0.10}}
	chest, neck, head := torso_pts(&s) // pelvis is the origin here: chest / neck / head are pelvis-relative
	low := min(f32(0), chest.z, neck.z, head.z - HEAD_RADIUS)
	shoulder_axis := rot_roll(V3{0, 1, 0} * SHOULDER_HALF, roll)
	for side in Side {
		sg: f32 = side == .L ? 1 : -1
		feet[side] = body_rot(feet[side], pitch, roll)
		hands[side] = body_rot(hands[side], pitch, roll)
		sh := chest + shoulder_axis * sg
		hp := rot_roll(V3{0, HIP_HALF * sg, 0}, roll)
		el, _ := ik2(sh, hands[side], V3{-0.3, 0.6 * sg, -1}, UPPER_ARM, FOREARM)
		kn, _ := ik2(hp, feet[side], V3{0.8, 0.1 * sg, 0.4}, THIGH, SHIN)
		low = min(low, feet[side].z, hands[side].z, sh.z, hp.z, el.z, kn.z)
	}
	s.pelvis = {0, 0, BALL_FLOOR - low}
	for side in Side {
		s.foot[side] = s.pelvis + feet[side]
		s.hand[side] = s.pelvis + hands[side]
	}
	return
}

// Half kneeling, hands on the knees: the middle of every rise.
@(private)
kneel_spec :: proc "contextless" () -> (s: Spec) {
	s.pelvis = {0.08, 0, 0.34}
	s.lean_f = 1.1
	s.foot = {.L = {0.40, 0.17, FOOT_REST}, .R = {-0.30, -0.17, 0.09}}
	s.planted = {.L = true, .R = true}
	s.hand = {.L = {0.40, 0.25, 0.30}, .R = {0.40, -0.25, 0.30}}
	return
}

// Pulls hand / foot targets of a spec inside the reach of their shoulder / hip (the IK never has to clamp).
@(private)
clamp_reach :: proc "contextless" (s: ^Spec) {
	chest, _, _ := torso_pts(s)
	axis := rot_roll(V3{math.sin(s.twist), math.cos(s.twist), 0} * SHOULDER_HALF, s.roll)
	for side in Side {
		sg: f32 = side == .L ? 1 : -1
		sh := chest + axis * sg
		hp := s.pelvis + rot_roll(V3{0, HIP_HALF * sg, 0}, s.roll)
		s.hand[side] = reach_limit(sh, s.hand[side], UPPER_ARM + FOREARM - 0.02)
		s.foot[side] = reach_limit(hp, s.foot[side], THIGH + SHIN - 0.02)
	}
}

@(private)
reach_limit :: proc "contextless" (a, t: V3, r: f32) -> V3 {
	d := t - a
	l := math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
	return l > r ? a + d * (r / l) : t
}

// A spec with its hand / foot targets pulled inside the reach of the solver.
@(private)
reach_ok :: proc "contextless" (in_: Spec) -> Spec {
	s := in_
	clamp_reach(&s)
	return s
}

// Blend for getting up: the head height follows a straight line between the two poses (so it only ever
// rises, whatever the torso is doing), the torso turns upright a little late, limb targets stay in reach.
@(private)
rise_lerp :: proc "contextless" (a, b: Spec, e: f32) -> Spec {
	if e <= 0 {return a}
	if e >= 1 {return b}
	s := lerp_spec(a, b, e)
	s.tilt = lerp(a.tilt, b.tilt, math.pow(e, 2.4))
	sa, sb := a, b
	_, _, ha := torso_pts(&sa)
	_, _, hb := torso_pts(&sb)
	_, _, h := torso_pts(&s)
	s.pelvis.z = max(s.pelvis.z + lerp(ha.z + a.pelvis.z, hb.z + b.pelvis.z, e) - (h.z + s.pelvis.z), LIE_Z - 0.03)
	clamp_reach(&s)
	return s
}

// Rise from the ground: lying -> kneel -> standing. After a roll (kd_stay marker) the fighter is already
// tucked, so it rises from a crouch instead of lying down again first.
@(private)
wake_stand_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	t := clamp(f32(sf) / sim.WAKE_STAND_FRAMES, 0, 1)
	if f.kd_stay == sim.KD_STAY_AFTER_ROLL {
		return lerp_spec(crouch_spec(false), neutral_spec(sf), smooth(t))
	}
	head, up := orientation(f)
	if t < 0.45 {
		return rise_lerp(lying_spec(head, up), kneel_spec(), smooth(t / 0.45))
	}
	return rise_lerp(kneel_spec(), neutral_spec(sf), smooth((t - 0.45) / 0.55))
}

// Quickstand: the same rise as Wake_Stand (lying -> kneel -> stand) compressed into QUICK_STAND_FRAMES.
@(private)
quick_stand_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	t := clamp(f32(sf) / sim.QUICK_STAND_FRAMES, 0, 1)
	head, up := orientation(f)
	if t < 0.4 {
		return rise_lerp(lying_spec(head, up), kneel_spec(), smooth(t / 0.4))
	}
	return rise_lerp(kneel_spec(), neutral_spec(sf), smooth((t - 0.4) / 0.6))
}

@(private)
wake_crouch_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	t := clamp(f32(sf) / sim.WAKE_CROUCH_FRAMES, 0, 1)
	head, up := orientation(f)
	if t < 0.5 {
		return rise_lerp(lying_spec(head, up), kneel_spec(), smooth(t / 0.5))
	}
	return lerp_spec(kneel_spec(), crouch_spec(false), smooth((t - 0.5) / 0.5))
}

// Roll direction of a side / tech roll for fighter `who`: +1 = toward the fighter's LEFT. Side_Roll_L /
// Tech_Roll_L go to +z (the background); the fighter's left is +z for P1 (facing +x) and -z for P2.
@(private)
side_roll_sign :: proc "contextless" (f: ^sim.Fighter, who: int) -> f32 {
	z: f32 = (f.state == .Side_Roll_L || f.state == .Tech_Roll_L || f.state == .Roll_FL) ? 1 : -1
	return z * (who == 0 ? f32(1) : -1)
}

// Roll, side roll and landing tech roll. `pitch_dir` +-1 = tumble about the lateral axis (forward / backward),
// `roll_dir` +-1 = tumble about the forward axis toward the left / right. Phases (share of the duration):
// lying -> tucked ball, one full turn while the sim moves the body, ball -> crouch (-> standing for tech rolls).
@(private)
roll_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32, frames: i32, pitch_dir, roll_dir: f32, tech: bool) -> Spec {
	p := clamp(f32(sf) / f32(frames), 0, 1)
	head, up := orientation(f)
	spin := 2 * math.PI * smooth(clamp((p - 0.18) / 0.62, 0, 1))
	switch {
	case p < 0.18:
		return lerp_spec(lying_spec(head, up), ball_spec(0, 0), smooth(p / 0.18))
	case p < 0.80:
		return ball_spec(pitch_dir * spin, roll_dir * spin)
	}
	ball := ball_spec(0, 0) // one full turn is done: the same tuck, un-rotated
	if tech {
		mid := crouch_spec(false)
		if p < 0.9 {
			return lerp_spec(ball, mid, smooth((p - 0.8) / 0.1))
		}
		return lerp_spec(mid, neutral_spec(sf), smooth((p - 0.9) / 0.1))
	}
	return lerp_spec(ball, crouch_spec(false), smooth((p - 0.8) / 0.2))
}

// Quick back roll: a compact backward somersault out of the landing, ending in a guard.
@(private)
quick_back_roll_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	p := clamp(f32(sf) / sim.QUICK_BACK_ROLL_FRAMES, 0, 1)
	head, up := orientation(f)
	spin := 2 * math.PI * smooth(clamp((p - 0.18) / 0.62, 0, 1))
	ball := ball_spec(0, 0)
	switch {
	case p < 0.18:
		return lerp_spec(lying_spec(head, up), ball, smooth(p / 0.18))
	case p < 0.80:
		return ball_spec(-spin, 0)
	case p < 0.9:
		return lerp_spec(ball, crouch_spec(false), smooth((p - 0.8) / 0.1))
	}
	return lerp_spec(crouch_spec(false), guard_spec(sf), smooth((p - 0.9) / 0.1))
}

// Kip-up (a spring onto the feet), then a short hop backward.
@(private)
wake_backdash_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	if sf < sim.WAKE_BACKDASH_RISE {
		u := clamp(f32(sf) / sim.WAKE_BACKDASH_RISE, 0, 1)
		head, up := orientation(f)
		s := rise_lerp(lying_spec(head, up), kneel_spec(), smooth(u))
		bump := math.sin(math.PI * u)
		s.pelvis.z += 0.30 * bump
		for side in Side {
			s.foot[side].z += 0.22 * bump
			s.planted[side] = bump < 0.05
		}
		return s
	}
	v := clamp(f32(sf - sim.WAKE_BACKDASH_RISE) / f32(sim.WAKE_BACKDASH_FRAMES - sim.WAKE_BACKDASH_RISE), 0, 1)
	return hop_spec(v, sf)
}

// ---- wake attacks: the striking limb's tip reaches the sim hit-volume centre on every active frame ----

// Seated, propped on both hands, legs out in front: base of the sweep and the toe tap.
@(private)
seated_spec :: proc "contextless" () -> (s: Spec) {
	s.pelvis = {-0.05, 0, 0.20}
	s.lean_f = -0.8
	s.foot = {.L = {0.10, 0.18, 0.05}, .R = {0.05, -0.20, 0.05}}
	s.hand = {.L = {-0.38, 0.28, 0.15}, .R = {-0.38, -0.28, 0.15}}
	s.planted = {.L = true, .R = true}
	return
}

// Upright, leaning back, kicking leg chambered: base of the wake mid kick.
@(private)
upright_kick_spec :: proc "contextless" (sf: i32) -> Spec {
	s := neutral_spec(sf)
	s.lean_f = -0.2
	s.foot[.R] = {-0.10, -0.15, 0.30}
	s.planted[.R] = false
	set_hands(&s, HAND_GUARD)
	return s
}

// Mid-air handspring body: high pelvis, knees tucked, the kicking leg ready.
@(private)
spring_air_spec :: proc "contextless" (sf: i32) -> Spec {
	s := neutral_spec(sf)
	s.pelvis = {0.10, 0, 0.98}
	s.lean_f = -0.25
	s.foot = {.L = {-0.05, 0.14, 0.55}, .R = {-0.10, -0.14, 0.50}}
	s.planted = {.L = false, .R = false}
	set_hands(&s, HAND_GUARD)
	return s
}

@(private)
wake_attack_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	id := sim.wake_attack_id(f.state)
	row := sim.attack_row(id)
	n := sf + 1 // Tekken frame number, same convention as sim.attack_active
	w, ext := strike_phase(n, row.startup, row.active, row.recovery)
	snap := clamp(row.startup / 4, 2, 6)
	rise := smooth(f32(n) / f32(max(row.startup - snap, 1)))
	rec := smooth(f32(n - (row.startup + row.active)) / f32(max(row.recovery, 1)))

	base: Spec
	limb: Limb
	lunge: f32
	chamber: V3
	seated := false
	#partial switch f.state {
	case .Wake_Low_Kick:
		base, limb, lunge, chamber, seated = seated_spec(), .Foot_L, 0.45, {-0.25, 0, 0.10}, true
	case .Toe_Kick:
		base, limb, lunge, chamber, seated = seated_spec(), .Foot_L, 0.35, {-0.10, 0, 0.18}, true
	case .Wake_Mid_Kick:
		base, limb, lunge, chamber = upright_kick_spec(sf), .Foot_R, 0.30, {0.05, 0, 0.25}
	case:
		base, limb, lunge, chamber = spring_air_spec(sf), .Foot_R, 0.30, {0.05, 0, 0.10}
	}
	head, up := orientation(f)
	s := lerp_spec(lying_spec(head, up), base, rise)
	s.pelvis.x += lunge * ext
	for side in Side {
		s.foot[side].x += lunge * ext
		if seated {
			s.hand[side].x += lunge * ext
		}
	}
	lo, hi := sim.level_band(row.level)
	tip := V3{fx(row.reach), 0, (fx(lo) + fx(hi)) * 0.5}
	side: Side = limb == .Foot_L ? .L : .R
	tip.z = max(tip.z, FOOT_REST)
	rest := s.foot[side]
	s.foot[side] = lerp(lerp(rest, rest + chamber, w), tip, ext)
	s.planted[side] = w < 0.02 && ext < 0.02
	s = lerp_spec(s, neutral_spec(sf), rec)
	s.striking[limb] = n >= row.startup && n < row.startup + row.active
	return s
}

// Short text for the on-screen state label: which move / animation this state is (render shows it above the fighter).
state_note :: proc "contextless" (f: ^sim.Fighter) -> string {
	#partial switch f.state {
	case .Air_Hit:
		return "launched"
	case .Kd_Bounce:
		return "bounce (tech window)"
	case .FUFA:
		return "lying face up, head toward opponent"
	case .FDFT:
		return "lying face down, head away"
	case .FUFT:
		return "lying face up, head away"
	case .FDFA:
		return "lying face down, head toward opponent"
	case .Wake_Stand:
		return f.kd_stay == sim.KD_STAY_AFTER_ROLL ? "stand up (after roll)" : "stand up"
	case .Wake_Crouch:
		return "rise to crouch"
	case .Roll_F:
		return "ROLL forward"
	case .Roll_B:
		return "ROLL back"
	case .Roll_FL:
		return "DIAGONAL ROLL forward-background"
	case .Roll_FR:
		return "DIAGONAL ROLL forward-foreground"
	case .Side_Roll_L:
		return "SIDE ROLL background"
	case .Side_Roll_R:
		return "SIDE ROLL foreground"
	case .Wake_Backdash:
		return "kip-up + backdash"
	case .Tech_Roll_L:
		return "TECH ROLL background"
	case .Tech_Roll_R:
		return "TECH ROLL foreground"
	case .Quick_Back_Roll:
		return "TECH quick back roll"
	case .Wake_Low_Kick:
		return "wake LOW kick (sweep)"
	case .Wake_Mid_Kick:
		return "wake MID kick"
	case .Toe_Kick:
		return "TOE kick (low)"
	case .Spring_Kick:
		return "SPRING kick (mid)"
	case .Crouch_Walk:
		return "CROUCH WALK (d/f)"
	case .Quick_Stand:
		return "QUICKSTAND"
	case .Crouch_Dash:
		return "CROUCH DASH (f,n,d,d/f)"
	case .Bt_Neutral:
		return "BACK TURNED (cannot guard)"
	case .Bt_Walk_Away:
		return "BACK TURNED walk away (f)"
	case .Bt_Turn:
		return "BACK TURNED turning (b)"
	case .Bt_Crouch:
		return "BACK TURNED crouch (d)"
	case .Landing:
		return "LANDING"
	}
	return ""
}
