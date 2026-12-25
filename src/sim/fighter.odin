package sim

// Fighter data: tuning constants, the state enum, Fighter and Game_State.
// Everything here is POD (4-byte fields, no pointers) so the whole Game_State can be copied for
// rollback and hashed byte-for-byte (ADR 0002 / 0005). Behaviour lives in states_*.odin, reached
// through STATE_TABLE (ADR 0007). See docs/systems/sim.md.

// ---- Movement tuning: placeholder constants. Units: world units (1.0 = 1 m) per frame. ----
WALK_F_SPEED :: FIXED_ONE * 45 / 1000 // 0.045
WALK_B_SPEED :: FIXED_ONE * 35 / 1000 // 0.035
SIDESTEP_FRAMES :: 18
SIDESTEP_DISTANCE :: FIXED_ONE // 1.0
SIDESTEP_SPEED :: SIDESTEP_DISTANCE / SIDESTEP_FRAMES
SIDEWALK_SPEED :: FIXED_ONE * 30 / 1000 // 0.030
DASH_FRAMES :: 14
DASH_SPEED :: FIXED_ONE * 108 / 1000 // 0.108 = 2.4x walk_f
BACKDASH_FRAMES :: 18
BACKDASH_SPEED :: FIXED_ONE * 91 / 1000 // 0.091 = 2.6x walk_b
RUN_SPEED :: FIXED_ONE * 126 / 1000 // 0.126 = 2.8x walk_f
DOUBLE_TAP_WINDOW :: 10 // frames between the two presses (inclusive) for f,f / b,b
DOUBLE_TAP_WINDOW_VERT :: 12 // d,d and crouch-release->d window (press-to-press)
UP_DOUBLETAP_WINDOW :: 12 // u,u window (press-to-press); independent of PREJUMP_FRAMES (late cancel snaps a hop back)
TAP_MAX_FRAMES :: 6 // 2nd press held <= 6 frames = tap, >= 7 = hold (sidestep vs sidewalk, dash vs run)
DASH_RUN_CHECK_FRAME :: 12 // dash frame where a held 2nd press is evaluated ONCE for Run
RUN_MIN_DIST :: FIXED_ONE * 5 / 2 // 2.5: Run only if farther than this at the check
RUN_STOP_DIST :: FIXED_ONE * 12 / 10 // 1.2: Run auto-exits at/below this
WR_GRACE_FRAMES :: 6 // counter set on Run auto-exit; decrements, no rule reads it yet (Phase 2)
RISING_FRAMES :: WS_WINDOW_FRAMES // release of a FULL crouch -> Rising (the WS window) -> Neutral
VERT_PENDING_DOWN :: 8 // first Down press from standing: crouch starts only after Down held this long
PUSHBOX_RADIUS :: FIXED_ONE * 45 / 100 // 0.45 (0.90 m apart)
PUSHBOX_MIN_DIST :: PUSHBOX_RADIUS * 2
WALL_TOL :: FIXED_ONE / 1024 // later wall passes stop once overlap <= this (documented tolerance is 1/256 m)
WALL_ITERS :: 6 // bounded clamp/separate passes after the pushbox step (wall overlap convergence)
PUSH_DEFENDER_PCT :: 85 // share of the overlap a Walk_F shove puts on the non-walking fighter (pusher gets the rest)
ARENA_RADIUS :: FIXED_ONE * 8 // 8.0
START_X :: FIXED_ONE * 2 // fighters start at x = -2 / +2
PREJUMP_FRAMES :: 8 // grounded frames before takeoff of a plain Up (tuning knob; not coupled to the u,u window)
SIDEWAYS_CHAIN_FRAMES :: 12 // after leaving Sidestep/Sidewalk, a plain Up/Down press this soon re-Sidesteps (no pending)
PREJUMP_DIAG_FRAMES :: 3 // pre-jump length when f/b is already held on the Up press frame (no sidestep cancel)
GRAVITY :: FIXED_ONE * 64 / 10000 // 0.00640 per frame^2
JUMP_VY :: GRAVITY * 25 / 2 // 12.5 * g -> 26 frames airtime, apex ~0.54 m
JUMP_F_SPEED :: WALK_F_SPEED // horizontal speed locked at takeoff (u/f)
JUMP_B_SPEED :: WALK_B_SPEED // (u/b)
STATE_FRAME_CAP :: 100000 // state_frame saturates here
RE_JUMP_FRAMES :: 3 // grounded Pre_Jump after landing while Up is still held (no pending, no sidestep cancel)
GUARD_FRAMES :: 8 // standing guard stance reached by a cancel; blocks High/Mid
CANCEL_BUFFER_FRAMES :: 6 // a cancel input pressed up to this many frames BEFORE it becomes eligible still fires
MOVE_BUFFER_FRAMES :: 8 // ADR 0031: a movement press (f,f b,b u,u d,d, a single u) made up to this many frames before a recovery ends fires on the step the fighter is free (attack buffer 4 and cancel buffer 6 stay locked; an attack press wins over it)
CROUCH_START_HURT_FRAMES :: 5 // ADR 0031: a move started from a held crouch keeps the crouch hurt cylinder for its first frames (state_frame 0 .. this-1), the ticks the pose needs to rise out of the squat
HIST_LEN :: 16 // input ring buffer depth (frames)
HIST48_LEN :: 48 // ADR 0034: the long direction history (crouch dash d hold, run tiers, just frames); fed from the same canonical pad as the 16 ring
JUMP_Y_CAP :: FIXED_ONE * 2 // sanitize bound for y in Jump (real apex ~0.54 m)
STATE_FRAME_FLOOR :: -64 // sanitize lower bound (tests inject slightly negative frames to land on a chosen frame)
HIST_N_CAP :: 0x3FFFFFFF // sanitize bound for hist_n (~207 days of frames)
RNG_DEFAULT_SEED :: 0x9E3779B9
// ---- Knockdown tuning (ADR 0009): placeholder numbers, all tunable. ----
AIR_HIT_VY :: GRAVITY * 11 // launch speed: apex ~0.39 m, ~23 frames in the air from the floor
AIR_HIT_KNOCK_SPEED :: FIXED_ONE * 28 / 1000 // 0.028 m/frame away from the attacker (~0.65 m over the arc)
KD_BOUNCE_FRAMES :: 7 // landing bounce (6-8); the tech-roll window of a later pass
GROUNDED_MAX_FRAMES :: 60 // stay-down limit (1 s), then auto-rise into Wake_Stand
KD_STAY_DEBUG_FRAMES :: 600 // stay-down cap of a force_knockdown (debug harness: 10 s to lie there and test wakeups)
WAKE_STAND_FRAMES :: 16 // rise (14-18), then Neutral
// ---- Wakeup movement, tech rolls, wake attacks (ADR 0010, docs/systems/grounded.md): placeholders, all tunable. ----
WAKE_CROUCH_FRAMES :: 16 // rise into a crouch (14-18)
ROLL_FRAMES :: 24 // Roll_F / Roll_B (22-26)
ROLL_DISTANCE :: FIXED_ONE * 11 / 10 // 1.1 m along the radial axis
ROLL_SPEED :: ROLL_DISTANCE / ROLL_FRAMES
ROLL_DIAG_SPEED :: ROLL_SPEED * 707 / 1000 // each axis of a diagonal roll (radial and lateral): total length = ROLL_SPEED
SIDE_ROLL_FRAMES :: 22 // Side_Roll_L / Side_Roll_R (20-24)
SIDE_ROLL_DISTANCE :: FIXED_ONE * 95 / 100 // 0.95 m lateral arc, orbit distance kept
SIDE_ROLL_SPEED :: SIDE_ROLL_DISTANCE / SIDE_ROLL_FRAMES
TECH_ROLL_FRAMES :: 17 // Tech_Roll_L / Tech_Roll_R (16-18)
TECH_ROLL_DISTANCE :: FIXED_ONE * 9 / 10 // lateral arc, orbit distance kept
TECH_ROLL_SPEED :: TECH_ROLL_DISTANCE / TECH_ROLL_FRAMES
TECH_INVULN_FRAMES :: 8 // every tech roll is invulnerable (all levels) for its first 8 frames
QUICK_BACK_ROLL_FRAMES :: 17
QUICK_BACK_ROLL_DISTANCE :: FIXED_ONE * 8 / 10 // compact backward roll
QUICK_BACK_ROLL_SPEED :: QUICK_BACK_ROLL_DISTANCE / QUICK_BACK_ROLL_FRAMES
WAKE_BACKDASH_FRAMES :: 26 // quick rise (no movement) then a short spacing backdash
WAKE_BACKDASH_RISE :: 10
WAKE_BACKDASH_DISTANCE :: FIXED_ONE // 1.0 m over the last 16 frames
WAKE_BACKDASH_SPEED :: WAKE_BACKDASH_DISTANCE / (WAKE_BACKDASH_FRAMES - WAKE_BACKDASH_RISE)
SPRING_KICK_RISE :: 8 // grounded hurt volume for this many frames, standing after
SPRING_KICK_MOVE_FRAMES :: 16 // the fighter springs forward during these frames
SPRING_KICK_DISTANCE :: FIXED_ONE // ~1 m
SPRING_KICK_SPEED :: SPRING_KICK_DISTANCE / SPRING_KICK_MOVE_FRAMES
WAKE_KICK_DELAY :: 1 // a wake kick press resolves this many frames late so 3+4 chords (Spring_Kick) can form
KD_NO_TECH :: 0x100 // flag bit in kd_orient (Air_Hit / Kd_Bounce only): this knockdown cannot be teched
// ---- Roll chaining and crouch movement (ADR 0012, docs/systems/grounded.md and movement.md): placeholders, all tunable. ----
ROLL_CHAIN_MAX :: 2 // most rolls from one double tap, the first included (kd_stay = the ordinal of the current roll, 1 .. MAX); holding a key never chains
ROLL_CHAIN_MIN_ROOM :: FIXED_ONE / 10 // a chain continues only if the next roll can travel at least this far (pushbox / arena)
CROUCH_WALK_SPEED :: FIXED_ONE * 30 / 1000 // 0.030 m/frame, d/f held (walk_f is 0.045)
CROUCH_DASH_FRAMES :: 14
CROUCH_DASH_SPEED :: FIXED_ONE * 90 / 1000 // 0.090 m/frame, a low forward slide (dash_f is 0.108)
CROUCH_DASH_WINDOW :: 12 // f, n, d, d/f: from the f press to the d/f frame, at most this many frames
QUICK_STAND_FRAMES :: 12 // Quick_Stand (u in the tech window): shorter than WAKE_STAND_FRAMES (16)
// ---- Back-turned stance, landing, crouch-rise window, crouch-dash chain (ADR 0014): placeholders, all tunable. ----
BT_ENTER_DOT :: Fixed(-34728) // cos 122 deg (16.16): an idle fighter turns back-turned when dot(face, toward opponent) is strictly below this
BT_EXIT_DOT :: Fixed(-30767) // cos 118 deg: a back-turned fighter leaves the stance when the dot is strictly above this (the 4 deg band is the hysteresis around the 120 deg rule)
BT_WALK_SPEED :: FIXED_ONE * 30 / 1000 // 0.030 m/frame, Bt_Walk_Away along the facing (walk_b is 0.035)
BT_TURN_FRAMES :: 11 // Bt_Turn length (10-12); the face rotates BT_TURN_STEP per frame and is exact on the last one
BT_TURN_COS :: 62328 // cos 18 deg (16.16): the face turns 18 deg per frame (10 frames cover 180 deg)
BT_TURN_SIN :: 20252 // sin 18 deg
LANDING_FRAMES :: 4 // Landing after every jump (3-5), then recover_free
FULL_CROUCH_FRAMES :: 11 // posture time of a FULL crouch (Tekken 8 sources say 11 f, unverified); counted in Fighter.hold_age
WS_WINDOW_FRAMES :: 7 // the rise window after releasing a full crouch (Rising)
SIDEWALK_EASE_FRAMES :: 6 // releasing a held Sidewalk ramps the orbit speed linearly to zero over this many frames (never a lockout)
CROUCH_DASH_CHAIN_FRAME :: 6 // a Crouch_Dash can be cancelled (chain / dash / sidestep / guard) from this frame
// ---- Smooth transitions (ADR 0015): placeholders, all tunable. ----
GUARD_CANCEL_FRAME :: 4 // Guard (GUARD_FRAMES 8) is cancellable from this frame by the buffered movement rows (taps, crouch dash, jump)
LANDING_REJUMP_FROM :: 1 // a held Up cancels Landing into the next Pre_Jump from this frame (hop spam keeps its pace)
// Ablation switches for the differential proofs (ADR 0015): `-define:SMOOTH_X=false` restores the pre-ADR-0015 behaviour of that change.
SMOOTH_ROWS :: #config(SMOOTH_ROWS, true) // the buffered recovery rows at the end of CANCEL_TABLE
SMOOTH_REJUMP :: #config(SMOOTH_REJUMP, true) // held Up cancels Landing from LANDING_REJUMP_FROM
SMOOTH_RUN :: #config(SMOOTH_RUN, true) // a Run that ends on a released key runs the Neutral ground rules the same step
SMOOTH_RECOVER :: #config(SMOOTH_RECOVER, true) // one end-of-recovery helper for every timed state (no f shortcut, d = Crouch everywhere)
// Ablation switches of ADR 0031 (differential proofs): `-define:CTRL_X=false` restores the pre-ADR-0031 behaviour of that change.
CTRL_BUFFER :: #config(CTRL_BUFFER, true) // buffered movement out of attack / stun / wake recoveries (move_buffer.odin)
CTRL_CROUCH_START :: #config(CTRL_CROUCH_START, true) // crouch hurt cylinder for the first frames of a move started from a held crouch
CTRL_CLEAN_CANCEL :: #config(CTRL_CLEAN_CANCEL, true) // a reserved partner takes the started single back without a trace
// Ablation switch of ADR 0034 (differential proof): `-define:RISING_ATTACK=false` restores the pre-ADR-0034 Rising (a press in the rise window starts nothing until it ends).
RISING_ATTACK :: #config(RISING_ATTACK, true) // a button pressed in the Rising window (or with the release of a full crouch) starts its WS / plain move at once
KD_STAY_AFTER_ROLL :: 1 // kd_stay value of a Wake_Stand that follows a roll (the rig rises from a crouch, not from lying)

