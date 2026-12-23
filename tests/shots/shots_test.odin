package shots_tests

import "core:math"
import "core:testing"
import "game:shots"

@(test)
test_png_roundtrip_and_structure :: proc(t: ^testing.T) {
	w, h := 37, 21
	rgb := make([]u8, w * h * 3)
	defer delete(rgb)
	for i in 0 ..< len(rgb) {rgb[i] = u8(i * 7 + i / 5)}
	data := shots.png_encode(w, h, rgb)
	defer delete(data)
	testing.expect_value(t, data[0], 0x89)
	testing.expect_value(t, string(data[1:4]), "PNG")
	testing.expect_value(t, int(shots.be32(data[16:])), w)
	testing.expect_value(t, int(shots.be32(data[20:])), h)
	// IHDR crc stored at 29..33 covers "IHDR" + 13 bytes
	testing.expect_value(t, shots.be32(data[29:]), shots.crc32(data[12:29]))
	dw, dh, out, err := shots.png_decode(data)
	defer delete(out)
	testing.expect_value(t, err, shots.Png_Error.None)
	testing.expect_value(t, dw, w)
	testing.expect_value(t, dh, h)
	same := len(out) == len(rgb)
	for i in 0 ..< min(len(out), len(rgb)) {
		if out[i] != rgb[i] {same = false}
	}
	testing.expect(t, same, "decoded pixels differ")
}

@(test)
test_png_big_image_uses_several_stored_blocks :: proc(t: ^testing.T) {
	w, h := 300, 120 // 108 KB raw: two stored blocks
	rgb := make([]u8, w * h * 3)
	defer delete(rgb)
	rgb[len(rgb) - 1] = 200
	data := shots.png_encode(w, h, rgb)
	defer delete(data)
	_, _, out, err := shots.png_decode(data)
	defer delete(out)
	testing.expect_value(t, err, shots.Png_Error.None)
	testing.expect_value(t, out[len(out) - 1], 200)
}

@(test)
test_png_detects_corruption :: proc(t: ^testing.T) {
	rgb := make([]u8, 4 * 4 * 3)
	defer delete(rgb)
	data := shots.png_encode(4, 4, rgb)
	defer delete(data)
	data[40] ~= 0xFF // inside IDAT
	_, _, out, err := shots.png_decode(data)
	defer delete(out)
	testing.expect_value(t, err, shots.Png_Error.Bad_Chunk)
	data[0] = 0
	_, _, _, err2 := shots.png_decode(data)
	testing.expect_value(t, err2, shots.Png_Error.Bad_Signature)
}

@(test)
test_crc_and_adler_known_values :: proc(t: ^testing.T) {
	s := "123456789"
	testing.expect_value(t, shots.crc32(transmute([]u8)s), 0xCBF43926)
	testing.expect_value(t, shots.adler32(transmute([]u8)string("Wikipedia")), 0x11E60398)
}

@(test)
test_layout_panel_math :: proc(t: ^testing.T) {
	l := shots.layout_for(12, 0, 360, 300)
	testing.expect_value(t, l.cols, 6) // 2400 / 360
	testing.expect_value(t, l.rows, 2)
	testing.expect_value(t, l.w, 2160)
	testing.expect_value(t, l.h, 600)
	l2 := shots.layout_for(3, 0, 360, 300) // fewer panels than columns
	testing.expect_value(t, l2.cols, 3)
	testing.expect_value(t, l2.rows, 1)
	l3 := shots.layout_for(7, 4, 720, 600)
	testing.expect_value(t, l3.w, 2880)
	testing.expect_value(t, l3.h, 1200)
	testing.expect_value(t, l3.rows, 2)
}

@(test)
test_sheet_dimensions_match_layout :: proc(t: ^testing.T) {
	r1, ok1 := shots.script_recording("0 f", 0, 10)
	r2, ok2 := shots.script_recording("", 1, 10)
	defer free(r1)
	defer free(r2)
	testing.expect(t, ok1 && ok2, "scripts parse")
	all := shots.capture(r1, r2, 9, 0, false)
	defer delete(all)
	panels: [dynamic]shots.Snapshot
	defer delete(panels)
	for f in 0 ..< 5 {append(&panels, all[f * 2])}
	c, lay := shots.render_sheet({scale = 1}, panels[:])
	defer shots.canvas_destroy(&c)
	testing.expect_value(t, c.w, 5 * shots.PANEL_W)
	testing.expect_value(t, c.h, shots.PANEL_H)
	testing.expect_value(t, lay.cols, 5)
	testing.expect_value(t, len(c.pix), c.w * c.h * 3)
	// the sim really ran: P1 walked forward in 9 frames
	testing.expect(t, all[9].fighters[0].pos.x > all[0].fighters[0].pos.x, "P1 did not move")
}

