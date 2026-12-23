# System: render

- **Package:** `src/render` (`render.odin`) draws; `src/anim` (`pose.odin`, `blend.odin`, `states.odin`, `states_crouch.odin`, `states_wake.odin`; `testing.odin` = test support only) computes the humanoid pose; loop/input wiring in `src/main.odin`; the anim and pace tests are in `tests/anim` and `tests/pace` ([tests.md](tests.md))
- **Status:** in progress (graybox, movement slice)
- **Owner doc updated:** 2026-12-23

## Purpose

Draws the sim state as a graybox 3D scene and a text HUD. Read-only on `sim.Game_State`. The only package where floats are allowed.

## Public API

- `setup()` — `sg`/`sgl`/`sdtx` setup (sample count from `sapp`); call from sokol init.
- `draw(state, prev: ^sim.Game_State, alpha: f32, dbg: ^Debug)` — whole frame (`alpha` is forced to 1 when `dbg.low_latency`): begin pass, scene, HUD, end pass, commit.
- `reset_camera()` — snap the camera on the next draw. `main.reset_interp()` (prev = game, acc = 0, reset_camera) is the hook for round reset / future side swap; call it whenever the sim state is discontinuous.
- `shutdown()`

## Data

- Package-level `cam` (smoothed right vector, distance) and `fps_smooth`: render-only state, never fed back into sim.
- Fixed -> f32 as `raw / 65536`. Positions and `y` are lerped prev -> current by `alpha`; camera facing is lerped but guarded (near-zero/flipped lerp falls back to the current face).

## Scene

Floor disc + 1 m grid clipped to the arena circle + gold ring (`ARENA_RADIUS`); fighters = procedural humanoid rig (below; P1 blue, P2 red; F3 = old cylinder + two spheres), yellow ground arrow for facing, alpha shadow blob (stays on the ground under a jumping fighter). Crouch/Crouch_Block draw the body at `CROUCH_SCALE` (0.6) height, Rising at `RISING_SCALE` (0.8); Pre_Jump draws standing; Jump draws at sim `y`. Immediate-mode sokol_gl, default pipeline (depth test, blending), no shaders.

- ADR 0014 states: poses `bt_neutral_spec` (relaxed, hands low), `fwd_gait_spec` for `Bt_Walk_Away`, `bt_turn_spec` (shoulders lead, the figure itself turns with the sim facing), `crouch_spec` for `Bt_Crouch`, `landing_spec` (knees absorb 4 f); F5 labels `BACK TURNED (cannot guard)`, `BACK TURNED walk away (f)`, `BACK TURNED turning (b)`, `BACK TURNED crouch (d)`, `LANDING`; the capsule fallback ducks `Bt_Crouch` like the other crouches.

## Camera

- Sim (x,z) maps to render (x, y, -z) (mirror) so sim "+z into screen" is a normal right-handed GL view with +x on the right.
- Right axis = the line P1 -> P2 (smoothed; ADR 0011: `face` no longer tracks the opponent, so the camera follows the line between the fighters); into-screen = perp(right). Eye = midpoint - fwd*dist + height; looks at midpoint at y=0.9. 45 deg vertical FOV.
- `dist = clamp(4.5 + 0.9*separation, 6, 15)`, eye height `1.6 + 0.22*dist`. Right vector and dist are exponentially smoothed (`CAM_SMOOTH`=10/s).

## Combat visuals (read-only)

Per-fighter last result flash (`HIT HIGH` / `BLOCKED MID` / `WHIFF LOW`, `FLASH_FRAMES` 45), state tints (white = Hit_Stun, cyan = Block_Stun, yellow = Attack). No health bars, damage numbers or K.O. banner (removed 2026-12-22: blocking-only scope). F1 draws wireframes: hurt volumes (green, light blue while guarding) and live hit volumes (red), from `sim.hurt_volume` / `sim.attack_volume` (latest sim state, not interpolated), plus per-fighter combat stats. None of it changes gameplay. Not visually verified yet (no screenshots from the agent).

## HUD (sokol_debugtext)

Frame number, `state_hash` hex, FPS, distance, per fighter: state, state_frame, pos, y, controls hint (Up jump, Down crouch, 2x Up/Down sidestep, hold = sidewalk, F1/F2) and the active view mode line.

## Render mode and latency (F2)