#assert(PREJUMP_FRAMES > 0)

Fighter_State :: enum i32 {
	Neutral,
	Walk_F,
	Walk_B,
	Sidestep,
	Sidewalk,
	Dash_F,
	Run,
	Backdash,
	Crouch,
	Pre_Jump,
	Jump,
	Crouch_Block, // Down + Back held
	Rising, // RISING_FRAMES after releasing Down from a crouch
	Guard, // standing guard stance (cancel target); GUARD_FRAMES lockout; blocks High/Mid like Walk_B
	// ---- combat (combat.odin, ADR 0006). Appended so older state numbers do not move. ----
	Attack, // running an attack row (`atk` = 1..4); locked until its total length is over
	Hit_Stun, // got hit: lockout of `stun_len` frames
	Block_Stun, // blocked a hit: lockout of `stun_len` frames
	// ---- knockdown (states_knockdown.odin, ADR 0009). Appended: older state numbers do not move. ----
	Air_Hit, // launched by a knockdown hit: small knockback + up/down arc until y == 0 (lockout, no juggle)
	Kd_Bounce, // KD_BOUNCE_FRAMES on the floor after landing (the future tech-roll window)
	FUFA, // grounded: Face Up, Feet Away from the attacker (head toward the opponent)
	FDFT, // grounded: Face Down, Feet Toward the attacker (head away)
	FUFT, // grounded: Face Up, Feet Toward the attacker (back flop; head away)
	FDFA, // grounded: Face Down, Feet Away from the attacker (front flop; head toward the opponent)
	Wake_Stand, // rising from any grounded state, WAKE_STAND_FRAMES, then Neutral (lockout)
	// ---- wakeup (states_wake.odin, ADR 0010). Appended: older state numbers do not move. ----
	Wake_Crouch, // rise into a crouch, WAKE_CROUCH_FRAMES (lockout)
	Roll_F, // roll toward the opponent along the radial axis, then Wake_Stand
	Roll_B, // roll away from the opponent, then Wake_Stand
	Side_Roll_L, // background (+z) side roll around the opponent, then Wake_Stand
	Side_Roll_R, // foreground (-z) side roll around the opponent, then Wake_Stand
	Wake_Backdash, // quick rise into a short backdash
	Tech_Roll_L, // landing tech roll to the background (+z), then Neutral; invulnerable for TECH_INVULN_FRAMES
	Tech_Roll_R, // landing tech roll to the foreground (-z)
	Quick_Back_Roll, // landing tech roll backward, then Guard
	Wake_Low_Kick, // wake attack (atk 5): sweeping Low
	Wake_Mid_Kick, // wake attack (atk 6): Mid
	Toe_Kick, // wake attack (atk 7): fast Low ankle tap (FUFA / FUFT only)
	Spring_Kick, // wake attack (atk 8): leaping Mid recovery kick (FUFA / FDFT only)
	// ---- crouch movement (states_ground.odin / states_dash.odin, ADR 0012). Appended: older state numbers do not move. ----
	Crouch_Walk, // d/f held: slow forward shuffle, crouch hurt volume, blocks nothing (plain Crouch for blocking)
	Crouch_Dash, // f, n, d, d/f: CROUCH_DASH_FRAMES low forward slide, crouch hurt volume
	Quick_Stand, // u in the Kd_Bounce tech window (can_tech): QUICK_STAND_FRAMES rise with no roll, lockout, then recover_free
	Roll_FL, // diagonal roll forward + background (u/f while lying): ROLL_FRAMES, then Wake_Stand
	Roll_FR, // diagonal roll forward + foreground (d/f while lying)
	// ---- back-turned stance and landing (ADR 0014). Appended: older state numbers do not move. ----
	Bt_Neutral, // opponent more than ~120 deg from the facing: idle with the back turned, cannot guard
	Bt_Walk_Away, // f while back-turned: slow walk along the facing, stays back-turned
	Bt_Turn, // b while back-turned: BT_TURN_FRAMES rotating the face to the opponent, then recover_free
	Bt_Crouch, // d while back-turned: crouch facing away, cannot crouch-block
	Landing, // LANDING_FRAMES after a jump touches down, then recover_free
}

