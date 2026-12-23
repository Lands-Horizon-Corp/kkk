package sim

// Hit / hurt volumes, blocking by hit level, stun, pushback. See docs/systems/combat.md and
// ADR 0006. Pure fixed-point, contextless, no state of its own (everything lives in Fighter).

// ---- Combat_Tuning: placeholder numbers, all tunable. Distances in metres (16.16), times in frames. ----
ATTACK_BUFFER_FRAMES :: 4 // an attack press up to this many frames before the fighter is free still starts the move
PUSH_SPEED :: FIXED_ONE * 5 / 100 // pushback applied per frame (0.05 m) until `push_left` is used up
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

// Declared flags of a move (roadmap Phase 0). Data only for now: none of them is read by the resolver yet
// (homing = Phase 2 tracking, crushes = Phase 2 / 8, armor = Phase 8, Launches_On_CH = Phase 10 juggles). Declared so the
// table does not change shape later. `String_Link` IS read: a link row is a string follow-up, never started from a press.
Move_Flag :: enum u8 {
	Homing,
	High_Crush,
	Low_Crush,
	Armor,
	Launches_On_CH, // a counter-hit on this move will launch (Phase 10); today only `ch_hitstun` applies
	String_Link, // follow-up row of a string (`1,2`): reached only through the first move's `link_to`, never from a press
}

Move_Flags :: bit_set[Move_Flag;u8]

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

