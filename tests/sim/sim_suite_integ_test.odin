package sim_tests

// CATEGORY 5 (INTEGRATION CHAOS): all subsystems interacting under fuzz (ring buffer, tap trackers, cancel
// table, pending windows, body push, arena wall, jumps) with random snapshot/restore points, plus the
// fixed-timestep accumulator and key-latch models of src/main.odin.
// Run only these: make test-cat CAT=integ

import "core:fmt"
import "core:strings"
import "core:testing"

MAIN_SRC :: #load("../../src/main.odin", string)

Step_In :: struct {
	inp:  [2]Input,
	poke: u8, // 0 none; 1 both at the wall; 2 touching; 3 far apart; 4 P1 at wall, P2 on top of P1
}

apply_poke :: proc(s: ^Game_State, poke: u8, r: u64) {
	ang := r % 4
	switch poke {
	case 1:
		sgn := ang % 2 == 0 ? Fixed(1) : Fixed(-1)
		s.fighters[0].pos = {sgn * (ARENA_RADIUS - FIXED_ONE / 8), 0}
		s.fighters[1].pos = {sgn * (ARENA_RADIUS - FIXED_ONE), 0}
	case 2:
		s.fighters[0].pos = {fixed_neg(PUSHBOX_MIN_DIST / 2), FIXED_ONE}
		s.fighters[1].pos = {PUSHBOX_MIN_DIST / 2, FIXED_ONE}
	case 3:
		s.fighters[0].pos = {fixed_neg(FIXED_ONE * 3), 0}
		s.fighters[1].pos = {FIXED_ONE * 3, 0}
	case 4:
		s.fighters[0].pos = {ARENA_RADIUS, 0}
		s.fighters[1].pos = {ARENA_RADIUS, 0}
	}
	update_facing(s)
}

make_script :: proc(out: []Step_In, seed: u64) {
	r := rng_seed(seed)
	fz: [2]Fuzzer
	for i in 0 ..< len(out) {
		out[i].inp = {fz_next(&fz[0], &r), fz_next(&fz[1], &r)}
		out[i].poke = 0
		if su_below(&r, 120) == 0 {
			out[i].poke = u8(1 + su_below(&r, 4))
		}
	}
}

SCRIPT_LEN :: 700

// ring buffer + everything else vs a shadow history; random snapshot/restore replay => identical hash
@(test)
test_integ_snapshot_restore_and_ring_shadow :: proc(t: ^testing.T) {
	script: [SCRIPT_LEN]Step_In
	for sd in 0 ..< max(chaos_seeds(), 4) {
		seed := u64(5000 + sd)
		make_script(script[:], seed)
		rr := rng_seed(seed ~ 0xABCDEF)
		save_at := su_below(&rr, SCRIPT_LEN - 50)
		s, snap: Game_State
		init(&s)
		shadow: [2][SCRIPT_LEN + 1]u16
		for i in 0 ..< SCRIPT_LEN {
			if i == save_at {snap = s}
			apply_poke(&s, script[i].poke, u64(i))
			step(&s, script[i].inp)
			for p in 0 ..< 2 {
				shadow[p][i] = transmute(u16)canonical_input(script[i].inp[p]) // the ring holds the canonical pad (ADR 0018): L+R / U+D are neutral
				for ago in 0 ..< min(i + 1, HIST_LEN) {
					got := transmute(u16)hist_input(&s.fighters[p], ago)
					if got != shadow[p][i - ago] {
						su_fail(t, fmt.tprintf("ring slot ago=%d P%d got %x want %x", ago, p + 1, got, shadow[p][i - ago]), seed, i, &s)
						return
					}
				}
			}
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
		}
		final := state_hash(&s)
		// restore the mid-run snapshot and replay the identical inputs (and pokes)
		s = snap
		for i in save_at ..< SCRIPT_LEN {
			apply_poke(&s, script[i].poke, u64(i))
			step(&s, script[i].inp)
		}
		testing.expectf(t, state_hash(&s) == final, "seed %d: restore at %d replayed to a different hash", seed, save_at)
	}
}