// Last tap direction for double-tap detection (Fighter.tap_dir).
TAP_NONE :: 0
TAP_FWD :: 1
TAP_BACK :: 2
TAP_UP :: 3
TAP_DOWN :: 4

Fighter :: struct {
	pos:         Vec2, // ground plane
	y:           Fixed, // height above ground; 0 = grounded
	face:        Vec2, // unit vector toward opponent
	state:       Fighter_State, // change ONLY through enter_state (state.odin)
	state_frame: i32, // frames since entering state; entry frame reads 0
	tap_dir:     i32,
	tap_timer:   i32,
	prev_input:  u32, // last frame's raw Input bits
	side_dir:    i32, // +1 = into screen (Up), -1 = toward camera (Down)
	vy:          Fixed, // vertical speed per frame (Jump only)
	jump_d:      Vec2, // horizontal velocity locked at takeoff (Jump only)
	wr_grace_frames: i32, // set on Run auto-exit; decrements; Phase 2 while-running window
	hold_age:    i32, // frames the 2nd press of a double-tap has been held (0 = not tracking); in the crouch posture states = frames in the posture (full crouch); in Sidewalk 0 = held, > 0 = frames since release (ease-out); on Roll_F / Roll_B: > 0 = a 2nd tap queued one more roll
	prejump_len: i32, // takeoff delay chosen at the Up press (PREJUMP_FRAMES or PREJUMP_DIAG_FRAMES)
	side_chain:  i32, // grace counter armed on leaving Sidestep/Sidewalk; >0 = chain active
	down_held:   i32, // consecutive frames Down held, capped at VERT_PENDING_DOWN
	input_hist:  [HIST_LEN]u16, // masked raw Input bits of the last 16 frames (ring); slot hist_n & 15 = this frame
	hist_n:      i32, // total frames pushed (ring head = hist_n & 15)
	cancel_mark: i32, // hist_n value when a cancel/dash/sidestep last consumed buffered inputs
	last_cancel: i32, // 1 + CANCEL_TABLE index of the last cancel taken (0 = none); debug/tests
	cancel_n:    i32, // hist_n of the step that cancel happened on (debug overlay marks it)
	// ---- combat (combat.odin) ----
	atk:         i32, // attack row in progress (a move row 1..4 or 9..ATTACK_ROWS), 0 = none; only non-zero in Attack
	has_hit:     i32, // 1 once this attack connected (hit or blocked): one hit per move
	stun_len:    i32, // length of the current Hit_Stun / Block_Stun (frames, entry step included)
	block_stance: i32, // Block_Stun only: 0 = standing block, 1 = crouch block (kept for the whole blockstun); Hit_Stun: bit 1 = forced crouch (STANCE_FORCED_CROUCH, ADR 0023), bit 2 = counter-hit (STANCE_COUNTER_HIT, ADR 0017)
	push_left:   Fixed, // pushback distance still to apply along the radial axis (away from the opponent)
	out_kind:    i32, // result of this fighter's LAST attack (Hit_Kind): 1 hit, 2 blocked, 3 whiff
	out_level:   i32, // Hit_Level of that attack
	out_frame:   i32, // hist_n when that result was recorded (HUD flash age)
	// ---- knockdown (states_knockdown.odin) ----
	kd_orient:   i32, // inside the knockdown / wakeup chain: the grounded Fighter_State it started from (0 elsewhere); Air_Hit / Kd_Bounce may carry KD_NO_TECH
	kd_stay:     i32, // inside the chain: (Roll_* / Side_Roll_*: which roll of a double tap this is, 1 .. ROLL_CHAIN_MAX); frames the grounded state lasts (GROUNDED_MAX_FRAMES, or KD_STAY_DEBUG_FRAMES from force_knockdown); KD_STAY_AFTER_ROLL on a post-roll Wake_Stand; 0 elsewhere
	btn_mark:    i32, // ADR 0031: hist_n when a cancelled single (reserved chord) spent the attack-button presses; direction presses are not affected (cancel_mark)
	resume:      Resume, // Attack only (ADR 0031): the free state the move was started from (clean cancel of a reserved chord, held-crouch hurt cylinder); zero outside Attack
	// ---- ADR 0034 (Phase 6a): appended LAST so the first 192 bytes keep the pre-0034 layout (the legacy-hash proof of the golden tests) ----
	input_hist48: [HIST48_LEN]u16, // the same canonical pad as input_hist, 48 ticks deep; slot hist_n % 48 = this frame (queries: hist48_input, dir_hold_ticks, press_ago48)
	free_mark:   i32, // hist_n of the step the fighter last turned actionable (left a lockout for a free state); an Unbufferable move needs a press edge at or after it
}

// What a just-started single attack needs to be taken back without a trace (ADR 0031): the free state the fighter was in when the press
// started the move, how long it had been there, the crouch-posture counter, the cancel watermark (so the buffered inputs the press spent
// are live again) and the facing the attack start snapped. Meaningful only in Attack (zero elsewhere, cleared by the Attack exit hook);
// a string link or a chord does not carry it (they are never cancelled). `state` also answers "was this move started from a held crouch".
Resume :: struct {
	from:     Fighter_State,
	frame:    i32,
	hold_age: i32,
	mark:     i32,
	face:     Vec2,
}

Game_State :: struct {
	frame:    u32,
	rng:      u32,
	fighters: [2]Fighter,
}

#assert(size_of(Fighter) == 292) // 192 + 96 (input_hist48) + 4 (free_mark); ADR 0034
#assert(size_of(Game_State) == 592)
#assert(HIST48_LEN > HIST_LEN)
