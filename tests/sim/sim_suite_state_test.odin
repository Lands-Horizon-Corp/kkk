package sim_tests

// CATEGORY: STATE. Tests of the state pattern itself (ADR 0007): the handler table, the single
// transition function, hook ordering, the documented rule priority and the POD guarantee.
// The behaviour of the states is covered by the other categories (they run the real sim).
// Run only these: make test-cat CAT=state

import "core:os"
import "core:strings"
import "core:testing"

// src/sim, relative to this file (tests live in /tests, the code under test in /src)
SIM_SRC_DIR :: #directory + "../../src/sim/"
SIM_DOC :: #load("../../docs/systems/sim.md", string)
MOVEMENT_DOC :: #load("../../docs/systems/movement.md", string)

// Spy hooks: count calls per thread and remember which state the fighter showed at that moment.
@(thread_local)
spy_enters, spy_exits: int
@(thread_local)
spy_enter_saw, spy_exit_saw: Fighter_State

spy_enter :: proc "contextless" (f: ^Fighter) {
	spy_enters += 1
	spy_enter_saw = f.state
}

spy_exit :: proc "contextless" (f: ^Fighter) {
	spy_exits += 1
	spy_exit_saw = f.state
}

spy_table :: proc() -> State_Table {
	t: State_Table
	for &h in t {
		h.enter = spy_enter
		h.exit = spy_exit
	}
	return t
}

@(test)
test_state_every_state_has_a_handler_row :: proc(t: ^testing.T) {
	for st in Fighter_State {
		h := state_table()[st]
		testing.expectf(t, h.update != nil || h.control != nil, "%v has neither update nor control", st)
	}
}

@(test)
test_state_free_states_have_control_and_timed_states_have_update :: proc(t: ^testing.T) {
	control_set := bit_set[Fighter_State]{.Neutral, .Walk_F, .Walk_B, .Run, .Crouch, .Crouch_Block, .Crouch_Walk, .Sidewalk, .Bt_Neutral, .Bt_Walk_Away, .Bt_Crouch, .FUFA, .FDFT, .FUFT, .FDFA}
	update_set := bit_set[Fighter_State]{
		.Sidestep, .Dash_F, .Backdash, .Pre_Jump, .Jump, .Rising, .Guard, .Attack, .Hit_Stun, .Block_Stun,
		.Air_Hit, .Kd_Bounce, .Wake_Stand, .Wake_Crouch, .Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash,
		.Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Wake_Low_Kick, .Wake_Mid_Kick, .Toe_Kick, .Spring_Kick, .Crouch_Dash, .Quick_Stand, .Bt_Turn, .Landing,
	}
	for st in Fighter_State {
		h := state_table()[st]
		testing.expectf(t, (h.control != nil) == (st in control_set), "%v: control presence", st)
		testing.expectf(t, (h.update != nil) == (st in update_set), "%v: update presence", st)
		testing.expectf(t, !(h.control != nil && h.update != nil), "%v: a state owns update OR control, not both", st)
	}
	testing.expect(t, control_set + update_set == ~bit_set[Fighter_State]{}, "every state is in exactly one set")
}

@(test)
test_state_motion_hooks_exactly_for_moving_states :: proc(t: ^testing.T) {
	moving := bit_set[Fighter_State]{.Walk_F, .Walk_B, .Sidestep, .Sidewalk, .Dash_F, .Run, .Backdash, .Jump, .Air_Hit,
		.Roll_F, .Roll_B, .Roll_FL, .Roll_FR, .Side_Roll_L, .Side_Roll_R, .Wake_Backdash, .Tech_Roll_L, .Tech_Roll_R, .Quick_Back_Roll, .Spring_Kick,
		.Crouch_Walk, .Crouch_Dash, .Bt_Walk_Away}
	for st in Fighter_State {
		testing.expectf(t, (state_table()[st].motion != nil) == (st in moving), "%v: motion presence", st)
	}
}

@(test)
test_state_transition_runs_exit_then_enter_exactly_once :: proc(t: ^testing.T) {
	tbl := spy_table()
	f := Fighter{state = .Walk_F, state_frame = 7}
	spy_enters, spy_exits = 0, 0
	transition(&tbl, &f, .Crouch)
	testing.expect_value(t, spy_exits, 1)
	testing.expect_value(t, spy_enters, 1)
	testing.expect_value(t, spy_exit_saw, Fighter_State.Walk_F) // exit sees the OLD state
	testing.expect_value(t, spy_enter_saw, Fighter_State.Crouch) // enter sees the NEW state
	testing.expect_value(t, f.state, Fighter_State.Crouch)
	testing.expect_value(t, f.state_frame, 0)
}

@(test)
test_state_reentering_same_state_restarts_with_both_hooks :: proc(t: ^testing.T) {
	tbl := spy_table()
	f := Fighter{state = .Sidestep, state_frame = 9}
	spy_enters, spy_exits = 0, 0
	transition(&tbl, &f, .Sidestep)
	testing.expect_value(t, spy_exits, 1)
	testing.expect_value(t, spy_enters, 1)
	testing.expect_value(t, f.state_frame, 0)
}

