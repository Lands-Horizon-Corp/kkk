package sim_tests

// CATEGORY: SOCD. Opposite cardinals (L+R, U+D) held together are NEUTRAL on the latched input (ADR 0018, roadmap
// Decision 7): canonicalized once at the input boundary in `step`, before the 16-frame ring, prev_input, press edges
// and the double-tap tracker. Stateless, directions only: the buttons B1..B4 are never touched.
// Run only these: make test-cat CAT=socd

import "core:testing"

SOCD_LR :: Input{.Left, .Right}
SOCD_UD :: Input{.Up, .Down}

// Hand-written reference canonicalizer (NOT sim.canonical_input): drops junk, clears an opposing pair.
socd_clean :: proc(i: Input) -> Input {
	v := transmute(Input)(transmute(u16)i & 0xFF)
	if .Left in v && .Right in v {v -= {.Left, .Right}}
	if .Up in v && .Down in v {v -= {.Up, .Down}}
	return v
}

socd_ring_clean :: proc(f: ^Fighter) -> bool {
	for h in f.input_hist {
		i := transmute(Input)h
		if h & ~u16(ALL_BUTTONS_MASK) != 0 || (.Left in i && .Right in i) || (.Up in i && .Down in i) {return false}
	}
	pi := transmute(Input)u16(f.prev_input)
	return f.prev_input & ~u32(ALL_BUTTONS_MASK) == 0 && !(.Left in pi && .Right in pi) && !(.Up in pi && .Down in pi)
}

// ---------------------------------------------------------------- the canonical pad

@(test)
test_socd_canonical_input_exhaustive_all_pad_values :: proc(t: ^testing.T) {
	for v in 0 ..< 0x10000 {
		raw := transmute(Input)u16(v)
		c := canonical_input(raw)
		testing.expectf(t, c == socd_clean(raw), "pad 0x%x: got %v want %v", v, c, socd_clean(raw))
		testing.expectf(t, canonical_input(c) == c, "pad 0x%x: not idempotent", v) // idempotent
		testing.expect(t, !(.Left in c && .Right in c) && !(.Up in c && .Down in c))
		btn := Input{.B1, .B2, .B3, .B4}
		testing.expectf(t, c & btn == raw & btn, "pad 0x%x: buttons changed", v) // buttons are NEVER touched
		testing.expect(t, transmute(u16)c & ~u16(ALL_BUTTONS_MASK) == 0)
		// a lone direction on an axis is kept, an opposing pair clears the whole axis
		testing.expect(t, (.Left in c) == (.Left in raw && .Right not_in raw))
		testing.expect(t, (.Right in c) == (.Right in raw && .Left not_in raw))
		testing.expect(t, (.Up in c) == (.Up in raw && .Down not_in raw))
		testing.expect(t, (.Down in c) == (.Down in raw && .Up not_in raw))
	}
}

@(test)
test_socd_zero_empty_input_is_unchanged :: proc(t: ^testing.T) {
	testing.expect_value(t, canonical_input({}), Input{})
	a, b: Game_State
	init(&a)
	init(&b)
	for _ in 0 ..< 30 {
		step(&a, {})
		step(&b, {Input{}, Input{}})
	}
	testing.expect(t, a == b)
	testing.expect_value(t, a.fighters[0].state, Fighter_State.Neutral)
	testing.expect(t, socd_ring_clean(&a.fighters[0]))
}

@(test)
test_socd_junk_bits_dropped_before_the_ring :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	step(&s, {transmute(Input)u16(0xFFFF), transmute(Input)u16(0xFF00)})
	// 0xFFFF = every bit: L+R and U+D cancel, the four buttons stay
	testing.expect_value(t, hist_input(&s.fighters[0], 0), Input{.B1, .B2, .B3, .B4})
	testing.expect_value(t, hist_input(&s.fighters[1], 0), Input{})
	testing.expect(t, socd_ring_clean(&s.fighters[0]) && socd_ring_clean(&s.fighters[1]))
}

// ---------------------------------------------------------------- f+b and u+d are neutral

@(test)
test_socd_f_plus_b_is_neutral_for_both_sides :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	pos := [2]Vec2{s.fighters[0].pos, s.fighters[1].pos}
	for fr in 0 ..< 60 {
		step(&s, {SOCD_LR, SOCD_LR}) // P1 f+b and P2 f+b (L+R is f+b for both)
		for p in 0 ..< 2 {
			f := &s.fighters[p]
			testing.expectf(t, f.state == .Neutral && f.pos == pos[p] && f.tap_dir == TAP_NONE, "P%d frame %d: %v tap=%d", p + 1, fr, f.state, f.tap_dir)
			testing.expect_value(t, hist_input(f, 0), Input{}) // the ring holds neutral, not L+R
			testing.expect_value(t, f.prev_input, u32(0))
		}
	}
}