@(test)
test_projection_known_point :: proc(t: ^testing.T) {
	// side view, axis +x: world +x = screen right, +y = screen up (pitch 10 deg), centre lands on (ox, oy)
	v := shots.make_view(.Side, {1, 0}, {1, 0.9, 0}, 100, 500, 300)
	p, _ := shots.project(&v, {1, 0.9, 0})
	testing.expect(t, abs(p.x - 500) < 1e-3 && abs(p.y - 300) < 1e-3, "centre")
	p2, _ := shots.project(&v, {2, 0.9, 0})
	testing.expect(t, abs(p2.x - 600) < 1e-3 && abs(p2.y - 300) < 1e-3, "1 m right = 100 px right")
	p3, _ := shots.project(&v, {1, 1.9, 0})
	testing.expect(t, abs(p3.x - 500) < 1e-3, "straight up stays in the column")
	testing.expect(t, abs((300 - p3.y) - 100 * math.cos(f32(10 * math.PI / 180))) < 1e-2, "1 m up = cos(pitch) * 100 px")
	// top view: +z (into the screen of the side view) is screen up
	tv := shots.make_view(.Top, {1, 0}, {0, 0, 0}, 50, 100, 100)
	q, _ := shots.project(&tv, {0, 0, 1})
	testing.expect(t, abs(q.x - 100) < 1e-3 && abs(q.y - 50) < 1e-3, "top view: +z = up")
	q2, _ := shots.project(&tv, {1, 0, 0})
	testing.expect(t, abs(q2.x - 150) < 1e-3 && abs(q2.y - 100) < 1e-3, "top view: +x = right")
}

@(test)
test_presets_parse :: proc(t: ^testing.T) {
	for p in shots.PRESETS {
		r1, ok1 := shots.script_recording(p.p1, 0, 400)
		r2, ok2 := shots.script_recording(p.p2, 1, 400)
		testing.expectf(t, ok1 && ok2, "preset %s does not parse", p.name)
		free(r1)
		free(r2)
		testing.expectf(t, p.every > 0 && p.count > 0, "preset %s has no default frames", p.name)
	}
	_, found := shots.find_preset("WALK_F")
	testing.expect(t, found, "lookup is case-insensitive")
	_, missing := shots.find_preset("nope")
	testing.expect(t, !missing, "unknown name")
	rb, bad := shots.script_recording("0 zzz", 0, 10)
	free(rb)
	testing.expect(t, !bad, "bad notation is rejected")
}

@(test)
test_raster_primitives_touch_expected_pixels :: proc(t: ^testing.T) {
	c := shots.canvas_make(40, 40, {0, 0, 0})
	defer shots.canvas_destroy(&c)
	shots.capsule(&c, {10, 10}, {30, 10}, 2, {1, 1, 1})
	testing.expect_value(t, shots.pixel_at(&c, 20, 10), [3]u8{255, 255, 255})
	testing.expect_value(t, shots.pixel_at(&c, 20, 20), [3]u8{0, 0, 0})
	testing.expect_value(t, shots.pixel_at(&c, 20, 13), [3]u8{0, 0, 0})
	shots.disc(&c, {20, 30}, 4, {1, 0, 0})
	testing.expect_value(t, shots.pixel_at(&c, 20, 30), [3]u8{255, 0, 0})
	testing.expect_value(t, shots.pixel_at(&c, 20, 36), [3]u8{0, 0, 0})
	shots.ring(&c, {20, 30}, 8, 1, {0, 1, 0})
	testing.expect(t, shots.pixel_at(&c, 28, 30)[1] > 0, "ring pixel on the radius")
	testing.expect_value(t, shots.pixel_at(&c, 20, 30), [3]u8{255, 0, 0})
	// clip rectangle
	shots.canvas_set_clip(&c, 0, 0, 5, 5)
	shots.fill_rect(&c, 0, 0, 40, 40, {0, 0, 1})
	testing.expect_value(t, shots.pixel_at(&c, 2, 2), [3]u8{0, 0, 255})
	testing.expect_value(t, shots.pixel_at(&c, 6, 6), [3]u8{0, 0, 0})
	shots.canvas_clear_clip(&c)
	// text draws something inside its box, nothing far away
	c2 := shots.canvas_make(40, 12, {0, 0, 0})
	defer shots.canvas_destroy(&c2)
	end := shots.text(&c2, 1, 1, "A1", {1, 1, 1})
	testing.expect_value(t, end, 1 + 2 * 6)
	lit := 0
	for x in 0 ..< 13 {
		for y in 0 ..< 10 {
			if shots.pixel_at(&c2, x, y)[0] > 0 {lit += 1}
		}
	}
	testing.expect(t, lit > 15, "glyphs drew pixels")
	testing.expect_value(t, shots.pixel_at(&c2, 30, 5), [3]u8{0, 0, 0})
}

@(test)
test_capture_is_deterministic :: proc(t: ^testing.T) {
	r1, _ := shots.script_recording("0 f;2 n;4 f;7 n", 0, 40)
	r2, _ := shots.script_recording("", 1, 40)
	defer free(r1)
	defer free(r2)
	a := shots.capture(r1, r2, 39, 0, false)
	b := shots.capture(r1, r2, 39, 0, false)
	defer delete(a)
	defer delete(b)
	same := true
	for i in 0 ..< len(a) {
		if a[i].fighters != b[i].fighters || a[i].poses != b[i].poses {same = false}
	}
	testing.expect(t, same, "two runs differ")
	testing.expect_value(t, a[0].frame, 0)
	testing.expect_value(t, a[39].frame, 39)
}
