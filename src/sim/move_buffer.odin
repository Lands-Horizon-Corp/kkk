package sim

// Buffered movement out of a recovery (ADR 0031). A press of a movement key made while the fighter could not act is no longer lost:
// on the step the fighter becomes free (the end of an Attack, of a Hit_Stun / Block_Stun, of the wake moves, Bt_Turn) the double taps
// f,f b,b d,d u,u and a single Up press seen in the direction history during the last MOVE_BUFFER_FRAMES fire at once. It samples the
// SAME ring and the SAME unconsumed-edge rule the cancel rows use (buffered_double_tap / buffered_press), so a double tap is a double
// tap (two edges, no other direction between them, a quick first tap for u / d) and nothing here invents an edge. It is a pure function
// of Fighter + Step_Ctx, POD, no new state: rollback just replays the ring.
//
// Priorities (the ground-rule order, ADR 0007): a buffered ATTACK press wins over every movement press ("attack buffering beats
// movement buffering": attack_buffered != 0 returns false here and the ground rules start the move), then Dash_F, Backdash, d,d, u,u,
// a single Up press. The crouch dash motion f,n,d,d/f is never buffered out of a recovery (roadmap Phase 6: "never bufferable out of
// blockstun, hitstun or attack recovery"). A fired press is consumed (consume_inputs), so it cannot fire twice and the older presses
// behind it cannot leak into the next state.

// Starts the buffered movement, if any. `defence` (a stun exit only): a back press made in the stun and already released also answers
// with a Guard (the key still held is what recover_free already does). A released d/b press has nothing to answer: Crouch_Block is a held
// posture that crouch_control would leave the same step. Returns true when it took the step.
@(private)
buffered_move_start :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx, defence: bool) -> bool {
	idx := c.idx
	if !CTRL_BUFFER || attack_buffered(f, idx) != 0 {return false}
	switch {
	case buffered_double_tap(f, idx, .Fwd, DOUBLE_TAP_WINDOW, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		enter_state(f, .Dash_F)
	case buffered_double_tap(f, idx, .Back, DOUBLE_TAP_WINDOW, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		enter_state(f, .Backdash)
	case buffered_double_tap(f, idx, .Down, DOUBLE_TAP_WINDOW_VERT, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		start_sidestep(f, -1)
	case buffered_double_tap(f, idx, .Up, UP_DOUBLETAP_WINDOW, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		start_sidestep(f, 1)
	case buffered_press(f, idx, .Up, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		enter_state(f, .Pre_Jump)
		f.prejump_len = (c.dirs.fwd || c.dirs.back) ? PREJUMP_DIAG_FRAMES : PREJUMP_FRAMES
	case defence && !c.dirs.back && buffered_press(f, idx, .Back, MOVE_BUFFER_FRAMES):
		consume_inputs(f)
		enter_guard(f, c)
	case:
		return false
	}
	return true
}
