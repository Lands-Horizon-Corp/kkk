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
RISING_FRAMES :: 8 // Crouch/Crouch_Block release -> Rising -> Neutral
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
HIST_LEN :: 16 // input ring buffer depth (frames)
JUMP_Y_CAP :: FIXED_ONE * 2 // sanitize bound for y in Jump (real apex ~0.54 m)
STATE_FRAME_FLOOR :: -64 // sanitize lower bound (tests inject slightly negative frames to land on a chosen frame)
HIST_N_CAP :: 0x3FFFFFFF // sanitize bound for hist_n (~207 days of frames)
RNG_DEFAULT_SEED :: 0x9E3779B9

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
	hold_age:    i32, // frames the 2nd press of a double-tap has been held continuously (0 = not tracking)
	prejump_len: i32, // takeoff delay chosen at the Up press (PREJUMP_FRAMES or PREJUMP_DIAG_FRAMES)
	side_chain:  i32, // grace counter armed on leaving Sidestep/Sidewalk; >0 = chain active
	down_held:   i32, // consecutive frames Down held, capped at VERT_PENDING_DOWN
	input_hist:  [HIST_LEN]u16, // masked raw Input bits of the last 16 frames (ring); slot hist_n & 15 = this frame
	hist_n:      i32, // total frames pushed (ring head = hist_n & 15)
	cancel_mark: i32, // hist_n value when a cancel/dash/sidestep last consumed buffered inputs
	last_cancel: i32, // 1 + CANCEL_TABLE index of the last cancel taken (0 = none); debug/tests
	cancel_n:    i32, // hist_n of the step that cancel happened on (debug overlay marks it)
	// ---- combat (combat.odin) ----
	atk:         i32, // attack row in progress (1..4 = B1..B4), 0 = none; only non-zero in Attack
	has_hit:     i32, // 1 once this attack connected (hit or blocked): one hit per move
	stun_len:    i32, // length of the current Hit_Stun / Block_Stun (frames, entry step included)
	block_stance: i32, // Block_Stun only: 0 = standing block, 1 = crouch block (kept for the whole blockstun)
	push_left:   Fixed, // pushback distance still to apply along the radial axis (away from the opponent)
	out_kind:    i32, // result of this fighter's LAST attack (Hit_Kind): 1 hit, 2 blocked, 3 whiff
	out_level:   i32, // Hit_Level of that attack
	out_frame:   i32, // hist_n when that result was recorded (HUD flash age)
}

Game_State :: struct {
	frame:    u32,
	rng:      u32,
	fighters: [2]Fighter,
}

#assert(size_of(Fighter) == 156)
#assert(size_of(Game_State) == 320)
