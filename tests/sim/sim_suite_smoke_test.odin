package sim_tests

// CATEGORY 6 (SMOKE) and the SKILL LADDER. Fast sanity (< 1 s) and execution-tier outcomes.
// Run only these: make test-cat CAT=smoke   /   make test-cat CAT=ladder

import "core:fmt"
import "core:log"
import "core:testing"

// ADR 0034: the ADR 0031 golden kept as the hash of the pre-0034 layout (see LEGACY_HASH_900): unchanged = identical trajectory.
LEGACY_KBD_HASH: u64 : 0x8c818f34e5151f37

GOLDEN_KBD_HASH: u64 : 0x37885ace5d2fff03 // ADR 0034 (Phase 6a): LAYOUT CHANGE ONLY (Fighter 192 -> 292 B, Game_State 392 -> 592 B); the pre-0034 layout hash (LEGACY_KBD_HASH, asserted) equals the ADR 0031 golden, so the 71 frames are bit-identical to HEAD 5db0304. Previous value 0x8c818f34e5151f37 (ADR 0031 layout). Older note: ADR 0031: LAYOUT CHANGE ONLY (Fighter 164 -> 192 B, Game_State 336 -> 392 B); the per-frame dump of every Fighter field except the two new ones is IDENTICAL to HEAD 53412d1 for all 71 frames (0 differing lines), and the lockstep replay of the old trajectory by the new code differs in 0 of 142 fighter-ticks. Previous value 0x6626591fe40ec77. Older note: ADR 0019 (Phase 1): UNCHANGED, the script has no attack bits; per-frame dump identical to the pre-Phase-1 tree for all 71 frames. ADR 0015: UNCHANGED (per-frame dump identical to the pre-ADR-0015 tree with all four switches on). ADR 0014: every field except the new crouch-posture counter (hold_age counts the posture frames now) is identical for all frames of the script (per-frame diff vs the pre-ADR-0014 tree with hold_age zeroed in the crouch states: 0 differing lines), so only the hash value changes. Old 0xbc59aded461c65df. (layout change only: Fighter 156 -> 164 B, kd_orient + kd_stay; this script has no attack bits; old 0xa918e557069d6d7f) kbd_script(4, 3) with P2 mirrored; changes only with deliberate sim changes

@(test)
test_smoke_init_spawn :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	testing.expect_value(t, s.fighters[0].pos, Vec2{fixed_neg(START_X), 0})
	testing.expect_value(t, s.fighters[1].pos, Vec2{START_X, 0})
	testing.expect_value(t, s.fighters[0].face, Vec2{FIXED_ONE, 0})
	testing.expect_value(t, s.fighters[1].face, Vec2{fixed_neg(FIXED_ONE), 0})
	for f in s.fighters {
		testing.expect_value(t, f.state, Fighter_State.Neutral)
		testing.expect_value(t, f.y, Fixed(0))
		testing.expect_value(t, f.hist_n, i32(0))
	}
	testing.expect_value(t, s.frame, u32(0))
	testing.expect_value(t, s.rng, u32(RNG_DEFAULT_SEED))
	testing.expect_value(t, dist(&s), START_X * 2)
	testing.expect(t, check_invariants(&s, 0) == "")
}

@(test)
test_smoke_60_neutral_frames_stable :: proc(t: ^testing.T) {
	s, ref: Game_State
	init(&s)
	init(&ref)
	for i in 0 ..< 60 {
		step(&s, {{}, {}})
		testing.expect(t, check_invariants(&s, i + 1) == "")
	}
	for i in 0 ..< 2 {
		testing.expect_value(t, s.fighters[i].pos, ref.fighters[i].pos)
		testing.expect_value(t, s.fighters[i].state, Fighter_State.Neutral)
	}
	testing.expect_value(t, s.frame, u32(60))
}

