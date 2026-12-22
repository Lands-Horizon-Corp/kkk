# System: render

- **Package:** `src/render` (`render.odin`); loop/input wiring in `src/main.odin`
- **Status:** in progress (graybox, movement slice)
- **Owner doc updated:** 2026-12-22

## Purpose
Draws the sim state as a graybox 3D scene and a text HUD. Read-only on `sim.Game_State`. The only package where floats are allowed.

## Public API
- `setup()` — `sg`/`sgl`/`sdtx` setup (sample count from `sapp`); call from sokol init.
- `draw(state, prev: ^sim.Game_State, alpha: f32)` — whole frame: begin pass, scene, HUD, end pass, commit.
- `reset_camera()` — snap the camera on the next draw. `main.reset_interp()` (prev = game, acc = 0, reset_camera) is the hook for round reset / future side swap; call it whenever the sim state is discontinuous.
- `shutdown()`

## Data
- Package-level `cam` (smoothed right vector, distance) and `fps_smooth`: render-only state, never fed back into sim.
- Fixed -> f32 as `raw / 65536`. Positions and `y` are lerped prev -> current by `alpha`; camera facing is lerped but guarded (near-zero/flipped lerp falls back to the current face).

## Scene
Floor disc + 1 m grid clipped to the arena circle + gold ring (`ARENA_RADIUS`); fighters = cylinder + two spheres (P1 blue, P2 red), yellow chest nub and ground arrow for facing, alpha shadow blob (stays on the ground under a jumping fighter). Crouch/Pre_Jump draw the body at `CROUCH_SCALE` (0.6) height; Jump draws at sim `y`. Immediate-mode sokol_gl, default pipeline (depth test, blending), no shaders.

## Camera
- Sim (x,z) maps to render (x, y, -z) (mirror) so sim "+z into screen" is a normal right-handed GL view with +x on the right.
- Right axis = P1.face; into-screen = perp(P1.face) (ADR/sim convention). Eye = midpoint - fwd*dist + height; looks at midpoint at y=0.9. 45 deg vertical FOV.
- `dist = clamp(4.5 + 0.9*separation, 6, 15)`, eye height `1.6 + 0.22*dist`. Right vector and dist are exponentially smoothed (`CAM_SMOOTH`=10/s).

## HUD (sokol_debugtext)
Frame number, `state_hash` hex, FPS, distance, per fighter: state, state_frame, pos, hp; y, controls hint (Up jump, Down crouch, 2x Up/Down sidestep, hold = sidewalk).

## Main loop (src/main.odin)
60 Hz accumulator, dt clamped to 0.1 s, input latched per tick. Keys: P1 WASD + U/I/J/K, P2 arrows + numpad 7/8/4/5. `-frames=N` quits after N frames. See architecture.md.

## Gotchas / TODO
- Not visually verified headless (screencapture unavailable in the agent shell); first play should confirm P1 is on screen-left and Up moves away from the camera.
- No pause/slow-mo, no hitbox/pushbox debug draw yet, no state-based fighter tint.
- Sub-tick double taps (two presses inside one sim tick) can merge into one latched press; sphere trig is recomputed per frame, fine for now.
- `main.report_leaks` resets the context allocator to the default before destroying the tracking allocator.
- Run: `python3 scripts/build.py run src`; smoke: `python3 scripts/build.py run src -- -frames=180`.
