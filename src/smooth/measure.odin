package smooth

// Smoothness measurement of a whole recording (ADR 0030). Test / tooling support, not game code: it plays a `.kkkrec` through
// game:replay + sim.step, builds the render pose every tick through anim.blend_pose exactly like the renderer (one Blender per
// fighter, called once per sim tick, `main.odin` / `render.odin`), and measures both fighters on the SIM side (position, facing,
// state flicker, stun exits, arena and pushbox, floor) and on the ANIM side (joint, pelvis and lean step, planted foot slide,
// floor, bone length, strike reach, NaN). The ANIM limits are the ones of tests/anim (move_test.odin, combo_test.odin, anim_test.odin).
// Read-only over sim and anim.
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "game:anim"
import "game:replay"
import "game:sim"

// ---- limits (anim side: identical to tests/anim) ----
LIM_JOINT :: 0.30 // m per tick, any joint in the fighter's own frame (CONT_JOINT)
LIM_PELVIS :: 0.15 // m per tick (CONT_PELVIS)
LIM_LEAN :: 0.30 // rad per tick (CONT_LEAN)
LIM_SLIDE :: 0.012 // m per tick, planted foot in world space; see slide_limit for the per-state values
LIM_SKID :: 0.012 // m per tick, a planted foot dragged by a body the sim shoves (ADR 0032: was 0.06 = the sim's own push speed; the shoved fighter now shuffles its feet)
LIM_SKID_GAIT :: 0.03 // m per tick, a Walk / Dash / Run foot dragged by a body shoved against the gait (measured 0.022)
LIM_HIT_JOINT :: 0.50 // m per tick, the first ticks of a Hit_Stun (ADR 0032: was exempt; the authored snap moved a hand 0.86 m in one tick, now eased over 2 ticks, 0.48)
LIM_HIT_PELVIS :: 0.25 // 0.22 measured on a re-hit (the authored reaction itself drops the hips at its second tick)
LIM_HIT_LEAN :: 0.45 // 0.42 measured
LIM_BONE :: 2e-3 // m, bone length drift (anim_test.odin)
LIM_FLOOR :: -0.02 // m, lowest a joint may be (anim_test.odin wake test)
LIM_REACH_H :: 0.05 // m, striking tip to the sim hit-volume centre (horizontal)
LIM_REACH_V :: 0.005 // m, striking tip outside the level band
// ---- limits (sim side) ----
LIM_SIM_STEP :: 0.25 // m per tick of one fighter on the ground plane (the fastest state, a roll / run, is about 0.1)
LIM_FACING :: 0.60 // rad per tick of the facing vector
LIM_SEP_POP :: 0.25 // m per tick change of the distance between the fighters
LIM_PENETRATION :: 0.02 // m the pushboxes may overlap after a step
LIM_ARENA :: 0.01 // m beyond ARENA_RADIUS

Metric :: enum {
	Joint, // anim: max joint step per tick (fighter frame)
	Pelvis, // anim: pelvis height step
	Lean, // anim: torso lean step
	Slide, // anim: planted foot slide in world space
	Skid, // anim: a planted foot dragged by a body the SIM shoves (pushbox shove, pushback), no gait to animate (ADR 0030)
	Floor, // anim: a joint below the floor
	Bone, // anim: bone length drift
	Reach, // anim: strike tip off the live hit volume
	Nan, // anim: non finite pose
	Sim_Step, // sim: position step per tick
	Facing, // sim: facing change per tick
	Sep_Pop, // sim: distance between fighters changes suddenly
	Penetration, // sim: pushboxes overlap after the step
	Arena, // sim: outside the arena
	Floor_Y, // sim: y below the floor
	Flicker, // sim note: A -> B -> A inside 2 ticks
	Dead_Press, // sim note: attack press in a free state that did nothing
	Stun_Exit, // sim note: unusual state after a stun
}

// Metrics without a hard limit (the report lists them, the test does not assert on them).
metric_hard :: proc(m: Metric) -> bool {
	#partial switch m {
	case .Flicker, .Dead_Press, .Stun_Exit:
		return false
	}
	return true
}

