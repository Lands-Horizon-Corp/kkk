// Graybox renderer. Reads sim state only. Floats are allowed here (and only here).
// World mapping: sim (x, z) -> render (x, y, -z) so the sim's "+z into screen" shows
// up as a right-handed GL view with +x on screen-right.
package render

import "core:fmt"
import "core:math"
import "core:math/linalg"
import sg "sokol:gfx"
import sapp "sokol:app"
import sdtx "sokol:debugtext"
import sgl "sokol:gl"
import sglue "sokol:glue"
import slog "sokol:log"

import "../anim"
import "../pace"
import "../sim"

Vec3 :: [3]f32
Vec2f :: [2]f32

FIGHTER_COLORS := [2]Vec3{{0.25, 0.45, 1.0}, {1.0, 0.3, 0.25}}
ARENA_R: f32 = f32(i32(sim.ARENA_RADIUS)) / 65536
FIGHTER_RADIUS :: 0.3
FIGHTER_HEIGHT :: 1.8
CROUCH_SCALE :: 0.6 // Crouch / Crouch_Block / Crouch_Walk / Crouch_Dash body height factor
RISING_SCALE :: 0.8 // Rising body height factor

CAM_FOV :: 45 * math.PI / 180
CAM_SMOOTH :: 10.0

Camera :: struct {
	right: Vec2f, // sim-space unit vector, = P1.face
	dist:  f32,
	ready: bool,
}

@(private)
cam: Camera
@(private)
fps_smooth: f32 = 60

setup :: proc() {
	sg.setup({environment = sglue.environment(), logger = {func = slog.func}})
	sgl.setup({sample_count = sapp.sample_count(), logger = {func = slog.func}})
	sdtx.setup({
		fonts = {0 = sdtx.font_cpc()},
		ctx = {sample_count = sapp.sample_count()},
		logger = {func = slog.func},
	})
}

shutdown :: proc() {
	sdtx.shutdown()
	sgl.shutdown()
	sg.shutdown()
}

@(private)
to_f32 :: #force_inline proc(x: sim.Fixed) -> f32 {
	return f32(i32(x)) / 65536
}

@(private)
sim_pos :: proc(f: ^sim.Fighter) -> Vec2f {
	return {to_f32(f.pos.x), to_f32(f.pos.z)}
}

@(private)
norm2 :: proc(v: Vec2f, fallback := Vec2f{1, 0}) -> Vec2f {
	l := math.sqrt(v.x * v.x + v.y * v.y)
	if l < 1e-6 {
		return fallback
	}
	return v / l
}

// Snap the camera to its target on the next draw (call on round reset or a
// future side swap, together with copying prev = current in the main loop).
reset_camera :: proc() {
	cam.ready = false
}

// Emit a vertex in render space from sim-space (x, y, z).
@(private)
vtx :: #force_inline proc(p: Vec3, c: Vec3) {
	sgl.v3f_c3f(p.x, p.y, -p.z, c.x, c.y, c.z)
}

@(private)
vtxa :: #force_inline proc(p: Vec3, c: Vec3, a: f32) {
	sgl.v3f_c4f(p.x, p.y, -p.z, c.x, c.y, c.z, a)
}

@(private)
LIGHT := Vec3{0.4, 0.8, -0.3}

@(private)
shade :: proc(n: Vec3, base: Vec3) -> Vec3 {
	l := max(0, n.x * LIGHT.x + n.y * LIGHT.y + n.z * LIGHT.z) / 0.95
	return base * (0.45 + 0.55 * min(l, 1))
}

@(private)
draw_sphere :: proc(c: Vec3, r: f32, col: Vec3) {
	LAT :: 8
	LON :: 14
	pt :: proc(c: Vec3, r: f32, lat, lon: int, col: Vec3) -> (Vec3, Vec3) {
		a := f32(lat) / LAT * math.PI - math.PI / 2
		b := f32(lon) / LON * 2 * math.PI
		n := Vec3{math.cos(a) * math.cos(b), math.sin(a), math.cos(a) * math.sin(b)}
		return c + n * r, shade(n, col)
	}
	sgl.begin_triangles()
	for i in 0 ..< LAT {
		for j in 0 ..< LON {
			p00, c00 := pt(c, r, i, j, col)
			p01, c01 := pt(c, r, i, j + 1, col)
			p10, c10 := pt(c, r, i + 1, j, col)
			p11, c11 := pt(c, r, i + 1, j + 1, col)
			vtx(p00, c00);vtx(p10, c10);vtx(p11, c11)
			vtx(p00, c00);vtx(p11, c11);vtx(p01, c01)
		}
	}
	sgl.end()
}

