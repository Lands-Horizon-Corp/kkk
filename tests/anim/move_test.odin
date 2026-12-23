package anim_tests

// Movement-animation regression guards (ADR 0020). Everything here runs the REAL sim (game:sim) with scripted inputs and
// reads the pose the renderer draws (anim.blend_pose, the render-side Blender). Helpers: move_harness.odin.
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:testing"
import "game:sim"
import "game:anim"

// Far apart so long runs do not hit the pushbox.
FAR :: Setup{p1 = {-6.5, 0}, p2 = {6.5, 0}}

@(private = "file")
Scn :: struct {
	name:   string,
	script: []Seg,
	su:     Setup,
}

@(private = "file")
S_WALK_F := [?]Seg{{N, 5}, {R, 30}, {N, 20}}
@(private = "file")
S_WALK_B := [?]Seg{{N, 5}, {L, 30}, {N, 20}}
@(private = "file")
S_DASH := [?]Seg{{N, 5}, {R, 1}, {N, 2}, {R, 3}, {N, 30}}
@(private = "file")
S_RUN := [?]Seg{{N, 5}, {R, 1}, {N, 2}, {R, 40}, {N, 20}}
@(private = "file")
S_RUN_CANCEL := [?]Seg{{N, 5}, {R, 1}, {N, 2}, {R, 30}, {L, 20}, {N, 20}}
@(private = "file")
S_BACKDASH := [?]Seg{{N, 5}, {L, 1}, {N, 2}, {L, 3}, {N, 40}}
@(private = "file")
S_SIDESTEP_U := [?]Seg{{N, 5}, {U, 1}, {N, 2}, {U, 3}, {N, 30}}
@(private = "file")
S_SIDESTEP_D := [?]Seg{{N, 5}, {D, 1}, {N, 2}, {D, 3}, {N, 30}}
@(private = "file")
S_SIDEWALK_U := [?]Seg{{N, 5}, {U, 1}, {N, 2}, {U, 40}, {N, 20}}
@(private = "file")
S_SIDEWALK_D := [?]Seg{{N, 5}, {D, 1}, {N, 2}, {D, 40}, {N, 20}}
@(private = "file")
S_CROUCH := [?]Seg{{N, 5}, {D, 30}, {N, 20}}
@(private = "file")
S_CROUCH_SHORT := [?]Seg{{N, 5}, {D, 8}, {N, 20}}
@(private = "file")
S_CROUCH_WALK := [?]Seg{{N, 5}, {DR, 30}, {N, 20}}
@(private = "file")
S_CROUCH_BLOCK := [?]Seg{{N, 5}, {DL, 25}, {N, 20}}
@(private = "file")
S_CROUCH_DASH := [?]Seg{{N, 5}, {R, 1}, {N, 1}, {D, 1}, {DR, 3}, {N, 30}}
@(private = "file")
S_JUMP := [?]Seg{{N, 5}, {U, 1}, {N, 50}}
@(private = "file")
S_JUMP_F := [?]Seg{{N, 5}, {UR, 1}, {R, 1}, {N, 50}}
@(private = "file")
S_JUMP_B := [?]Seg{{N, 5}, {UL, 1}, {L, 1}, {N, 50}}
@(private = "file")
S_JUMP_HOLD := [?]Seg{{N, 5}, {U, 70}, {N, 20}}
@(private = "file")
S_GUARD := [?]Seg{{N, 5}, {B1, 1}, {L, 40}, {N, 20}}
@(private = "file")
S_BT := [?]Seg{{N, 30}, {L, 20}, {N, 20}, {R, 20}, {N, 10}}
@(private = "file")
S_WALL := [?]Seg{{N, 5}, {L, 90}, {N, 10}}
@(private = "file")
S_WALK_CANCEL := [?]Seg{{N, 5}, {R, 30}, {L, 30}, {R, 20}, {N, 10}}
@(private = "file")
S_BLOCK := [?]Seg{{N, 20}, {L, 60}, {N, 20}}
@(private = "file")
S_P2_ATK := [?]Seg{{N, 10}, {B2, 1}, {N, 70}}
@(private = "file")
S_PUSH := [?]Seg{{N, 5}, {R, 60}, {N, 10}}