metric_limit :: proc(m: Metric) -> f32 {
	switch m {
	case .Joint:
		return LIM_JOINT
	case .Pelvis:
		return LIM_PELVIS
	case .Lean:
		return LIM_LEAN
	case .Slide:
		return LIM_SLIDE
	case .Skid:
		return LIM_SKID
	case .Floor:
		return -LIM_FLOOR
	case .Bone:
		return LIM_BONE
	case .Reach:
		return LIM_REACH_H
	case .Nan:
		return 0
	case .Sim_Step:
		return LIM_SIM_STEP
	case .Facing:
		return LIM_FACING
	case .Sep_Pop:
		return LIM_SEP_POP
	case .Penetration:
		return LIM_PENETRATION
	case .Arena:
		return LIM_ARENA
	case .Floor_Y:
		return 0
	case .Flicker, .Dead_Press, .Stun_Exit:
		return 0
	}
	return 0
}

// One measured value. `frame` = the tick after which it was measured (the NEW state, frame N = state after N steps, recording
// frame numbers as in `shots --start`). `limit` is the limit that applied (the slide limit depends on the state).
Sample :: struct {
	metric: Metric,
	frame:  int,
	who:    int,
	st:     sim.Fighter_State,
	prev:   sim.Fighter_State,
	atk:    i32,
	sf:     i32,
	value:  f32,
	limit:  f32,
	note:   string,
}

exceeds :: proc(s: Sample) -> bool {
	if !metric_hard(s.metric) {return false}
	if s.metric == .Nan || s.metric == .Floor_Y {return s.value > s.limit}
	return s.value > s.limit
}

Tick :: struct {
	f:    [2]sim.Fighter, // the state AFTER the step
	pad:  [2]sim.Input,
	pose: [2]anim.Pose, // anim.blend_pose, once per tick
}

// Time budget of one fighter, in ticks.
Budget :: struct {
	free, startup, active, recovery, stun, down, other: int,
}

// One attack as it happened: from the entry tick to its first live tick.
Attack_Sample :: struct {
	who:         int,
	row:         i32, // the row live on the first active tick (a chord replaces its single)
	entry_row:   i32, // the row on the entry tick
	entry:       int, // tick the Attack state began (frame number)
	press:       int, // tick of the press edge of the move's button (-1 = none found in the last 8 ticks)
	live:        int, // first tick with a live hit volume (-1 = never: hit / interrupted first)
	prev_free:   bool, // the fighter was in a free state on the tick before the entry
	prev:        sim.Fighter_State,
}

Result :: struct {
	name:    string,
	ticks:   [dynamic]Tick,
	samples: [dynamic]Sample,
	attacks: [dynamic]Attack_Sample,
	budget:  [2]Budget,
	exits:   map[sim.Fighter_State]int, // state after a Hit_Stun / Block_Stun
	flickers: map[[2]sim.Fighter_State]int, // (A, B) of every A -> B -> A
	worst:   [Metric]f32, // worst value per metric over the whole recording (not only the exceedances)
}

result_free :: proc(r: ^Result) {
	delete(r.ticks)
	delete(r.samples)
	delete(r.attacks)
	delete(r.exits)
	delete(r.flickers)
}

fx :: proc(x: sim.Fixed) -> f32 {
	return f32(i32(x)) / 65536
}

// A state in which the fighter can start a move or a movement at once (the press resolver would act on a press).
is_free :: proc(st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Guard, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch:
		return true
	}
	return false
}

is_down :: proc(st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand, .Wake_Crouch, .Roll_F, .Roll_B, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Quick_Stand, .Roll_FL, .Roll_FR:
		return true
	}
	return false
}

// The per-state limit of the planted foot slide (combo_test.odin, move_test.odin).
slide_limit :: proc(st: sim.Fighter_State) -> f32 {
	#partial switch st {
	case .Rising, .Backdash, .Run, .Dash_F, .Attack:
		return 0.02
	}
	return LIM_SLIDE
}