@(private)
draw_cylinder :: proc(base: Vec3, h, r: f32, col: Vec3) {
	SEG :: 16
	sgl.begin_triangles()
	for i in 0 ..< SEG {
		a0 := f32(i) / SEG * 2 * math.PI
		a1 := f32(i + 1) / SEG * 2 * math.PI
		n0 := Vec3{math.cos(a0), 0, math.sin(a0)}
		n1 := Vec3{math.cos(a1), 0, math.sin(a1)}
		c0, c1 := shade(n0, col), shade(n1, col)
		b0, b1 := base + n0 * r, base + n1 * r
		t0, t1 := b0 + {0, h, 0}, b1 + {0, h, 0}
		vtx(b0, c0);vtx(b1, c1);vtx(t1, c1)
		vtx(b0, c0);vtx(t1, c1);vtx(t0, c0)
	}
	sgl.end()
}

@(private)
draw_disc :: proc(c: Vec3, r: f32, col: Vec3, a: f32) {
	SEG :: 48
	sgl.begin_triangles()
	for i in 0 ..< SEG {
		a0 := f32(i) / SEG * 2 * math.PI
		a1 := f32(i + 1) / SEG * 2 * math.PI
		vtxa(c, col, a)
		vtxa(c + {math.cos(a0) * r, 0, math.sin(a0) * r}, col, a)
		vtxa(c + {math.cos(a1) * r, 0, math.sin(a1) * r}, col, a)
	}
	sgl.end()
}

@(private)
draw_ground :: proc() {
	R := ARENA_R
	draw_disc({0, -0.02, 0}, R, {0.16, 0.17, 0.2}, 1)

	// grid, clipped to the arena circle
	sgl.begin_lines()
	for i in -int(R) ..= int(R) {
		f := f32(i)
		h := math.sqrt(max(R * R - f * f, 0))
		col := Vec3{0.28, 0.3, 0.34}
		if i == 0 {
			col = {0.4, 0.42, 0.48}
		}
		vtx({f, 0, -h}, col);vtx({f, 0, h}, col)
		vtx({-h, 0, f}, col);vtx({h, 0, f}, col)
	}
	sgl.end()

	// ring
	SEG :: 128
	sgl.begin_line_strip()
	for i in 0 ..= SEG {
		a := f32(i) / SEG * 2 * math.PI
		vtx({math.cos(a) * R, 0.02, math.sin(a) * R}, {0.95, 0.8, 0.3})
	}
	sgl.end()
}

@(private)
state_tint :: proc(f: ^sim.Fighter, col_in: Vec3) -> Vec3 {
	col := col_in
	#partial switch f.state {
	case .Hit_Stun, .Air_Hit:
		col = col * 0.4 + Vec3{0.6, 0.6, 0.6} // flash white-ish while stunned by a hit / launched
	case .Kd_Bounce:
		col = col * 0.6 + Vec3{0.3, 0.3, 0.3}
	case .Block_Stun:
		col = col * 0.5 + Vec3{0.0, 0.35, 0.45} // cyan tint while blocking
	case .Attack:
		col = col * 0.7 + Vec3{0.3, 0.25, 0.0}
	}
	return col
}

@(private)
face_dir :: proc(f: ^sim.Fighter) -> Vec2f {
	return norm2({to_f32(f.face.x), to_f32(f.face.z)})
}

// Old graybox body (F3): cylinder + two spheres. Kept as a fallback next to the rig.
@(private)
draw_capsule_body :: proc(f: ^sim.Fighter, p: Vec2f, y: f32, col: Vec3) {
	r :: FIGHTER_RADIUS
	scale: f32 = f.state == .Crouch || f.state == .Crouch_Block || f.state == .Crouch_Walk || f.state == .Crouch_Dash || f.state == .Bt_Crouch ? CROUCH_SCALE : (f.state == .Rising ? RISING_SCALE : 1)
	if sim.is_knockdown_state(f.state) {
		scale = 0.25 // capsule fallback: just a squashed body (the rig shows the real pose)
	}
	body_lo := Vec3{p.x, y + r, p.y}
	body_hi := Vec3{p.x, y + FIGHTER_HEIGHT * scale - r, p.y}
	draw_cylinder(body_lo, body_hi.y - body_lo.y, r, col)
	draw_sphere(body_lo, r, col)
	draw_sphere(body_hi, r, col)
	face := face_dir(f)
	nub := Vec3{p.x + face.x * (r + 0.05), y + 1.2 * scale, p.y + face.y * (r + 0.05)}
	draw_sphere(nub, 0.1, {1, 1, 0.7})
}

// Shadow blob (stays on the ground under the fighter) + ground facing arrow.
@(private)
draw_fighter_ground :: proc(f: ^sim.Fighter, p: Vec2f) {
	draw_disc({p.x, 0.02, p.y}, 0.5, {0, 0, 0}, 0.4)
	face := face_dir(f)
	side := Vec2f{-face.y, face.x}
	tip := Vec3{p.x + face.x * 0.85, 0.03, p.y + face.y * 0.85}
	l := Vec3{p.x + face.x * 0.55 + side.x * 0.15, 0.03, p.y + face.y * 0.55 + side.y * 0.15}
	rr := Vec3{p.x + face.x * 0.55 - side.x * 0.15, 0.03, p.y + face.y * 0.55 - side.y * 0.15}
	sgl.begin_triangles()
	vtx(tip, {1, 1, 0.7});vtx(l, {1, 1, 0.7});vtx(rr, {1, 1, 0.7})
	sgl.end()
}

