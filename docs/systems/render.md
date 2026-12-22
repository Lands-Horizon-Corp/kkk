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
Floor disc + 1 m grid clipped to the arena circle + gold ring (`ARENA_RADIUS`); fighters = cylinder + two spheres (P1 blue, P2 red), yellow chest nub and ground arrow for facing, alpha shadow blob (stays on the ground under a jumping fighter). Crouch/Crouch_Block draw the body at `CROUCH_SCALE` (0.6) height, Rising at `RISING_SCALE` (0.8); Pre_Jump draws standing; Jump draws at sim `y`. Immediate-mode sokol_gl, default pipeline (depth test, blending), no shaders.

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

## F1 debug overlay
`render.Debug` (owned by `main.odin`, passed to `render.draw`): `show` (toggled by F1), raw `inputs` of the last tick shown as letters `UDLR1234` (`.` = off), and a scrolling log (`DEBUG_LOG_LEN` = 10) of state transitions `frame who from -> to`, filled by `render.debug_record(prev, cur, inputs)` which diffs each fighter's state every sim tick. Per fighter it also prints state/state_frame, `tap_dir/tap_timer`, `hold_age`, `down_held`, `prejump_len` (pj), `wr_grace_frames`, `side_dir`. Render/HUD only; the sim is untouched.

Phase 2 additions: per fighter a two-line input strip `P1 buf d=... b=...` = the last 16 frames of `input_hist` oldest -> newest as hex digits (dirs nibble U=1 D=2 L=4 R=8; buttons nibble B1..B4 = 1/2/4/8) plus `last cancel: <row name>` (from `sim.CANCEL_TABLE`); the transition log marks cancel-caused transitions with `CANCEL <row name>` (`Transition.cancel`, set by `debug_record` when `last_cancel` changed with a fresh entry).
