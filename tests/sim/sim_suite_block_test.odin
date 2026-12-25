package sim_tests

// CATEGORY: BLOCK. Hit levels vs stances, whiffs, frame data, pushback, symmetry, plus the
// combat tests of the other categories (names carry their category prefix: test_happy_atk_*,
// test_sad_atk_*, test_poison_atk_*, test_chaos_atk_*, test_integ_atk_*, test_smoke_atk_*,
// test_sync_atk_*, test_zero_atk_*). See docs/systems/combat.md.
// Run only these: make test-cat CAT=block

import "core:fmt"
import "core:testing"

// ADR 0034: the ADR 0031 golden kept as the hash of the pre-0034 layout (see LEGACY_HASH_900): unchanged = identical trajectory.
// With RISING_ATTACK on the legacy layout hash moves with the one intended rule (see GOLDEN_COMBAT_HASH: first divergence at tick 82); with the
// switch off it is the ADR 0031 golden (the ablation proof).
when RISING_ATTACK && PUSHBACK_FEEL {
	LEGACY_COMBAT_HASH: u64 : 0x29c2cfaaa0a3470b // ADR 0035 moves it (see GOLDEN_COMBAT_HASH)
} else when RISING_ATTACK {
	LEGACY_COMBAT_HASH: u64 : 0xb778bdf9e3b43178
} else {
	LEGACY_COMBAT_HASH: u64 : 0xfa251f3fab042c5
}

when PUSHBACK_FEEL {
	// ADR 0035 (pushback feel): the first differing tick is 330 (P1 is hit by P2's 3+4, row 52: stun entered with a 0.45 m slide instead of 0.30 m;
	// every earlier tick, 329 x 2 fighters, is identical, and no Hit_Stun / Block_Stun and no Hit / Blocked out_kind exists before it).
	// PROOF: per-tick dump of both fighters (state, atk, state_frame, pos, push_left, stun_len, has_hit, out_kind), 900 ticks,
	// -define:PUSHBACK_FEEL=true vs false; with the switch false the hash is GOLDEN_COMBAT_HASH_NOPB (and legacy LEGACY_COMBAT_HASH).
	GOLDEN_COMBAT_HASH: u64 : 0xe058ddb2ecbf1336
} else {
	GOLDEN_COMBAT_HASH: u64 : GOLDEN_COMBAT_HASH_NOPB
}
GOLDEN_COMBAT_HASH_NOPB: u64 : 0x65a95d70ebfc27f9 // ADR 0034 (Phase 6a): LAYOUT (Fighter 192 -> 292 B, Game_State 392 -> 592 B) AND ONE INTENDED RULE: a button pressed with the release of a FULL crouch (or inside the 7 f Rising window) now starts its move at once (WS rows 54..56, else the plain row) instead of being buffered until the window ends. PROOF (per-tick dump of the 192 legacy bytes of both fighters + state / atk / state_frame, 900 ticks, old tree = HEAD 5db0304 vs new): (1) with -define:RISING_ATTACK=false the new tree is IDENTICAL for all 1800 fighter-ticks (0 differing lines) and sim.test_legacy_hash equals the old golden 0xfa251f3fab042c5 (this is what LEGACY_COMBAT_HASH asserts when the switch is off); so the stance rows, the 48 ring, free_mark and the Unbufferable flag are inert here. (2) With the rule on, the FIRST differing tick is index 82, P2: it holds d for 18 ticks (Crouch, hold_age 19 = a full crouch), then presses f+1 on the tick it releases d; old = Rising (the press waits in the 4 f buffer, then is lost when Rising ends 7 f later, no move), new = Attack row 1 at state_frame 0 (no f+1 row, the plain jab, started out of Rising on the release step). The fighters' paths then diverge (1604 of 1800 fighter-ticks differ afterwards, every one a consequence of that one start). Previous value 0xfa251f3fab042c5 (ADR 0031 layout). Older note: ADR 0031 (control feel: buffered movement, held-crouch hurt cylinder, clean reserved-chord cancel). LAYOUT: Fighter 164 -> 192 B (Resume, btn_mark), Game_State 336 -> 392 B, so every hash changes by size alone. PROOF per script (tests/sim zz dump, removed after use): per-frame dump of EVERY Fighter field except the two new ones, old tree = HEAD 53412d1 vs new tree. (1) With -define:CTRL_BUFFER=false CTRL_CROUCH_START=false CTRL_CLEAN_CANCEL=false the new tree is IDENTICAL to the old one for every frame of this script (and of the other two golden scripts). (2) Lockstep: the OLD trajectory (every tick's full Game_State + both pads recorded from the ablated tree) is replayed one step at a time by the NEW code, so every tick starts from an identical state; In this script the buffered-movement rule fires once, at index 362 (P1: a Hit_Stun ends with a fresh Up edge on the exit step itself, so the live jump rule gives Pre_Jump in both trees): the game fields are IDENTICAL, only P1.cancel_mark differs (296 old, 363 new: the new rule consumes the press, the old live jump did not), and that one field differs for 113 frames (362..474) until a later consume overwrites it; every other field of both fighters is identical for all 900 frames, so the hash moves by the watermark and the layout, not by behaviour. Lockstep: 0 of 1800 fighter-ticks differ in game fields (1 differs in the watermark only). Previous value 0xcf8f32bc0962caf5. Older note: ADR 0028 (Phase 4 chords): per-frame dumps (every field of both fighters, 900 frames, old tree = HEAD 5192008 vs new) are IDENTICAL for frames 0..313 and differ first at index 314: P2 presses d/b + 1 + 3 on ONE frame (a reserved throw pair, 1+3), the old table started the d/f+1 mid punch (lowest button wins, atk 9), the new resolver keeps the pair inert (P2 enters Crouch_Walk, no move); every later difference follows from that one press. GOLDEN_HASH_900 and GOLDEN_KBD_HASH are unchanged. Previous value 0x899389b7efefa058 (ADR 0023). Older note: ADR 0023 (Phase 2 leg moves): per-frame dumps (every field of both fighters, 900 frames, old tree = HEAD 5c6b157 vs new) are IDENTICAL until frame index 560 and differ first at index 561: P2 presses b+3 (back + button 3) in Neutral, the old table starts the graybox row 3 (atk 3), the new table starts row 26 b+3 (atk 26); 339 of 900 frames differ afterwards. Ablation (rows 3 / 4 restored to the old data, kicks ignore the direction): IDENTICAL for all 900 frames of this script, of the GOLDEN_HASH_900 script and of the KBD script, so every other Phase 2 change (tracking, crush, forced crouch, stance bits, sanitize) is inert here. GOLDEN_HASH_900 and GOLDEN_KBD_HASH are unchanged (identical dumps). Previous value 0xe9706f5d4a65bb71 (ADR 0022)