// Where a move's numbers come from (roadmap lock-in 5: Jin numbers are archetype defaults, retuned per fighter).
// Graybox = the pre-Phase-1 test rows. Jin_TK8 = startup and block / hit advantage adopted from assets/moves/reference/jin_tk8.json
// (active / recovery are ours, split so the advantage comes out exactly). Placeholder = our own number, no reference.
Move_Source :: enum u8 {
	Graybox,
	Jin_TK8,
	Placeholder,
}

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
	{id = 1, name = "1 Jab", button = .B1, level = .High, startup = 10, active = 2, recovery = 15, blockstun = 19, hitstun = 26, pushback = FIXED_ONE * 15 / 100, reach = FIXED_ONE * 95 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral, link_to = 16, cancel_from_frame = 12, cancel_until_frame = 20, source = .Jin_TK8},
	// 2 Right jab: i10, 0 block, +9 hit; string 2,1
	{id = 2, name = "2 Right jab", button = .B2, level = .High, startup = 10, active = 2, recovery = 17, blockstun = 20, hitstun = 29, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, link_to = 17, cancel_from_frame = 12, cancel_until_frame = 22, source = .Jin_TK8},
	{id = 3, name = "3 Low", button = .B3, level = .Low, startup = 18, active = 3, recovery = 20, blockstun = 12, hitstun = 26, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral},
	{id = 4, name = "4 Absolute", button = .B4, level = .Absolute, startup = 40, active = 4, recovery = 28, blockstun = 0, hitstun = 40, pushback = FIXED_ONE * 50 / 100, reach = FIXED_ONE * 110 / 100, radius = FIXED_ONE * 45 / 100, knockdown = true, orient = .FUFT, can_tech = true},
	{id = 5, name = "5 Wake low kick", level = .Low, startup = 14, active = 3, recovery = 22, blockstun = 12, hitstun = 24, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	{id = 6, name = "6 Wake mid kick", level = .Mid, startup = 16, active = 3, recovery = 22, blockstun = 14, hitstun = 24, pushback = FIXED_ONE * 30 / 100, reach = FIXED_ONE * 105 / 100, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	{id = 7, name = "7 Toe kick", level = .Low, startup = 10, active = 2, recovery = 16, blockstun = 10, hitstun = 22, pushback = FIXED_ONE * 10 / 100, reach = FIXED_ONE * 85 / 100, radius = FIXED_ONE * 35 / 100, orient = .Neutral},
	{id = 8, name = "8 Spring kick", level = .Mid, startup = 14, active = 3, recovery = 11, blockstun = 14, hitstun = 26, pushback = FIXED_ONE * 40 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral},
	// 9 d/f+1 mid left punch: i13, -3 / +4 / CH +6
	{id = 9, name = "9 d/f+1 Mid left punch", button = .B1, dir = .DF, level = .Mid, startup = 13, active = 2, recovery = 16, blockstun = 16, hitstun = 23, ch_hitstun = 25, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, source = .Jin_TK8},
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
	{id = 15, name = "15 d/b+2 Ducking mid punch", button = .B2, dir = .DB, level = .Mid, startup = 16, active = 2, recovery = 20, blockstun = 13, hitstun = 19, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, link_to = 18, cancel_from_frame = 18, cancel_until_frame = 28, source = .Jin_TK8},
	// ---- string links: startup counts from the link step; advantage is measured from the link (own active / recovery) ----
	// 16 1,2 (High, High): -3 / +6
	{id = 16, name = "16 1,2 Right (High)", button = .B2, level = .High, startup = 4, active = 2, recovery = 17, blockstun = 17, hitstun = 26, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 17 2,1 (High, Mid): -3 / +6
	{id = 17, name = "17 2,1 Left (Mid)", button = .B1, level = .Mid, startup = 5, active = 2, recovery = 18, blockstun = 18, hitstun = 27, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 18 d/b+2,2 (Mid, High): -12 / -7
	{id = 18, name = "18 d/b+2,2 Right (High)", button = .B2, level = .High, startup = 7, active = 2, recovery = 24, blockstun = 15, hitstun = 20, pushback = FIXED_ONE * 25 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 35 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
	// 19 b+2,1 (Mid, Mid): -9 / +2
	{id = 19, name = "19 b+2,1 Left (Mid)", button = .B1, level = .Mid, startup = 6, active = 2, recovery = 20, blockstun = 14, hitstun = 25, pushback = FIXED_ONE * 20 / 100, reach = FIXED_ONE, radius = FIXED_ONE * 40 / 100, orient = .Neutral, flags = {.String_Link}, source = .Jin_TK8},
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

// The command table lookup (roadmap input priority 5 over 6): the row of `button` whose `dir` is exactly `d`, else the
// neutral row of the button (id 1..4). String links and wake rows are never a command. Pure data scan.
move_for_command :: proc "contextless" (button: Button, d: Cmd_Dir) -> i32 {
	if d != .Neutral {
		rows := ATTACKS
		for r in rows {
			if r.button == button && r.dir == d && is_move_row(r.id) && .String_Link not_in r.flags {return r.id}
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

// Counter-hit (stored in Fighter.block_stance of a Hit_Stun, which Block_Stun alone uses otherwise).
STANCE_COUNTER_HIT :: 2

// Is this fighter in a counter-hit Hit_Stun?
is_counter_hit :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Hit_Stun && f.block_stance == STANCE_COUNTER_HIT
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
	return f.state == .Crouch || f.state == .Crouch_Block || f.state == .Crouch_Walk || f.state == .Crouch_Dash || f.state == .Bt_Crouch || f.state == .Wake_Crouch || (f.state == .Block_Stun && f.block_stance == 1)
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

@(private)
hit_connects :: proc "contextless" (a, d: ^Fighter) -> bool {
	c, hr, y0, y1, ok := attack_volume(a)
	if !ok || is_invulnerable(d) {return false}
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
			enter_stun(d, .Block_Stun, p.row.blockstun, p.guard == .Crouch ? 1 : 0, p.row.pushback)
		} else if is_lockout_state(d.state) {
			// lockout: Air_Hit / Kd_Bounce / grounded / Wake_Stand / Wake_Crouch take the hit as recorded only (no juggle, no re-knockdown);
			// rolls, Wake_Backdash and the wake attacks are NOT lockouts: a hit that reaches them interrupts like any state
		} else if p.row.knockdown { // ground or air: launched away from the attacker (ADR 0009)
			knock_down(d, s.fighters[i].pos, p.row.orient, GROUNDED_MAX_FRAMES, p.row.can_tech)
		} else if d.state != .Jump { // an air hit has no reaction: the jump arc continues (juggle is backlog)
			enter_stun(d, .Hit_Stun, hit_stun_length(p.row, p.ch), p.ch ? STANCE_COUNTER_HIT : 0, p.row.pushback)
		}
	}
}

// Pushback this step for fighter i (radial, away from the opponent). `dir` = unit P1 -> P2.
@(private)
pushback_step :: proc "contextless" (f: ^Fighter, i: int, dir: Vec2) -> Vec2 {
	if f.state != .Hit_Stun && f.state != .Block_Stun {
		f.push_left = 0
		return {}
	}
	if f.push_left <= 0 {return {}}
	amt := min(f.push_left, Fixed(PUSH_SPEED))
	f.push_left -= amt
	return vec2_scale(i == 0 ? vec2_neg(dir) : dir, amt)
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
	f.block_stance = clamp(f.block_stance, 0, f.state == .Hit_Stun ? STANCE_COUNTER_HIT : 1)
	if f.state != .Hit_Stun && f.state != .Block_Stun {
		f.stun_len = 0
		f.block_stance = 0
	}
	f.push_left = clamp(f.push_left, 0, FIXED_ONE)
	f.out_kind = clamp(f.out_kind, 0, i32(Hit_Kind.Whiff))
	f.out_level = clamp(f.out_level, 0, i32(Hit_Level.Absolute))
	f.out_frame = clamp(f.out_frame, 0, f.hist_n)
	sanitize_knockdown(f)
}