// Prism between two points (sim space), shaded like the other solids.
@(private)
draw_bone :: proc(a, b: Vec3, r: f32, col: Vec3) {
	d := b - a
	l := linalg.length(d)
	if l < 1e-5 {return}
	ax := d / l
	ref := abs(ax.y) < 0.9 ? Vec3{0, 1, 0} : Vec3{1, 0, 0}
	u := linalg.normalize(linalg.cross(ax, ref))
	v := linalg.cross(ax, u)
	SEG :: 8
	sgl.begin_triangles()
	for i in 0 ..< SEG {
		a0 := f32(i) / SEG * 2 * math.PI
		a1 := f32(i + 1) / SEG * 2 * math.PI
		n0 := u * math.cos(a0) + v * math.sin(a0)
		n1 := u * math.cos(a1) + v * math.sin(a1)
		c0, c1 := shade(n0, col), shade(n1, col)
		p0, p1 := a + n0 * r, a + n1 * r
		q0, q1 := b + n0 * r, b + n1 * r
		vtx(p0, c0);vtx(p1, c1);vtx(q1, c1)
		vtx(p0, c0);vtx(q1, c1);vtx(q0, c0)
	}
	sgl.end()
}

@(private)
shift_pose :: proc(p: ^anim.Pose, d: Vec3) {
	p.pelvis += d
	p.chest += d
	p.neck += d
	p.head += d
	for s in anim.Side {
		p.shoulder[s] += d
		p.elbow[s] += d
		p.hand[s] += d
		p.hip[s] += d
		p.knee[s] += d
		p.foot[s] += d
	}
}

STRIKE_COLOR :: Vec3{1.0, 0.85, 0.2}

// Procedural humanoid (ADR 0008). Left limbs are darker than right limbs; hands / feet are bright
// spheres, a striking limb glows yellow, the yellow nub on the head shows the facing.
@(private)
draw_rig :: proc(f: ^sim.Fighter, pose: ^anim.Pose, col: Vec3) {
	fd := face_dir(f)
	fwd := Vec3{fd.x, 0, fd.y}
	body := col * 0.85
	side_col := [anim.Side]Vec3{.L = col * 0.55, .R = col}
	white :: Vec3{1, 1, 1}
	draw_bone(pose.pelvis, pose.chest, 0.09, body)
	draw_bone(pose.chest, pose.neck, 0.04, body)
	draw_bone(pose.hip[.L], pose.hip[.R], 0.07, body)
	draw_bone(pose.shoulder[.L], pose.shoulder[.R], 0.05, body)
	draw_sphere(pose.head, anim.HEAD_RADIUS, col * 1.1)
	draw_sphere(pose.head + fwd * 0.10 + Vec3{0, 0.01, 0}, 0.03, {1, 1, 0.7}) // nose: facing
	for s in anim.Side {
		c := side_col[s]
		draw_bone(pose.shoulder[s], pose.elbow[s], 0.035, c)
		draw_bone(pose.elbow[s], pose.hand[s], 0.03, c)
		draw_sphere(pose.elbow[s], 0.035, c)
		draw_bone(pose.hip[s], pose.knee[s], 0.065, c)
		draw_bone(pose.knee[s], pose.foot[s], 0.05, c)
		draw_sphere(pose.knee[s], 0.05, c)
		hand_striking := pose.striking[s == .L ? .Hand_L : .Hand_R]
		foot_striking := pose.striking[s == .L ? .Foot_L : .Foot_R]
		draw_sphere(pose.hand[s], 0.055, hand_striking ? STRIKE_COLOR : c * 0.5 + white * 0.5)
		toe := pose.foot[s] + fwd * 0.13
		draw_bone(pose.foot[s], toe, 0.04, foot_striking ? STRIKE_COLOR : c * 0.6 + white * 0.4)
		draw_sphere(pose.foot[s], 0.045, foot_striking ? STRIKE_COLOR : c * 0.6 + white * 0.4)
	}
}

// ---- foot trail (F4): last TRAIL_LEN sim ticks of each foot, from a render-side ring of poses ----
TRAIL_LEN :: 60

Trail :: struct {
	pts:        [2][anim.Side][TRAIL_LEN]Vec3, // [fighter][foot][age 0 = newest]
	planted:    [2][anim.Side][TRAIL_LEN]bool,
	n:          int,
	last_frame: u32,
	started:    bool,
}

@(private)
trail: Trail

// Render-side pose smoothing (ADR 0020): one Blender per fighter, keyed by the sim frame counter, never fed back into the sim.
blenders: [2]anim.Blender

