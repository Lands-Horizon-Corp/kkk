# 0010. Wakeup, rolls, tech rolls and wake attacks

- **Status:** accepted; item 3 (pending buffer, `f` / `b` 7 f hold) superseded by ADR 0012
- **Date:** 2026-12-23

## Context

Build steps 2-5 of [grounded.md](../systems/grounded.md): the user wants to lie on the ground and then use every getting-up and rolling movement (Tekken 8 style) and to SEE which animation fired. Constraints: ADR 0005 (fixed point, hashed 4-byte fields, no padding), ADR 0006 (volumes, levels), ADR 0007 (state pattern: `STATE_TABLE` row per state, priority in ordered tables, only `enter_state` assigns `.state`), ADR 0009 (knockdown loop and its fields). The user's later brief says movement and grounded / wakeup states only; the wake attacks were already built and tested before that brief arrived and are kept (marked "built ahead of schedule").

## Decision

1. **Thirteen new `Fighter_State` values, appended after `Wake_Stand`:** `Wake_Crouch, Roll_F, Roll_B, Side_Roll_L, Side_Roll_R, Wake_Backdash, Tech_Roll_L, Tech_Roll_R, Quick_Back_Roll, Wake_Low_Kick, Wake_Mid_Kick, Toe_Kick, Spring_Kick`. The four grounded states get a `control` handler (`grounded_control`) running the ordered table `WAKE_RULES` (first applicable row wins, documented in sim.md and checked by a test); the new states have `update` (and `motion`) only. No `CANCEL_TABLE` / `INTERRUPT_TABLE` row has any of them as source or target: nothing cancels out of a roll.
2. **No new hashed field** (`Fighter` stays 164 B, `Game_State` 336 B, golden hashes unchanged by this ADR): `kd_orient` keeps the orientation through the whole chain (+ flag bit `KD_NO_TECH` = 0x100 on `Air_Hit` / `Kd_Bounce` only, set when the attack row has `can_tech` = false), `kd_stay` keeps the stay time (`KD_STAY_AFTER_ROLL` = 1 marks a `Wake_Stand` that follows a roll), `side_dir` the roll side, `atk` 5..8 the wake attack row. `is_knockdown_state` becomes "the whole chain"; `transition` wipes both fields when the new state is outside it. `is_lockout_state` (Air_Hit, Kd_Bounce, grounded, Wake_Stand, Wake_Crouch) keeps the old "hit is recorded only" rule; rolls, Wake_Backdash and wake attacks are NOT lockouts (geometry decides what hits them).
3. **(Removed by ADR 0012: no pending buffer on the ground, a tap of u / d rolls at once.) Pending buffer reused:** plain `u` / `d` wait `WAKE_PENDING_FRAMES` (= `VERT_PENDING_DOWN`, 8 f) before committing to `Wake_Stand` / `Wake_Crouch`, so `u,u` / `d,d` become side rolls with no flicker; `d/b` commits at once. Tap rules are the existing ones (first press quick, nothing between, SOCD). `f` / `b` need a 7 f hold (`ROLL_HOLD_FRAMES`) to roll.
4. **End-of-recovery rule, one helper (`recover_free`):** `b` -> Guard, `d/b` -> Crouch_Block, `u` held after `Wake_Stand` -> `Pre_Jump`, else Neutral with the ground rules in the same step (plain `d` -> Crouch). Keys held during a roll are read only on its last frame. Rolls end in a full `Wake_Stand` (from a crouch).
5. **Tech rolls:** `Kd_Bounce` frames 0..6 (the 7 f bounce is the window) read `1`/`2` -> `Tech_Roll_L`, `3`/`4` -> `Tech_Roll_R`, `b` -> `Quick_Back_Roll`, only if the row's new `Attack_Row.can_tech` is true (Absolute). They skip the grounded state; `Air_Hit` already tries on the landing step.
6. **Invulnerability by geometry** (`is_low_body`: rolls, tech rolls, Quick_Back_Roll, Wake_Backdash rise, Spring_Kick rise, wake kick startup use the 0.3 m volume), and one explicit flag (`is_invulnerable`: tech rolls for 8 f against all levels).
7. **Pushbox:** rolling states (`yields_to_pushbox`) take the whole overlap in `resolve_bodies`; the 0.90 m minimum holds, the opponent is never shoved, nothing teleports.
8. **Motion uses the radial axis** (`toward`, a second argument to every `motion` hook and `Step_Ctx.toward`), not `face`; this is what lets ADR 0011 stop re-aiming the facing every step.
9. **Wake attacks** (rows 5..8 of `ATTACKS`, own states, `atk` = row id via `wake_attack_id`) go through the unchanged hit / block resolution. Placeholder frame data.
10. **Rig and UI:** one pose per new state in `src/anim/states_wake.odin` (no `default` in `build_spec`), `Spec.roll` for rotation about the forward axis, F5 on-screen state label, debug keys 4 (FUFA) and 5 (FDFT), F1 "last wake input".

## Consequences

- Existing tests edited only where forced: `check_invariants` (wake attack ids), the state-set tests (new states, enum count 24 -> 40 for the invalid probe), three knockdown tests whose "no input does anything while lying" premise is replaced by the wakeup rules (listed in the journal).
- `Attack_Row` grew a trailing field; every row literal was updated.
- Rejected: dedicated `wake_input` hashed field (the existing ring and tap tracker already hold it), rolling directly into Neutral (guard buffering needs the recovery frames), a per-move invulnerability table (geometry covers all but the tech roll).

## Update (docs pass 2026-12-23)

Superseded by [ADR 0012](0012-roll-chaining-and-crouch-movement.md): the pending buffer and the 7 f hold rule (item 3), `WAKE_PENDING_FRAMES` and `ROLL_HOLD_FRAMES` no longer exist; plain `u` / `d` / `f` / `b` act 1 f after the press; diagonal rolls and `Quick_Stand` were added (42 states now; this ADR added 13). The current input table is [movement.md](../systems/movement.md) section 20.1.
