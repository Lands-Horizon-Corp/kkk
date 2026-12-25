package sim

// Attack, Hit_Stun, Block_Stun: the states that lock a fighter for a number of frames.
// Tables and hit resolution live in combat.odin.

// Command direction on one frame's pad, relative to the fighter (idx maps P1 / P2). Up counts as neutral (no hand move
// uses it); down + fwd / back are the diagonals, down alone is `d`.
@(private)
cmd_dir_of :: proc "contextless" (idx: int, inp: Input) -> Cmd_Dir {
	d := read_dirs(idx, inp)
	switch {
	case d.up:
		return .Neutral
	case d.down && d.fwd:
		return .DF
	case d.down && d.back:
		return .DB
	case d.down:
		return .D
	case d.fwd:
		return .F
	case d.back:
		return .B
	}
	return .Neutral
}

// ---- Press resolution (Phase 4, ADR 0028) ----
// One scan of the unconsumed attack-button press edges decides what the player meant: a CHORD (1+2 / 3+4: the two edges at most
// CHORD_WINDOW_FRAMES apart, either order, one frame or the same frame), a reserved pair (1+3 / 2+4 / 1+4 / 2+3: INERT, no single
// fires, they are throws and Heat Burst later), or the plain single presses. The partner of an edge may be up to CHORD_WINDOW_FRAMES
// older than the attack buffer, so a pair never falls apart into a lone press as it ages out.
PRESS_SCAN_FRAMES :: ATTACK_BUFFER_FRAMES + CHORD_WINDOW_FRAMES

Press_Kind :: enum u8 {
	None,
	Single, // `id` = the single's row (newest edge, ties: lowest button)
	Chord, // `id` = the chord row; 0 = a chord with no move yet (d/b+1+2, b+3+4, f+3+4: Phase 7), spent without a move
	Inert, // only reserved pairs are down: nothing starts
}

Press :: struct {
	kind:    Press_Kind,
	id:      i32,
	singles: Input, // the buttons that are still plain single presses (empty for a Chord or Inert result)
	pad:     [Button]Cmd_Dir, // the direction held on the newest edge of each button
}

@(private)
edge_at :: proc "contextless" (f: ^Fighter, b: Button, k: int) -> bool {
	return b in hist_input(f, k) && b not_in hist_input(f, k + 1)
}

// The chord a pair of attack buttons makes (None = a reserved pair, or the same button).
@(private)
chord_of :: proc "contextless" (a, b: Button) -> Chord {
	if (a == .B1 && b == .B2) || (a == .B2 && b == .B1) {return .Hands}
	if (a == .B3 && b == .B4) || (a == .B4 && b == .B3) {return .Legs}
	return .None
}

// The stance a press is judged in (ADR 0034): Rising = WS, a full crouch = FC, else Any. A move in progress (Attack) has none.
@(private)
press_stance :: proc "contextless" (f: ^Fighter) -> Move_Stance {
	switch {
	case f.state == .Rising:
		return .Rising
	case is_crouch_posture(f.state) && f.hold_age - 1 >= FULL_CROUCH_FRAMES: // the posture frames BEHIND this step, the rule that releases a full crouch into Rising
		return .Full_Crouch
	}
	return .Any
}

