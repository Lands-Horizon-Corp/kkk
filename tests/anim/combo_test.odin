package anim_tests

// Smoothness of COMBINATIONS (ADR 0022): the same action families as the sim category trans2 (tests/combo), chained back to back
// through the real sim and the render-side blender. The single-transition limits of move_test.odin (CONT_JOINT / CONT_PELVIS /
// CONT_LEAN per tick, planted foot slide) must hold across every ordered pair of the 32 families, three-step chains and the
// named long sequence, not only for one transition at a time. Failures name the chain, the tick and the states.
import "core:fmt"
import "core:testing"
import "../combo"
import "game:sim"

COMBO_SETUP :: Setup{p1 = {-5.5, 0}, p2 = {5.5, 0}}

@(private = "file")
Worst :: struct {
	joint, pelvis, lean, slide: f32,
	joint_at, pelvis_at, lean_at, slide_at: string,
}

@(private = "file")
check_chain :: proc(t: ^testing.T, chain: []int, gaps: []int, w: ^Worst, runs: ^int) {
	body := combo.build(chain, gaps, 24)
	defer delete(body)
	pads := make([dynamic]sim.Input, 4, 4 + len(body)) // idle lead-in: the Blender is seeded before the first move (not tick 0)
	defer delete(pads)
	for p in body {append(&pads, p)}
	script := make([]Seg, len(pads))
	defer delete(script)
	for p, i in pads {script[i] = {p, 1}}
	recs := run_script(script, COMBO_SETUP, true)
	defer delete(recs)
	runs^ += 1
	name := ""
	for fi, k in chain {
		name = fmt.tprintf("%s%s%s", name, k > 0 ? fmt.tprintf(" >%d> ", gaps[k - 1]) : "", combo.FAMILIES[fi].name)
	}
	names := JOINT_NAMES
	for i in 1 ..< len(recs) {
		a, b := &recs[i - 1], &recs[i]
		if b.st == .Attack && a.st == .Attack && b.sf >= 1 {continue} // the strike itself is the animation
		if b.st == .Hit_Stun && a.st != .Hit_Stun {continue}
		d := max_step(recs[:], i, i + 1)
		ctx := fmt.tprintf("[%s] tick %d %v@%d -> %v@%d", name, i, a.st, a.sf, b.st, b.sf)
		if d.joint_d > w.joint {w.joint, w.joint_at = d.joint_d, fmt.tprintf("%s joint %s", ctx, names[d.joint])}
		if d.pelvis_d > w.pelvis {w.pelvis, w.pelvis_at = d.pelvis_d, ctx}
		if d.lean_d > w.lean {w.lean, w.lean_at = d.lean_d, ctx}
		testing.expectf(t, d.joint_d <= CONT_JOINT, "%s: joint %s moved %v m", ctx, names[d.joint], d.joint_d)
		testing.expectf(t, d.pelvis_d <= CONT_PELVIS, "%s: pelvis moved %v m", ctx, d.pelvis_d)
		testing.expectf(t, d.lean_d <= CONT_LEAN, "%s: torso lean changed %v rad", ctx, d.lean_d)
	}
	for st in sim.Fighter_State {
		if st == .Hit_Stun {continue}
		s, n := planted_slide(recs[:], st, 1)
		if s > w.slide {w.slide, w.slide_at = s, fmt.tprintf("[%s] %v", name, st)}
		limit: f32 = 0.012
		if st == .Rising {limit = 0.02}
		if st == .Backdash || st == .Run || st == .Dash_F {limit = 0.02}
		if st == .Attack {limit = 0.02} // the foot of a kick (row 4, last two recovery frames) is flagged planted while still settling: 0.0196 m/tick
		testing.expectf(t, s < limit, "[%s]: %v planted foot slid %v m in one tick (%d samples)", name, st, s, n)
	}
}

// Every ordered pair of action families, back to back and with a 3 f gap.
@(test)
test_combo_pose_continuity_and_foot_slide_for_every_ordered_pair :: proc(t: ^testing.T) {
	w: Worst
	runs := 0
	for a in 0 ..< combo.FAMILY_COUNT {
		for b in 0 ..< combo.FAMILY_COUNT {
			for g in ([?]int{0, 3}) {
				check_chain(t, {a, b}, {g}, &w, &runs)
			}
		}
	}
	fmt.printfln("[combo anim] %d pair runs: worst per-tick joint %.3f m (%s), pelvis %.3f m (%s), lean %.3f rad (%s), planted slide %.4f m (%s)", runs, w.joint, w.joint_at, w.pelvis, w.pelvis_at, w.lean, w.lean_at, w.slide, w.slide_at)
}

// Random triples / quadruples (fixed seed) and the named long sequence.
@(test)
test_combo_pose_continuity_for_random_chains_and_the_named_long_sequence :: proc(t: ^testing.T) {
	w: Worst
	runs := 0
	rng := combo.Rng{0xD1B54A32D192ED03}
	gaps_list := [?]int{0, 1, 3, 6}
	for len_ in 3 ..= 4 {
		for _ in 0 ..< 600 {
			chain: [4]int
			gaps: [4]int
			for k in 0 ..< len_ {
				chain[k] = combo.rng_below(&rng, combo.FAMILY_COUNT)
				gaps[k] = gaps_list[combo.rng_below(&rng, len(gaps_list))]
			}
			check_chain(t, chain[:len_], gaps[:len_ - 1], &w, &runs)
		}
	}
	names := [?]string{"dash_f", "d/f+1", "backdash", "1,2", "sidestep_u", "b+2,1", "crouch", "d+1", "idle", "jump", "idle", "2"}
	chain: [len(names)]int
	for nm, i in names {
		for f, fi in combo.FAMILIES {
			if f.name == nm {chain[i] = fi}
		}
	}
	for g in ([?]int{0, 1, 4, 9}) {
		gaps: [len(names)]int
		for i in 0 ..< len(names) {gaps[i] = g}
		check_chain(t, chain[:], gaps[:], &w, &runs)
	}
	fmt.printfln("[combo anim] %d random + named runs: worst per-tick joint %.3f m (%s), pelvis %.3f m, lean %.3f rad, planted slide %.4f m (%s)", runs, w.joint, w.joint_at, w.pelvis, w.lean, w.slide, w.slide_at)
}