// Each of the 14 movement states + Attack is reachable from a trivial input script.
@(test)
test_smoke_every_state_reachable :: proc(t: ^testing.T) {
	scripts: [Fighter_State]Segs
	sg(&scripts[.Neutral], {}, 3)
	sg(&scripts[.Walk_F], FWD, 5)
	sg(&scripts[.Walk_B], BACK, 5)
	sg_dtap(&scripts[.Sidestep], KU, 2)
	sg_dtap(&scripts[.Sidewalk], KD, 2, 12)
	sg_dtap(&scripts[.Dash_F], FWD, 2)
	sg_dtap(&scripts[.Run], FWD, 2, 20)
	sg_dtap(&scripts[.Backdash], BACK, 2)
	sg(&scripts[.Crouch], KD, 12)
	sg(&scripts[.Pre_Jump], KU, 4)
	sg(&scripts[.Jump], KU, 20)
	sg(&scripts[.Crouch_Block], DB, 3)
	sg(&scripts[.Crouch_Walk], Input{.Down, .Right}, 3)
	sg(&scripts[.Crouch_Dash], FWD, 2)
	sg(&scripts[.Crouch_Dash], {}, 2)
	sg(&scripts[.Crouch_Dash], KD, 2)
	sg(&scripts[.Crouch_Dash], Input{.Down, .Right}, 3)
	sg(&scripts[.Rising], KD, 24) // a FULL crouch (11 posture frames) opens the window
	sg(&scripts[.Rising], {}, 2)
	e := pre_dash(&scripts[.Guard])
	sg_at(&scripts[.Guard], e + 5, BACK)
	sg(&scripts[.Guard], {}, 3)
	sg(&scripts[.Attack], {.B1}, 3)
	sg(&scripts[.Landing], KU, 40)
	for st in Fighter_State {
		if st == .Hit_Stun || st == .Block_Stun || is_knockdown_state(st) {continue} // need an opponent: see test_block_* / test_kd_* reachability
		if st == .Bt_Neutral || st == .Bt_Walk_Away || st == .Bt_Turn || st == .Bt_Crouch {continue} // need the opponent behind the fighter: test_bt_*
		tr: Tr
		sc := scripts[st]
		_ = su_exec(&sc, &tr)
		testing.expectf(t, su_first(&tr, st) >= 0, "%v unreachable from its trivial script:%s", st, su_runs(&tr))
	}
}

@(test)
test_smoke_golden_hash_900 :: proc(t: ^testing.T) {
	a: Game_State
	_ = run_script(&a, 900)
	testing.expectf(t, state_hash(&a) == GOLDEN_HASH_900, "0x%x", state_hash(&a))
}

// A second golden over the KBD loop (cancel table + ring buffer + crouch family).
@(test)
test_smoke_golden_kbd_hash :: proc(t: ^testing.T) {
	k := kbd_script(4, 3)
	s: Game_State
	init(&s)
	for i in 0 ..< k.n {
		step(&s, {k.inp[i], mirror(k.inp[i])})
	}
	h := state_hash(&s)
	testing.expectf(t, h == GOLDEN_KBD_HASH, "KBD golden changed: 0x%x", h)
	testing.expectf(t, legacy_hash(&s) == LEGACY_KBD_HASH, "ADR 0034: the pre-0034 layout of the KBD script changed: 0x%x", legacy_hash(&s))
}

// ---- SKILL LADDER ----
LADDER_FRAMES :: 120

Lad_Script :: struct {
	inp: [LADDER_FRAMES]Input,
	n:   int,
}

lad_put :: proc(l: ^Lad_Script, i: Input, n := 1) {
	for _ in 0 ..< n {
		if l.n < LADDER_FRAMES {
			l.inp[l.n] = i
			l.n += 1
		}
	}
}

// Press, release, press with press-to-press distance `gap` (hold2 frames on the 2nd press).
lad_dtap :: proc(l: ^Lad_Script, k: Input, gap: int, hold2 := 1) {
	lad_put(l, k)
	lad_put(l, {}, gap - 1)
	lad_put(l, k, hold2)
}

// NOOB: mashes, double-taps one frame past the window (gap 12 for b,b), holds instead of tapping, u,u gap 13.
lad_noob :: proc() -> (l: Lad_Script) {
	for l.n < LADDER_FRAMES {
		for i in 0 ..< 8 {lad_put(&l, i % 2 == 0 ? BACK : FWD)} // mash
		lad_dtap(&l, BACK, DOUBLE_TAP_WINDOW + 2) // b,b gap 12: too slow, just two walks
		lad_put(&l, {}, 14)
		lad_put(&l, BACK, 14) // hold back (walks)
		lad_dtap(&l, KU, UP_DOUBLETAP_WINDOW + 1) // u,u gap 13: a jump
		lad_put(&l, {}, 20)
	}
	return
}