- `Debug.low_latency` (default **true**, set in `init_cb`; `F2` toggles): LOW LATENCY draws fighters from the latest sim state (alpha = 1, no prev/current blend). SMOOTH lerps prev -> current by `acc / SIM_DT` and is up to one tick (16.7 ms) behind. Camera smoothing is unchanged in both modes (not gameplay). HUD shows the active mode.
- Honest budget: input event -> sampled at the next sim tick (0..1 tick, avg 8 ms) -> `sim.step` (~1 us) -> draw in the same frame (LOW LATENCY) -> display scanout (about 1 frame at 60 Hz). Worst case ~2 frames (33 ms) at 60 Hz; SMOOTH adds up to 1 tick.
- `sapp.run` desc sets no `swap_interval`: the sokol default is 1 (vsync; on Metal `displaySyncEnabled` stays true unless `disable_display_sync`). Left unchanged. On a 120/144 Hz display about half the frames run 0 ticks (visible in the pacing readout; harmless).

## Pacing readout (F1)

`src/pace` (pure, tested): `main.frame_cb` calls `pace.record(&dbg.pace, dt, ticks, was_clamped)` once per render frame. The F1 overlay prints last frame dt (ms), max dt over the last 120 frames, ticks run this frame, count of 0-tick and multi-tick frames in the last 120 (judder), and the total number of clamped-dt events (raw dt > `MAX_FRAME_DT` 0.1 s). `F1` itself is wired in `event_cb` (it was documented before but never bound). No sim state is touched.

## Main loop (src/main.odin)

60 Hz accumulator, dt clamped to 0.1 s, input latched per tick. Keys: P1 WASD + U/I/J/K, P2 arrows + numpad 7/8/4/5; F1-F5 and the number-row debug keys as in README. `-frames=N` quits after N frames. See architecture.md.

## Gotchas / TODO

- Not visually verified headless (screencapture unavailable in the agent shell); first play should confirm P1 is on screen-left and Up moves away from the camera.
- No pause/slow-mo, no hitbox/pushbox debug draw yet, no state-based fighter tint.
- Sub-tick double taps (two presses inside one sim tick) can merge into one latched press; sphere trig is recomputed per frame, fine for now.
- `main.report_leaks` resets the context allocator to the default before destroying the tracking allocator.
- Run: `python3 scripts/build.py run src`; smoke: `python3 scripts/build.py run src -- -frames=180`.

## F1 debug overlay

`render.Debug` (owned by `main.odin`, passed to `render.draw`): `show` (toggled by F1), raw `inputs` of the last tick shown as letters `UDLR1234` (`.` = off), and a scrolling log (`DEBUG_LOG_LEN` = 10) of state transitions `frame who from -> to`, filled by `render.debug_record(prev, cur, inputs)` which diffs each fighter's state every sim tick. Per fighter it also prints state/state_frame, `tap_dir/tap_timer`, `hold_age`, `down_held`, `prejump_len` (pj), `wr_grace_frames`, `side_dir`. Render/HUD only; the sim is untouched.

Phase 2 additions: per fighter a two-line input strip `P1 buf d=... b=...` = the last 16 frames of `input_hist` oldest -> newest as hex digits (dirs nibble U=1 D=2 L=4 R=8; buttons nibble B1..B4 = 1/2/4/8) plus `last cancel: <row name>` (from `sim.CANCEL_TABLE`); the transition log marks cancel-caused transitions with `CANCEL <row name>` (`Transition.cancel`, set by `debug_record` when `last_cancel` changed with a fresh entry).

## Humanoid rig (`src/anim`, ADR 0008)

