package replay_tests

import "core:testing"
import "game:replay"
import "game:sim"

// ADR 0029. The committed recordings in assets/recordings are played headless (game:replay + sim.step) and
// the final state_hash must equal the value below. `make realloop` runs the SAME recordings in the real game
// (`-play=`) and compares the printed hash with tools/replayhash, so a match here AND there proves the
// real loop (accumulator, input path, step order) steps the sim exactly like the headless harness.
// If sim rules change on purpose, `bin/replayhash <file>` prints the new value; update it with the ADR.
Realloop_Case :: struct {
	path:   string,
	frames: u32,
	hash:   u64,
}

// ADR 0031 (control feel; Fighter 164 -> 192 B, so every hash moved by the layout alone). The recordings are unchanged files. PROOF, per
// recording (per-frame dump of every Fighter field except the two new ones, old tree = HEAD 53412d1): with the three CTRL_ switches off
// the new tree is IDENTICAL to the old one for every frame; with them on, a lockstep replay of the OLD trajectory by the new code (each tick
// starts from the identical old state) differs in only these fighter-ticks, all "a recovery ends with a movement press inside its last 8 frames":
//   p1_offence    (old 0x1242677d1bfd8b55) 3 of 4800: tick 716 P1 Attack 23 ends, Up pressed: Neutral -> Pre_Jump; tick 1368 P1 Attack 35, b,b: Walk_B -> Backdash;
//                 tick 2399 P1 Attack 28, f,f: Walk_F -> Dash_F. First differing frame index 716, 494 frames differ afterwards.
//   p2_offence    (old 0x3f38db8a71133858) 1 of 4800: tick 1749 P2 Attack 39, Up: Neutral -> Pre_Jump. Differs for 42 frames (first index 1749), then re-converges.
//   mixed_session (old 0xa7658e3314da81f7) 6 of 6000: 1095 P1 Attack 28 Up -> Pre_Jump; 1538 P2 Hit_Stun 24 Up -> Pre_Jump; 1648 P1 Attack 36 f,f -> Dash_F;
//                 1802 and 1866 P1 Attack b,b -> Backdash; 2475 P1 Attack 36 Up -> Pre_Jump. First index 1095, 1501 frames differ afterwards.
//   tour          (old 0x0c522ccf306619aa) 0 of 8628: every game field identical for all 4314 frames, the hash differs by the layout only.
//   control_feel  (NEW recording, old tree 0x545539392c6321c3) 12 of 3138, every one an intended ADR 0031 effect: buffered f,f (ticks 270 P1, 933 P2: Walk_F ->
//                 Dash_F), Up (344, 1007: Neutral -> Pre_Jump), b,b (412, 1075: Walk_B -> Backdash), d,d (480, 1143: Neutral -> Sidestep) out of a jab recovery,
//                 and the cancelled single of a reserved pair (737, 780, 1400, 1443: Neutral/0 -> Neutral/13 or /43, the fighter keeps the frame count of the
//                 state it was in). The knockdown + roll that opens it gives the coverage test the states the random sessions lost when their paths moved.
// ADR 0034 (Phase 6a; Fighter 192 -> 292 B, so every hash moved by the layout alone). PROOF for the five older recordings: `sim.test_legacy_hash`
// (header + the first 192 bytes of each fighter = the pre-0034 layout) after EVERY tick equals the same dump with `-define:RISING_ATTACK=false`
// (0 differing ticks of 2400 / 2400 / 3000 / 4314 / 1569), and its final value equals the previous expected hash of each file (0xdffebd79e4d6297b,
// 0x0e358ffd653df857, 0x749f4c8e2b001267, 0xee269782f2f023ba, 0x3eaa37a3dfc14606). So the Rising attack and the new rows never fire in them; the new
// hashes below differ by the 100 appended bytes only. `stance_attacks` is NEW (scripts/gen_recordings.py): WS+1 / WS+2 / WS+4 / FC.d/f+4.
// ADR 0035 (pushback feel; no layout change). With `-define:PUSHBACK_FEEL=false` the six final hashes below (the *_NOPB column) are reproduced EXACTLY.
// PROOF per recording: per-tick dump (state, atk, state_frame, pos, push_left, stun_len, has_hit, out_kind of both fighters) with the switch on vs off; the
// first differing tick is always the first block or the first slide step after the first hit, and no Hit_Stun / Block_Stun exists before it:
//   p1_offence    tick 1103 (P1 b+1 row 13 is blocked: the attacker's share is set). 1323 differing lines of 4800.
//   p2_offence    tick 2346 (the first slide step after P2's row 15 hit P1 on tick 2345: 11142 vs 13108 left). 73 of 4800.
//   mixed_session tick 768 (first slide step after the hit on tick 767). 3638 of 6000.
//   control_feel  tick 252 (P1 jab blocked). 2632 of 3138.
//   tour, stance_attacks: IDENTICAL for every tick (no hit or block happens in them), the hash does not move.
when sim.PUSHBACK_FEEL {
	REALLOOP_CASES :: [?]Realloop_Case {
		{"assets/recordings/p1_offence.kkkrec", 2400, 0xd207bf13ae9793a7},
		{"assets/recordings/p2_offence.kkkrec", 2400, 0x240daf916b955f07},
		{"assets/recordings/mixed_session.kkkrec", 3000, 0xfbba4ffb95b12999},
		{"assets/recordings/tour.kkkrec", 4314, 0x4a5f570814dd004e},
		{"assets/recordings/control_feel.kkkrec", 1569, 0x0b0a67c777a58664},
		{"assets/recordings/stance_attacks.kkkrec", 2002, 0xc62929e6aca0fa9a},
	}
} else {
	REALLOOP_CASES :: [?]Realloop_Case {
		{"assets/recordings/p1_offence.kkkrec", 2400, 0x0e8193bc7e07bcfd},
		{"assets/recordings/p2_offence.kkkrec", 2400, 0xa17595d55876985c},
		{"assets/recordings/mixed_session.kkkrec", 3000, 0xb4f9f6dba4080292},
		{"assets/recordings/tour.kkkrec", 4314, 0x4a5f570814dd004e},
		{"assets/recordings/control_feel.kkkrec", 1569, 0x56e8323ca2bc6ea3},
		{"assets/recordings/stance_attacks.kkkrec", 2002, 0xc62929e6aca0fa9a},
	}
}