duel_init :: proc(s: ^Game_State) {
	init(s)
	s.fighters[0].pos = {fixed_neg(GAP_STD / 2), 0}
	s.fighters[1].pos = {GAP_STD / 2, 0}
	update_facing(s)
}

P2_BACK :: Input{.Right} // P2 faces left, so its back is Right
P2_FWD :: Input{.Left}
P2_DB :: Input{.Down, .Right} // P2 d/b
P2_DF :: Input{.Down, .Left} // P2 d/f (crouch walk)

// The graybox matrix rows, one per hit level in Hit_Level order: 1 = High (Jab), 9 = Mid (d/f+1, which replaced the old
// button-2 Mid in Phase 1, ADR 0019), 3 = Low, 4 = Absolute. Old loops over "rows 1..4" iterate these.
// Phase 2 (ADR 0023): button 3 is the high kick now, the graybox Low is `d/b+4` (row 25) and the graybox Absolute (the only knockdown)
// is `d/b+3` (row 20).
ROW_LOW :: 25 // d/b+4 (i20 Low): the slowest low, so the old matrix (a sidestep evades the Low) still holds
ROW_ABS :: 20
ABS_PAD_P1 :: Input{.Down, .Left, .B3} // P1 d/b+3: the graybox Absolute (P2 mirrors it with `mirror`)
LEVEL_ROWS :: [4]i32{1, 9, ROW_LOW, ROW_ABS}

// The pad that starts move row `id` as P1: its button plus the direction of its `dir` (P1 forward = Right). P2 mirrors it.
// Notation of move row `id` as a script line value (`d/f+1`, `b+2`, `1`).
move_note :: proc(id: i32) -> string {
	row := attack_row(id)
	pre: string
	switch row.dir {
	case .Neutral:
		pre = ""
	case .F:
		pre = "f+"
	case .B:
		pre = "b+"
	case .D:
		pre = "d+"
	case .DF:
		pre = "d/f+"
	case .DB:
		pre = "d/b+"
	}
	switch row.chord {
	case .None:
	case .Hands:
		return fmt.tprintf("%s1+2", pre)
	case .Legs:
		return fmt.tprintf("%s3+4", pre)
	}
	return fmt.tprintf("%s%d", pre, int(attack_button(id)) - int(Button.B1) + 1)
}

move_input :: proc(id: i32) -> Input {
	row := attack_row(id)
	p := attack_press(id)
	switch row.dir {
	case .Neutral:
	case .F:
		p += {.Right}
	case .B:
		p += {.Left}
	case .D:
		p += {.Down}
	case .DF:
		p += {.Down, .Right}
	case .DB:
		p += {.Down, .Left}
	}
	return p
}

GAP_STD :: FIXED_ONE * 12 / 10 // 1.2 m between the fighters at the start of every matrix duel

Stance :: enum {
	Standing,
	Standing_Back,
	Crouch,
	Crouch_Block,
	Airborne,
	Guard,
	Rising,
	Run,
	Sidestep,
	Backdash,
	Crouch_Walk, // d/f held (ADR 0012): plain Crouch for blocking, so a Low is NOT blocked
}

// attacker 0 (P1) swings button `atk` once at step `a0`; defender 1 (P2) is in `st`.
// swap = the mirrored duel: P2 attacks, P1 defends (same outcome required).
Duel :: struct {
	s:         Game_State,
	kind:      Hit_Kind, // attacker's out_kind at the end
	contact:   int, // step the defender's state first changed because of the hit (-1 = never)
	hits:      int, // times the attacker's move registered as a Hit (0 or 1: one hit per move)
	saw_block: bool,
	saw_hit:   bool,
	stun_n:    int, // steps spent in Hit_Stun / Block_Stun
}

duel_run :: proc(atk: i32, st: Stance, swap := false) -> (r: Duel) {
	a, d := swap ? 1 : 0, swap ? 0 : 1
	row := attack_row(atk)
	s := &r.s
	init(s)
	a0, press := 2, 0
	gap := Fixed(GAP_STD)
	// P1 always stands left of P2 (no side switching); `swap` only changes who attacks.
	x1, x2 := fixed_neg(gap / 2), gap / 2
	#partial switch st {
	case .Standing_Back: // defender pinned against the wall behind it so walking back cannot outrange the move
		if swap {
			x1, x2 = fixed_neg(Fixed(ARENA_RADIUS)), fixed_neg(Fixed(ARENA_RADIUS)) + gap
		} else {
			x1, x2 = Fixed(ARENA_RADIUS) - gap, Fixed(ARENA_RADIUS)
		}
	case .Run:
		x1, x2 = fixed_neg(FIXED_ONE * 3 / 2), FIXED_ONE * 3 / 2
	}
	s.fighters[0].pos = {x1, 0}
	s.fighters[1].pos = {x2, 0}
	update_facing(s)
	#partial switch st {
	case .Crouch, .Crouch_Walk:
		a0 = 12
	case .Airborne:
		a0 = max(2, 23 - int(row.startup))
		press = a0 + int(row.startup) - 1 - 20
	case .Guard:
		s.fighters[d].state = .Guard
		s.fighters[d].state_frame = -60
	case .Rising:
		s.fighters[d].state = .Rising
		s.fighters[d].state_frame = -60
	case .Run:
		s.fighters[d].state = .Run
	}
	r.contact = -1
	steps := a0 + int(attack_total(row)) + 4
	for i in 0 ..< steps {
		pa, pd: Input
		if i == a0 {pa = swap ? mirror(move_input(atk)) : move_input(atk)}
		#partial switch st {
		case .Standing_Back:
			pd = P2_BACK
		case .Crouch:
			pd = {.Down}
		case .Crouch_Block:
			pd = P2_DB
		case .Crouch_Walk:
			pd = P2_DF
		case .Airborne:
			if i == press {pd = {.Up}}
		case .Run:
			pd = P2_FWD
		case .Sidestep:
			if i == 0 || i == 2 {pd = {.Up}}
		case .Backdash:
			if i == 0 || i == 2 {pd = P2_BACK}
		}
		if swap {pd = mirror(pd)}
		inp: [2]Input
		inp[a], inp[d] = pa, pd
		prev := s.fighters[d].state
		prev_has := s.fighters[a].has_hit
		step(s, inp)
		now := s.fighters[d].state
		if now == .Hit_Stun || now == .Block_Stun {r.stun_n += 1}
		if now == .Block_Stun && prev != .Block_Stun {r.saw_block = true}
		if now == .Hit_Stun && prev != .Hit_Stun {r.saw_hit = true}
		if r.contact < 0 && s.fighters[a].has_hit != 0 {r.contact = i}
		if prev_has == 0 && s.fighters[a].has_hit != 0 && Hit_Kind(s.fighters[a].out_kind) == .Hit {r.hits += 1}
		if msg := check_invariants(s, i + 1); msg != "" {
			fmt.eprintln("invariant", msg, "at", i, "stance", st, "atk", atk)
			r.contact = -2
			return
		}
	}
	r.kind = Hit_Kind(s.fighters[a].out_kind)
	return
}

