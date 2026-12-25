# Headless screenshots (`src/shots`, `tools/shots`)

Script in, PNG out, no window and no GPU (ADR 0021). It runs the real sim from input scripts and draws the rig poses with a software rasterizer, so a motion can be reviewed as a filmstrip by anyone who can read an image. It is NOT the sokol renderer (no lighting, orthographic camera, different framing): it shows the pose data, not the look of the game.

## Usage

```text
make shots ARGS="--preset walk_f --every 4 --count 12 --view side"
python3 scripts/build.py build tools/shots && ./bin/shots --preset jump          # faster for many sheets
shots [script.kkkrec] [--preset NAME] [--p1 "SCRIPT"] [--p2 "SCRIPT"]
      [--frames 0,5,10 | --every N --count M [--start S]]
      [--view side|top|front|three] [--cam mid|follow|fixed] [--scale N] [--cols N]
      [--volumes] [--raw] [--dist METRES] [--out build/shots/name.png]
shots --list
```

- Frame N is the state after N sim steps (frame 0 = the initial state). Panels are in the order given.
- `--p1` / `--p2`: lines separated by `;`, each `<frame> [P1|P2] <notation>` (notation as in `src/replay`: `f`, `d/f+1`, `1+2`, `n` = release). Directions are relative to the fighter. A pad holds until its next line. Example: `--p1 "0 f;2 n;4 f;7 n"` is a forward dash. A `.kkkrec` file drives both pads.
- `--dist D` puts the fighters D metres apart (default: the game's 4 m start). Attack presets use 1.0 to 1.4 m so the hit lands.
- `--volumes` outlines the hurt volume (green) and the live hit volume (red); attack presets turn it on by default.
- `--raw` draws `anim.pose_for`; the default is `anim.blend_pose` (what the game draws), fed every frame.
- `--view`: side (along the line of the fighters, 10 degrees from above), top, front, three (yaw 35, pitch 18). `--cam`: `mid` fixed axes with the centre following the fighters (default), `follow` the axes also turn with the line between the fighters (like the game camera), `fixed` one centre for the whole sheet (absolute travel is visible).
- `--scale N` multiplies the panel size (360 x 300) and the text; `--cols N` forces the column count (default: as many as fit in 2400 px).
- Output: `build/shots/<name>_<view>.png` and a `.txt` sidecar next to it (per panel and fighter: state, state_frame, attack row, position, y, facing, planted feet, phase, striking limbs, hand and foot joints).

## Windows of a recording (ADR 0030)

`shots --from-recording assets/recordings/mixed_session.kkkrec --start 2730 --every 1 --count 24 --volumes --name smooth_roll` (or the positional file) renders consecutive frames of a recording; frame numbers are the ones of `build/smooth/REPORT.txt` (`make smooth`). `--name` sets the output name. The `mid` camera spans at most 6.5 m: when the fighters are further apart (the `tour` whiffs at the wall) the panels are empty, use a preset or `--cam follow`.

## Reading a panel

Top left: frame number, then `P1` / `P2` state, state_frame (and `A<row>` during an attack). Blue = P1, red = P2, left limbs darker, yellow = a limb whose hit volume is live, white dot on the head = facing, green ring on the ground = a planted foot, dark disc = shadow (0.3 m), grid = 1 m lines in world x and z.

## Presets (`shots --list`)

`walk_f walk_b dash backdash run sidestep sidewalk crouch crouch_walk crouch_dash jump jump_f guard crouch_guard duck_high bt hit1 hit2 df1 d1 db2 string12`, plus the Phase 2 kicks `p2_3 p2_4 p2_f3 p2_f4 p2_d3 p2_d4 p2_db4 p2_b3 p2_b4 p2_df3 p2_df4 p2_abs p2_string_d33 p2_string_df33 p2_string_f33 p2_df3_block`, plus the Phase 4 chords `p4_1p2 p4_f12 p4_df12 p4_d34 p4_b12 p4_34 p4_chord_1f p4_chord_late p4_chord_in_string p4_reserved_13` and sequences `seq_xphase_dash_12_backdash seq_xphase_crouchwalk_d34 seq_xphase_sidestep_f12_34 seq_xphase_guard_b12_punish seq_xphase_run_34_string` (read 2026-12-23: all clean), plus the Phase 3 strings `p3_1_3 p3_1_d3 p3_134 p3_123 p3_124 p3_24 p3_214 p3_df14 p3_db23 p3_db223 p3_3_1 p3_314 p3_stress p3_stress_crouch_guard p3_13_crouch_guard`, plus the Phase 6a stance attacks `p6a_ws1 p6a_ws2 p6a_ws4 p6a_fcdf4` (hold `d` 24 frames, then the button; read 2026-12-25: no pops, the WS hand / foot rises out of the squat, the FC sweep keeps the squat). Each is a script plus default `every` / `count` / `dist` / `volumes` in `src/shots/preset.odin`. **Sequences (ADR 0022, `make sequences`):** `seq_walk_jab_walkb seq_dash_df1 seq_backdash_f2 seq_sidestep_2 seq_crouch_d1_stand seq_crouchwalk_df1 seq_run_jab seq_jump_land_jab seq_guard_punish_db2 seq_string12_block seq_string12_hit seq_string_b21 seq_hit_exit_guard seq_hit_exit_walkf seq_attack_backdash seq_hit_interrupts_attack`; `scripts/shots_sequences.py` renders them (side view, volumes on) to `build/shots/` and writes `build/shots/SEQUENCES.txt` (sheet, command, state sequence of both fighters). `bt` has P2 sidewalking round P1 (P1 goes back-turned). `guard` / `crouch_guard` / `duck_high` have P2 attack P1 at 1 m.

## Files

| File | Role |
| --- | --- |
| `src/shots/png.odin` | PNG writer (stored deflate) and reader, CRC32, Adler32 |
| `src/shots/canvas.odin`, `font.odin` | RGB canvas with clip, anti-aliased primitives, 5x7 font |
| `src/shots/view.odin` | orthographic camera, `project`, sheet layout (`layout_for`) |
| `src/shots/scene.odin` | one panel: grid, shadows, volumes, rig (same bone radii as `draw_rig`), labels |
| `src/shots/capture.odin` | script to `Recording`, sim run to snapshots, sheet, sidecar |
| `src/shots/preset.odin` | the named scripts |
| `tools/shots/main.odin` | the CLI |
| `tests/shots/shots_test.odin` | 10 tests (`make test`) |

## Reading crouch sheets (ADR 0025)

The crouch family (`crouch crouch_walk crouch_dash`) defaults to `--dist 1.6` so the figure fills the panel. In a side view check: both feet on the floor (green foot circles), knees forward of the toes and well above the floor, torso leaning forward about 35 degrees, no back knee down. `--view front` shows the stance width. The `d+` presets must keep that squat through the whole move; `p2_b3` / `p2_b4` must lean back before the kick.

## Limits

- Orthographic only; no lighting; colours and framing differ from the game. A pose that reads well here can still look different on screen (and the other way round).
- The bone list of `scene.odin` duplicates `draw_rig` in `src/render/render.odin`: change both when the rig drawing changes.
- Frames above 20000 are refused. A script line past the last requested frame is a parse error (the recording length is `last frame + 1`).
- Facing is whatever the sim keeps (`--dist` only moves the fighters along x; both start facing each other).
- Output PNGs are uncompressed (about 4 MB for a 12 panel sheet), in `build/shots/` (gitignored).
