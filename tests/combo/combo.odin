package combo

// Shared by tests/sim (trans2: combination fuzz) and tests/anim (smoothness of the same sequences): the ACTION FAMILIES a
// player can chain (movement and hand moves) as short relative pad scripts (P1 convention: Right = forward; P2 mirrors them),
// the enumeration helpers and a tiny deterministic Rng. Test support only, no gameplay data (ADR 0022).
import "game:sim"

Input :: sim.Input

Seg :: struct {
	inp: Input,
	n:   int,
}

Family :: struct {
	name: string,
	segs: []Seg,
	atk:  bool, // contains an attack button press
}

F :: Input{.Right}
B :: Input{.Left}
U :: Input{.Up}
D :: Input{.Down}
DF :: Input{.Down, .Right}
DB :: Input{.Down, .Left}
UF :: Input{.Up, .Right}
UB :: Input{.Up, .Left}
N :: Input{}
P1 :: Input{.B1}
P2 :: Input{.B2}
K3 :: Input{.B3}
K4 :: Input{.B4}

@(private)
S_IDLE := [?]Seg{{N, 4}}
@(private)
S_WALK_F := [?]Seg{{F, 10}}
@(private)
S_WALK_B := [?]Seg{{B, 10}}
@(private)
S_DASH := [?]Seg{{F, 1}, {N, 1}, {F, 1}, {N, 12}}
@(private)
S_BACKDASH := [?]Seg{{B, 1}, {N, 1}, {B, 1}, {N, 12}}
@(private)
S_RUN := [?]Seg{{F, 1}, {N, 1}, {F, 24}}
@(private)
S_SS_U := [?]Seg{{U, 1}, {N, 1}, {U, 1}, {N, 8}}
@(private)
S_SS_D := [?]Seg{{D, 1}, {N, 1}, {D, 1}, {N, 8}}
@(private)
S_SW_U := [?]Seg{{U, 1}, {N, 1}, {U, 18}}
@(private)
S_CROUCH := [?]Seg{{D, 14}}
@(private)
S_CROUCH_WALK := [?]Seg{{DF, 12}}
@(private)
S_CROUCH_BLOCK := [?]Seg{{DB, 12}}
@(private)
S_CROUCH_DASH := [?]Seg{{F, 1}, {N, 1}, {D, 1}, {DF, 2}, {N, 1}}
@(private)
S_GUARD := [?]Seg{{B, 3}, {N, 4}}
@(private)
S_JUMP := [?]Seg{{U, 1}, {N, 1}}
@(private)
S_JUMP_F := [?]Seg{{UF, 2}, {F, 1}}
@(private)
S_JUMP_B := [?]Seg{{UB, 2}}
@(private)
S_JAB := [?]Seg{{P1, 2}, {N, 1}}
@(private)
S_RIGHT := [?]Seg{{P2, 2}, {N, 1}}
@(private)
S_F2 := [?]Seg{{F | P2, 2}}
@(private)
S_B1 := [?]Seg{{B | P1, 2}}
@(private)
S_B2 := [?]Seg{{B | P2, 2}}
@(private)
S_D1 := [?]Seg{{D | P1, 2}}
@(private)
S_DF1 := [?]Seg{{DF | P1, 2}}
@(private)
S_DF2 := [?]Seg{{DF | P2, 2}}
@(private)
S_DB2 := [?]Seg{{DB | P2, 2}}
@(private)
S_S12 := [?]Seg{{P1, 2}, {N, 9}, {P2, 2}}
@(private)
S_S21 := [?]Seg{{P2, 2}, {N, 9}, {P1, 2}}
@(private)
S_SB21 := [?]Seg{{B | P2, 2}, {N, 13}, {P1, 2}}
@(private)
S_SDB22 := [?]Seg{{DB | P2, 2}, {N, 14}, {P2, 2}}
@(private)
S_K3 := [?]Seg{{Input{.B3}, 2}}
@(private)
S_K4 := [?]Seg{{Input{.B4}, 2}}
@(private)
S_F3 := [?]Seg{{F | K3, 2}}
@(private)
S_F4 := [?]Seg{{F | K4, 2}}
@(private)
S_D3 := [?]Seg{{D | K3, 2}}
@(private)
S_D4 := [?]Seg{{D | K4, 2}}
@(private)
S_DB4 := [?]Seg{{DB | K4, 2}}
@(private)
S_B3 := [?]Seg{{B | K3, 2}}
@(private)
S_B4 := [?]Seg{{B | K4, 2}}
@(private)
S_DF3 := [?]Seg{{DF | K3, 2}}
@(private)
S_DF4 := [?]Seg{{DF | K4, 2}}
@(private)
S_ABS := [?]Seg{{DB | K3, 2}} // d/b+3: the graybox Absolute (the only knockdown, ADR 0023)
@(private)
S_SD33 := [?]Seg{{D | K3, 2}, {N, 16}, {K3, 2}} // d+3,3
@(private)
S_SDF33 := [?]Seg{{DF | K3, 2}, {N, 13}, {K3, 2}} // d/f+3,3
@(private)
S_SF33 := [?]Seg{{F | K3, 2}, {N, 13}, {K3, 2}} // f+3~3 (narrow link window)

