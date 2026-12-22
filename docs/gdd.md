# Game Design Document

> **3D Tekken-style fighter** (updated 2026-12-22 from the user's stack plan). Items marked (ASSUMED) are defaults.

- **Working title:** TBD
- **Genre / perspective:** 3D versus fighter, 1v1, dynamic midpoint camera, sidestep (radial/tangent) movement
- **Full roster, controls, moveset template:** see [README.md](../README.md) (source of truth for those)
- **Setting:** Filipino historical roster — e.g. Rizal (cane moves), Aguinaldo; stage: Luneta
- **Pillars (ASSUMED):** Responsive (fixed 60 Hz), Readable (exact frame data, hitbox viewer), Deterministic (replays, rollback later)
- **Controls:** 4 buttons — LP, RP, LK, RK (`1,2,3,4`) + direction; 16-frame input buffer; taps/holds/double-taps/chords
- **Defaults — keyboard:** P1 WASD + U/I/J/K; P2 arrows + Numpad 7/8/4/5. Gamepad: Square/X=1, Triangle/Y=2, Cross/A=3, Circle/B=4.
- **Rendering stack:** sokol (ADR 0004)
- **Platforms:** macOS dev first; Windows/Linux later
- **Modes (MVP → later):** local versus + training (hitbox/frame-data overlay) → vs CPU → online rollback → replays
- **Moveset & combat rules:** [systems/moveset.md](systems/moveset.md)
- **Moves:** data-driven JSON per character (`assets/moves/rizal.json`, ...), loaded at startup
- **Fighter states (initial):** NEUTRAL, CROUCH, RISING, AIRBORNE, ATTACK, HITSTUN, BLOCKSTUN (+ RUN, SS/WS later)
- **Combat features planned:** hit/hurtbox overlap, hitstop, counter-hit, crush, juggle scaling

## Build order

1. Graybox: two capsules, flat grid, midpoint camera, walk fwd/back, sidestep, dash, backdash
2. Input buffer + FSM
3. JSON moves + hitboxes drawn as wireframe spheres + ImGui; verify `1, 2, 4`, `d/f+2` launch
4. `.glb` models via cgltf + miniaudio hit sounds

## Core mechanics (spec level; detail in `systems/`)

- **Time:** 60 FPS fixed step. All durations in frames.
- **Moves defined by frame data:** startup / active / recovery, hitboxes, hurtboxes, damage, hitstun, blockstun, hitstop, knockback, cancel rules. Data-driven (files in `assets/data/`).
- **Input:** direction + buttons per frame; input buffer; motion detection (QCF etc.) over history window.
- **States:** idle, walk, crouch, jump, attack, hitstun, blockstun, knockdown, KO.
- **Combat resolve order per frame:** input → state update → move/physics → collision (hit/hurt boxes) → damage/hitstop → round logic.

## Open questions

- Title: working title "KKK"; archetypes per roster entry still open
- Meter/super, rage-style mechanics, wall/ring-out?
