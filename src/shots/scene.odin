package shots

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import "game:anim"
import "game:sim"

// Colours follow the game renderer (src/render/render.odin): P1 blue, P2 red, left limbs darker, striking limb yellow.
FIGHTER_COLORS := [2]Color{{0.25, 0.45, 1.0}, {1.0, 0.3, 0.25}}
STRIKE_COLOR :: Color{1.0, 0.85, 0.2}
BG_COLOR :: Color{0.07, 0.08, 0.1}
GRID_COLOR :: Color{0.22, 0.25, 0.3}
TEXT_COLOR :: Color{0.85, 0.85, 0.85}

// What one panel shows: the sim state of one frame plus the pose that was drawn from it.
Snapshot :: struct {
	frame:    int,
	fighters: [2]sim.Fighter,
	poses:    [2]anim.Pose,
}

@(private)
Prim :: struct {
	a, b:  [2]f32,
	r:     f32,
	col:   Color,
	depth: f32,
}

@(private)
Prims :: struct {
	v:  View,
	n:  int,
	ps: [160]Prim,
}

@(private)
add_bone :: proc(q: ^Prims, a, b: V3, r_m: f32, col: Color) {
	if q.n >= len(q.ps) {return}
	pa, da := project(&q.v, a)
	pb, db := project(&q.v, b)
	q.ps[q.n] = {pa, pb, max(r_m * q.v.ppm, 1.2), col, (da + db) * 0.5}
	q.n += 1
}

@(private)
add_ball :: proc(q: ^Prims, p: V3, r_m: f32, col: Color) {
	add_bone(q, p, p, r_m, col)
}

@(private)
v3 :: proc(p: [3]f32) -> V3 {
	return p
}

