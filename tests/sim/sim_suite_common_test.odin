package sim_tests

// Shared helpers for the categorized movement suite (sim_suite_*_test.odin).
// Categories are encoded in the test name prefix: test_happy_, test_sad_, test_poison_,
// test_chaos_, test_integ_, test_smoke_, test_sync_, test_zero_, test_ladder_.
// See docs/systems/movement.md (section 11).

import "core:fmt"
import "core:testing"

// Total fuzz frames budget per fuzz test (scaled per test). `make fuzz` raises it.
FUZZ_ITERS :: #config(FUZZ_ITERS, 30000)

// ---- deterministic seeded xorshift64* (no wall clock anywhere) ----
Rng :: struct {
	s: u64,
}

rng_seed :: proc(seed: u64) -> Rng {
	r := Rng{seed * 0x9E3779B97F4A7C15 + 0x1234567}
	if r.s == 0 {r.s = 0xDEADBEEF}
	for _ in 0 ..< 4 {_ = su_rand(&r)}
	return r
}

su_rand :: proc(r: ^Rng) -> u64 {
	x := r.s
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	r.s = x
	return x * 0x2545F4914F6CDD1D
}

// 0 ..< n
su_below :: proc(r: ^Rng, n: int) -> int {
	return int((su_rand(r) >> 20) % u64(n))
}

su_chance :: proc(r: ^Rng, pct: int) -> bool {
	return su_below(r, 100) < pct
}

// ---- weighted input fuzzer: queues short patterns (taps, double taps, chords, holds, mashes) ----
DIRS_4 :: [4]Input{{.Up}, {.Down}, {.Left}, {.Right}}

Fuzzer :: struct {
	q:       [64]Input,
	qn:      int,
	qi:      int,
	attacks: bool, // false (default): attack bits are masked off, so movement tests never get hit; true = full fuzz
}

ATTACK_MASK :: Input{.B1, .B2, .B3, .B4}

fz_push :: proc(f: ^Fuzzer, i: Input, n := 1) {
	for _ in 0 ..< n {
		if f.qn < len(f.q) {
			f.q[f.qn] = i
			f.qn += 1
		}
	}
}

fz_refill :: proc(f: ^Fuzzer, r: ^Rng) {
	f.qn, f.qi = 0, 0
	dirs := DIRS_4
	d := dirs[su_below(r, 4)]
	d2 := dirs[su_below(r, 4)]
	switch su_below(r, 100) {
	case 0 ..< 12: // idle
		fz_push(f, {}, 1 + su_below(r, 12))
	case 12 ..< 32: // hold a direction
		fz_push(f, d, 1 + su_below(r, 30))
	case 32 ..< 52: // double tap with a gap near the windows (1..14)
		fz_push(f, d, 1 + su_below(r, 3))
		fz_push(f, {}, 1 + su_below(r, 13))
		fz_push(f, d, 1 + su_below(r, 14))
	case 52 ..< 62: // triple tap
		for _ in 0 ..< 3 {
			fz_push(f, d, 1 + su_below(r, 2))
			fz_push(f, {}, 1 + su_below(r, 5))
		}
	case 62 ..< 72: // chord (two dirs, possibly opposing = SOCD) held
		fz_push(f, d + d2, 1 + su_below(r, 14))
	case 72 ..< 82: // mash: random dir every frame
		for _ in 0 ..< 4 + su_below(r, 12) {
			fz_push(f, dirs[su_below(r, 4)])
		}
	case 82 ..< 90: // d/b-ish combos (down + horizontal) toggles for KBD-like play
		fz_push(f, {.Down} + (su_chance(r, 50) ? Input{.Left} : Input{.Right}), 1 + su_below(r, 10))
		fz_push(f, su_chance(r, 50) ? Input{.Down} : Input{}, 1 + su_below(r, 3))
	case 90 ..< 96: // random raw 8-bit including attack buttons
		for _ in 0 ..< 1 + su_below(r, 8) {
			fz_push(f, transmute(Input)(u16(su_rand(r)) & ALL_BUTTONS_MASK))
		}
	case 96 ..< 98: // attack tap(s) while holding a direction (only reaches the sim when fz.attacks)
		ab := ATTACK_BUTTONS
		for _ in 0 ..< 1 + su_below(r, 3) {
			fz_push(f, d + {ab[su_below(r, 4)]}, 1 + su_below(r, 2))
			fz_push(f, d, su_below(r, 4))
		}
	case:
		fz_push(f, d + Input{.B1}, 1 + su_below(r, 6))
	}
}

fz_next :: proc(f: ^Fuzzer, r: ^Rng) -> Input {
	if f.qi >= f.qn {fz_refill(f, r)}
	i := f.q[f.qi]
	f.qi += 1
	if !f.attacks {i -= ATTACK_MASK}
	return i
}

