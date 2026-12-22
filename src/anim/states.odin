package anim

// Per-state pose design (LOCAL coords: forward, left, up). Every proc is a pure function of the
// fighter fields; phases come from state_frame x the sim's own per-state speed constants.
import "core:math"
import "../sim"

// Gait: `stride` = metres travelled per FULL cycle (both feet), `duty` = fraction of the cycle a foot
// is planted. A planted foot moves back at exactly the body speed (no skating): half-travel = stride*duty/2.
@(private)
Gait :: struct {
	stride, duty, lift: f32,
}

@(private)
WALK_F_GAIT :: Gait{1.2, 0.60, 0.12}
@(private)
WALK_B_GAIT :: Gait{0.9, 0.60, 0.10}
@(private)
DASH_GAIT :: Gait{2.0, 0.45, 0.22} // Dash_F and Run share it (Run continues the dash phase)
@(private)
SIDE_GAIT :: Gait{0.7, 0.60, 0.10}

@(private)
HAND_GUARD := [Side]V3{.L = {0.30, 0.13, 0.00}, .R = {0.25, -0.14, -0.03}} // chest-relative
@(private)
HAND_GUARD_HIGH := [Side]V3{.L = {0.28, 0.09, 0.12}, .R = {0.26, -0.09, 0.10}} // block High / Mid
@(private)
HAND_GUARD_LOW := [Side]V3{.L = {0.30, 0.10, -0.22}, .R = {0.28, -0.10, -0.24}} // block Low (crouch)

@(private)
set_hands :: proc "contextless" (s: ^Spec, rel: [Side]V3) {
	chest, _, _ := torso_pts(s)
	s.hand[.L] = chest + rel[.L]
	s.hand[.R] = chest + rel[.R]
}

@(private)
neutral_spec :: proc "contextless" (sf: i32) -> (s: Spec) {
	s.pelvis = {0, 0, STAND_H + 0.006 * math.sin(f32(sf % 96) * (2 * math.PI / 96))} // breathing
	s.lean_f = 0.06
	s.foot = {.L = {0.14, 0.15, FOOT_REST}, .R = {-0.14, -0.15, FOOT_REST}}
	s.planted = {.L = true, .R = true}
	set_hands(&s, HAND_GUARD)
	return
}

@(private)
foot_gait :: proc "contextless" (g: Gait, phase: f32) -> (x, lift: f32, planted: bool) {
	p := phase - math.floor(phase)
	half := g.stride * g.duty * 0.5
	if p < g.duty {
		return half - 2 * half * (p / g.duty), 0, true
	}
	u := (p - g.duty) / (1 - g.duty)
	return -half + 2 * half * smooth(u), g.lift * math.sin(math.PI * u), false
}

// Adds the gait to both feet (R is half a cycle behind L) along `axis` (local fwd or left).
// `cross` pushes the swinging foot forward (cross-step in front of the planted one).
@(private)
apply_gait :: proc "contextless" (s: ^Spec, g: Gait, phase, dir, cross: f32, axis: V3) {
	for side in Side {
		x, lift, pl := foot_gait(g, phase + (side == .R ? 0.5 : 0))
		s.foot[side] += axis * (dir * x)
		s.foot[side].z += lift
		if g.lift > 0 {
			s.foot[side].x += cross * lift / g.lift
		}
		s.planted[side] = pl
	}
	s.phase = phase - math.floor(phase)
	s.gait = true
}