@(test)
test_state_invalid_old_state_skips_exit :: proc(t: ^testing.T) {
	tbl := spy_table()
	spy_enters, spy_exits = 0, 0
	for bad in ([?]i32{-1, 50, 1000, min(i32), max(i32)}) {
		f := Fighter{state = Fighter_State(bad)}
		transition(&tbl, &f, .Neutral)
		testing.expect_value(t, f.state, Fighter_State.Neutral)
	}
	testing.expect_value(t, spy_exits, 0) // a corrupt state has no exit hook to run
	testing.expect_value(t, spy_enters, 5)
}

@(test)
test_state_one_step_changes_state_through_the_table_only :: proc(t: ^testing.T) {
	// A timeout transition inside step() must call both hooks of the real table: Jump's exit hook
	// zeroes the airborne fields on landing.
	s: Game_State
	init(&s)
	f := &s.fighters[0]
	f.state = .Jump
	f.y = 1
	f.vy = -FIXED_ONE / 10 // lands on this step
	f.jump_d = {FIXED_ONE / 100, 0}
	f.prejump_len = PREJUMP_FRAMES
	step(&s, {{}, {}})
	testing.expect_value(t, f.state, Fighter_State.Landing)
	testing.expect_value(t, f.y, 0)
	testing.expect_value(t, f.vy, 0)
	testing.expect_value(t, f.jump_d, Vec2{})
	testing.expect_value(t, f.prejump_len, 0)
}

@(test)
test_state_real_hooks_seed_and_clear_their_fields :: proc(t: ^testing.T) {
	f: Fighter
	f.hold_age = 0
	enter_state(&f, .Sidestep)
	testing.expect_value(t, f.hold_age, 1)
	f.hold_age = 0
	enter_state(&f, .Dash_F)
	testing.expect_value(t, f.hold_age, 1)

	f = {}
	f.atk, f.has_hit = 3, 1
	f.state = .Attack
	enter_state(&f, .Hit_Stun)
	testing.expect_value(t, f.atk, 0)
	testing.expect_value(t, f.has_hit, 0)

	f.stun_len, f.block_stance = 20, 1
	f.state = .Block_Stun
	enter_state(&f, .Neutral)
	testing.expect_value(t, f.stun_len, 0)
	testing.expect_value(t, f.block_stance, 0)
}

@(test)
test_state_enter_stun_sets_fields_after_the_exit_hooks :: proc(t: ^testing.T) {
	f := Fighter{state = .Hit_Stun, stun_len = 5, atk = 0}
	enter_stun(&f, .Block_Stun, 17, 1, FIXED_ONE / 10)
	testing.expect_value(t, f.state, Fighter_State.Block_Stun)
	testing.expect_value(t, f.stun_len, 17)
	testing.expect_value(t, f.block_stance, 1)
	testing.expect_value(t, f.push_left, FIXED_ONE / 10)
}

// Strips the part of a source line that is a comment, then looks for `.state =` (assignment, not ==).
line_assigns_state :: proc(line: string) -> bool {
	code := line
	if i := strings.index(code, "//"); i >= 0 {
		code = code[:i]
	}
	k := strings.index(code, ".state")
	for k >= 0 {
		rest := strings.trim_left_space(code[k + len(".state"):])
		if strings.has_prefix(rest, "=") && !strings.has_prefix(rest, "==") {return true}
		next := strings.index(code[k + 1:], ".state")
		if next < 0 {break}
		k += 1 + next
	}
	return false
}

@(test)
test_state_only_transition_assigns_fighter_state :: proc(t: ^testing.T) {
	// the scanner itself
	testing.expect(t, line_assigns_state("\tf.state = .Walk_F"))
	testing.expect(t, line_assigns_state("x.state=.Jump"))
	testing.expect(t, !line_assigns_state("if f.state == .Jump {"))
	testing.expect(t, !line_assigns_state("// f.state = .Jump"))

	fis, err := os.read_all_directory_by_path(SIM_SRC_DIR, context.allocator)
	testing.expect(t, err == nil, "cannot list src/sim")
	defer os.file_info_slice_delete(fis, context.allocator)
	scanned := 0
	for fi in fis {
		if !strings.has_suffix(fi.name, ".odin") || strings.has_suffix(fi.name, "_test.odin") {continue}
		path := strings.concatenate({SIM_SRC_DIR, fi.name}, context.temp_allocator)
		data, rerr := os.read_entire_file(path, context.temp_allocator)
		testing.expectf(t, rerr == nil, "cannot read %s", fi.name)
		scanned += 1
		text := string(data)
		line_no := 0
		for line in strings.split_lines_iterator(&text) {
			line_no += 1
			if !line_assigns_state(line) {continue}
			// the single allowed assignment carries this marker comment in state.odin
			ok := fi.name == "state.odin" && strings.contains(line, "f.state = new")
			testing.expectf(t, ok, "%s:%d assigns .state outside enter_state/transition: %s", fi.name, line_no, line)
		}
	}
	testing.expect(t, scanned >= 10, "source scan found too few files")
}

