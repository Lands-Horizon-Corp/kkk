package sim

// Hit / hurt volumes, blocking by hit level, stun, pushback. See docs/systems/combat.md and
// ADR 0006. Pure fixed-point, contextless, no state of its own (everything lives in Fighter).

// ---- Combat_Tuning: placeholder numbers, all tunable. Distances in metres (16.16), times in frames. ----
ATTACK_BUFFER_FRAMES :: 4 // an attack press up to this many frames before the fighter is free still starts the move
PUSH_SPEED :: FIXED_ONE * 5 / 100 // pushback applied per frame (0.05 m) until `push_left` is used up
STUN_CAP :: 120 // sanitize bound for stun_len
HURT_STAND_H :: FIXED_ONE * 180 / 100 // hurt cylinder height, standing / airborne (measured from y)
HURT_CROUCH_H :: FIXED_ONE // hurt cylinder height, Crouch / Crouch_Block / crouch Block_Stun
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

Attack_Row :: struct {
	name:      string,
	level:     Hit_Level,
	startup:   i32, // first active frame, Tekken numbering (entry step = frame 1)
	active:    i32, // frames the hit volume is live
	recovery:  i32,
	blockstun: i32, // frames the blocker is locked (entry step included)
	hitstun:   i32, // frames the victim is locked
	pushback:  Fixed, // radial pushback given to the defender
	reach:     Fixed, // hit-volume centre, from the attacker along its (locked) facing
	radius:    Fixed, // hit-volume radius (sphere on the ground plane; vertical band by level)
}

// Row i is button B(i+1). Total lockout = startup + active + recovery.
ATTACKS :: [?]Attack_Row {
	{"1 High jab", .High, 10, 3, 12, 17, 24, FIXED_ONE * 15 / 100, FIXED_ONE * 95 / 100, FIXED_ONE * 35 / 100},
	{"2 Mid", .Mid, 14, 3, 16, 14, 24, FIXED_ONE * 30 / 100, FIXED_ONE, FIXED_ONE * 40 / 100},
	{"3 Low", .Low, 18, 3, 20, 12, 26, FIXED_ONE * 20 / 100, FIXED_ONE, FIXED_ONE * 35 / 100},
	{"4 Absolute", .Absolute, 40, 4, 28, 0, 40, FIXED_ONE * 50 / 100, FIXED_ONE * 110 / 100, FIXED_ONE * 45 / 100},
}

ATTACK_BUTTONS :: [4]Button{.B1, .B2, .B3, .B4}

attack_button :: proc "contextless" (id: i32) -> Button {
	b := ATTACK_BUTTONS
	return b[clamp(int(id) - 1, 0, len(b) - 1)]
}

attack_row :: proc "contextless" (id: i32) -> Attack_Row {
	rows := ATTACKS
	return rows[clamp(int(id) - 1, 0, len(rows) - 1)]
}

attack_total :: proc "contextless" (r: Attack_Row) -> i32 {
	return r.startup + r.active + r.recovery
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
	if f.state != .Attack || f.atk < 1 || f.atk > 4 {return false}
	r := attack_row(f.atk)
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
	row := attack_row(f.atk)
	y0, y1 = level_band(row.level)
	return vec2_add(f.pos, vec2_scale(f.face, row.reach)), row.radius, y0, y1, true
}

@(private)
is_crouched :: proc "contextless" (f: ^Fighter) -> bool {
	return f.state == .Crouch || f.state == .Crouch_Block || (f.state == .Block_Stun && f.block_stance == 1)
}

// Hurt cylinder: radius = pushbox radius, height by stance, floor = the fighter's y (airborne lifts it).
hurt_volume :: proc "contextless" (f: ^Fighter) -> (c: Vec2, r, y0, y1: Fixed) {
	h := Fixed(is_crouched(f) ? HURT_CROUCH_H : HURT_STAND_H)
	return f.pos, PUSHBOX_RADIUS, f.y, f.y + h
}

@(private)
hit_connects :: proc "contextless" (a, d: ^Fighter) -> bool {
	c, hr, y0, y1, ok := attack_volume(a)
	if !ok {return false}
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
	row:   Attack_Row,
	guard: Guard_Kind,
}

@(private)
resolve_combat :: proc "contextless" (s: ^Game_State) {
	pend: [2]Pending_Hit
	for i in 0 ..< 2 {
		a, d := &s.fighters[i], &s.fighters[1 - i]
		if a.has_hit != 0 || !hit_connects(a, d) {continue}
		row := attack_row(a.atk)
		g := guard_kind(d)
		pend[i] = {guard_blocks(g, row.level) ? .Blocked : .Hit, row, g}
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
		} else if d.state != .Jump { // an air hit has no reaction: the jump arc continues (juggle is backlog)
			enter_stun(d, .Hit_Stun, p.row.hitstun, 0, p.row.pushback)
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
	f.atk = clamp(f.atk, 0, len(ATTACK_BUTTONS))
	if f.state == .Attack && f.atk == 0 {
		enter_state(f, .Neutral)
	}
	if f.state != .Attack {
		f.atk = 0
		f.has_hit = 0
	}
	f.has_hit = clamp(f.has_hit, 0, 1)
	f.stun_len = clamp(f.stun_len, 0, STUN_CAP)
	if (f.state == .Hit_Stun || f.state == .Block_Stun) && f.stun_len == 0 {
		enter_state(f, .Neutral) // a stun without a length is meaningless
	}
	f.block_stance = clamp(f.block_stance, 0, 1)
	if f.state != .Hit_Stun && f.state != .Block_Stun {
		f.stun_len = 0
		f.block_stance = 0
	}
	f.push_left = clamp(f.push_left, 0, FIXED_ONE)
	f.out_kind = clamp(f.out_kind, 0, i32(Hit_Kind.Whiff))
	f.out_level = clamp(f.out_level, 0, i32(Hit_Level.Absolute))
	f.out_frame = clamp(f.out_frame, 0, f.hist_n)
}