// Walk / dash / run along the facing axis. `dist0` = distance already covered before this state began.
@(private)
fwd_gait_spec :: proc "contextless" (sf: i32, g: Gait, speed, dist0, dir, pelvis_h, lean, arm_amp, hand_up: f32, ramp_frames: f32) -> Spec {
	base := neutral_spec(sf)
	s := base
	ph := (dist0 + speed * f32(sf)) / g.stride
	s.pelvis.z = pelvis_h - 0.02 * (0.5 + 0.5 * math.cos(4 * math.PI * ph))
	s.lean_f = lean
	apply_gait(&s, g, ph, dir, 0, {1, 0, 0})
	half := g.stride * g.duty * 0.5
	sw := [Side]f32{}
	for side in Side {
		sw[side] = (s.foot[side].x - base.foot[side].x) * dir / half // -1..1: this leg forward / back
	}
	rel := HAND_GUARD
	for side in Side {
		rel[side].x -= arm_amp * sw[side] * dir
		rel[side].z += hand_up
	}
	set_hands(&s, rel)
	if ramp_frames > 0 {
		s = lerp_spec(base, s, f32(sf) / ramp_frames)
	}
	return s
}

// Sidestep / Sidewalk: lateral gait with a cross-step, body leaning into the move.
@(private)
side_gait_spec :: proc "contextless" (f: ^sim.Fighter, who: int, sf: i32, speed: f32, ramp_frames: f32) -> Spec {
	m := f32(clamp(f.side_dir, -1, 1)) * (who == 0 ? f32(1) : -1) // +1 = toward the fighter's LEFT
	base := neutral_spec(sf)
	base.foot = {.L = {0.06, 0.07, FOOT_REST}, .R = {-0.06, -0.07, FOOT_REST}}
	s := base
	s.pelvis.z = 0.82
	s.lean_l = 0.12 * m
	apply_gait(&s, SIDE_GAIT, speed * f32(sf) / SIDE_GAIT.stride, m, 0.12, {0, 1, 0})
	set_hands(&s, HAND_GUARD)
	if ramp_frames > 0 {
		s = lerp_spec(base, s, f32(sf) / ramp_frames)
	}
	return s
}

@(private)
crouch_spec :: proc "contextless" (low_guard: bool) -> (s: Spec) {
	s.pelvis = {0.10, 0, 0.40}
	s.lean_f = 0.95
	s.foot = {.L = {0.25, 0.20, FOOT_REST}, .R = {-0.18, -0.20, FOOT_REST}}
	s.planted = {.L = true, .R = true}
	set_hands(&s, low_guard ? HAND_GUARD_LOW : HAND_GUARD)
	return
}

// Back-turned idle: relaxed, hands low and open, no guard (it cannot block).
@(private)
bt_neutral_spec :: proc "contextless" (sf: i32) -> Spec {
	s := neutral_spec(sf)
	s.lean_f = 0.02
	set_hands(&s, [Side]V3{.L = {0.14, 0.17, -0.20}, .R = {0.12, -0.17, -0.20}})
	return s
}

// Bt_Turn: a quick pivot, shoulders lead the hips (the whole figure is rotated by the sim facing, 18 deg per frame).
@(private)
bt_turn_spec :: proc "contextless" (sf: i32) -> Spec {
	t := clamp(f32(sf) / f32(sim.BT_TURN_FRAMES), 0, 1)
	k := math.sin(math.PI * t)
	s := bt_neutral_spec(sf)
	s.twist = 0.55 * k
	s.pelvis.z = STAND_H - 0.04 * k
	s.lean_f = 0.02 + 0.10 * k
	set_hands(&s, lerp_hands(HAND_GUARD, [Side]V3{.L = {0.14, 0.17, -0.20}, .R = {0.12, -0.17, -0.20}}, 1 - t))
	return s
}

@(private)
lerp_hands :: proc "contextless" (a, b: [Side]V3, t: f32) -> [Side]V3 {
	return {.L = lerp(a[.L], b[.L], t), .R = lerp(a[.R], b[.R], t)}
}

// Landing: knees absorb the touchdown, then the body comes back up over LANDING_FRAMES.
@(private)
landing_spec :: proc "contextless" (sf: i32) -> Spec {
	t := clamp(f32(sf) / f32(sim.LANDING_FRAMES), 0, 1)
	dip := 0.20 * (1 - smooth(t))
	s := neutral_spec(sf)
	s.pelvis.z = STAND_H - dip
	s.lean_f = 0.06 + 1.2 * dip
	set_hands(&s, HAND_GUARD)
	return s
}

