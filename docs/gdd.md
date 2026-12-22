# Game Design Document

> Genre fixed: **2D fighting game**. Items marked (ASSUMED) are defaults — change them and tell Claude.

- **Working title:** TBD
- **Genre / perspective:** 2D versus fighter, side view, 1v1 (ASSUMED)
- **Pillars (ASSUMED):**
  1. Responsive — input-to-action latency minimal; fixed 60 Hz sim.
  2. Readable — frame data is exact and inspectable; no hidden mechanics.
  3. Deterministic — same inputs ⇒ same result. Enables replays, training mode, rollback netcode.
- **Core loop:** neutral → hit/block → combo/pressure → round win → best-of-3 match.
- **Modes (MVP → later):** local versus + training mode → vs CPU → online (rollback) → replays.
- **Target platforms:** macOS first (dev), then Windows/Linux. Keyboard + gamepad.
- **Rendering / library:** raylib via `vendor:raylib` (see ADR 0001).
- **Scope MVP:** 2 characters, 1 stage, 5 normals + 1 special each, block, hitstun, KO, round timer, training-mode hitbox display.

## Core mechanics (spec level; detail in `systems/`)
- **Time:** 60 FPS fixed step. All durations in frames.
- **Moves defined by frame data:** startup / active / recovery, hitboxes, hurtboxes, damage, hitstun, blockstun, hitstop, knockback, cancel rules. Data-driven (files in `assets/data/`).
- **Input:** direction + buttons per frame; input buffer; motion detection (QCF etc.) over history window.
- **States:** idle, walk, crouch, jump, attack, hitstun, blockstun, knockdown, KO.
- **Combat resolve order per frame:** input → state update → move/physics → collision (hit/hurt boxes) → damage/hitstop → round logic.

## Open questions
- Title, setting, art style (pixel sprites vs. 3D-on-2D)?
- Roster size and character archetypes?
- Meter/super system? Air dashes / double jump? (affects physics & state machine)
- Online play priority (affects how soon rollback must work)?
- Control scheme: 4-button or 6-button?
