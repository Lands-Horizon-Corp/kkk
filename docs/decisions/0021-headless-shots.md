# 0021. Headless screenshots of the rig (software rasterizer)

- **Status:** accepted
- **Date:** 2026-12-23

## Context

The rig is only ever seen in the sokol window. Reviews of the animation (ADR 0020) had to rely on numeric tests because nobody could look at a pose without a window and a GPU. A reviewer that reads images needs a way to turn "this input script" into "this filmstrip of poses".

## Decision

A new library package `src/shots` and a CLI `tools/shots` (`make shots ARGS=...`). Script in, PNG out:

- Inputs: a `.kkkrec` file (`game:replay`) or two inline notation scripts (`--p1`, `--p2`, lines separated by `;`), or a named `--preset`. The sim runs from `sim.init` (optionally `--dist` metres apart) and `sim.step`; the pose per frame comes from `anim.blend_pose` (what the game draws, fed every frame) or `anim.pose_for` (`--raw`).
- Drawing: a software rasterizer (anti-aliased capsules, discs, rings, convex polygons, a 5x7 bitmap font), orthographic cameras (side, top, front, three-quarter), painter-sorted. Colours and limb shading follow `src/render` (P1 blue, P2 red, left limbs darker, striking limb yellow); planted feet get a green ring, optional hurt / hit volume outlines.
- Output: a contact sheet (panels of 360 x 300 in a grid, width at most 2400 px) with the frame number and both states per panel, and a `.txt` sidecar with the numbers (state, state_frame, positions, facing, planted feet, striking limbs, hand / foot joints). The PNG writer is self-contained (stored deflate, CRC32, Adler32) and has a matching tiny reader for verification.
- Read-only: nothing in `sim`, `anim`, `render` or `replay` is touched, the tool only calls their public API. No sokol, no GPU, floats allowed (it is dev tooling, like `src/anim`).
- Tests live in `tests/shots` (package `shots_tests`): PNG structure and CRC / Adler values, round trip and corruption detection, panel math, projection of known points, primitives touching the expected pixels, preset scripts parse, capture determinism.

## Consequences

- It is NOT the sokol renderer: no lighting, no perspective, different camera, simplified body proportions in the drawing (same bone radii as `draw_rig`). It shows the pose data faithfully, not how the game looks. Use it to judge poses and timing, not colours or camera.
- Any drift between `draw_rig` and `shots/scene.odin` has to be fixed by hand (the bone list is duplicated). The `Pose` fields are the shared contract.
- No new dependency; PNG files are large (uncompressed, about 4 MB for a 12 panel sheet) and live in `build/shots/` (gitignored).