@(private = "file")
SCENARIOS := [?]Scn {
	{"walk_f", S_WALK_F[:], FAR},
	{"walk_b", S_WALK_B[:], FAR},
	{"dash", S_DASH[:], FAR},
	{"run", S_RUN[:], FAR},
	{"run_cancel", S_RUN_CANCEL[:], FAR},
	{"backdash", S_BACKDASH[:], FAR},
	{"sidestep_up", S_SIDESTEP_U[:], {}},
	{"sidestep_down", S_SIDESTEP_D[:], {}},
	{"sidewalk_up", S_SIDEWALK_U[:], {}},
	{"sidewalk_down", S_SIDEWALK_D[:], {}},
	{"crouch", S_CROUCH[:], {}},
	{"crouch_short", S_CROUCH_SHORT[:], {}},
	{"crouch_walk", S_CROUCH_WALK[:], FAR},
	{"crouch_block", S_CROUCH_BLOCK[:], {}},
	{"crouch_dash", S_CROUCH_DASH[:], FAR},
	{"jump", S_JUMP[:], {}},
	{"jump_f", S_JUMP_F[:], FAR},
	{"jump_b", S_JUMP_B[:], FAR},
	{"jump_hold", S_JUMP_HOLD[:], {}},
	{"guard", S_GUARD[:], {}},
	{"walk_cancel", S_WALK_CANCEL[:], FAR},
	{"back_turned", S_BT[:], {p1 = {-2, 0}, p2 = {2, 0}, late_p2 = {-5, 0.2}}},
	{"wall_slide", S_WALL[:], {p1 = {7.55, 0}, p2 = {5, 1.5}}},
	{"block_stun", S_BLOCK[:], {p1 = {-0.6, 0}, p2 = {0.6, 0}, p2_script = S_P2_ATK[:]}},
	{"push_into_opponent", S_PUSH[:], {p1 = {5.0, 0}, p2 = {7.5, 0}}}, // the opponent stands at the wall: the walker is pinned against it
}

@(private = "file")
scenario :: proc(name: string) -> Scn {
	for s in SCENARIOS {
		if s.name == name {return s}
	}
	return {}
}