// Rows = Stance, columns = High, Mid, Low, Absolute (attack buttons 1..4).
MATRIX :: [Stance][4]Hit_Kind {
	.Standing      = {.Hit, .Hit, .Hit, .Hit},
	.Standing_Back = {.Blocked, .Blocked, .Hit, .Hit},
	.Crouch        = {.Whiff, .Hit, .Hit, .Hit},
	.Crouch_Block  = {.Whiff, .Hit, .Blocked, .Hit},
	.Airborne      = {.Hit, .Hit, .Whiff, .Hit},
	.Guard         = {.Blocked, .Blocked, .Hit, .Hit},
	.Rising        = {.Hit, .Hit, .Hit, .Hit},
	.Run           = {.Hit, .Hit, .Hit, .Hit},
	.Sidestep      = {.Hit, .Hit, .Whiff, .Whiff},
	.Backdash      = {.Whiff, .Whiff, .Whiff, .Whiff},
	.Crouch_Walk   = {.Whiff, .Hit, .Hit, .Hit}, // = Crouch: ducks highs, blocks nothing
}

@(test)
test_block_matrix_levels_by_stance :: proc(t: ^testing.T) {
	m := MATRIX
	for st in Stance {
		for atk in LEVEL_ROWS {
			r := duel_run(atk, st)
			want := m[st][int(attack_row(atk).level)]
			row := attack_row(atk)
			testing.expectf(t, r.kind == want, "%v vs %v: want %v got %v", row.level, st, want, r.kind)
			switch want {
			case .Hit:
				testing.expectf(t, r.hits == 1 && !r.saw_block, "%v vs %v: hits %d", row.level, st, r.hits)
			case .Blocked:
				testing.expectf(t, r.hits == 0 && r.saw_block && !r.saw_hit, "%v vs %v: block hits %d", row.level, st, r.hits)
			case .Whiff, .None:
				testing.expectf(t, r.hits == 0 && !r.saw_block && !r.saw_hit, "%v vs %v: whiff hits %d", row.level, st, r.hits)
			}
		}
	}
}

// Same duel with the roles swapped (P2 attacks P1, everything mirrored): identical outcome, no index bias.
@(test)
test_block_matrix_role_swap_symmetry :: proc(t: ^testing.T) {
	for st in Stance {
		for atk in LEVEL_ROWS {
			a := duel_run(atk, st)
			b := duel_run(atk, st, swap = true)
			ok := a.kind == b.kind && a.hits == b.hits && a.contact == b.contact && a.stun_n == b.stun_n
			testing.expectf(t, ok, "%v atk %d: P1->P2 %v/%d/c%d/n%d vs P2->P1 %v/%d/c%d/n%d", st, atk, a.kind, a.hits, a.contact, a.stun_n, b.kind, b.hits, b.contact, b.stun_n)
			testing.expect_value(t, a.s.fighters[1].pos.z, b.s.fighters[0].pos.z) // defender
			testing.expect_value(t, a.s.fighters[0].pos.z, b.s.fighters[1].pos.z) // attacker
			da, db := dist(&a.s), dist(&b.s)
			testing.expectf(t, abs_diff(da, db) <= 2, "%v atk %d: final distance %d vs %d", st, atk, da, db)
		}
	}
}

// ---- levels in detail ----

@(test)
test_block_absolute_never_blocked :: proc(t: ^testing.T) {
	for st in ([?]Stance{.Standing_Back, .Crouch_Block, .Guard}) {
		r := duel_run(ROW_ABS, st)
		testing.expectf(t, r.kind == .Hit && r.hits == 1 && !r.saw_block, "%v: %v hits %d", st, r.kind, r.hits)
	}
}

// High whiffs over a crouch (plain and d/b); Mid and Low do not.
@(test)
test_block_high_ducked_mid_low_not :: proc(t: ^testing.T) {
	for st in ([?]Stance{.Crouch, .Crouch_Block}) {
		testing.expect_value(t, duel_run(1, st).kind, Hit_Kind.Whiff)
		testing.expect_value(t, duel_run(9, st).kind, Hit_Kind.Hit)
	}
	testing.expect_value(t, duel_run(ROW_LOW, .Crouch).kind, Hit_Kind.Hit)
	testing.expect_value(t, duel_run(ROW_LOW, .Crouch_Block).kind, Hit_Kind.Blocked)
}

// A crouch only starts after the 8f Down pending: a defender still standing gets hit by a High.
@(test)
test_block_crouch_pending_still_standing :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], 1) // jab is active on the next step
	step(&s, {{}, {.Down}}) // Down held 1 frame: still Neutral/standing
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Hit_Stun)
}

// Low only reaches a fighter whose feet are within BAND_LOW_HI of the ground.
@(test)
test_block_low_vs_air_boundary :: proc(t: ^testing.T) {
	for y in ([?]Fixed{0, BAND_LOW_HI, BAND_LOW_HI + 1, FIXED_ONE / 2}) {
		s: Game_State
		duel_init(&s)
		s.fighters[1].state = .Jump
		s.fighters[1].y = y
		s.fighters[1].vy = 0
		inject_attack(&s.fighters[0], ROW_LOW)
		// the Jump step would move y; compare against the post-step y
		step(&s, {{}, {}})
		expect_hit := s.fighters[1].y <= BAND_LOW_HI
		got := s.fighters[0].out_kind == i32(Hit_Kind.Hit)
		testing.expectf(t, got == expect_hit, "y=%d -> %d: hit=%v", y, s.fighters[1].y, got)
	}
}

// ---- whiffs: range ----
@(test)
test_block_whiff_by_range :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		max_gap := row.reach + row.radius + PUSHBOX_RADIUS
		for off, i in ([?]Fixed{-FIXED_ONE / 100, FIXED_ONE / 100}) {
			s: Game_State
			init(&s)
			gap := max_gap + off
			s.fighters[0].pos = {fixed_neg(gap / 2), 0}
			s.fighters[1].pos = {gap / 2, 0}
			update_facing(&s)
			inject_attack(&s.fighters[0], atk)
			step(&s, {{}, {}})
			hit := s.fighters[0].has_hit != 0
			testing.expectf(t, hit == (i == 0), "%s: gap %d (max %d) hit=%v", row.name, gap, max_gap, hit)
		}
	}
	// far away: nothing ever connects
	for atk in LEVEL_ROWS {
		r := duel_run(atk, .Standing)
		testing.expect(t, r.kind == .Hit) // control: at 1.2 m it does
	}
}