// Call once per render frame; it only records when the sim frame advanced (or restarted).
@(private)
trail_record :: proc(state: ^sim.Game_State, poses: ^[2]anim.Pose) {
	if trail.started && state.frame == trail.last_frame {return}
	if !trail.started || state.frame < trail.last_frame {
		trail.n = 0
	}
	trail.started = true
	trail.last_frame = state.frame
	for i in 0 ..< 2 {
		for s in anim.Side {
			for k := TRAIL_LEN - 1; k > 0; k -= 1 {
				trail.pts[i][s][k] = trail.pts[i][s][k - 1]
				trail.planted[i][s][k] = trail.planted[i][s][k - 1]
			}
			trail.pts[i][s][0] = poses[i].foot[s]
			trail.planted[i][s][0] = poses[i].planted[s]
		}
	}
	trail.n = min(trail.n + 1, TRAIL_LEN)
}

@(private)
draw_trail :: proc() {
	sgl.point_size(5)
	sgl.begin_points()
	for i in 0 ..< 2 {
		for s in anim.Side {
			c := FIGHTER_COLORS[i] * (s == .L ? f32(0.7) : 1.3)
			for k in 0 ..< trail.n {
				a := 1 - f32(k) / TRAIL_LEN
				col := trail.planted[i][s][k] ? Vec3{1, 1, 1} * 0.5 + c * 0.5 : c
				vtxa(trail.pts[i][s][k], col, a)
			}
		}
	}
	sgl.end()
}

@(private)
lerp2 :: proc(a, b: Vec2f, t: f32) -> Vec2f {
	return a + (b - a) * t
}

// ---- combat visuals (read-only views of the sim's Fighter combat fields) ----
LEVEL_NAMES := [4]string{"HIGH", "MID", "LOW", "ABS"}
FLASH_FRAMES :: 45 // how long the last-attack result stays on screen (sim frames)

@(private)
draw_ring :: proc(c: Vec3, r: f32, col: Vec3) {
	SEG :: 24
	sgl.begin_line_strip()
	for i in 0 ..= SEG {
		a := f32(i) / SEG * 2 * math.PI
		vtx(c + {math.cos(a) * r, 0, math.sin(a) * r}, col)
	}
	sgl.end()
}

// Wireframe vertical-banded cylinder (sim space x, z; heights y0..y1).
@(private)
draw_wire_volume :: proc(c: Vec2f, r, y0, y1: f32, col: Vec3) {
	draw_ring({c.x, y0, c.y}, r, col)
	draw_ring({c.x, y1, c.y}, r, col)
	sgl.begin_lines()
	for k in 0 ..< 4 {
		a := f32(k) / 4 * 2 * math.PI
		dx, dz := math.cos(a) * r, math.sin(a) * r
		vtx({c.x + dx, y0, c.y + dz}, col)
		vtx({c.x + dx, y1, c.y + dz}, col)
	}
	sgl.end()
}

// F1: hurt volumes (green; light blue while a block stance is active) and live hit volumes (red).
@(private)
draw_volumes :: proc(state: ^sim.Game_State) {
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		hc, hr, hy0, hy1 := sim.hurt_volume(f)
		col := Vec3{0.2, 1.0, 0.3}
		if sim.guard_kind(f) != .None {
			col = {0.3, 0.8, 1.0}
		}
		draw_wire_volume({to_f32(hc.x), to_f32(hc.z)}, to_f32(hr), to_f32(hy0), to_f32(hy1), col)
		if c, r, y0, y1, ok := sim.attack_volume(f); ok {
			draw_wire_volume({to_f32(c.x), to_f32(c.z)}, to_f32(r), to_f32(y0), to_f32(y1), {1.0, 0.2, 0.2})
		}
	}
}

// Per-fighter result flash at the top: HIT / BLOCKED / WHIFF + level.
@(private)
draw_flashes :: proc(state: ^sim.Game_State) {
	cols := int(sapp.widthf() / sapp.dpi_scale() / 8)
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		c := FIGHTER_COLORS[i] * 255
		sdtx.color3b(u8(c.x), u8(c.y), u8(c.z))
		age := int(f.hist_n - f.out_frame)
		if f.out_kind == 0 || age > FLASH_FRAMES {continue}
		lvl := LEVEL_NAMES[clamp(f.out_level, 0, 3)]
		sdtx.pos(i == 0 ? f32(cols) / 2 - 26 : f32(cols) / 2 + 6, 5)
		switch sim.Hit_Kind(f.out_kind) {
		case .Hit:
			sdtx.color3b(255, 90, 70)
			sdtx.printf("HIT %s", lvl)
		case .Blocked:
			sdtx.color3b(90, 220, 255)
			sdtx.printf("BLOCKED %s", lvl)
		case .Whiff:
			sdtx.color3b(170, 170, 170)
			sdtx.printf("WHIFF %s", lvl)
		case .None:
		}
	}
}