// Rolls are one continuous turn of the whole body (ADR 0032). A full turn of a head-over-heels tumble in 24 ticks (0.33 rad per tick
// at constant speed from the worst lying start) or 17 ticks cannot meet the lean / joint limits of the other states: per-class limits,
// the same numbers as tests/anim/roll_test.odin. Log rolls (side / tech: the body turns about its long axis) and tumbles (forward /
// backward / diagonal) keep the pelvis and slide limits of the other states as far as the geometry allows.
is_roll :: proc(st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll:
		return true
	}
	return false
}

Roll_Limits :: struct {
	joint, pelvis, lean: f32,
}

roll_limits :: proc(st: sim.Fighter_State) -> Roll_Limits {
	#partial switch st {
	case .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R:
		return {0.50, 0.19, 0.33}
	case .Quick_Back_Roll:
		return {0.55, 0.22, 0.78}
	}
	return {0.44, 0.21, 0.50}
}

// Joint order and names (move_harness.odin JOINT_NAMES).
JOINT_NAMES :: [16]string{"pelvis", "chest", "neck", "head", "shL", "elbL", "handL", "hipL", "kneeL", "footL", "shR", "elbR", "handR", "hipR", "kneeR", "footR"}

pose_joints :: proc(p: ^anim.Pose) -> (j: [16]anim.V3) {
	j[0], j[1], j[2], j[3] = p.pelvis, p.chest, p.neck, p.head
	for s, i in anim.Side {
		j[4 + i * 6 + 0] = p.shoulder[s]
		j[4 + i * 6 + 1] = p.elbow[s]
		j[4 + i * 6 + 2] = p.hand[s]
		j[4 + i * 6 + 3] = p.hip[s]
		j[4 + i * 6 + 4] = p.knee[s]
		j[4 + i * 6 + 5] = p.foot[s]
	}
	return
}

// A joint in the fighter's own frame (forward, left, up above the ground it stands on).
local_of :: proc(f: ^sim.Fighter, v: anim.V3) -> anim.V3 {
	o := [2]f32{fx(f.pos.x), fx(f.pos.z)}
	fw := [2]f32{fx(f.face.x), fx(f.face.z)}
	d := [2]f32{v.x - o.x, v.z - o.y}
	return {d.x * fw.x + d.y * fw.y, -d.x * fw.y + d.y * fw.x, v.y - fx(f.y)}
}

local_joints :: proc(f: ^sim.Fighter, p: ^anim.Pose) -> (j: [16]anim.V3) {
	w := pose_joints(p)
	for k in 0 ..< 16 {
		j[k] = local_of(f, w[k])
	}
	return
}

torso_lean :: proc(f: ^sim.Fighter, p: ^anim.Pose) -> (fwd, left: f32) {
	d := local_of(f, p.chest) - local_of(f, p.pelvis)
	return math.atan2(d.x, d.z), math.atan2(d.y, d.z)
}

// |a - b| as an angle (wrapped to 0..pi): a tumbling torso passes through horizontal and the atan2 lean jumps by 2 pi there
angle_diff :: proc(a, b: f32) -> f32 {
	d := a - b
	return abs(math.atan2(math.sin(d), math.cos(d)))
}

finite_pose :: proc(p: ^anim.Pose) -> bool {
	j := pose_joints(p)
	for v in j {
		for c in v {
			if math.is_nan(c) || math.is_inf(c) {return false}
		}
	}
	return !math.is_nan(p.phase) && !math.is_inf(p.phase)
}

bone_error :: proc(p: ^anim.Pose) -> f32 {
	e: f32
	chk :: proc(e: ^f32, a, b: anim.V3, l: f32) {
		e^ = max(e^, abs(linalg.length(a - b) - l))
	}
	chk(&e, p.pelvis, p.chest, anim.TORSO_LEN)
	chk(&e, p.chest, p.neck, anim.NECK_LEN)
	chk(&e, p.neck, p.head, anim.HEAD_LEN)
	for s in anim.Side {
		chk(&e, p.chest, p.shoulder[s], anim.SHOULDER_HALF)
		chk(&e, p.shoulder[s], p.elbow[s], anim.UPPER_ARM)
		chk(&e, p.elbow[s], p.hand[s], anim.FOREARM)
		chk(&e, p.pelvis, p.hip[s], anim.HIP_HALF)
		chk(&e, p.hip[s], p.knee[s], anim.THIGH)
		chk(&e, p.knee[s], p.foot[s], anim.SHIN)
	}
	return e
}

