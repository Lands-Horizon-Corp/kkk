# 0005. Sim math: float vs fixed-point in 3D

- **Status:** accepted and implemented — fixed-point sim (option 3/1); user confirmed cross-platform online (Mac↔Windows) is a goal
- **Date:** 2026-12-22

## Context

ADR 0002 forbids floats in the sim for cross-machine determinism (rollback). The 3D plan uses `[3]f32`/`linalg` for sim math (radial/tangent movement, sphere hitboxes, midpoint camera).

## Options

1. **Fixed-point sim (16.16)** — strictly deterministic everywhere; need own vec3, sqrt/trig tables; more work.
2. **f32 sim** — easy with `linalg`; deterministic only for the same binary + CPU arch, no fast-math, no `sin/cos` libm differences. Risky for cross-platform rollback.
3. **Hybrid** — fixed/integer for positions & hit resolution, floats only in render.

## Recommendation

Option 3 (or 1). Offline/local play works with any option, so decide before online play, but before writing the movement code, since it's costly to retrofit.

## Open

Is cross-platform online (Mac↔Windows) a goal? If no, option 2 is acceptable.

## Resolution (docs pass 2026-12-23)

The "Recommendation" and "Open" sections above are historical: the open question was answered (cross-platform online is a goal) and the hybrid was built: fixed-point 16.16 in `src/sim` (no floats, checked by review and a purity grep), floats only in `src/render` and `src/anim`. The golden hashes that guard it are listed in [sim.md](../systems/sim.md).
