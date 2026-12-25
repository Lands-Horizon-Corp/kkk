package anim_tests

// Squat visuals vs hurt data (ADR 0027): a move that CRUSHES highs (High_Crush window) must look low exactly during the window, a move
// that does not crush must keep the head up (a High still hits it). Runs the real sim and the blended pose the renderer draws.
import "core:testing"
import "game:sim"

@(private = "file")
BTN4 :: sim.Input{.B1, .B2, .B3, .B4}

// The head top above this height is still inside a High hit band (BAND_HIGH_LO); below it a High passes over the head.
@(private = "file")
HIGH_LO :: f32(1.2)

// The standing hurt cylinder (sim HURT_STAND_H) and how far the head top of a move that does NOT crush may sit under its top: a
// shallow half-squat measures 1.57 .. 1.72 m, the full crouch 1.13 m.
STAND_HURT_H :: f32(1.80)
HEAD_TOL :: f32(0.25)

// Ticks a non-crushing move that starts from a held crouch may spend below the tolerance while the pose rises out of the squat (the
// sim hurt cylinder is already standing; the Blender eases the rise, ADR 0020). Measured: 5.
CROUCH_EXIT_EASE :: 5

@(private = "file")
dir_input :: proc(d: sim.Cmd_Dir) -> sim.Input {
	#partial switch d {
	case .F:
		return {.Right}
	case .B:
		return {.Left}
	case .D:
		return {.Down}
	case .DF:
		return {.Down, .Right}
	case .DB:
		return {.Down, .Left}
	}
	return {}
}

// Script that plays row `id` (a single, or a string through its parents). Returns the script and ok.
@(private = "file")
row_script :: proc(id: i32, out: ^[dynamic]Seg) -> bool {
	row := sim.attack_row(id)
	if .String_Link not_in row.flags {
		pre := (row.dir == .D || row.dir == .DB || row.stance != .Any) ? D : N // ADR 0034: a stance row (WS / FC) starts from a held full crouch
		append(out, Seg{pre, 30})
		inp := dir_input(row.dir) + sim.attack_press(row.id)
		append(out, Seg{inp, 1}, Seg{inp - BTN4, 2})
		return true
	}
	// parent: the row that links to this one
	for k in 1 ..= sim.ATTACK_ROWS {
		p := sim.attack_row(i32(k))
		from, dir: i32
		found := false
		if p.link_to == id {
			from, found = p.cancel_from_frame, true
		}
		for e in p.extra {
			if e.to == id {
				from, dir, found = e.from, i32(e.dir), true
			}
		}
		if !found || !row_script(p.id, out) {continue}
		n := int(from) - 3
		if n > 0 {append(out, Seg{N, n})}
		inp := dir_input(sim.Cmd_Dir(dir)) + sim.attack_press(row.id)
		append(out, Seg{inp, 1}, Seg{inp - BTN4, 2})
		return true
	}
	return false
}

// Head top (m above the ground) and the sim crush state for every tick of the row; ok = the row ran.
@(private = "file")
run_row :: proc(id: i32) -> (recs: [dynamic]Rec, a0, a1: int) {
	script: [dynamic]Seg
	defer delete(script)
	if !row_script(id, &script) {return}
	append(&script, Seg{N, 80})
	recs = run_script(script[:], {p1 = {-3, 0}, p2 = {3, 0}}, true)
	a0, a1 = -1, -1
	for r, i in recs {
		if r.st == .Attack && r.atk == id {
			if a0 < 0 {a0 = i}
			a1 = i
		}
	}
	return
}

@(private = "file")
head_top :: proc(r: ^Rec) -> f32 {
	return r.pose.head.y - r.y + HEAD_RADIUS
}

// Every Low is a crusher (the full squat), and a crush window lies inside the move.
@(test)
test_squat_every_low_move_carries_a_high_crush_window :: proc(t: ^testing.T) {
	for id in 1 ..= i32(sim.ATTACK_ROWS) {
		if !sim.is_move_row(id) {continue}
		row := sim.attack_row(id)
		crush := .High_Crush in row.flags
		if row.level == .Low {
			testing.expectf(t, crush, "%s: a Low without a High_Crush window would squat with a standing cylinder", row.name)
		}
		if crush {
			testing.expectf(t, row.crush_from >= 1 && row.crush_until >= row.crush_from && row.crush_until <= sim.attack_total(row), "%s: crush window %d..%d outside the move 1..%d", row.name, row.crush_from, row.crush_until, sim.attack_total(row))
		}
	}
}

// CRUSHING moves: the head top is below the High band exactly on the frames of the window, and the sim hurt cylinder is crouch height
// exactly on them too: no frame where the pose is low and the cylinder is standing, none the other way round. Both starts that a
// player really uses: a held crouch for the d+ moves, a stand for the string lows.
@(test)
test_squat_crushing_moves_are_low_exactly_during_the_crush_window :: proc(t: ^testing.T) {
	seen := 0
	for id in 1 ..= i32(sim.ATTACK_ROWS) {
		row := sim.attack_row(id)
		if !sim.is_move_row(id) || .High_Crush not_in row.flags {continue}
		recs, a0, a1 := run_row(id)
		defer delete(recs)
		testing.expectf(t, a0 >= 0, "%s never ran", row.name)
		if a0 < 0 {continue}
		seen += 1
		testing.expect_value(t, a1 - a0 + 1, int(sim.attack_total(row)))
		for i in a0 ..= a1 {
			r := &recs[i]
			n := i32(r.sf) + 1
			inside := n >= row.crush_from && n <= row.crush_until
			low := head_top(r) < HIGH_LO
			crouch_cyl := r.hurt_top < 1.5
			testing.expectf(t, crouch_cyl == inside, "%s frame %d: sim cylinder crouch %v, window says %v", row.name, n, crouch_cyl, inside)
			testing.expectf(t, low == inside, "%s frame %d: head top %v (%s) but the crush window %d..%d says %s", row.name, n, head_top(r), low ? "low" : "standing", row.crush_from, row.crush_until, inside ? "crushing" : "not crushing")
		}
	}
	testing.expect(t, seen >= 9, "too few crushing rows seen")
}

