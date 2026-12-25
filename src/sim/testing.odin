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

// ADR 0035: the slide a move gives (total, the defender's part by kind, the attacker's part on a block).
test_push_total :: proc "contextless" (row: Move_Def) -> Fixed {
	return push_total(row)
}

test_push_defender :: proc "contextless" (row: Move_Def, kind: Hit_Kind) -> Fixed {
	return push_defender(row, kind)
}

test_push_attacker :: proc "contextless" (row: Move_Def) -> Fixed {
	return push_attacker(row)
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

// The state hash of the PRE-ADR-0034 layout (Fighter 192 B, Game_State 392 B): the same FNV-1a over the header (frame, rng) and the first
// FIGHTER_LEGACY_BYTES of each fighter, skipping the fields ADR 0034 appended (input_hist48, free_mark). The golden tests assert it equals
// the golden of ADR 0031, which proves the trajectory of the golden script is bit-identical to the old tree (layout change only).
FIGHTER_LEGACY_BYTES :: 192
test_legacy_hash :: proc "contextless" (s: ^Game_State) -> u64 {
	h: u64 = 0xcbf29ce484222325
	feed :: proc "contextless" (h: ^u64, p: rawptr, n: int) {
		bytes := ([^]u8)(p)[:n]
		for b in bytes {
			h^ ~= u64(b)
			h^ *= 0x100000001b3
		}
	}
	feed(&h, s, 8) // frame, rng
	for i in 0 ..< 2 {
		feed(&h, &s.fighters[i], FIGHTER_LEGACY_BYTES)
	}
	return h
}

// The row the press scan (scan_press) picks for fighter `f` right now, without stepping (0 = nothing). ADR 0034 tests: Unbufferable rows.
test_press_row :: proc "contextless" (f: ^Fighter, idx: int) -> i32 {
	return scan_press(f, idx).id
}
