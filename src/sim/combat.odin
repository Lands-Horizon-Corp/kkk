package sim

// Hit / hurt volumes, blocking by hit level, stun, pushback. See docs/systems/combat.md and
// ADR 0006. Pure fixed-point, contextless, no state of its own (everything lives in Fighter).

// ---- Combat_Tuning: placeholder numbers, all tunable. Distances in metres (16.16), times in frames. ----
ATTACK_BUFFER_FRAMES :: 4 // an attack press up to this many frames before the fighter is free still starts the move
PUSH_SPEED :: FIXED_ONE * 5 / 100 // pushback applied per frame (0.05 m) until `push_left` is used up (the old, PUSHBACK_FEEL = false, profile)
// ADR 0035: pushback feel. Ablation switch (differential proof): `-define:PUSHBACK_FEEL=false` restores the old constant 0.05 m / frame slide of the
// defender only (the attacker is never pushed, `push_pct` / `block_split` are ignored).
PUSHBACK_FEEL :: #config(PUSHBACK_FEEL, true)
PUSH_PCT_DEFAULT :: 150 // a row with `push_pct` 0 slides PUSH_PCT_DEFAULT % of its `pushback` in total ...
PUSH_PCT_STRING :: 100 // ... a row that is part of a string (a String_Link row, or a starter that links on) keeps its old distance, so a string still connects hit after hit
BLOCK_SPLIT_DEFAULT :: 60 // a row with `block_split` 0: on block the defender gets 60 %, the attacker the other 40 %
WALL_SHARE_PCT :: 50 // a defender the wall stops hands this share of what it could not slide to the attacker
PUSH_DIV :: 3 // ease-out: each frame moves 1 / PUSH_DIV of what is left ...
PUSH_MAX :: FIXED_ONE * 8 / 100 // ... but at most 0.08 m (4.8 m/s) ...
PUSH_MIN :: FIXED_ONE * 8 / 1000 // ... and at least 0.008 m (the tail never crawls; the slide always ends)
STUN_CAP :: 120 // sanitize bound for stun_len
HURT_STAND_H :: FIXED_ONE * 180 / 100 // hurt cylinder height, standing / airborne (measured from y)
HURT_CROUCH_H :: FIXED_ONE // hurt cylinder height, Crouch / Crouch_Block / crouch Block_Stun
HURT_GROUND_H :: FIXED_ONE * 30 / 100 // hurt cylinder height, Kd_Bounce / the four grounded states (0.3 m: only Low and Absolute reach it)
// Vertical band of each level's hit volume (absolute height above the ground, metres).
BAND_HIGH_LO :: FIXED_ONE * 120 / 100
BAND_HIGH_HI :: FIXED_ONE * 170 / 100
BAND_MID_LO :: FIXED_ONE * 60 / 100
BAND_MID_HI :: FIXED_ONE * 130 / 100
BAND_LOW_LO :: 0
BAND_LOW_HI :: FIXED_ONE * 5 / 100 // a Low only reaches a fighter whose feet are within 5 cm of the ground
BAND_ABS_LO :: 0
BAND_ABS_HI :: FIXED_ONE * 170 / 100

Hit_Level :: enum i32 {
	High,
	Mid,
	Low,
	Absolute, // unblockable, still evadable (sidestep / sidewalk / backdash / range)
}

// What happened to an attack (stored in Fighter.out_kind as i32).
Hit_Kind :: enum i32 {
	None,
	Hit,
	Blocked,
	Whiff,
}

// Declared flags of a move (roadmap Phase 0). Read today (Phase 2, ADR 0023): `Homing` (tracking windows `track_left` /
// `track_right`), `High_Crush` (window `crush_from` .. `crush_until`; every Low, ADR 0027: the frames its squat pose is visible), `Forced_Crouch`, and `String_Link` (a link row is a string
// follow-up, never started from a press). Declared only: `Low_Crush` and `Armor` (Phase 6 / 8), `Launches_On_CH` and
// `Crumple_On_CH` (Phase 10 juggles).
Move_Flag :: enum u8 {
	Homing,
	High_Crush,
	Low_Crush,
	Armor,
	Launches_On_CH, // a counter-hit on this move will launch (Phase 10); today only `ch_hitstun` applies
	String_Link, // follow-up row of a string (`1,2`): reached only through the first move's `link_to`, never from a press
	Crumple_On_CH, // a counter-hit on this move will crumple the defender (Phase 10); declared, no reader yet
	Forced_Crouch, // a HIT leaves the defender in a crouching Hit_Stun (hurt cylinder 1.0 m, so Highs whiff); ADR 0023
	Launches_On_Hit, // a clean HIT launches (Jin's `+12a` / `+21a` / `+32a` on the chords); declared only until Phase 10 (juggles); implies Airborne there (ADR 0028)
	Unbufferable, // a motion / stance move (ADR 0034): never started from a press made while the fighter was not actionable (recovery, stun); the press must come at or after the step the fighter turned actionable (Fighter.free_mark). Read by move_for_command through scan_press
}

Move_Flags :: bit_set[Move_Flag;u16]

// Two-button chords (Phase 4, ADR 0028). `Hands` = 1+2, `Legs` = 3+4. The other pairs are reserved and start nothing:
// 1+3 / 2+4 = throws (Phase 9), 1+4 / 2+3 = Heat Burst (Phase 13).
Chord :: enum u8 {
	None,
	Hands,
	Legs,
}

// Two presses of a chord pair count as one chord when their press edges are at most this many frames apart (0 = same frame).
CHORD_WINDOW_FRAMES :: 2

// The direction a command needs, relative to the fighter, read from the pad on the frame of the button press edge
// (roadmap input priority 5 over 6: a directional normal beats the neutral one). `Neutral` also covers every direction
// that has no row of its own for the button (u, u/f, u/b, and d/f / f / b / d when the button has no such move).
Cmd_Dir :: enum u8 {
	Neutral,
	F,
	B,
	D,
	DF,
	DB,
}

// The stance a command needs on the press (ADR 0034): the move table keeps ONE row per (button, direction, stance). `Any` = the plain
// standing / crouching row. `Full_Crouch` = FC: the crouch posture has lasted FULL_CROUCH_FRAMES (is_full_crouch), `FC.d/f+4`.
// `Rising` = WS (while standing): the fighter is in the Rising window after releasing a full crouch, `WS+1`.
Move_Stance :: enum u8 {
	Any,
	Full_Crouch,
	Rising,
}

// Where a move's numbers come from (roadmap lock-in 5: Jin numbers are archetype defaults, retuned per fighter).
// Graybox = the pre-Phase-1 test rows. Jin_TK8 = startup and block / hit advantage adopted from assets/moves/reference/jin_tk8.json
// (active / recovery are ours, split so the advantage comes out exactly). Placeholder = our own number, no reference.
Move_Source :: enum u8 {
	Graybox,
	Jin_TK8,
	Placeholder,
}

// One follow-up of a string (Phase 3, ADR 0024): the row `to` is started by a buffered press of its own button inside the
// parent's frames `from` .. `until` (Tekken numbering, never before the parent's active frames are over). A branch with `dir` set
// needs exactly that direction on the press-edge frame (`1,d+3`); `Neutral` accepts any direction. When several branches have a
// buffered press, the more specific one (a set `dir`) wins, then the lower `prio`, then the earlier list position.
Branch :: struct {
	to:    i32, // follow-up row id (0 = unused slot)
	dir:   Cmd_Dir,
	from:  i32,
	until: i32,
	prio:  i32, // lower wins a tie between equally specific branches
}