@(private)
backdash_spec :: proc "contextless" (sf: i32) -> Spec {
	return hop_spec(clamp(f32(sf) / sim.BACKDASH_FRAMES, 0, 1), sf)
}

// The backdash hop at progress t (0..1): a dip, an airborne arc, a landing dip.
@(private)
hop_spec :: proc "contextless" (t: f32, sf: i32) -> Spec {
	dip := 0.14 * max(0, 1 - t / 0.15) + 0.14 * max(0, (t - 0.85) / 0.15)
	air := math.sin(math.PI * clamp((t - 0.12) / 0.76, 0, 1))
	s := neutral_spec(sf)
	s.pelvis.z = STAND_H - dip + 0.08 * air
	s.lean_f = 0.06 - 0.2 * air
	for side in Side {
		s.foot[side].z += 0.22 * air
		s.foot[side].x -= 0.10 * air
		s.planted[side] = air < 0.02
	}
	set_hands(&s, HAND_GUARD)
	return s
}

@(private)
pre_jump_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	n := f.prejump_len
	if n < 1 || n > sim.PREJUMP_FRAMES {n = sim.PREJUMP_FRAMES}
	load := smooth(f32(sf) / f32(n))
	s := neutral_spec(sf)
	s.pelvis.z = STAND_H - 0.28 * load
	s.pelvis.x = 0.04 * load
	s.lean_f = 0.06 + 0.35 * load
	set_hands(&s, [Side]V3{.L = {0.18 - 0.35 * load, 0.15, -0.05 - 0.2 * load}, .R = {0.15 - 0.35 * load, -0.15, -0.05 - 0.2 * load}})
	return s
}

@(private)
jump_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	y := clamp(fx(f.y), 0, 8)
	rising := f.vy > 0
	k := clamp(y / 0.2, 0, 1) * (rising ? f32(1) : 0.8)
	s := neutral_spec(sf)
	s.pelvis.z = STAND_H - 0.04 * k
	s.lean_f = 0.06 + 0.1 * k
	s.foot = {.L = {0.10, 0.13, FOOT_REST + 0.32 * k}, .R = {-0.04, -0.13, FOOT_REST + 0.26 * k}}
	s.planted = {.L = false, .R = false}
	up: f32 = rising ? 0.14 : 0.02
	set_hands(&s, [Side]V3{.L = {0.24, 0.20, up * k}, .R = {0.20, -0.20, up * k}})
	return s
}

@(private)
hit_stun_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	n := clamp(f.stun_len, 1, sim.STUN_CAP)
	d := clamp(1 - f32(sf) / f32(n), 0, 1)
	s := neutral_spec(sf)
	s.pelvis = {-0.14 * d, 0, STAND_H - 0.06 * d}
	s.lean_f = 0.06 - 0.55 * d
	for side in Side {
		s.foot[side].x -= 0.10 * d
	}
	rel := HAND_GUARD
	rel[.L] = lerp(HAND_GUARD[.L], V3{-0.05, 0.50, -0.05}, d)
	rel[.R] = lerp(HAND_GUARD[.R], V3{-0.08, -0.50, -0.08}, d)
	set_hands(&s, rel)
	return s
}

@(private)
block_stun_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	n := clamp(f.stun_len, 1, sim.STUN_CAP)
	d := clamp(1 - f32(sf) / f32(n), 0, 1)
	s := guard_spec(sf)
	if f.block_stance == 1 {
		s = crouch_spec(true)
	}
	s.pelvis.x -= 0.08 * d
	s.lean_f -= 0.15 * d
	for side in Side {
		s.foot[side].x -= 0.04 * d
	}
	set_hands(&s, f.block_stance == 1 ? HAND_GUARD_LOW : HAND_GUARD_HIGH)
	return s
}