@(test)
test_socd_u_plus_d_is_neutral_no_jump_crouch_or_sidestep :: proc(t: ^testing.T) {
	for p in 0 ..< 2 {
		s: Game_State
		init(&s)
		for fr in 0 ..< 60 {
			step(&s, {p == 0 ? SOCD_UD : Input{}, p == 1 ? SOCD_UD : Input{}})
			f := &s.fighters[p]
			testing.expectf(t, f.state == .Neutral && f.down_held == 0 && f.tap_dir == TAP_NONE && f.y == 0, "P%d frame %d: %v", p + 1, fr, f.state)
		}
	}
	// u+d then a lone d: crouch, never a sidestep (nothing was tapped before)
	s: Game_State
	init(&s)
	run(&s, SOCD_UD, {}, 5)
	run(&s, {.Down}, {}, 30)
	testing.expect(t, s.fighters[0].state != .Sidestep && s.fighters[0].state != .Pre_Jump)
}

@(test)
test_socd_dirty_chord_never_taps_or_dashes :: proc(t: ^testing.T) {
	// a rapid mash of L+R / U+D / neutral alone can never register a tap, dash, run or sidestep
	pats := [?][]Input{{SOCD_LR, {}}, {SOCD_UD, {}}, {SOCD_LR, SOCD_UD}, {SOCD_LR, {}, SOCD_LR, {}}, {SOCD_LR + SOCD_UD, {}}}
	for pat, pi in pats {
		for p in 0 ..< 2 {
			s: Game_State
			init(&s)
			for i in 0 ..< 120 {
				x := pat[i % len(pat)]
				step(&s, {p == 0 ? x : Input{}, p == 1 ? x : Input{}})
				f := &s.fighters[p]
				testing.expectf(t, f.state == .Neutral && f.tap_dir == TAP_NONE, "pattern %d P%d frame %d: %v", pi, p + 1, i, f.state)
			}
		}
	}
}

// ---------------------------------------------------------------- releasing one side

@(test)
test_socd_release_one_side_is_a_real_edge_of_the_other :: proc(t: ^testing.T) {
	for p in 0 ..< 2 {
		fwd := p == 0 ? FWD : mirror(FWD)
		back := p == 0 ? BACK : mirror(BACK)
		s: Game_State
		init(&s)
		pad :: proc(p: int, x: Input) -> [2]Input {return {p == 0 ? x : Input{}, p == 1 ? x : Input{}}}
		for _ in 0 ..< 10 {step(&s, pad(p, SOCD_LR))}
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Neutral)
		step(&s, pad(p, fwd)) // release b: f emerges, edge from neutral
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Walk_F)
		testing.expect_value(t, hist_input(&s.fighters[p], 0), fwd)
		testing.expect_value(t, hist_input(&s.fighters[p], 1), Input{})
		// the same from the other side: release f, b emerges
		init(&s)
		for _ in 0 ..< 10 {step(&s, pad(p, SOCD_LR))}
		step(&s, pad(p, back))
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Walk_B)
		// vertical: release d, u emerges from neutral: a real jump edge, same as a clean u
		init(&s)
		for _ in 0 ..< 10 {step(&s, pad(p, SOCD_UD))}
		step(&s, pad(p, {.Up}))
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Pre_Jump)
		// all four held: still neutral, then one of each axis released
		init(&s)
		for _ in 0 ..< 10 {step(&s, pad(p, SOCD_LR + SOCD_UD))}
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Neutral)
		step(&s, pad(p, fwd + Input{.Down}))
		testing.expect_value(t, s.fighters[p].state, Fighter_State.Crouch_Walk)
	}
}