// ---- whiffs: sidestep / sidewalk / backdash ----
@(test)
test_block_whiff_by_sidestep_sidewalk_backdash :: proc(t: ^testing.T) {
	// Absolute (slow) is evaded by a plain sidestep and by sidewalk, and by a backdash
	testing.expect_value(t, duel_run(ROW_ABS, .Sidestep).kind, Hit_Kind.Whiff)
	testing.expect_value(t, duel_run(ROW_ABS, .Backdash).kind, Hit_Kind.Whiff)
	// sidewalk: Up held through the whole duel (sidestep -> sidewalk)
	for atk in ([?]i32{ROW_LOW, ROW_ABS}) {
		row := attack_row(atk)
		s: Game_State
		init(&s)
		for i in 0 ..< 2 + int(attack_total(row)) + 4 {
			pd: Input
			if i == 0 || i == 2 {pd = {.Up}}
			if i > 2 {pd = {.Up}} // hold the 2nd press: Sidewalk
			pa: Input
			if i == 2 {pa = move_input(atk)}
			step(&s, {pa, pd})
		}
		testing.expectf(t, s.fighters[0].out_kind == i32(Hit_Kind.Whiff), "%s vs sidewalk: %d", row.name, s.fighters[0].out_kind)
	}
	// everything is out of range of a backdash
	for atk in LEVEL_ROWS {
		testing.expect_value(t, duel_run(atk, .Backdash).kind, Hit_Kind.Whiff)
	}
}

// The attack direction is locked at the start: a sidestep after the move began evades it even though
// the opponent's position is still in front of the attacker's feet.
@(test)
test_block_facing_locked_during_attack :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	step(&s, {{.B4}, {}}) // P1 starts the Absolute, facing +x
	f0 := s.fighters[0].face
	for i in 0 ..< 30 {
		step(&s, {{}, i == 0 || i == 2 ? Input{.Up} : Input{}}) // P2 orbits +z
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Attack)
	testing.expect_value(t, s.fighters[0].face, f0)
	// P2 is the MOVER (it sidesteps / sidewalks around P1): the mover keeps facing its opponent (ADR 0011)
	testing.expect(t, s.fighters[1].face != Vec2{fixed_neg(FIXED_ONE), 0})
	run(&s, {}, {}, 60)
	testing.expect_value(t, s.fighters[0].face, f0) // no tracking after the move either; a forward walk realigns
}

// ---- frame data ----

// Injects P1 into the given attack so that its first active frame is the NEXT step.
inject_attack :: proc(f: ^Fighter, id: i32) {
	row := attack_row(id)
	f.state = .Attack
	f.atk = id
	f.has_hit = 0
	f.state_frame = row.startup - 2
}

@(test)
test_block_contact_step_is_startup :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		r := duel_run(atk, .Standing)
		// button at step 2 = Tekken frame 1; first active frame = frame `startup` = step 2 + startup - 1
		testing.expectf(t, r.contact == 2 + int(row.startup) - 1, "%s contact step %d", row.name, r.contact)
	}
}

@(test)
test_block_hitstun_frames_on_hit :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		s: Game_State
		duel_init(&s)
		inject_attack(&s.fighters[0], atk)
		step(&s, {{}, {}})
		d := &s.fighters[1]
		if row.knockdown { // knockdown rows launch instead of stunning (frame data in test_kd_*)
			testing.expect_value(t, d.state, Fighter_State.Air_Hit)
			continue
		}
		testing.expect_value(t, d.state, Fighter_State.Hit_Stun)
		testing.expect_value(t, d.stun_len, row.hitstun)
		n := 1 // the entry step counts
		for d.state == .Hit_Stun && n < 200 {
			step(&s, {{}, {}})
			if d.state == .Hit_Stun {n += 1}
		}
		testing.expectf(t, n == int(row.hitstun), "%s hitstun frames %d want %d", row.name, n, row.hitstun)
		testing.expect_value(t, d.state, Fighter_State.Neutral)
	}
}

@(test)
test_block_stun_frames_and_no_chip :: proc(t: ^testing.T) {
	cases := [?]struct {
		atk:  i32,
		inp:  Input,
		next: Fighter_State,
	}{{1, P2_BACK, .Guard}, {9, P2_BACK, .Guard}, {ROW_LOW, P2_DB, .Crouch_Block}} // ADR 0017: the stun exit runs recover_free, a held b is Guard (it was Walk_B)
	for c in cases {
		row := attack_row(c.atk)
		s: Game_State
		duel_init(&s)
		s.fighters[1].state = c.inp == P2_DB ? .Crouch_Block : .Walk_B
		inject_attack(&s.fighters[0], c.atk)
		step(&s, {{}, c.inp})
		d := &s.fighters[1]
		testing.expectf(t, d.state == .Block_Stun, "%s: %v", row.name, d.state)
		testing.expect_value(t, d.stun_len, row.blockstun)
		testing.expect_value(t, d.block_stance, c.inp == P2_DB ? i32(1) : i32(0))
		n := 1
		for d.state == .Block_Stun && n < 200 {
			step(&s, {{}, c.inp})
			if d.state == .Block_Stun {n += 1}
		}
		testing.expectf(t, n == int(row.blockstun), "%s blockstun frames %d want %d", row.name, n, row.blockstun)
		testing.expectf(t, d.state == c.next, "%s: after blockstun %v want %v", row.name, d.state, c.next)
	}
}

// Stun is a lockout: movement input is ignored (only the pushback moves the fighter).
@(test)
test_block_stun_is_lockout :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	inject_attack(&s.fighters[0], 9)
	step(&s, {{}, {}})
	z0 := s.fighters[1].pos.z
	for _ in 0 ..< 10 {
		step(&s, {{}, {.Up, .Down, .Left}}) // junk movement
		testing.expect_value(t, s.fighters[1].state, Fighter_State.Hit_Stun)
	}
	testing.expect_value(t, s.fighters[1].pos.z, z0)
}

