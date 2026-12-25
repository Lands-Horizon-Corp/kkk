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

// The distance the gait phase advances by. `travel` >= 0 is the body's MEASURED travel since the gait began (render-side
// Blender: exact under wall slide, pushbox and the sidewalk ease-out); negative = nominal sim speed x state_frame (+ dist0).
@(private)
gait_dist :: #force_inline proc "contextless" (travel, dist0, speed: f32, sf: i32) -> f32 {
	return travel >= 0 ? travel : dist0 + speed * f32(sf)
}

// Walk / dash / run along the facing axis. `dist0` = distance already covered before this state began.
@(private)
fwd_gait_spec :: proc "contextless" (sf: i32, g: Gait, speed, dist0, dir, pelvis_h, lean, arm_amp, hand_up: f32, ramp_frames: f32, travel: f32) -> Spec {
	base := neutral_spec(sf)
	s := base
	ph := gait_dist(travel, dist0, speed, sf) / g.stride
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
side_gait_spec :: proc "contextless" (f: ^sim.Fighter, who: int, sf: i32, speed: f32, ramp_frames: f32, travel: f32) -> Spec {
	m := f32(clamp(f.side_dir, -1, 1)) * (who == 0 ? f32(1) : -1) // +1 = toward the fighter's LEFT
	base := neutral_spec(sf)
	base.foot = {.L = {0.06, 0.07, FOOT_REST}, .R = {-0.06, -0.07, FOOT_REST}}
	s := base
	s.pelvis.z = 0.82
	s.lean_l = 0.12 * m
	apply_gait(&s, SIDE_GAIT, gait_dist(travel, 0, speed, sf) / SIDE_GAIT.stride, m, 0.12, {0, 1, 0})
	set_hands(&s, HAND_GUARD)
	if ramp_frames > 0 {
		s = lerp_spec(base, s, f32(sf) / ramp_frames)
	}
	return s
}

// The Tekken crouch (ADR 0025): a squat with BOTH feet planted wide, knees bent and pointing over the toes, hips low, torso
// nearly upright with a slight forward lean, guard hands up. No knee touches the floor. The head top stays within 0.14 m of the
// sim crouch hurt cylinder (1.0 m); the stagger is small so a kick can use either foot as the support.
@(private)
CROUCH_PELVIS :: V3{-0.06, 0, 0.285}
@(private)
CROUCH_LEAN :: 0.60

@(private)
crouch_spec :: proc "contextless" (low_guard: bool) -> (s: Spec) {
	s.pelvis = CROUCH_PELVIS
	s.lean_f = CROUCH_LEAN
	s.foot = {.L = {0.22, 0.24, FOOT_REST}, .R = {0.16, -0.24, FOOT_REST}}
	s.knee_out = 0.0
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
	for side in Side {
		s.planted[side] = k < 0.02 // the feet shuffle round with the turn (the figure rotates 18 deg per frame about its centre)
	}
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
	t := clamp(f32(sf) / sim.BACKDASH_FRAMES, 0, 1)
	s := hop_spec(t, sf)
	// The body glides back at BACKDASH_SPEED on every frame: a foot can never be a fixed point. The feet skim the floor
	// (0.04 m) through the dip frames instead of dragging on it, and the flag says "moving".
	skim := 0.04 * math.sin(math.PI * t)
	for side in Side {
		s.foot[side].z += skim
		s.planted[side] = false
	}
	return s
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
	r := smooth((fx(f.vy) + 0.02) / 0.04) // 1 rising, 0 falling, eased through the apex (a hard flip popped the arms 0.17 m)
	k := clamp(y / 0.2, 0, 1) * smooth(f32(sf) / 6) * (0.8 + 0.2 * r) // the tuck builds over 6 frames (the body rises 0.08 m per frame at takeoff)
	s := neutral_spec(sf)
	s.pelvis.z = STAND_H - 0.04 * k
	s.lean_f = 0.06 + 0.1 * k
	s.foot = {.L = {0.10, 0.13, FOOT_REST + 0.32 * k}, .R = {-0.04, -0.13, FOOT_REST + 0.26 * k}}
	s.planted = {.L = false, .R = false}
	up := 0.02 + 0.12 * r
	set_hands(&s, [Side]V3{.L = {0.24, 0.20, up * k}, .R = {0.20, -0.20, up * k}})
	return s
}

@(private)
hit_stun_spec :: proc "contextless" (f: ^sim.Fighter, sf: i32) -> Spec {
	n := clamp(f.stun_len, 1, sim.STUN_CAP)
	d := clamp(1 - f32(sf) / f32(n), 0, 1)
	s := neutral_spec(sf)
	if sim.is_forced_crouch(f) { // a Forced_Crouch hit (ADR 0023): the victim is folded into the crouch pose, matching the 1.0 m hurt cylinder
		s = crouch_spec(false)
		s.pelvis += {-0.22 * d, 0, -0.03 * d}
		s.lean_f -= 0.60 * d
	} else {
		s.pelvis = {-0.14 * d, 0, STAND_H - 0.06 * d}
		s.lean_f = 0.06 - 0.55 * d
	}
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
strike_phase :: proc "contextless" (n, startup, active, recovery: i32, link := false) -> (w, ext: f32) {
	// A string link starts from the pose of the move before it (a kneeling low kick into a standing mid kick), so its strike is spread
	// over twice as many frames: the body arrives and the limb snaps out together instead of a pop in the last two ticks (ADR 0024).
	snap := clamp(link ? startup - 2 : startup / 4, 2, 6)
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
	id := sim.is_move_row(f.atk) ? f.atk : 1 // any move row; a corrupt id poses as the jab
	row := sim.attack_row(id)
	look := ATK_LOOKS[clamp(int(row.button) - int(sim.Button.B1), 0, 3)] // the limb follows the move's button (1 = left hand, 2 = right hand)
	is_link := .String_Link in row.flags
	// A double kick is airborne: both feet are back on the floor over the first ~55% of its recovery (the held pose read as hovering)
	rec := row.recovery
	if row.chord == .Legs {rec = rec * 5 / 9}
	w, ext := strike_phase(sf + 1, row.startup, row.active, rec, is_link)

	// A mid-height punch (band 0.6-1.3 m) sinks the body and steps in like the right hand always did, whichever hand throws it:
	// the left-hand look alone cannot put the fist 1 m out at 0.95 m height (the IK test caught a 6 cm miss).
	lunge, drop := look.lunge, look.drop
	if row.level == .Mid && (look.limb == .Hand_L || look.limb == .Hand_R) {
		lunge, drop = max(lunge, 0.38), max(drop, 0.12)
	}
	// Kicks (ADR 0023): the look follows the move's level. A High kick leans back and chambers the knee high, a Mid kick
	// chambers lower, a Low (and the crouch lows d+3 / d+4 / d/b+4) sinks the hip. The step in is at least reach - 0.72 m so
	// the straight leg (0.9 m) always reaches the hit-volume centre.
	kick := look.limb == .Foot_L || look.limb == .Foot_R
	if kick {
		switch row.level {
		case .High:
			look.lean, look.chamber, drop = -0.22, {0.08, 0, 0.55}, 0
		case .Mid, .Absolute:
			look.lean, look.chamber, drop = -0.18, {0.10, 0, 0.45}, 0.05
		case .Low:
			drop = 0 // the crouch pose already sinks the hip: any drop folds the support knee toward the floor
		}
		lunge = max(lunge, fx(row.reach) - (row.chord != .None ? 0.55 : 0.72)) // a double kick throws both feet: the hips travel further
	}

	// Crouch moves (ADR 0025): a down input on the press frame (Lows = squat and crush highs; d+1, d/b+2, d/f+ = shallow half-squat, ADR 0027) starts
	// from the crouch pose and returns to it, the body stays low through the whole move and the strike goes in the lower half of the
	// Mid band. The feet stay planted (no slide-step): the hips shift over the feet and the striking limb does the reaching.
	// The sim keeps the standing hurt cylinder during Attack (not changed here).
	duck := attack_duck(row)
	vis := attack_vis(row, sf) // how crouched the body looks on this frame
	base := neutral_spec(sf)
	if vis > 0 {
		base = lerp_spec(base, crouch_spec(false), vis)
	}
	hip_shift := kick ? f32(0.2) : 0.5 // share of the lunge the hips do NOT travel while the feet stay planted (a kick needs the hip within the leg's reach)
	s := base
	body := lunge * ext * (1 - hip_shift * vis) - 0.06 * w // pelvis travel
	slide := (lunge * ext - 0.06 * w) * (1 - vis) // foot travel: a standing slide-step, none from a crouch
	s.pelvis.x = base.pelvis.x + body
	s.pelvis.z = base.pelvis.z - drop * (1 - 0.6 * vis) * ext
	s.lean_f = base.lean_f + (look.lean - 0.06) * (1 - vis) * ext
	s.twist = look.twist * ext
	// b+3 / b+4: the back-sway. The torso leans away as the leg chambers and holds through the strike, then recovers with the leg.
	if kick && row.dir == .B {
		s.lean_f = base.lean_f - 0.55 * max(w, ext)
	}
	// A half or fully ducked kick keeps its support foot fixed on the floor (d/f+3 / d/f+4 used to slide it 0.1 m per tick); the
	// hips shift over it. The striking foot is posed absolutely below, so its slide only shapes the chamber.
	support: Side = look.limb == .Foot_L ? .R : .L
	chord := row.chord != .None // Phase 4 (ADR 0028): two limbs strike together, neither foot is a support
	for side in Side {
		if kick && vis > 0 && side == support && !chord {continue}
		s.foot[side].x += slide
	}
	// The slide-step: feet are fixed points only on frames where the body is not travelling (windup / hold at either end).
	w_prev, ext_prev := strike_phase(sf, row.startup, row.active, rec, is_link)
	slide_prev := (lunge * ext_prev - 0.06 * w_prev) * (1 - vis)
	moved := abs(slide - slide_prev)
	rising := abs(vis - attack_vis(row, sf - 1)) > 0.002 // the stance narrows while a string low stands up: the feet shuffle
	for side in Side {
		s.planted[side] = !rising && (moved < 0.004 || (kick && vis > 0 && side == support && !chord))
	}
	set_hands(&s, HAND_GUARD)

	lo, hi := sim.level_band(row.level)
	tip := V3{fx(row.reach), 0, lerp(fx(lo), fx(hi), 0.5 - 0.3 * duck)}
	if kick && row.level == .High {
		tip.z = fx(lo) + 0.10 // a high kick lands at the bottom of the band: the hip cannot lift the foot to its middle
	}
	// A chord strikes with BOTH limbs of its pair (ADR 0028): the two tips sit CHORD_TIP_SPREAD either side of the volume centre.
	spread: f32 = chord ? CHORD_TIP_SPREAD : 0
	if chord && !kick {
		// two-hand strike: both palms drive out together, shoulders square (no punch twist), the chest leans in
		s.twist = 0
		s.lean_f += 0.10 * ext
	}
	if chord && kick {
		// double kick: both feet leave the floor together, the body falls back behind them (the d+ version stays in its squat)
		s.lean_f = base.lean_f - (0.30 + 0.25 * vis) * ext
		s.pelvis.z += 0.22 * (1 - vis) * ext
	}
	uppercut := .Launches_On_Hit in row.flags && !chord && (look.limb == .Hand_L || look.limb == .Hand_R)
	switch look.limb {
	case .Hand_L, .Hand_R:
		for side in Side {
			if !chord && side != (look.limb == .Hand_L ? Side.L : Side.R) {continue}
			guard := s.hand[side]
			chamber := guard + V3{-0.15, 0, -0.04}
			t := tip
			if uppercut { // WS+2 (ADR 0034): the fist starts low at the hip and rises through the strike, ending high in the Mid band
				chamber = guard + V3{-0.08, 0, -0.34}
				t.z = lerp(fx(lo), fx(hi), 0.85)
			}
			t.y = side == .L ? spread : -spread
			s.hand[side] = lerp(lerp(guard, chamber, w), t, ext)
		}
	case .Foot_L, .Foot_R:
		tip.z = max(tip.z, FOOT_REST)
		for side in Side {
			if !chord && side != (look.limb == .Foot_L ? Side.L : Side.R) {continue}
			rest := s.foot[side]
			chamber := rest + look.chamber
			t := tip
			t.y = side == .L ? spread : -spread
			s.foot[side] = lerp(lerp(rest, chamber, w), t, ext)
			s.planted[side] = w < 0.02 && ext < 0.004 // a kick's recovery eases out slowly: the foot counts as planted only once it has settled (ADR 0023)
		}
	}
	active := sim.attack_active(f)
	s.striking[look.limb] = active
	if chord {
		switch row.chord {
		case .Hands:
			s.striking[.Hand_L], s.striking[.Hand_R] = active, active
		case .Legs:
			s.striking[.Foot_L], s.striking[.Foot_R] = active, active
		case .None:
		}
	}
	return s
}

// How crouched the body is during a move (ADR 0027). A Low (every Low crushes highs, Move_Flag.High_Crush) is the full squat:
// the sim then gives the attacker the crouch hurt cylinder, so the head is below the High band. Every other down move (d+ / d/b+ /
// d/f+) is a SHALLOW half-squat that keeps the head inside the standing hurt cylinder (a High still hits it): it reads as ducking
// the weight, not as crouched.
@(private)
attack_duck :: proc "contextless" (row: sim.Move_Def) -> f32 {
	if .High_Crush in row.flags && (row.level == .Low || row.chord != .None) {return 1} // d+3+4 (ADR 0028) squats like a Low
	#partial switch row.dir {
	case .D, .DB, .DF:
		return SHALLOW_DUCK
	}
	return 0
}

// The share of the squat a non-crushing down move shows (0 = standing, 1 = the full crouch). Measured: head top 1.6 m at 0.15.
@(private)
SHALLOW_DUCK :: 0.15

// Lateral spread (m) of the two tips of a chord about the hit-volume centre (left tip +, right tip -): inside every chord's 0.35 m radius.
@(private)
CHORD_TIP_SPREAD :: 0.08

// Frames before the end of a crushing string low (one that starts from a stand) over which the body rises again; the rise is
// finished at the last frame, so the standing hurt cylinder after the move never meets a squatting pose.
@(private)
SQUAT_RISE_FRAMES :: 10

// How crouched the body looks on state frame `sf` of a move: `attack_duck`, except that a crushing string low rises again over its
// last SQUAT_RISE_FRAMES frames. A d+ crusher keeps the squat to the end (the move returns to the crouch), and so does FC.d/f+4 (ADR 0034).
@(private)
attack_vis :: proc "contextless" (row: sim.Move_Def, sf: i32) -> f32 {
	duck := attack_duck(row)
	if .High_Crush in row.flags && row.level == .Low && row.dir != .D && row.dir != .DB && row.chord == .None && row.stance != .Full_Crouch {
		fade := clamp(f32(sf + 1 - (sim.attack_total(row) - SQUAT_RISE_FRAMES)) / SQUAT_RISE_FRAMES, 0, 1)
		return duck * (1 - smooth(fade))
	}
	return duck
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
build_spec :: proc "contextless" (f: ^sim.Fighter, who: int, travel: f32 = -1) -> Spec {
	sf := clamp(f.state_frame, 0, sim.STATE_FRAME_CAP)
	s := neutral_spec(sf)
	switch f.state {
	case .Neutral:
	case .Walk_F:
		s = fwd_gait_spec(sf, WALK_F_GAIT, fx(sim.WALK_F_SPEED), 0, 1, 0.80, 0.10, 0.07, 0, 0, travel)
	case .Walk_B:
		s = fwd_gait_spec(sf, WALK_B_GAIT, fx(sim.WALK_B_SPEED), 0, -1, 0.80, 0.0, 0.02, 0.10, 0, travel)
	case .Sidestep:
		s = side_gait_spec(f, who, sf, fx(sim.SIDESTEP_SPEED), 0, travel)
	case .Sidewalk:
		s = side_gait_spec(f, who, sf, fx(sim.SIDEWALK_SPEED), 0, travel)
	case .Dash_F:
		s = fwd_gait_spec(sf, DASH_GAIT, fx(sim.DASH_SPEED), 0, 1, 0.72, 0.32, 0.25, -0.12, 0, travel)
	case .Run:
		// continues the dash phase it was entered from (Run only starts at DASH_RUN_CHECK_FRAME)
		d0 := fx(sim.DASH_SPEED) * f32(sim.DASH_RUN_CHECK_FRAME)
		s = fwd_gait_spec(sf, DASH_GAIT, fx(sim.RUN_SPEED), d0, 1, 0.72, 0.36, 0.25, -0.12, 0, travel)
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
		if sf < sim.RISING_FRAMES {
			s.planted = {} // the wide squat stance shuffles in to the standing one while the body rises: the feet move, they are not fixed points
		}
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
		s.planted = {} // launched: the feet are in the air (the lerp from the lying pose left them flagged planted, ADR 0030)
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
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, 1, 0, false)))
	case .Roll_B:
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, -1, 0, false)))
	case .Roll_FL, .Roll_FR: // somersault with a lean toward the side it travels
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.ROLL_FRAMES, 1, side_roll_sign(f, who) * 0.5, false)))
	case .Side_Roll_L:
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.SIDE_ROLL_FRAMES, 0, side_roll_sign(f, who), false)))
	case .Side_Roll_R:
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.SIDE_ROLL_FRAMES, 0, side_roll_sign(f, who), false)))
	case .Wake_Backdash:
		s = reach_ok(wake_backdash_spec(f, sf))
	case .Tech_Roll_L:
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.TECH_ROLL_FRAMES, 0, side_roll_sign(f, who), true)))
	case .Tech_Roll_R:
		s = floor_ok(reach_ok(roll_spec(f, sf, sim.TECH_ROLL_FRAMES, 0, side_roll_sign(f, who), true)))
	case .Quick_Back_Roll:
		s = floor_ok(reach_ok(quick_back_roll_spec(f, sf)))
	case .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick:
		s = wake_attack_spec(f, sf)
	case .Crouch_Walk:
		s = reach_ok(crouch_walk_spec(sf, travel))
	case .Crouch_Dash:
		s = reach_ok(crouch_dash_spec(sf))
	case .Quick_Stand:
		s = quick_stand_spec(f, sf)
	case .Bt_Neutral:
		s = bt_neutral_spec(sf)
	case .Bt_Walk_Away:
		s = fwd_gait_spec(sf, WALK_B_GAIT, fx(sim.BT_WALK_SPEED), 0, 1, 0.80, 0.04, 0.03, -0.04, 0, travel)
	case .Bt_Turn:
		s = bt_turn_spec(sf)
	case .Bt_Crouch:
		s = crouch_spec(false)
	case .Landing:
		s = landing_spec(sf)
	}
	return s
}