limb_of_button :: proc(b: sim.Button) -> anim.Limb {
	limbs := [4]anim.Limb{.Hand_L, .Hand_R, .Foot_L, .Foot_R}
	return limbs[clamp(int(b) - int(sim.Button.B1), 0, 3)]
}

@(private)
add :: proc(r: ^Result, s: Sample) {
	r.worst[s.metric] = max(r.worst[s.metric], s.value)
	// keep every value that is at least a third of the limit (the ranking needs the near misses), and every note
	if !metric_hard(s.metric) || (s.value > 0 && s.value >= s.limit / 3) {
		append(&r.samples, s)
	}
}

Load_Error :: enum {
	None,
	Load_Failed,
}

// Plays the recording and measures it. Free the result with result_free.
analyze :: proc(path, name: string) -> (r: Result, err: Load_Error) {
	rec := new(replay.Recording)
	defer free(rec)
	if e := replay.load(path, rec); e != .None {return r, .Load_Failed}
	r.name = name
	g := new(sim.Game_State)
	defer free(g)
	sim.init(g)
	sim.reset_match(g) // the real game starts a replay through reset_match
	bl: [2]anim.Blender
	p := replay.player_start(rec)
	// tick 0 = the initial state (frame 0), so tick index == frame number
	first: Tick
	for i in 0 ..< 2 {
		first.f[i] = g.fighters[i]
		first.pose[i] = anim.blend_pose(&bl[i], &g.fighters[i], i, g.frame)
	}
	append(&r.ticks, first)
	for {
		inp, ok := replay.player_next(&p)
		if !ok {break}
		sim.step(g, inp)
		t: Tick
		t.pad = inp
		for i in 0 ..< 2 {
			t.f[i] = g.fighters[i]
			t.pose[i] = anim.blend_pose(&bl[i], &g.fighters[i], i, g.frame)
		}
		append(&r.ticks, t)
	}
	measure(&r)
	return
}

