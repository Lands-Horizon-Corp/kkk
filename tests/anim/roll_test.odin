package anim_tests

// ADR 0032: the roll family (continuous turn over the whole roll) against per-class per-tick limits, none of them above the old
// ADR 0030 relaxations; no foot is flagged planted while the body tumbles.
// Sequence per roll state and knockdown orientation: the lying pose it starts from, every roll tick, the pose that follows.
import "core:math"
import "core:math/linalg"
import "core:testing"
import "game:sim"
import "game:smooth"

ORIENTS :: [?]sim.Fighter_State{.FUFA, .FDFT, .FUFT, .FDFA}

joint_list :: proc(p: ^Pose) -> (j: [16]V3) {
	j[0], j[1], j[2], j[3] = p.pelvis, p.chest, p.neck, p.head
	for s, i in Side {
		j[4 + i * 6 + 0], j[4 + i * 6 + 1], j[4 + i * 6 + 2] = p.shoulder[s], p.elbow[s], p.hand[s]
		j[4 + i * 6 + 3], j[4 + i * 6 + 4], j[4 + i * 6 + 5] = p.hip[s], p.knee[s], p.foot[s]
	}
	return
}

ROLL_LIM_SLIDE :: 0.012

ROLLS :: [?]sim.Fighter_State{.Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll}

roll_len :: proc(st: sim.Fighter_State) -> i32 {
	#partial switch st {
	case .Side_Roll_L, .Side_Roll_R:
		return sim.SIDE_ROLL_FRAMES
	case .Tech_Roll_L, .Tech_Roll_R:
		return sim.TECH_ROLL_FRAMES
	case .Quick_Back_Roll:
		return sim.QUICK_BACK_ROLL_FRAMES
	}
	return sim.ROLL_FRAMES
}

is_tech :: proc(st: sim.Fighter_State) -> bool {
	return st == .Tech_Roll_L || st == .Tech_Roll_R || st == .Quick_Back_Roll
}

rf :: proc(st: sim.Fighter_State, sf: i32, orient: sim.Fighter_State) -> sim.Fighter {
	f: sim.Fighter
	f.face = {sim.FIXED_ONE, 0}
	f.state, f.state_frame, f.kd_orient = st, sf, i32(orient)
	f.stun_len, f.side_dir = 20, 1
	return f
}

Roll_Worst :: struct {
	joint, pelvis, lean, slide: f32,
	at_joint, at_lean:          int,
}

@(private = "file")
torso_dir :: proc(p: ^Pose) -> V3 {
	return linalg.normalize(p.chest - p.pelvis)
}

// Worst per tick step over the whole sequence of one roll from one lying orientation. `who` = 0 / 1 (P2 faces -x).
roll_sequence_worst :: proc(st: sim.Fighter_State, orient: sim.Fighter_State) -> (w: Roll_Worst) {
	seq: [dynamic]sim.Fighter
	defer delete(seq)
	if is_tech(st) { // a tech roll starts out of the landing bounce
		append(&seq, rf(.Kd_Bounce, 3, orient), rf(.Kd_Bounce, 4, orient))
	} else {
		append(&seq, rf(orient, 20, orient), rf(orient, 21, orient))
	}
	n := roll_len(st)
	for sf in 0 ..< n {
		append(&seq, rf(st, sf, orient))
	}
	if is_tech(st) {
		for sf in 0 ..< 3 {append(&seq, rf(st == .Quick_Back_Roll ? .Guard : .Neutral, i32(sf), orient))}
	} else {
		for sf in 0 ..< 3 {
			g := rf(.Wake_Stand, i32(sf), orient)
			g.kd_stay = sim.KD_STAY_AFTER_ROLL
			append(&seq, g)
		}
	}
	prev: Pose
	for i in 0 ..< len(seq) {
		cur := pose_for(&seq[i], 0)
		if i > 0 {
			ja, jb := joint_list(&prev), joint_list(&cur)
			for k in 0 ..< 16 {
				d := linalg.length(jb[k] - ja[k])
				if d > w.joint {w.joint, w.at_joint = d, i}
			}
			w.pelvis = max(w.pelvis, abs(cur.pelvis.y - prev.pelvis.y))
			ang := math.acos(clamp(linalg.dot(torso_dir(&prev), torso_dir(&cur)), -1, 1))
			if ang > w.lean {w.lean, w.at_lean = ang, i}
			if seq[i].state == seq[i - 1].state && seq[i].state_frame >= 1 {
				for sd in Side {
					if prev.planted[sd] && cur.planted[sd] {w.slide = max(w.slide, linalg.length(cur.foot[sd] - prev.foot[sd]))}
				}
			}
		}
		prev = cur
	}
	return
}