DEBUG_LOG_LEN :: 10

Transition :: struct {
	frame: u32,
	who:   int, // 0 = P1, 1 = P2
	from:  sim.Fighter_State,
	to:    sim.Fighter_State,
	cancel: i32, // 1 + sim.CANCEL_TABLE index if this transition was a cancel (0 = no)
}

// The last wake move a fighter started (a transition out of the lying / bounce states): the input ring at that tick.
Wake_Read :: struct {
	valid: bool,
	frame: u32,
	from:  sim.Fighter_State,
	to:    sim.Fighter_State,
	hist:  [sim.HIST_LEN]u16, // oldest first
}

// F1 debug overlay data. Owned by main; filled each sim tick; render only reads it.
Rec_Mode :: enum u8 {
	Off,
	Recording,
	Playing,
}

// Record / replay status line (main fills it every render frame; ADR 0016).
Rec_Status :: struct {
	mode:   Rec_Mode,
	frames: u32, // frames recorded so far / frame being played
	total:  u32, // recording length
	cmds:   int,
}

Debug :: struct {
	rec:    Rec_Status,
	show:   bool,
	capsules: bool, // F3: draw the old capsule bodies instead of the procedural rig
	trail: bool, // F4: foot trail (last 60 sim ticks of each foot)
	shift: bool, // Shift held: the debug keys 2-5 target P2 instead of P1 (set by main, shown in F1)
	labels: bool, // F5: on-screen state label above each fighter (default ON, set by main)
	wake:  [2]Wake_Read, // the last wake input each fighter acted on (F1)
	low_latency: bool, // F2: draw the latest sim state (alpha = 1) instead of lerping prev -> current
	pace:   pace.Stats, // frame pacing readout (filled by main every render frame)
	inputs: [2]sim.Input, // raw input bits of the last sim tick
	log:    [DEBUG_LOG_LEN]Transition, // oldest first
	count:  int,
}

// Diff the fighters' states before/after one tick and append transitions (scrolling log).
debug_record :: proc(d: ^Debug, prev, cur: ^sim.Game_State, inputs: [2]sim.Input) {
	d.inputs = inputs
	for i in 0 ..< 2 {
		a, b := prev.fighters[i].state, cur.fighters[i].state
		// A cancel can re-enter the same state kind (e.g. Sidestep restart), so it counts as an event too.
		cancelled := cur.fighters[i].last_cancel != 0 && cur.fighters[i].cancel_n == cur.fighters[i].hist_n
		if a == b && !cancelled {continue}
		if a != b && (sim.is_grounded_state(a) || a == .Kd_Bounce) {
			w := Wake_Read{valid = true, frame = cur.frame, from = a, to = b}
			for k in 0 ..< sim.HIST_LEN {
				w.hist[k] = transmute(u16)sim.hist_input(&cur.fighters[i], sim.HIST_LEN - 1 - k)
			}
			d.wake[i] = w
		}
		if d.count == DEBUG_LOG_LEN {
			for k in 1 ..< DEBUG_LOG_LEN {
				d.log[k - 1] = d.log[k]
			}
			d.count -= 1
		}
		d.log[d.count] = {cur.frame, i, a, b, cancelled ? cur.fighters[i].last_cancel : 0}
		d.count += 1
	}
}

// Round reset (debug key 1/2/3): forget the foot trail and the transition log. The result flashes are
// drawn from sim fields, which the reset already cleared.
reset_effects :: proc(d: ^Debug) {
	trail = {}
	blenders = {}
	d.count = 0
	d.inputs = {}
	d.wake = {}
}

@(private)
input_letters :: proc(inp: sim.Input) -> (out: [8]u8) {
	letters := [sim.Button]u8 {
		.Up = 'U', .Down = 'D', .Left = 'L', .Right = 'R',
		.B1 = '1', .B2 = '2', .B3 = '3', .B4 = '4',
	}
	for b in sim.Button {
		out[int(b)] = b in inp ? letters[b] : '.'
	}
	return
}

@(private)
hex_digit :: proc(v: u8) -> u8 {
	return v < 10 ? '0' + v : 'A' + (v - 10)
}