@(private)
scan_press :: proc "contextless" (f: ^Fighter, idx: int) -> (p: Press) {
	stance := press_stance(f)
	ago: [Button]int
	for &a in ago {
		a = -1
	}
	for b in ATTACK_BUTTONS {
		for k in 0 ..= PRESS_SCAN_FRAMES {
			if live_btn(f, k) && edge_at(f, b, k) {
				ago[b] = k
				p.pad[b] = cmd_dir_of(idx, hist_input(f, k))
				break
			}
		}
	}
	near :: proc "contextless" (ago: [Button]int, x, y: Button) -> bool {
		return ago[x] >= 0 && ago[y] >= 0 && abs(ago[x] - ago[y]) <= CHORD_WINDOW_FRAMES && min(ago[x], ago[y]) <= ATTACK_BUFFER_FRAMES
	}
	reserved: Input
	best_chord := PRESS_SCAN_FRAMES + 1 // the newest valid chord wins (a stale chord must not mask a newer one)
	for pair in ([2][2]Button{{.B1, .B2}, {.B3, .B4}}) {
		if !near(ago, pair[0], pair[1]) {continue}
		newest := ago[pair[0]] <= ago[pair[1]] ? pair[0] : pair[1]
		id := chord_for_command(chord_of(pair[0], pair[1]), p.pad[newest])
		if id == 0 {
			reserved += {pair[0], pair[1]} // a chord with no move yet (Phase 7 stances): spent, the other buttons still count
		} else if ago[newest] < best_chord {
			best_chord = ago[newest]
			p.kind, p.id = .Chord, id
		}
	}
	if p.kind == .Chord {return}
	for pair in ([4][2]Button{{.B1, .B3}, {.B2, .B4}, {.B1, .B4}, {.B2, .B3}}) {
		if near(ago, pair[0], pair[1]) {
			reserved += {pair[0], pair[1]}
		}
	}
	best: Button
	found := false
	for b in ATTACK_BUTTONS {
		if ago[b] < 0 || ago[b] > ATTACK_BUFFER_FRAMES || b in reserved {continue}
		p.singles += {b}
		if !found || ago[b] < ago[best] {
			best, found = b, true
		}
	}
	switch {
	case found:
		p.kind = .Single
		// ADR 0034: a press made before the fighter turned actionable (recovery, stun) never starts an Unbufferable move
		buffered := int(f.hist_n) - ago[best] < int(f.free_mark)
		p.id = move_for_command(best, p.pad[best], stance, buffered)
	case reserved != {}:
		p.kind = .Inert
	}
	return
}

// The move row picked by the unconsumed attack presses within ATTACK_BUFFER_FRAMES (0 = nothing to start): a chord row for a
// chord, else the single of the newest edge (ties: lowest button) through the command table, with the direction held on that edge.
@(private)
attack_buffered :: proc "contextless" (f: ^Fighter, idx: int) -> i32 {
	return scan_press(f, idx).id
}

// The unconsumed SINGLE attack-button press edges inside ATTACK_BUFFER_FRAMES: which buttons, and the direction held on the newest edge of each
// (the string follow-up press, ADR 0024). A press spent by consume_inputs never appears again, so a follow-up fires once. A chord or a
// reserved pair is not a single press: its buttons never link (the chord decides, ADR 0028).
@(private)
buffered_presses :: proc "contextless" (f: ^Fighter, idx: int) -> (pressed: Input, pad: [Button]Cmd_Dir) {
	p := scan_press(f, idx)
	return p.singles, p.pad
}

// Starts attack row `id` (a move row). The press, and any older buffered input, is spent. The row is written AFTER the
// transition: re-entering Attack from a string link runs attack_exit, which clears atk / has_hit of the old move.
@(private)
start_attack :: proc "contextless" (f: ^Fighter, id: i32) {
	// What this move was started from (ADR 0031). A string link is never cancelled and starts from no stance: nothing carried. A chord that
	// replaces a single inherits the single's start (the held-crouch hurt cylinder), it is never cancelled either.
	r: Resume
	switch {
	case f.state != .Attack:
		r = {from = f.state, frame = f.state_frame, hold_age = f.hold_age, mark = f.cancel_mark, face = f.face}
	case attack_row(id).chord != .None:
		r = f.resume
	}
	f.hold_age = 0
	f.prejump_len = 0
	consume_inputs(f)
	enter_state(f, .Attack)
	f.atk = id
	f.has_hit = 0
	f.resume = r
}