// INTERMEDIATE: on-window double taps, cancels with the 2nd tap exactly on the from_frame (no early buffer).
lad_intermediate :: proc() -> (l: Lad_Script) {
	for l.n < LADDER_FRAMES {
		lad_dtap(&l, BACK, DOUBLE_TAP_WINDOW) // b,b at the window edge (gap 10); Backdash entered on the 2nd tap
		lad_put(&l, {}, 5) // Backdash frames 1..5
		lad_put(&l, KU) // first u tap on Backdash frame 6
		lad_put(&l, {}, 1)
		lad_put(&l, KU) // second tap exactly on Backdash frame 8 (from_frame)
		lad_put(&l, {}, SIDESTEP_FRAMES + 2) // sidestep plays out, then a pause (no chain)
	}
	return
}

// PRO (KBD): b,b, then d/b early inside the buffer and the KBD loop (every Backdash hands off on frame 8).
lad_pro_kbd :: proc() -> (l: Lad_Script) {
	k := kbd_script(10, 5)
	for i in 0 ..< k.n {
		lad_put(&l, k.inp[i])
	}
	return
}

// PRO (chain): u,u -> early-buffered f,f -> dash -> early-buffered u,u -> Sidestep -> ... every hand-off on from_frame.
lad_pro_chain :: proc() -> (l: Lad_Script) {
	lad_dtap(&l, KU, 2) // Sidestep entered on the 2nd Up (step 2)
	for l.n < LADDER_FRAMES {
		// Sidestep (E): f,f buffered 2 early, fires on frame 6
		lad_put(&l, {}, 2) // frames 1..2
		lad_put(&l, FWD) // 3
		lad_put(&l, {}) // 4
		lad_put(&l, FWD) // 5: 1 frame early -> Dash_F entered on frame 6
		lad_put(&l, {}) // frame 6 is the cancel step: idle (it fires from the buffer)
		// Dash_F (D): u,u buffered, fires on frame 5
		lad_put(&l, {}, 1)
		lad_put(&l, KU) // D+2
		lad_put(&l, {}) // D+3
		lad_put(&l, KU) // D+4: 1 frame early -> Sidestep entered on frame 5
		lad_put(&l, {}) // D+5 cancel step
	}
	return
}

Lad_Row :: struct {
	name:         string,
	retreat_mm:   int, // growth of the P1-P2 distance (P2 idle): + = retreated
	lateral_mm:   int, // |z| gained (orbit)
	sidesteps:    int, // Sidestep entries
	cancels:      int, // cancel-table firings
	lockout:      int, // frames in Dash_F/Backdash/Rising/Guard (committed, no free movement)
	evasive:      int, // frames in Backdash/Sidestep/Sidewalk/Crouch_Block/Guard (Jump excluded)
	neutral:      int, // frames standing in the open (Neutral/Walk_*)
}

LOCKOUT_SET :: bit_set[Fighter_State]{.Dash_F, .Backdash, .Rising, .Guard}
EVASIVE_SET :: bit_set[Fighter_State]{.Backdash, .Sidestep, .Sidewalk, .Crouch_Block, .Guard}

lad_measure :: proc(name: string, l: ^Lad_Script) -> (row: Lad_Row) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {0, 0} // room to retreat: 8 m to the wall behind P1 (P2 idle 4 m ahead)
	s.fighters[1].pos = {FIXED_ONE * 4, 0}
	update_facing(&s)
	d0 := dist(&s)
	row.name = name
	prev := Fighter_State.Neutral
	last_cn := i32(0)
	for i in 0 ..< LADDER_FRAMES {
		inp: Input
		if i < l.n {inp = l.inp[i]}
		step(&s, {inp, {}})
		f := s.fighters[0]
		if f.state == .Sidestep && prev != .Sidestep {row.sidesteps += 1}
		if f.last_cancel != 0 && f.cancel_n != last_cn {
			row.cancels += 1
			last_cn = f.cancel_n
		}
		if f.state in LOCKOUT_SET {row.lockout += 1}
		if f.state in EVASIVE_SET {row.evasive += 1}
		if f.state == .Neutral || f.state == .Walk_F || f.state == .Walk_B {row.neutral += 1}
		prev = f.state
	}
	row.retreat_mm = int(fixed_to_int(fixed_mul(dist(&s) - d0, 1000 * FIXED_ONE)))
	row.lateral_mm = int(fixed_to_int(fixed_mul(fixed_abs(s.fighters[0].pos.z), 1000 * FIXED_ONE)))
	return
}

