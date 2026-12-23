package anim_tests

// Movement-animation audit harness (ADR 0020). Drives the REAL sim (game:sim) with scripted inputs and records the pose of
// fighter P1 every tick, so the measurements below see exactly what the renderer sees. Nothing here touches the sim code.
import "core:math"
import "core:math/linalg"
import "game:sim"
import "game:anim"

R :: sim.Input{.Right} // P1 forward
L :: sim.Input{.Left} // P1 back
U :: sim.Input{.Up}
D :: sim.Input{.Down}
DR :: sim.Input{.Down, .Right}
DL :: sim.Input{.Down, .Left}
UR :: sim.Input{.Up, .Right}
UL :: sim.Input{.Up, .Left}
B1 :: sim.Input{.B1}
B2 :: sim.Input{.B2}
N :: sim.Input{}

Seg :: struct {
	inp: sim.Input,
	n:   int,
}

Rec :: struct {
	st:    sim.Fighter_State,
	sf:    i32,
	atk:   i32,
	row_startup: i32, // startup of the live attack row (0 outside Attack)
	o:     [2]f32, // ground origin (x, z)
	y:     f32,
	fwd:   [2]f32, // facing
	pose:  Pose,
	vol_ok: bool, // the sim hit volume is live this tick
	vol:   [2]f32, // its centre (x, z)
	vol_y: [2]f32, // its vertical band
	hurt_top: f32, // sim hurt cylinder height above the fighter's ground
}

Setup :: struct {
	p1, p2: [2]f32, // start positions (x, z); {0, 0} for both keeps the default
	p2_script: []Seg,
	late_p2:   [2]f32, // if non zero: P2 is moved here after the first segment (the opponent walks behind P1 without P1 turning)
}

// Runs `script` for P1 (P2 idle unless `su.p2_script`), returns one Rec per tick (the state AFTER the step).
// `blend` routes the pose through the render-side Blender, the same call the renderer makes (blend_pose, once per sim tick).
run_script :: proc(script: []Seg, su: Setup = {}, blend := false) -> (recs: [dynamic]Rec) {
	bl: anim.Blender
	g: sim.Game_State
	sim.init(&g)
	if su.p1 != {} || su.p2 != {} {
		g.fighters[0].pos = {fixed_(su.p1.x), fixed_(su.p1.y)}
		g.fighters[1].pos = {fixed_(su.p2.x), fixed_(su.p2.y)}
		sim.test_update_facing(&g)
	}
	p2i, p2n := 0, 0
	for seg, si in script {
		if si == 1 && su.late_p2 != {} {
			g.fighters[1].pos = {fixed_(su.late_p2.x), fixed_(su.late_p2.y)}
		}
		for _ in 0 ..< seg.n {
			in2: sim.Input
			if su.p2_script != nil {
				for p2i < len(su.p2_script) && p2n >= su.p2_script[p2i].n {
					p2i += 1
					p2n = 0
				}
				if p2i < len(su.p2_script) {
					in2 = su.p2_script[p2i].inp
					p2n += 1
				}
			}
			sim.step(&g, {seg.inp, in2})
			f := &g.fighters[0]
			r := Rec {
				st  = f.state,
				sf  = f.state_frame,
				atk = f.atk,
				o   = {anim.test_fx(f.pos.x), anim.test_fx(f.pos.z)},
				y   = anim.test_fx(f.y),
				fwd = {anim.test_fx(f.face.x), anim.test_fx(f.face.z)},
			}
			if f.state == .Attack {
				r.row_startup = sim.attack_row(f.atk).startup
			}
			if c, _, y0, y1, ok := sim.attack_volume(f); ok {
				r.vol_ok, r.vol, r.vol_y = true, {anim.test_fx(c.x), anim.test_fx(c.z)}, {anim.test_fx(y0), anim.test_fx(y1)}
			}
			_, _, hy0, hy1 := sim.hurt_volume(f)
			r.hurt_top = anim.test_fx(hy1) - anim.test_fx(hy0)
			r.pose = blend ? anim.blend_pose(&bl, f, 0, g.frame) : pose_for(f, 0)
			append(&recs, r)
		}
	}
	return
}

fixed_ :: proc(v: f32) -> sim.Fixed {
	return sim.Fixed(i32(v * 65536))
}

