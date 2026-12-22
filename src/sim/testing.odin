package sim

// TEST SUPPORT, NOT FOR GAME CODE. The tests live in /tests (docs/systems/tests.md) and see only the PUBLIC API of
// this package. This file is the one place that re-exports the few private internals the tests exercise
// directly. Everything is a pure alias or a read-only view: no behaviour of its own, nothing here may be
// called from src/main.odin, src/render or src/anim.

// Private procs, re-exported as pass-through wrappers (same signature, same behaviour).
test_enter_state :: proc "contextless" (f: ^Fighter, new: Fighter_State) {
	enter_state(f, new)
}

test_enter_stun :: proc "contextless" (d: ^Fighter, st: Fighter_State, length, stance: i32, push: Fixed) {
	enter_stun(d, st, length, stance, push)
}

test_knock_down :: proc "contextless" (d: ^Fighter, attacker: Vec2, orient: Fighter_State, stay: i32, tech := true) {
	knock_down(d, attacker, orient, stay, tech)
}

test_transition :: proc "contextless" (t: ^State_Table, f: ^Fighter, new: Fighter_State) {
	transition(t, f, new)
}

test_update_facing :: proc "contextless" (s: ^Game_State) {
	update_facing(s)
}

test_buffered_press :: proc "contextless" (f: ^Fighter, idx: int, d: Rel_Dir) -> bool {
	return buffered_press(f, idx, d)
}

test_crouch_dash_input :: proc "contextless" (f: ^Fighter, idx: int) -> bool {
	return crouch_dash_input(f, idx)
}

// Private types the state-machine tests build spy tables from.
Test_State_Table :: State_Table
Test_State_Handlers :: State_Handlers

// Sim step stage names, in order (constant).
TEST_STEP_STAGES :: STEP_STAGES

// Read-only views of the handler table and the ordered priority tables.
test_state_table :: proc "contextless" () -> ^State_Table {
	return &STATE_TABLE
}

test_ground_rules :: proc "contextless" () -> []Ground_Rule {
	return GROUND_RULES[:]
}

test_interrupt_table :: proc "contextless" () -> []Interrupt_Row {
	return INTERRUPT_TABLE[:]
}

test_wake_rules :: proc "contextless" () -> []Wake_Rule {
	return WAKE_RULES[:]
}