// Draws the two fighters of one snapshot into the panel rectangle (x0, y0, pw, ph) of the canvas.
// `v` must already be set up for this panel (centre, ppm, ox = panel centre).
draw_panel :: proc(c: ^Canvas, x0, y0, pw, ph: int, snap: ^Snapshot, v: View, volumes: bool, scale: int) {
	canvas_set_clip(c, x0, y0, x0 + pw, y0 + ph)
	defer canvas_clear_clip(c)
	fill_rect(c, x0, y0, x0 + pw, y0 + ph, BG_COLOR)
	view := v

	// ground grid: 1 m lines in world x and z around the camera centre
	R :: 8
	cx, cz := int(math.floor(view.center.x)), int(math.floor(view.center.z))
	for i in -R ..= R {
		xa, _ := project(&view, {f32(cx + i), 0, f32(cz - R)})
		xb, _ := project(&view, {f32(cx + i), 0, f32(cz + R)})
		line(c, xa, xb, GRID_COLOR, 1, 1)
		za, _ := project(&view, {f32(cx - R), 0, f32(cz + i)})
		zb, _ := project(&view, {f32(cx + R), 0, f32(cz + i)})
		line(c, za, zb, GRID_COLOR, 1, 1)
	}

	// shadow dots (ground circle of 0.3 m), drawn first
	for i in 0 ..< 2 {
		f := &snap.fighters[i]
		o := V3{fx(f.pos.x), 0, fx(f.pos.z)}
		pts: [20][2]f32
		for k in 0 ..< len(pts) {
			a := f32(k) / f32(len(pts)) * 2 * math.PI
			pts[k], _ = project(&view, o + V3{math.cos(a) * 0.3, 0, math.sin(a) * 0.3})
		}
		fill_convex(c, pts[:], {0, 0, 0}, 0.55)
	}

	// volumes (optional): hurt = green, hit = red; cylinder outlines
	if volumes {
		for i in 0 ..< 2 {
			f := &snap.fighters[i]
			hc, hr, hy0, hy1 := sim.hurt_volume(f)
			draw_cylinder(c, &view, hc, hr, hy0, hy1, {0.3, 0.9, 0.4})
			if ac, ar, ay0, ay1, ok := sim.attack_volume(f); ok {
				draw_cylinder(c, &view, ac, ar, ay0, ay1, {1.0, 0.25, 0.25})
			}
		}
	}

	// planted-foot markers on the ground (green ring) before the bodies
	for i in 0 ..< 2 {
		p := &snap.poses[i]
		for s in anim.Side {
			if p.planted[s] {
				pt, _ := project(&view, {p.foot[s].x, 0, p.foot[s].z})
				ring(c, pt, max(0.09 * view.ppm, 3), 1.5, {0.4, 1.0, 0.5}, 0.9)
			}
		}
	}

	// bodies, painter-sorted (far first)
	q := new(Prims, context.temp_allocator)
	q.v = view
	for i in 0 ..< 2 {
		p := &snap.poses[i]
		f := &snap.fighters[i]
		col := FIGHTER_COLORS[i]
		side_col := [anim.Side]Color{.L = col * 0.55, .R = col}
		white :: Color{1, 1, 1}
		body := col * 0.85
		add_bone(q, v3(p.pelvis), v3(p.chest), 0.09, body)
		add_bone(q, v3(p.chest), v3(p.neck), 0.04, body)
		add_bone(q, v3(p.hip[.L]), v3(p.hip[.R]), 0.07, body)
		add_bone(q, v3(p.shoulder[.L]), v3(p.shoulder[.R]), 0.05, body)
		add_ball(q, v3(p.head), anim.HEAD_RADIUS, col * 1.1)
		fd := [2]f32{fx(f.face.x), fx(f.face.z)}
		fwd := V3{fd.x, 0, fd.y}
		add_ball(q, v3(p.head) + fwd * 0.10 + V3{0, 0.01, 0}, 0.03, {1, 1, 0.7}) // nose = facing
		for s in anim.Side {
			cc := side_col[s]
			add_bone(q, v3(p.shoulder[s]), v3(p.elbow[s]), 0.035, cc)
			add_bone(q, v3(p.elbow[s]), v3(p.hand[s]), 0.03, cc)
			add_ball(q, v3(p.elbow[s]), 0.035, cc)
			add_bone(q, v3(p.hip[s]), v3(p.knee[s]), 0.065, cc)
			add_bone(q, v3(p.knee[s]), v3(p.foot[s]), 0.05, cc)
			add_ball(q, v3(p.knee[s]), 0.05, cc)
			hs := p.striking[s == .L ? .Hand_L : .Hand_R]
			fs := p.striking[s == .L ? .Foot_L : .Foot_R]
			add_ball(q, v3(p.hand[s]), 0.055, hs ? STRIKE_COLOR : cc * 0.5 + white * 0.5)
			fc := fs ? STRIKE_COLOR : cc * 0.6 + white * 0.4
			add_bone(q, v3(p.foot[s]), v3(p.foot[s]) + fwd * 0.13, 0.04, fc)
			add_ball(q, v3(p.foot[s]), 0.045, fc)
		}
	}
	prims := q.ps[:q.n]
	slice.sort_by(prims, proc(a, b: Prim) -> bool {return a.depth > b.depth})
	for pr in prims {
		capsule(c, pr.a, pr.b, pr.r, pr.col)
	}

	// labels
	k := max(scale, 1)
	ty := y0 + 3 * k
	text(c, x0 + 4 * k, ty, fmt.tprintf("F%d", snap.frame), {1, 1, 1}, k)
	for i in 0 ..< 2 {
		f := &snap.fighters[i]
		s := fmt.tprintf("P%d %v %d", i + 1, f.state, f.state_frame)
		if f.state == .Attack {
			s = fmt.tprintf("%s A%d", s, f.atk)
		}
		text(c, x0 + 4 * k, ty + (i + 1) * 9 * k, strings.to_upper(s, context.temp_allocator), FIGHTER_COLORS[i] * 0.5 + {0.5, 0.5, 0.5}, k)
	}
}

@(private)
draw_cylinder :: proc(c: ^Canvas, view: ^View, ctr: sim.Vec2, r, y0, y1: sim.Fixed, col: Color) {
	cx, cz, rr := fx(ctr.x), fx(ctr.z), fx(r)
	ya, yb := fx(y0), fx(y1)
	lo, hi: [24][2]f32
	for k in 0 ..< len(lo) {
		a := f32(k) / f32(len(lo)) * 2 * math.PI
		lo[k], _ = project(view, {cx + math.cos(a) * rr, ya, cz + math.sin(a) * rr})
		hi[k], _ = project(view, {cx + math.cos(a) * rr, yb, cz + math.sin(a) * rr})
	}
	polyline(c, lo[:], true, col, 0.8, 1)
	polyline(c, hi[:], true, col, 0.8, 1)
	for k := 0; k < len(lo); k += 6 {
		line(c, lo[k], hi[k], col, 0.8, 1)
	}
}