lad_all :: proc() -> (rows: [4]Lad_Row) {
	n, i, p1, p2 := lad_noob(), lad_intermediate(), lad_pro_kbd(), lad_pro_chain()
	rows[0] = lad_measure("NOOB", &n)
	rows[1] = lad_measure("INTERMEDIATE", &i)
	rows[2] = lad_measure("PRO-KBD", &p1)
	rows[3] = lad_measure("PRO-CHAIN", &p2)
	return
}

@(test)
test_ladder_execution_tiers_120_frames :: proc(t: ^testing.T) {
	rows := lad_all()
	log.info("SKILL LADDER (120 frames, P2 idle):  tier / retreat mm / lateral mm / sidesteps / cancels / lockout f / evasive f / open f")
	for r in rows {
		log.infof("  %-13s retreat=%5d lateral=%5d sidesteps=%2d cancels=%2d lockout=%3d evasive=%3d open=%3d", r.name, r.retreat_mm, r.lateral_mm, r.sidesteps, r.cancels, r.lockout, r.evasive, r.neutral)
	}
	noob, inter, kbd, chain := rows[0], rows[1], rows[2], rows[3]
	// true by design: a noob fires no cancels and no sidesteps; every tier up fires at least as many
	testing.expect_value(t, noob.cancels, 0)
	testing.expect_value(t, noob.sidesteps, 0)
	testing.expect(t, inter.cancels >= noob.cancels && kbd.cancels >= inter.cancels && chain.cancels >= inter.cancels)
	testing.expect(t, inter.cancels >= 1 && kbd.cancels > inter.cancels && chain.cancels > inter.cancels)
	testing.expect(t, inter.sidesteps >= 1 && chain.sidesteps >= inter.sidesteps)
	// committed (lockout) frames and time spent out of danger rise with skill, standing in the open falls
	testing.expect(t, inter.evasive > noob.evasive && kbd.evasive >= inter.evasive)
	testing.expect(t, kbd.neutral <= inter.neutral && chain.neutral <= inter.neutral && inter.neutral <= noob.neutral)
	// honest, non-asserted observation: KBD does not retreat farther than raw backdashes (see movement.md)
}

// Buffered inputs fire where the same input one tick too late (after the source state ended) fails.
@(test)
test_ladder_buffered_inputs_fire_late_ones_fail :: proc(t: ^testing.T) {
	// Sidestep -> Dash_F (row 3): the 2nd f tap n frames BEFORE from_frame still fires on from_frame
	for n in 0 ..= 3 {
		b: Segs
		e := pre_sidestep(&b)
		sg_at(&b, e + 6 - n - 2, FWD)
		sg_at(&b, e + 6 - n, FWD)
		sg(&b, {}, 30)
		tr: Tr
		_ = su_exec(&b, &tr)
		expect_entry(t, &tr, .Dash_F, e + 6, fmt.tprintf("buffered %d early", n))
		testing.expect_value(t, tr.lc[e + 6], i32(4))
		testing.expect_value(t, tr.st[e + 5], Fighter_State.Sidestep)
	}
	// the same two taps after the sidestep has ended: a plain ground dash, not a cancel (lc stays 0)
	b: Segs
	e := pre_sidestep(&b)
	sg_at(&b, e + SIDESTEP_FRAMES + 3, FWD)
	sg_at(&b, e + SIDESTEP_FRAMES + 5, FWD)
	sg(&b, {}, 30)
	tr: Tr
	_ = su_exec(&b, &tr)
	expect_entry(t, &tr, .Dash_F, e + SIDESTEP_FRAMES + 5, "late ground dash")
	testing.expect_value(t, tr.lc[e + SIDESTEP_FRAMES + 5], i32(0))
}