@(private)
draw_debug :: proc(state: ^sim.Game_State, d: ^Debug) {
	sdtx.color3b(255, 220, 120)
	sdtx.puts("\n[F1 debug]\n")
	{
		zero, multi := pace.judder(&d.pace)
		sdtx.printf(
			"pacing: dt %.1f ms  max/120f %.1f ms  ticks this frame %d  0-tick %d  multi-tick %d (last 120f)  clamped %d (total)\n",
			d.pace.last_dt * 1000,
			pace.max_dt(&d.pace) * 1000,
			pace.last_ticks(&d.pace),
			zero,
			multi,
			d.pace.clamped,
		)
	}
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		letters := input_letters(d.inputs[i])
		sdtx.printf(
			"P%d in %s  st=%v sf=%d  tap=%d/%d hold=%d down=%d pj=%d wr=%d side=%d\n",
			i + 1,
			string(letters[:]),
			f.state,
			f.state_frame,
			f.tap_dir,
			f.tap_timer,
			f.hold_age,
			f.down_held,
			f.prejump_len,
			f.wr_grace_frames,
			f.side_dir,
		)
	}
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		sdtx.printf(
			"P%d atk=%d hit=%d stun=%d/%d stance=%d push=%.2f last: %v %v age %d  guard=%v\n",
			i + 1,
			f.atk,
			f.has_hit,
			f.state_frame,
			f.stun_len,
			f.block_stance,
			to_f32(f.push_left),
			sim.Hit_Kind(f.out_kind),
			sim.Hit_Level(clamp(f.out_level, 0, 3)),
			f.hist_n - f.out_frame,
			sim.guard_kind(f),
		)
	}
	for i in 0 ..< 2 {
		pose := anim.blend_pose(&blenders[i], &state.fighters[i], i, state.frame)
		yn :: proc(b: bool) -> string {return b ? "YES" : "-"}
		pl :: proc(b: bool) -> string {return b ? "planted" : "air"}
		sdtx.printf(
			"P%d feet: L %s R %s  stride phase %.2f%s  striking: L-hand %s R-hand %s L-foot %s R-foot %s\n",
			i + 1,
			pl(pose.planted[.L]),
			pl(pose.planted[.R]),
			pose.phase,
			pose.gait ? "" : " (no gait)",
			yn(pose.striking[.Hand_L]),
			yn(pose.striking[.Hand_R]),
			yn(pose.striking[.Foot_L]),
			yn(pose.striking[.Foot_R]),
		)
	}
	sdtx.puts("wireframes: green = hurt volume (0.3 m tall when grounded), light blue = guarding, red = live hit volume\n")
	sdtx.printf(
		"debug keys: 1 reset | 2 FDFA | 3 FUFT | 4 FUFA (face up, head toward opp.) | 5 FDFT (face down, head away)   target: %s (Shift = P2)\n",
		d.shift ? "P2" : "P1",
	)
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		if sim.is_knockdown_state(f.state) {
			sdtx.printf("P%d knockdown: %v -> %v  y=%.2f  frame %d\n", i + 1, f.state, sim.kd_orientation(f), to_f32(f.y), f.state_frame)
		}
	}
	for i in 0 ..< 2 {
		w := d.wake[i]
		if !w.valid {continue}
		dirs, btns: [sim.HIST_LEN]u8
		for k in 0 ..< sim.HIST_LEN {
			dirs[k] = hex_digit(u8(w.hist[k]) & 0xF)
			btns[k] = hex_digit(u8(w.hist[k] >> 4))
		}
		sdtx.color3b(255, 230, 140)
		sdtx.printf("P%d last wake input @%d: %v -> %v   d=%s b=%s\n", i + 1, w.frame, w.from, w.to, string(dirs[:]), string(btns[:]))
	}
	// Input ring strip, oldest -> newest (16 frames): hex nibble of dirs U1 D2 L4 R8, then buttons 1234.
	sdtx.color3b(160, 220, 160)
	for i in 0 ..< 2 {
		dirs, btns: [sim.HIST_LEN]u8
		for k in 0 ..< sim.HIST_LEN {
			bits := u8(transmute(u16)sim.hist_input(&state.fighters[i], sim.HIST_LEN - 1 - k))
			dirs[k] = hex_digit(bits & 0xF)
			btns[k] = hex_digit(bits >> 4)
		}
		cancel := state.fighters[i].last_cancel
		rows := sim.CANCEL_TABLE
		name := cancel != 0 ? rows[cancel - 1].name : "-"
		sdtx.printf("P%d buf d=%s b=%s last cancel: %s\n", i + 1, string(dirs[:]), string(btns[:]), name)
	}
	sdtx.color3b(200, 200, 200)
	sdtx.puts("transitions (frame who from -> to):\n")
	for k in 0 ..< d.count {
		e := d.log[k]
		if e.cancel != 0 {
			rows := sim.CANCEL_TABLE
			sdtx.printf("  %5d P%d %v -> %v  CANCEL %s\n", e.frame, e.who + 1, e.from, e.to, rows[e.cancel - 1].name)
		} else {
			sdtx.printf("  %5d P%d %v -> %v\n", e.frame, e.who + 1, e.from, e.to)
		}
	}
}