// The pre-ADR-0018 "phantom edge" cases, rewritten for the neutral rule (moved from sim_test.odin).
@(test)
test_socd_no_phantom_edge_dirty_chord_equals_clean_sequence :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	// ADR 0018: f + b is NEUTRAL on the latched input. hold f, add b (n), release b (f again) is the sequence
	// f, n, f: a real double tap, so it dashes exactly like the clean f, n, f (it used to be a "phantom edge" case).
	run(&s, FWD, {}, 1)
	run(&s, FWD + BACK, {}, 1)
	run(&s, FWD, {}, 1)
	clean: Game_State
	init(&clean)
	run(&clean, FWD, {}, 1)
	run(&clean, {}, {}, 1)
	run(&clean, FWD, {}, 1)
	testing.expect(t, s.fighters[0] == clean.fighters[0])
	// but f + b held from neutral is not an f press: no dash, no walk
	init(&s)
	run(&s, FWD + BACK, {}, 1)
	testing.expect(t, s.fighters[0].state != .Dash_F && s.fighters[0].state != .Run && s.fighters[0].state != .Walk_F)
	run(&s, FWD, {}, 20) // releasing b leaves a real f edge from neutral: a plain walk, only the first tap of a pair
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Walk_F)

	// vertical: d, d+u (n), d == d, n, d : same as the clean sequence (a real d double tap)
	init(&s)
	run(&s, {.Down}, {}, 1)
	run(&s, {.Down, .Up}, {}, 1)
	run(&s, {.Down}, {}, 1)
	init(&clean)
	run(&clean, {.Down}, {}, 1)
	run(&clean, {}, {}, 1)
	run(&clean, {.Down}, {}, 1)
	testing.expect(t, s.fighters[0] == clean.fighters[0])
	// u + d held from neutral is nothing; releasing d leaves a real u edge from neutral: jump (same as a clean u)
	init(&s)
	run(&s, {.Up, .Down}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Neutral)
	run(&s, {.Up}, {}, 1)
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Pre_Jump)
}

// ---------------------------------------------------------------- buttons are never touched

@(test)
test_socd_button_chords_untouched_by_direction_cancel :: proc(t: ^testing.T) {
	chords := [?]Input{{.B1, .B2}, {.B3, .B4}, {.B1, .B3}, {.B2, .B4}, {.B1, .B2, .B3, .B4}, {.B1}}
	for c in chords {
		for dirs in ([?]Input{{}, SOCD_LR, SOCD_UD, SOCD_LR + SOCD_UD, {.Left, .Right, .Down}}) {
			s: Game_State
			init(&s)
			step(&s, {c + dirs, c + dirs})
			for p in 0 ..< 2 {
				got := hist_input(&s.fighters[p], 0)
				testing.expectf(t, got & Input{.B1, .B2, .B3, .B4} == c, "chord %v + %v: ring buttons %v", c, dirs, got)
			}
		}
	}
	// a 1+2 chord pressed through L+R keeps both button edges: same state as the chord with no direction
	a, b: Game_State
	duel_init(&a)
	duel_init(&b)
	for _ in 0 ..< 20 {
		step(&a, {Input{.B1, .B2} + SOCD_LR, {}})
		step(&b, {Input{.B1, .B2}, {}})
	}
	testing.expect(t, a == b)
}

// ---------------------------------------------------------------- equivalence, mirror, rollback, fuzz

// A pad stream with opposite cardinals and junk, stepped as-is, equals the same stream with every opposing pair
// removed by hand, frame for frame, bit for bit.
@(test)
test_socd_dirty_stream_equals_hand_stripped_stream :: proc(t: ^testing.T) {
	for sd in 0 ..< max(chaos_seeds(), 4) {
		seed := u64(9000 + sd)
		r := rng_seed(seed)
		a, b: Game_State
		init(&a)
		init(&b)
		hold: [2]Input
		left: [2]int
		for i in 0 ..< CHAOS_SEG {
			for p in 0 ..< 2 {
				if left[p] == 0 {
					hold[p] = transmute(Input)u16(su_rand(&r) & 0xFFFF)
					left[p] = su_below(&r, 8) + 1
				}
				left[p] -= 1
			}
			step(&a, hold)
			step(&b, {socd_clean(hold[0]), socd_clean(hold[1])})
			if a != b {
				su_fail(t, "dirty pads differ from the hand-stripped pads", seed, i, &a)
				return
			}
		}
	}
}

@(test)
test_socd_sync_mirror_p1_p2_symmetric :: proc(t: ^testing.T) {
	for sd in 0 ..< max(chaos_seeds(), 4) {
		seed := u64(9100 + sd)
		r := rng_seed(seed)
		s: Game_State
		init(&s)
		x: Input
		left := 0
		for i in 0 ..< CHAOS_SEG {
			if left == 0 {
				x = transmute(Input)u16(su_rand(&r) & 0xFFFF)
				left = su_below(&r, 8) + 1
			}
			left -= 1
			step(&s, {x, mirror(x)}) // mirror keeps L+R and U+D as they are
			p1, p2 := s.fighters[0], s.fighters[1]
			if p2.pos.x != fixed_neg(p1.pos.x) || p2.pos.z != p1.pos.z || p1.state != p2.state || p1.y != p2.y || p1.state_frame != p2.state_frame || p1.hist_n != p2.hist_n {
				su_fail(t, "mirror asymmetry with opposite cardinals", seed, i, &s)
				return
			}
		}
	}
}