// Attack: locked for startup + active + recovery; a move that never connected is recorded as a whiff.
@(private)
attack_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	row := attack_row(f.atk)
	if chord_replace(f, c) {return}
	// String branches (ADR 0019, 0024): inside a branch's window, a buffered press of its button (and direction, when the branch
	// has one) starts the follow-up row at once (its own startup, hit level and advantage). Taken whether the first hit landed,
	// was blocked or whiffed; a window never opens before the parent's active frames are over, and the press is consumed so it
	// fires once. Several branches: the more specific one wins, then the lower priority (pick_branch). A chord pressed inside an open
	// link window takes the link's place (ADR 0028): the chord row starts, the single link never fires; a reserved pair fires neither.
	if row.link_to != 0 {
		p := scan_press(f, c.idx)
		if p.kind == .Chord && p.id != 0 && branch_window_open(row, f.state_frame + 1) {
			start_attack(f, p.id)
			return
		}
		if b := pick_branch(row, f.state_frame + 1, p.pad, p.singles); b.to != 0 {
			start_attack(f, b.to)
			return
		}
	}
	if f.state_frame < attack_total(row) {return}
	if f.has_hit == 0 {
		record_out(f, .Whiff, row.level)
	}
	if buffered_move_start(f, c, false) {return} // ADR 0031: a dash / sidestep / jump pressed in the recovery fires on the step the move ends
	enter_state(f, .Neutral)
}

// Is any follow-up window of `row` open at its frame `n`?
@(private)
branch_window_open :: proc "contextless" (row: Move_Def, n: i32) -> bool {
	for k in 0 ..< MAX_BRANCHES {
		b := row_branch(row, k)
		if b.to != 0 && n >= b.from && n <= b.until {return true}
	}
	return false
}

// Chord forgiveness (ADR 0028): a single that was started by a press and is still in its startup is REPLACED when a second button of
// a chord pair is pressed within CHORD_WINDOW_FRAMES of that press: `1` on N and `2` on N+1 is `1+2` with its startup counted from the
// chord frame, no dead frame (the jab never reaches an active frame, so it has no whiff / hit to record). A reserved pair (1+3, 2+4,
// 1+4, 2+3) cancels the started single instead and starts nothing. The single's own press was consumed when it started, so the
// partner is the only live edge. Returns true when it took the step.
@(private)
chord_replace :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) -> bool {
	row := attack_row(f.atk)
	n := f.state_frame + 1
	if row.chord != .None || .String_Link in row.flags || n >= row.startup {return false}
	b := row.button
	own := -1 // the frames-ago of the press that started this single (at or before the start step)
	for k in int(f.state_frame) ..= int(f.state_frame) + ATTACK_BUFFER_FRAMES {
		if k >= HIST_LEN - 1 {break}
		if edge_at(f, b, k) {
			own = k
			break
		}
	}
	if own < 0 {return false}
	partner :: proc "contextless" (f: ^Fighter, b, o: Button, own: int) -> int {
		for j in 0 ..= PRESS_SCAN_FRAMES {
			if live_btn(f, j) && edge_at(f, o, j) && abs(j - own) <= CHORD_WINDOW_FRAMES {return j}
		}
		return -1
	}
	for o in ATTACK_BUTTONS {
		if o == b || chord_of(b, o) == .None {continue}
		if j := partner(f, b, o, own); j >= 0 {
			id := chord_for_command(chord_of(b, o), cmd_dir_of(c.idx, hist_input(f, min(j, own))))
			if id != 0 {
				start_attack(f, id)
				return true
			}
			cancel_single(f, c)
			return true
		}
	}
	for o in ATTACK_BUTTONS {
		if o == b || chord_of(b, o) != .None {continue}
		if partner(f, b, o, own) >= 0 {
			cancel_single(f, c)
			return true
		}
	}
	return false
}

