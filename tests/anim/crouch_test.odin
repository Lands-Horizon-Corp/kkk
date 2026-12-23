package anim_tests

// The Tekken crouch (ADR 0025): a squat with both feet planted wide, no knee on the floor, hips at the crouch height, and every
// d+ move starting from and returning to it. Runs the REAL sim and reads the pose the renderer draws (blend_pose). Render only.
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:testing"
import "game:sim"

@(private = "file")
BTNS :: sim.Input{.B1, .B2, .B3, .B4}

@(private = "file")
Cmove :: struct {
	name: string,
	inp:  sim.Input,
	row:  i32,
	kick: bool,
	sup:  Side, // the support foot of a kick (the other foot strikes)
}

@(private = "file")
CROUCH_MOVES := [?]Cmove {
	{"d+3", sim.Input{.Down, .B3}, 23, true, .R},
	{"d+4", sim.Input{.Down, .B4}, 24, true, .L},
	{"d/b+4", sim.Input{.Down, .Left, .B4}, 25, true, .L},
}

@(private = "file")
limb_for :: proc(button: sim.Button) -> Limb {
	limbs := [4]Limb{.Hand_L, .Hand_R, .Foot_L, .Foot_R}
	return limbs[clamp(int(button) - int(sim.Button.B1), 0, 3)]
}

@(private = "file")
FEET_MAX_Y :: 0.10 // a planted foot (ankle) height above the floor
@(private = "file")
KNEE_MIN_Y :: 0.12 // a knee below this is on the floor (the old kneel measured 0.05)

@(private = "file")
crouch_state :: proc(st: sim.Fighter_State) -> bool {
	return st == .Crouch || st == .Crouch_Block || st == .Crouch_Walk || st == .Crouch_Dash
}

// Crouch, crouch guard, crouch walk and crouch dash: both feet on the floor, wide apart, no knee on the floor, hips low.
@(test)
test_crouch_pose_has_both_feet_planted_wide_with_no_knee_on_the_floor :: proc(t: ^testing.T) {
	Sc :: struct {
		name:   string,
		script: []Seg,
	}
	scs := [?]Sc {
		{"crouch", []Seg{{N, 5}, {D, 30}, {N, 20}}},
		{"crouch_walk", []Seg{{N, 5}, {DR, 30}, {N, 20}}},
		{"crouch_guard", []Seg{{N, 5}, {DL, 25}, {N, 20}}},
		{"crouch_dash", []Seg{{N, 5}, {R, 1}, {N, 1}, {D, 1}, {DR, 3}, {N, 30}}},
	}
	for sc in scs {
		recs := run_script(sc.script, FAR, true)
		defer delete(recs)
		n := 0
		for &r in recs {
			if !crouch_state(r.st) || r.sf < 6 {continue}
			n += 1
			p := &r.pose
			ctx := fmt.tprintf("%s %v sf %d", sc.name, r.st, r.sf)
			pelvis := p.pelvis.y - r.y
			testing.expectf(t, pelvis > 0.20 && pelvis < 0.42, "%s: pelvis %v m is outside the crouch range 0.20 .. 0.42", ctx, pelvis)
			lo := local_joint(&r, p.foot[.L])
			ro := local_joint(&r, p.foot[.R])
			testing.expectf(t, lo.y - ro.y > 0.38, "%s: feet only %v m apart, want a wide stance", ctx, lo.y - ro.y)
			for s in Side {
				testing.expectf(t, p.foot[s].y - r.y < FEET_MAX_Y, "%s: %v foot %v m off the floor", ctx, s, p.foot[s].y - r.y)
				testing.expectf(t, p.knee[s].y - r.y > KNEE_MIN_Y, "%s: %v knee %v m is on the floor", ctx, s, p.knee[s].y - r.y)
			}
			if r.st == .Crouch || r.st == .Crouch_Block {
				testing.expectf(t, p.planted[.L] && p.planted[.R], "%s: both feet must be flagged planted", ctx)
			}
		}
		testing.expectf(t, n >= 4, "%s: only %d crouch ticks", sc.name, n)
	}
}

