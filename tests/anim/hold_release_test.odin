package anim_tests

// Regression (ADR 0032): a reserved-chord press (d+4 can still become d+3+4) is held as the previous pose for CHORD_WINDOW_FRAMES + 1
// ticks. When the press is cancelled while the body is still rising out of a crouch, the Blender used to snap from the held pose to the
// standing one in one tick (chain [crouch >6> d+4 >0> 2,1], tick 26 Attack@1 -> Neutral@8, pelvis 0.178 m). It must ease instead.
import "../combo"
import "core:testing"
import "game:sim"

@(test)
test_held_press_cancelled_during_a_crouch_rise_eases_the_pelvis :: proc(t: ^testing.T) {
	names := [?]string{"crouch", "d+4", "2", "1"}
	chain: [4]int
	for nm, i in names {
		found := false
		for f, fi in combo.FAMILIES {
			if f.name == nm {chain[i], found = fi, true}
		}
		testing.expectf(t, found, "family %s missing", nm)
	}
	gaps := [3]int{6, 0, 0}
	body := combo.build(chain[:], gaps[:], 24)
	defer delete(body)
	pads := make([dynamic]sim.Input, 4, 4 + len(body))
	defer delete(pads)
	for p in body {append(&pads, p)}
	script := make([]Seg, len(pads))
	defer delete(script)
	for p, i in pads {script[i] = {p, 1}}
	recs := run_script(script, COMBO_SETUP, true)
	defer delete(recs)
	cancelled := -1 // first tick of the clean cancel: Attack (held) -> Neutral
	for i in 1 ..< len(recs) {
		if recs[i - 1].st == .Attack && recs[i - 1].atk == 24 && recs[i].st == .Neutral {
			cancelled = i
			break
		}
	}
	testing.expect(t, cancelled > 0, "the d+4 press was not cancelled in this script")
	if cancelled < 0 {return}
	for i in cancelled ..< min(cancelled + 8, len(recs)) {
		d := max_step(recs[:], i, i + 1)
		testing.expectf(t, d.pelvis_d <= CONT_PELVIS, "tick %d after the cancel: pelvis moved %v m", i - cancelled, d.pelvis_d)
	}
	// the pelvis never goes down again while the body rises: no overshoot or pop
	for i in cancelled + 1 ..< min(cancelled + 8, len(recs)) {
		testing.expectf(t, recs[i].pose.pelvis.y >= recs[i - 1].pose.pelvis.y - 0.005, "tick %d after the cancel: pelvis dropped", i - cancelled)
	}
}