draw :: proc(state: ^sim.Game_State, prev: ^sim.Game_State, alpha_in: f32, dbg: ^Debug) {
	// LOW LATENCY: fighters are drawn from the latest sim state, never from a blend with the previous tick.
	alpha := dbg.low_latency ? f32(1) : alpha_in
	w, h := sapp.widthf(), sapp.heightf()
	dt := f32(sapp.frame_duration())
	if dt > 0 {
		fps_smooth += (1 / dt - fps_smooth) * min(dt * 2, 1)
	}

	pos: [2]Vec2f
	ys: [2]f32
	for i in 0 ..< 2 {
		pos[i] = lerp2(sim_pos(&prev.fighters[i]), sim_pos(&state.fighters[i]), alpha)
		y0, y1 := to_f32(prev.fighters[i].y), to_f32(state.fighters[i].y)
		ys[i] = y0 + (y1 - y0) * alpha
	}
	mid := (pos[0] + pos[1]) * 0.5
	sep := pos[1] - pos[0]
	sep_len := math.sqrt(sep.x * sep.x + sep.y * sep.y)

	// camera: right axis = P1.face (smoothed), into-screen = perp(right)
	// Guarded: a near-180 deg flip makes the lerp pass through ~0, so fall back
	// to the current facing instead of an arbitrary axis.
	// ADR 0011: facing no longer tracks the opponent, so the camera follows the LINE between the fighters.
	target_right := norm2(sep, cam.ready ? cam.right : Vec2f{1, 0})
	target_dist := clamp(4.5 + sep_len * 0.9, 6, 15)
	if !cam.ready {
		cam = {target_right, target_dist, true}
	} else {
		k := 1 - math.exp(-dt * CAM_SMOOTH)
		cam.right = norm2(lerp2(cam.right, target_right, k), target_right)
		cam.dist += (target_dist - cam.dist) * k
	}
	fwd := Vec2f{-cam.right.y, cam.right.x} // perp, into screen
	eye_h := 1.6 + cam.dist * 0.22
	eye := Vec3{mid.x - fwd.x * cam.dist, eye_h, mid.y - fwd.y * cam.dist}
	look := Vec3{mid.x, 0.9, mid.y}

	sg.begin_pass(
		{
			action = {
				colors = {0 = {load_action = .CLEAR, clear_value = {0.07, 0.08, 0.1, 1}}},
				depth = {load_action = .CLEAR, clear_value = 1},
			},
			swapchain = sglue.swapchain(),
		},
	)

	sgl.defaults()
	sgl.viewportf(0, 0, w, h, true)
	sgl.matrix_mode_projection()
	sgl.perspective(CAM_FOV, w / max(h, 1), 0.1, 100)
	sgl.matrix_mode_modelview()
	sgl.lookat(eye.x, eye.y, -eye.z, look.x, look.y, -look.z, 0, 1, 0)

	draw_ground()
	poses: [2]anim.Pose
	for i in 0 ..< 2 {
		poses[i] = anim.blend_pose(&blenders[i], &state.fighters[i], i, state.frame)
	}
	trail_record(state, &poses)
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		draw_fighter_ground(f, pos[i])
		col := state_tint(f, FIGHTER_COLORS[i])
		if dbg.capsules {
			draw_capsule_body(f, pos[i], ys[i], col)
		} else {
			// pose is a pure function of sim state; the lerp offset only moves it for SMOOTH mode
			p := poses[i]
			shift_pose(&p, {pos[i].x - to_f32(f.pos.x), ys[i] - to_f32(f.y), pos[i].y - to_f32(f.pos.z)})
			draw_rig(f, &p, col)
		}
	}
	if dbg.trail {
		draw_trail()
	}
	if dbg.show {
		draw_volumes(state)
	}
	sgl.draw()

	draw_hud(state, sep_len, dbg)
	if dbg.labels {
		heads: [2]Vec3
		for i in 0 ..< 2 {
			heads[i] = {poses[i].head.x, poses[i].head.y + 0.35, poses[i].head.z}
			heads[i] += {pos[i].x - to_f32(state.fighters[i].pos.x), ys[i] - to_f32(state.fighters[i].y), pos[i].y - to_f32(state.fighters[i].pos.z)}
		}
		draw_labels(state, heads, eye, look, w, h)
	}
	sdtx.draw()

	sg.end_pass()
	sg.commit()
}

// World point (sim coords: x, y, z; the view negates z) -> text cell (col, row) of the sdtx canvas. false = behind the camera.
@(private)
project_to_cell :: proc(p: Vec3, eye, look: Vec3, w, h: f32) -> (col, row: f32, ok: bool) {
	e := Vec3{eye.x, eye.y, -eye.z}
	l := Vec3{look.x, look.y, -look.z}
	q := Vec3{p.x, p.y, -p.z}
	fwd := linalg.normalize(l - e)
	right := linalg.normalize(linalg.cross(fwd, Vec3{0, 1, 0})) // same as sgl.lookat
	up := linalg.cross(right, fwd)
	v := q - e
	zc := v.x * fwd.x + v.y * fwd.y + v.z * fwd.z
	if zc < 0.2 {return}
	xc := v.x * right.x + v.y * right.y + v.z * right.z
	yc := v.x * up.x + v.y * up.y + v.z * up.z
	th := f32(math.tan(CAM_FOV * 0.5))
	nx := xc / (zc * th * (w / max(h, 1)))
	ny := yc / (zc * th)
	s := sapp.dpi_scale()
	col = (nx + 1) * 0.5 * (w / s) / 8
	row = (1 - ny) * 0.5 * (h / s) / 8
	ok = true
	return
}