// Rise from a crouch and the drop into it use the same pose, smoothly: nothing above the worst per-tick limits.
@(test)
test_crouch_entry_and_rise_stay_within_the_pose_change_limits :: proc(t: ^testing.T) {
	names := JOINT_NAMES
	scs := [?][]Seg {
		{{N, 5}, {D, 30}, {N, 30}}, // stand, crouch, rise
		{{N, 5}, {DL, 25}, {N, 30}}, // crouch guard
		{{N, 5}, {D, 30}, {DR, 30}, {D, 20}, {N, 30}}, // crouch, crouch walk, crouch, rise
		{{N, 5}, {R, 1}, {N, 1}, {D, 1}, {DR, 3}, {N, 40}}, // crouch dash
	}
	for script, i in scs {
		recs := run_script(script, FAR, true)
		defer delete(recs)
		d := max_step(recs[:], 1, len(recs))
		ctx := fmt.tprintf("script %d", i)
		testing.expectf(t, d.joint_d < 0.30, "%s: joint %s moved %v m in one tick at %d", ctx, names[d.joint], d.joint_d, d.frame)
		testing.expectf(t, d.pelvis_d < 0.15, "%s: pelvis moved %v m in one tick at %d", ctx, d.pelvis_d, d.frame)
		testing.expectf(t, d.lean_d < 0.30, "%s: lean changed %v rad in one tick at %d", ctx, d.lean_d, d.frame)
	}
}