MAX_EXTRA_BRANCHES :: 2 // a row has its primary branch (link_to / cancel_from_frame / cancel_until_frame, neutral, prio 0) plus these
MAX_BRANCHES :: 1 + MAX_EXTRA_BRANCHES

// One row of the move table (ADR 0017). `level` is the roadmap's `hit_level`. The game stays health-free (ADR 0006
// amendment): `damage`, `chip_on_block` and `hitstop` are DATA ONLY and never applied by the sim.
Move_Def :: struct {
	id:                i32, // row number, 1-based (1..4 = B1..B4 neutral, 5..8 = wake attacks, 9.. = directional hand moves and string links)
	name:              string,
	level:             Hit_Level,
	damage:            i32, // data only (no HP in this game)
	chip_on_block:     i32, // data only
	startup:           i32, // first active frame, Tekken numbering (entry step = frame 1)
	active:            i32, // frames the hit volume is live
	recovery:          i32,
	hitstop:           i32, // data only: freeze frames on contact, NOT applied yet
	blockstun:         i32, // frames the blocker is locked (entry step included)
	hitstun:           i32, // frames the victim is locked
	ch_hitstun:        i32, // hitstun when the hit is a counter-hit (0 = same as hitstun)
	cancel_from_frame: i32, // first frame (Tekken numbering) the move can link into `link_to` (0 = none); never before the active frames are over
	pushback:          Fixed, // radial pushback given to the defender
	reach:             Fixed, // hit-volume centre, from the attacker along its (locked) facing
	radius:            Fixed, // hit-volume radius (sphere on the ground plane; vertical band by level)
	knockdown:         bool, // a HIT launches the defender into Air_Hit (ADR 0009); blocked hits never do
	orient:            Fighter_State, // grounded orientation the knockdown ends in (FU/FD, FT/FA relative to the attacker); ignored without knockdown
	can_tech:          bool, // a knockdown by this row can be teched in the Kd_Bounce window (ignored without knockdown)
	flags:             Move_Flags,
	// ---- Phase 1 (ADR 0019): command and string data ----
	button:            Button, // the attack button that starts the move (a String_Link row: the button of the follow-up press)
	dir:               Cmd_Dir, // direction required on the press frame (ignored by String_Link rows)
	link_to:           i32, // id of the string follow-up row (0 = none); `cancel_from_frame` .. `cancel_until_frame` is its window
	cancel_until_frame: i32, // last frame (Tekken numbering) a follow-up press still links; after it the press is a fresh move
	source:            Move_Source,
	// ---- Phase 2 (ADR 0023): tracking and crush windows (frame numbers, entry step = 1; 0 = none) ----
	track_left:        i32, // Homing: while n <= this frame the hit volume re-aims at a defender on the attacker's LEFT (cross(face, to_defender) > 0)
	track_right:       i32, // Homing: same for a defender on the attacker's RIGHT
	crush_from:        i32, // High_Crush: first frame the attacker's own hurt cylinder is crouch height (highs whiff over it)
	crush_until:       i32, // High_Crush: last such frame
	// ---- Phase 3 (ADR 0024): extra string branches (the primary branch is link_to / cancel_from_frame / cancel_until_frame) ----
	extra:             [MAX_EXTRA_BRANCHES]Branch,
	// ---- Phase 4 (ADR 0028): chords. A chord row has `chord` set; `button` is its lower button (B1 or B3) ----
	chord:             Chord,
	// ---- Phase 6a (ADR 0034): stance rows ----
	stance:            Move_Stance, // the stance the press needs (`Any` for every row before 54); a stance row beats the `Any` row of the same (button, dir)
	// ---- Pushback feel (ADR 0035): 0 = the class default ----
	push_pct:          u16, // total slide in percent of `pushback` (0 = PUSH_PCT_DEFAULT 150, PUSH_PCT_STRING 100 for a String_Link row)
	block_split:       u8, // on block: percent of the total the DEFENDER slides (0 = BLOCK_SPLIT_DEFAULT 60); the attacker slides the rest. On hit the defender takes all
}

// Old name, kept so existing code and tests read unchanged.
Attack_Row :: Move_Def

