// Frame pacing statistics for the main loop (render/debug data only; never touches the sim).
// Pure and allocation free so it can be unit tested without sokol. See docs/systems/render.md.
package pace

WINDOW :: 120 // frames kept for the rolling max / judder counts

Stats :: struct {
	dts:     [WINDOW]f32, // last WINDOW frame dts in seconds (ring)
	ticks:   [WINDOW]u8, // sim ticks run on each of those frames (ring, saturates at 255)
	n:       int, // frames recorded in total
	last_dt: f64, // most recent frame dt (seconds, after the clamp)
	clamped: int, // total frames whose raw dt exceeded the clamp
}

// Call once per render frame. `dt` = the dt that was added to the accumulator (already clamped),
// `ticks` = sim ticks run this frame, `was_clamped` = raw dt exceeded MAX_FRAME_DT.
record :: proc "contextless" (p: ^Stats, dt: f64, ticks: int, was_clamped: bool) {
	i := p.n % WINDOW
	p.dts[i] = f32(dt)
	p.ticks[i] = u8(clamp(ticks, 0, 255))
	p.n += 1
	p.last_dt = dt
	if was_clamped {
		p.clamped += 1
	}
}

@(private)
filled :: proc "contextless" (p: ^Stats) -> int {
	return min(p.n, WINDOW)
}

// Largest dt among the last WINDOW frames (seconds).
max_dt :: proc "contextless" (p: ^Stats) -> f64 {
	m: f32
	for k in 0 ..< filled(p) {
		m = max(m, p.dts[k])
	}
	return f64(m)
}

// Judder frames in the window: frames that ran 0 ticks or more than 1 tick.
judder :: proc "contextless" (p: ^Stats) -> (zero, multi: int) {
	for k in 0 ..< filled(p) {
		switch {
		case p.ticks[k] == 0:
			zero += 1
		case p.ticks[k] > 1:
			multi += 1
		}
	}
	return
}

last_ticks :: proc "contextless" (p: ^Stats) -> int {
	if p.n == 0 {return 0}
	return int(p.ticks[(p.n - 1) % WINDOW])
}
