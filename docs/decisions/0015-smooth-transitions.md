# 0015. Smooth, fast, compatible transitions (audit tool, one recovery helper, buffered recovery rows)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The last non-attack movement item (user, 2026-12-23: all movement state transitions smooth, fast, compatible with the other states). Spec history: [movement.md](../systems/movement.md) section 23; rules as built: section 21. An audit of the real sim (`tools/transitions`, every state x every input class, P1 and P2) found one dead frame (`Run > Neutral > Attack`) and many dropped taps in the recovery states (Landing, Guard, Backdash, Dash_F, Rising), a 33 f held-Up hop cycle and two end-of-recovery helpers that behaved differently.

## Decision

1. **Audit tool.** `tools/transitions` (`make transitions`, `scripts/transitions.py`) drives the real sim and generates [transitions.md](../systems/transitions.md) plus the summary block in movement.md 21.6. Flags: DEAD FRAME, FLICKER, STUCK, ASYMMETRY.
2. **One end-of-recovery helper:** `recover_free(f, c, jump, landing)`; `recover_held` is deleted. `d` held enters Crouch at once after every wake move (only Landing did before); `f` no longer shortcuts to Walk_F.
3. **18 buffered recovery rows** appended to `CANCEL_TABLE` (`LEGACY_ROWS` = 31 before them): Landing and Guard (from `GUARD_CANCEL_FRAME` 4) take `u` / `d` Sidestep, `f,f`, `b,b`, the crouch motion and a fresh `u`; Backdash, Dash_F and Rising take the taps that were lost. They share the 6 f cancel buffer; `consume_inputs` keeps a tap from firing twice. The wake / knockdown chain rows were NOT added (ADR 0010 lockout).
4. **Held Up cancels Landing** from frame `LANDING_REJUMP_FROM` 1 when there is no fresh edge (hop cycle 30 f instead of 33 f; a fresh `u` is a buffered normal hop, `u,u` is a Sidestep).
5. **Run release** runs the Neutral ground rules the same step (fixes the only audit flag).
6. **Kept lockouts, each documented:** Attack and the stuns, the knockdown / wake / roll chain, `Bt_Turn`, `Pre_Jump` / `Jump`.
7. Documented quirk kept: an `f` press on Crouch_Dash frames 6-10 pairs with the dash's own `d/f` and becomes Dash_F.
8. No layout change, no new hashed field. Four `#config` ablation switches (`SMOOTH_ROWS`, `SMOOTH_REJUMP`, `SMOOTH_RUN`, `SMOOTH_RECOVER`, default true) exist for the proof below.

## Consequences

- **Golden hashes:** `GOLDEN_HASH_900` 0xa63d89b1e7e53c36 -> 0x2fc70488ac676a43 and `GOLDEN_COMBAT_HASH` 0xad52c211375a9899 -> 0xa35a5d944d497e4f; `GOLDEN_KBD_HASH` 0x6626591fe40ec77 unchanged. Proof: a temporary dump test wrote every frame and field of the three golden scripts for the pre-change tree and the new tree. With all four switches off the dumps are identical on every frame; `SMOOTH_ROWS` alone first diverges at frame 340 (g900, P2 in Guard frame 4 plus a buffered `u` gives Pre_Jump) and frame 25 (combat script); `SMOOTH_REJUMP` alone at frame 454 and 399; `SMOOTH_RUN` and `SMOOTH_RECOVER` alone are identical on the golden scripts (they are proven by the `trans` tests, which fail with the switch off); the KBD script is identical with everything on.
- Tests: +21 (category `trans`), 434 sim; edited with reasons: hop cycle 33 -> 30 and the re-jump gap, the sad Guard lockout test (the buffered `f,f` now fires on the Guard cancel frame), the chaos orbit test of `bt` (fuzz outcome seed-sensitive), the generic cancel-row harness accepts the `(buf)` rows.
- `make framedata` verifies the `Back_Hold` rows (0 FAIL).
- Behaviour changes to confirm: movement.md 21.4.
- Not built: buffered attacks out of Guard / Rising, cancellable wake chain, any attack change.