// THE MOVE TABLE and the command table in one (ADR 0019). Rows 1..4 = the neutral move of each button (B1..B4, state
// Attack). Rows 5..8 = the wake attacks, one Fighter_State each (wake_attack_id); they are never started by a press.
// Rows 9.. = the Phase 1 hand moves: a directional single (`dir` + `button`) or a String_Link (`1,2`, reached only through
// the first move's `link_to`). A press picks the row with its button and the direction held on the press frame, else the
// neutral row of the button (move_for_command). Total lockout = startup + active + recovery. The advantage of each row
// (block / hit / CH) is derived by frame_advantage from the stun columns; `make framedata` measures it in the real sim.
ATTACKS :: [?]Move_Def {
	// 1 Jab (left hand): i10, +1 block, +8 hit; string 1,2
	{id = 1, name = "1 Jab", button = .B1, level = .High, startup = 10, active = 2, recovery = 15, blockstun = 19, hitstun = 26, pushback = FIXED_ONE * 15 / 100, reach = FIXED_ONE * 95 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, link_to = 16, cancel_from_frame = 12, cancel_until_frame = 20, source = .Jin_TK8, extra = {{to = 33, from = 12, until = 22, prio = 1}, {to = 34, from = 12, until = 22, prio = 2, dir = .D}}},
	// 2 Right jab: i10, 0 block, +9 hit; string 2,1
	{id = 2, name = "2 Right jab", button = .B2, level = .High, startup = 10, active = 2, recovery = 17, blockstun = 20, hitstun = 29, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, link_to = 17, cancel_from_frame = 12, cancel_until_frame = 22, source = .Jin_TK8, extra = {{to = 41, from = 12, until = 22, prio = 1}, {}}},
	// 3 left high kick: i14 High, -7 block, +4 hit (Jin_TK8 "Left High Kick")
	{id = 3, name = "3 Left high kick", button = .B3, level = .High, startup = 14, active = 2, recovery = 21, blockstun = 17, hitstun = 28, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, link_to = 46, cancel_from_frame = 16, cancel_until_frame = 28, source = .Jin_TK8},
	// 4 right roundhouse: i13 High, -9 / +10 / CH +13 (Jin_TK8), Homing: tracks a defender on the attacker's left until frame 15 (Phase 2 tracking test); the right side is not tracked
	{id = 4, name = "4 Right roundhouse", button = .B4, level = .High, startup = 13, active = 2, recovery = 24, blockstun = 18, hitstun = 37, ch_hitstun = 40, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 115 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.Homing}, track_left = 15, track_right = 0, source = .Jin_TK8},
	{id = 5, name = "5 Wake low kick", level = .Low, startup = 14, active = 3, recovery = 22, blockstun = 12, hitstun = 24, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	{id = 6, name = "6 Wake mid kick", level = .Mid, startup = 16, active = 3, recovery = 22, blockstun = 14, hitstun = 24, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	{id = 7, name = "7 Toe kick", level = .Low, startup = 10, active = 2, recovery = 16, blockstun = 10, hitstun = 22, pushback = FIXED_ONE * 10 / 100, reach = FIXED_ONE * 85 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral},
	{id = 8, name = "8 Spring kick", level = .Mid, startup = 14, active = 3, recovery = 11, blockstun = 14, hitstun = 26, pushback = FIXED_ONE * 40 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	// 9 d/f+1 mid left punch: i13, -3 / +4 / CH +6
	{id = 9, name = "9 d/f+1 Mid left punch", button = .B1, dir = .DF, level = .Mid, startup = 13, active = 2, recovery = 16, blockstun = 16, hitstun = 23, ch_hitstun = 25, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, link_to = 43, cancel_from_frame = 15, cancel_until_frame = 26, source = .Jin_TK8},
	// 10 d/f+2 mid right punch: i15, -9 / +6 / CH +11 (roadmap: launches on CH = Phase 10, flag only; reference is i16~17, so Placeholder)
	{id = 10, name = "10 d/f+2 Mid right punch", button = .B2, dir = .DF, level = .Mid, startup = 15, active = 2, recovery = 22, blockstun = 16, hitstun = 31, ch_hitstun = 36, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Launches_On_CH}, source = .Placeholder},
	// 11 f+2 high poke: i14, -6 / +4 (placeholder, no reference row)
	{id = 11, name = "11 f+2 High poke", button = .B2, dir = .F, level = .High, startup = 14, active = 2, recovery = 18, blockstun = 15, hitstun = 25, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, source = .Placeholder},
	// 12 b+2 backsway right punch: i15, -11 / 0; string b+2,1
	{id = 12, name = "12 b+2 Backsway right punch", button = .B2, dir = .B, level = .Mid, startup = 15, active = 2, recovery = 20, blockstun = 12, hitstun = 23, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, link_to = 19, cancel_from_frame = 17, cancel_until_frame = 29, source = .Jin_TK8},
	// 13 b+1 backsway left punch: i12 High, -9 / +2
	{id = 13, name = "13 b+1 Backsway left punch", button = .B1, dir = .B, level = .High, startup = 12, active = 2, recovery = 17, blockstun = 11, hitstun = 22, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 95 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, source = .Jin_TK8},
	// 14 d+1 crouch mid punch: i16, -8 / +2 (placeholder; NOT the Jin d+1 throw special)
	{id = 14, name = "14 d+1 Crouch mid punch", button = .B1, dir = .D, level = .Mid, startup = 16, active = 2, recovery = 18, blockstun = 13, hitstun = 23, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, source = .Placeholder},
	// 15 d/b+2 ducking mid punch: i16, -10 / -4; string d/b+2,2
	{id = 15, name = "15 d/b+2 Ducking mid punch", button = .B2, dir = .DB, level = .Mid, startup = 16, active = 2, recovery = 20, blockstun = 13, hitstun = 19, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, link_to = 18, cancel_from_frame = 18, cancel_until_frame = 28, source = .Jin_TK8, extra = {{to = 44, from = 18, until = 26, prio = 1}, {}}},
	// ---- string links: startup counts from the link step; advantage is measured from the link (own active / recovery) ----
	// 16 1,2 (High, High): -3 / +6
	{id = 16, name = "16 1,2 Right (High)", button = .B2, level = .High, startup = 4, active = 2, recovery = 17, blockstun = 17, hitstun = 26, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, link_to = 39, cancel_from_frame = 8, cancel_until_frame = 18, source = .Jin_TK8, extra = {{to = 40, from = 8, until = 18, prio = 1}, {}}},
	// 17 2,1 (High, Mid): -3 / +6
	{id = 17, name = "17 2,1 Left (Mid)", button = .B1, level = .Mid, startup = 5, active = 2, recovery = 18, blockstun = 18, hitstun = 27, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, link_to = 42, cancel_from_frame = 8, cancel_until_frame = 20, source = .Jin_TK8},
	// 18 d/b+2,2 (Mid, High): -12 / -7
	{id = 18, name = "18 d/b+2,2 Right (High)", button = .B2, level = .High, startup = 7, active = 2, recovery = 24, blockstun = 15, hitstun = 20, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, link_to = 45, cancel_from_frame = 10, cancel_until_frame = 18, source = .Jin_TK8},
	// 19 b+2,1 (Mid, Mid): -9 / +2
	{id = 19, name = "19 b+2,1 Left (Mid)", button = .B1, level = .Mid, startup = 6, active = 2, recovery = 20, blockstun = 14, hitstun = 25, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 20 GRAYBOX Absolute (the old button-4 row, ADR 0009 knockdown tests / goldens): d/b+3, NOT a Jin move; removed when Phase 6 / 8 give real launchers and unblockables
	{id = 20, name = "20 d/b+3 Absolute (graybox)", button = .B3, dir = .DB, level = .Absolute, startup = 40, active = 4, recovery = 28, blockstun = 0, hitstun = 40, pushback = FIXED_ONE * 50 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 45 / 100, knockdown = true, orient = .FUFT, can_tech = true},
	// 21 f+3 left sidekick: i14 Mid, -16 / -5 (Jin_TK8); string f+3~3
	{id = 21, name = "21 f+3 Left sidekick", button = .B3, dir = .F, level = .Mid, startup = 14, active = 2, recovery = 28, blockstun = 15, hitstun = 26, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 115 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, link_to = 32, cancel_from_frame = 16, cancel_until_frame = 19, source = .Jin_TK8},
	// 22 f+4 front thrust kick: i16 Mid, -8 / +4 (Jin_TK8 i16-17; CH launch +42a is Phase 10, flag only)
	{id = 22, name = "22 f+4 Front thrust kick", button = .B4, dir = .F, level = .Mid, startup = 16, active = 2, recovery = 24, blockstun = 19, hitstun = 31, pushback = FIXED_ONE * 40 / 100, reach = FIXED_ONE * 120 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Launches_On_CH}, source = .Jin_TK8},
	// 23 d+3 crouching left low kick: i15 Low, -14 / -3 (Jin_TK8), high crush frames 1..44 (ADR 0027, measured from the squat pose, placeholder); string d+3,3
	{id = 23, name = "23 d+3 Crouching low kick", button = .B3, dir = .D, level = .Low, startup = 15, active = 2, recovery = 27, blockstun = 16, hitstun = 27, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush}, link_to = 30, cancel_from_frame = 18, cancel_until_frame = 30, crush_from = 1, crush_until = 44, source = .Jin_TK8},
	// 24 d+4 right sweep: i16 Low, -12 / -1 (Jin_TK8 i16-17), high crush frames 1..46 (ADR 0027, placeholder window)
	{id = 24, name = "24 d+4 Right sweep", button = .B4, dir = .D, level = .Low, startup = 16, active = 2, recovery = 28, blockstun = 19, hitstun = 30, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush}, crush_from = 1, crush_until = 46, source = .Jin_TK8},
	// 25 d/b+4 right low roundhouse: i20 Low, -13 / +3 / CH +13 (Jin_TK8 i20-21), high crush frames 1..49 (ADR 0027, placeholder window)
	{id = 25, name = "25 d/b+4 Right low roundhouse", button = .B4, dir = .DB, level = .Low, startup = 20, active = 2, recovery = 27, blockstun = 17, hitstun = 33, ch_hitstun = 43, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush}, crush_from = 1, crush_until = 49, source = .Jin_TK8},
	// 26 b+3 left knee: i16 Mid, -6 / +5 (Jin_TK8); CH crumple is Phase 10, flag only
	{id = 26, name = "26 b+3 Left knee", button = .B3, dir = .B, level = .Mid, startup = 16, active = 2, recovery = 24, blockstun = 21, hitstun = 32, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 100 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Crumple_On_CH}, source = .Jin_TK8},
	// 27 b+4 spinning sidekick: i17 Mid, -7 (Jin_TK8 i17-18); hit +5 is ours (reference +15a launches, Phase 10); CH crumple flag only
	{id = 27, name = "27 b+4 Spinning sidekick", button = .B4, dir = .B, level = .Mid, startup = 17, active = 2, recovery = 26, blockstun = 22, hitstun = 34, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Crumple_On_CH}, source = .Placeholder},
	// 28 d/f+3 left roundhouse: i12 Mid, -8 / +3 (Jin_TK8), forced crouch on hit (roadmap); string d/f+3,3
	{id = 28, name = "28 d/f+3 Left roundhouse", button = .B3, dir = .DF, level = .Mid, startup = 12, active = 2, recovery = 22, blockstun = 17, hitstun = 28, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Forced_Crouch}, link_to = 31, cancel_from_frame = 15, cancel_until_frame = 26, source = .Jin_TK8},
	// 29 d/f+4 right spinning axe kick: i20 Mid, 0 / +8c (Jin_TK8 i20-21), forced crouch on hit
	{id = 29, name = "29 d/f+4 Right spinning axe kick", button = .B4, dir = .DF, level = .Mid, startup = 20, active = 2, recovery = 24, blockstun = 27, hitstun = 35, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Forced_Crouch}, source = .Jin_TK8},
	// ---- Phase 2 string links: startup counts from the link step; advantage is measured from the link ----
	// 30 d+3,3 (Low, Mid): -9 / +2 (placeholder: the reference has d+3,4 only)
	{id = 30, name = "30 d+3,3 Left (Mid)", button = .B3, level = .Mid, startup = 8, active = 2, recovery = 24, blockstun = 18, hitstun = 29, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link}, crush_from = 1, crush_until = 1, source = .Placeholder},
	// 31 d/f+3,3 (Mid, High): -8 / +4 (placeholder: no reference row)
	{id = 31, name = "31 d/f+3,3 Left (High)", button = .B3, level = .High, startup = 8, active = 2, recovery = 22, blockstun = 17, hitstun = 29, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Placeholder},
	// 32 f+3~3 Stinger (Mid, High): -8 / +8 (Jin_TK8 "Left Sidekick > Stinger"; startup from the link is ours)
	{id = 32, name = "32 f+3~3 Stinger (High)", button = .B3, level = .High, startup = 8, active = 2, recovery = 22, blockstun = 17, hitstun = 33, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// ---- Phase 3 string links (ADR 0024): startup counts from the link step; advantage is measured from the link ----
	// 33 1,3 Single Low (Low): Jin -12 / -1; startup from the link is ours
	{id = 33, name = "33 1,3 Left (Low)", button = .B3, level = .Low, startup = 9, active = 2, recovery = 24, blockstun = 15, hitstun = 26, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link}, link_to = 35, cancel_from_frame = 11, cancel_until_frame = 24, crush_from = 6, crush_until = 26, source = .Jin_TK8, extra = {{to = 36, from = 11, until = 24, prio = 1}, {}}},
	// 34 1,d+3 (High, Low): the directional branch of 1,3, placeholder -14 / -3 (slower than 1,3 so the two are told apart by data)
	{id = 34, name = "34 1,d+3 Left (Low)", button = .B3, level = .Low, startup = 11, active = 2, recovery = 25, blockstun = 14, hitstun = 25, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link}, crush_from = 6, crush_until = 29, source = .Placeholder},
	// 35 1,3,4 Double Low (Low): Jin -13 / +3, CH launch is Phase 10 (flag only)
	{id = 35, name = "35 1,3,4 Right (Low)", button = .B4, level = .Low, startup = 10, active = 2, recovery = 26, blockstun = 16, hitstun = 32, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link, .Launches_On_CH}, crush_from = 1, crush_until = 29, source = .Jin_TK8},
	// 36 1,3,2 stress chain (High): placeholder -9 / +2
	{id = 36, name = "36 1,3,2 Right (High)", button = .B2, level = .High, startup = 8, active = 2, recovery = 20, blockstun = 14, hitstun = 25, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 100 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link}, link_to = 37, cancel_from_frame = 10, cancel_until_frame = 22, crush_from = 1, crush_until = 1, source = .Placeholder},
	// 37 1,3,2,1 stress chain (Mid): placeholder -10 / +2
	{id = 37, name = "37 1,3,2,1 Left (Mid)", button = .B1, level = .Mid, startup = 7, active = 2, recovery = 21, blockstun = 14, hitstun = 26, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 100 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, link_to = 38, cancel_from_frame = 9, cancel_until_frame = 22, source = .Placeholder},
	// 38 1,3,2,1,4 stress chain end (Mid): placeholder -13 / +5
	{id = 38, name = "38 1,3,2,1,4 Right (Mid)", button = .B4, level = .Mid, startup = 9, active = 2, recovery = 27, blockstun = 17, hitstun = 35, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Placeholder},
	// 39 1,2,3 Axe Kick (Mid): Jin block +0, hit is ours (+8; the reference +31d is a knockdown, Phase 10)
	{id = 39, name = "39 1,2,3 Axe kick (Mid)", button = .B3, level = .Mid, startup = 10, active = 2, recovery = 15, blockstun = 18, hitstun = 26, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Placeholder},
	// 40 1,2,4 Spinning Hook Kick (High): Jin block -4, hit is ours (+6; the reference +23a launches, Phase 10)
	{id = 40, name = "40 1,2,4 Hook kick (High)", button = .B4, level = .High, startup = 9, active = 2, recovery = 18, blockstun = 17, hitstun = 27, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Placeholder},
	// 41 2,4 Switchblade (High): Jin -13 / +7
	{id = 41, name = "41 2,4 Switchblade (High)", button = .B4, level = .High, startup = 8, active = 2, recovery = 26, blockstun = 16, hitstun = 36, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 42 2,1,4 Roundhouse (Mid): Jin -10 / +3, CH launch is Phase 10 (flag only)
	{id = 42, name = "42 2,1,4 Roundhouse (Mid)", button = .B4, level = .Mid, startup = 9, active = 2, recovery = 24, blockstun = 17, hitstun = 30, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link, .Launches_On_CH}, source = .Jin_TK8},
	// 43 d/f+1,4 High Roundhouse (High): Jin -9 / +10, CH launch is Phase 10 (flag only)
	{id = 43, name = "43 d/f+1,4 Roundhouse (High)", button = .B4, level = .High, startup = 8, active = 2, recovery = 23, blockstun = 17, hitstun = 36, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link, .Launches_On_CH}, source = .Jin_TK8},
	// 44 d/b+2,3 Cascade Kick (Mid): Jin -8 / +7 (the reference marks the hit airborne, not modelled)
	{id = 44, name = "44 d/b+2,3 Cascade kick (Mid)", button = .B3, level = .Mid, startup = 10, active = 2, recovery = 22, blockstun = 17, hitstun = 32, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 45 d/b+2,2,3 Savage Sword kick (Mid): Jin block -9, hit is ours (+8; the reference +20a launches, Phase 10)
	{id = 45, name = "45 d/b+2,2,3 Kick (Mid)", button = .B3, level = .Mid, startup = 10, active = 2, recovery = 23, blockstun = 17, hitstun = 34, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Placeholder},
	// 46 3,1 Follow-up Punch (High): Jin -1 / +7
	{id = 46, name = "46 3,1 Follow-up punch (High)", button = .B1, level = .High, startup = 8, active = 2, recovery = 14, blockstun = 16, hitstun = 24, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 100 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, link_to = 47, cancel_from_frame = 10, cancel_until_frame = 18, source = .Jin_TK8},
	// 47 3,1,4 Kishin Rekko (Low): Jin -13 / +3, CH launch is Phase 10 (flag only)
	{id = 47, name = "47 3,1,4 Kishin Rekko (Low)", button = .B4, level = .Low, startup = 10, active = 2, recovery = 26, blockstun = 16, hitstun = 32, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .String_Link, .Launches_On_CH}, crush_from = 6, crush_until = 29, source = .Jin_TK8},
	// ---- Phase 4 chords (ADR 0028): `button` is the lower button of the pair, `chord` the pair; started by both buttons inside CHORD_WINDOW_FRAMES ----
	// 48 1+2 Median Line Destruction: i13 Mid, -14 / +12a (Jin_TK8; the launch is Phase 10, flag only; the reference's 3 hits are one hit here)
	{id = 48, name = "48 1+2 Median line destruction", button = .B1, chord = .Hands, level = .Mid, startup = 13, active = 2, recovery = 27, blockstun = 16, hitstun = 42, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Launches_On_Hit}, source = .Jin_TK8},
	// 49 f+1+2 Double Chamber Punch: i14 High, -6 / +21a (Jin_TK8; two hits in the reference, ONE hit here; the launch is Phase 10, flag only)
	{id = 49, name = "49 f+1+2 Double chamber punch", button = .B1, chord = .Hands, dir = .F, level = .High, startup = 14, active = 2, recovery = 24, blockstun = 21, hitstun = 48, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.Launches_On_Hit}, source = .Jin_TK8},
	// 50 d/f+1+2: the reference has NO Jin d/f+1+2; our own two-hand mid, Placeholder: i17 Mid, -12 / +3
	{id = 50, name = "50 d/f+1+2 Two-hand mid", button = .B1, chord = .Hands, dir = .DF, level = .Mid, startup = 17, active = 2, recovery = 22, blockstun = 13, hitstun = 28, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, source = .Placeholder},
	// 51 b+1+2 Suigetsu Strike: i23 Mid, -12 / +6 (Jin_TK8 i23~24; the punch sabaki window is Phase 8, not modelled)
	{id = 51, name = "51 b+1+2 Suigetsu strike", button = .B1, chord = .Hands, dir = .B, level = .Mid, startup = 23, active = 2, recovery = 26, blockstun = 17, hitstun = 35, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, source = .Jin_TK8},
	// 52 3+4: Jin has no standing 3+4 (b+3+4 / f+3+4 are stances, Phase 7); our own double kick, Placeholder: i16 Mid, -13 / +3
	{id = 52, name = "52 3+4 Double kick", button = .B3, chord = .Legs, level = .Mid, startup = 16, active = 2, recovery = 26, blockstun = 16, hitstun = 32, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 115 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, source = .Placeholder},
	// 53 d+3+4 Double Lift Kick: i15 Mid, -19 / +32a (Jin_TK8; two hits, one here; launch flag only); the reference gives no crush data: the high-crush window is a Placeholder measured from the pose (ADR 0027 method)
	{id = 53, name = "53 d+3+4 Double lift kick", button = .B3, chord = .Legs, dir = .D, level = .Mid, startup = 15, active = 2, recovery = 36, blockstun = 20, hitstun = 71, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.High_Crush, .Launches_On_Hit}, crush_from = 1, crush_until = 53, source = .Jin_TK8},
	// ---- Phase 6a (ADR 0034): FC / WS attacks off the Crouch / Rising states. `stance` is the stance the press needs; Unbufferable = never from a press made in a recovery ----
	// 54 WS+1 Solar Plexus Strike: i13 Mid, -6 / +5 (Jin_TK8 ws1 i13~14); the WS strings (ws1,2 ws1,3 ...) are Phase 7
	{id = 54, name = "54 WS+1 Solar plexus strike", button = .B1, stance = .Rising, level = .Mid, startup = 13, active = 2, recovery = 18, blockstun = 15, hitstun = 26, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Unbufferable}, source = .Jin_TK8},
	// 55 WS+2 Crouching Uppercut: i14 Mid, -12 / +39a (Jin_TK8 ws2 i14~15; the launch is Phase 10, flag only; hit +39 is the reference number)
	{id = 55, name = "55 WS+2 Crouching uppercut", button = .B2, stance = .Rising, level = .Mid, startup = 14, active = 2, recovery = 22, blockstun = 13, hitstun = 64, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Unbufferable, .Launches_On_Hit}, source = .Jin_TK8},
	// 56 WS+4 Rising Mid Kick: i11 Mid, -3 / +8 (Jin_TK8 ws4 i11~12; WS+4 was deferred from Phase 2)
	{id = 56, name = "56 WS+4 Rising mid kick", button = .B4, stance = .Rising, level = .Mid, startup = 11, active = 2, recovery = 16, blockstun = 16, hitstun = 27, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Unbufferable}, source = .Jin_TK8},
	// 57 FC.d/f+4 Right Sweep (2): i21 Low, -26 / +2 (Jin_TK8 FC.df+4 i21~22; CH launch is Phase 10, flag only). Needs the FULL crouch (else d/f+4 is the row 29 axe kick). The high-crush window covers the whole move (ADR 0027 method, Placeholder window)
	{id = 57, name = "57 FC.d/f+4 Right sweep (2)", button = .B4, dir = .DF, stance = .Full_Crouch, level = .Low, startup = 21, active = 2, recovery = 34, blockstun = 11, hitstun = 39, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.Unbufferable, .High_Crush, .Launches_On_CH}, crush_from = 1, crush_until = 57, source = .Jin_TK8},
}
WAKE_ATTACK_FIRST :: 5 // attack id of Wake_Low_Kick; ids 5..8 follow the state order
WAKE_ATTACK_LAST :: 8
ATTACK_ROWS :: len(ATTACKS)

