package shots

import "core:fmt"
import "core:math"
import "core:strings"
import "game:anim"
import "game:replay"
import "game:sim"

fx :: proc(x: sim.Fixed) -> f32 {
	return f32(i32(x)) / 65536
}

// Fixed-point from a float (setup only: fighter spacing).
fixed_of :: proc(v: f32) -> sim.Fixed {
	return sim.Fixed(i32(math.round(v * 65536)))
}

// Builds a Recording from an inline script: lines separated by `;` or newlines, each `<frame> [P1|P2] <notation>`
// (the player token is optional and defaults to `player`). Empty script = neutral pad. `length` frames.
script_recording :: proc(script: string, player: int, length: u32) -> (r: ^replay.Recording, ok: bool) {
	r = new(replay.Recording)
	sb := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&sb, "kkk-rec %d\nlength %d\n", replay.FORMAT_VERSION, length)
	text, _ := strings.replace_all(script, ";", "\n", context.temp_allocator)
	lines := strings.split_lines(text, context.temp_allocator)
	for raw in lines {
		l := strings.trim_space(raw)
		if len(l) == 0 {continue}
		toks, _ := strings.fields(l, context.temp_allocator)
		if len(toks) == 2 {
			fmt.sbprintfln(&sb, "%s P%d %s", toks[0], player + 1, toks[1])
		} else {
			fmt.sbprintfln(&sb, "%s", l)
		}
	}
	ok = replay.from_text(strings.to_string(sb), r) == .None
	return
}

// Sim from init, optionally with the fighters `dist` metres apart (0 = the game's start position).
start_state :: proc(dist: f32, corner := false) -> sim.Game_State {
	g: sim.Game_State
	sim.init(&g)
	if dist > 0 {
		g.fighters[0].pos = {fixed_of(-dist / 2), 0}
		g.fighters[1].pos = {fixed_of(dist / 2), 0}
		if corner { // P2 stands against the +x arena wall (ADR 0035 corner sheets)
			g.fighters[0].pos.x += sim.ARENA_RADIUS - fixed_of(dist / 2)
			g.fighters[1].pos.x = sim.ARENA_RADIUS
		}
	}
	return g
}

// Runs the sim for frames 0 ..= last_frame (frame N = the state after N steps; frame 0 = the initial state) and returns one
// Snapshot per frame. The pose is the one the game draws (anim.blend_pose, fed every frame) unless `raw` (anim.pose_for).
// p1 supplies P1's pad, p2 supplies P2's pad (a .kkkrec file passes the same Recording twice). Read-only over sim and anim.
capture :: proc(p1, p2: ^replay.Recording, last_frame: int, dist: f32, raw: bool, corner := false) -> [dynamic]Snapshot {
	g := start_state(dist, corner)
	snaps := make([dynamic]Snapshot, 0, last_frame + 1)
	pl := [2]replay.Player{replay.player_start(p1), replay.player_start(p2)}
	bl: [2]anim.Blender
	for n in 0 ..= last_frame {
		s := Snapshot {
			frame    = n,
			fighters = g.fighters,
		}
		for i in 0 ..< 2 {
			s.poses[i] = raw ? anim.pose_for(&g.fighters[i], i) : anim.blend_pose(&bl[i], &g.fighters[i], i, g.frame)
		}
		append(&snaps, s)
		if n == last_frame {break}
		a, ok1 := replay.player_next(&pl[0])
		b, ok2 := replay.player_next(&pl[1])
		pads: [2]sim.Input
		if ok1 {pads[0] = a[0]}
		if ok2 {pads[1] = b[1]}
		sim.step(&g, pads)
	}
	return snaps
}

Sheet_Config :: struct {
	kind:    View_Kind,
	cam:     Cam_Mode,
	scale:   int, // panel size and text multiplier (1 = 360 x 300)
	cols:    int, // 0 = as many as fit in MAX_SHEET_W
	volumes: bool,
}

@(private)
sep_axis :: proc(s: ^Snapshot, fallback: [2]f32) -> (axis: [2]f32, length: f32) {
	d := [2]f32{fx(s.fighters[1].pos.x) - fx(s.fighters[0].pos.x), fx(s.fighters[1].pos.z) - fx(s.fighters[0].pos.z)}
	l := math.sqrt(d.x * d.x + d.y * d.y)
	return l > 1e-3 ? d / l : fallback, l
}

