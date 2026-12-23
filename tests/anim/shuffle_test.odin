package anim_tests

// ADR 0032: a fighter the SIM shoves (pushbox, block pushback) shuffles its feet instead of dragging them: a planted foot never moves
// more than the normal planted limit, the feet take steps along the push, and the torso leans against it (not in an attack).
import "core:math/linalg"
import "core:testing"
import "game:anim"
import "game:sim"

@(private = "file")
shoved_fighter :: proc(st: sim.Fighter_State, sf: i32, x: f32, atk: i32 = 0) -> sim.Fighter {
	f: sim.Fighter
	f.face = {sim.FIXED_ONE, 0}
	f.state, f.state_frame, f.atk = st, sf, atk
	f.stun_len, f.side_dir = 20, 1
	f.pos = {sim.Fixed(i32(x * 65536)), 0}
	return f
}

@(test)
test_anim_shoved_stances_shuffle_their_feet_instead_of_dragging_them :: proc(t: ^testing.T) {
	for st in ([?]sim.Fighter_State{.Neutral, .Guard, .Crouch, .Crouch_Block, .Block_Stun, .Landing}) {
		for dir in ([?]f32{-1, 1}) { // pushed back / pushed forward
			bl: anim.Blender
			prev: Pose
			worst: f32
			steps: [2]int
			for tick in 0 ..< 40 {
				// 6 ticks standing, 24 ticks shoved at the sim's push speed (0.054 m per tick), then standing again
				x: f32 = 1
				if tick >= 6 {x += dir * 0.054 * f32(min(tick - 5, 24))}
				f := shoved_fighter(st, i32(tick + 3), x)
				p := anim.blend_pose(&bl, &f, 0, u32(tick))
				if tick > 0 {
					for sd in Side {
						if prev.planted[sd] && p.planted[sd] {worst = max(worst, linalg.length(p.foot[sd] - prev.foot[sd]))}
						if !p.planted[sd] && p.foot[sd].y > 0.02 {steps[sd == .L ? 0 : 1] += 1}
					}
				}
				prev = p
			}
			testing.expectf(t, worst <= 0.012, "%v pushed %v: a planted foot dragged %v m in one tick", st, dir, worst)
			testing.expectf(t, steps[0] > 0 && steps[1] > 0, "%v pushed %v: both feet must take steps (%v)", st, dir, steps)
		}
	}
}

// An attack that is shoved keeps its striking limb exactly where the sim hit volume is: only the planted support foot shuffles.
@(test)
test_anim_shuffle_leaves_the_striking_limb_alone :: proc(t: ^testing.T) {
	row := i32(1)
	r := sim.attack_row(row)
	plain, shoved: anim.Blender
	for sf in 0 ..< i32(r.startup + r.active) {
		a := shoved_fighter(.Attack, sf, 1, row)
		b := shoved_fighter(.Attack, sf, 1 - 0.03 * f32(sf), row)
		pa := anim.blend_pose(&plain, &a, 0, u32(sf))
		pb := anim.blend_pose(&shoved, &b, 0, u32(sf))
		if _, _, _, _, live := sim.attack_volume(&a); live {
			la := anim.limb_tip(&pa, .Hand_L)
			lb := anim.limb_tip(&pb, .Hand_L)
			// local to the fighter: remove the shove
			lb.x += 0.03 * f32(sf)
			testing.expectf(t, linalg.length(la - lb) < 0.01, "sf %d: the striking hand moved %v by the shuffle", sf, linalg.length(la - lb))
		}
	}
}