// Attack id (row 5..8) of a wake attack state, 0 for every other state.
wake_attack_id :: proc "contextless" (st: Fighter_State) -> i32 {
	#partial switch st {
	case .Wake_Low_Kick:
		return 5
	case .Wake_Mid_Kick:
		return 6
	case .Toe_Kick:
		return 7
	case .Spring_Kick:
		return 8
	}
	return 0
}

// Is `id` a row a press (or a string link) can start in the Attack state? Rows 1..4 and 9.. yes; the wake rows 5..8 belong
// to their own states and are never the `atk` of Attack.
is_move_row :: proc "contextless" (id: i32) -> bool {
	return id >= 1 && id <= ATTACK_ROWS && (id < WAKE_ATTACK_FIRST || id > WAKE_ATTACK_LAST)
}

// The attack row a fighter is currently running (0 = none): Attack uses a move row, a wake attack state its own id.
live_attack_id :: proc "contextless" (f: ^Fighter) -> i32 {
	if f.state == .Attack {
		return is_move_row(f.atk) ? f.atk : 0
	}
	id := wake_attack_id(f.state)
	return (id != 0 && f.atk == id) ? id : 0
}

ATTACK_BUTTONS :: [4]Button{.B1, .B2, .B3, .B4}

// The button that starts row `id` (rows 1..4 = B1..B4; every other row carries its own `button`).
attack_button :: proc "contextless" (id: i32) -> Button {
	if id >= 1 && id <= len(ATTACK_BUTTONS) {
		b := ATTACK_BUTTONS
		return b[id - 1]
	}
	return attack_row(id).button
}

