package anim

// Wakeup poses (sim states_wake.odin, ADR 0010): the rise from the ground, the tumbling rolls, the
// landing tech rolls, Wake_Backdash and the four wake attacks. LOCAL coords: forward, left, up.
// Every proc is a pure function of the fighter fields (state, state_frame, kd_orient, kd_stay, side_dir).
import "../sim"
import "core:math"
import "core:math/linalg"

BALL_TUCK :: 0.6 // extra forward bend of the torso chain in the ball (rad): the chest and head come down to the knees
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
	s.tilt = pitch + BALL_TUCK
	s.pole_follow, s.pole_pitch = 1, 1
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
	s.planted = {} // the feet travel from one pose to the other (0.25 m per tick out of the lying pose): not fixed points (ADR 0032)
	return s
}

// Rise from the ground: lying -> kneel -> standing. After a roll (kd_stay marker) the fighter is already
// tucked, so it rises from a crouch instead of lying down again first.
@(private)
wake_stand_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	t := clamp(f32(sf) / sim.WAKE_STAND_FRAMES, 0, 1)
	if f.kd_stay == sim.KD_STAY_AFTER_ROLL {
		s := lerp_spec(crouch_spec(false), neutral_spec(sf), smooth(t))
		s.planted = {} // the feet shuffle from the crouch stance to the standing stance
		if t >= 1 {s.planted = {.L = true, .R = true}}
		return s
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
	s := lerp_spec(kneel_spec(), crouch_spec(false), smooth((t - 0.5) / 0.5))
	if t < 1 {s.planted = {}} // the feet move from the kneel to the crouch stance
	return s
}

// Roll direction of a side / tech roll for fighter `who`: +1 = toward the fighter's LEFT. Side_Roll_L /
// Tech_Roll_L go to +z (the background); the fighter's left is +z for P1 (facing +x) and -z for P2.
@(private)
side_roll_sign :: proc "contextless" (f: ^sim.Fighter, who: int) -> f32 {
	z: f32 = (f.state == .Side_Roll_L || f.state == .Tech_Roll_L || f.state == .Roll_FL) ? 1 : -1
	return z * (who == 0 ? f32(1) : -1)
}

Roll_End :: enum {
	Crouch, // Roll_* / Side_Roll_*: the Wake_Stand that follows rises from the crouch
	Stand, // tech rolls: the next state is Neutral
	Guard, // Quick_Back_Roll: the next state is Guard
}

// Share of the roll over which the tucked ball is built / undone (the turn itself runs over the WHOLE roll, ADR 0032).
ROLL_TUCK_IN :: 0.35
ROLL_TUCK_OUT :: 0.30
ROLL_LOG_TURN :: 0.75 // the log roll completes its circle over this share
ROLL_RISE_FROM :: 0.55 // the log roll starts to sit up / stand at this share
LOG_ROLL_Z: f32 : 0.32 // pelvis height of the log roll: the folded limbs (radius about 0.22) clear the floor
ROLL_CURL_IN :: 0.60 // the torso curls over this share (the limbs over ROLL_TUCK_IN)

// Profile of a roll turn / tuck: nearly linear (a constant turn rate keeps the torso lean per tick lowest) with a soft start and stop.
@(private)
roll_ease :: proc "contextless" (p: f32) -> f32 {
	x := clamp(p, 0, 1)
	return lerp(x, smooth(x), 0.3)
}

// Centre and radius of the tucked ball (pelvis relative): the mean of the pelvis, chest, head, hands and feet, and the farthest of
// them plus the head sphere. The roll turns the body about this point, which stays at constant height (ADR 0032).
@(private)
ball_pivot :: proc "contextless" () -> (c: V3, r: f32) {
	s := ball_spec(0, 0)
	chest, _, head := torso_pts(&s)
	pts := [7]V3{{}, chest, head, s.foot[.L] - s.pelvis, s.foot[.R] - s.pelvis, s.hand[.L] - s.pelvis, s.hand[.R] - s.pelvis}
	for q in pts {c += q}
	c /= 7
	for q in pts {r = max(r, linalg.length(q - c))}
	return c, r + HEAD_RADIUS
}