@(test)
test_socd_sync_rollback_through_an_opposite_cardinal_burst :: proc(t: ^testing.T) {
	inputs: [300][2]Input
	r := rng_seed(777)
	for i in 0 ..< len(inputs) {
		for p in 0 ..< 2 {
			burst := i >= 100 && i < 160 // 60 frames of nothing but opposite cardinals and buttons
			v := u16(su_rand(&r) & 0xFFFF)
			if burst {v |= 0x0C // L+R
				if i % 2 == 0 {v |= 0x03} // U+D every other frame
			}
			inputs[i][p] = transmute(Input)v
		}
	}
	ref: Game_State
	init(&ref)
	for i in 0 ..< len(inputs) {step(&ref, inputs[i])}
	for at in ([?]int{1, 99, 100, 101, 130, 159, 160, 250}) {
		s, snap: Game_State
		init(&s)
		for i in 0 ..< len(inputs) {
			if i == at {snap = s}
			step(&s, inputs[i])
		}
		s = snap // roll back to the snapshot and replay the same inputs
		for i in at ..< len(inputs) {step(&s, inputs[i])}
		testing.expectf(t, s == ref && state_hash(&s) == state_hash(&ref), "rollback from frame %d diverged", at)
	}
}

@(test)
test_socd_chaos_random_pads_keep_invariants_and_a_clean_ring :: proc(t: ^testing.T) {
	for sd in 0 ..< chaos_seeds() {
		seed := u64(9200 + sd)
		r := rng_seed(seed)
		fz: [2]Fuzzer
		s: Game_State
		init(&s)
		for i in 0 ..< CHAOS_SEG {
			a := fz_next(&fz[0], &r)
			b := fz_next(&fz[1], &r)
			if su_chance(&r, 25) {a |= SOCD_LR} // plus opposite cardinals and raw junk on top of the fuzzer
			if su_chance(&r, 25) {b |= SOCD_UD}
			if su_chance(&r, 10) {a = transmute(Input)(transmute(u16)a | 0xFF00)}
			step(&s, {a, b})
			if msg := check_invariants(&s, i + 1); msg != "" {
				su_fail(t, msg, seed, i, &s)
				return
			}
			if !socd_ring_clean(&s.fighters[0]) || !socd_ring_clean(&s.fighters[1]) {
				su_fail(t, "ring / prev_input holds an opposite pair or junk", seed, i, &s)
				return
			}
		}
	}
}

// Hostile Game_State: a ring written with opposite pairs and junk (a stale snapshot / a poke) is sanitized to the
// 8-bit mask by `sanitize`; the next step then only ever writes canonical pads.
@(test)
test_socd_poison_stale_ring_is_masked_then_overwritten_canonical :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	for &h in s.fighters[0].input_hist {h = 0xFFFF}
	s.fighters[0].prev_input = 0xFFFF_FFFF
	step(&s, {SOCD_LR, {}})
	testing.expect(t, s.fighters[0].prev_input & ~u32(ALL_BUTTONS_MASK) == 0)
	testing.expect_value(t, hist_input(&s.fighters[0], 0), Input{})
	for &h in s.fighters[0].input_hist {testing.expect(t, h & ~u16(ALL_BUTTONS_MASK) == 0)}
}

// A crouch dash whose "d" step is held together with u: u+d is neutral, so the d step is a real press only once
// u is gone. f, n, (u+d), d, d/f == f, n, n, d, d/f (a dash); f, n, (u+d), d/f has no d step (near miss).
@(test)
test_socd_crouch_dash_through_a_dirty_d_step_matches_the_clean_input :: proc(t: ^testing.T) {
	seqs := [?][]Input{
		{FWD, {}, SOCD_UD, KD, DF, DF},
		{FWD, {}, SOCD_UD, DF, DF, DF},
	}
	for seq, si in seqs {
		for p in 0 ..< 2 {
			dirty, clean: Game_State
			init(&dirty)
			init(&clean)
			dashed := false
			for x, i in seq {
				xx := p == 0 ? x : mirror(x)
				step(&dirty, {p == 0 ? xx : Input{}, p == 1 ? xx : Input{}})
				step(&clean, {p == 0 ? socd_clean(xx) : Input{}, p == 1 ? socd_clean(xx) : Input{}})
				testing.expectf(t, dirty == clean, "seq %d P%d step %d diverged", si, p + 1, i)
				dashed ||= dirty.fighters[p].state == .Crouch_Dash
			}
			testing.expectf(t, dashed == (si == 0), "seq %d P%d: dashed=%v", si, p + 1, dashed) // seq 0 is a dash, seq 1 (no d step) a near miss
		}
	}
}