// The attack buttons that must be pressed to start row `id`: the one button, or both of a chord row.
attack_press :: proc "contextless" (id: i32) -> Input {
	r := attack_row(id)
	switch r.chord {
	case .None:
		return {attack_button(id)}
	case .Hands:
		return {.B1, .B2}
	case .Legs:
		return {.B3, .B4}
	}
	return {}
}

// The chord command table lookup: the row of `c` whose `dir` is exactly `d`, else the neutral row of the chord. 0 = the chord starts
// nothing in that direction: d/b+1+2 (Power Stance) and b+3+4 / f+3+4 (stance entries) are Phase 7 and stay inert until then.
chord_for_command :: proc "contextless" (c: Chord, d: Cmd_Dir) -> i32 {
	if c == .None || (c == .Hands && d == .DB) || (c == .Legs && (d == .B || d == .F)) {return 0}
	rows := ATTACKS
	neutral: i32
	for r in rows {
		if r.chord != c {continue}
		if r.dir == d {return r.id}
		if r.dir == .Neutral {neutral = r.id}
	}
	return neutral
}

// The command table lookup (roadmap input priority 5 over 6): the row of `button` whose `dir` is exactly `d`, else the
// neutral row of the button (id 1..4). String links, chords and wake rows are never a single-button command. Pure data scan.
// Stance rows (ADR 0034): when `st` is not `Any`, the row of this button, direction AND stance wins first (`WS+1`: Rising, Neutral;
// `FC.d/f+4`: Full_Crouch, DF); a stance row never answers another stance. `buffered` = the press was made before the fighter turned
// actionable: an `Unbufferable` row is skipped, so the press falls through to the plain row of the same command.
move_for_command :: proc "contextless" (button: Button, d: Cmd_Dir, st := Move_Stance.Any, buffered := false) -> i32 {
	rows := ATTACKS
	if st != .Any {
		for r in rows {
			if r.button == button && r.dir == d && r.stance == st && r.chord == .None && is_move_row(r.id) && .String_Link not_in r.flags && !(buffered && .Unbufferable in r.flags) {return r.id}
		}
	}
	if d != .Neutral {
		for r in rows {
			if r.button == button && r.dir == d && r.stance == .Any && r.chord == .None && is_move_row(r.id) && .String_Link not_in r.flags {return r.id}
		}
	}
	for b, i in ATTACK_BUTTONS {
		if b == button {return i32(i + 1)}
	}
	return 0
}