- `anim.pose_for(f: ^sim.Fighter, who) -> Pose`: world-space (sim axes) joints pelvis, chest, neck, head, shoulders, elbows, hands, hips, knees, feet (L/R) plus `planted[L/R]` (foot in ground contact), `striking[Hand_L/Hand_R/Foot_L/Foot_R]` (= `sim.attack_active`), `phase` (stride phase, cycles) and `gait`. A PURE function of the fighter fields: no clock, no previous pose. `who` only orients the shared sidestep tangent (`face` already points at the opponent).
- Bones (m): pelvis-chest 0.56, chest-neck 0.12, neck-head 0.14 (head radius 0.11), shoulder offset 0.20 each side, hip offset 0.10 each side, upper arm 0.31, forearm 0.29, thigh 0.45, shin 0.45. Standing: pelvis 0.88 m, head top about 1.8 m (hurt height 1.8); crouch head top about 1.11 m (hurt 1.0; 1.18 before ADR 0020). Foot joint (ankle) 0.045 m above the floor when planted.
- Solver: torso by lean angles, arms / legs by two-bone IK (pole = knee forward, elbow down / out); out-of-reach targets are clamped, bone lengths never change. Tests (`make test`; 46 in `tests/anim` in all, 16 of them the ADR 0020 movement audit `test_move_*`, incl. the knockdown, wakeup and crouch-movement poses below) check lengths over 5000 random and all enum states, NaN-free poisoned fields, P1/P2 mirror, alternating feet with the right stride, no planted-foot slide, IK reach, strike tip vs `sim.attack_volume`, purity, one pose per state (the switch in `build_spec` has no `default`, so a new `Fighter_State` is a compile error).
- Gaits: Walk_F stride 1.2 m / duty 0.6, Walk_B 0.9, Dash_F and Run 2.0 m / duty 0.45 (flight phase; Run continues the dash phase), Sidestep / Sidewalk 0.7 m cross-step. Phase = sim speed x `state_frame` / stride. Per-state descriptions: movement.md section 18.
- Attacks: windup (chamber), snap, hold over the active frames, pull back over recovery; the tip goes to (`reach` forward, middle of the level band). The body slide-steps (`ATK_LOOKS`: lunge / drop / lean / twist) so a 0.6 m arm or 0.9 m leg can reach a 0.95 to 1.1 m volume. From a crouch (d+ moves, ADR 0025) the feet stay planted and only the hips shift; `b+3` / `b+4` lean the torso back 0.55 rad (back-sway).
- Draw: bones are 8-sided prisms, joints / hands / feet spheres; left limbs darker than right, striking limb yellow, nose sphere = facing; the state tint (hit white, block cyan, attack yellow) applies to the body colour. SMOOTH mode only translates the finished pose by the lerp offset. The renderer gets the pose from `anim.blend_pose` (below), not from `pose_for` directly.
- Keys: `F3` capsule bodies <-> rig (`Debug.capsules`, default rig), `F4` foot trail (`Debug.trail`, default off): `render.Trail` ring of the last 60 sim ticks of each foot (pale dot = planted), pushed when `state.frame` changes; render-only. F1 overlay per fighter: `feet: L planted/air R planted/air  stride phase 0.xx  striking: L-hand R-hand L-foot R-foot`.
- Knockdown poses (ADR 0009, `src/anim/states.odin`): `Spec.tilt` rotates the whole torso chain about the left axis (+pi/2 = head forward and horizontal). `lying_spec(head, face_up)`: pelvis 0.12 m, head toward (+1) or away (-1) from the opponent, feet the other way, straight legs; face up = arms splayed at the sides, face down = arms thrown out past the head (FU poses and FD poses are aliased per head direction: FUFA/FUFT differ only by head direction, as do FDFA/FDFT). `Air_Hit` = flailing limbs lerped into the lying pose over the arc (rides on `y`), `Kd_Bounce` = squash + rebound of the lying pose (pelvis 0.10-0.20 m), grounded = flat, `Wake_Stand` = lerp lying -> standing over 16 f. Orientation comes from the grounded state itself, or `kd_orient` in `Air_Hit` / `Kd_Bounce` / `Wake_Stand`. Capsule fallback (F3) squashes the body to 0.25 while down.
- F1 / keys: number row `1` reset (also clears trail and transition log, `render.reset_effects`), `2` reset + target falls forward, `3` reset + target falls backward; target P1, Shift = P2 (`Debug.shift`, set from the key event modifiers); the F1 overlay lists the keys, the target and `knockdown: <state> -> <orientation>` per fighter; the F1 hurt wireframe is 0.3 m tall while a fighter is down.
- Limits: see "Movement audit" below (blend limits, wall slide, crouch punches keep the standing sim hurt cylinder); not visually verified by the agent (no window).

## Crouch movement poses (ADR 0012)

- `src/anim/states_crouch.odin`: `Crouch_Walk` = the crouch with a low alternating shuffle (`CROUCH_WALK_GAIT`, planted foot slides back at exactly `CROUCH_WALK_SPEED`), `Crouch_Dash` = a small slide-step (front foot reaches 0.22 m, back foot trails 0.14 m, nothing planted mid-slide) that starts and ends in the squat (`crouch_spec`, ADR 0025: both feet planted wide, no knee on the floor). F5 labels: `CROUCH WALK (d/f)`, `CROUCH DASH (f,n,d,d/f)`. The capsule fallback draws both at the crouch height. Chained rolls restart the somersault (state_frame 0). Tests: 3 in `tests/anim/anim_test.odin`. Not seen on screen (no window in the build session).