@(private)
measure :: proc(r: ^Result) {
	n := len(r.ticks)
	names := JOINT_NAMES
	for i in 1 ..< n {
		a, b := &r.ticks[i - 1], &r.ticks[i]
		// ---- sim: the pair ----
		d0 := [2]f32{fx(b.f[1].pos.x - b.f[0].pos.x), fx(b.f[1].pos.z - b.f[0].pos.z)}
		d1 := [2]f32{fx(a.f[1].pos.x - a.f[0].pos.x), fx(a.f[1].pos.z - a.f[0].pos.z)}
		sep, sep_prev := linalg.length(d0), linalg.length(d1)
		pair := Sample{frame = i, who = 0, st = b.f[0].state, prev = a.f[0].state, atk = b.f[0].atk, sf = b.f[0].state_frame}
		s := pair
		s.metric, s.value, s.limit = .Sep_Pop, abs(sep - sep_prev), LIM_SEP_POP
		add(r, s)
		s.metric, s.value, s.limit = .Penetration, max(fx(sim.PUSHBOX_MIN_DIST) - sep, 0), LIM_PENETRATION
		if b.f[0].y == 0 && b.f[1].y == 0 {add(r, s)} // an airborne fighter passes over the pushbox
		for who in 0 ..< 2 {
			fa, fb := &a.f[who], &b.f[who]
			base := Sample{frame = i, who = who, st = fb.state, prev = fa.state, atk = fb.atk, sf = fb.state_frame}
			// ---- sim: one fighter ----
			s = base
			s.metric, s.limit = .Sim_Step, LIM_SIM_STEP
			s.value = linalg.length([2]f32{fx(fb.pos.x - fa.pos.x), fx(fb.pos.z - fa.pos.z)})
			add(r, s)
			s = base
			s.metric, s.limit = .Facing, LIM_FACING
			cr := fx(fa.face.x) * fx(fb.face.z) - fx(fa.face.z) * fx(fb.face.x)
			dt := fx(fa.face.x) * fx(fb.face.x) + fx(fa.face.z) * fx(fb.face.z)
			s.value = abs(math.atan2(cr, dt))
			add(r, s)
			s = base
			s.metric, s.limit = .Arena, LIM_ARENA
			s.value = max(linalg.length([2]f32{fx(fb.pos.x), fx(fb.pos.z)}) - fx(sim.ARENA_RADIUS), 0)
			add(r, s)
			s = base
			s.metric, s.limit = .Floor_Y, 0
			s.value = fb.y < 0 ? -fx(fb.y) : 0
			add(r, s)
			// ---- anim ----
			pa, pb := &a.pose[who], &b.pose[who]
			if !finite_pose(pb) {
				s = base
				s.metric, s.value, s.limit = .Nan, 1, 0
				add(r, s)
				continue
			}
			s = base
			s.metric, s.limit = .Bone, LIM_BONE
			s.value = bone_error(pb)
			add(r, s)
			wj := pose_joints(pb)
			low: f32 = 1e9
			low_k := 0
			for v, k in wj {
				if v.y < low {low, low_k = v.y, k}
			}
			s = base
			s.metric, s.limit = .Floor, -LIM_FLOOR
			s.value = max(-low, 0)
			s.note = names[low_k]
			add(r, s)
			// continuity: the same exemptions as tests/anim (the strike itself is the animation; entering a Hit_Stun is an impact)
			strike := fb.state == .Attack && fa.state == .Attack && fb.state_frame >= 1 && fb.atk == fa.atk
			impact := fb.state == .Hit_Stun && fb.state_frame <= 2 // the hit reaction snap: authored impact, blend-exempt (ADR 0020 / 0030)
			roll := is_roll(fb.state)
			if !strike {
				ja, jb := local_joints(fa, pa), local_joints(fb, pb)
				worst: f32
				wk := 0
				for k in 0 ..< 16 {
					dl := linalg.length(jb[k] - ja[k])
					if dl > worst {worst, wk = dl, k}
				}
				s = base
				s.metric, s.limit, s.value, s.note = .Joint, roll ? roll_limits(fb.state).joint : (impact ? LIM_HIT_JOINT : LIM_JOINT), worst, names[wk]
				add(r, s)
				s = base
				s.metric, s.limit, s.value = .Pelvis, roll ? roll_limits(fb.state).pelvis : (impact ? LIM_HIT_PELVIS : LIM_PELVIS), abs(jb[0].z - ja[0].z)
				add(r, s)
				lf0, ll0 := torso_lean(fa, pa)
				lf1, ll1 := torso_lean(fb, pb)
				s = base
				s.metric, s.limit, s.value = .Lean, roll ? roll_limits(fb.state).lean : (impact ? LIM_HIT_LEAN : LIM_LEAN), max(angle_diff(lf1, lf0), angle_diff(ll1, ll0))
				// tests/anim measure the two atan2 leans, which are only defined for an upright torso; a lying, tumbling or inverted one
				// (z ~ 0, atan2(0, -0) = pi) is measured as the plain angle between the two torso directions instead
				ta0 := local_of(fa, pa.chest) - local_of(fa, pa.pelvis)
				tb0 := local_of(fb, pb.chest) - local_of(fb, pb.pelvis)
				if ta0.z < 0.2 || tb0.z < 0.2 {
					s.value = math.acos(clamp(linalg.dot(linalg.normalize(ta0), linalg.normalize(tb0)), -1, 1))
				}
				add(r, s)
			}
			// planted foot slide in the world (same state both ticks, past the entry tick, not a Hit_Stun: tests/anim)
			if fb.state == fa.state && fb.state_frame >= 1 && fb.state != .Hit_Stun {
				worst: f32
				for sd in anim.Side {
					if pa.planted[sd] && pb.planted[sd] {worst = max(worst, linalg.length(pb.foot[sd] - pa.foot[sd]))}
				}
				s = base
				s.metric, s.limit, s.value = .Slide, slide_limit(fb.state), worst
				// A foot dragged along with a body that the SIM moves (shove / pushback) in a state with no gait to animate, or against the
				// gait direction, is a skid: bounded by the sim's push speed instead (the feet are fixed to the body, not skating on it).
				body := [2]f32{fx(fb.pos.x - fa.pos.x), fx(fb.pos.z - fa.pos.z)}
				fw := [2]f32{fx(fb.face.x), fx(fb.face.z)}
				along := linalg.dot(body, fw)
				if worst > s.limit && worst <= linalg.length(body) + LIM_SLIDE {
					skid := false
					#partial switch fb.state {
					case .Walk_F, .Dash_F, .Run, .Crouch_Walk, .Bt_Walk_Away:
						skid = along < 0
					case .Walk_B:
						skid = along > 0
					case .Sidestep, .Sidewalk:
						skid = false
					case:
						skid = true
					}
					// a gait shoved against its direction (travel clamped at 0, ADR 0030) keeps its feet on the body: looser limit than the
					// shuffling stances (ADR 0032, worst 0.022)
					if skid {s.metric, s.limit = .Skid, is_gait_state(fb.state) ? LIM_SKID_GAIT : LIM_SKID}
				}
				add(r, s)
			}
			// strike reach on every live tick
			if c, _, y0, y1, live := sim.attack_volume(fb); live && fb.state == .Attack {
				row := sim.attack_row(sim.live_attack_id(fb))
				limb := limb_of_button(row.button)
				tip := anim.limb_tip(pb, limb)
				if row.chord != .None {tip = (tip + anim.limb_tip(pb, limb_of_button(sim.Button(int(row.button) + 1)))) * 0.5}
				dh := math.sqrt((tip.x - fx(c.x)) * (tip.x - fx(c.x)) + (tip.z - fx(c.z)) * (tip.z - fx(c.z)))
				s = base
				s.metric, s.limit, s.value = .Reach, LIM_REACH_H, dh
				add(r, s)
				dv := max(fx(y0) - tip.y, tip.y - fx(y1), 0)
				s.metric, s.limit, s.value, s.note = .Reach, LIM_REACH_V, dv, "height band"
				add(r, s)
			}
			// stun exits
			if (fa.state == .Hit_Stun || fa.state == .Block_Stun) && fb.state != fa.state {
				r.exits[fb.state] += 1
				#partial switch fb.state {
				case .Dash_F, .Run, .Backdash, .Landing, .Rising, .Sidestep, .Jump, .Pre_Jump:
					s = base
					s.metric, s.limit, s.value = .Stun_Exit, 0, 1
					add(r, s)
				}
			}
			// flicker: A B A (one tick) or A B B A (two ticks)
			if i >= 3 {
				s0, s1, s2 := r.ticks[i - 2].f[who].state, fa.state, fb.state
				if s0 == s2 && s1 != s0 {
					r.flickers[{s0, s1}] += 1
					s = base
					s.metric, s.limit, s.value, s.note = .Flicker, 0, 1, fmt.tprintf("%v>%v>%v (1 tick)", s0, s1, s2)
					add(r, s)
				} else if i >= 4 {
					q0, q1, q2, q3 := r.ticks[i - 3].f[who].state, r.ticks[i - 2].f[who].state, fa.state, fb.state
					if q0 == q3 && q1 == q2 && q1 != q0 {
						r.flickers[{q0, q1}] += 1
						s = base
						s.metric, s.limit, s.value, s.note = .Flicker, 0, 1, fmt.tprintf("%v>%v>%v (2 ticks)", q0, q1, q3)
						add(r, s)
					}
				}
			}
		}
	}
	measure_cadence(r)
}