attack_row :: proc "contextless" (id: i32) -> Move_Def {
	rows := ATTACKS
	return rows[clamp(int(id) - 1, 0, len(rows) - 1)]
}

// Branch `k` (0 .. MAX_BRANCHES - 1) of a row: 0 = the primary (link_to), 1.. = `extra`. `to == 0` = no branch in that slot.
row_branch :: proc "contextless" (r: Move_Def, k: int) -> Branch {
	if k == 0 {return {to = r.link_to, from = r.cancel_from_frame, until = r.cancel_until_frame}}
	if k > 0 && k < MAX_BRANCHES {return r.extra[k - 1]}
	return {}
}

// Does any branch of `r` lead to row `id`? (the parent search of the audit tools and tests)
row_links_to :: proc "contextless" (r: Move_Def, id: i32) -> bool {
	if id == 0 {return false}
	for k in 0 ..< MAX_BRANCHES {
		if row_branch(r, k).to == id {return true}
	}
	return false
}

// The row whose branch leads to `id` (0 = none; every link row of the table has exactly one parent).
link_parent :: proc "contextless" (id: i32) -> i32 {
	rows := ATTACKS
	for r in rows {
		if row_links_to(r, id) {return r.id}
	}
	return 0
}

// The branch of `row` a fighter's buffered presses take at parent frame `n` (Tekken numbering), or `{}` (to == 0) if none.
// `pressed` = the attack buttons with an unconsumed press edge inside the attack buffer; `pad[b]` = the direction held on the
// newest such edge of button b. Specificity wins (a branch with `dir` set over a neutral one), then the lower `prio`,
// then the earlier slot. Pure and shared by the sim and the tests.
pick_branch :: proc "contextless" (row: Move_Def, n: i32, pad: [Button]Cmd_Dir, pressed: Input) -> Branch {
	best: Branch
	best_score := min(i32)
	for k in 0 ..< MAX_BRANCHES {
		b := row_branch(row, k)
		if b.to == 0 || n < b.from || n > b.until {continue}
		btn := attack_row(b.to).button
		if btn not_in pressed {continue}
		if b.dir != .Neutral && pad[btn] != b.dir {continue}
		score := (b.dir != .Neutral ? 1000 : 0) - b.prio * 10 - i32(k)
		if score > best_score {
			best, best_score = b, score
		}
	}
	return best
}

// The gap between the parent's stun ending and the follow-up's first active frame when the follow-up press takes the branch at parent
// frame `n` (Tekken numbering): <= 0 = the follow-up lands while the defender is still locked (a true string: guaranteed after a hit,
// blockstring on block), > 0 = that many free frames for the defender (a delayed press: the fuzzy-guard window, the defender may duck,
// mash or step; a stand guard that is held simply guards again). `kind` picks the stun (.Blocked blockstun, .Hit hitstun). Pure data;
// `test_p3_sync_the_gap_formula_matches_the_real_sim` verifies it against the sim.
branch_gap :: proc "contextless" (parent, link: Move_Def, n: i32, kind: Hit_Kind) -> i32 {
	stun := kind == .Blocked ? parent.blockstun : parent.hitstun
	return n + link.startup - (parent.startup + stun + 1)
}

attack_total :: proc "contextless" (r: Move_Def) -> i32 {
	return r.startup + r.active + r.recovery
}

// Frame advantage of the attacker, from the data alone (roadmap Phase 0): the defender's stun remaining after the hit
// frame minus the attacker's lockout remaining after the hit frame. The hit frame is the move's first active frame and
// is frame 1 of the stun (entry step included), so: (stun - 1) - (active + recovery). `.Blocked` uses blockstun, `.Hit`
// uses hitstun (ch_hitstun when `counter` and set). Any other kind has no advantage (0). Verified against the real
// sim by tests/sim p0 tests (the first step each fighter is free again).
frame_advantage :: proc "contextless" (m: Move_Def, kind: Hit_Kind, counter := false) -> i32 {
	stun: i32
	#partial switch kind {
	case .Blocked:
		stun = m.blockstun
	case .Hit:
		stun = hit_stun_length(m, counter)
	case:
		return 0
	}
	return stun - 1 - (m.active + m.recovery)
}

// Hitstun a hit of `m` gives: the counter-hit length when this is a counter-hit and the row defines one, else hitstun.
hit_stun_length :: proc "contextless" (m: Move_Def, counter: bool) -> i32 {
	return (counter && m.ch_hitstun > 0) ? m.ch_hitstun : m.hitstun
}

// Hit_Stun marks, stored in Fighter.block_stance (Block_Stun alone uses 0 / 1 for stand / crouch block). Two bits: a
// counter-hit and a forced crouch (Move_Flag.Forced_Crouch, ADR 0023); both may be set.
STANCE_FORCED_CROUCH :: 1
STANCE_COUNTER_HIT :: 2
STANCE_HIT_MAX :: 3 // sanitize bound of a Hit_Stun