## Wakeup poses, state label and F5 (ADR 0010)

- `src/anim/states_wake.odin`: poses for `Wake_Stand` (lying -> kneel -> stand, head height only rises; from a crouch after a roll), `Wake_Crouch`, `Roll_F` / `Roll_B` / `Roll_FL` / `Roll_FR` (the diagonals reuse the somersault with a half-strength lean toward the side they travel, label "DIAGONAL ROLL forward-background / forward-foreground") and `Quick_Back_Roll` (tucked ball, one 360 degree somersault about the lateral axis, `Spec.roll` / `Spec.tilt`), `Side_Roll_*` / `Tech_Roll_*` (one turn about the forward axis toward the roll side), `Wake_Backdash` (kip-up then the backdash hop), `Wake_Low_Kick` / `Toe_Kick` (seated sweep / tap), `Wake_Mid_Kick`, `Spring_Kick` (handspring): striking foot reaches the hit-volume centre on every active frame (`test_anim_wake_attack_tip_matches_sim_hit_volume`).
- On-screen label (`draw_labels` in `render.odin`): the head is projected to a text cell with the same eye / look / FOV as the scene; two lines above each fighter: `P1 <Fighter_State> t=<frame>` (fighter colour) and `anim.state_note(f)` (short text such as "ROLL forward", "TECH ROLL background"). `F5` toggles it (`Debug.labels`, default ON).
- F1 overlay: keys line (1-5), knockdown line per fighter with the orientation, and `P<n> last wake input @frame: from -> to d=... b=...` (the 16-frame input ring of the tick the fighter left a lying / bounce state, `Debug.wake`).
- The rig draws along `face`; since ADR 0011 an idle fighter keeps its facing while the opponent orbits, so it visibly looks away from it.

## Movement audit (ADR 0020, 2026-12-23)

The user reported that the movement animation "does not look right" (areas: walk / dash / run / backdash, sidestep / sidewalk, crouch / jump / landing, back-turned / guard / wall slide, crouch punches). With no window, the rig was audited headless: `tests/anim/move_harness.odin` drives the real sim with scripted inputs and records the pose of P1 every tick; `tests/anim/move_test.odin` turns the measurements into guards.

**What changed (render side only, `src/sim` untouched):**

- `anim.blend_pose(b: ^Blender, f, who, frame) -> Pose` (`src/anim/blend.odin`). `pose_for` is still the pure pose; the Blender is render state (`render.blenders`, reset by `reset_effects`, never in `Game_State`, never hashed) keyed by `Game_State.frame` (a second call for the same frame returns the cached pose; a rewound counter or a gap above `BLEND_MAX_GAP` = 8 restarts it). It adds:
  1. **State-change ease**: when `state`, the move row (`atk`) or a restarted `state_frame` changes, the new spec is lerped from the last drawn spec (so bone lengths stay exact) over `n` sim frames, weight `0.5 * (x + smoothstep(x))`, `x = (state_frame + 1) / (n + 1)`. `n` = 4 by default and into crouch / crouch block / crouch walk / crouch dash / back-turned crouch, 3 into Pre_Jump / Jump, 2 into Landing / Block_Stun / Backdash / Rising (0 when Rising starts from a crouch: it already starts from the crouch pose), and into an Attack `clamp(startup - 2, 0, 4)`, so the blend is over one frame before the first active frame and the striking limb is exactly at the hit volume on every live frame (tested for all move rows from stand, walk and crouch, and for the four string links). Excluded in and out: Hit_Stun, Air_Hit, Kd_Bounce, the four grounded states, every wake / roll / tech state (the impact or the authored fall is the animation). Foot `planted` is true during a blend only if both ends agree on the foot position.
  2. **Gait phase from measured travel**: for Walk_F / Walk_B / Sidestep / Sidewalk / Dash_F / Run / Crouch_Walk / Bt_Walk_Away the phase advances with the summed per-tick body motion ALONG the gait axis (facing; left axis for the side gaits), not with `speed * state_frame`. Dash_F -> Run keeps the travel (one stride). Walking into the pushbox stops the legs; the sidewalk ease-out and a wall slide keep the planted foot fixed along the axis.
