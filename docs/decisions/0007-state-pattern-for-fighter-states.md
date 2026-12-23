# 0007. State pattern for fighter states (handler table, one transition function, priority tables)

- **Status:** accepted and built; extended by ADR 0009 / 0010 / 0012 (more states and tables)
- **Date:** 2026-12-22

## Context

`src/sim/sim.odin` grew to about 1040 lines. One `update_fighter` held every state's behaviour in a chain of `switch` / `if` blocks, and the order of those branches silently decided which rule won: a cancel table, two inline Pre_Jump / Jump sidestep cancels, the sideways chain grace, run rules, attack start and stun handling all competed by position. State changes were made by ~40 scattered `enter(f, ...)` / `set_state` calls, each caller remembering its own side effects (`hold_age`, `prejump_len`, `atk`, `stun_len`, `y`, `vy`...). Past bugs (Run + Up jumping, `b` in Run losing to a held `f`, chain grace vs jump) were all "a later rule overrode an earlier one". The user asked to "clean the code so we have state pattern on our movements and we dont override things". Constraints: ADR 0002 / 0005 (deterministic, fixed-point, POD `Game_State`, rollback by memcpy, byte hash), no allocation, `proc "contextless"`, and ZERO behaviour change (golden hashes `0x632e158e47c2f3da` / `0xa918e557069d6d7f` / `0xd4fcf391b2e8b9cc` and all tests must stay identical).

## Decision

1. **Handler table.** `STATE_TABLE: [Fighter_State]State_Handlers` (`src/sim/state.odin`, `@(rodata)`, read-only) with optional procs `enter`, `exit`, `update`, `control`, `motion`. `update` = timers / physics, `control` = input decisions of free states, `motion` = displacement. A state owns `update` OR `control`. Nil = does nothing. `step` dispatches: `update` first, then `control` on the state `update` left behind (so a timeout hands over to the free-state logic in the same step, exactly as before).
2. **One transition function.** `enter_state(f, new)` = `transition(&STATE_TABLE, f, new)`: exit hook of the old state (skipped if the stored value is not a valid state), set `state`, `state_frame = 0`, enter hook of the new state. It is the only code that assigns `Fighter.state` (guarded by a source-scan test). Hooks that exist: Sidestep / Dash_F `enter` (start 2nd-press tracking), Jump `exit` (land: `y`, `vy`, `jump_d`, `prejump_len`), Attack `exit` (drop the move), Hit_Stun / Block_Stun `exit` (clear stun fields). Callers set fields for the new state AFTER the call when the old state's exit hook clears them (`enter_stun`, `jump_update` do). `start_attack`, `rule_jump_run` and `try_cancel` set fields before the call, which is safe only because they run from states with no exit hook; revisit if that changes.
3. **Priority in tables.** Ordered arrays: `CANCEL_TABLE` (existing), `INTERRUPT_TABLE` (the two inline Pre_Jump / Jump sidestep cancels, now rows) and `GROUND_RULES` (the 14-way input decision of free ground states, each row `{name, applies, run}`). First applicable row wins. The stage order of `update_fighter` (`read_input`, `cancel_table`, `interrupt_table`, `state_update`, `state_control`) and every table are documented in `docs/systems/sim.md` and checked against the code by tests.
4. **File split** by responsibility (`fighter`, `input`, `state`, `cancel`, `states_ground/dash/side/air/combat`, `combat`, `push`, `sim`), public API names unchanged.

## Why it fits determinism and rollback

The table is constant data outside `Game_State`: no pointer, slice or proc is ever stored in the state, so `snap := state`, the byte-wise FNV hash and the type-info "no indirection" test are unchanged (`Fighter` 156 B, `Game_State` 320 B, field order untouched). Handlers are `proc "contextless"`, allocation free, and read only the fighter and a per-step `Step_Ctx` that is rebuilt from the input every step and never stored. Dispatch is a table index by an enum value, so no virtual-call state, no hidden globals; a corrupt enum is sanitized before any index. Two instances / threads share only read-only code and data.

## Consequences

- Changing a rule's priority is a one-row move that shows up in the diff and in a failing doc-order test, instead of an invisible reordering of branches.
- A new state is: enum entry, handlers, one table row, expected-set update in a test (how-to in sim.md and movement.md section 17).
- Exit hooks clear per-state fields, so a transition can no longer forget cleanup; the price is that code setting fields for the new state must run after `enter_state` (documented, covered by `test_state_enter_stun_sets_fields_after_the_exit_hooks`).
- A few extra indirect calls per fighter per step (a table index plus a call); not measured separately, the whole step was about 1 microsecond (movement.md 15.6) and is far below the 16.7 ms budget.
- The table must stay in sync with the enum: tests assert every state has a row and which states own `update` / `control` / `motion`.
- Zero behaviour change was verified by the unedited existing tests, equal golden hashes and a differential run of the old and new sim over thousands of random games with byte poisoning.

## Rejected alternatives

- **Proc fields inside `Fighter` / `Game_State`**: breaks POD (pointers in the hashed, copied state, differing across processes / builds), kills rollback and the byte hash. Rejected outright.
- **Interface / union of state structs (tagged union, one struct per state)**: a union is rejected by the zero-pointer type walk and would change the hashed layout and padding; per-state data we need is already a handful of shared `Fighter` fields.
- **ECS / component systems**: the sim has two fighters; archetype storage and system ordering add machinery and a new place where order silently decides priority, which is the exact problem being solved.
- **Big `switch` with helper procs only** (the status quo, tidied): keeps branch order as the priority mechanism.
- **Hooks that also run input rules**: keeping `update` (physics) and `control` (decisions) separate preserves the original two-pass order exactly.

## Current numbers (docs pass 2026-12-23)

The numbers in this ADR are from 2026-12-22: `GROUND_RULES` now has 16 rows (not 14), `Fighter` is 164 B and `Game_State` 336 B, and the file split also has `states_knockdown.odin` and `states_wake.odin` plus `WAKE_RULES`. The tests of the pattern live in `tests/sim` ([ADR 0013](0013-tests-live-in-tests-folder.md)). Current tables: [sim.md](../systems/sim.md).
