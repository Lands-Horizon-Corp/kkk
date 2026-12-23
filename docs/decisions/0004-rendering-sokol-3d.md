# 0004. Rendering/platform: sokol (3D), supersedes 0001

- **Status:** accepted (user's stack plan, 2026-12-22)
- **Date:** 2026-12-22

## Context

The game is a **3D Tekken-style fighter**, not 2D. Needs 3D rendering, skeletal animation, shaders, low-latency audio, debug UI.

## Decision

| Layer | Choice |
|---|---|
| Window/input/gfx/timing | `sokol-odin` (`sokol_app`, `sokol_gfx`, `sokol_time`) — **external**, not in `vendor:`; must be cloned/built separately |
| Shaders | `sokol-shdc` → generated Odin bindings |
| Math | `core:math/linalg` |
| Models/anim | `vendor:cgltf` (.glb from Blender/Mixamo) |
| Textures | `vendor:stb/image` |
| Audio | `vendor:miniaudio` |
| HUD/text | `sokol_gl` + fontstash / `vendor:stb/truetype` |
| Debug/frame data | `odin-imgui` + `sokol_imgui` — **external** |
| Move data | `core:encoding/json` |
| Netcode (later) | `vendor:ENet` (needs `brew install enet`) + own rollback layer. `vendor:ggpo` is Windows-only (GGPO.lib) |

Rules: `src/sim` never imports render/audio/sokol. `src/render` reads sim state only. Sim runs at fixed 60 Hz via accumulator in the `sokol_app` frame callback; render interpolates with alpha.

## Consequences

- External deps (sokol-odin, shdc, odin-imgui) need a documented setup step (`docs/setup.md`, TODO) and pinned versions.
- Supersedes 0001 (raylib).
- 3D sim math raises the float-vs-fixed question → ADR 0005.