@(private)
guard_spec :: proc "contextless" (sf: i32) -> Spec {
	s := neutral_spec(sf)
	s.lean_f = 0.02
	set_hands(&s, HAND_GUARD_HIGH)
	return s
}

// ---- Attacks. The striking limb's tip lands on the sim hit-volume centre during the ACTIVE frames. ----
@(private)
Atk_Look :: struct {
	limb:                Limb,
	lunge, drop, lean:   f32, // slide-step forward, pelvis drop, torso lean at full extension
	twist:               f32, // shoulder yaw for punches
	chamber:             V3, // foot chamber offset from its rest position (kicks)
}

@(private)
ATK_LOOKS := [4]Atk_Look {
	{.Hand_L, 0.30, 0.02, 0.28, 0.5, {}},
	{.Hand_R, 0.38, 0.12, 0.35, -0.5, {}},
	{.Foot_L, 0.40, 0.38, 0.45, 0, {-0.15, 0, 0.12}},
	{.Foot_R, 0.38, 0.02, -0.30, 0, {0.05, 0, 0.50}},
}

// Windup amount w (0..1, limb pulled to its chamber) and extension (0..1, 1 on every active frame).
// `n` is the Tekken frame number (entry step = 1), same convention as sim.attack_active.
@(private)
strike_phase :: proc "contextless" (n, startup, active, recovery: i32) -> (w, ext: f32) {
	snap := clamp(startup / 4, 2, 6)
	wl := max(startup - snap, 1)
	switch {
	case n < startup - snap:
		return smooth(f32(n) / f32(wl)), 0
	case n < startup:
		k := f32(n - (startup - snap)) / f32(snap)
		return 1 - k, smooth(k)
	case n < startup + active:
		return 0, 1
	}
	r := f32(n - (startup + active)) / f32(max(recovery, 1))
	return 0, 1 - smooth(r)
}

@(private)
attack_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	id := clamp(f.atk, 1, 4)
	row := sim.attack_row(id)
	look := ATK_LOOKS[id - 1]
	w, ext := strike_phase(sf + 1, row.startup, row.active, row.recovery)

	s := neutral_spec(sf)
	s.pelvis.x = look.lunge * ext - 0.06 * w
	s.pelvis.z = STAND_H - look.drop * ext
	s.lean_f = 0.06 + (look.lean - 0.06) * ext
	s.twist = look.twist * ext
	for side in Side {
		s.foot[side].x += look.lunge * ext - 0.06 * w
	}
	set_hands(&s, HAND_GUARD)

	lo, hi := sim.level_band(row.level)
	tip := V3{fx(row.reach), 0, (fx(lo) + fx(hi)) * 0.5}
	switch look.limb {
	case .Hand_L, .Hand_R:
		side: Side = look.limb == .Hand_L ? .L : .R
		guard := s.hand[side]
		chamber := guard + V3{-0.15, 0, -0.04}
		s.hand[side] = lerp(lerp(guard, chamber, w), tip, ext)
	case .Foot_L, .Foot_R:
		side: Side = look.limb == .Foot_L ? .L : .R
		tip.z = max(tip.z, FOOT_REST)
		rest := s.foot[side]
		chamber := rest + look.chamber
		s.foot[side] = lerp(lerp(rest, chamber, w), tip, ext)
		s.planted[side] = w < 0.02 && ext < 0.02
	}
	s.striking[look.limb] = sim.attack_active(f)
	return s
}

// ---- Knockdown loop (sim states_knockdown.odin). LOCAL coords: +x = toward the opponent. ----
@(private)
LIE_Z :: 0.12 // pelvis height when lying flat (the head sphere is 0.11 in radius)