@(test)
test_block_pushback_exact_and_radial :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		if row.knockdown {continue} // a knockdown replaces the radial pushback by the Air_Hit knockback (test_kd_*)
		s: Game_State
		duel_init(&s)
		x0 := s.fighters[1].pos.x
		inject_attack(&s.fighters[0], atk)
		step(&s, {{}, {}})
		run(&s, {}, {}, 60)
		testing.expect_value(t, s.fighters[1].pos.z, Fixed(0))
		testing.expect_value(t, s.fighters[1].pos.x - x0, test_push_defender(row, .Hit)) // ADR 0035: the row's total slide, all on the defender
		testing.expect_value(t, s.fighters[0].pos.x, fixed_neg(GAP_STD / 2)) // the attacker is not pushed on a hit
		testing.expect_value(t, s.fighters[1].push_left, Fixed(0))
	}
	// blocked pushback too
	s: Game_State
	duel_init(&s)
	s.fighters[1].state = .Walk_B
	inject_attack(&s.fighters[0], 9)
	step(&s, {{}, P2_BACK})
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Block_Stun)
	x0 := s.fighters[1].pos.x // after the (walk-back) step that was blocked
	for _ in 0 ..< 40 {step(&s, {{}, {}})}
	testing.expect_value(t, s.fighters[1].pos.x - x0, test_push_defender(attack_row(9), .Blocked))
	testing.expect_value(t, s.fighters[0].pos.x - fixed_neg(GAP_STD / 2), fixed_neg(test_push_attacker(attack_row(9)))) // ... and the attacker slides back the rest
}

// A pushed fighter at the arena wall stays inside the arena (and the pair never overlaps).
@(test)
test_block_pushback_at_wall_stays_in_arena :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {ARENA_RADIUS - GAP_STD, 0}
	s.fighters[1].pos = {ARENA_RADIUS, 0}
	update_facing(&s)
	for k in 0 ..< 6 {
		inject_attack(&s.fighters[0], ROW_ABS)
		s.fighters[0].has_hit = 0
		s.fighters[1].state = .Neutral
		step(&s, {{}, {}})
		run(&s, {}, {}, 30)
		testing.expect(t, vec2_length(s.fighters[1].pos) <= ARENA_RADIUS + 4, "outside arena")
		testing.expect(t, check_invariants(&s, -1) == "")
		_ = k
	}
}

// ---- one hit per move, trades, interrupts ----

@(test)
test_block_one_hit_per_move :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		r := duel_run(atk, .Standing)
		testing.expectf(t, r.hits == 1, "%s hit %d times", row.name, r.hits)
	}
	// airborne victim stays in the volume for all the active frames: still one hit
	s: Game_State
	duel_init(&s)
	s.fighters[1].state = .Jump
	s.fighters[1].y = FIXED_ONE / 4
	s.fighters[1].vy = 0
	inject_attack(&s.fighters[0], 9) // Mid (the Absolute would now launch the victim)
	step(&s, {{}, {}})
	testing.expect_value(t, s.fighters[0].out_kind, i32(Hit_Kind.Hit))
	frame := s.fighters[0].out_frame
	run(&s, {}, {}, 8)
	testing.expect_value(t, s.fighters[1].state, Fighter_State.Jump) // air hit: no reaction, the arc continues
	testing.expect_value(t, s.fighters[0].out_frame, frame) // no second result recorded
}

@(test)
test_block_simultaneous_trade_is_symmetric :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		s: Game_State
		duel_init(&s)
		for i in 0 ..< 2 + int(row.startup) + 2 {
			p: Input
			if i == 2 {p = move_input(atk)}
			step(&s, {p, mirror(p)})
		}
		a, b := &s.fighters[0], &s.fighters[1]
		want := row.knockdown ? Fighter_State.Air_Hit : Fighter_State.Hit_Stun
		testing.expect_value(t, a.state, want)
		testing.expect_value(t, b.state, want)
		testing.expect_value(t, a.has_hit, b.has_hit)
		testing.expect_value(t, a.out_kind, b.out_kind)
		testing.expect_value(t, a.pos.x, fixed_neg(b.pos.x))
		testing.expect_value(t, a.stun_len, b.stun_len)
		testing.expect_value(t, a.kd_orient, b.kd_orient)
	}
}

// A hit that lands while the victim is still in startup cancels its move: only the faster one connects.
@(test)
test_block_hit_interrupts_attack :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	for i in 0 ..< 2 + 12 {
		step(&s, {i == 2 ? move_input(9) : Input{}, i == 2 ? Input{.B1} : Input{}}) // P1 d/f+1 Mid (13f) vs P2 jab (10f)
	}
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Hit_Stun)
	testing.expect_value(t, s.fighters[0].atk, i32(0))
	run(&s, {}, {}, 80)
	testing.expect_value(t, s.fighters[0].out_kind, i32(0))
}

// Block stance is kept through the whole blockstun: a Low is blocked by a crouch-block stun but a Mid is not,
// and the reverse for a standing-block stun.
@(test)
test_block_stance_kept_during_blockstun :: proc(t: ^testing.T) {
	cases := [?]struct {
		stance: i32,
		atk:    i32,
		want:   Hit_Kind,
	}{{0, 1, .Blocked}, {0, 9, .Blocked}, {0, ROW_LOW, .Hit}, {1, ROW_LOW, .Blocked}, {1, 9, .Hit}, {1, 1, .Whiff}, {0, ROW_ABS, .Hit}, {1, ROW_ABS, .Hit}}
	for c in cases {
		s: Game_State
		duel_init(&s)
		d := &s.fighters[1]
		d.state = .Block_Stun
		d.stun_len = 30
		d.block_stance = c.stance
		inject_attack(&s.fighters[0], c.atk)
		step(&s, {{}, {}})
		testing.expectf(t, Hit_Kind(s.fighters[0].out_kind) == c.want || (c.want == .Whiff && s.fighters[0].out_kind == 0), "stance %d vs atk %d: %d", c.stance, c.atk, s.fighters[0].out_kind)
	}
}

// ---- HAPPY: starting attacks ----
@(test)
test_happy_atk_starts_from_free_ground_states :: proc(t: ^testing.T) {
	cases := [?]struct {
		st:  Fighter_State,
		inp: Input,
	}{{.Neutral, {}}, {.Walk_F, FWD}, {.Walk_B, BACK}, {.Crouch, {.Down}}, {.Crouch_Block, DB}}
	for c in cases {
		s: Game_State
		init(&s)
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
		update_facing(&s)
		s.fighters[0].state = c.st
		s.fighters[0].down_held = VERT_PENDING_DOWN
		step(&s, {c.inp + {.B3}, {}})
		testing.expectf(t, s.fighters[0].state == .Attack && attack_button(s.fighters[0].atk) == .B3, "%v -> %v", c.st, s.fighters[0].state)
		testing.expect_value(t, s.fighters[0].state_frame, i32(0))
	}
}

