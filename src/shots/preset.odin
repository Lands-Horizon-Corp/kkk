package shots

import "core:strings"

// Named scripts so a motion can be asked for by name: `shots --preset walk_f`. Scripts are inline notation lines
// separated by `;` (`<frame> [P1|P2] <notation>`, the player defaults to the script's owner).
Preset :: struct {
	name:    string,
	p1, p2:  string,
	every:   int, // default frame step
	count:   int, // default number of panels
	dist:    f32, // fighter spacing (0 = the game's start position, 4 m)
	volumes: bool, // draw hit / hurt volumes by default
	corner:  bool, // P2 starts against the +x arena wall (with `dist`)
	note:    string,
}

PRESETS := [?]Preset {
	{name = "walk_f", p1 = "0 f", every = 5, count = 12, note = "forward walk"},
	{name = "walk_b", p1 = "0 b", every = 5, count = 12, note = "back walk"},
	{name = "dash", p1 = "0 f;2 n;4 f;7 n", every = 2, count = 12, note = "f,f tap: forward dash"},
	{name = "backdash", p1 = "0 b;2 n;4 b;7 n", every = 2, count = 14, note = "b,b tap: backdash"},
	{name = "run", p1 = "0 f;2 n;4 f", every = 4, count = 12, note = "f,f hold: run"},
	{name = "sidestep", p1 = "0 u;2 n;4 u;7 n", every = 3, count = 12, note = "u,u tap: sidestep into the screen"},
	{name = "sidewalk", p1 = "0 u;2 n;4 u", every = 5, count = 12, note = "u,u hold: sidewalk"},
	{name = "crouch", p1 = "0 d", every = 3, count = 12, dist = 1.6, note = "crouch and hold"},
	{name = "crouch_walk", p1 = "0 d/f", every = 5, count = 12, dist = 1.6, note = "d/f held: crouch walk"},
	{name = "crouch_dash", p1 = "0 f;2 n;4 d;6 d/f", every = 3, count = 12, dist = 1.6, note = "f, n, d, d/f: crouch dash"},
	{name = "jump", p1 = "0 u;3 n", every = 3, count = 16, note = "neutral jump: pre-jump, arc, landing"},
	{name = "jump_f", p1 = "0 u/f;3 n", every = 3, count = 16, note = "forward jump: pre-jump, arc, landing"},
	{name = "guard", p1 = "0 b", p2 = "3 b+2;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 holds b (stand guard) against a mid, b+2"},
	{name = "crouch_guard", p1 = "0 d/b", p2 = "3 b+2;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 holds d/b (crouch block) against a mid, b+2"},
	{name = "duck_high", p1 = "0 d", p2 = "3 1;4 n", every = 3, count = 12, dist = 1.0, volumes = true, note = "P1 crouches under a high jab (1)"},
	{name = "bt", p2 = "0 u;2 n;4 u", every = 30, count = 12, dist = 1.4, note = "P2 sidewalks round P1 until P1 is back-turned"},
	{name = "hit1", p1 = "4 1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "left jab (1) at close range"},
	{name = "hit2", p1 = "4 2;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "right straight (2) at close range"},
	// ---- ADR 0035: pushback feel (the slide of a hit / block; the corner sheet shows the wall remainder going to the attacker) ----
	{name = "pb_jab_hit", p1 = "4 1;5 n", every = 2, count = 16, dist = 0.9, volumes = true, note = "jab hit at 0.9 m: the defender eases back about 0.15 m, the attacker stays"},
	{name = "pb_jab_block", p1 = "4 1;5 n", p2 = "0 b", every = 2, count = 16, dist = 0.9, volumes = true, note = "jab blocked at 0.9 m: the slide is shared, the defender slides back and so does the attacker"},
	{name = "pb_f4_block", p1 = "4 f+4;5 n", p2 = "0 b", every = 2, count = 20, dist = 1.1, volumes = true, note = "f+4 blocked: the heavy move, a long shared slide"},
	{name = "pb_corner_block", p1 = "4 f+4;5 n", p2 = "0 b", every = 2, count = 20, dist = 1.1, volumes = true, corner = true, note = "f+4 blocked with P2 against the wall: the wall stops the defender, the attacker slides back"},
	{name = "df1", p1 = "4 d/f+1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d/f+1"},
	{name = "d1", p1 = "4 d+1;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d+1 crouch mid punch"},
	{name = "db2", p1 = "4 d/b+2;5 n", every = 2, count = 12, dist = 1.3, volumes = true, note = "d/b+2"},
	{name = "string12", p1 = "4 1;5 n;12 2;13 n", every = 3, count = 12, dist = 1.3, volumes = true, note = "the 1,2 string"},
	// ---- ADR 0022: real gameplay sequences (movement <-> attack), `make sequences` renders every seq_* preset ----
	{name = "seq_walk_jab_walkb", p1 = "0 f;14 1;15 n;44 b;70 n", every = 4, count = 20, dist = 2.0, volumes = true, note = "walk forward, jab, walk back"},
	{name = "seq_dash_df1", p1 = "0 f;2 n;4 f;6 n;19 d/f+1;20 n", every = 3, count = 20, dist = 3.2, volumes = true, note = "dash forward, d/f+1 out of the dash (buffered)"},
	{name = "seq_backdash_f2", p1 = "0 b;2 n;4 b;6 n;24 f+2;25 n", every = 3, count = 20, dist = 1.2, volumes = true, note = "backdash, f+2 whiff at range"},
	{name = "seq_sidestep_2", p1 = "0 u;2 n;4 u;6 n;21 2;22 n", every = 3, count = 20, dist = 1.6, volumes = true, note = "sidestep, 2 pressed in the last frames (attack out of the sidestep)"},
	{name = "seq_crouch_d1_stand", p1 = "0 d;14 d+1;15 d;40 n", every = 4, count = 20, dist = 1.4, volumes = true, note = "crouch, d+1, hold d, stand up"},
	{name = "seq_crouchwalk_df1", p1 = "0 d/f;16 d/f+1;17 d/f;34 n", every = 4, count = 20, dist = 2.2, volumes = true, note = "crouch walk, d/f+1 (the crouch walk is kept), release"},
	{name = "seq_run_jab", p1 = "0 f;2 n;4 f;24 f+1;25 f;40 n", every = 4, count = 20, dist = 5.0, volumes = true, note = "run, jab with f still held (run cancel into attack)"},
	{name = "seq_jump_land_jab", p1 = "0 u;1 n;34 1;35 n", every = 4, count = 20, dist = 1.8, volumes = true, note = "jump, land, jab (buffered into the landing)"},
	{name = "seq_guard_punish_db2", p1 = "0 b;30 d/b+2;31 d/b;62 n", p2 = "4 1;5 n", every = 4, count = 20, dist = 1.1, volumes = true, note = "stand guard P2's jab (Block_Stun), then counter with d/b+2"},
	{name = "seq_string12_block", p1 = "4 1;5 n;12 2;13 n", p2 = "8 b;50 n", every = 3, count = 20, dist = 1.0, volumes = true, note = "1,2 against a standing block (P2 holds back from frame 8)"},
	{name = "seq_string12_hit", p1 = "4 1;5 n;12 2;13 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "1,2 on hit"},
	{name = "seq_string_b21", p1 = "4 b+2;5 n;20 1;21 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "b+2,1 string"},
	{name = "seq_hit_exit_guard", p1 = "20 b", p2 = "4 1;5 n", every = 4, count = 20, dist = 1.0, volumes = true, note = "hit by a jab, hold back: Hit_Stun ends in Guard (no dead frame)"},
	{name = "seq_hit_exit_walkf", p1 = "20 f", p2 = "4 1;5 n", every = 4, count = 20, dist = 1.0, volumes = true, note = "hit by a jab, hold forward: Hit_Stun ends in Walk_F"},
	{name = "seq_attack_backdash", p1 = "4 1;5 n;32 b;33 n;34 b;35 n", every = 3, count = 20, dist = 2.5, volumes = true, note = "jab, then b,b the moment the move is over: backdash"},
	{name = "seq_hit_interrupts_attack", p1 = "4 d/b+2;5 n", p2 = "8 1;9 n", every = 2, count = 20, dist = 1.0, volumes = true, note = "a slow d/b+2 is interrupted by the faster jab (counter-hit)"},
	// ---- ADR 0023: Phase 2 leg moves (P2 stands 1.3 m away, volumes drawn) ----
	{name = "p2_3", p1 = "4 3;5 n", every = 2, count = 14, dist = 1.3, volumes = true, note = "3 left high kick (i14 High)"},
	{name = "p2_4", p1 = "4 4;5 n", every = 2, count = 14, dist = 1.3, volumes = true, note = "4 right roundhouse (i13 High, Homing)"},
	{name = "p2_f3", p1 = "4 f+3;5 n", every = 2, count = 14, dist = 1.3, volumes = true, note = "f+3 left sidekick (i14 Mid)"},
	{name = "p2_f4", p1 = "4 f+4;5 n", every = 2, count = 14, dist = 1.3, volumes = true, note = "f+4 front thrust kick (i16 Mid)"},
	{name = "p2_d3", p1 = "4 d+3;5 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "d+3 crouching low kick (i15 Low, high crush)"},
	{name = "p2_d4", p1 = "4 d+4;5 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "d+4 right sweep (i16 Low, high crush)"},
	{name = "p2_db4", p1 = "4 d/b+4;5 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "d/b+4 right low roundhouse (i20 Low)"},
	{name = "p2_b3", p1 = "4 b+3;5 n", every = 3, count = 14, dist = 1.3, volumes = true, note = "b+3 left knee (i16 Mid)"},
	{name = "p2_b4", p1 = "4 b+4;5 n", every = 3, count = 14, dist = 1.3, volumes = true, note = "b+4 spinning sidekick (i17 Mid)"},
	{name = "p2_df3", p1 = "4 d/f+3;5 n", every = 2, count = 14, dist = 1.3, volumes = true, note = "d/f+3 left roundhouse (i12 Mid, forced crouch on hit)"},
	{name = "p2_df4", p1 = "4 d/f+4;5 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "d/f+4 right spinning axe kick (i20 Mid, forced crouch on hit)"},
	// ---- ADR 0034: Phase 6a stance attacks (hold d to a full crouch, release with the button) ----
	{name = "p6a_ws1", p1 = "0 d;24 1;25 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "WS+1 solar plexus (i13 Mid) out of the crouch rise"},
	{name = "p6a_ws2", p1 = "0 d;24 2;25 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "WS+2 crouching uppercut (i14 Mid launcher)"},
	{name = "p6a_ws4", p1 = "0 d;24 4;25 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "WS+4 rising mid kick (i11 Mid)"},
	{name = "p6a_fcdf4", p1 = "0 d;24 d/f+4;25 d", every = 4, count = 18, dist = 1.3, volumes = true, note = "FC.d/f+4 right sweep (i21 Low, high crush) from a held full crouch"},
	{name = "p2_abs", p1 = "4 d/b+3;5 n", every = 6, count = 14, dist = 1.3, volumes = true, note = "d/b+3 graybox Absolute (knockdown)"},
	{name = "p2_string_d33", p1 = "4 d+3;5 n;22 3;23 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "d+3,3 (Low, Mid)"},
	{name = "p2_string_df33", p1 = "4 d/f+3;5 n;18 3;19 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "d/f+3,3 (Mid, High; the High is ducked on hit by the forced crouch)"},
	{name = "p2_string_f33", p1 = "4 f+3;5 n;18 3;19 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "f+3~3 (the slide input: narrow window)"},
	{name = "p2_df3_block", p1 = "4 d/f+3;5 n", p2 = "0 b", every = 3, count = 12, dist = 1.2, volumes = true, note = "d/f+3 against a stand guard"},
	// ---- Phase 3 strings (ADR 0024): the first move at frame 4, every follow-up pressed on the first frame of its window ----
	{name = "p3_1_3", p1 = "4 1;5 n;15 3;16 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1,3 (High, Low): a jab, then the low kick from the stand"},
	{name = "p3_1_d3", p1 = "4 1;5 n;15 d+3;16 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1,d+3 (High, Low): d held on the press frame takes the directed branch (row 34, not 1,3)"},
	{name = "p3_134", p1 = "4 1;5 n;15 3;16 n;26 4;27 n", every = 3, count = 22, dist = 1.3, volumes = true, note = "1,3,4 (High, Low, Low): the double low"},
	{name = "p3_123", p1 = "4 1;5 n;15 2;16 n;22 3;23 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1,2,3 (High, High, Mid): two jabs and the axe kick"},
	{name = "p3_124", p1 = "4 1;5 n;15 2;16 n;22 4;23 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1,2,4 (High, High, High): two jabs and the hook kick"},
	{name = "p3_24", p1 = "4 2;5 n;15 4;16 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "2,4 (High, High): the Switchblade"},
	{name = "p3_214", p1 = "4 2;5 n;15 1;16 n;22 4;23 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "2,1,4 (High, Mid, Mid): punch, punch, roundhouse"},
	{name = "p3_df14", p1 = "4 d/f+1;5 n;18 4;19 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "d/f+1,4 (Mid, High)"},
	{name = "p3_db23", p1 = "4 d/b+2;5 n;21 3;22 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "d/b+2,3 (Mid, Mid): ducking punch into the kick"},
	{name = "p3_db223", p1 = "4 d/b+2;5 n;21 2;22 n;30 3;31 n", every = 3, count = 22, dist = 1.3, volumes = true, note = "d/b+2,2,3 (Mid, High, Mid)"},
	{name = "p3_3_1", p1 = "4 3;5 n;19 1;20 n", every = 3, count = 16, dist = 1.3, volumes = true, note = "3,1 (High, High): high kick into a jab"},
	{name = "p3_314", p1 = "4 3;5 n;19 1;20 n;28 4;29 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "3,1,4 (High, High, Low): Kishin Rekko"},
	{name = "p3_stress", p1 = "4 1;5 n;15 3;16 n;25 2;26 n;34 1;35 n;42 4;43 n", every = 4, count = 22, dist = 0.95, volumes = true, note = "1,3,2,1,4 (the five-hit stress chain: High, Low, High, Mid, Mid; started close so the pushback of four hits keeps the fifth in reach)"},
	{name = "p3_stress_crouch_guard", p1 = "4 1;5 n;15 3;16 n;25 2;26 n;34 1;35 n;42 4;43 n", p2 = "0 d/b", every = 4, count = 22, dist = 0.95, volumes = true, note = "the stress chain against a crouch block: the jab and the High 3rd hit are ducked, the Low is blocked, the Mids eat the guard"},
	{name = "p3_13_crouch_guard", p1 = "4 1;5 n;15 3;16 n", p2 = "0 d/b", every = 3, count = 18, dist = 1.2, volumes = true, note = "1,3 against a crouch block: the jab is ducked, the low kick is blocked"},
	// ---- ADR 0026: cross-phase sequences (movement + Phase 1 / 2 / 3 moves chained, volumes drawn) ----
	{name = "seq_xphase_dash_1321_d3_backdash", p1 = "0 f;2 n;4 f;6 n;14 1;15 n;25 3;26 n;35 2;36 n;44 1;45 n;76 d+3;77 n;118 b;120 n;122 b;124 n", every = 6, count = 24, dist = 2.4, volumes = true, note = "dash, the 1,3,2,1 string, d+3, backdash"},
	{name = "seq_xphase_crouchwalk_df14", p1 = "0 d/f;14 d/f+1;15 n;28 4;29 n", every = 4, count = 20, dist = 1.8, volumes = true, note = "crouch walk into d/f+1,4"},
	{name = "seq_xphase_sidestep_24_b3", p1 = "0 u;2 n;4 u;6 n;21 2;22 n;32 4;33 n;70 b+3;71 n", every = 4, count = 24, dist = 1.6, volumes = true, note = "sidestep into 2,4, then b+3"},
	{name = "seq_xphase_run_db223", p1 = "0 f;2 n;4 f;44 d/b+2;45 n;61 2;62 n;70 3;71 n", every = 5, count = 24, dist = 5.0, volumes = true, note = "run into d/b+2,2,3"},
	{name = "seq_xphase_jumpland_314", p1 = "0 u;1 n;34 3;35 n;49 1;50 n;58 4;59 n", every = 4, count = 24, dist = 1.8, volumes = true, note = "jump, land, 3,1,4 (the 3 is buffered into the landing)"},
	{name = "seq_xphase_block_punish_p3", p1 = "0 d/b;38 d/f+1;39 n;52 4;53 n", p2 = "6 d/b+4;7 n", every = 4, count = 24, dist = 1.1, volumes = true, note = "crouch block d/b+4 (-13), punish with the d/f+1,4 string"},
	{name = "seq_xphase_block_punish_p1", p1 = "0 b;34 2;35 n", p2 = "0 f+3;1 n", every = 4, count = 20, dist = 0.95, volumes = true, note = "stand guard f+3 (-16), punish with the Phase 1 right jab"},
	// ---- ADR 0028: Phase 4 chords (P2 stands 1.3 m away, volumes drawn) ----
	{name = "p4_1p2", p1 = "4 1+2;5 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1+2 Median Line Destruction (i13 Mid, two-hand strike)"},
	{name = "p4_f12", p1 = "4 f+1+2;5 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "f+1+2 Double Chamber Punch (i14 High)"},
	{name = "p4_df12", p1 = "4 d/f+1+2;5 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "d/f+1+2 two-hand mid (i17, Placeholder: Jin has none)"},
	{name = "p4_d34", p1 = "4 d+3+4;5 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "d+3+4 Double Lift Kick (i15 Mid, high crush for the whole squat)"},
	{name = "p4_b12", p1 = "4 b+1+2;5 n", every = 3, count = 20, dist = 1.3, volumes = true, note = "b+1+2 Suigetsu Strike (i23 Mid)"},
	{name = "p4_34", p1 = "4 3+4;5 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "3+4 double kick (i16 Mid, Placeholder: Jin has none)"},
	{name = "p4_chord_1f", p1 = "4 1;5 1+2;6 n", every = 2, count = 16, dist = 1.3, volumes = true, note = "1 then 2 one frame later: the jab is replaced by 1+2, startup counted from the chord frame"},
	{name = "p4_chord_late", p1 = "4 3;5 n;6 3+4;7 n", every = 2, count = 16, dist = 1.3, volumes = true, note = "3 then 4 two frames later (the window edge): 3+4"},
	{name = "p4_chord_in_string", p1 = "4 1;5 n;15 1+2;16 n", every = 3, count = 18, dist = 1.3, volumes = true, note = "1+2 pressed inside the 1,2 / 1,3 link window: the chord, not the link"},
	{name = "p4_reserved_13", p1 = "4 1+3;5 n", every = 6, count = 8, dist = 1.3, volumes = true, note = "1+3 (reserved for throws, Phase 9): nothing starts"},
	{name = "seq_xphase_dash_12_backdash", p1 = "0 f;2 n;4 f;6 n;16 1+2;17 n;80 b;82 n;84 b;86 n", every = 6, count = 22, dist = 2.4, volumes = true, note = "dash, 1+2, backdash"},
	{name = "seq_xphase_crouchwalk_d34", p1 = "0 d/f;14 d+3+4;15 n;70 n", every = 5, count = 20, dist = 1.8, volumes = true, note = "crouch walk, d+3+4 (the squat chord out of a crouch)"},
	{name = "seq_xphase_sidestep_f12_34", p1 = "0 u;2 n;4 u;6 n;21 f+1+2;22 n;70 3+4;71 n", every = 6, count = 22, dist = 1.6, volumes = true, note = "sidestep into f+1+2, then 3+4"},
	{name = "seq_xphase_guard_b12_punish", p1 = "0 b;34 b+1+2;35 n", p2 = "0 f+3;1 n", every = 4, count = 22, dist = 0.95, volumes = true, note = "stand guard f+3 (-16), punish with b+1+2 (i23: too slow, shows the real timing)"},
	{name = "seq_xphase_run_34_string", p1 = "0 f;2 n;4 f;44 3+4;45 n;90 1;91 n;102 1+2;103 n", every = 6, count = 24, dist = 5.0, volumes = true, note = "run into 3+4, then a jab and 1+2 in its link window"},
}


find_preset :: proc(name: string) -> (p: Preset, ok: bool) {
	for pr in PRESETS {
		if strings.equal_fold(pr.name, name) {return pr, true}
	}
	return {}, false
}