// Is this fighter in a counter-hit Hit_Stun?
is_counter_hit :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Hit_Stun && f.block_stance & STANCE_COUNTER_HIT != 0
}

// Is this fighter in a Hit_Stun that left it crouching (a hit of a Forced_Crouch move)?
is_forced_crouch :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Hit_Stun && f.block_stance & STANCE_FORCED_CROUCH != 0
}

// Is the attacker inside the high-crush window of its own move (Move_Flag.High_Crush)? Its hurt cylinder is then crouch height,
// so a High that reaches it whiffs by geometry; a Mid or Low still connects.
in_high_crush :: proc "contextless" (f: ^Fighter) -> bool {
	id := live_attack_id(f)
	if id == 0 {return false}
	r := attack_row(id)
	n := f.state_frame + 1
	return .High_Crush in r.flags && n >= r.crush_from && n <= r.crush_until
}

// Is the defender inside the STARTUP of its own attack (a hit now is a counter-hit)? Startup = before the first
// active frame; a fighter already active at the same step trades instead (no CH, both are hit).
@(private)
in_attack_startup :: proc "contextless" (f: ^Fighter) -> bool {
	id := live_attack_id(f)
	return id != 0 && f.state_frame + 1 < attack_row(id).startup
}

// Stores the result of this fighter's last attack (HUD flash + tests).
@(private)
record_out :: proc "contextless" (f: ^Fighter, kind: Hit_Kind, level: Hit_Level) {
	f.out_kind = i32(kind)
	f.out_level = i32(level)
	f.out_frame = f.hist_n
}

// ---- Volumes ----

attack_active :: proc "contextless" (f: ^Fighter) -> bool {
	id := live_attack_id(f)
	if id == 0 {return false}
	r := attack_row(id)
	n := f.state_frame + 1 // Tekken frame number: the entry step is frame 1
	return n >= r.startup && n < r.startup + r.active
}

level_band :: proc "contextless" (l: Hit_Level) -> (lo, hi: Fixed) {
	switch l {
	case .High:
		return BAND_HIGH_LO, BAND_HIGH_HI
	case .Mid:
		return BAND_MID_LO, BAND_MID_HI
	case .Low:
		return BAND_LOW_LO, BAND_LOW_HI
	case .Absolute:
		return BAND_ABS_LO, BAND_ABS_HI
	}
	return 0, 0
}

// The live hit volume of an attacker (ok = false when nothing is active).
attack_volume :: proc "contextless" (f: ^Fighter) -> (c: Vec2, r, y0, y1: Fixed, ok: bool) {
	if !attack_active(f) {return}
	row := attack_row(live_attack_id(f))
	y0, y1 = level_band(row.level)
	return vec2_add(f.pos, vec2_scale(f.face, row.reach)), row.radius, y0, y1, true
}

@(private)
is_crouched :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Crouch || f.state == .Crouch_Block || f.state == .Crouch_Walk || f.state == .Crouch_Dash || f.state == .Bt_Crouch || f.state == .Wake_Crouch || (f.state == .Block_Stun && f.block_stance == 1) || is_forced_crouch(f) || in_high_crush(f) || in_crouch_start(f)
}

// Fighters that are rolling or still low to the ground use the 0.3 m grounded hurt volume: High and Mid pass
// over them by GEOMETRY, Low / Absolute still reach (grounded.md decisions 5 and 6). Wake moves are low only
// until their first active frame (startup), standing afterwards.
@(private)
is_low_body :: proc "contextless" (f: ^Fighter) -> bool {
	#partial switch f.state {
	case .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll:
		return true
	case .Wake_Backdash:
		return f.state_frame < WAKE_BACKDASH_RISE
	case .Spring_Kick:
		return f.state_frame < SPRING_KICK_RISE
	case .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick:
		return f.state_frame + 1 < attack_row(wake_attack_id(f.state)).startup
	}
	return false
}

// The one invulnerability geometry cannot express: the first TECH_INVULN_FRAMES of a tech roll dodge every level.
@(private)
is_invulnerable :: proc "contextless" (f: ^Fighter) -> bool {
	#partial switch f.state {
	case .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll:
		return f.state_frame < TECH_INVULN_FRAMES
	}
	return false
}

// Hurt cylinder: radius = pushbox radius, height by stance, floor = the fighter's y (airborne lifts it).
hurt_volume :: proc "contextless" (f: ^Fighter) -> (c: Vec2, r, y0, y1: Fixed) {
	h := Fixed(is_crouched(f) ? HURT_CROUCH_H : HURT_STAND_H)
	if f.state == .Kd_Bounce || is_grounded_state(f.state) || is_low_body(f) {
		h = HURT_GROUND_H // on the floor (Air_Hit keeps the standing cylinder, lifted by y)
	}
	return f.pos, PUSHBOX_RADIUS, f.y, f.y + h
}

// Homing (ADR 0023): the hit-volume centre of a Homing move re-aimed at the defender's current ground position (same reach),
// while the frame is inside the tracking window of the side the defender is on. Straight ahead needs no tracking.
@(private)
tracked_centre :: proc "contextless" (a, d: ^Fighter, row: Move_Def, c: Vec2) -> Vec2 {
	if .Homing not_in row.flags {return c}
	to := vec2_sub(d.pos, a.pos)
	side := i64(a.face.x) * i64(to.z) - i64(a.face.z) * i64(to.x) // > 0: defender on the attacker's left
	n := a.state_frame + 1
	if (side > 0 && n <= row.track_left) || (side < 0 && n <= row.track_right) {
		return vec2_add(a.pos, vec2_scale(vec2_normalize(to), row.reach))
	}
	return c
}

@(private)
hit_connects :: proc "contextless" (a, d: ^Fighter) -> bool {
	c, hr, y0, y1, ok := attack_volume(a)
	if !ok || is_invulnerable(d) {return false}
	c = tracked_centre(a, d, attack_row(live_attack_id(a)), c)
	dc, dr, dy0, dy1 := hurt_volume(d)
	if y1 < dy0 || y0 > dy1 {return false} // ducked under / jumped over
	dx := i64(dc.x) - i64(c.x)
	dz := i64(dc.z) - i64(c.z)
	reach := i64(hr) + i64(dr)
	return dx * dx + dz * dz <= reach * reach
}

// ---- Defence ----
Guard_Kind :: enum u8 {
	None,
	Stand, // Walk_B, Guard, standing blockstun: blocks High and Mid
	Crouch, // Crouch_Block, crouch blockstun: blocks Low
}

guard_kind :: proc "contextless" (d: ^Fighter) -> Guard_Kind {
	#partial switch d.state {
	case .Walk_B, .Guard:
		return .Stand
	case .Crouch_Block:
		return .Crouch
	case .Block_Stun:
		return d.block_stance == 1 ? .Crouch : .Stand
	}
	return .None
}

// Does this stance block a hit of this level that already reached the hurt volume?
guard_blocks :: proc "contextless" (g: Guard_Kind, l: Hit_Level) -> bool {
	switch l {
	case .High, .Mid:
		return g == .Stand
	case .Low:
		return g == .Crouch
	case .Absolute:
		return false
	}
	return false
}

// ---- Resolution (after movement; both directions decided from the same snapshot, then applied) ----
@(private)
Pending_Hit :: struct {
	kind:  Hit_Kind,
	row:   Move_Def,
	guard: Guard_Kind,
	ch:    bool, // counter-hit: the defender was in the startup of its own attack when this hit landed
}