// Joint list in a fixed order (see JOINT_NAMES).
JOINT_NAMES :: [16]string{"pelvis", "chest", "neck", "head", "shL", "elbL", "handL", "hipL", "kneeL", "footL", "shR", "elbR", "handR", "hipR", "kneeR", "footR"}

pose_joints :: proc(p: ^Pose) -> (j: [16]V3) {
	j[0], j[1], j[2], j[3] = p.pelvis, p.chest, p.neck, p.head
	for s, i in Side {
		j[4 + i * 6 + 0] = p.shoulder[s]
		j[4 + i * 6 + 1] = p.elbow[s]
		j[4 + i * 6 + 2] = p.hand[s]
		j[4 + i * 6 + 3] = p.hip[s]
		j[4 + i * 6 + 4] = p.knee[s]
		j[4 + i * 6 + 5] = p.foot[s]
	}
	return
}

// A joint in the fighter's own frame (forward, left, up above the ground it stands on), so body travel and turning drop out.
local_joint :: proc(r: ^Rec, v: V3) -> V3 {
	d := [2]f32{v.x - r.o.x, v.z - r.o.y}
	return {d.x * r.fwd.x + d.y * r.fwd.y, -d.x * r.fwd.y + d.y * r.fwd.x, v.y - r.y}
}

local_joints :: proc(r: ^Rec) -> (j: [16]V3) {
	w := pose_joints(&r.pose)
	for k in 0 ..< 16 {
		j[k] = local_joint(r, w[k])
	}
	return
}

// Torso lean seen from the side: angle (rad) of pelvis -> chest from vertical, forward positive; and sideways.
torso_lean :: proc(r: ^Rec) -> (fwd, left: f32) {
	d := local_joint(r, r.pose.chest) - local_joint(r, r.pose.pelvis)
	return math.atan2(d.x, d.z), math.atan2(d.y, d.z)
}

Step_Delta :: struct {
	joint:    int, // index into JOINT_NAMES of the worst joint
	joint_d:  f32, // its change in the fighter's frame (m)
	pelvis_d: f32, // pelvis height change (m)
	lean_d:   f32, // forward / side torso lean change (rad)
	frame:    int, // index of the tick where the worst joint change happened (the NEW pose)
}

// Largest per-tick change over recs[from:to] (compares recs[i-1] -> recs[i]).
max_step :: proc(recs: []Rec, from, to: int) -> (d: Step_Delta) {
	for i in max(from, 1) ..< min(to, len(recs)) {
		a, b := local_joints(&recs[i - 1]), local_joints(&recs[i])
		for k in 0 ..< 16 {
			dl := linalg.length(b[k] - a[k])
			if dl > d.joint_d {
				d.joint_d, d.joint, d.frame = dl, k, i
			}
		}
		d.pelvis_d = max(d.pelvis_d, abs(b[0].z - a[0].z))
		lf0, ll0 := torso_lean(&recs[i - 1])
		lf1, ll1 := torso_lean(&recs[i])
		d.lean_d = max(d.lean_d, abs(lf1 - lf0), abs(ll1 - ll0))
	}
	return
}

// World-space slide of planted feet: max |foot(i) - foot(i-1)| over ticks where the foot is planted on both ticks, in the
// same state, and (for the yardstick) the body actually moved. Returns the worst slide and the number of samples.
planted_slide :: proc(recs: []Rec, st: sim.Fighter_State, skip_first: i32 = 0) -> (worst: f32, samples: int) {
	for i in 1 ..< len(recs) {
		a, b := &recs[i - 1], &recs[i]
		if b.st != st || a.st != st || b.sf < skip_first {continue}
		for s in Side {
			if a.pose.planted[s] && b.pose.planted[s] {
				worst = max(worst, linalg.length(b.pose.foot[s] - a.pose.foot[s]))
				samples += 1
			}
		}
	}
	return
}

// Index of the first tick in the state, and the last tick of the first contiguous run of it.
state_span :: proc(recs: []Rec, st: sim.Fighter_State) -> (first, last: int) {
	first, last = -1, -1
	for r, i in recs {
		if r.st == st {
			if first < 0 {first = i}
			last = i
		} else if first >= 0 {
			break
		}
	}
	return
}