// ---- state dump + invariants ----
dump_fighter :: proc(f: ^Fighter) -> string {
	return fmt.tprintf(
		"st=%v sf=%d pos=(%d,%d) y=%d vy=%d face=(%d,%d) tap=%d/%d hold=%d pj=%d sc=%d dh=%d hist_n=%d mark=%d lc=%d side=%d",
		f.state, f.state_frame, f.pos.x, f.pos.z, f.y, f.vy, f.face.x, f.face.z, f.tap_dir, f.tap_timer,
		f.hold_age, f.prejump_len, f.side_chain, f.down_held, f.hist_n, f.cancel_mark, f.last_cancel, f.side_dir,
	)
}

su_fail :: proc(t: ^testing.T, what: string, seed: u64, frame: int, s: ^Game_State, loc := #caller_location) {
	testing.expectf(
		t,
		false,
		"%s | seed=%d frame=%d\n  P1: %s\n  P2: %s",
		what,
		seed,
		frame,
		dump_fighter(&s.fighters[0]),
		dump_fighter(&s.fighters[1]),
		loc = loc,
	)
}

state_valid :: proc(st: Fighter_State) -> bool {
	return int(st) >= 0 && int(st) <= int(max(Fighter_State))
}

// Returns "" if every documented invariant holds, else the name of the first violated one.
// steps >= 0: the state was produced from init() by exactly that many steps (exact counter checks).
// steps < 0: "loose" mode for poisoned / hand-built states (bounds only, no counter equalities).
check_invariants :: proc(s: ^Game_State, steps: int) -> string {
	TOL :: FIXED_ONE / 256
	OVERLAP_TOL :: FIXED_ONE / 256 // documented tolerance; wall resolution converges within the step (WALL_ITERS)
	exact := steps >= 0
	if exact && int(s.frame) != steps {return "frame counter != steps"}
	d := dist(s)
	if d < PUSHBOX_MIN_DIST - OVERLAP_TOL {return "fighters overlap beyond tolerance"}
	table := CANCEL_TABLE
	for &f in s.fighters {
		if !state_valid(f.state) {return "state enum out of range"}
		if vec2_length(f.pos) > ARENA_RADIUS + TOL {return "outside arena"}
		if f.y < 0 {return "y < 0"}
		airborne := f.state == .Jump || f.state == .Air_Hit
		if !airborne && f.y != 0 {return "y != 0 while not Jump / Air_Hit"}
		if !airborne && (f.vy != 0 || f.jump_d != {}) {return "air velocity outside Jump / Air_Hit"}
		if is_grounded_state(f.state) && f.kd_orient != i32(f.state) {return "grounded state without its own kd_orient"}
		if is_knockdown_state(f.state) != (f.kd_orient != 0) {return "kd_orient set outside the knockdown loop (or missing in it)"}
		if f.kd_orient != 0 && !is_grounded_state(Fighter_State(f.kd_orient)) {return "kd_orient is not a grounded state"}
		if f.state == .Kd_Bounce && f.state_frame > KD_BOUNCE_FRAMES {return "Kd_Bounce overstays KD_BOUNCE_FRAMES"}
		if is_grounded_state(f.state) && f.state_frame > f.kd_stay {return "grounded overstays kd_stay"}
		if is_knockdown_state(f.state) != (f.kd_stay != 0) {return "kd_stay set outside the knockdown loop (or missing in it)"}
		if f.kd_stay < 0 || f.kd_stay > KD_STAY_DEBUG_FRAMES {return "kd_stay out of range"}
		if is_roll_state(f.state) && (f.kd_stay < 1 || f.kd_stay > ROLL_CHAIN_MAX) {return "roll-chain count out of 1 .. ROLL_CHAIN_MAX"}
		if f.state == .Crouch_Dash && f.state_frame > CROUCH_DASH_FRAMES {return "Crouch_Dash overstays CROUCH_DASH_FRAMES"}
		if f.state == .Wake_Stand && f.state_frame > WAKE_STAND_FRAMES {return "Wake_Stand overstays WAKE_STAND_FRAMES"}
		// ADR 0014: timed states never overstay; the posture counter exists exactly in the crouch posture; ground-bound states keep y = vy = 0 (checked above)
		if exact && f.state == .Landing && f.state_frame > LANDING_FRAMES {return "Landing overstays LANDING_FRAMES"}
		if exact && f.state == .Bt_Turn && f.state_frame > BT_TURN_FRAMES {return "Bt_Turn overstays BT_TURN_FRAMES"}
		if exact && f.state == .Rising && f.state_frame > WS_WINDOW_FRAMES {return "Rising overstays WS_WINDOW_FRAMES"}
		if (f.state == .Crouch || f.state == .Crouch_Block || f.state == .Crouch_Walk || f.state == .Crouch_Dash || f.state == .Bt_Crouch) && (f.hold_age < 1 || f.hold_age > 32) {return "crouch posture counter out of 1 .. 32"}
		if f.state == .Sidewalk && f.hold_age > SIDEWALK_EASE_FRAMES {return "Sidewalk ease counter above SIDEWALK_EASE_FRAMES"}
		if (f.state == .Bt_Neutral || f.state == .Bt_Walk_Away || f.state == .Bt_Turn || f.state == .Bt_Crouch || f.state == .Landing) && (f.y != 0 || f.vy != 0) {return "back-turned / landing state off the ground"}
		if f.y > JUMP_Y_CAP + 2 * JUMP_VY {return "y above cap"}
		if f.state_frame < STATE_FRAME_FLOOR || f.state_frame > STATE_FRAME_CAP {return "state_frame out of range"}
		// atk: 1..4 exactly in Attack, the row id (5..8) exactly in a wake attack state, 0 elsewhere
		want_atk := f.state == .Attack ? f.atk : wake_attack_id(f.state)
		if f.atk < 0 || f.atk > ATTACK_ROWS || (f.atk != 0) != (f.state == .Attack || wake_attack_id(f.state) != 0) || (f.state != .Attack && f.atk != want_atk) {return "atk inconsistent with state"}
		if f.state == .Attack && !is_move_row(f.atk) {return "atk inconsistent with state"} // a wake row (5..8) is never the atk of Attack
		if f.has_hit < 0 || f.has_hit > 1 || (f.has_hit != 0 && f.state != .Attack && wake_attack_id(f.state) == 0) {return "has_hit outside Attack"}
		if f.stun_len < 0 || f.stun_len > STUN_CAP {return "stun_len out of range"}
		if (f.state == .Hit_Stun || f.state == .Block_Stun) && f.stun_len == 0 {return "stun state without stun_len"}
		if f.block_stance < 0 || f.block_stance > (f.state == .Hit_Stun ? STANCE_HIT_MAX : 1) {return "block_stance out of range"} // Hit_Stun bits: 1 forced crouch (ADR 0023), 2 counter-hit (ADR 0017)
		if f.push_left < 0 || f.push_left > FIXED_ONE {return "push_left out of range"}
		if f.out_kind < 0 || f.out_kind > 3 || f.out_level < 0 || f.out_level > 3 {return "out_kind/out_level out of range"}
		if f.out_frame < 0 || f.out_frame > f.hist_n {return "out_frame out of range"}
		if f.tap_dir < TAP_NONE || f.tap_dir > TAP_DOWN {return "tap_dir out of range"}
		if f.tap_timer < 0 || f.tap_timer > DOUBLE_TAP_WINDOW_VERT {return "tap_timer out of range"}
		if f.hold_age < 0 || f.hold_age > 32 {return "hold_age out of range"}
		if f.prejump_len != 0 && f.prejump_len != PREJUMP_FRAMES && f.prejump_len != PREJUMP_DIAG_FRAMES && f.prejump_len != RE_JUMP_FRAMES {
			return "prejump_len out of range"
		}
		if f.side_chain < 0 || f.side_chain > SIDEWAYS_CHAIN_FRAMES + 1 {return "side_chain out of range"}
		if f.down_held < 0 || f.down_held > VERT_PENDING_DOWN {return "down_held out of range"}
		if f.wr_grace_frames < 0 || f.wr_grace_frames > WR_GRACE_FRAMES {return "wr_grace out of range"}
		if exact && f.hist_n != i32(steps) {return "hist_n != steps"}
		if f.hist_n < 0 {return "hist_n negative"}
		if f.cancel_mark < 0 || f.cancel_mark > f.hist_n {return "cancel_mark out of range"}
		if f.cancel_n < 0 || f.cancel_n > f.hist_n {return "cancel_n out of range"}
		if f.last_cancel < 0 || f.last_cancel > i32(len(table)) {return "last_cancel out of table range"}
		if f.side_dir < -1 || f.side_dir > 1 {return "side_dir out of range"}
		if f.prev_input & ~u32(ALL_BUTTONS_MASK) != 0 {return "prev_input has junk bits"}
		for h in f.input_hist {
			if h & ~u16(ALL_BUTTONS_MASK) != 0 {return "input_hist has junk bits"}
		}
		for h in f.input_hist48 {
			if h & ~u16(ALL_BUTTONS_MASK) != 0 {return "input_hist48 has junk bits"}
		}
		if f.free_mark < 0 || f.free_mark > f.hist_n {return "free_mark out of range"}
		fl := vec2_length(f.face)
		if f.state != .Jump && (fl < FIXED_ONE - FIXED_ONE / 32 || fl > FIXED_ONE + FIXED_ONE / 32) {return "face not unit length"}
	}
	return ""
}