@(test)
test_state_game_state_stays_pod :: proc(t: ^testing.T) {
	msg := no_indirection(type_info_of(Game_State), "Game_State")
	testing.expectf(t, msg == "", "%s", msg)
	msg = no_indirection(type_info_of(Fighter), "Fighter")
	testing.expectf(t, msg == "", "%s", msg)
	// the handler table is NOT part of the state
	testing.expect_value(t, size_of(Game_State), 592) // ADR 0034: 8 + 2 * 292
	testing.expect_value(t, size_of(Fighter), 292) // 192 (ADR 0031) + 96 (input_hist48) + 4 (free_mark)
	testing.expect(t, no_indirection(type_info_of(State_Handlers), "State_Handlers") != "", "table rows hold procs")
}

// ---- documented priority (docs/systems/sim.md) ----

// Every name in `names` must appear in `doc` as <open>name<close>, in this order.
expect_in_doc_in_order :: proc(t: ^testing.T, what: string, names: []string, doc := SIM_DOC, open := "`", close := "`") {
	pos := 0
	for n in names {
		needle := strings.concatenate({open, n, close}, context.temp_allocator)
		i := strings.index(doc[pos:], needle)
		if i < 0 {
			testing.expectf(t, false, "%s: `%s` missing from the doc or out of order", what, n)
			return
		}
		pos += i + len(needle)
	}
}

@(test)
test_state_step_stages_match_documented_order :: proc(t: ^testing.T) {
	names := STEP_STAGES
	expect_in_doc_in_order(t, "step stages", names[:])
}

@(test)
test_state_ground_rules_match_documented_priority :: proc(t: ^testing.T) {
	rules := ground_rules()
	names := make([]string, len(rules))
	defer delete(names)
	for r, i in rules {
		names[i] = r.name
		testing.expectf(t, r.applies != nil && r.run != nil, "rule %s has a nil proc", r.name)
	}
	expect_in_doc_in_order(t, "ground rules", names[:])
	testing.expect_value(t, rules[len(rules) - 1].name, "idle") // the catch-all must stay last
}

@(test)
test_state_interrupt_rules_match_documented_priority :: proc(t: ^testing.T) {
	rows := interrupt_table()
	names := make([]string, len(rows))
	defer delete(names)
	for r, i in rows {
		names[i] = r.name
	}
	expect_in_doc_in_order(t, "interrupt rows", names[:])
}

@(test)
test_state_cancel_rows_documented_in_order :: proc(t: ^testing.T) {
	rows := CANCEL_TABLE
	names: [len(CANCEL_TABLE)]string
	for r, i in rows {
		names[i] = r.name
	}
	expect_in_doc_in_order(t, "cancel rows (movement.md 10.4)", names[:], MOVEMENT_DOC, "| ", " |")
}

// ---- priority behaves as documented ----

// Steps P1 with `p1` held and P2 idle, n times.
hold_p1 :: proc(s: ^Game_State, p1: Input, n := 1) {
	for _ in 0 ..< n {
		step(s, {p1, {}})
	}
}

@(test)
test_state_priority_attack_beats_dash_on_the_same_frame :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	hold_p1(&s, {.Right})
	hold_p1(&s, {})
	hold_p1(&s, {.Right, .B1}) // 2nd f press AND an attack press on one frame
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Attack)
}

@(test)
test_state_priority_chain_grace_beats_jump :: proc(t: ^testing.T) {
	a: Game_State
	init(&a)
	a.fighters[0].side_chain = 5
	hold_p1(&a, {.Up})
	testing.expect_value(t, a.fighters[0].state, Fighter_State.Sidestep) // chain grace wins

	b: Game_State
	init(&b)
	hold_p1(&b, {.Up})
	testing.expect_value(t, b.fighters[0].state, Fighter_State.Pre_Jump) // no grace: plain jump
}

@(test)
test_state_priority_crouch_block_beats_walk_back :: proc(t: ^testing.T) {
	s: Game_State
	init(&s)
	hold_p1(&s, {.Down, .Left}) // P1 back = Left
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block) // d/b skips the pending window
}

@(test)
test_state_priority_cancel_table_ends_the_step_before_state_update :: proc(t: ^testing.T) {
	// Backdash frame >= 8 with d/b: the cancel table fires and the Backdash timer never runs.
	s: Game_State
	init(&s)
	enter_state(&s.fighters[0], .Backdash)
	s.fighters[0].state_frame = 8
	hold_p1(&s, {.Down, .Left})
	testing.expect_value(t, s.fighters[0].state, Fighter_State.Crouch_Block)
	testing.expect_value(t, s.fighters[0].last_cancel, 3) // "BD>CrouchBlock (KBD)" = row 3
}