// Everything (cancel marks, trackers, pending windows) survives a snapshot taken in the middle of a cancel.
@(test)
test_integ_snapshot_inside_buffered_cancel :: proc(t: ^testing.T) {
	// b,b -> u,u tapped early: snapshot while the cancel is still buffered (Backdash frame 3)
	b: Segs
	e := pre_backdash(&b)
	sg_at(&b, e + 3, KU)
	sg_at(&b, e + 5, KU)
	sg(&b, {}, 40)
	s: Game_State
	init(&s)
	snap: Game_State
	n := 0
	for g in b.a[:b.n] {
		for _ in 0 ..< g.n {
			if n == e + 4 {snap = s} // first Up already pressed, nothing consumed
			step(&s, {g.inp, {}})
			n += 1
		}
	}
	r := snap
	for i in e + 4 ..< n {
		inp: Input = (i == e + 5) ? KU : Input{}
		step(&r, {inp, {}})
	}
	testing.expect(t, r == s)
	testing.expect_value(t, r.fighters[0].last_cancel, i32(1))
}

// ---- fixed-timestep accumulator (model of main.odin frame_cb) ----
PACE_SIM_DT :: 1.0 / 60.0
PACE_MAX_DT :: 0.1

// Same arithmetic as main.odin: clamp the frame time, accumulate, drain whole ticks.
pace_frame :: proc(acc: ^f64, dt: f64) -> int {
	acc^ += min(dt, PACE_MAX_DT)
	n := 0
	for acc^ >= PACE_SIM_DT {
		n += 1
		acc^ -= PACE_SIM_DT
	}
	return n
}

Pace :: enum {
	Hz60,
	Hz144,
	Hz240,
	Hz30,
	Hz20,
	Spikes,
	Jitter,
	Stutter,
}

pace_dt :: proc(p: Pace, frame: int, r: ^Rng) -> f64 {
	switch p {
	case .Hz60:
		return 1.0 / 60.0
	case .Hz144:
		return 1.0 / 144.0
	case .Hz240:
		return 1.0 / 240.0
	case .Hz30:
		return 1.0 / 30.0
	case .Hz20:
		return 1.0 / 20.0
	case .Spikes:
		return frame % 37 == 36 ? 0.75 : 1.0 / 60.0 // 750 ms hitches -> clamped to 0.1 s
	case .Jitter:
		return 1.0 / 60.0 + f64(su_below(r, 17) - 8) / 1000.0 // 8.7 ms .. 24.7 ms
	case .Stutter:
		return su_chance(r, 50) ? 1.0 / 240.0 : 1.0 / 20.0
	}
	return 1.0 / 60.0
}

PACE_TICKS :: 900

@(test)
test_integ_frame_pacing_same_sim_per_tick :: proc(t: ^testing.T) {
	script: [PACE_TICKS]Step_In
	make_script(script[:], 9001)
	// reference: straight stepping, hash after every tick
	ref: [PACE_TICKS + 1]u64
	{
		s: Game_State
		init(&s)
		ref[0] = state_hash(&s)
		for i in 0 ..< PACE_TICKS {
			apply_poke(&s, script[i].poke, u64(i))
			step(&s, script[i].inp)
			ref[i + 1] = state_hash(&s)
		}
	}
	for p in Pace {
		r := rng_seed(u64(p) + 17)
		s: Game_State
		init(&s)
		acc: f64
		tick := 0
		frames := 0
		real_time: f64
		max_burst := 0
		for tick < PACE_TICKS && frames < 200000 {
			dt := pace_dt(p, frames, &r)
			real_time += dt
			n := pace_frame(&acc, dt)
			max_burst = max(max_burst, n)
			for _ in 0 ..< n {
				if tick >= PACE_TICKS {break}
				apply_poke(&s, script[tick].poke, u64(tick))
				step(&s, script[tick].inp)
				tick += 1
				if state_hash(&s) != ref[tick] {
					su_fail(t, fmt.tprintf("pacing %v diverged at tick %d (render frame %d)", p, tick, frames), 9001, tick, &s)
					return
				}
			}
			frames += 1
		}
		testing.expectf(t, tick == PACE_TICKS, "pacing %v: only %d ticks", p, tick)
		testing.expectf(t, max_burst <= 7, "pacing %v: burst of %d ticks in one render frame", p, max_burst)
		if p != .Spikes {
			// no hitches: ticks track real time within one tick
			testing.expectf(t, abs(real_time * 60.0 - f64(tick)) < 2.0, "pacing %v: %f s real vs %d ticks", p, real_time, tick)
		} else {
			testing.expect(t, real_time * 60.0 > f64(tick) + 50) // the 0.1 s clamp deliberately drops hitch time
		}
	}
}