@(test)
test_happy_atk_buttons_map_to_rows :: proc(t: ^testing.T) {
	for b, i in ATTACK_BUTTONS {
		s: Game_State
		init(&s)
		step(&s, {{b}, {}})
		testing.expect_value(t, s.fighters[0].atk, i32(i + 1))
		step(&s, {{}, {b}}) // P2's mapping reaches P2 only
		testing.expect_value(t, s.fighters[1].atk, i32(i + 1))
	}
}

// Attack is a lockout: movement is ignored and the move lasts exactly startup + active + recovery.
@(test)
test_happy_atk_lockout_length :: proc(t: ^testing.T) {
	for atk in LEVEL_ROWS {
		row := attack_row(atk)
		s: Game_State
		init(&s)
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
		update_facing(&s)
		x0 := s.fighters[0].pos
		n := 0
		step(&s, {move_input(atk), {}})
		for s.fighters[0].state == .Attack && n < 300 {
			n += 1
			step(&s, {{.Right, .Up}, {}}) // movement input during the move
			if s.fighters[0].state == .Attack {testing.expect_value(t, s.fighters[0].pos, x0)}
		}
		// n counts the steps after the entry step up to and including the exit step: n == steps spent in Attack
		testing.expectf(t, n == int(attack_total(row)), "%s lasted %d want %d", row.name, n, attack_total(row))
		testing.expect_value(t, s.fighters[0].out_kind, i32(Hit_Kind.Whiff)) // nobody was in reach
		testing.expect_value(t, s.fighters[0].out_level, i32(row.level))
	}
}

// A held attack button never re-fires: only the press edge counts.
@(test)
test_happy_atk_held_button_fires_once :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
	update_facing(&s)
	entries := 0
	prev := Fighter_State.Neutral
	for _ in 0 ..< 300 {
		step(&s, {{.B1}, {}})
		if s.fighters[0].state == .Attack && prev != .Attack {entries += 1}
		prev = s.fighters[0].state
	}
	testing.expect_value(t, entries, 1)
}

// Buffer: a press up to ATTACK_BUFFER_FRAMES before the fighter is free still starts the move.
@(test)
test_happy_atk_buffered_through_lockout :: proc(t: ^testing.T) {
	for early in 0 ..= ATTACK_BUFFER_FRAMES + 2 {
		s: Game_State
		init(&s)
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
		update_facing(&s)
		s.fighters[0].state = .Wake_Stand // a lockout with no attack rule (Guard attacks since ADR 0022, Rising since ADR 0034): free again at state_frame WAKE_STAND_FRAMES
		started := -1
		for i in 0 ..< WAKE_STAND_FRAMES + 2 {
			p: Input
			if i == WAKE_STAND_FRAMES - 1 - early {p = {.B1}}
			step(&s, {p, {}})
			if started < 0 && s.fighters[0].state == .Attack {started = i}
		}
		if early <= ATTACK_BUFFER_FRAMES {
			testing.expectf(t, started == WAKE_STAND_FRAMES - 1, "early=%d started at %d", early, started)
		} else {
			testing.expectf(t, started < 0, "early=%d should be lost (started %d)", early, started)
		}
	}
}

// ---- SAD: attacks that must not start ----
@(test)
test_sad_atk_ignored_in_committed_states :: proc(t: ^testing.T) {
	for st in ([?]Fighter_State{.Sidestep, .Dash_F, .Backdash, .Pre_Jump, .Jump, .Hit_Stun, .Block_Stun}) { // Sidewalk, Run and Guard start attacks since ADR 0022 (trans2 tests)
		s: Game_State
		init(&s)
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
		update_facing(&s)
		f := &s.fighters[0]
		f.state = st
		f.state_frame = -30 // far from any exit
		f.stun_len = 60
		if st == .Jump {f.y = FIXED_ONE / 4; f.vy = JUMP_VY / 2}
		if st == .Pre_Jump {f.prejump_len = PREJUMP_FRAMES}
		step(&s, {{.B1, .Up}, {}})
		testing.expectf(t, f.state != .Attack, "%v started an attack", st)
	}
}

// Attack buttons are not directions: mashing all four never produces a dash / sidestep / jump / crouch / walk.
@(test)
test_sad_atk_button_is_not_a_direction :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	x0 := s.fighters[0].pos
	seen: bit_set[Fighter_State]
	for i in 0 ..< 200 {
		b := attack_button(i32(i % 4 + 1))
		step(&s, {i % 3 == 0 ? Input{b} : Input{.B1, .B2, .B3, .B4}, {}})
		seen += {s.fighters[0].state}
	}
	testing.expectf(t, seen <= {.Neutral, .Attack} && .Attack in seen, "states seen: %v", seen)
	testing.expect_value(t, s.fighters[0].pos, x0)
	testing.expect_value(t, s.fighters[0].tap_dir, i32(TAP_NONE))
}

// A movement double-tap still works next to an attack that happened earlier (the attack does not poison the tracker).
@(test)
test_sad_atk_does_not_break_following_dash :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {fixed_neg(FIXED_ONE * 5), 0}
	update_facing(&s)
	step(&s, {{.B1}, {}})
	run(&s, {}, {}, int(attack_total(attack_row(1))) + 20)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	step(&s, {FWD, {}})
	step(&s, {{}, {}})
	step(&s, {FWD, {}})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Dash_F)
}

// ---- POISON ----
@(test)
test_poison_atk_corrupted_combat_fields :: proc(t: ^testing.T) {
	muts := [?]Mutation {
		{"atk=MAX Attack", proc(f: ^Fighter) {f.state = .Attack; f.atk = max(i32)}},
		{"atk=MIN Attack", proc(f: ^Fighter) {f.state = .Attack; f.atk = min(i32)}},
		{"atk=0 Attack", proc(f: ^Fighter) {f.state = .Attack; f.atk = 0}},
		{"atk=3 Neutral", proc(f: ^Fighter) {f.atk = 3}},
		{"has_hit=MAX", proc(f: ^Fighter) {f.state = .Attack; f.atk = 2; f.has_hit = max(i32)}},
		{"has_hit=MIN", proc(f: ^Fighter) {f.has_hit = min(i32)}},
		{"stun_len=MAX Hit_Stun", proc(f: ^Fighter) {f.state = .Hit_Stun; f.stun_len = max(i32)}},
		{"stun_len=MIN Block_Stun", proc(f: ^Fighter) {f.state = .Block_Stun; f.stun_len = min(i32)}},
		{"stun_len=0 Hit_Stun", proc(f: ^Fighter) {f.state = .Hit_Stun; f.stun_len = 0}},
		{"block_stance=MAX", proc(f: ^Fighter) {f.state = .Block_Stun; f.stun_len = 9; f.block_stance = max(i32)}},
		{"push_left=MAX", proc(f: ^Fighter) {f.state = .Hit_Stun; f.stun_len = 9; f.push_left = FIXED_MAX}},
		{"push_left=MIN", proc(f: ^Fighter) {f.state = .Block_Stun; f.stun_len = 9; f.push_left = FIXED_MIN}},
		{"out_*=MAX", proc(f: ^Fighter) {f.out_kind, f.out_level, f.out_frame = max(i32), max(i32), max(i32)}},
		{"out_*=MIN", proc(f: ^Fighter) {f.out_kind, f.out_level, f.out_frame = min(i32), min(i32), min(i32)}},
		{"Jump + Attack fields", proc(f: ^Fighter) {f.state = .Jump; f.y = 1; f.vy = JUMP_VY; f.atk = 2; f.has_hit = 1}},
	}
	for m, mi in muts {
		for target in 0 ..< 3 {
			for rep in 0 ..< 4 {
				seed := u64(5000 + mi * 100 + target * 10 + rep)
				r := rng_seed(seed)
				s: Game_State
				init(&s)
				for i in 0 ..< 2 {
					if target == i || target == 2 {m.f(&s.fighters[i])}
				}
				if !poison_steps(t, &s, &r, seed, 150, 6, m.name) {return}
			}
		}
	}
}

