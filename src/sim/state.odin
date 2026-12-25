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
	motion:  proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool),
}

@(private)
State_Table :: [Fighter_State]State_Handlers

@(private, rodata)
STATE_TABLE := State_Table {
	.Neutral = {control = ground_control},
	.Walk_F = {control = ground_control, motion = motion_walk_f},
	.Walk_B = {control = ground_control, motion = motion_walk_b},
	.Sidestep = {enter = enter_hold, update = sidestep_update, motion = motion_sidestep},
	.Sidewalk = {enter = enter_sidewalk, control = sidewalk_control, motion = motion_sidewalk},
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
	.Air_Hit = {exit = air_hit_exit, update = air_hit_update, motion = motion_air_hit},
	.Kd_Bounce = {update = kd_bounce_update},
	.FUFA = {control = grounded_control},
	.FDFT = {control = grounded_control},
	.FUFT = {control = grounded_control},
	.FDFA = {control = grounded_control},
	.Wake_Stand = {update = wake_stand_update},
	.Wake_Crouch = {update = wake_crouch_update},
	.Roll_F = {enter = enter_roll_first, exit = roll_exit, update = roll_update, motion = motion_roll_f},
	.Roll_B = {enter = enter_roll_first, exit = roll_exit, update = roll_update, motion = motion_roll_b},
	.Roll_FL = {enter = enter_roll_first, exit = roll_exit, update = roll_update, motion = motion_roll_diag},
	.Roll_FR = {enter = enter_roll_first, exit = roll_exit, update = roll_update, motion = motion_roll_diag},
	.Side_Roll_L = {enter = enter_side_roll_l, exit = roll_exit, update = roll_update, motion = motion_side_roll},
	.Side_Roll_R = {enter = enter_side_roll_r, exit = roll_exit, update = roll_update, motion = motion_side_roll},
	.Wake_Backdash = {update = wake_backdash_update, motion = motion_wake_backdash},
	.Tech_Roll_L = {enter = enter_roll_l, update = tech_roll_update, motion = motion_tech_roll},
	.Tech_Roll_R = {enter = enter_roll_r, update = tech_roll_update, motion = motion_tech_roll},
	.Quick_Back_Roll = {update = quick_back_roll_update, motion = motion_quick_back_roll},
	.Wake_Low_Kick = {enter = enter_wake_attack, exit = attack_exit, update = wake_attack_update},
	.Wake_Mid_Kick = {enter = enter_wake_attack, exit = attack_exit, update = wake_attack_update},
	.Toe_Kick = {enter = enter_wake_attack, exit = attack_exit, update = wake_attack_update},
	.Spring_Kick = {enter = enter_wake_attack, exit = attack_exit, update = wake_attack_update, motion = motion_spring_kick},
	.Crouch_Walk = {control = crouch_control, motion = motion_crouch_walk},
	.Crouch_Dash = {update = crouch_dash_update, motion = motion_crouch_dash},
	.Quick_Stand = {update = quick_stand_update},
	.Bt_Neutral = {control = bt_control},
	.Bt_Walk_Away = {control = bt_control, motion = motion_bt_walk},
	.Bt_Turn = {update = bt_turn_update},
	.Bt_Crouch = {control = bt_crouch_control},
	.Landing = {update = landing_update},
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
	was_posture := false
	was_actionable := true // an invalid (hostile) old state counts as actionable: no mark
	if valid_state(f.state) {
		was_posture = is_crouch_posture(f.state)
		was_actionable = is_actionable(f.state)
		if h := t[f.state].exit; h != nil {
			h(f)
		}
	}
	f.state = new // the only assignment of Fighter.state outside tests (guarded by a source-scan test)
	f.state_frame = 0
	if !was_actionable && is_actionable(new) {
		f.free_mark = f.hist_n // ADR 0034: the step the fighter turned actionable; an Unbufferable move needs a press at or after it
	}
	if was_posture && !is_crouch_posture(new) {
		f.hold_age = 0 // the crouch-posture counter ends with the posture (an enter hook below may start its own use)
	}
	if h := t[new].enter; h != nil {
		h(f)
	}
	if is_crouch_posture(new) && !was_posture {
		f.hold_age = 1 // a fresh crouch posture starts counting (Crouch <-> Crouch_Block <-> Bt_Crouch keep the count)
	}
	if !is_knockdown_state(new) { // the chain's data (kd_orient / kd_stay) ends with the chain, whichever way it ends
		f.kd_orient = 0
		f.kd_stay = 0
	}
}

// Can a press start an attack from this state (the free ground states: walking, crouching, Run, Guard, and the Rising window)?
// The inverse is a lockout (recovery, stun, dash, jump ...): leaving one for a free state sets Fighter.free_mark (ADR 0034).
@(private)
is_actionable :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Neutral, .Walk_F, .Walk_B, .Crouch, .Crouch_Block, .Crouch_Walk, .Run, .Guard, .Rising:
		return true
	}
	return false
}

// The crouch posture: Fighter.hold_age counts its frames across these states (full crouch, ADR 0014).
@(private)
is_crouch_posture :: proc "contextless" (st: Fighter_State) -> bool {
	#partial switch st {
	case .Crouch, .Crouch_Block, .Crouch_Walk, .Crouch_Dash, .Bt_Crouch:
		return true
	}
	return false
}

// Full crouch (FULL_CROUCH_FRAMES of crouch posture). Derived from the posture counter, no state of its own.
is_full_crouch :: proc "contextless" (f: ^Fighter) -> bool {
	return is_crouch_posture(f.state) && f.hold_age >= FULL_CROUCH_FRAMES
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
run_motion :: proc "contextless" (f: ^Fighter, tangent, toward: Vec2) -> (d: Vec2, orbit: bool) {
	if h := STATE_TABLE[f.state].motion; h != nil {
		return h(f, tangent, toward)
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

// Straight-line motion along the radial axis (unit vector toward the opponent, NOT the facing:
// ADR 0011); negative speed moves away from the opponent.
@(private)
along_dir :: proc "contextless" (toward: Vec2, speed: Fixed) -> Vec2 {
	return vec2_scale(toward, speed)
}