@(private)
btn_edge :: proc(r: ^Result, who: int, b: sim.Button, i: int) -> bool {
	if i < 1 || i >= len(r.ticks) {return false}
	return b in r.ticks[i].pad[who] && b not_in r.ticks[i - 1].pad[who]
}

// Time budget, attack episodes (press -> entry -> first live tick) and dead presses.
@(private)
measure_cadence :: proc(r: ^Result) {
	n := len(r.ticks)
	for who in 0 ..< 2 {
		cur := -1 // index of the open attack sample
		for i in 1 ..< n {
			f, pf := &r.ticks[i].f[who], &r.ticks[i - 1].f[who]
			b := &r.budget[who]
			switch {
			case f.state == .Attack:
				row := sim.attack_row(sim.live_attack_id(f))
				k := f.state_frame + 1
				switch {
				case k < row.startup:
					b.startup += 1
				case k < row.startup + row.active:
					b.active += 1
				case:
					b.recovery += 1
				}
			case f.state == .Hit_Stun || f.state == .Block_Stun:
				b.stun += 1
			case is_down(f.state):
				b.down += 1
			case is_free(f.state):
				b.free += 1
			case:
				b.other += 1
			}
			// attack episodes
			entry := f.state == .Attack && (pf.state != .Attack || f.state_frame == 0)
			if entry {
				as := Attack_Sample{who = who, row = f.atk, entry_row = f.atk, entry = i, press = -1, live = -1, prev_free = is_free(pf.state), prev = pf.state}
				want := sim.attack_button(f.atk)
				for k in 0 ..= 8 {
					if btn_edge(r, who, want, i - k) {
						as.press = i - k
						break
					}
				}
				append(&r.attacks, as)
				cur = len(r.attacks) - 1
			}
			if cur >= 0 {
				if f.state != .Attack {
					cur = -1
				} else if _, _, _, _, live := sim.attack_volume(f); live && r.attacks[cur].live < 0 {
					r.attacks[cur].live = i
					r.attacks[cur].row = f.atk
				}
			}
		}
		// dead presses: an attack button edge while the fighter is free for the next 5 ticks, nothing started, no second button near
		for i in 1 ..< n {
			for bt in sim.ATTACK_BUTTONS {
				if !btn_edge(r, who, bt, i) {continue}
				other := false
				for ob in sim.ATTACK_BUTTONS {
					if ob == bt {continue}
					for k in -2 ..= 2 {
						if btn_edge(r, who, ob, i + k) || (ob in r.ticks[clamp(i + k, 0, n - 1)].pad[who] && k < 0) {other = true}
					}
				}
				if other || i + 5 >= n {continue}
				dead := true
				for k in 0 ..= 5 {
					st := r.ticks[i + k].f[who].state
					if !is_free(st) {dead = false}
				}
				if !dead {continue}
				// the press had to land on a free fighter on the tick before as well
				if !is_free(r.ticks[i - 1].f[who].state) {continue}
				f := &r.ticks[i].f[who]
				s := Sample{metric = .Dead_Press, frame = i, who = who, st = f.state, prev = r.ticks[i - 1].f[who].state, value = 1}
				s.note = fmt.tprintf("%v pad %v", bt, r.ticks[i].pad[who])
				add(r, s)
			}
		}
	}
}

