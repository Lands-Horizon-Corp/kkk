package sim

// Attack, Hit_Stun, Block_Stun: the states that lock a fighter for a number of frames.
// Tables and hit resolution live in combat.odin.

// Newest unconsumed attack-button press edge within ATTACK_BUFFER_FRAMES (ties: lowest button). 0 = none.
@(private)
attack_buffered :: proc "contextless" (f: ^Fighter) -> i32 {
	for k in 0 ..= ATTACK_BUFFER_FRAMES {
		if !live(f, k) {continue}
		cur, prev := hist_input(f, k), hist_input(f, k + 1)
		for b, i in ATTACK_BUTTONS {
			if b in cur && b not_in prev {return i32(i + 1)}
		}
	}
	return 0
}

// Starts attack row `id` (1..4). The press, and any older buffered input, is spent.
@(private)
start_attack :: proc "contextless" (f: ^Fighter, id: i32) {
	f.atk = id
	f.has_hit = 0
	f.hold_age = 0
	f.prejump_len = 0
	consume_inputs(f)
	enter_state(f, .Attack)
}

// Attack: locked for startup + active + recovery; a move that never connected is recorded as a whiff.
@(private)
attack_update :: proc "contextless" (f: ^Fighter, _: ^Step_Ctx) {
	row := attack_row(f.atk)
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