@(private)
S_P3_13 := [?]Seg{{P1, 2}, {N, 9}, {K3, 2}} // 1,3
@(private)
S_P3_1D3 := [?]Seg{{P1, 2}, {N, 9}, {D | K3, 2}} // 1,d+3 (directed branch)
@(private)
S_P3_134 := [?]Seg{{P1, 2}, {N, 9}, {K3, 2}, {N, 8}, {K4, 2}} // 1,3,4
@(private)
S_P3_123 := [?]Seg{{P1, 2}, {N, 9}, {P2, 2}, {N, 5}, {K3, 2}} // 1,2,3
@(private)
S_P3_124 := [?]Seg{{P1, 2}, {N, 9}, {P2, 2}, {N, 5}, {K4, 2}} // 1,2,4
@(private)
S_P3_24 := [?]Seg{{P2, 2}, {N, 9}, {K4, 2}} // 2,4
@(private)
S_P3_214 := [?]Seg{{P2, 2}, {N, 9}, {P1, 2}, {N, 5}, {K4, 2}} // 2,1,4
@(private)
S_P3_DF14 := [?]Seg{{DF | P1, 2}, {N, 12}, {K4, 2}} // d/f+1,4
@(private)
S_P3_DB23 := [?]Seg{{DB | P2, 2}, {N, 15}, {K3, 2}} // d/b+2,3
@(private)
S_P3_DB223 := [?]Seg{{DB | P2, 2}, {N, 15}, {P2, 2}, {N, 7}, {K3, 2}} // d/b+2,2,3
@(private)
S_P3_31 := [?]Seg{{K3, 2}, {N, 13}, {P1, 2}} // 3,1
@(private)
S_P3_314 := [?]Seg{{K3, 2}, {N, 13}, {P1, 2}, {N, 7}, {K4, 2}} // 3,1,4
@(private)
S_P3_132 := [?]Seg{{P1, 2}, {N, 9}, {K3, 2}, {N, 8}, {P2, 2}} // 1,3,2
@(private)
S_P3_1321 := [?]Seg{{P1, 2}, {N, 9}, {K3, 2}, {N, 8}, {P2, 2}, {N, 7}, {P1, 2}} // 1,3,2,1
@(private)
S_P3_13214 := [?]Seg{{P1, 2}, {N, 9}, {K3, 2}, {N, 8}, {P2, 2}, {N, 7}, {P1, 2}, {N, 6}, {K4, 2}} // 1,3,2,1,4

// Phase 4 chords (ADR 0028). Staggered families press the second button 1 / 2 frames after the first (inside the chord window).
@(private)
S_C12 := [?]Seg{{P1 | P2, 2}, {N, 1}}
@(private)
S_CF12 := [?]Seg{{F | P1 | P2, 2}, {N, 1}}
@(private)
S_CDF12 := [?]Seg{{DF | P1 | P2, 2}, {N, 1}}
@(private)
S_CB12 := [?]Seg{{B | P1 | P2, 2}, {N, 1}}
@(private)
S_C34 := [?]Seg{{K3 | K4, 2}, {N, 1}}
@(private)
S_CD34 := [?]Seg{{D | K3 | K4, 2}, {N, 1}}
@(private)
S_C1_2 := [?]Seg{{P1, 1}, {P1 | P2, 2}, {N, 1}} // 1 then 2 one frame later (1 stays down)
@(private)
S_C3__4 := [?]Seg{{K3, 1}, {N, 1}, {K4, 2}, {N, 1}} // 3 then 4 two frames later (the window edge)
@(private)
S_R13 := [?]Seg{{P1 | K3, 2}, {N, 1}} // reserved: throw pair, inert
@(private)
S_R24 := [?]Seg{{P2 | K4, 2}, {N, 1}} // reserved: throw pair, inert

// Phase 6a stance moves (ADR 0034): a held full crouch (22 f: 8 f of Down pending, 11 f of posture), then the release + button (WS) or d/f + button (FC) on one step.
@(private)
S_WS1 := [?]Seg{{D, 22}, {P1, 2}, {N, 1}}
@(private)
S_WS2 := [?]Seg{{D, 22}, {P2, 2}, {N, 1}}
@(private)
S_WS4 := [?]Seg{{D, 22}, {K4, 2}, {N, 1}}
@(private)
S_FCDF4 := [?]Seg{{D, 22}, {DF | K4, 2}, {N, 1}}