// ---- P1 scripting with P2 idle; records P1 states ----
TR_MAX :: 1024
Tr :: struct {
	st: [TR_MAX]Fighter_State,
	sf: [TR_MAX]i32, // state_frame after the step
	lc: [TR_MAX]i32, // last_cancel after the step
	n:  int,
}

// Steps P1 through `segs` (P2 idle) recording state after each step.
su_play :: proc(s: ^Game_State, segs: []Seg, tr: ^Tr) {
	for g in segs {
		for _ in 0 ..< g.n {
			step(s, {g.inp, {}})
			if tr.n < TR_MAX {
				tr.st[tr.n] = s.fighters[0].state
				tr.sf[tr.n] = s.fighters[0].state_frame
				tr.lc[tr.n] = s.fighters[0].last_cancel
				tr.n += 1
			}
		}
	}
}

// Index (step number, 0-based) of the first step >= from whose state is `st`, else -1.
su_first :: proc(tr: ^Tr, st: Fighter_State, from := 0) -> int {
	for i in from ..< tr.n {
		if tr.st[i] == st {return i}
	}
	return -1
}

// Number of distinct entries (transitions into) of `st`.
su_entries :: proc(tr: ^Tr, st: Fighter_State) -> (n: int) {
	for i in 0 ..< tr.n {
		if tr.st[i] == st && (i == 0 || tr.st[i - 1] != st) {n += 1}
	}
	return
}