// Per-panel cameras. Axis r = P1 -> P2 at the first panel (Mid / Fixed) or per panel (Follow).
panel_views :: proc(cfg: Sheet_Config, panels: []Snapshot, lay: Layout) -> [dynamic]View {
	out := make([dynamic]View, 0, len(panels))
	r0, _ := sep_axis(&panels[0], {1, 0})
	maxsep: f32
	lo, hi := [2]f32{1e9, 1e9}, [2]f32{-1e9, -1e9}
	for &s in panels {
		for i in 0 ..< 2 {
			p := [2]f32{fx(s.fighters[i].pos.x), fx(s.fighters[i].pos.z)}
			lo = {min(lo.x, p.x), min(lo.y, p.y)}
			hi = {max(hi.x, p.x), max(hi.y, p.y)}
		}
		_, l := sep_axis(&s, {1, 0})
		maxsep = max(maxsep, l)
	}
	span := clamp(maxsep + 1.6, 3.0, 6.5)
	if cfg.cam == .Fixed {
		span = clamp(max(hi.x - lo.x, hi.y - lo.y) + 1.8, 3.0, 12.0)
	}
	ppm := f32(lay.pw) / span
	for &s in panels {
		r := r0
		if cfg.cam == .Follow {r, _ = sep_axis(&s, r0)}
		mid := [2]f32 {
			(fx(s.fighters[0].pos.x) + fx(s.fighters[1].pos.x)) * 0.5,
			(fx(s.fighters[0].pos.z) + fx(s.fighters[1].pos.z)) * 0.5,
		}
		if cfg.cam == .Fixed {mid = (lo + hi) * 0.5}
		append(&out, make_view(cfg.kind, r, V3{mid.x, 0.9, mid.y}, ppm, 0, 0))
	}
	return out
}

// Contact sheet: one panel per snapshot, row-major, in the given order.
render_sheet :: proc(cfg: Sheet_Config, panels: []Snapshot) -> (c: Canvas, lay: Layout) {
	k := max(cfg.scale, 1)
	lay = layout_for(len(panels), cfg.cols, PANEL_W * k, PANEL_H * k)
	c = canvas_make(lay.w, lay.h, BG_COLOR)
	if len(panels) == 0 {return}
	views := panel_views(cfg, panels, lay)
	defer delete(views)
	for i in 0 ..< len(panels) {
		x0, y0 := (i % lay.cols) * lay.pw, (i / lay.cols) * lay.ph
		v := views[i]
		v.ox, v.oy = f32(x0) + f32(lay.pw) * 0.5, f32(y0) + f32(lay.ph) * 0.6
		draw_panel(&c, x0, y0, lay.pw, lay.ph, &panels[i], v, cfg.volumes, k)
		line(&c, {f32(x0), f32(y0)}, {f32(x0 + lay.pw), f32(y0)}, {0.3, 0.3, 0.35}, 1, 1)
		line(&c, {f32(x0), f32(y0)}, {f32(x0), f32(y0 + lay.ph)}, {0.3, 0.3, 0.35}, 1, 1)
	}
	return
}

// Text sidecar: per panel the numbers behind the picture.
sidecar :: proc(panels: []Snapshot, title: string) -> string {
	sb := strings.builder_make()
	fmt.sbprintfln(&sb, "# %s  (%d panels; positions in metres, x right / z into screen / y up)", title, len(panels))
	pl :: proc(b: bool) -> string {return b ? "planted" : "air"}
	for &s in panels {
		fmt.sbprintfln(&sb, "frame %d", s.frame)
		for i in 0 ..< 2 {
			f := &s.fighters[i]
			p := &s.poses[i]
			fmt.sbprintfln(
				&sb,
				"  P%d %v sf=%d atk=%d pos=(%.3f, %.3f) y=%.3f face=(%.3f, %.3f) feet: L %s R %s  phase=%.2f gait=%v",
				i + 1,
				f.state,
				f.state_frame,
				f.atk,
				fx(f.pos.x),
				fx(f.pos.z),
				fx(f.y),
				fx(f.face.x),
				fx(f.face.z),
				pl(p.planted[.L]),
				pl(p.planted[.R]),
				p.phase,
				p.gait,
			)
			fmt.sbprintfln(
				&sb,
				"     striking: L-hand %v R-hand %v L-foot %v R-foot %v  hand L (%.2f %.2f %.2f) R (%.2f %.2f %.2f)  foot L (%.2f %.2f %.2f) R (%.2f %.2f %.2f)",
				p.striking[.Hand_L],
				p.striking[.Hand_R],
				p.striking[.Foot_L],
				p.striking[.Foot_R],
				p.hand[.L].x,
				p.hand[.L].y,
				p.hand[.L].z,
				p.hand[.R].x,
				p.hand[.R].y,
				p.hand[.R].z,
				p.foot[.L].x,
				p.foot[.L].y,
				p.foot[.L].z,
				p.foot[.R].x,
				p.foot[.R].y,
				p.foot[.R].z,
			)
		}
	}
	return strings.to_string(sb)
}
