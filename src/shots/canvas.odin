package shots

import "core:math"

Color :: [3]f32 // 0..1

// RGB8 software canvas with a clip rectangle. Every primitive is anti-aliased by distance coverage.
Canvas :: struct {
	w, h:                 int,
	pix:                  []u8,
	clip_x0, clip_y0:     int, // inclusive
	clip_x1, clip_y1:     int, // exclusive
}

canvas_make :: proc(w, h: int, bg: Color, allocator := context.allocator) -> Canvas {
	c := Canvas {
		w       = w,
		h       = h,
		pix     = make([]u8, w * h * 3, allocator),
		clip_x1 = w,
		clip_y1 = h,
	}
	for i in 0 ..< w * h {
		for k in 0 ..< 3 {
			c.pix[i * 3 + k] = to_u8(bg[k])
		}
	}
	return c
}

canvas_destroy :: proc(c: ^Canvas, allocator := context.allocator) {
	delete(c.pix, allocator)
	c^ = {}
}

canvas_set_clip :: proc(c: ^Canvas, x0, y0, x1, y1: int) {
	c.clip_x0, c.clip_y0 = max(x0, 0), max(y0, 0)
	c.clip_x1, c.clip_y1 = min(x1, c.w), min(y1, c.h)
}

canvas_clear_clip :: proc(c: ^Canvas) {
	c.clip_x0, c.clip_y0, c.clip_x1, c.clip_y1 = 0, 0, c.w, c.h
}

@(private)
to_u8 :: proc(v: f32) -> u8 {
	return u8(clamp(v, 0, 1) * 255 + 0.5)
}

pixel_at :: proc(c: ^Canvas, x, y: int) -> [3]u8 {
	i := (y * c.w + x) * 3
	return {c.pix[i], c.pix[i + 1], c.pix[i + 2]}
}

// Blend `col` over the pixel with coverage `a`.
blend :: proc(c: ^Canvas, x, y: int, col: Color, a: f32) {
	if x < c.clip_x0 || x >= c.clip_x1 || y < c.clip_y0 || y >= c.clip_y1 || a <= 0 {return}
	i := (y * c.w + x) * 3
	k := min(a, 1)
	for ch in 0 ..< 3 {
		d := f32(c.pix[i + ch])
		c.pix[i + ch] = u8(clamp(d + (col[ch] * 255 - d) * k + 0.5, 0, 255))
	}
}

fill_rect :: proc(c: ^Canvas, x0, y0, x1, y1: int, col: Color, a: f32 = 1) {
	for y in max(y0, c.clip_y0) ..< min(y1, c.clip_y1) {
		for x in max(x0, c.clip_x0) ..< min(x1, c.clip_x1) {
			blend(c, x, y, col, a)
		}
	}
}

@(private)
seg_dist :: proc(p, a, b: [2]f32) -> f32 {
	ab := b - a
	l2 := ab.x * ab.x + ab.y * ab.y
	t: f32 = l2 > 1e-9 ? clamp(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2, 0, 1) : 0
	q := a + ab * t
	return math.sqrt((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y))
}

// Filled capsule (a thick line with round caps) from a to b, radius r pixels.
capsule :: proc(c: ^Canvas, a, b: [2]f32, r: f32, col: Color, alpha: f32 = 1) {
	x0, x1 := int(math.floor(min(a.x, b.x) - r - 1)), int(math.ceil(max(a.x, b.x) + r + 1))
	y0, y1 := int(math.floor(min(a.y, b.y) - r - 1)), int(math.ceil(max(a.y, b.y) + r + 1))
	for y in max(y0, c.clip_y0) ..< min(y1, c.clip_y1) {
		for x in max(x0, c.clip_x0) ..< min(x1, c.clip_x1) {
			d := seg_dist({f32(x) + 0.5, f32(y) + 0.5}, a, b)
			blend(c, x, y, col, clamp(r + 0.5 - d, 0, 1) * alpha)
		}
	}
}

disc :: proc(c: ^Canvas, p: [2]f32, r: f32, col: Color, alpha: f32 = 1) {
	capsule(c, p, p, r, col, alpha)
}

// 1 px-ish line.
line :: proc(c: ^Canvas, a, b: [2]f32, col: Color, alpha: f32 = 1, width: f32 = 1) {
	capsule(c, a, b, width * 0.5, col, alpha)
}

ring :: proc(c: ^Canvas, p: [2]f32, r, thick: f32, col: Color, alpha: f32 = 1) {
	x0, x1 := int(math.floor(p.x - r - thick - 1)), int(math.ceil(p.x + r + thick + 1))
	y0, y1 := int(math.floor(p.y - r - thick - 1)), int(math.ceil(p.y + r + thick + 1))
	for y in max(y0, c.clip_y0) ..< min(y1, c.clip_y1) {
		for x in max(x0, c.clip_x0) ..< min(x1, c.clip_x1) {
			dx, dy := f32(x) + 0.5 - p.x, f32(y) + 0.5 - p.y
			d := math.sqrt(dx * dx + dy * dy)
			blend(c, x, y, col, clamp(thick * 0.5 + 0.5 - abs(d - r), 0, 1) * alpha)
		}
	}
}

polyline :: proc(c: ^Canvas, pts: [][2]f32, closed: bool, col: Color, alpha: f32 = 1, width: f32 = 1) {
	n := len(pts)
	for i in 0 ..< n - 1 {
		line(c, pts[i], pts[i + 1], col, alpha, width)
	}
	if closed && n > 2 {
		line(c, pts[n - 1], pts[0], col, alpha, width)
	}
}

// Filled CONVEX polygon (either winding), no anti-aliasing.
fill_convex :: proc(c: ^Canvas, pts: [][2]f32, col: Color, alpha: f32 = 1) {
	if len(pts) < 3 {return}
	lo, hi := pts[0], pts[0]
	for p in pts {
		lo = {min(lo.x, p.x), min(lo.y, p.y)}
		hi = {max(hi.x, p.x), max(hi.y, p.y)}
	}
	for y in max(int(math.floor(lo.y)), c.clip_y0) ..< min(int(math.ceil(hi.y)) + 1, c.clip_y1) {
		for x in max(int(math.floor(lo.x)), c.clip_x0) ..< min(int(math.ceil(hi.x)) + 1, c.clip_x1) {
			q := [2]f32{f32(x) + 0.5, f32(y) + 0.5}
			pos, neg := false, false
			for i in 0 ..< len(pts) {
				a, b := pts[i], pts[(i + 1) % len(pts)]
				cr := (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x)
				if cr > 0 {pos = true}
				if cr < 0 {neg = true}
			}
			if !(pos && neg) {blend(c, x, y, col, alpha)}
		}
	}
}

// Text with the 5x7 font at integer scale `k`, top-left at (x, y). Returns the x after the last glyph.
text :: proc(c: ^Canvas, x, y: int, s: string, col: Color, k: int = 1) -> int {
	cx := x
	for i in 0 ..< len(s) {
		g := glyph(s[i])
		for gx in 0 ..< FONT_W {
			for gy in 0 ..< FONT_H {
				if g[gx] & (1 << uint(gy)) != 0 {
					fill_rect(c, cx + gx * k, y + gy * k, cx + (gx + 1) * k, y + (gy + 1) * k, col)
				}
			}
		}
		cx += (FONT_W + 1) * k
	}
	return cx
}
