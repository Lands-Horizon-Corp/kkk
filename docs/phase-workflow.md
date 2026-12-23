# Phase workflow

How every roadmap phase (see [roadmap](roadmap.md)) is built. The loop is the same for all of them, so each
phase is predictable and nothing is called done on tests alone.

```text
1 Plan -> 2 Reuse audit -> 3 Code -> 4 Tests -> 5 Simulate -> 6 Feel check
                                         ^                        |
                                         +---- not smooth: back --+
                                                 smooth: 7 Close
```

A phase is **done** only when step 6 says smooth and step 7 is complete. Passing tests are necessary, not sufficient.

## 1. Plan

Output: a short plan written before any code (in the agent brief, and summarised in the phase ADR).

- **Goal**: one sentence from the roadmap phase, plus what is explicitly out of scope (name the phase that owns it).
- **Inputs**: the roadmap section, lock-in decisions, the relevant `docs/systems/` page, ADRs that constrain it, the
  Jin reference rows (`assets/moves/reference/jin_tk8.json`, filter by `phase_guess`).
- **Data model**: new `Move_Def` fields or tables, and why. Sim stays POD, fixed-size, no heap, `proc "contextless"`,
  rollback-safe. Anything structural gets an ADR (next free number in `docs/decisions/`).
- **Move list**: every move/state with numbers and a `source` tag (`Jin_TK8`, `Graybox`, `Placeholder`). Where the
  reference has no number, say so and mark it Placeholder.
- **Rules to prove**: the behaviours that must hold (for example "a buffered input never fires twice") written as
  test names before coding.
- **Risks**: which golden hashes may move, which earlier phases it touches, what is deferred.
- **Decisions needed from the user**: ask before building, not after. Locked decisions are not re-opened.

## 2. Identify what to reuse

Output: a list of existing pieces the phase will extend instead of duplicating.

- Search first: `docs/INDEX.md`, then grep. Do not read all of `src/`.
- Always check these before writing new code:
  - `src/sim/combat.odin` (`ATTACKS` command table, `Move_Def`, `frame_advantage`, `move_for_command`)
  - `src/sim/states_*.odin`, `STATE_TABLE`, `CANCEL_TABLE`, `GROUND_RULES`, `recover_free`, `enter_state`
  - `src/sim/input.odin` (`canonical_input`, 16-frame ring, buffers)
  - `src/anim/` (pose builders, `Blender`), `src/shots/preset.odin`
  - `tests/sim/script_helper`, `tests/combo/` (action families), `tools/framedata`, `tools/transitions`
- Reuse the Phase 1 to 3 pattern: data row, command lookup, handler, test category, sheet preset.
- Write down what is **new** versus **extended**. New abstractions need a reason in the ADR.

## 3. Code

- Delegate implementation to `odin-engineer`; the main session keeps the plan and the verification.
- Follow `.claude/skills/odin-conventions/SKILL.md`; build only through `python3 scripts/build.py` / `make`.
- Keep the diff small and in layers: data first, then sim behaviour, then render-side animation, then tools.
- Never change approved movement behaviour without per-frame proof. `enter_state` is the only writer of
  `Fighter.state`.
- No commit and no push until the user says so. Commits are authored as the user, with no Claude attribution.

## 4. Create tests

All tests live in `/tests` (never `src/`). Each phase adds a category (`p<N>`) to `scripts/test_cat.py` and the Makefile.

- **Frame data**: startup, active, recovery, block and hit advantage, counter-hit, against the data table.
- **Rules**: each rule from the plan, with the happy, sad, poison, zero, sync and chaos cases the project uses.
- **Defence parity**: every hit level against Guard, Crouch_Block and Back-turned.
- **Transitions**: new states in and out of every existing state (`make transitions`, `tests/combo` families,
  `trans2`). No LOST PRESS, PHANTOM, BLOCKS ATTACK, DEAD FRAME, FLICKER, STUCK or ASYMMETRY flags.
- **Determinism**: rollback inside the new state, P1/P2 mirror hash, `make fuzz`.
- **Golden hashes**: unchanged is the goal. If one moves, dump both trees frame by frame, name the first divergent
  tick and what differed. Never regenerate a hash without that proof.
- **Animation**: pose tests (planted foot, stride, bone length, strike tip at the hit volume, pose change per tick).

## 5. Simulate

Tests pass does not mean it looks or plays right. Run the headless simulator (ADR 0021):

- `make shots ARGS="--preset <name> --view side"` for each new move and each realistic sequence, then open the PNG
  sheets and **look at every one**. Record which sheets were viewed.
- `make sequences` for movement-to-attack and attack-to-movement chains (walk into jab, dash into d/f+1, block then
  punish, hit then walk away, string into backdash).
- Check: no pops between frames, feet planted when they should be, reach matches the hit volume, crouch and stand
  blends are smooth, the opponent reacts (stun pose, recoil), and the state timeline in the `.txt` sidecar matches
  the plan.
- The simulator is a software rasterizer, not the sokol window. State what it cannot judge: real-time feel,
  the Metal look, input hardware. The user judges those by playing.
- Optionally script a recorded input session (`.kkkrec`, F6 / F7 in game) so the same play can be replayed.

## 6. Feel check and iterate

The loop that decides done:

1. Compare simulation against the plan and the Tekken 8 reference: startup, block and hit advantage, string timing,
   transitions out of the move.
2. If anything feels wrong (snap, stiff pose, dead frames, move that cannot be cancelled when it should be,
   input that gets lost, tracking that looks off) even though tests pass:
   - Name the exact symptom and the frame it happens on.
   - Add a **failing test or metric** that captures it (so it stays fixed), then fix the code.
   - Re-run steps 4 and 5. Repeat until the sheets are smooth.
3. The user plays the build and reports. Their feel report outranks green tests: reproduce it in a script, add a
   test, fix, simulate again.
4. Stop only when both the numbers and the sheets are right and the user has no open feel issue.

## 7. Close the phase

- `make check`, `make test`, `make test-cat CAT=p<N>`, `make fuzz`, `make smoke`, `make framedata` (0 FAIL),
  `make transitions`, `make lint` (0 issues; `make lint-fix` first).
- Docs: phase ADR, the affected `docs/systems/` pages, roadmap "where we are", `docs/INDEX.md`, the Jin reference
  JSON flags (implemented / tested), and a dated `docs/journal.md` entry.
- Report: exact results, golden hash old and new with proof, deviations from the reference numbers, sheets viewed,
  what could not be judged, known gaps and what is deferred to which phase.
- The user says "push". Then commit as the user, scan staged files for secrets and binaries, push, and confirm
  the local branch matches `origin/main`.

## Quick checklist

| Step | Done when |
| --- | --- |
| Plan | goal, scope, data model, move list, rules, risks, decisions written |
| Reuse | list of extended pieces and of genuinely new ones |
| Code | builds, small layered diff, nothing committed |
| Tests | category `p<N>` green, transitions clean, hashes proven |
| Simulate | every new sheet viewed, sequences run, limits stated |
| Feel | no open symptom; user playtest has no complaint |
| Close | all `make` gates green, docs and journal updated, user said push |