// Takes a started single back without a trace (reserved pair or a chord with no move), ADR 0031: the fighter returns to the state it was
// in when the press started the move, as if the press never happened. Same state, `state_frame` and crouch-posture counter advanced by
// the ticks the move ran (no restart of a Guard lockout, no lost crouch / Run), the facing before the attack snap, the cancel watermark
// before the press (the inputs the press spent are live again, so the buffered movement survives and the reserved pair still reads as
// the inert pair it is), no whiff recorded (the move never reached an active frame), and `owed` ticks of the state's motion are paid back
// in this step (the move stood still for them). The control pass of the restored state then runs this same step: no dead frame.
@(private)
cancel_single :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if !CTRL_CLEAN_CANCEL { // pre-ADR-0031: the presses are spent and the held keys pick the next state (ablation only)
		consume_inputs(f)
		recover_free(f, c, false)
		return
	}
	r := f.resume
	ran := f.state_frame
	enter_state(f, valid_state(r.from) && r.from != .Attack ? r.from : .Neutral)
	f.state_frame = min(max(r.frame, 0) + ran, STATE_FRAME_CAP)
	f.hold_age = is_crouch_posture(f.state) ? min(r.hold_age + ran, 32) : r.hold_age
	f.face = r.face
	f.cancel_mark = clamp(r.mark, 0, f.hist_n)
	f.btn_mark = f.hist_n // every attack press so far is spent: the reserved pair cannot start anything, not even its older button
	c.owed = ran
	if f.state == .Guard {
		expire_to_neutral(f, GUARD_FRAMES)
	}
	if f.state == .Rising { // ADR 0034: a WS press can start from Rising, so the restored window may have run out meanwhile
		expire_to_neutral(f, RISING_FRAMES)
	}
}

// Is the move a single that a reserved partner press can still take back (the ticks right after its press, before any active frame)?
// The render keeps the previous pose for these ticks (ADR 0031); the sim already counts them as the move's startup.
attack_provisional :: proc "contextless" (f: ^Fighter) -> bool {
	if f.state != .Attack || f.state_frame > CHORD_WINDOW_FRAMES {return false}
	row := attack_row(f.atk)
	return row.chord == .None && .String_Link not_in row.flags && f.state_frame + 1 < row.startup
}

// The move was started from a held crouch (Crouch / Crouch_Block / Crouch_Walk / Crouch_Dash): the first CROUCH_START_HURT_FRAMES
// ticks keep the crouch hurt cylinder (ADR 0031); from the Rising window (WS) the ticks already spent rising count (ADR 0034).
@(private)
in_crouch_start :: proc "contextless" (f: ^Fighter) -> bool {
	if !CTRL_CROUCH_START || f.state != .Attack || f.state_frame >= CROUCH_START_HURT_FRAMES {return false}
	// ADR 0034: a move started inside the Rising window (WS) is still rising out of the squat: the crouch cylinder lasts until
	// CROUCH_START_HURT_FRAMES ticks have passed since the crouch was released (the ticks already spent in Rising count)
	if f.resume.from == .Rising {return RISING_ATTACK && f.resume.frame + f.state_frame < CROUCH_START_HURT_FRAMES}
	return is_crouch_posture(f.resume.from)
}

// Leaving Attack for any reason (timeout, got hit): the move is gone.
@(private)
attack_exit :: proc "contextless" (f: ^Fighter) {
	f.atk = 0
	f.has_hit = 0
	f.resume = {}
}

// Hit_Stun / Block_Stun: locked for stun_len frames, then free through the shared end-of-recovery helper (ADR 0017): the
// held keys on the exit step pick the state directly (b Guard, d/b Crouch_Block, d Crouch, else Neutral with the ground
// rules running the same step), so there is no dead frame. A held b after a stun is Guard (8 f lockout), not Walk_B.
@(private)
stun_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if f.state_frame >= f.stun_len {
		recover_free(f, c, false)
	}
}

// Leaving a stun state: the length and block stance are meaningless outside it.
@(private)
stun_exit :: proc "contextless" (f: ^Fighter) {
	f.stun_len = 0
	f.block_stance = 0
}

// Puts the defender into Hit_Stun / Block_Stun. The transition runs first so the exit hooks of the
// old state (Attack, an earlier stun) cannot wipe the fields set afterwards.
@(private)
enter_stun :: proc "contextless" (d: ^Fighter, st: Fighter_State, length, stance: i32, push: Fixed) {
	d.hold_age, d.prejump_len = 0, 0
	enter_state(d, st)
	d.stun_len = length
	d.block_stance = stance
	d.push_left = push
}