// A string low that began from a stand has risen again by its last frame, so the standing cylinder after the move never meets a squat.
@(test)
test_squat_string_lows_stand_up_before_the_move_ends :: proc(t: ^testing.T) {
	for id in ([?]i32{33, 34, 35, 47}) {
		row := sim.attack_row(id)
		recs, a0, a1 := run_row(id)
		defer delete(recs)
		if a0 < 0 {continue}
		testing.expectf(t, head_top(&recs[a1]) > HIGH_LO + 0.1, "%s: still squatting on the last frame (%v m)", row.name, head_top(&recs[a1]))
		for i in a1 + 1 ..< len(recs) {
			testing.expectf(t, head_top(&recs[i]) > HIGH_LO, "%s: %d ticks after the move the head is low (%v m) with the standing cylinder", row.name, i - a1, head_top(&recs[i]))
		}
	}
}

// NON-crushing moves: the head top stays within HEAD_TOL of the standing hurt cylinder on every tick (a High still hits them). From a
// stand every tick; from a held crouch (the d+ moves) the pose has to rise out of the squat first: at most CROUCH_EXIT_EASE ticks.
@(test)
test_squat_non_crushing_moves_keep_the_head_inside_the_standing_cylinder :: proc(t: ^testing.T) {
	seen := 0
	for id in 1 ..= i32(sim.ATTACK_ROWS) {
		row := sim.attack_row(id)
		if !sim.is_move_row(id) || .High_Crush in row.flags {continue}
		recs, a0, a1 := run_row(id)
		defer delete(recs)
		testing.expectf(t, a0 >= 0, "%s never ran", row.name)
		if a0 < 0 {continue}
		seen += 1
		from_crouch := (row.dir == .D || row.dir == .DB || row.stance != .Any) && .String_Link not_in row.flags
		late := 0
		for i in a0 ..= a1 {
			r := &recs[i]
			// ADR 0031: a move started from a held crouch keeps the crouch cylinder for its first CROUCH_START_HURT_FRAMES ticks.
			testing.expectf(t, r.hurt_top > 1.5 || (from_crouch && r.sf < sim.CROUCH_START_HURT_FRAMES), "%s frame %d: the sim gives a non-crusher the crouch cylinder", row.name, r.sf + 1)
			if head_top(r) >= STAND_HURT_H - HEAD_TOL {continue}
			late += 1
			testing.expectf(t, from_crouch && r.sf < CROUCH_EXIT_EASE, "%s frame %d: head top %v m left the standing cylinder", row.name, r.sf + 1, head_top(r))
		}
		testing.expectf(t, late <= (from_crouch ? CROUCH_EXIT_EASE : 0), "%s: %d low ticks", row.name, late)
		if from_crouch && row.stance == .Any { // the same move from a stand is strict on every tick (a stance move has no stand version)
			inp := dir_input(row.dir) + sim.attack_press(row.id)
			st := run_script([]Seg{{N, 30}, {inp, 1}, {inp - BTN4, 2}, {N, 80}}, {p1 = {-3, 0}, p2 = {3, 0}}, true)
			defer delete(st)
			n, low := 0, 0
			for &r in st {
				if r.st != .Attack {continue}
				n += 1
				if head_top(&r) < STAND_HURT_H - HEAD_TOL {low += 1}
			}
			testing.expectf(t, n > 0 && low == 0, "%s from a stand: %d of %d ticks have the head outside the standing cylinder", row.name, low, n)
		}
	}
	testing.expect(t, seen >= 30, "too few non-crushing rows seen")
}

// After a d+ crusher ends into any other state the pose is still easing up for one tick: at most POST_MOVE_EASE ticks of a low head
// with the standing cylinder (the same lag as leaving the crouch, ADR 0020), whatever the player does next.
POST_MOVE_EASE :: 2

@(test)
test_squat_after_a_down_low_the_pose_lags_the_standing_cylinder_by_at_most_two_ticks :: proc(t: ^testing.T) {
	for id in ([?]i32{23, 24, 25}) {
		row := sim.attack_row(id)
		inp := dir_input(row.dir) + sim.attack_press(row.id)
		for post in ([?]sim.Input{N, {.Left}, {.Right}, {.Up}, {.Down}}) {
			recs := run_script([]Seg{{D, 30}, {inp, 1}, {inp - BTN4, 2}, {N, int(sim.attack_total(row)) - 3}, {post, 12}, {N, 20}}, {p1 = {-3, 0}, p2 = {3, 0}}, true)
			defer delete(recs)
			_, a1 := state_span(recs[:], .Attack)
			low := 0
			for i in a1 + 1 ..< len(recs) {
				r := &recs[i]
				if head_top(r) < HIGH_LO && r.hurt_top >= 1.5 {low += 1}
			}
			testing.expectf(t, low <= POST_MOVE_EASE, "%s then %v: %d low ticks with the standing cylinder", row.name, post, low)
		}
	}
}