@(private)
resolve_combat :: proc "contextless" (s: ^Game_State) {
	pend: [2]Pending_Hit
	for i in 0 ..< 2 {
		a, d := &s.fighters[i], &s.fighters[1 - i]
		if a.has_hit != 0 || !hit_connects(a, d) {continue}
		row := attack_row(live_attack_id(a))
		g := guard_kind(d)
		kind: Hit_Kind = guard_blocks(g, row.level) ? .Blocked : .Hit
		pend[i] = {kind, row, g, kind == .Hit && in_attack_startup(d)}
	}
	// pass A: attacker bookkeeping (before any defender changes, so a trade is order independent)
	for i in 0 ..< 2 {
		p := pend[i]
		if p.kind == .None {continue}
		a := &s.fighters[i]
		a.has_hit = 1
		record_out(a, p.kind, p.row.level)
	}
	// pass B: defender reactions; a defender interrupted mid-attack loses the move (Attack's exit hook)
	for i in 0 ..< 2 {
		p := pend[i]
		if p.kind == .None {continue}
		d := &s.fighters[1 - i]
		if p.kind == .Blocked {
			enter_stun(d, .Block_Stun, p.row.blockstun, p.guard == .Crouch ? 1 : 0, push_defender(p.row, .Blocked))
		} else if is_lockout_state(d.state) {
			// lockout: Air_Hit / Kd_Bounce / grounded / Wake_Stand / Wake_Crouch take the hit as recorded only (no juggle, no re-knockdown);
			// rolls, Wake_Backdash and the wake attacks are NOT lockouts: a hit that reaches them interrupts like any state
		} else if p.row.knockdown { // ground or air: launched away from the attacker (ADR 0009)
			knock_down(d, s.fighters[i].pos, p.row.orient, GROUNDED_MAX_FRAMES, p.row.can_tech)
		} else if d.state != .Jump { // an air hit has no reaction: the jump arc continues (juggle is backlog)
			stance: i32 = p.ch ? STANCE_COUNTER_HIT : 0
				if .Forced_Crouch in p.row.flags {stance |= STANCE_FORCED_CROUCH}
				enter_stun(d, .Hit_Stun, hit_stun_length(p.row, p.ch), stance, push_defender(p.row, .Hit))
		}
	}
	// pass C (ADR 0035): on a block the attacker slides back too. After pass B so an attacker that was hit in the same step (a trade) keeps the
	// stun slide of its own defender role.
	for i in 0 ..< 2 {
		p := pend[i]
		a := &s.fighters[i]
		if p.kind == .Blocked && PUSHBACK_FEEL && slides_as_attacker(a) {
			a.push_left = min(a.push_left + push_attacker(p.row), FIXED_ONE)
		}
	}
}

// Total slide of a move in metres: `pushback` x push_pct.
@(private)
push_total :: proc "contextless" (row: Move_Def) -> Fixed {
	if !PUSHBACK_FEEL {return row.pushback}
	pct := Fixed(row.push_pct)
	if pct == 0 {pct = in_string(row) ? PUSH_PCT_STRING : PUSH_PCT_DEFAULT}
	return min(row.pushback * pct / 100, FIXED_ONE)
}

@(private)
in_string :: proc "contextless" (row: Move_Def) -> bool {
	return .String_Link in row.flags || row.link_to != 0 || row.extra[0].to != 0 || row.extra[1].to != 0
}

// The part of the slide the defender takes (all of it on a hit, `block_split` % on a block).
@(private)
push_defender :: proc "contextless" (row: Move_Def, kind: Hit_Kind) -> Fixed {
	t := push_total(row)
	if !PUSHBACK_FEEL || kind != .Blocked {return t}
	split := row.block_split == 0 ? Fixed(BLOCK_SPLIT_DEFAULT) : Fixed(min(row.block_split, 100))
	return t * split / 100
}

// The rest of a blocked slide: the attacker's share.
@(private)
push_attacker :: proc "contextless" (row: Move_Def) -> Fixed {
	return push_total(row) - push_defender(row, .Blocked)
}

// The attacker keeps sliding while it is in its move (a string link stays in `.Attack`, a wake attack is its own state).
@(private)
slides_as_attacker :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Attack || wake_attack_id(f.state) != 0
}

// Pushback this step for fighter i (radial, away from the opponent), and how far it was asked to move. `dir` = unit P1 -> P2.
// ADR 0035: an ease-out (1 / PUSH_DIV of what is left, clamped to PUSH_MIN .. PUSH_MAX) for a stunned defender and for an attacker inside its
// move; any other state drops the slide.
@(private)
pushback_step :: proc "contextless" (f: ^Fighter, i: int, dir: Vec2) -> (Vec2, Fixed) {
	stunned := f.state == .Hit_Stun || f.state == .Block_Stun
	if !stunned && !(PUSHBACK_FEEL && slides_as_attacker(f)) {
		f.push_left = 0
		return {}, 0
	}
	if f.push_left <= 0 {return {}, 0}
	amt := Fixed(PUSH_SPEED)
	if PUSHBACK_FEEL {
		amt = clamp((f.push_left + PUSH_DIV - 1) / PUSH_DIV, Fixed(PUSH_MIN), Fixed(PUSH_MAX))
	}
	amt = min(f.push_left, amt)
	f.push_left -= amt
	return vec2_scale(i == 0 ? vec2_neg(dir) : dir, amt), amt
}

// Hostile state clamp for the combat fields (called from sanitize; no-op for sim-produced state).
@(private)
sanitize_combat :: proc "contextless" (f: ^Fighter) {
	f.atk = clamp(f.atk, 0, ATTACK_ROWS)
	if f.state == .Attack && !is_move_row(f.atk) {
		enter_state(f, .Neutral)
	}
	if id := wake_attack_id(f.state); id != 0 {
		f.atk = id // a wake attack state IS its row
	} else if f.state != .Attack {
		f.atk = 0
		f.has_hit = 0
	}
	f.has_hit = clamp(f.has_hit, 0, 1)
	f.stun_len = clamp(f.stun_len, 0, STUN_CAP)
	if (f.state == .Hit_Stun || f.state == .Block_Stun) && f.stun_len == 0 {
		enter_state(f, .Neutral) // a stun without a length is meaningless
	}
	f.block_stance = clamp(f.block_stance, 0, f.state == .Hit_Stun ? STANCE_HIT_MAX : 1)
	if f.state != .Hit_Stun && f.state != .Block_Stun {
		f.stun_len = 0
		f.block_stance = 0
	}
	f.push_left = clamp(f.push_left, 0, FIXED_ONE)
	f.out_kind = clamp(f.out_kind, 0, i32(Hit_Kind.Whiff))
	f.out_level = clamp(f.out_level, 0, i32(Hit_Level.Absolute))
	f.out_frame = clamp(f.out_frame, 0, f.hist_n)
	if f.state == .Attack { // ADR 0031: the start state of the move; anything unusable falls back to Neutral
		r := &f.resume
		if !valid_state(r.from) || r.from == .Attack {r.from = .Neutral}
		r.frame = clamp(r.frame, 0, STATE_FRAME_CAP)
		r.hold_age = clamp(r.hold_age, 0, 32)
		r.mark = clamp(r.mark, 0, f.hist_n)
		r.face = {clamp(r.face.x, -FIXED_ONE, FIXED_ONE), clamp(r.face.z, -FIXED_ONE, FIXED_ONE)}
	} else {
		f.resume = {}
	}
	sanitize_knockdown(f)
}