@(test)
test_realloop_recordings_final_hash :: proc(t: ^testing.T) {
	for c in REALLOOP_CASES {
		rec := new(replay.Recording)
		defer free(rec)
		err := replay.load(c.path, rec)
		testing.expect_value(t, err, replay.Parse_Error.None)
		testing.expect_value(t, rec.length, c.frames)
		g := new(sim.Game_State)
		defer free(g)
		sim.init(g)
		sim.reset_match(g)
		p := replay.player_start(rec)
		for {
			inp, ok := replay.player_next(&p)
			if !ok {break}
			sim.step(g, inp)
		}
		testing.expect_value(t, p.frame, c.frames)
		testing.expectf(t, sim.state_hash(g) == c.hash, "%s: hash 0x%016x, expected 0x%016x", c.path, sim.state_hash(g), c.hash)
	}
}

// The recordings must stay canonical text: format -> parse -> format is the identity on the committed files.
@(test)
test_realloop_recordings_roundtrip :: proc(t: ^testing.T) {
	for c in REALLOOP_CASES {
		a := new(replay.Recording)
		defer free(a)
		testing.expect_value(t, replay.load(c.path, a), replay.Parse_Error.None)
		b := new(replay.Recording)
		defer free(b)
		testing.expect(t, replay.save(a, "build/realloop_roundtrip.kkkrec"))
		testing.expect_value(t, replay.load("build/realloop_roundtrip.kkkrec", b), replay.Parse_Error.None)
		testing.expect_value(t, b.count, a.count)
		testing.expect_value(t, b.length, a.length)
	}
}

// The recordings must really exercise the game: many attack rows, hits AND blocks, many fighter states.
@(test)
test_realloop_recordings_cover_the_moveset :: proc(t: ^testing.T) {
	rows: [sim.ATTACK_ROWS + 1]bool
	states: [len(sim.Fighter_State)]bool
	hits, blocks := 0, 0
	for c in REALLOOP_CASES {
		rec := new(replay.Recording)
		defer free(rec)
		testing.expect_value(t, replay.load(c.path, rec), replay.Parse_Error.None)
		g := new(sim.Game_State)
		defer free(g)
		sim.init(g)
		sim.reset_match(g)
		p := replay.player_start(rec)
		for {
			inp, ok := replay.player_next(&p)
			if !ok {break}
			sim.step(g, inp)
			for f in g.fighters {
				states[f.state] = true
				if f.atk > 0 && int(f.atk) < len(rows) {rows[f.atk] = true}
				hits += f.out_kind == 1 && f.state_frame == 0 ? 1 : 0
				blocks += f.out_kind == 2 && f.state_frame == 0 ? 1 : 0
			}
		}
	}
	n_rows, n_states := 0, 0
	for r, i in rows {
		n_rows += int(r)
		if !r && i > 0 && (i < 5 || i > 8) {testing.expectf(t, false, "row %d (%s) not exercised", i, sim.attack_row(i32(i)).name)}
	}
	for s in states {n_states += int(s)}
	testing.expectf(t, n_rows >= 40, "only %d attack rows exercised", n_rows)
	testing.expectf(t, n_states >= 20, "only %d fighter states visited", n_states)
	testing.expectf(t, hits + blocks > 0, "no hit or block happened")
}
