package anim

// Render-side pose smoothing (ADR 0020). `pose_for` stays a pure function of the sim state (ADR 0008). The renderer draws
// through `blend_pose` instead, which keeps ONE small Blender per fighter (render state, never in Game_State, never hashed)
// and adds exactly two things on top of the pure pose:
//   1. a short ease (2..4 sim frames) from the last drawn pose to the new one when the state / move changes, because
//      the sim changes state in a single frame (crouch, walk stop, jump takeoff, landing, attack start) while a body cannot;
//   2. the gait phase of the walk / dash / run / sidestep / sidewalk / crouch walk is driven by the MEASURED travel of the
//      body (sum of the per-tick position change), not by nominal speed x state_frame, so planted feet stay fixed in
//      the world while the body is slowed by the wall, the pushbox or the sidewalk ease-out.
// The blend is excluded from the knockdown / wake family (their entry is the impact) and always finishes before the first
// ACTIVE frame of an attack, so the striking limb is exactly at the hit volume whenever the sim hit volume is live.
import "core:math/linalg"
import "../sim"

BLEND_MAX_GAP :: 8 // sim frames between two calls above which the Blender restarts (round reset, F3 capsule mode, ...)

Blender :: struct {
	started: bool,
	frame:   u32, // sim frame of the cached pose
	st:      sim.Fighter_State,
	atk:     i32,
	sf:      i32,
	side:    i32, // sim side_dir of the cached pose (a reversal inside Sidewalk is a pose change, ADR 0022)
	base:    i32, // state_frame at which the current ease began (0 for a state change; the flip frame for a Sidewalk reversal)
	pos:     [2]f32,
	travel:  f32, // measured gait travel since the state began (< 0 = unknown: nominal speed x state_frame)
	from:    Spec, // the last drawn spec before the state change
	out:     Spec, // the last drawn spec
	n:       i32, // blend length in sim frames (0 = no blend)
	pose:    Pose,
}

// States whose first frame is an impact or an authored fall / rise: never eased, in or out.
@(private)
blend_exempt :: proc "contextless" (st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Hit_Stun, .Air_Hit, .Kd_Bounce, .FUFA, .FDFT, .FUFT, .FDFA, .Wake_Stand, .Wake_Crouch, .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Quick_Stand:
		return true
	}
	return false
}

@(private)
is_crouch_pose :: proc "contextless" (st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Crouch, .Crouch_Block, .Crouch_Walk, .Crouch_Dash, .Bt_Crouch:
		return true
	}
	return false
}

@(private)
is_gait_state :: proc "contextless" (st: sim.Fighter_State) -> bool {
	#partial switch st {
	case .Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Run, .Crouch_Walk, .Bt_Walk_Away:
		return true
	}
	return false
}

// Ease length (sim frames) for a change into `f.state`. An Attack eases for at most (startup - 2) frames: with the entry
// frame counted as 1, the blend is finished at frame startup - 1, one frame before the hit volume is first live.
@(private)
blend_len :: proc "contextless" (from: sim.Fighter_State, f: ^sim.Fighter) -> i32 {
	if blend_exempt(from) || blend_exempt(f.state) {return 0}
	#partial switch f.state {
	case .Attack:
		row := sim.attack_row(sim.is_move_row(f.atk) ? f.atk : 1)
		return clamp(row.startup - 2, 0, 4)
	case .Landing, .Block_Stun, .Backdash:
		return 2
	case .Rising:
		return from == .Crouch || from == .Crouch_Walk || from == .Crouch_Dash || from == .Bt_Crouch ? 0 : 2 // Rising already starts from the crouch pose
	case .Crouch, .Crouch_Block, .Bt_Crouch, .Crouch_Walk, .Crouch_Dash:
		return 5 // 4 before ADR 0022: backdash > crouch block dropped the pelvis 0.152 m in one tick
	case .Pre_Jump, .Jump:
		return 4 // 3 before ADR 0022: guard > jump moved a hand 0.302 m in one tick
	}
	return 4
}