- Pose fixes (pure `pose_for` poses): the gait entry ramps (3 to 5 f) were removed (the Blender eases the entry); Backdash feet never flagged planted and skim 4 cm (the body glides back every frame); Bt_Turn feet not planted while turning; the attack slide-step flags the feet planted only on frames where the body is not travelling; crouch pelvis 0.33 m (was 0.40, head top over the hurt cylinder 0.11 m, was 0.18); jump tuck builds over 6 f and the rising / falling arm change is eased through the apex (the hard flip moved the elbow 0.173 m in one frame).
- **Crouch punches**: the move row's `dir` (D, DB = fully ducked; DF = 55 percent ducked) starts the attack pose from the crouch pose (`attack_duck`), keeps the body low through the move and puts the strike in the lower half of the Mid band (0.74 m), still inside it and at the hit volume centre. d+1 / d/b+2: pelvis 0.35 to 0.40 m, head centre at most 1.07 m after the ease-in; d/f+1 / d/f+2 pelvis 0.42 to 0.62 m. NOTE: the sim keeps the STANDING hurt cylinder (1.8 m) during every Attack (`is_crouched` has no Attack case), so a ducked-looking punch is still hit high by a High. That is a sim rule, not changed here.

**Measured (real sim, scripted; before = pure pose, after = through the Blender; joint = largest single-joint change in one tick in the fighter's frame, pelvis = height change in one tick):**

| Transition | Before | After |
| --- | --- | --- |
| Neutral -> Crouch (head / pelvis) | 0.82 m / 0.48 m, lean 0.62 rad in 1 tick | 0.22 m / 0.14 m, lean 0.16 rad per tick over 5 ticks |
| Walk_F start (foot) | 0.36 m | 0.10 m |
| Walk_F / Walk_B stop (foot) | 0.345 / 0.264 m, pelvis 0.095 | no tick above 0.12 m (the walk's own swing foot is 0.10) |
| Dash stop (pelvis, lean) | 0.162 m, 0.24 rad | pelvis below 0.06 m, lean below 0.35 rad (not flagged by the audit) |
| Run stop (hand) | 0.43 m, lean 0.28 | below 0.12 m (not flagged); the run's own swing foot peaks at 0.21 m per tick |
| Run -> Guard (hand) | 0.48 m, pelvis 0.161 | hand 0.13 m, pelvis 0.04 m |
| Pre_Jump -> Jump (hand / pelvis) | 0.58 m / 0.27 m | 0.19 m / 0.08 m |
| Jump -> Landing (pelvis) | 0.19 m | about 0.07 m per tick |
| Attack from crouch, entry (largest joint / pelvis) | head 0.82 m / 0.48 m | hand 0.08 m / 0.05 m |
| Planted foot slide, Walk_F entry | 0.108 m per tick | 0 (flag false during the ease) |
| Planted foot slide, Dash_F entry | 0.222 m per tick | 0 |
| Planted foot slide, Backdash | 0.091 m per tick | not planted |
| Planted foot slide, attack slide-step | 0.180 m per tick | 0 (flag only where the body stands) |
| Planted foot slide, Bt_Turn | 0.064 m per tick | not planted |
| Planted foot slide, Sidewalk (ease-out) | 0.025 m per tick | 0.000 |
| Planted foot slide, wall slide | 0.034 m per tick | 0.019 m per tick (the sideways part of the slide cannot be shown by the legs) |
| Steady gait planted foot slide (all gaits) | 0.000 | 0.000 |

Guards in `tests/anim/move_test.odin`: `CONT_JOINT` 0.30 m, `CONT_PELVIS` 0.15 m, `CONT_LEAN` 0.30 rad for every tick of every scripted sequence (Attack strike motion and the Hit_Stun impact excluded), attack entry / exit 0.15 m / 0.12 m / 0.15 rad, planted slide 0.012 m per tick (0.022 on the wall, 0.02 in Rising), steady gait 0.004 m, strike tip within 0.05 m of the sim volume centre and inside its band.

**Not verified (no window):** whether it looks like Tekken 8. Things to watch: walk and run stops, the 5 tick crouch drop (the sim hurt box drops in one frame, the figure follows in 5), the jump takeoff arms, the landing dip, d+1 / d/b+2 posture (body low, hit volume standing), guard transitions, feet on the wall.