// All 16 raw bits, every frame, from both fighters: only the 8 defined buttons can ever matter.
@(test)
test_poison_atk_all_attack_bits_every_frame :: proc(t: ^testing.T) {
	r := rng_seed(61)
	s, ref: Game_State
	init(&s)
	init(&ref)
	for i in 0 ..< 2000 {
		a, b := u16(su_rand(&r)), u16(su_rand(&r))
		step(&s, {transmute(Input)a, transmute(Input)b})
		step(&ref, {transmute(Input)(a & 0xFF), transmute(Input)(b & 0xFF)})
		if msg := check_invariants(&s, i + 1); msg != "" {
			su_fail(t, msg, 61, i, &s)
			return
		}
	}
	testing.expect(t, s == ref)
}

// ---- ZERO ----
@(test)
test_zero_atk_uninitialised_state_with_attacks :: proc(t: ^testing.T) {
	s: Game_State // never init()ed: face 0
	r := rng_seed(9)
	for i in 0 ..< 500 {
		step(&s, {transmute(Input)(u16(su_rand(&r)) & 0xFF), transmute(Input)(u16(su_rand(&r)) & 0xFF)})
		if i >= 3 {
			if msg := check_invariants(&s, -1); msg != "" {
				su_fail(t, msg, 9, i, &s)
				return
			}
		}
	}
}

// ---- CHAOS ----
atk_fuzz_pair :: proc() -> (fz: [2]Fuzzer) {
	fz[0].attacks = true
	fz[1].attacks = true
	return
}

@(test)
test_chaos_atk_invariants_every_frame :: proc(t: ^testing.T) {
	seen: bit_set[Fighter_State]
	hits, blocks, whiffs := 0, 0, 0
	for sd in 0 ..< chaos_seeds() {
		seed := u64(7000 + sd)
		r := rng_seed(seed)
		fz := atk_fuzz_pair()
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
			seen += {s.fighters[0].state, s.fighters[1].state}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
			for k in 0 ..< 2 {
				f := &s.fighters[k]
				if f.out_frame == f.hist_n && f.out_kind != 0 {
					switch Hit_Kind(f.out_kind) {
					case .Hit:
						hits += 1
					case .Blocked:
						blocks += 1
					case .Whiff:
						whiffs += 1
					case .None:
					}
				}
			}
		}
	}
	want := bit_set[Fighter_State]{.Attack, .Hit_Stun}
	testing.expectf(t, seen >= want, "attack fuzz never reached %v", want - seen)
	fmt.printf("[chaos atk] hits=%d blocks=%d whiffs=%d seen=%v\n", hits, blocks, whiffs, seen)
}

// Mirrored inputs give mirrored results every frame, trades included (no player-index bias).
@(test)
test_chaos_atk_mirror_symmetry :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(7100 + sd)
		r := rng_seed(seed)
		fz: Fuzzer
		fz.attacks = true
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			a := fz_next(&fz, &r)
			step(&s, {a, mirror(a)})
			p1, p2 := &s.fighters[0], &s.fighters[1]
			same := p2.pos.x == fixed_neg(p1.pos.x) && p2.pos.z == p1.pos.z && p1.state == p2.state && p1.y == p2.y
			same &&= p1.state_frame == p2.state_frame && p1.atk == p2.atk && p1.has_hit == p2.has_hit
			same &&= p1.stun_len == p2.stun_len && p1.block_stance == p2.block_stance && p1.push_left == p2.push_left
			same &&= p1.out_kind == p2.out_kind && p1.out_level == p2.out_level
			if !same {
				su_fail(t, "combat mirror asymmetry", seed, i, &s)
				return
			}
		}
	}
}

// A fighter whose opponent is never given an attack button is never hit, blocked or stunned.
@(test)
test_chaos_atk_no_attacker_no_stun :: proc(t: ^testing.T) {
	r := rng_seed(7200)
	fz: [2]Fuzzer
	fz[1].attacks = true // P2 may attack, P1 may not
	s: Game_State
	init(&s)
	for i in 0 ..< CHAOS_SEG * chaos_seeds() {
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
		if s.fighters[1].state == .Hit_Stun || s.fighters[1].state == .Block_Stun || s.fighters[0].out_kind != 0 {
			su_fail(t, "P2 was stunned / P1 recorded a result without attacking", 7200, i, &s)
			return
		}
	}
}