// F5: the Fighter_State name and a short note above each fighter, so the user can tell which animation fired.
@(private)
draw_labels :: proc(state: ^sim.Game_State, heads: [2]Vec3, eye, look: Vec3, w, h: f32) {
	s := sapp.dpi_scale()
	sdtx.canvas(w / s, h / s)
	sdtx.origin(0, 0)
	sdtx.home()
	for i in 0 ..< 2 {
		col, row, ok := project_to_cell(heads[i], eye, look, w, h)
		if !ok {continue}
		f := &state.fighters[i]
		c := FIGHTER_COLORS[i] * 255
		buf: [64]u8
		name := fmt.bprintf(buf[:], "P%d %v t=%d", i + 1, f.state, f.state_frame)
		note := anim.state_note(f)
		sdtx.color3b(u8(c.x), u8(c.y), u8(c.z))
		sdtx.pos(max(col - f32(len(name)) * 0.5, 0), max(row - 1, 0))
		sdtx.printf("%.*s", i32(len(name)), raw_data(name))
		if len(note) > 0 {
			sdtx.color3b(255, 240, 160)
			sdtx.pos(max(col - f32(len(note)) * 0.5, 0), max(row, 0))
			sdtx.printf("%.*s", i32(len(note)), raw_data(note))
		}
	}
}

@(private)
draw_hud :: proc(state: ^sim.Game_State, sep: f32, dbg: ^Debug) {
	s := sapp.dpi_scale()
	sdtx.canvas(sapp.widthf() / s, sapp.heightf() / s)
	sdtx.origin(1, 1)
	sdtx.home()
	draw_flashes(state)
	sdtx.origin(1, 10)
	sdtx.home()

	switch dbg.rec.mode {
	case .Off:
	case .Recording:
		sdtx.color3b(255, 90, 90)
		sdtx.printf("REC  frame %d  commands %d   (F6 stop + save)\n", dbg.rec.frames, dbg.rec.cmds)
	case .Playing:
		sdtx.color3b(120, 200, 255)
		sdtx.printf("PLAY frame %d / %d   (F7 stop)\n", dbg.rec.frames, dbg.rec.total)
	}
	sdtx.color3b(255, 255, 255)
	sdtx.printf("frame %d   hash %016x   fps %.0f\n", state.frame, sim.state_hash(state), fps_smooth)
	sdtx.printf("distance %.2f\n\n", sep)
	for i in 0 ..< 2 {
		f := &state.fighters[i]
		c := FIGHTER_COLORS[i] * 255
		sdtx.color3b(u8(c.x), u8(c.y), u8(c.z))
		sdtx.printf(
			"P%d %-9v t=%-3d pos (%6.2f, %6.2f) y %5.2f\n",
			i + 1,
			f.state,
			f.state_frame,
			to_f32(f.pos.x),
			to_f32(f.pos.z),
			to_f32(f.y),
		)
	}
	sdtx.color3b(170, 170, 170)
	sdtx.puts("\nP1: WASD move, U I J K = 1 2 3 4   P2: arrows, numpad 7 8 4 5 = 1 2 3 4   Esc quits\n")
	sdtx.puts("1 = HIGH jab, 2 = MID, 3 = LOW, 4 = ABSOLUTE (unblockable, slow). Block: hold BACK (stand) / DOWN+BACK (low)\n")
	sdtx.puts("Up = jump (+fwd/back = u/f u/b), Down = crouch, 2x fwd/back = dash/backdash\n")
	sdtx.puts("2x Up/Down = sidestep, hold after = sidewalk   F1 debug  F2 view mode  F3 capsules/rig  F4 foot trail  F5 state labels  F6 record  F7 replay\n")
	sdtx.puts("TEST KEYS (number row): 1 reset  2 fall FDFA  3 fall FUFT  4 fall FUFA  5 fall FDFT   target P1, hold Shift = P2\n")
	sdtx.puts("GETTING UP (lying): u stand  u,u side roll  d crouch-rise  f / b hold roll  1 side roll  d+1 / d,d other side  b,b backdash\n")
	sdtx.puts("                    3 low kick  4 mid kick  d+3/d+4 toe kick  b/f+3+4 spring kick   TECH (landing): 1 2 / 3 4 / b\n")
	if dbg.low_latency {
		sdtx.color3b(120, 255, 160)
		sdtx.puts("view: LOW LATENCY (latest sim state, no interpolation)\n")
	} else {
		sdtx.color3b(255, 200, 120)
		sdtx.puts("view: SMOOTH (interpolated, up to 1 tick behind)\n")
	}
	if dbg.show {
		draw_debug(state, dbg)
	}
}