// Drift guard: the model above must match src/main.odin. If main.odin's loop changes, this fails first.
@(test)
test_integ_main_loop_model_matches_source :: proc(t: ^testing.T) {
	needles := [?]string {
		"SIM_DT :: 1.0 / 60.0",
		"MAX_FRAME_DT :: 0.1",
		"dt := min(stm.sec(stm.diff(now, app.last_ticks)), MAX_FRAME_DT)",
		"app.acc += dt",
		"for app.acc >= SIM_DT {",
		"app.acc -= SIM_DT",
		"(app.keys[i] || app.latch[i])",
		"app.latch = {}",
		"if !e.key_repeat {",
		"app.latch[i] = true",
		"app.keys[i] = false",
	}
	for n in needles {
		testing.expectf(t, strings.contains(MAIN_SRC, n), "main.odin no longer contains %q: update the pacing/latch model in sim_suite_integ_test.odin", n)
	}
}

// ---- key-event latch (model of main.odin sample_input / event_cb) ----
Kb :: struct {
	keys:  [8]bool,
	latch: [8]bool,
}

kb_event :: proc(k: ^Kb, b: Button, down, repeat: bool) {
	if down {
		if !repeat {k.latch[int(b)] = true}
		k.keys[int(b)] = true
	} else {
		k.keys[int(b)] = false
	}
}

kb_sample :: proc(k: ^Kb) -> (inp: Input) {
	for b in Button {
		if k.keys[int(b)] || k.latch[int(b)] {inp += {b}}
	}
	k.latch = {} // main.odin clears the latch right after sampling
	return
}

Key_Ev :: struct {
	t:    f64, // seconds
	b:    Button,
	down: bool,
}

// Plays the event list through render-frame pacing; returns the per-tick input of P1.
kb_play :: proc(evs: []Key_Ev, p: Pace, ticks: int, out: []Input) -> int {
	r := rng_seed(33)
	k: Kb
	acc: f64
	now: f64
	ei := 0
	n := 0
	for frames := 0; n < ticks && frames < 100000; frames += 1 {
		dt := pace_dt(p, frames, &r)
		now += min(dt, PACE_MAX_DT) // events carry real timestamps; spikes use the clamped clock for simplicity
		for ei < len(evs) && evs[ei].t <= now {
			kb_event(&k, evs[ei].b, evs[ei].down, false)
			ei += 1
		}
		acc += min(dt, PACE_MAX_DT)
		for acc >= PACE_SIM_DT && n < ticks {
			out[n] = kb_sample(&k)
			n += 1
			acc -= PACE_SIM_DT
		}
	}
	return n
}

@(test)
test_integ_key_latch_keeps_quick_taps :: proc(t: ^testing.T) {
	// A b,b with 25 ms taps 100 ms apart, then a 3 ms tap of Up. Every pacing pattern must see every tap.
	for p in Pace {
		for dur in ([?]f64{0.003, 0.010, 0.025}) {
			evs := [?]Key_Ev{{0.200, .Left, true}, {0.200 + dur, .Left, false}, {0.300, .Left, true}, {0.300 + dur, .Left, false}}
			inputs: [60]Input
			n := kb_play(evs[:], p, 60, inputs[:])
			testing.expect_value(t, n, 60)
			pressed_ticks := 0
			for i in 0 ..< n {
				if .Left in inputs[i] {pressed_ticks += 1}
			}
			testing.expectf(t, pressed_ticks >= 2 && pressed_ticks <= 8, "pacing %v dur %v: Left seen on %d ticks", p, dur, pressed_ticks)
			s: Game_State
			init(&s)
			seen_bd := false
			for i in 0 ..< n {
				step(&s, {inputs[i], {}})
				seen_bd ||= s.fighters[0].state == .Backdash
			}
			testing.expectf(t, seen_bd, "pacing %v dur %v: b,b with 100 ms spacing did not backdash", p, dur)
		}
	}
}

// Ablation: a tap that starts and ends inside one render frame is invisible to a keys-only sampler
// but is kept by the latch (this is why main.odin has `latch`).
@(test)
test_integ_without_latch_taps_are_lost :: proc(t: ^testing.T) {
	with_latch, keys_only := 0, 0
	k: Kb
	for _ in 0 ..< 100 {
		kb_event(&k, .Up, true, false) // press and release before the tick runs
		kb_event(&k, .Up, false, false)
		if k.keys[int(Button.Up)] {keys_only += 1}
		if .Up in kb_sample(&k) {with_latch += 1}
		testing.expect(t, .Up not_in kb_sample(&k)) // consumed exactly once
	}
	testing.expect_value(t, with_latch, 100)
	testing.expect_value(t, keys_only, 0)
}