@(private = "file")
bone_error :: proc(p: ^Pose) -> f32 {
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
finite_pose :: proc(p: ^Pose) -> bool {
	for j in pose_joints(p) {
		for c in j {
			if math.is_nan(c) || math.is_inf(c) {return false}
		}
	}
	return !math.is_nan(p.phase) && !math.is_inf(p.phase)
}

// ---------------------------------------------------------------- planted feet

// A foot flagged planted must not move in WORLD space. Measured per tick over every tick of every scripted sequence, steady
// state and entry alike, on the pose the renderer draws. Before ADR 0020 (nominal speed x state_frame, 5 f ramp): Walk_F 0.108,
// Dash_F 0.222, Backdash 0.091 and the attack slide-step 0.180 m/tick; Bt_Turn 0.064.
@(test)
test_move_planted_foot_slide_under_limit_in_every_scripted_state :: proc(t: ^testing.T) {
	for sc in SCENARIOS {
		recs := run_script(sc.script, sc.su, true)
		defer delete(recs)
		limit: f32 = 0.012
		if sc.name == "wall_slide" || sc.name == "push_into_opponent" {limit = 0.022} // see the next two tests
		for st in sim.Fighter_State {
			if st == .Hit_Stun {continue} // 0.047 on entry (the body is thrown back), blend-exempt on purpose
			w, n := planted_slide(recs[:], st, 1)
			// Rising eases the feet from the crouch stance to the standing one while flagged planted: 0.017 m/tick (1 m/s)
			testing.expectf(t, w < (st == .Rising ? f32(0.02) : limit), "%s: %v planted foot slid %v m in one tick (%d samples)", sc.name, st, w, n)
		}
	}
}

@(test)
test_move_steady_gait_feet_are_exactly_fixed_in_the_world :: proc(t: ^testing.T) {
	for name in ([?]string{"walk_f", "walk_b", "dash", "run", "sidewalk_up", "sidewalk_down", "crouch_walk"}) {
		sc := scenario(name)
		recs := run_script(sc.script, sc.su, true)
		defer delete(recs)
		for st in ([?]sim.Fighter_State{.Walk_F, .Walk_B, .Dash_F, .Run, .Sidewalk, .Crouch_Walk}) {
			w, n := planted_slide(recs[:], st, 8)
			if n > 0 {
				testing.expectf(t, w < 0.004, "%s: %v steady planted foot slid %v m/tick (%d samples)", name, st, w, n)
			}
		}
	}
}

@(test)
test_move_backdash_and_back_turn_feet_are_never_flagged_planted_while_moving :: proc(t: ^testing.T) {
	recs := run_script(S_BACKDASH[:], FAR, true)
	defer delete(recs)
	first, last := state_span(recs[:], .Backdash)
	testing.expect(t, first >= 0)
	for r in recs[first:last + 1] {
		testing.expectf(t, !r.pose.planted[.L] && !r.pose.planted[.R], "backdash sf %d: a foot is flagged planted while the body glides back", r.sf)
	}
	bt := scenario("back_turned")
	recs2 := run_script(bt.script, bt.su, true)
	defer delete(recs2)
	f2, l2 := state_span(recs2[:], .Bt_Turn)
	testing.expect(t, f2 >= 0)
	slid, _ := planted_slide(recs2[f2:l2 + 1], .Bt_Turn, 0)
	testing.expectf(t, slid < 0.012, "Bt_Turn planted foot slid %v m/tick", slid)
}

// Wall slide: only the part of the motion along the gait axis turns the legs, the rest is a real sideways slide the walk
// cannot show. Measured limit (was 0.034 with nominal speed).
@(test)
test_move_wall_slide_feet_slide_less_than_before :: proc(t: ^testing.T) {
	sc := scenario("wall_slide")
	recs := run_script(sc.script, sc.su, true)
	defer delete(recs)
	w, n := planted_slide(recs[:], .Walk_B, 8)
	testing.expect(t, n > 40)
	testing.expectf(t, w < 0.022, "wall slide: planted foot slid %v m/tick", w)
	raw := run_script(sc.script, sc.su, false)
	defer delete(raw)
	w0, _ := planted_slide(raw[:], .Walk_B, 8)
	testing.expectf(t, w < w0, "blended wall slide (%v) must beat the nominal-speed pose (%v)", w, w0)
}

// Pushing into the opponent: the body stops, so the legs must stop (nominal speed kept them stepping on the spot).
@(test)
test_move_legs_stop_when_the_body_is_pinned_by_the_pushbox :: proc(t: ^testing.T) {
	sc := scenario("push_into_opponent")
	recs := run_script(sc.script, sc.su, true)
	defer delete(recs)
	pinned := 0
	for i in 1 ..< len(recs) {
		a, b := &recs[i - 1], &recs[i]
		if a.st != .Walk_F || b.st != .Walk_F || b.sf < 8 {continue}
		moved := linalg.length(b.o - a.o)
		if moved < 0.002 {
			pinned += 1
			testing.expectf(t, abs(b.pose.phase - a.pose.phase) < 0.002 || abs(abs(b.pose.phase - a.pose.phase) - 1) < 0.002, "tick %d: body pinned but the stride phase advanced %v", i, b.pose.phase - a.pose.phase)
		}
	}
	testing.expectf(t, pinned >= 10, "script never pinned the walker (%d ticks)", pinned)
}

// ---------------------------------------------------------------- stride vs speed

// Phase x stride = distance travelled along the gait axis; backwards motion advances the phase too but moves the planted foot
// FORWARD relative to the body (Walk_B), forward motion moves it back (Walk_F).
@(test)
test_move_stride_matches_speed_and_foot_direction_follows_the_motion :: proc(t: ^testing.T) {
	Case :: struct {
		scn:    string,
		st:     sim.Fighter_State,
		stride: f32,
		sign:   f32, // expected sign of the planted foot's local forward velocity
	}
	cases := [?]Case {
		{"walk_f", .Walk_F, anim.test_walk_f_stride(), -1},
		{"walk_b", .Walk_B, anim.test_walk_b_stride(), 1},
		{"dash", .Dash_F, anim.test_dash_stride(), -1},
	}
	min_samples := [?]int{10, 10, 3}
	for c, ci in cases {
		sc := scenario(c.scn)
		recs := run_script(sc.script, sc.su, true)
		defer delete(recs)
		checked := 0
		for i in 1 ..< len(recs) {
			a, b := &recs[i - 1], &recs[i]
			if a.st != c.st || b.st != c.st || b.sf < 8 {continue}
			dph := b.pose.phase - a.pose.phase
			dph -= math.round(dph) // phase wraps
			dist := abs((b.o.x - a.o.x) * b.fwd.x + (b.o.y - a.o.y) * b.fwd.y)
			testing.expectf(t, abs(abs(dph) * c.stride - dist) < 0.004, "%v sf %d: phase moved %v m, body moved %v m", c.st, b.sf, abs(dph) * c.stride, dist)
			for s in Side {
				if a.pose.planted[s] && b.pose.planted[s] {
					d := local_joint(b, b.pose.foot[s]).x - local_joint(a, a.pose.foot[s]).x
					testing.expectf(t, d * c.sign > 0, "%v sf %d: planted %v foot moved %v in the body frame", c.st, b.sf, s, d)
					checked += 1
				}
			}
		}
		testing.expectf(t, checked >= min_samples[ci], "%v: only %d planted samples", c.st, checked)
	}
}

// ---------------------------------------------------------------- continuity

// "No teleport" bound for every tick of every scripted sequence (joints in the fighter's own frame). Before ADR 0020 the worst
// ticks were: crouch entry head 0.819 m / pelvis 0.484 / lean 0.62 rad, walk stop foot 0.345, run stop hand 0.430 and lean 0.28,
// dash stop pelvis 0.162, jump takeoff hand 0.580 / pelvis 0.268, landing pelvis 0.187, run -> guard hand 0.480.
// Excluded on purpose: the strike motion inside an Attack, and the entry into Hit_Stun (the impact is the animation).
CONT_JOINT :: 0.30
CONT_PELVIS :: 0.15
CONT_LEAN :: 0.30

@(test)
test_move_pose_is_continuous_across_every_state_change :: proc(t: ^testing.T) {
	for sc in SCENARIOS {
		recs := run_script(sc.script, sc.su, true)
		defer delete(recs)
		names := JOINT_NAMES
		for i in 1 ..< len(recs) {
			a, b := &recs[i - 1], &recs[i]
			if b.st == .Attack && a.st == .Attack && b.sf >= 1 {continue}
			if b.st == .Hit_Stun && a.st != .Hit_Stun {continue}
			d := max_step(recs[:], i, i + 1)
			ctx := fmt.tprintf("%s tick %d %v@%d -> %v@%d", sc.name, i, a.st, a.sf, b.st, b.sf)
			testing.expectf(t, d.joint_d <= CONT_JOINT, "%s: joint %s moved %v m", ctx, names[d.joint], d.joint_d)
			testing.expectf(t, d.pelvis_d <= CONT_PELVIS, "%s: pelvis moved %v m", ctx, d.pelvis_d)
			testing.expectf(t, d.lean_d <= CONT_LEAN, "%s: torso lean changed %v rad", ctx, d.lean_d)
		}
	}
}

// Without the Blender the same sequences DO jump (this is the reason it exists): the crouch is a one frame state change.
@(test)
test_move_unblended_pose_pops_at_crouch_entry_and_the_blender_removes_it :: proc(t: ^testing.T) {
	raw := run_script(S_CROUCH[:], {}, false)
	defer delete(raw)
	soft := run_script(S_CROUCH[:], {}, true)
	defer delete(soft)
	i, _ := state_span(raw[:], .Crouch)
	a := max_step(raw[:], i, i + 1)
	b := max_step(soft[:], i, i + 8)
	testing.expectf(t, a.joint_d > 0.5 && a.pelvis_d > 0.3, "unblended crouch entry moved only %v m / pelvis %v m", a.joint_d, a.pelvis_d)
	testing.expectf(t, b.joint_d < 0.25 && b.pelvis_d < 0.14, "blended crouch entry moved %v m / pelvis %v m per tick", b.joint_d, b.pelvis_d)
	// and it settles on the pure pose
	i1 := i + 6
	pw := local_joints(&raw[i1])
	pb := local_joints(&soft[i1])
	for k in 0 ..< 16 {
		testing.expectf(t, linalg.length(pw[k] - pb[k]) < 1e-3, "joint %d still blended after 6 ticks (%v m)", k, linalg.length(pw[k] - pb[k]))
	}
}

// ---------------------------------------------------------------- attacks and crouch punches

@(private = "file")
Press :: struct {
	name: string,
	inp:  sim.Input,
	row:  i32,
}

@(private = "file")
PRESSES := [?]Press {
	{"1", B1, 1},
	{"2", B2, 2},
	{"3", sim.Input{.B3}, 3},
	{"4", sim.Input{.B4}, 4},
	{"f+2", sim.Input{.Right, .B2}, 11},
	{"b+1", sim.Input{.Left, .B1}, 13},
	{"b+2", sim.Input{.Left, .B2}, 12},
	{"d/f+1", sim.Input{.Down, .Right, .B1}, 9},
	{"d/f+2", sim.Input{.Down, .Right, .B2}, 10},
	{"d+1", sim.Input{.Down, .B1}, 14},
	{"d/b+2", sim.Input{.Down, .Left, .B2}, 15},
	// Phase 2 leg moves (ADR 0023); appended so the indices above stay valid
	{"f+3", sim.Input{.Right, .B3}, 21},
	{"f+4", sim.Input{.Right, .B4}, 22},
	{"d+3", sim.Input{.Down, .B3}, 23},
	{"d+4", sim.Input{.Down, .B4}, 24},
	{"d/b+4", sim.Input{.Down, .Left, .B4}, 25},
	{"b+3", sim.Input{.Left, .B3}, 26},
	{"b+4", sim.Input{.Left, .B4}, 27},
	{"d/f+3", sim.Input{.Down, .Right, .B3}, 28},
	{"d/f+4", sim.Input{.Down, .Right, .B4}, 29},
	{"d/b+3 (Absolute)", sim.Input{.Down, .Left, .B3}, 20},
}

@(private = "file")
BTN_MASK :: sim.Input{.B1, .B2, .B3, .B4}

@(private = "file")
limb_of :: proc(button: sim.Button) -> Limb {
	limbs := [4]Limb{.Hand_L, .Hand_R, .Foot_L, .Foot_R}
	return limbs[clamp(int(button) - int(sim.Button.B1), 0, 3)]
}

// The striking limb is exactly at the sim hit volume on EVERY active frame, through the Blender, from standing, walking and
// crouching starts, every move row including the string links (whiffed: the follow-up still comes out).
@(private = "file")
check_strike :: proc(t: ^testing.T, recs: []Rec, tag: string) -> (active_ticks: int) {
	for r, i in recs {
		if r.st != .Attack || !r.vol_ok {continue}
		limb := limb_of(sim.attack_row(r.atk).button)
		p := r.pose
		tip := limb_tip(&p, limb)
		dh := math.sqrt((tip.x - r.vol.x) * (tip.x - r.vol.x) + (tip.z - r.vol.y) * (tip.z - r.vol.y))
		testing.expectf(t, dh < 0.05, "%s tick %d row %d: tip %v m from the hit-volume centre", tag, i, r.atk, dh)
		testing.expectf(t, tip.y >= r.vol_y[0] - 0.005 && tip.y <= r.vol_y[1] + 0.005, "%s tick %d row %d: tip height %v outside the band %v", tag, i, r.atk, tip.y, r.vol_y)
		for l in Limb {
			testing.expectf(t, p.striking[l] == (l == limb), "%s tick %d row %d: striking[%v] wrong", tag, i, r.atk, l)
		}
		active_ticks += 1
	}
	return
}

@(test)
test_move_strike_tip_hits_the_volume_through_the_blender_from_every_start :: proc(t: ^testing.T) {
	for from in ([?]string{"stand", "walk", "crouch"}) {
		for pr in PRESSES {
			head: []Seg
			switch from {
			case "stand":
				head = []Seg{{N, 14}}
			case "walk":
				head = []Seg{{R, 14}}
			case "crouch":
				head = []Seg{{D, 14}}
			}
			rest := pr.inp - BTN_MASK
			script := []Seg{head[0], {pr.inp, 1}, {rest, 2}, {N, 70}}
			recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
			defer delete(recs)
			if from == "crouch" && .Left in pr.inp && .Down not_in pr.inp {continue} // b+1 / b+2 from a crouch is a guard, not a move (sim rule)
			n := check_strike(t, recs[:], fmt.tprintf("%s %s", from, pr.name))
			testing.expectf(t, n >= 2, "%s %s: row %d never had a live volume (%d ticks)", from, pr.name, pr.row, n)
		}
	}
}

@(private = "file")
Link :: struct {
	first: sim.Input,
	then:  sim.Input,
	link:  i32,
}

@(test)
test_move_strike_tip_hits_the_volume_on_string_links :: proc(t: ^testing.T) {
	links := [?]Link {
		{B1, B2, 16}, // 1,2
		{B2, B1, 17}, // 2,1
		{sim.Input{.Left, .B2}, B1, 19}, // b+2,1
		{sim.Input{.Down, .Left, .B2}, B2, 18}, // d/b+2,2
		{sim.Input{.Down, .B3}, sim.Input{.B3}, 30}, // d+3,3
		{sim.Input{.Down, .Right, .B3}, sim.Input{.B3}, 31}, // d/f+3,3
		{sim.Input{.Right, .B3}, sim.Input{.B3}, 32}, // f+3~3
	}
	for l in links {
		row := sim.attack_row(l.link)
		// the starter row is the one whose link_to is this row
		from_row: sim.Move_Def
		for k in 1 ..= sim.ATTACK_ROWS {
			if sim.attack_row(i32(k)).link_to == l.link {from_row = sim.attack_row(i32(k))}
		}
		testing.expect(t, from_row.id != 0)
		script := []Seg{{N, 14}, {l.first, 1}, {l.first - BTN_MASK, 2}, {N, int(from_row.cancel_from_frame) - 2}, {l.then, 1}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		seen_link := false
		for r in recs {
			if r.st == .Attack && r.atk == l.link {seen_link = true}
		}
		testing.expectf(t, seen_link, "string to row %d (%s) did not link", l.link, row.name)
		n := check_strike(t, recs[:], fmt.tprintf("string %d", l.link))
		testing.expectf(t, n >= 4, "string %d: %d live ticks, want both hits", l.link, n)
	}
}

// Attack start and end are smooth from every start pose (Attack -> Attack links are the one fast cut: 2 f ease into the follow-up).
@(test)
test_move_attack_entry_and_exit_are_continuous_from_stand_and_crouch :: proc(t: ^testing.T) {
	names := JOINT_NAMES
	for from_crouch in ([?]bool{false, true}) {
		for pr in PRESSES {
			if from_crouch && .Left in pr.inp && .Down not_in pr.inp {continue}
			script := []Seg{{from_crouch ? D : N, 14}, {pr.inp, 1}, {pr.inp - BTN_MASK, 2}, {N, 70}}
			recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
			defer delete(recs)
			a0, a1 := state_span(recs[:], .Attack)
			testing.expectf(t, a0 > 0, "%s: no attack", pr.name)
			if a0 <= 0 {continue}
			for tick in ([?]int{a0, a1 + 1}) {
				d := max_step(recs[:], tick, tick + 1)
				ctx := fmt.tprintf("%s%s tick %d (%v@%d -> %v@%d)", from_crouch ? "crouch " : "", pr.name, tick, recs[tick - 1].st, recs[tick - 1].sf, recs[tick].st, recs[tick].sf)
				testing.expectf(t, d.joint_d < 0.15, "%s: joint %s moved %v m", ctx, names[d.joint], d.joint_d)
				testing.expectf(t, d.pelvis_d < 0.12, "%s: pelvis moved %v m", ctx, d.pelvis_d)
				testing.expectf(t, d.lean_d < 0.15, "%s: lean changed %v rad", ctx, d.lean_d)
			}
		}
	}
}

// Crouch punches (d+1, d/b+2 = ducked; d/f+1, d/f+2 = half ducked): the body stays low through the whole move once the
// ease-in is over, and the strike lands in the LOWER half of the Mid band. The sim keeps its standing hurt cylinder during
// Attack (not changed here), so this is a pose property only.
@(test)
test_move_crouch_punches_keep_a_low_posture_and_strike_inside_the_mid_band :: proc(t: ^testing.T) {
	Row :: struct {
		press:     Press,
		head_max:  f32, // head centre height limit after the ease-in (m)
		pelvis_max: f32,
	}
	rows := [?]Row{{PRESSES[9], 1.15, 0.50}, {PRESSES[10], 1.15, 0.50}, {PRESSES[7], 1.50, 0.70}, {PRESSES[8], 1.50, 0.70}}
	for rw in rows {
		pr := rw.press
		script := []Seg{{D, 14}, {pr.inp, 1}, {pr.inp - BTN_MASK, 2}, {N, 70}}
		recs := run_script(script, {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		a0, a1 := state_span(recs[:], .Attack)
		testing.expectf(t, a0 > 0 && recs[a0].atk == pr.row, "%s: expected row %d, got %v", pr.name, pr.row, recs[max(a0, 0)].atk)
		limb := limb_of(sim.attack_row(pr.row).button)
		for r in recs[a0:a1 + 1] {
			ground := r.y
			head := r.pose.head.y - ground
			pelvis := r.pose.pelvis.y - ground
			if r.sf >= 5 {
				testing.expectf(t, head <= rw.head_max, "%s sf %d: head %v m above the limit %v", pr.name, r.sf, head, rw.head_max)
				testing.expectf(t, pelvis <= rw.pelvis_max, "%s sf %d: pelvis %v m above the limit %v", pr.name, r.sf, pelvis, rw.pelvis_max)
			}
			if r.vol_ok {
				p := r.pose
				tip := limb_tip(&p, limb)
				mid := (r.vol_y[0] + r.vol_y[1]) * 0.5
				testing.expectf(t, tip.y < mid - 0.05, "%s sf %d: strike height %v is not in the lower half of the band %v", pr.name, r.sf, tip.y, r.vol_y)
			}
		}
	}
}

// ---------------------------------------------------------------- crouch posture vs the sim hurt volume

@(test)
test_move_crouch_poses_stay_within_the_sim_hurt_height :: proc(t: ^testing.T) {
	for name in ([?]string{"crouch", "crouch_walk", "crouch_block", "crouch_dash"}) {
		sc := scenario(name)
		recs := run_script(sc.script, sc.su, true)
		defer delete(recs)
		worst: f32
		n := 0
		for r in recs {
			if !(r.st == .Crouch || r.st == .Crouch_Block || r.st == .Crouch_Walk || r.st == .Crouch_Dash) || r.sf < 6 {continue}
			top := r.pose.head.y - r.y + HEAD_RADIUS
			worst = max(worst, top - r.hurt_top)
			testing.expectf(t, r.pose.pelvis.y - r.y < 0.55, "%s %v sf %d: pelvis %v is not crouched", name, r.st, r.sf, r.pose.pelvis.y - r.y)
			n += 1
		}
		testing.expect(t, n > 4)
		// the head is a sphere on top of the cylinder: measured 0.11 m over the 1.0 m hurt volume; it was 0.18 before ADR 0020
		testing.expectf(t, worst < 0.14, "%s: head top is %v m above the hurt cylinder", name, worst)
	}
}

// ---------------------------------------------------------------- mirror, blender behaviour, NaN

// P1 and P2 doing mirrored things draw the same figure in their own frames (forward / left / up).
@(test)
test_move_p1_and_p2_blended_poses_are_mirror_images :: proc(t: ^testing.T) {
	g: sim.Game_State
	sim.init(&g)
	g.fighters[0].pos = {fixed_(-6.5), 0}
	g.fighters[1].pos = {fixed_(6.5), 0}
	sim.test_update_facing(&g)
	b: [2]anim.Blender
	// P2's forward is Left: swap L/R on every direction; up/down stay (the sidestep axis is excluded from this test)
	script := []Seg{{N, 5}, {R, 1}, {N, 2}, {R, 30}, {L, 10}, {N, 5}, {D, 12}, {DR, 10}, {N, 10}, {U, 1}, {N, 30}, {B1, 1}, {N, 30}, {sim.Input{.Down, .Right, .B2}, 1}, {N, 40}}
	frames := 0
	worst: f32
	for seg in script {
		for _ in 0 ..< seg.n {
			in2 := seg.inp
			in2 -= {.Left, .Right}
			if .Right in seg.inp {in2 += {.Left}}
			if .Left in seg.inp {in2 += {.Right}}
			sim.step(&g, {seg.inp, in2})
			ra, rb: Rec
			for k in 0 ..< 2 {
				f := &g.fighters[k]
				r := Rec {
					o   = {anim.test_fx(f.pos.x), anim.test_fx(f.pos.z)},
					y   = anim.test_fx(f.y),
					fwd = {anim.test_fx(f.face.x), anim.test_fx(f.face.z)},
				}
				r.pose = anim.blend_pose(&b[k], f, k, g.frame)
				if k == 0 {ra = r} else {rb = r}
			}
			ja, jb := local_joints(&ra), local_joints(&rb)
			for j in 0 ..< 16 {
				worst = max(worst, linalg.length(ja[j] - jb[j]))
			}
			frames += 1
		}
	}
	testing.expect(t, frames > 150)
	testing.expectf(t, worst < 2e-3, "P1 / P2 mirrored sequences differ by %v m", worst)
}

@(test)
test_move_blender_caches_the_frame_and_restarts_on_a_gap_or_a_rewind :: proc(t: ^testing.T) {
	f := Fighter_(.Neutral, 0)
	b: anim.Blender
	p0 := anim.blend_pose(&b, &f, 0, 100)
	p0b := anim.blend_pose(&b, &f, 0, 100)
	testing.expect(t, p0 == p0b, "second call for the same frame must return the cached pose")
	// crouch begins: blended
	f.state, f.state_frame = .Crouch, 0
	p1 := anim.blend_pose(&b, &f, 0, 101)
	pure := pose_for(&f, 0)
	testing.expect(t, p1 != pure, "first crouch frame must be eased")
	testing.expectf(t, linalg.length(p1.head - p0.head) < linalg.length(pure.head - p0.head) * 0.5, "first crouch frame moved the head too far")
	// frame jumps back (round reset) or by more than BLEND_MAX_GAP: restart, no ease from a stale pose
	f.state, f.state_frame = .Crouch, 3
	pr := anim.blend_pose(&b, &f, 0, 5)
	testing.expect(t, pr == pose_for(&f, 0), "rewound frame counter must restart the Blender")
	f.state, f.state_frame = .Neutral, 0
	pg := anim.blend_pose(&b, &f, 0, 5 + anim.BLEND_MAX_GAP + 1)
	testing.expect(t, pg == pose_for(&f, 0), "a long gap must restart the Blender")
}

@(private = "file")
Fighter_ :: proc(st: sim.Fighter_State, sf: i32) -> sim.Fighter {
	f: sim.Fighter
	f.face = {sim.FIXED_ONE, 0}
	f.state = st
	f.state_frame = sf
	f.stun_len = 20
	f.prejump_len = sim.PREJUMP_FRAMES
	f.side_dir = 1
	return f
}

// The movement states (no attack, stun, knockdown, wake or roll: those are authored impacts and are blend-exempt).
@(private = "file")
plain_state :: proc(st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Neutral, .Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Run, .Backdash, .Crouch, .Crouch_Block, .Crouch_Walk, .Crouch_Dash, .Rising, .Guard, .Pre_Jump, .Jump, .Landing, .Bt_Neutral, .Bt_Walk_Away, .Bt_Turn, .Bt_Crouch:
		return true
	}
	return false
}

// A random (but legal) input stream through the real sim for both fighters, many seeds: every blended pose is finite, bones keep
// their length, and no joint teleports further than the bound below (the sim itself can change state every frame).
@(test)
test_move_random_play_sweep_finite_bones_constant_no_teleports :: proc(t: ^testing.T) {
	seed := u64(0x9E3779B97F4A7C15)
	for run in 0 ..< 12 {
		g: sim.Game_State
		sim.init(&g)
		b: [2]anim.Blender
		prev: [2]Rec
		pad: [2]sim.Input
		have := false
		for tick in 0 ..< 2500 {
			seed ~= seed << 13
			seed ~= seed >> 7
			seed ~= seed << 17
			// the pad changes every 1..12 ticks
			hold := 1 + int((seed >> 40) % 12)
			if tick % hold == 0 {
				pad = {transmute(sim.Input)(u16((seed >> 8) & 0xFF)), transmute(sim.Input)(u16((seed >> 24) & 0xFF))}
			}
			sim.step(&g, pad)
			for k in 0 ..< 2 {
				f := &g.fighters[k]
				p := anim.blend_pose(&b[k], f, k, g.frame)
				testing.expectf(t, finite_pose(&p), "run %d tick %d P%d: non finite pose in %v", run, tick, k + 1, f.state)
				e := bone_error(&p)
				testing.expectf(t, e < 2e-3, "run %d tick %d P%d %v: bone length error %v", run, tick, k + 1, f.state, e)
				r := Rec{st = f.state, sf = f.state_frame, o = {anim.test_fx(f.pos.x), anim.test_fx(f.pos.z)}, y = anim.test_fx(f.y), fwd = {anim.test_fx(f.face.x), anim.test_fx(f.face.z)}, pose = p}
				if have && plain_state(prev[k].st) && plain_state(r.st) {
					d := max_step([]Rec{prev[k], r}, 1, 2)
					ctx := fmt.tprintf("run %d tick %d P%d %v@%d -> %v@%d", run, tick, k + 1, prev[k].st, prev[k].sf, r.st, r.sf)
					testing.expectf(t, d.pelvis_d < 0.2, "%s: pelvis moved %v m in one tick", ctx, d.pelvis_d)
					testing.expectf(t, d.joint_d < 0.45, "%s: a joint moved %v m in one tick", ctx, d.joint_d)
				}
				prev[k] = r
			}
			have = true
		}
	}
}

// ---------------------------------------------------------------- Phase 3 strings (ADR 0024)

@(private = "file")
row_pad :: proc(id: i32) -> sim.Input {
	row := sim.attack_row(id)
	p := sim.Input{row.button}
	#partial switch row.dir {
	case .F: p += {.Right}
	case .B: p += {.Left}
	case .D: p += {.Down}
	case .DF: p += {.Down, .Right}
	case .DB: p += {.Down, .Left}
	}
	return p
}

// The script of the whole string that ends in row `id` (first move at tick 14, every follow-up on the first tick of its window).
// Returns the tick each row of the chain starts at.
string_script :: proc(id: i32) -> (script: [dynamic]Seg, starts: [8]int, chain: [8]i32, n: int) {
	tmp: [8]i32
	cur := id
	for cur != 0 && n < len(tmp) {
		tmp[n] = cur
		n += 1
		cur = sim.link_parent(cur)
	}
	for i in 0 ..< n {chain[i] = tmp[n - 1 - i]}
	append(&script, Seg{N, 14})
	starts[0] = 14
	first := row_pad(chain[0])
	append(&script, Seg{first, 1}, Seg{first - BTN_MASK, 2})
	t := 17
	for k in 1 ..< n {
		par := sim.attack_row(chain[k - 1])
		var_from := 0
		pad := sim.Input{sim.attack_row(chain[k]).button}
		for b in 0 ..< sim.MAX_BRANCHES {
			br := sim.row_branch(par, b)
			if br.to == chain[k] {
				var_from = int(br.from)
				if br.dir == .D {pad += {.Down}}
			}
		}
		starts[k] = starts[k - 1] + var_from - 1
		if starts[k] > t {append(&script, Seg{N, starts[k] - t})}
		append(&script, Seg{pad, 1})
		t = starts[k] + 1
	}
	append(&script, Seg{N, 90})
	return
}

// Every string of Phase 3 runs on the real sim: each link comes out, every live volume is reached by the striking limb, and the
// pose never jumps between two ticks (Attack -> Attack links are eased by the Blender and, for a crouch change, by the duck fade).
@(test)
test_move_phase3_strings_link_strike_the_volume_and_do_not_pop :: proc(t: ^testing.T) {
	names := JOINT_NAMES
	for id in 33 ..= 47 {
		script, starts, chain, n := string_script(i32(id))
		defer delete(script)
		recs := run_script(script[:], {p1 = {-3, 0}, p2 = {3, 0}}, true)
		defer delete(recs)
		for k in 0 ..< n {
			seen := false
			for r in recs {
				if r.st == .Attack && r.atk == chain[k] {seen = true}
			}
			testing.expectf(t, seen, "string %d: row %d never started", id, chain[k])
		}
		live := check_strike(t, recs[:], fmt.tprintf("string %d", id))
		testing.expectf(t, live >= 2 * n, "string %d: %d live ticks for %d hits", id, live, n)
		// no pop at any link: on the link tick nothing teleports (the entry limits of the single moves), and over the link's startup
		// the pelvis moves at most 0.14 m (a stand -> kneel for a low link) and the torso leans at most 0.25 rad per tick (a crouch change takes the whole startup)
		for k in 1 ..< n {
			ctx := fmt.tprintf("string %d link %d (row %d) tick %d", id, k, chain[k], starts[k])
			e := max_step(recs[:], starts[k], starts[k] + 1)
			testing.expectf(t, e.joint_d < 0.20, "%s: joint %s moved %v m on the link tick", ctx, names[e.joint], e.joint_d)
			d := max_step(recs[:], starts[k], starts[k] + int(sim.attack_row(chain[k]).startup))
			testing.expectf(t, d.pelvis_d < 0.14, "%s: pelvis moved %v m in one tick", ctx, d.pelvis_d)
			testing.expectf(t, d.lean_d < 0.25, "%s: lean changed %v rad in one tick", ctx, d.lean_d)
		}
	}
}

// d+3,3 (Low, Mid): the body used to pop at the end of the rise from the kneeling low kick to the standing mid kick (the pelvis lunge and
// the support knee all moved in the last two ticks: 0.22 rad per tick, the striking foot 0.53 m). A string link now spreads its strike
// over twice as many frames (render side, the sim is unchanged): 0.18 rad, foot 0.30 m. ADR 0025: the squat starts with a deeper knee bend
// than the kneel did (0.67 rad open), so the same rise turns the knee 0.202 rad per tick (measured); the limit is 0.21.
@(test)
test_move_the_kneeling_leg_string_eases_up_instead_of_popping :: proc(t: ^testing.T) {
	script := []Seg{{N, 14}, {sim.Input{.Down, .B3}, 1}, {sim.Input{.Down}, 2}, {N, 14}, {sim.Input{.B3}, 1}, {N, 70}}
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
	rise := recs[l0 + 7].pose.pelvis.y - recs[l0 - 1].pose.pelvis.y // the pelvis climbs out of the kneel across the follow-up's startup
	testing.expectf(t, rise > 0.15, "the pelvis rose only %v m across the link", rise)
	// the support (right) knee: the angle between thigh and shin must not snap straight in one tick at the end of the rise
	knee_angle :: proc(p: ^Pose) -> f32 {
		a, b := linalg.normalize(p.hip[.R] - p.knee[.R]), linalg.normalize(p.foot[.R] - p.knee[.R])
		return math.acos(clamp(linalg.dot(a, b), -1, 1))
	}
	worst_pelvis, worst_knee: f32
	for i in l0 - 1 ..< l0 + 8 {
		worst_pelvis = max(worst_pelvis, abs(recs[i + 1].pose.pelvis.y - recs[i].pose.pelvis.y))
		worst_knee = max(worst_knee, abs(knee_angle(&recs[i + 1].pose) - knee_angle(&recs[i].pose)))
	}
	testing.expectf(t, worst_pelvis < 0.12, "the pelvis moved %v m in one tick across the link", worst_pelvis)
	testing.expectf(t, worst_knee < 0.21, "the support knee turned %v rad in one tick across the link (the pop)", worst_knee)
}