// Frames spent in any state of `set`.
su_frames_in :: proc(tr: ^Tr, set: bit_set[Fighter_State]) -> (n: int) {
	for i in 0 ..< tr.n {
		if tr.st[i] in set {n += 1}
	}
	return
}

// Fixed-capacity Seg builder (no allocation).
Segs :: struct {
	a:     [96]Seg,
	n:     int,
	steps: int, // total frames queued so far (= index of the next step)
}

sg :: proc(b: ^Segs, i: Input, n := 1) {
	b.a[b.n] = {i, n}
	b.n += 1
	b.steps += n
}

// Idle until the next queued frame is step `at` (0-based).
sg_until :: proc(b: ^Segs, at: int) {
	if at > b.steps {sg(b, {}, at - b.steps)}
}

// Press for one frame at step `at` (idle before).
sg_at :: proc(b: ^Segs, at: int, i: Input, n := 1) {
	sg_until(b, at)
	sg(b, i, n)
}

// A double tap with press-to-press distance `gap`: press 1f, release gap-1 frames, press `hold2` frames.
sg_dtap :: proc(b: ^Segs, d: Input, gap: int, hold2 := 1) {
	sg(b, d, 1)
	if gap > 1 {sg(b, {}, gap - 1)}
	sg(b, d, hold2)
}

// Compressed state run-length trace, e.g. "Neutral x3 Backdash x18".
su_runs :: proc(tr: ^Tr) -> string {
	out := ""
	i := 0
	for i < tr.n {
		j := i
		for j < tr.n && tr.st[j] == tr.st[i] {j += 1}
		out = fmt.tprintf("%s %v@%d x%d", out, tr.st[i], i, j - i)
		i = j
	}
	return out
}

// P1 entered `st` exactly on step `at` (0-based) and was not in it the step before.
expect_entry :: proc(t: ^testing.T, tr: ^Tr, st: Fighter_State, at: int, what: string, loc := #caller_location) {
	ok := at >= 0 && at < tr.n && tr.st[at] == st && (at == 0 || tr.st[at - 1] != st)
	testing.expectf(t, ok, "%s: expected entry into %v at step %d, got trace:%s", what, st, at, su_runs(tr), loc = loc)
}

// Plain-key shorthands used by the scripts below.
KU :: Input{.Up}
KD :: Input{.Down}
DB :: Input{.Down, .Left} // P1 down+back

// Fresh state, plays `b` as P1 (P2 idle), records the trace.
su_exec :: proc(b: ^Segs, tr: ^Tr) -> (s: Game_State) {
	init(&s)
	su_play(&s, b.a[:b.n], tr)
	return
}

// Common prefixes. Each returns the entry step E of the source state (state entered on step E).
pre_backdash :: proc(b: ^Segs) -> int { // b,b: Backdash entered on step 2
	sg(b, BACK)
	sg(b, {})
	sg(b, BACK)
	return 2
}
pre_dash :: proc(b: ^Segs) -> int { // f,f: Dash_F entered on step 2
	sg(b, FWD)
	sg(b, {})
	sg(b, FWD)
	return 2
}
pre_sidestep :: proc(b: ^Segs) -> int { // u,u: Pre_Jump x2 then Sidestep entered on step 2
	sg(b, KU)
	sg(b, {})
	sg(b, KU)
	return 2
}