// ---- SYNC: deterministic replay / rollback with attacks in the script ----
atk_golden_run :: proc(frames: int, restore_at := -1) -> (s: Game_State, snap_hash: u64) {
	r := rng_seed(424245)
	fz := atk_fuzz_pair()
	init(&s)
	inputs := make([dynamic][2]Input, 0, frames, context.temp_allocator)
	for _ in 0 ..< frames {
		append(&inputs, [2]Input{fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
	}
	snap: Game_State
	for i in 0 ..< frames {
		if i == restore_at {snap = s}
		step(&s, inputs[i])
	}
	if restore_at >= 0 {
		// roll back to the snapshot and replay the same inputs
		s = snap
		for i in restore_at ..< frames {
			step(&s, inputs[i])
		}
		snap_hash = state_hash(&snap)
	}
	return
}

@(test)
test_sync_atk_two_runs_identical :: proc(t: ^testing.T) {
	a, _ := atk_golden_run(900)
	b, _ := atk_golden_run(900)
	testing.expect(t, a == b)
	testing.expect_value(t, state_hash(&a), state_hash(&b))
}

@(test)
test_sync_atk_rollback_equivalence :: proc(t: ^testing.T) {
	ref, _ := atk_golden_run(900)
	for at in ([?]int{1, 37, 120, 333, 640, 899}) {
		got, _ := atk_golden_run(900, at)
		testing.expectf(t, got == ref, "rollback from frame %d diverged", at)
	}
}

// The scripted fight actually contains combat (otherwise the golden proves nothing).
@(test)
test_sync_atk_script_contains_combat :: proc(t: ^testing.T) {
	r := rng_seed(424245)
	fz := atk_fuzz_pair()
	s: Game_State
	init(&s)
	seen: bit_set[Fighter_State]
	for _ in 0 ..< 900 {
		step(&s, {fz_next(&fz[0], &r), fz_next(&fz[1], &r)})
		seen += {s.fighters[0].state, s.fighters[1].state}
	}
	testing.expect(t, seen >= {.Attack, .Hit_Stun}, "golden script has no combat")
}

// ---- SMOKE ----
@(test)
test_smoke_atk_golden_hash :: proc(t: ^testing.T) {
	a, _ := atk_golden_run(900)
	testing.expectf(t, state_hash(&a) == GOLDEN_COMBAT_HASH, "combat golden changed: 0x%x", state_hash(&a))
	testing.expectf(t, legacy_hash(&a) == LEGACY_COMBAT_HASH, "ADR 0034: the pre-0034 layout of the combat script changed: 0x%x", legacy_hash(&a))
}

@(test)
test_smoke_atk_combat_states_reachable :: proc(t: ^testing.T) {
	testing.expect(t, duel_run(1, .Standing).saw_hit)
	testing.expect(t, duel_run(1, .Standing_Back).saw_block)
}

@(test)
test_smoke_atk_table_sane :: proc(t: ^testing.T) {
	rows := ATTACKS
	for row, i in rows {
		testing.expectf(t, row.startup >= 1 && row.active >= 1 && row.recovery >= 0, "%s frames", row.name)
		testing.expectf(t, row.hitstun > 0, "%s hitstun", row.name)
		testing.expectf(t, row.level == .Absolute || row.blockstun > 0, "%s blockstun", row.name)
		testing.expectf(t, row.pushback >= 0 && row.reach > 0 && row.radius > 0, "%s geometry", row.name)
		testing.expectf(t, row.hitstun <= STUN_CAP && attack_total(row) < 200, "%s caps", row.name)
		testing.expect_value(t, attack_row(i32(i + 1)).name, row.name)
	}
	testing.expect_value(t, rows[0].level, Hit_Level.High)
	testing.expect_value(t, rows[8].level, Hit_Level.Mid) // d/f+1 (the old button-2 Mid, replaced in Phase 1)
	testing.expect_value(t, rows[2].level, Hit_Level.High) // 3, the high kick (Phase 2)
	testing.expect_value(t, rows[ROW_LOW - 1].level, Hit_Level.Low)
	testing.expect_value(t, rows[ROW_ABS - 1].level, Hit_Level.Absolute)
	// Absolute is the slowest (and longest hitstun); the jab is the fastest
	testing.expect(t, rows[ROW_ABS - 1].startup >= 40 && rows[ROW_ABS - 1].hitstun == 40 && rows[ROW_ABS - 1].hitstun > rows[8].hitstun && rows[0].startup < rows[8].startup)
}

// ---- INTEG: real input paths (no state injection) ----
// Run>... Guard reached from a Sidestep via the cancel table blocks High/Mid like a standing block.
@(test)
test_integ_atk_real_guard_cancel_blocks :: proc(t: ^testing.T) {
	s: Game_State
	duel_init(&s)
	blocked := false
	for i in 0 ..< 24 {
		pd: Input
		switch i {
		case 0, 2:
			pd = {.Up} // u,u -> Sidestep (entered step 2)
		case 9:
			pd = P2_BACK // SS>Guard at sidestep frame >= 6 (step 8+)
		}
		pa: Input
		if i == 5 {pa = {.B1}} // jab active at step 14, inside the 8f guard (steps 9..16)
		step(&s, {pa, pd})
		if s.fighters[1].state == .Block_Stun {blocked = true}
	}
	testing.expect(t, blocked, "Guard (real cancel) did not block the jab")
}

// Walking back into the wall while the attacker pressures: High / Mid are blocked, Low and Absolute connect.
@(test)
test_integ_atk_pressure_string_at_wall :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	s.fighters[0].pos = {ARENA_RADIUS - GAP_STD, 0}
	s.fighters[1].pos = {ARENA_RADIUS, 0}
	update_facing(&s)
	order := LEVEL_ROWS
	want := [?]Hit_Kind{.Blocked, .Blocked, .Hit, .Hit}
	for atk, k in order {
		for _ in 0 ..< 120 { // hold back, wait for both fighters to be free
			step(&s, {{}, P2_BACK})
			if s.fighters[0].state == .Neutral && s.fighters[1].state == .Walk_B {break}
		}
		step(&s, {move_input(atk), P2_BACK})
		for _ in 0 ..< 80 {
			step(&s, {{}, P2_BACK})
		}
		testing.expectf(t, Hit_Kind(s.fighters[0].out_kind) == want[k], "after atk %d: %v want %v", atk, Hit_Kind(s.fighters[0].out_kind), want[k])
		testing.expect(t, check_invariants(&s, -1) == "")
	}
}

// Frame advantage is derived, not typed: advantage = startup + stun - total - 1, measured from real steps.
@(test)
test_integ_atk_frame_advantage_measured :: proc(t: ^testing.T) {
	for atk in ([?]i32{1, 9, 3}) {
		row := attack_row(atk)
		for blocked in ([?]bool{false, true}) {
			if blocked && row.level == .Absolute {continue}
			s: Game_State
			duel_init(&s)
			inp: Input
			if blocked {
				s.fighters[1].state = row.level == .Low ? .Crouch_Block : .Walk_B
				inp = row.level == .Low ? P2_DB : P2_BACK
			}
			inject_attack(&s.fighters[0], atk)
			// step 0 = the contact step; first step each fighter is free again
			free0, free1 := -1, -1
			for i in 0 ..< 200 {
				step(&s, {{}, inp})
				a, d := s.fighters[0].state, s.fighters[1].state
				if free0 < 0 && a != .Attack {free0 = i}
				if free1 < 0 && d != .Hit_Stun && d != .Block_Stun && i > 0 {free1 = i}
				if free0 >= 0 && free1 >= 0 {break}
			}
			stun := blocked ? row.blockstun : row.hitstun
			want := int(row.startup + stun - attack_total(row) - 1)
			testing.expectf(t, free1 - free0 == want, "%s blocked=%v advantage %d want %d", row.name, blocked, free1 - free0, want)
		}
	}
}