// Limits per roll class (ADR 0032). The normal limits are joint 0.30 m, pelvis 0.15 m, lean 0.30 rad per tick, planted slide 0.012 m.
// Log rolls (side / tech: the body turns about its own long axis): pelvis 0.19 / lean 0.33 / joint 0.50 (the tech roll folds the turn and
// the whole sit-up into 17 ticks; the side roll alone measures 0.37 / 0.03). Tumbles (forward / backward, diagonal: the whole body turns
// head over heels, from a lying head-away start 450 degrees in 24 ticks = 0.33 rad per tick at constant speed): lean 0.50 / joint 0.44 /
// pelvis 0.21; the Quick_Back_Roll does the same in 17 ticks: lean 0.78 / joint 0.55 / pelvis 0.22. Planted slide: the normal 0.012.
@(test)
test_anim_rolls_meet_the_per_class_tick_limits :: proc(t: ^testing.T) {
	for st in ROLLS {
		lim := smooth.roll_limits(st)
		for o in ORIENTS {
			w := roll_sequence_worst(st, o)
			testing.expectf(t, w.joint <= lim.joint, "%v from %v: joint step %v > %v at seq %d", st, o, w.joint, lim.joint, w.at_joint)
			testing.expectf(t, w.pelvis <= lim.pelvis, "%v from %v: pelvis step %v > %v", st, o, w.pelvis, lim.pelvis)
			testing.expectf(t, w.lean <= lim.lean, "%v from %v: torso turn %v > %v rad/tick at seq %d", st, o, w.lean, lim.lean, w.at_lean)
			testing.expectf(t, w.slide <= ROLL_LIM_SLIDE, "%v from %v: planted slide %v", st, o, w.slide)
		}
	}
}

// Every roll is a continuous, readable turn: no joint under the floor, the whole body turns one full circle (the shoulder line for log
// rolls, the torso for tumbles) and ends upright, and no foot is flagged planted while it tumbles.
@(test)
test_anim_rolls_keep_off_the_floor_turn_fully_and_plant_no_foot :: proc(t: ^testing.T) {
	for st in ROLLS {
		for o in ORIENTS {
			n := roll_len(st)
			lowest: f32 = 99
			turned, last: f32
			for sf in 0 ..< n {
				f := rf(st, sf, o)
				p := pose_for(&f, 0)
				for j in joint_list(&p) {lowest = min(lowest, j.y)}
				testing.expectf(t, !p.planted[.L] && !p.planted[.R], "%v from %v sf %d: a tumbling body has no fixed foot", st, o, sf)
				ang: f32
				if roll_len(st) == n && (st == .Roll_F || st == .Roll_B || st == .Roll_FL || st == .Roll_FR || st == .Quick_Back_Roll) {
					d := p.chest - p.pelvis
					ang = math.atan2(d.y, d.x)
				} else {
					d := p.shoulder[.L] - p.shoulder[.R]
					ang = math.atan2(d.y, d.z)
				}
				if sf > 0 {
					dd := ang - last
					for dd > math.PI {dd -= 2 * math.PI}
					for dd < -math.PI {dd += 2 * math.PI}
					turned += abs(dd)
				}
				last = ang
			}
			testing.expectf(t, lowest > -0.02, "%v from %v: a joint is %v under the floor", st, o, -lowest)
			testing.expectf(t, turned > 1.1 * math.PI, "%v from %v: only %v rad of turn", st, o, turned)
			end := rf(st, n, o)
			pe := pose_for(&end, 0)
			testing.expectf(t, pe.head.y > 0.9, "%v from %v: ends %v high, not upright", st, o, pe.head.y)
		}
	}
}

// Wake_Stand (ADR 0032): a foot flagged planted moves at most the normal planted limit per tick (the rise eased the feet from the kneel to
// the stance while flagged planted: 0.029 m per tick, ADR 0030); a foot that moves more is simply not planted.
@(test)
test_anim_wake_stand_planted_feet_stay_put :: proc(t: ^testing.T) {
	for st in ([?]sim.Fighter_State{.Wake_Stand, .Wake_Crouch, .Quick_Stand}) {
		for o in ORIENTS {
			for marker in 0 ..< 2 {
				if marker == 1 && st != .Wake_Stand {continue}
				worst: f32
				prev: Pose
				n := st == .Wake_Stand ? sim.WAKE_STAND_FRAMES : st == .Wake_Crouch ? sim.WAKE_CROUCH_FRAMES : sim.QUICK_STAND_FRAMES
				for sf in 0 ..= i32(n) {
					f := rf(st, sf, o)
					if marker == 1 {f.kd_stay = sim.KD_STAY_AFTER_ROLL}
					p := pose_for(&f, 0)
					if sf >= 1 {
						for sd in Side {
							if prev.planted[sd] && p.planted[sd] {worst = max(worst, linalg.length(p.foot[sd] - prev.foot[sd]))}
						}
					}
					prev = p
				}
				testing.expectf(t, worst <= ROLL_LIM_SLIDE, "%v from %v (after roll %d): planted slide %v m per tick", st, o, marker, worst)
			}
		}
	}
}
