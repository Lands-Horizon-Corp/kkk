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

// The move row picked by the newest unconsumed attack-button press edge within ATTACK_BUFFER_FRAMES (ties: lowest button):
// its button plus the direction held on the frame of that press edge, through the command table. 0 = no press.
@(private)
attack_buffered :: proc "contextless" (f: ^Fighter, idx: int) -> i32 {
	for k in 0 ..= ATTACK_BUFFER_FRAMES {
		if !live(f, k) {continue}
		cur, prev := hist_input(f, k), hist_input(f, k + 1)
		for b in ATTACK_BUTTONS {
			if b in cur && b not_in prev {return move_for_command(b, cmd_dir_of(idx, cur))}
		}
	}
	return 0
}

// The unconsumed attack-button press edges inside ATTACK_BUFFER_FRAMES: which buttons, and the direction held on the newest edge of each
// (the string follow-up press, ADR 0024). A press spent by consume_inputs never appears again, so a follow-up fires once.
@(private)
buffered_presses :: proc "contextless" (f: ^Fighter, idx: int) -> (pressed: Input, pad: [Button]Cmd_Dir) {
	for k in 0 ..= ATTACK_BUFFER_FRAMES {
		if !live(f, k) {continue}
		cur, prev := hist_input(f, k), hist_input(f, k + 1)
		for b in ATTACK_BUTTONS {
			if b in cur && b not_in prev && b not_in pressed {
				pressed += {b}
				pad[b] = cmd_dir_of(idx, cur)
			}
		}
	}
	return
}

// Starts attack row `id` (a move row). The press, and any older buffered input, is spent. The row is written AFTER the
// transition: re-entering Attack from a string link runs attack_exit, which clears atk / has_hit of the old move.
@(private)
start_attack :: proc "contextless" (f: ^Fighter, id: i32) {
	f.hold_age = 0
	f.prejump_len = 0
	consume_inputs(f)
	enter_state(f, .Attack)
	f.atk = id
	f.has_hit = 0
}

// Attack: locked for startup + active + recovery; a move that never connected is recorded as a whiff.
@(private)
attack_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	row := attack_row(f.atk)
	// String branches (ADR 0019, 0024): inside a branch's window, a buffered press of its button (and direction, when the branch
	// has one) starts the follow-up row at once (its own startup, hit level and advantage). Taken whether the first hit landed,
	// was blocked or whiffed; a window never opens before the parent's active frames are over, and the press is consumed so it
	// fires once. Several branches: the more specific one wins, then the lower priority (pick_branch).
	if row.link_to != 0 {
		pressed, pad := buffered_presses(f, c.idx)
		if b := pick_branch(row, f.state_frame + 1, pad, pressed); b.to != 0 {
			start_attack(f, b.to)
			return
		}
	}
	if f.state_frame < attack_total(row) {return}
	if f.has_hit == 0 {
		record_out(f, .Whiff, row.level)
	}
	enter_state(f, .Neutral)
}

// Leaving Attack for any reason (timeout, got hit): the move is gone.
@(private)
attack_exit :: proc "contextless" (f: ^Fighter) {
	f.atk = 0
	f.has_hit = 0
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