// Every crushing d+ low, every tick of the move (d+1 / d/b+2 are shallow half-squats since ADR 0027: see DF_MOVES): the feet stay on the floor (the striking foot of a kick excepted), the support foot does not
// move in the world, no knee touches the floor, the hips stay in the crouch range, the pelvis changes slowly.
@(test)
test_crouch_attacks_keep_the_feet_planted_the_knees_up_and_the_hips_low :: proc(t: ^testing.T) {
	for mv in CROUCH_MOVES {
		script := []Seg{{D, 30}, {mv.inp, 1}, {mv.inp - BTNS, 2}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		a0, a1 := state_span(recs[:], .Attack)
		testing.expectf(t, a0 > 0 && recs[a0].atk == mv.row, "%s: expected row %d", mv.name, mv.row)
		if a0 <= 0 {continue}
		striker := limb_for(sim.attack_row(mv.row).button)
		for i in a0 ..= a1 {
			r := &recs[i]
			p := &r.pose
			ctx := fmt.tprintf("%s sf %d", mv.name, r.sf)
			pelvis := p.pelvis.y - r.y
			testing.expectf(t, pelvis > 0.20 && pelvis < 0.45, "%s: pelvis %v m is outside the crouch range", ctx, pelvis)
			for s in Side {
				testing.expectf(t, p.knee[s].y - r.y > KNEE_MIN_Y, "%s: %v knee %v m is on the floor", ctx, s, p.knee[s].y - r.y)
				if mv.kick && s != mv.sup {continue} // the striking leg of a kick leaves the floor
				testing.expectf(t, p.foot[s].y - r.y < FEET_MAX_Y, "%s: %v foot %v m off the floor", ctx, s, p.foot[s].y - r.y)
				// the planted foot is a fixed point of the whole move (a slide-step from a crouch would show here)
				a := local_joint(&recs[i - 1], recs[i - 1].pose.foot[s])
				b := local_joint(r, p.foot[s])
				testing.expectf(t, linalg.length(a - b) < 0.01, "%s: %v foot moved %v m in one tick", ctx, s, linalg.length(a - b))
			}
		}
		d := max_step(recs[:], a0 - 2, a1 + 12)
		testing.expectf(t, d.pelvis_d < 0.12, "%s: pelvis moved %v m in one tick", mv.name, d.pelvis_d)
		testing.expectf(t, d.lean_d < 0.30, "%s: lean changed %v rad in one tick", mv.name, d.lean_d)
		_ = striker
	}
}

// The strike reaches: the tip is within 0.05 m of the hit volume centre on every active tick, and a punch visibly extends the arm
// (the fist ends at least 0.45 m from the shoulder, the arm is 0.60 m long; a fist kept near the chest measured 0.30 m).
@(test)
test_crouch_attacks_strike_tip_reaches_the_volume_with_a_visibly_extended_limb :: proc(t: ^testing.T) {
	for mv in CROUCH_MOVES {
		script := []Seg{{D, 30}, {mv.inp, 1}, {mv.inp - BTNS, 2}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		limb := limb_for(sim.attack_row(mv.row).button)
		live := 0
		for &r in recs {
			if r.st != .Attack || !r.vol_ok {continue}
			live += 1
			p := &r.pose
			tip := limb_tip(p, limb)
			dh := math.sqrt((tip.x - r.vol.x) * (tip.x - r.vol.x) + (tip.z - r.vol.y) * (tip.z - r.vol.y))
			testing.expectf(t, dh < 0.05, "%s sf %d: tip %v m from the hit volume", mv.name, r.sf, dh)
			if !mv.kick {
				sh := p.shoulder[limb == .Hand_L ? Side.L : Side.R]
				ext := linalg.length(tip - sh)
				testing.expectf(t, ext > 0.45, "%s sf %d: the arm is only %v m extended", mv.name, r.sf, ext)
			}
		}
		testing.expectf(t, live >= 2, "%s: %d live ticks", mv.name, live)
	}
}

// b+3 and b+4: the torso sways back before the kick, holds it through the strike and recovers afterwards. A plain 3 does not.
@(test)
test_back_kicks_sway_the_torso_back_before_the_strike_and_recover :: proc(t: ^testing.T) {
	Bk :: struct {
		name: string,
		inp:  sim.Input,
		row:  i32,
	}
	for bk in ([?]Bk{{"b+3", sim.Input{.Left, .B3}, 26}, {"b+4", sim.Input{.Left, .B4}, 27}}) {
		script := []Seg{{N, 20}, {bk.inp, 1}, {bk.inp - BTNS, 2}, {N, 80}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		a0, a1 := state_span(recs[:], .Attack)
		testing.expectf(t, a0 > 0 && recs[a0].atk == bk.row, "%s: expected row %d", bk.name, bk.row)
		if a0 <= 0 {continue}
		row := sim.attack_row(bk.row)
		rest, _ := torso_lean(&recs[a0 - 2])
		mid, _ := torso_lean(&recs[a0 + int(row.startup) / 2])
		active, _ := torso_lean(&recs[a0 + int(row.startup)])
		after, _ := torso_lean(&recs[min(a1 + 25, len(recs) - 1)])
		testing.expectf(t, mid < rest - 0.15, "%s: no sway before the strike (rest %v, half way %v)", bk.name, rest, mid)
		testing.expectf(t, active < -0.20, "%s: torso lean %v rad at the strike, want a lean back", bk.name, active)
		testing.expectf(t, active < rest - 0.40, "%s: sway only %v rad", bk.name, rest - active)
		testing.expectf(t, after > rest - 0.10, "%s: the torso did not recover (%v vs rest %v)", bk.name, after, rest)
	}
	// a plain high kick (3) leans back far less than the sway
	script := []Seg{{N, 20}, {sim.Input{.B3}, 1}, {N, 80}}
	recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
	defer delete(recs)
	a0, _ := state_span(recs[:], .Attack)
	rest, _ := torso_lean(&recs[a0 - 2])
	active, _ := torso_lean(&recs[a0 + int(sim.attack_row(3).startup)])
	testing.expectf(t, active > rest - 0.40, "plain 3 leaned %v rad back, that is the b+3 sway", rest - active)
}

// d+3,3: the pelvis climbs from the squat to the standing mid kick gradually across the link, no tick above the per-tick limit,
// and the striking foot does not teleport (the old kneel popped).
@(test)
test_crouch_low_kick_string_has_no_pelvis_pop_between_the_hits :: proc(t: ^testing.T) {
	script := []Seg{{D, 30}, {sim.Input{.Down, .B3}, 1}, {sim.Input{.Down}, 2}, {N, 14}, {sim.Input{.B3}, 1}, {N, 70}}
	recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
	defer delete(recs)
	l0 := -1
	for r, i in recs {
		if r.st == .Attack && r.atk == 30 {
			l0 = i
			break
		}
	}
	testing.expect(t, l0 > 0, "d+3,3 never linked")
	if l0 <= 0 {return}
	worst_pel, worst_joint, worst_lean: f32
	for i in l0 - 1 ..< l0 + 12 {
		a, b := &recs[i], &recs[i + 1]
		worst_pel = max(worst_pel, abs(b.pose.pelvis.y - a.pose.pelvis.y))
		worst_lean = max(worst_lean, abs(torso_lean_f(b) - torso_lean_f(a)))
	}
	d := max_step(recs[:], l0 - 1, l0 + 12)
	worst_joint = d.joint_d
	testing.expectf(t, worst_pel <= 0.12, "pelvis moved %v m in one tick across the link (limit 0.12, hard limit 0.15)", worst_pel)
	testing.expectf(t, worst_lean < 0.25, "lean changed %v rad in one tick across the link", worst_lean)
	testing.expectf(t, worst_joint < 0.30, "a joint moved %v m in one tick across the link", worst_joint)
	// the rise spreads over several ticks: no single tick carries more than half of it
	total := recs[l0 + 8].pose.pelvis.y - recs[l0 - 1].pose.pelvis.y
	testing.expectf(t, total > 0.15, "the pelvis rose only %v m across the link", total)
	testing.expectf(t, worst_pel < 0.5 * total, "one tick carries %v of the %v m rise", worst_pel, total)
}

@(private = "file")
torso_lean_f :: proc(r: ^Rec) -> f32 {
	f, _ := torso_lean(r)
	return f
}

// ---- shallow down moves (d+1, d/b+2, d/f+ x4; ADR 0025 / 0027): the same squat guarantees, with the hips only part way down ----

@(private = "file")
DF_MOVES := [?]Cmove {
	{"d+1", sim.Input{.Down, .B1}, 14, false, .L},
	{"d/b+2", sim.Input{.Down, .Left, .B2}, 15, false, .L},
	{"d/f+1", sim.Input{.Down, .Right, .B1}, 9, false, .L},
	{"d/f+2", sim.Input{.Down, .Right, .B2}, 10, false, .L},
	{"d/f+3", sim.Input{.Down, .Right, .B3}, 28, true, .R},
	{"d/f+4", sim.Input{.Down, .Right, .B4}, 29, true, .L},
}

// Every tick of every d/f+ move from a standing start: no knee on the floor, the support foot of a kick on the floor and fixed, the
// pelvis between the squat and the standing height, per tick step limits (joint 0.30 m, pelvis 0.15 m, lean 0.30 rad) including the
// half-squat blend in (before the strike) and out (the recovery).
@(test)
test_df_attacks_blend_into_a_half_squat_and_keep_the_support_foot_and_knees_up :: proc(t: ^testing.T) {
	names := JOINT_NAMES
	stand := run_script([]Seg{{N, 30}}, FAR, true)
	defer delete(stand)
	squat := run_script([]Seg{{D, 40}}, FAR, true)
	defer delete(squat)
	pel_stand := stand[len(stand) - 1].pose.pelvis.y - stand[len(stand) - 1].y
	pel_squat := squat[len(squat) - 1].pose.pelvis.y - squat[len(squat) - 1].y
	for mv in DF_MOVES {
		script := []Seg{{N, 30}, {mv.inp, 1}, {mv.inp - BTNS, 2}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		a0, a1 := state_span(recs[:], .Attack)
		testing.expectf(t, a0 > 0 && recs[a0].atk == mv.row, "%s: expected row %d", mv.name, mv.row)
		if a0 <= 0 {continue}
		lowest := f32(1e9)
		for i in a0 ..= a1 {
			r := &recs[i]
			p := &r.pose
			ctx := fmt.tprintf("%s sf %d", mv.name, r.sf)
			pelvis := p.pelvis.y - r.y
			lowest = min(lowest, pelvis)
			testing.expectf(t, pelvis > pel_squat - 0.03 && pelvis < pel_stand + 0.03, "%s: pelvis %v m outside the squat %v .. stand %v range", ctx, pelvis, pel_squat, pel_stand)
			for s in Side {
				testing.expectf(t, p.knee[s].y - r.y > KNEE_MIN_Y, "%s: %v knee %v m is on the floor", ctx, s, p.knee[s].y - r.y)
				if mv.kick && s != mv.sup {continue}
				testing.expectf(t, p.foot[s].y - r.y < FEET_MAX_Y, "%s: %v foot %v m off the floor", ctx, s, p.foot[s].y - r.y)
			}
			if mv.kick && i > a0 {
				a := local_joint(&recs[i - 1], recs[i - 1].pose.foot[mv.sup])
				b := local_joint(r, p.foot[mv.sup])
				// the stance shuffles in over the first ticks (the half squat widens the feet: 0.043 m per tick measured), then is fixed; the render
				// holds the previous pose for the 3 provisional ticks of a single (ADR 0032), so the shuffle starts 3 ticks later
				lim := r.sf <= 8 ? f32(0.06) : 0.01
				testing.expectf(t, linalg.length(a - b) < lim, "%s: support foot moved %v m in one tick (limit %v)", ctx, linalg.length(a - b), lim)
			}
		}
		// half way: a visible dip from standing, but never the full squat
		testing.expectf(t, lowest < pel_stand - 0.04, "%s: the hips only dipped to %v m from standing %v m", mv.name, lowest, pel_stand)
		testing.expectf(t, lowest > pel_squat + 0.02, "%s: the hips went to the full squat (%v vs %v m)", mv.name, lowest, pel_squat)
		d := max_step(recs[:], 29, a1 + 40)
		// the striking limb whips out faster than any other joint (a standing 1 / 4 measures 0.57 / 0.72 m): the move as a whole is
		// held to the fuzz limit, the blend out after the strike to the 0.30 m limit. The shallow squat (ADR 0027) leaves the limb a
		// longer path than the old half squat did: 0.48 m measured (d/f+2 hand, d/f+3 foot), was under 0.45.
		testing.expectf(t, d.joint_d < 0.50, "%s: joint %s moved %v m in one tick at %d", mv.name, names[d.joint], d.joint_d, d.frame)
		out := max_step(recs[:], a1 + 1, a1 + 40)
		testing.expectf(t, out.joint_d < 0.30, "%s: joint %s moved %v m in one tick at %d on the way out", mv.name, names[out.joint], out.joint_d, out.frame)
		testing.expectf(t, d.pelvis_d < 0.15, "%s: pelvis moved %v m in one tick at %d", mv.name, d.pelvis_d, d.frame)
		testing.expectf(t, d.lean_d < 0.30, "%s: lean changed %v rad in one tick at %d", mv.name, d.lean_d, d.frame)
		// the recovery returns to the standing hips
		end := &recs[len(recs) - 1]
		testing.expectf(t, abs(end.pose.pelvis.y - end.y - pel_stand) < 0.03, "%s: hips did not return to standing (%v vs %v)", mv.name, end.pose.pelvis.y - end.y, pel_stand)
	}
}

// The strike reaches: tip within 0.05 m of the hit volume on every live tick, a punch arm visibly extended.
@(test)
test_df_attacks_strike_tip_reaches_the_volume :: proc(t: ^testing.T) {
	for mv in DF_MOVES {
		script := []Seg{{N, 30}, {mv.inp, 1}, {mv.inp - BTNS, 2}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		limb := limb_for(sim.attack_row(mv.row).button)
		live := 0
		for &r in recs {
			if r.st != .Attack || !r.vol_ok {continue}
			live += 1
			p := &r.pose
			tip := limb_tip(p, limb)
			dh := math.sqrt((tip.x - r.vol.x) * (tip.x - r.vol.x) + (tip.z - r.vol.y) * (tip.z - r.vol.y))
			testing.expectf(t, dh < 0.05, "%s sf %d: tip %v m from the hit volume", mv.name, r.sf, dh)
			if !mv.kick {
				ext := linalg.length(tip - p.shoulder[limb == .Hand_L ? Side.L : Side.R])
				testing.expectf(t, ext > 0.45, "%s sf %d: the arm is only %v m extended", mv.name, r.sf, ext)
			}
		}
		testing.expectf(t, live >= 2, "%s: %d live ticks", mv.name, live)
	}
}

// d/f+1,4 and d/f+3,3: the follow-up rises from the half squat to standing without a pop at the link.
@(test)
test_df_strings_rise_from_the_half_squat_without_a_pop :: proc(t: ^testing.T) {
	names := JOINT_NAMES
	Str :: struct {
		name:  string,
		first: sim.Input,
		next:  sim.Input,
		link:  i32,
	}
	for s in ([?]Str{{"d/f+1,4", sim.Input{.Down, .Right, .B1}, sim.Input{.B4}, 43}, {"d/f+3,3", sim.Input{.Down, .Right, .B3}, sim.Input{.B3}, 31}}) {
		script := []Seg{{N, 30}, {s.first, 1}, {s.first - BTNS, 2}, {N, 14}, {s.next, 1}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		l0 := -1
		for r, i in recs {
			if r.st == .Attack && r.atk == s.link {
				l0 = i
				break
			}
		}
		testing.expectf(t, l0 > 0, "%s never linked", s.name)
		if l0 <= 0 {continue}
		d := max_step(recs[:], 29, l0 + 30)
		// 0.48 m measured (d/f+3 kick foot): the shallow squat gives the limb a longer path than the old half squat
		testing.expectf(t, d.joint_d < 0.50, "%s: joint %s moved %v m in one tick at %d", s.name, names[d.joint], d.joint_d, d.frame)
		_, last := state_span(recs[:], .Attack)
		out := max_step(recs[:], last + 1, last + 40)
		testing.expectf(t, out.joint_d < 0.30, "%s: joint %s moved %v m in one tick at %d on the way out", s.name, names[out.joint], out.joint_d, out.frame)
		testing.expectf(t, d.pelvis_d < 0.15, "%s: pelvis moved %v m in one tick at %d", s.name, d.pelvis_d, d.frame)
		testing.expectf(t, d.lean_d < 0.30, "%s: lean changed %v rad in one tick at %d", s.name, d.lean_d, d.frame)
		for &r in recs[l0:] {
			if r.st != .Attack || !r.vol_ok {continue}
			tip := limb_tip(&r.pose, limb_for(sim.attack_row(s.link).button))
			dh := math.sqrt((tip.x - r.vol.x) * (tip.x - r.vol.x) + (tip.z - r.vol.y) * (tip.z - r.vol.y))
			testing.expectf(t, dh < 0.05, "%s sf %d: tip %v m from the hit volume", s.name, r.sf, dh)
			for sd in Side {
				testing.expectf(t, r.pose.knee[sd].y - r.y > KNEE_MIN_Y, "%s sf %d: %v knee on the floor", s.name, r.sf, sd)
			}
		}
	}
}
