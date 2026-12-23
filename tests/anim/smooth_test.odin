package anim_tests

// ADR 0030: the four committed recordings (assets/recordings) played headless through game:replay + sim.step + anim.blend_pose
// (the renderer's call) must have ZERO exceedances of the anim limits of this directory (joint 0.30 m, pelvis 0.15 m, lean 0.30 rad per
// tick, planted foot slide, floor, bone length, strike reach, NaN) and of the sim sanity limits (position step, facing, arena, pushbox,
// floor). Deliberately relaxed (ADR 0032): per-class roll limits (smooth.roll_limits), Hit_Stun ticks 0..2 (0.50/0.25/0.45 eased
// impact), Skid (0.012 stances, 0.03 gaits shoved against their direction). The measurement lives in src/smooth; `make smooth` writes the ranked report.
import "core:fmt"
import "core:testing"
import "game:smooth"
import "game:sim"

@(private = "file")
SMOOTH_FILES :: [4]string{"p1_offence", "p2_offence", "mixed_session", "tour"}

@(test)
test_smooth_recordings_have_no_exceedances :: proc(t: ^testing.T) {
	for name in SMOOTH_FILES {
		r, err := smooth.analyze(fmt.tprintf("assets/recordings/%s.kkkrec", name), name)
		defer smooth.result_free(&r)
		testing.expect_value(t, err, smooth.Load_Error.None)
		testing.expect(t, len(r.ticks) > 2000, "recording too short")
		for s in r.samples {
			testing.expectf(t, !smooth.exceeds(s), "%s f%d P%d %v<-%v atk %d sf %d: %v = %v > %v %s", name, s.frame, s.who + 1, s.st, s.prev, s.atk, s.sf, s.metric, s.value, s.limit, s.note)
		}
	}
}

// Input latency: every attack that went live did so exactly `startup` ticks after its entry tick (the data), and a press on a free
// fighter reaches the entry tick at once (singles) or after the 2 f chord window (chords) - nothing else delays it.
@(test)
test_smooth_attack_startup_matches_the_data_and_free_presses_start_at_once :: proc(t: ^testing.T) {
	for name in SMOOTH_FILES {
		r, _ := smooth.analyze(fmt.tprintf("assets/recordings/%s.kkkrec", name), name)
		defer smooth.result_free(&r)
		n := 0
		for a in r.attacks {
			if a.live < 0 {continue}
			n += 1
			row := sim.attack_row(a.row)
			testing.expectf(t, a.live - a.entry + 1 == int(row.startup), "%s f%d P%d row %d: live after %d, data startup %d", name, a.entry, a.who + 1, a.row, a.live - a.entry + 1, row.startup)
			if a.prev_free && a.press >= 0 {
				testing.expectf(t, a.entry - a.press <= 2, "%s f%d P%d row %d: free fighter started %d ticks after the press", name, a.entry, a.who + 1, a.row, a.entry - a.press)
			}
		}
		testing.expectf(t, n >= 25, "%s: only %d attacks went live", name, n)
	}
}

// Chord window: gap 0..2 makes the chord (live at startup + gap after the first press), gap 3 is two separate presses; reserved pairs
// (1+3 2+4 1+4 2+3) pressed on the same tick start nothing.
@(test)
test_smooth_chord_window_and_reserved_pairs :: proc(t: ^testing.T) {
	for gap in 0 ..= 2 {
		p := smooth.probe_press(.B1, .B2, gap)
		testing.expect_value(t, p.row, i32(48))
		testing.expect_value(t, p.live - 5 + 1, 13 + gap)
		q := smooth.probe_press(.B3, .B4, gap)
		testing.expect_value(t, q.row, i32(52))
	}
	testing.expect_value(t, smooth.probe_press(.B1, .B2, 3).row, i32(1))
	for pr in ([?][2]sim.Button{{.B1, .B3}, {.B2, .B4}, {.B1, .B4}, {.B2, .B3}}) {
		p := smooth.probe_press(pr[0], pr[1], 0)
		testing.expectf(t, !p.started, "%v+%v on the same tick started a move", pr[0], pr[1])
	}
}