// The lying pose turned about the pelvis by `pitch` (about the lateral axis) and `roll` (about the forward axis), measured from its own
// lying tilt: the first frame of a roll equals the lying pose, the limbs then follow the turn.
@(private)
lying_turned :: proc "contextless" (head: f32, up: bool, pitch, roll: f32, fold: f32 = 0) -> Spec {
	s := lying_spec(head, up)
	for side in Side {
		sg: f32 = side == .L ? 1 : -1
		fo, ha := s.foot[side] - s.pelvis, s.hand[side] - s.pelvis
		fo = lerp(fo, V3{-head * 0.45, 0.14 * sg, 0.02}, fold) // folded: hands at the hips, knees up
		ha = lerp(ha, V3{head * 0.12, 0.22 * sg, 0.02}, fold)
		s.foot[side] = s.pelvis + body_rot(fo, pitch - s.tilt, roll)
		s.hand[side] = s.pelvis + body_rot(ha, pitch - s.tilt, roll)
	}
	s.tilt, s.roll, s.pole_pitch = pitch, roll, 1
	return s
}

// The tucked ball turned by `pitch` / `roll` about its centre, the centre `BALL_FLOOR + radius` above the floor (a rolling ball:
// the lowest point just touches the floor, the pelvis circles the centre instead of bouncing).
@(private)
ball_at :: proc "contextless" (pitch, roll: f32) -> Spec {
	s := ball_spec(pitch, roll)
	c, r := ball_pivot()
	cw := body_rot(c, pitch, roll)
	d := V3{-cw.x, -cw.y, BALL_FLOOR + r - cw.z} - s.pelvis
	s.pelvis += d
	for side in Side {
		s.foot[side] += d
		s.hand[side] += d
	}
	return s
}

// Side roll and tech roll: a LOG roll. The body lies along the roll axis (the forward axis), arms and legs drawn in, and turns one full
// circle about it while the torso sits up: the torso direction hardly changes during the turn (the lean limit) and the pelvis stays at
// the height of the tucked limbs (the pelvis limit), where a cartwheel of the whole body could not (ADR 0032).
@(private)
log_roll :: proc "contextless" (f: ^sim.Fighter, sf: i32, frames: i32, side_dir: f32, end: Roll_End) -> Spec {
	p := clamp(f32(sf) / f32(frames), 0, 1)
	head, up := orientation(f)
	turn := side_dir * 2 * math.PI * roll_ease(p / ROLL_LOG_TURN)
	fold := roll_ease(p / ROLL_TUCK_IN) // arms folded at the hips, legs drawn up
	s := lying_turned(head, up, head * math.PI / 2, turn, fold)
	s.pelvis.z = lerp(LIE_Z, LOG_ROLL_Z, fold)
	s.pole_follow, s.pole_pitch, s.knee_out = 1, 0, 1.6 * fold // knees point sideways, the legs lie along the roll axis
	s.roll = turn - side_dir * 2 * math.PI // the same angle one turn back: the rise to the upright pose does not spin
	rise := smooth((p - ROLL_RISE_FROM) / (1 - ROLL_RISE_FROM)) // the body sits up and stands while the last of the turn runs out
	switch end {
	case .Crouch:
		s = lerp_spec(s, crouch_spec(false), rise)
	case .Stand:
		s = lerp_spec(s, neutral_spec(sf), rise)
	case .Guard:
		s = lerp_spec(s, guard_spec(sf), rise)
	}
	s.planted = {}
	return s
}

// Lifts a spec until no joint (and no part of the head sphere) is under the floor. The depth a turning body would dig is a smooth
// function of the turn, so the lift is smooth too (no bounce) and the body rolls ON the floor (ADR 0032).
@(private)
floor_ok :: proc "contextless" (in_: Spec) -> Spec {
	s := in_
	p := solve(&s, Frame{f = {1, 0, 0}, l = {0, 0, 1}})
	low := p.head.y - HEAD_RADIUS
	for side in Side {
		low = min(low, p.elbow[side].y, p.hand[side].y, p.knee[side].y, p.foot[side].y, p.shoulder[side].y, p.hip[side].y)
	}
	low = min(low, p.pelvis.y, p.chest.y, p.neck.y)
	if low < 0 {
		s.pelvis.z -= low
		for side in Side {
			s.foot[side].z -= low
			s.hand[side].z -= low
		}
	}
	return s
}

