package shots

import "core:math"

V3 :: [3]f32 // WORLD = sim space (x, y up, z), the same as anim.Pose

View_Kind :: enum {
	Side, // along the line between the fighters (the game camera's angle, a little from above)
	Top, // straight down; screen up = into the screen of the side view (+z)
	Front, // along the line of the fighters, from behind P1
	Three, // three-quarter: yaw 35 deg, 18 deg from above
}

Cam_Mode :: enum {
	Mid, // fixed axes, the camera centre follows the midpoint of the fighters (default)
	Follow, // like the game: the axes also turn with the line between the fighters
	Fixed, // fixed axes and one fixed centre for the whole sheet (absolute travel is visible)
}

// Orthographic camera. `s` = screen right, `u` = screen up, `l` = look direction (unit vectors in world space).
View :: struct {
	s, u, l: V3,
	ppm:     f32, // pixels per metre
	center:  V3, // world point that lands on (ox, oy)
	ox, oy:  f32,
}

view_angles :: proc(kind: View_Kind) -> (yaw, pitch: f32) {
	switch kind {
	case .Side:
		return 0, 10
	case .Top:
		return 0, 90
	case .Front:
		return 90, 10
	case .Three:
		return 35, 18
	}
	return 0, 10
}

// `r` = unit axis along the line P1 -> P2 in the (x, z) plane; yaw 0 looks along perp(r) = (-r.z, r.x) (+z for r = +x).
make_view :: proc(kind: View_Kind, r: [2]f32, center: V3, ppm, ox, oy: f32) -> View {
	yaw, pitch := view_angles(kind)
	ya, pa := yaw * math.PI / 180, pitch * math.PI / 180
	fwd := [2]f32{-r.y, r.x}
	l2 := fwd * math.cos(ya) + r * math.sin(ya)
	l := V3{l2.x * math.cos(pa), -math.sin(pa), l2.y * math.cos(pa)}
	s := V3{l2.y, 0, -l2.x} // up x look
	u := V3{l.y * s.z - l.z * s.y, l.z * s.x - l.x * s.z, l.x * s.y - l.y * s.x} // look x right
	return {s = s, u = u, l = l, ppm = ppm, center = center, ox = ox, oy = oy}
}

@(private)
dot3 :: proc(a, b: V3) -> f32 {
	return a.x * b.x + a.y * b.y + a.z * b.z
}

// World point -> pixel on the canvas, and the depth along the look direction (larger = farther).
project :: proc(v: ^View, p: V3) -> (px: [2]f32, depth: f32) {
	rel := p - v.center
	return {v.ox + dot3(rel, v.s) * v.ppm, v.oy - dot3(rel, v.u) * v.ppm}, dot3(rel, v.l)
}

Layout :: struct {
	pw, ph: int, // panel size
	cols:   int,
	rows:   int,
	w, h:   int, // whole sheet
}

MAX_SHEET_W :: 2400
PANEL_W :: 360
PANEL_H :: 300

// Grid of `n` panels of pw x ph. cols = 0 picks as many as fit in MAX_SHEET_W (at most n).
layout_for :: proc(n, cols_req, pw, ph: int) -> Layout {
	cols := cols_req > 0 ? cols_req : max(MAX_SHEET_W / pw, 1)
	cols = clamp(cols, 1, max(n, 1))
	rows := (max(n, 1) + cols - 1) / cols
	return {pw = pw, ph = ph, cols = cols, rows = rows, w = cols * pw, h = rows * ph}
}