// Orientation of a knockdown state: which way the HEAD points (+1 toward the opponent, -1 away) and
// whether the face is up. Grounded states carry it themselves; Air_Hit / Kd_Bounce / Wake_Stand read
// the sim's kd_orient. Anything else (corrupt) falls back to FUFT, the Phase 1 default.
@(private)
orientation :: proc "contextless" (f: ^sim.Fighter) -> (head: f32, face_up: bool) {
	st := sim.is_grounded_state(f.state) ? f.state : sim.kd_orientation(f)
	#partial switch st {
	case .FUFA:
		return 1, true
	case .FDFT:
		return -1, false
	case .FDFA:
		return 1, false
	}
	return -1, true // FUFT
}

// Flat on the floor. Head along +-x, feet the other way. Face up = arms splayed at the sides, face
// down = arms thrown out past the head. Limbs are kept (nearly) straight so no joint dips under the floor.
@(private)
lying_spec :: proc "contextless" (head: f32, face_up: bool) -> (s: Spec) {
	s.pelvis = {0, 0, LIE_Z}
	s.tilt = head * math.PI / 2
	s.foot = {.L = {-head * 0.85, 0.16, 0.07}, .R = {-head * 0.85, -0.16, 0.07}}
	s.planted = {.L = true, .R = true}
	if face_up {
		s.hand = {.L = {head * 0.15, 0.62, 0.10}, .R = {head * 0.15, -0.62, 0.10}}
	} else {
		s.hand = {.L = {head * 1.14, 0.25, 0.10}, .R = {head * 1.14, -0.25, 0.10}}
	}
	return
}

// Launched: limbs flail while the body rotates toward its lying pose as the arc plays out.
@(private)
air_hit_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	head, up := orientation(f)
	est := 2 * fx(sim.AIR_HIT_VY) / fx(sim.GRAVITY) // frames of the arc from the floor
	p := smooth(f32(sf) / (est - 2))
	w := 0.12 * math.sin(f32(sf) * 0.8)
	s := neutral_spec(sf)
	s.pelvis.z = 0.80
	s.lean_f = -0.2
	s.foot = {.L = {-0.20, 0.22, 0.45 + w}, .R = {0.10, -0.25, 0.30 - w}}
	s.planted = {.L = false, .R = false}
	set_hands(&s, [Side]V3{.L = {0.05, 0.60, 0.25 + w}, .R = {-0.10, -0.55, 0.30 - w}})
	return lerp_spec(s, lying_spec(head, up), p)
}

// Impact on the floor: squashed, small rebound, settling at LIE_Z over KD_BOUNCE_FRAMES.
@(private)
kd_bounce_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	head, up := orientation(f)
	t := clamp(f32(sf) / sim.KD_BOUNCE_FRAMES, 0, 1)
	b := math.sin(math.PI * t)
	s := lying_spec(head, up)
	s.pelvis.z = LIE_Z - 0.02 * (1 - t) + 0.10 * b
	for side in Side {
		s.foot[side].z += 0.12 * b
		s.hand[side].z += 0.06 * b
		s.planted[side] = b < 0.02
	}
	return s
}