// Roll, side roll and landing tech roll, one continuous turn over the whole duration (ADR 0032). `pitch_dir` +-1 = tumble about the
// lateral axis (forward / backward), starting from the lying pose's own tilt and ending upright; `side_dir` +-1 = tumble about the
// forward axis (the torso sits up while it turns); `lean` = an extra sideways roll that returns to 0 (the diagonal rolls).
// Phases overlap: the lying body tucks into the ball while it already turns, the ball opens into the crouch while it still turns.
// No foot is a fixed point: the body is rolling over the ground the sim moves it along.
@(private)
roll_core :: proc "contextless" (f: ^sim.Fighter, sf: i32, frames: i32, pitch_dir, side_dir, lean: f32, end: Roll_End) -> Spec {
	if pitch_dir == 0 {return log_roll(f, sf, frames, side_dir, end)}
	p := clamp(f32(sf) / f32(frames), 0, 1)
	head, up := orientation(f)
	e := roll_ease(p)
	th0 := head * math.PI / 2
	turn := pitch_dir * 2 * math.PI
	pitch := th0 + (turn - th0) * e
	pitch_w := (th0 - turn) * (1 - e) // the same angle minus the full turn: lerps to the upright crouch without a spin
	side := lean * math.sin(math.PI * e)
	roll := side
	roll_w := side

	lie := lying_turned(head, up, pitch, roll)
	ball := ball_at(pitch, roll)
	lie.tilt, lie.roll, ball.tilt, ball.roll = pitch_w, roll_w, pitch_w + BALL_TUCK, roll_w
	s := lerp_spec(lie, ball, roll_ease(p / ROLL_TUCK_IN))
	// the torso curls over a longer share than the limbs: it is the part whose turn rate is limited (lean per tick)
	curl := roll_ease(p / ROLL_CURL_IN)
	s.lean_f, s.lean_l, s.tilt = lerp(lie.lean_f, ball.lean_f, curl), lerp(lie.lean_l, ball.lean_l, curl), lerp(lie.tilt, ball.tilt, curl)
	v: f32 // share of the way from the ball to the end pose
	switch end {
	case .Crouch:
		v = smooth((p - (1 - ROLL_TUCK_OUT)) / ROLL_TUCK_OUT)
		s = lerp_spec(s, crouch_spec(false), v)
	case .Stand:
		v = smooth((p - 0.60) / 0.40)
		s = lerp_spec(s, neutral_spec(sf), v)
	case .Guard:
		v = smooth((p - 0.60) / 0.40)
		s = lerp_spec(s, guard_spec(sf), v)
	}
	// the end pose is upright (tilt 0): lerping the wrapped turn angle to 0 would add a second rotation on top of the turn itself, so the
	// angle keeps following the turn (it reaches 0 on the last tick) and only the tuck is blended
	s.tilt += v * pitch_w
	s.roll += v * roll_w
	s.pole_follow, s.pole_pitch = 1, 1 // the angles are 0 on the last tick, so the poles are the upright ones then
	s.elbow_out = 1 - smooth((p - 0.86) / 0.14) // the hands pass close to the shoulders while the ball opens: elbows stay out to the side until the guard
	s.planted = {}
	return s
}

@(private)
roll_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32, frames: i32, pitch_dir, roll_dir: f32, tech: bool) -> Spec {
	end: Roll_End = tech ? .Stand : .Crouch
	if pitch_dir != 0 {return roll_core(f, sf, frames, pitch_dir, 0, roll_dir, end)}
	return roll_core(f, sf, frames, 0, roll_dir, 0, end)
}

// Quick back roll: a compact backward somersault out of the landing, ending in a guard.
@(private)
quick_back_roll_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	return roll_core(f, sf, sim.QUICK_BACK_ROLL_FRAMES, -1, 0, 0, .Guard)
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