// Chord probe (sim only): P1 presses `a` on tick 5 and `b` `gap` ticks later (both held 3 ticks), P2 idle. Returns the row live
// first (0 = nothing ever went live), the first tick of the Attack state (-1 = none), the first live tick, and whether ANY
// Attack state started at all.
Probe :: struct {
	row:     i32,
	entry:   int,
	live:    int,
	started: bool,
}

probe_press :: proc(a, b: sim.Button, gap: int) -> (p: Probe) {
	g := new(sim.Game_State)
	defer free(g)
	sim.init(g)
	p.entry, p.live = -1, -1
	for t in 1 ..= 60 {
		pad: sim.Input
		if t >= 5 && t < 8 {pad += {a}}
		if t >= 5 + gap && t < 8 + gap {pad += {b}}
		sim.step(g, {pad, {}})
		f := &g.fighters[0]
		if f.state == .Attack {
			p.started = true
			if p.entry < 0 {p.entry = t}
			if _, _, _, _, live := sim.attack_volume(f); live && p.live < 0 {
				p.live, p.row = t, f.atk
			}
		}
	}
	return
}

is_gait_state :: proc(st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Walk_F, .Walk_B, .Dash_F, .Run, .Crouch_Walk, .Bt_Walk_Away, .Sidestep, .Sidewalk:
		return true
	}
	return false
}