// One case per Fighter_State and NO default: adding a state to the sim enum is a compile error here
// until it gets a pose. Out-of-range (corrupted) enum values match nothing and keep the neutral pose.
@(private)
build_spec :: proc "contextless" (f: ^sim.Fighter, who: int) -> Spec {
	sf := clamp(f.state_frame, 0, sim.STATE_FRAME_CAP)
	s := neutral_spec(sf)
	switch f.state {
	case .Neutral:
	case .Walk_F:
		s = fwd_gait_spec(sf, WALK_F_GAIT, fx(sim.WALK_F_SPEED), 0, 1, 0.80, 0.10, 0.07, 0, 5)
	case .Walk_B:
		s = fwd_gait_spec(sf, WALK_B_GAIT, fx(sim.WALK_B_SPEED), 0, -1, 0.80, 0.0, 0.02, 0.10, 5)
	case .Sidestep:
		s = side_gait_spec(f, who, sf, fx(sim.SIDESTEP_SPEED), 3)
	case .Sidewalk:
		s = side_gait_spec(f, who, sf, fx(sim.SIDEWALK_SPEED), 4)
	case .Dash_F:
		s = fwd_gait_spec(sf, DASH_GAIT, fx(sim.DASH_SPEED), 0, 1, 0.72, 0.32, 0.25, -0.12, 3)
	case .Run:
		// continues the dash phase it was entered from (Run only starts at DASH_RUN_CHECK_FRAME)
		d0 := fx(sim.DASH_SPEED) * f32(sim.DASH_RUN_CHECK_FRAME)
		s = fwd_gait_spec(sf, DASH_GAIT, fx(sim.RUN_SPEED), d0, 1, 0.72, 0.36, 0.25, -0.12, 0)
	case .Backdash:
		s = backdash_spec(sf)
	case .Crouch:
		s = crouch_spec(false)
	case .Pre_Jump:
		s = pre_jump_spec(f, sf)
	case .Jump:
		s = jump_spec(f, sf)
	case .Crouch_Block:
		s = crouch_spec(true)
	case .Rising:
		s = lerp_spec(crouch_spec(false), neutral_spec(sf), f32(sf) / sim.RISING_FRAMES)
	case .Guard:
		s = guard_spec(sf)
	case .Attack:
		s = attack_spec(f, sf)
	case .Hit_Stun:
		s = hit_stun_spec(f, sf)
	case .Block_Stun:
		s = block_stun_spec(f, sf)
	case .Air_Hit:
		s = air_hit_spec(f, sf)
	case .Kd_Bounce:
		s = kd_bounce_spec(f, sf)
	case .FUFA, .FDFT, .FUFT, .FDFA:
		head, up := orientation(f)
		s = lying_spec(head, up)
	case .Wake_Stand:
		s = wake_stand_spec(f, sf)
	case .Wake_Crouch:
		s = wake_crouch_spec(f, sf)
	case .Roll_F:
		s = reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, 1, 0, false))
	case .Roll_B:
		s = reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, -1, 0, false))
	case .Roll_FL, .Roll_FR: // somersault with a lean toward the side it travels
		s = reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, 1, side_roll_sign(f, who) * 0.5, false))
	case .Side_Roll_L:
		s = reach_ok(roll_spec(f, sf, sim.SIDE_ROLL_FRAMES, 0, side_roll_sign(f, who), false))
	case .Side_Roll_R:
		s = reach_ok(roll_spec(f, sf, sim.SIDE_ROLL_FRAMES, 0, side_roll_sign(f, who), false))
	case .Wake_Backdash:
		s = reach_ok(wake_backdash_spec(f, sf))
	case .Tech_Roll_L:
		s = reach_ok(roll_spec(f, sf, sim.TECH_ROLL_FRAMES, 0, side_roll_sign(f, who), true))
	case .Tech_Roll_R:
		s = reach_ok(roll_spec(f, sf, sim.TECH_ROLL_FRAMES, 0, side_roll_sign(f, who), true))
	case .Quick_Back_Roll:
		s = reach_ok(quick_back_roll_spec(f, sf))
	case .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick:
		s = wake_attack_spec(f, sf)
	case .Crouch_Walk:
		s = reach_ok(crouch_walk_spec(sf))
	case .Crouch_Dash:
		s = reach_ok(crouch_dash_spec(sf))
	case .Quick_Stand:
		s = quick_stand_spec(f, sf)
	case .Bt_Neutral:
		s = bt_neutral_spec(sf)
	case .Bt_Walk_Away:
		s = fwd_gait_spec(sf, WALK_B_GAIT, fx(sim.BT_WALK_SPEED), 0, 1, 0.80, 0.04, 0.03, -0.04, 5)
	case .Bt_Turn:
		s = bt_turn_spec(sf)
	case .Bt_Crouch:
		s = crouch_spec(false)
	case .Landing:
		s = landing_spec(sf)
	}
	return s
}