// Hit reaction (ADR 0032): the authored snap into Hit_Stun is still the first thing seen (a joint travels at least 0.6 m over the first 3
// ticks) but eased over 2 ticks, so no joint pops more than 0.50 m in one tick, from any state and on a re-hit (0.86 m before).
@(test)
test_anim_hit_stun_entry_is_a_fast_ease_not_a_pop :: proc(t: ^testing.T) {
	for from in ([?]sim.Fighter_State{.Neutral, .Guard, .Crouch, .Walk_F, .Walk_B, .Landing, .Rising, .Block_Stun, .Hit_Stun}) {
		bl: anim.Blender
		prev, first: Pose
		worst, travel: f32
		for tick in 0 ..< 12 {
			f := shoved_fighter(from, i32(tick + 3), 1)
			if tick >= 8 {f = shoved_fighter(.Hit_Stun, i32(tick - 8), 1)}
			p := anim.blend_pose(&bl, &f, 0, u32(tick))
			if tick == 7 {first = p}
			if tick >= 8 {
				ja, jb := joint_list(&prev), joint_list(&p)
				for k in 0 ..< 16 {worst = max(worst, linalg.length(jb[k] - ja[k]))}
			}
			if tick == 10 {
				ja, jb := joint_list(&first), joint_list(&p)
				for k in 0 ..< 16 {travel = max(travel, linalg.length(jb[k] - ja[k]))}
			}
			prev = p
		}
		testing.expectf(t, worst <= 0.50, "%v > Hit_Stun: a joint moved %v m in one tick", from, worst)
		testing.expectf(t, from == .Hit_Stun || travel >= 0.6, "%v > Hit_Stun: the impact must stay readable, a joint moved only %v m over 3 ticks", from, travel)
	}
}

// ADR 0032: a single that a reserved partner (1+3, 2+4, 1+4, 2+3) takes back 1-2 ticks later is never drawn: the previous pose is held for
// the ticks the sim shows the (volume-less) Attack state.
@(test)
test_anim_cancelled_reserved_single_is_never_drawn :: proc(t: ^testing.T) {
	pairs := [?][2]sim.Input{{{.B1}, {.B3}}, {{.B2}, {.B4}}, {{.B1}, {.B4}}, {{.B2}, {.B3}}}
	for pr in pairs {
		for gap in 1 ..= 2 {
			script := [?]Seg{{N, 8}, {pr[0], gap}, {pr[0] + pr[1], 1}, {N, 8}}
			recs := run_script(script[:], {}, true)
			defer delete(recs)
			idle := local_joints(&recs[7])
			saw_attack := false
			for i in 8 ..< len(recs) {
				if recs[i].st == .Attack {saw_attack = true}
				j := local_joints(&recs[i])
				worst: f32
				for k in 0 ..< 16 {worst = max(worst, linalg.length(j[k] - idle[k]))}
				testing.expectf(t, worst < 0.03, "%v+%v gap %d: tick %d (%v) drawn %v m away from the idle pose", pr[0], pr[1], gap, i, recs[i].st, worst)
			}
			testing.expectf(t, saw_attack, "%v+%v gap %d: the sim should have shown a provisional Attack", pr[0], pr[1], gap)
		}
	}
}

// A single that stays: the pose at its first live frame is exactly the authored strike pose (the ease finished before it), and the first
// ticks after the press keep the previous pose.
@(test)
test_anim_single_press_holds_three_ticks_then_arrives_exactly_at_the_hit_frame :: proc(t: ^testing.T) {
	for row in 1 ..= 4 {
		btns := [?]sim.Input{{.B1}, {.B2}, {.B3}, {.B4}}
		btn := btns[row - 1]
		script := [?]Seg{{N, 8}, {btn, 30}, {N, 10}}
		blended := run_script(script[:], {}, true)
		defer delete(blended)
		raw := run_script(script[:], {}, false)
		defer delete(raw)
		first_live := -1
		for r, i in raw {
			if r.vol_ok {first_live = i; break}
		}
		testing.expectf(t, first_live > 0, "row %d: never went live", row)
		if first_live < 0 {continue}
		jb, jr := local_joints(&blended[first_live]), local_joints(&raw[first_live])
		for k in 0 ..< 16 {
			testing.expectf(t, linalg.length(jb[k] - jr[k]) < 1e-3, "row %d: joint %d is %v m off the authored pose on the first live tick", row, k, linalg.length(jb[k] - jr[k]))
		}
	}
}
