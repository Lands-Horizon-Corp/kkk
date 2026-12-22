package pace_tests

import "core:testing"
import "game:pace"

@(test)
test_pace_empty_is_zero :: proc(t: ^testing.T) {
	p: pace.Stats
	z, m := pace.judder(&p)
	testing.expect_value(t, pace.max_dt(&p), 0.0)
	testing.expect_value(t, z, 0)
	testing.expect_value(t, m, 0)
	testing.expect_value(t, pace.last_ticks(&p), 0)
}

@(test)
test_pace_counts_and_window :: proc(t: ^testing.T) {
	p: pace.Stats
	pace.record(&p, 1.0 / 60, 1, false)
	pace.record(&p, 0.0, 0, false) // 0 ticks
	pace.record(&p, 0.034, 2, false) // 2 ticks
	pace.record(&p, 0.1, 6, true) // clamped hitch
	z, m := pace.judder(&p)
	testing.expect_value(t, z, 1)
	testing.expect_value(t, m, 2)
	testing.expect_value(t, p.clamped, 1)
	testing.expect_value(t, pace.last_ticks(&p), 6)
	testing.expect(t, abs(pace.max_dt(&p) - 0.1) < 1e-6)
	// the hitch scrolls out of the window after pace.WINDOW more frames; totals of the window follow
	for _ in 0 ..< pace.WINDOW {
		pace.record(&p, 1.0 / 60, 1, false)
	}
	z, m = pace.judder(&p)
	testing.expect_value(t, z, 0)
	testing.expect_value(t, m, 0)
	testing.expect(t, abs(pace.max_dt(&p) - 1.0 / 60) < 1e-6)
	testing.expect_value(t, p.clamped, 1) // the clamp count is a running total
	testing.expect_value(t, p.n, pace.WINDOW + 4)
}

@(test)
test_pace_tick_saturation :: proc(t: ^testing.T) {
	p: pace.Stats
	pace.record(&p, 0.5, 100000, true)
	pace.record(&p, 0.5, -3, false)
	testing.expect_value(t, int(p.ticks[0]), 255)
	testing.expect_value(t, int(p.ticks[1]), 0)
}