// The pose to DRAW for fighter `f` at sim frame `frame` (`Game_State.frame`). Call it from the renderer; calling it again
// for the same frame returns the cached pose, so the HUD and the rig can both ask. Frames may be skipped (a slow render
// frame runs two sim ticks); a gap above BLEND_MAX_GAP or a frame counter that goes back restarts the Blender.
blend_pose :: proc "contextless" (b: ^Blender, f: ^sim.Fighter, who: int, frame: u32) -> Pose {
	if b.started && frame == b.frame {return b.pose}
	sf := clamp(f.state_frame, 0, sim.STATE_FRAME_CAP)
	pos := [2]f32{fx(f.pos.x), fx(f.pos.z)}
	fresh := !b.started || frame < b.frame || frame - b.frame > BLEND_MAX_GAP
	state_change := fresh || f.state != b.st || f.atk != b.atk || sf < b.sf
	// a Sidewalk reversal (u -> d or back) keeps the state and the state_frame but mirrors the gait: ease it like a change
	side_flip := !state_change && f.state == .Sidewalk && f.side_dir != b.side
	changed := state_change || side_flip

	if fresh {
		b^ = {}
		b.travel = -1
	} else if changed {
		// Dash_F -> Run is one stride: the phase carries over. Every other change starts a new gait at 0 travel.
		carry := b.st == .Dash_F && f.state == .Run && b.travel >= 0
		b.travel = carry ? b.travel : 0
		b.n = blend_len(b.st, f)
		b.from = b.out
		b.base = side_flip ? sf : 0
	} else if b.travel >= 0 {
		// Only the part of the motion ALONG the gait axis moves the feet (a wall slide or a push sideways must not
		// turn the legs): the facing for walk / dash / run, the left axis for the sidestep and the sidewalk.
		d := pos - b.pos
		fa := [2]f32{fx(f.face.x), fx(f.face.z)}
		fa /= max(linalg.length(fa), 1e-4)
		axis := (f.state == .Sidestep || f.state == .Sidewalk) ? [2]f32{-fa.y, fa.x} : fa
		b.travel += abs(linalg.dot(d, axis))
	}

	travel := is_gait_state(f.state) ? b.travel : -1
	target := build_spec(f, who, travel)
	if changed && !fresh {
		// Data-driven ease length (ADR 0022): the pelvis may move about 0.10 m and a foot about 0.18 m per tick (the ease curve peaks at
		// 1.25 x its mean slope), so a big gap between the last drawn pose and the target (a rise out of a crouch punch that was only
		// half eased, a crouch dash lunge into a sidestep) takes more ticks than the state's own default. Capped at 8.
		// RISING only: the drop into a crouch must stay quick (the sim hurt cylinder shrinks at once, move_test pins it)
		gap := max(target.pelvis.z - b.from.pelvis.z, 0)
		need := i32(gap * 14)
		for side in Side {
			need = max(need, i32(linalg.length(b.from.foot[side] - target.foot[side]) * 7))
		}
		b.n = max(b.n, min(need, 8))
		if blend_exempt(b.st) && !blend_exempt(f.state) {
			// Out of an authored impact pose (a hit stun that ends with d held): the hips may fall 0.45 m to the crouch, which a 2 tick
			// ease turned into a 0.24 m step (the random play sweep caught it, Phase 4). Ease it over drop x 9 ticks (at most 8).
			drop := max(b.from.pelvis.z - target.pelvis.z, 0)
			b.n = max(b.n, min(i32(drop * 9), 8))
		}
		if f.state == .Attack {
			// A big drop (a standing jab into a low kick that starts from the squat, ADR 0025) takes up to startup - 2 ticks: still finished
			// one tick before the first live frame, so the strike tip is exact, but the pelvis moves less than 0.12 m per tick.
			row := sim.attack_row(sim.is_move_row(f.atk) ? f.atk : 1)
			drop := max(b.from.pelvis.z - target.pelvis.z, 0)
			b.n = max(b.n, min(i32(drop * 10), max(row.startup - 2, 0), 8))
		}
	}
	out := target
	since := sf - b.base
	if b.n > 0 && since + 1 <= b.n {
		x := f32(since + 1) / f32(b.n + 1)
		e := 0.5 * (x + smooth(x)) // half linear, half smoothstep: no slow start (the sim already changed state) and a soft landing
		out = lerp_spec(b.from, target, e)
		for side in Side {
			// a foot is only a fixed point while both ends of the blend agree on where it is
			out.planted[side] = b.from.planted[side] && target.planted[side] && linalg.length(b.from.foot[side] - target.foot[side]) < 0.005
		}
	}

	b.started, b.frame, b.st, b.atk, b.sf, b.pos, b.side = true, frame, f.state, f.atk, sf, pos, f.side_dir
	b.out = out
	b.pose = solve(&out, frame_of(f))
	return b.pose
}