FAMILIES := [?]Family {
	{"idle", S_IDLE[:], false},
	{"walk_f", S_WALK_F[:], false},
	{"walk_b", S_WALK_B[:], false},
	{"dash_f", S_DASH[:], false},
	{"backdash", S_BACKDASH[:], false},
	{"run", S_RUN[:], false},
	{"sidestep_u", S_SS_U[:], false},
	{"sidestep_d", S_SS_D[:], false},
	{"sidewalk_u", S_SW_U[:], false},
	{"crouch", S_CROUCH[:], false},
	{"crouch_walk", S_CROUCH_WALK[:], false},
	{"crouch_block", S_CROUCH_BLOCK[:], false},
	{"crouch_dash", S_CROUCH_DASH[:], false},
	{"guard", S_GUARD[:], false},
	{"jump", S_JUMP[:], false},
	{"jump_f", S_JUMP_F[:], false},
	{"jump_b", S_JUMP_B[:], false},
	{"1", S_JAB[:], true},
	{"2", S_RIGHT[:], true},
	{"f+2", S_F2[:], true},
	{"b+1", S_B1[:], true},
	{"b+2", S_B2[:], true},
	{"d+1", S_D1[:], true},
	{"d/f+1", S_DF1[:], true},
	{"d/f+2", S_DF2[:], true},
	{"d/b+2", S_DB2[:], true},
	{"1,2", S_S12[:], true},
	{"2,1", S_S21[:], true},
	{"b+2,1", S_SB21[:], true},
	{"d/b+2,2", S_SDB22[:], true},
	{"3", S_K3[:], true},
	{"4", S_K4[:], true},
	// Phase 2 leg moves (appended: DEFENCES indices above stay valid)
	{"f+3", S_F3[:], true},
	{"f+4", S_F4[:], true},
	{"d+3", S_D3[:], true},
	{"d+4", S_D4[:], true},
	{"d/b+4", S_DB4[:], true},
	{"b+3", S_B3[:], true},
	{"b+4", S_B4[:], true},
	{"d/f+3", S_DF3[:], true},
	{"d/f+4", S_DF4[:], true},
	{"d/b+3 (Absolute)", S_ABS[:], true},
	{"d+3,3", S_SD33[:], true},
	{"d/f+3,3", S_SDF33[:], true},
	{"f+3~3", S_SF33[:], true},
	// Phase 3 strings (ADR 0024; appended: DEFENCES indices stay valid). Presses at the first step of each branch window
	{"1,3", S_P3_13[:], true},
	{"1,d+3", S_P3_1D3[:], true},
	{"1,3,4", S_P3_134[:], true},
	{"1,2,3", S_P3_123[:], true},
	{"1,2,4", S_P3_124[:], true},
	{"2,4", S_P3_24[:], true},
	{"2,1,4", S_P3_214[:], true},
	{"d/f+1,4", S_P3_DF14[:], true},
	{"d/b+2,3", S_P3_DB23[:], true},
	{"d/b+2,2,3", S_P3_DB223[:], true},
	{"3,1", S_P3_31[:], true},
	{"3,1,4", S_P3_314[:], true},
	{"1,3,2", S_P3_132[:], true},
	{"1,3,2,1", S_P3_1321[:], true},
	{"1,3,2,1,4", S_P3_13214[:], true},
	// Phase 4 chords (ADR 0028; appended: DEFENCES indices stay valid)
	{"1+2", S_C12[:], true},
	{"f+1+2", S_CF12[:], true},
	{"d/f+1+2", S_CDF12[:], true},
	{"b+1+2", S_CB12[:], true},
	{"3+4", S_C34[:], true},
	{"d+3+4", S_CD34[:], true},
	{"1~2 (1 f)", S_C1_2[:], true},
	{"3~4 (2 f)", S_C3__4[:], true},
	{"1+3 (reserved)", S_R13[:], true},
	{"2+4 (reserved)", S_R24[:], true},
	// Phase 6a (ADR 0034; appended: DEFENCES indices stay valid)
	{"WS+1", S_WS1[:], true},
	{"WS+2", S_WS2[:], true},
	{"WS+4", S_WS4[:], true},
	{"FC.d/f+4", S_FCDF4[:], true},
}

FAMILY_COUNT :: len(FAMILIES)

// Indices of the defensive / evasive families used against an attacker in the 2-player interaction tests.
DEFENCES := [?]int{0, 2, 3, 4, 5, 6, 7, 9, 11, 14, 17} // idle walk_b dash backdash run ss_u ss_d crouch crouch_block jump jab (trade)

// The relative pad stream of a chain of families, `gap` neutral frames between them, `tail` neutral frames at the end.
build :: proc(chain: []int, gaps: []int, tail: int) -> (pads: [dynamic]Input) {
	for fi, k in chain {
		for sg in FAMILIES[fi].segs {
			for _ in 0 ..< sg.n {append(&pads, sg.inp)}
		}
		g := k < len(gaps) ? gaps[k] : 0
		for _ in 0 ..< g {append(&pads, N)}
	}
	for _ in 0 ..< tail {append(&pads, N)}
	return
}

// The P2 view of a relative pad (Left / Right swapped).
mirror :: proc(i: Input) -> Input {
	o := i - {.Left, .Right}
	if .Left in i {o += {.Right}}
	if .Right in i {o += {.Left}}
	return o
}

Rng :: struct {
	s: u64,
}

rng_next :: proc(r: ^Rng) -> u64 {
	r.s ~= r.s << 13
	r.s ~= r.s >> 7
	r.s ~= r.s << 17
	return r.s
}

rng_below :: proc(r: ^Rng, n: int) -> int {
	return int((rng_next(r) >> 11) % u64(n))
}
