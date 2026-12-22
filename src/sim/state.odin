package sim

// The state pattern (ADR 0007). Each Fighter_State owns its behaviour through a row of
// STATE_TABLE; every state change goes through enter_state, the ONLY place that assigns
// Fighter.state. The table is read-only data OUTSIDE Game_State, so snapshots / rollback / the
// byte hash never see a proc pointer. All procs are contextless and allocation free.

// Per-state hooks. A nil entry means "this state does nothing at that point".
@(private)
State_Handlers :: struct {
	// Runs after state/state_frame are set. Seeds fields tied to the state itself.
	enter:   proc "contextless" (f: ^Fighter),
	// Runs before the state is left (also when the same state is re-entered). Clears per-state fields.
	exit:    proc "contextless" (f: ^Fighter),
	// Pass 1 of the step: timers and physics (timeouts, jump arc, orbit exits).
	update:  proc "contextless" (f: ^Fighter, c: ^Step_Ctx),
	// Pass 2 of the step: input-driven decisions of free states (walk, dash, jump, crouch, attack...).
	// Runs on the state that update left behind, so a timeout can hand over to control in one step.
	control: proc "contextless" (f: ^Fighter, c: ^Step_Ctx),
	// Displacement per frame. `tangent` = into-screen axis. orbit = keep distance to the opponent.
	motion:  proc "contextless" (f: ^Fighter, tangent: Vec2) -> (d: Vec2, orbit: bool),
}

@(private)
State_Table :: [Fighter_State]State_Handlers

@(private, rodata)
STATE_TABLE := State_Table {
	.Neutral = {control = ground_control},
	.Walk_F = {control = ground_control, motion = motion_walk_f},
	.Walk_B = {control = ground_control, motion = motion_walk_b},
	.Sidestep = {enter = enter_hold, update = sidestep_update, motion = motion_sidestep},
	.Sidewalk = {control = sidewalk_control, motion = motion_sidewalk},
	.Dash_F = {enter = enter_hold, update = dash_update, motion = motion_dash},
	.Run = {control = running_control, motion = motion_run},
	.Backdash = {update = backdash_update, motion = motion_backdash},
	.Crouch = {control = crouch_control},
	.Pre_Jump = {update = pre_jump_update},
	.Jump = {exit = jump_exit, update = jump_update, motion = motion_jump},
	.Crouch_Block = {control = crouch_control},
	.Rising = {update = rising_update},
	.Guard = {update = guard_update},
	.Attack = {exit = attack_exit, update = attack_update},
	.Hit_Stun = {exit = stun_exit, update = stun_update},
	.Block_Stun = {exit = stun_exit, update = stun_update},
}

// Is `st` a defined state? (Hostile / corrupt snapshots can carry any i32.)
@(private)
valid_state :: proc "contextless" (st: Fighter_State) -> bool {
	return int(st) >= 0 && int(st) <= int(max(Fighter_State))
}

// THE transition function: exit(old), set state, reset state_frame, enter(new). Re-entering the
// same state runs both hooks again (a restart). `t` is a parameter so tests can pass a spy table.
@(private)
transition :: proc "contextless" (t: ^State_Table, f: ^Fighter, new: Fighter_State) {
	if valid_state(f.state) {
		if h := t[f.state].exit; h != nil {
			h(f)
		}
	}
	f.state = new // the only assignment of Fighter.state outside tests (guarded by a source-scan test)
	f.state_frame = 0
	if h := t[new].enter; h != nil {
		h(f)
	}
}

// Moves the fighter into `new` using the real STATE_TABLE.
@(private)
enter_state :: proc "contextless" (f: ^Fighter, new: Fighter_State) {
	transition(&STATE_TABLE, f, new)
}

// Like enter_state, but a no-op when already in `new` (keeps state_frame running, no hooks).
@(private)
enter_if_changed :: proc "contextless" (f: ^Fighter, new: Fighter_State) {
	if f.state != new {
		enter_state(f, new)
	}
}

// Dispatches pass 1 (timers / physics) to the current state.
@(private)
run_update :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if h := STATE_TABLE[f.state].update; h != nil {
		h(f, c)
	}
}

// Dispatches pass 2 (input decisions) to the current state.
@(private)
run_control :: proc "contextless" (f: ^Fighter, c: ^Step_Ctx) {
	if h := STATE_TABLE[f.state].control; h != nil {
		h(f, c)
	}
}

// Displacement of the current state this frame (zero for states without a motion hook).
@(private)
run_motion :: proc "contextless" (f: ^Fighter, tangent: Vec2) -> (d: Vec2, orbit: bool) {
	if h := STATE_TABLE[f.state].motion; h != nil {
		return h(f, tangent)
	}
	return
}

// Shared enter hook of Sidestep and Dash_F: start tracking the 2nd press (see Fighter.hold_age).
@(private)
enter_hold :: proc "contextless" (f: ^Fighter) {
	f.hold_age = 1
}

// Shared by locked states that simply time out into Neutral.
@(private)
expire_to_neutral :: proc "contextless" (f: ^Fighter, frames: i32) {
	if f.state_frame >= frames {
		enter_state(f, .Neutral)
	}
}

// Straight-line motion along the facing; negative speed moves away from the opponent.
@(private)
along_face :: proc "contextless" (f: ^Fighter, speed: Fixed) -> Vec2 {
	return vec2_scale(f.face, speed)
}
