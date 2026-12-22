# Journal (newest first)

## 2026-12-22 (graybox)
- Built the graybox: `src/sim` (fixed-point movement: walk, crouch, jump w/ 6f pre-jump, double-tap sidestep, hold sidewalk, dash/backdash/run, pushbox, arena), `src/render` (sokol_gl capsules, grid, midpoint camera, debugtext HUD), `src/main.odin` (60 Hz accumulator, WASD/arrows, `-frames=N`). 21 sim tests; golden hash `0xd8aaadd338e18a2a`.
- Reviewed by code-reviewer; fixed SOCD phantom edges, sidewalk pickup, input masking, state_frame cap, leak reporting, version check. Added Makefile + `.odin-version` pin.
- Specs saved: README, `systems/moveset.md`, `systems/movement.md` (cancel chains = Phase 2).
- NOT yet verified visually (agents cannot screenshot): camera feel, pre-jump window (6f tight; consider 8-10), shadow blend, HUD size on retina.
- Next: user play-test (`make run`), tune; then input ring buffer + cancel table, hit/hurt boxes.

## 2026-12-22 (design)
- Saved README.md (concept, roster, controls) and `docs/systems/moveset.md` (universal moveset, combat rules, archetypes) from user specs. 8 open spec questions listed in moveset.md.

## 2026-12-22 (decision)
- User: get everything working on macOS first; Linux/Windows later.

## 2026-12-22 (session 3b)
- Made setup cross-platform: Python `scripts/{common,setup_deps,build,shaders}.py` (mac Metal / Linux GL / Windows D3D11), `tools/smoke` stack test, CI matrix. Mac verified; Linux/Windows unverified until CI/real run.

## 2026-12-22 (session 3)
- Adopted user's 3D Tekken-style sokol stack (ADR 0004; supersedes raylib). ADR 0005 accepted: fixed-point sim (cross-platform online).
- Installed deps in `third_party/` (sokol-odin, sokol-shdc, dcimgui, enet); scripts/setup_deps.sh pins them; smoke test passed. ggpo vendor is Windows-only.
- Next: build graybox (step 1) — `src/sim` fixed-point vec3 + capsules, sokol window, midpoint camera.

## 2026-12-22 (session 2, later)
- Removed all Odin code (`src/sim`, `src/game`) on request — not wanted yet. Docs/ADRs kept; `docs/systems/sim.md` is now design-only. `src/` is empty.

## 2026-12-22 (session 2)
- Installed Odin (dev-2026-12, Homebrew). Filled GDD (fighting game, assumptions flagged). ADRs 0001 raylib, 0002 deterministic POD sim, 0003 memory.
- Built `src/sim` via odin-engineer: fixed-point, input, fighter movement, RNG, state_hash, 8 tests incl. golden hash. Reviewed by code-reviewer; fixed rounding/saturation, layout asserts, state_frame convention.
- Setup fixes: `-no-entry-point` for library pkgs, contextless/no-padding rules in odin-conventions.
- Next: pushbox + attack state/frame data; `src/render` with raylib and 60 Hz accumulator loop (apply ADR 0003 arenas/tracking allocator); input mapping.

## 2026-12-22
- Project scaffolded: CLAUDE.md, agents, skills, docs/ knowledge base.
- Next: pick rendering lib, write first ADR, create `src/game` entry.
