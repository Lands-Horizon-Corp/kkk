# System: Movement spec (design target)

- **Package:** `src/sim` (movement FSM + input edge logic). Implementation notes live in `systems/sim.md`; this file is the **target spec**.
- **Source:** user spec, 2026-12-22. Frame numbers are tuning placeholders at 60 FPS.
- **Status key:** ✅ built (graybox) · 🔧 being built now · ⏳ later (needs input buffer / blocking / hit system)

## 1. Single inputs
| Input | State | Behavior | Status |
|---|---|---|---|
| neutral | NEUTRAL | Stand, auto-face opponent, instant stop (no sliding) | ✅ |
| `f` hold | WALK_F | Walk toward opponent (radial) | ✅ |
| `b` hold | WALK_B | Walk away; **auto-blocks HIGH & MID** | ✅ walk / ⏳ block |
| `d` tap/hold | CROUCH | Lower hurtbox at once (ducks HIGH); stays while held | 🔧 state only, hurtbox ⏳ |
| `d` release | RISING (ws) | 8f transition back to NEUTRAL | ⏳ |
| `d/f` hold | CROUCH | Crouch in place (forward-leaning for d/f normals) | ⏳ |
| `d/b` hold | CROUCH_BLOCK | Lowered hurtbox, auto-blocks LOW | ⏳ |
| `u` tap/hold | PRE_JUMP → JUMP | 6f pre-jump, then vertical short hop | 🔧 |
| `u/f` | PRE_JUMP → JUMP_F | 6f pre-jump, forward low-arc hop (evades LOW) | 🔧 |
| `u/b` | PRE_JUMP → JUMP_B | 6f pre-jump, backward low-arc hop (evades LOW) | 🔧 |

## 2. Sidestep & sidewalk (double-tap vertical)
| Input | State | Behavior | Status |
|---|---|---|---|
| `u,u` | SIDESTEP_L (background) | 2nd `u` inside the 6f pre-jump cancels the jump into sidestep along the tangent | 🔧 |
| `d,d` | SIDESTEP_R (foreground) | Lateral step into the foreground around the opponent | 🔧 |
| `u,u(hold)` | SIDEWALK_L | Continues from sidestep into circular orbit until released | ✅ (to be re-gated on double-tap) |
| `d,d(hold)` | SIDEWALK_R | Same, foreground | ✅ (same) |

## 3. Dashes & run
| Input | State | Behavior | Status |
|---|---|---|---|
| `f,f` | DASH_F | Forward burst (~14f) | ✅ (currently 16f) |
| `f,f(hold)` | DASH_F → RUN | Hold `f` after dash = sprint (wr) | ✅ |
| `b,b` | BACKDASH | Hop/slide back (~18f) for whiff spacing | ✅ (check frames) |

## 4. Cancel chains (the input buffer/FSM must support these)
| Chain | Name | Rule | Status |
|---|---|---|---|
| `b,b → d/b → b,b → d/b` | Simplified KBD | Cancel BACKDASH recovery (frame 8+) into CROUCH_BLOCK, chain another backdash | ⏳ |
| `b,b → u,u` / `d,d` | Backdash → sidestep | Cancel backdash recovery into sidestep | ⏳ |
| `u,u → b` / `d,d → b` | Sidestep block | Cancel SIDESTEP (frame 6+) into standing guard | ⏳ |
| `u,u → d/b` / `d,d → d/b` | Sidestep crouch block | Cancel into crouch guard | ⏳ |
| `u,u → f,f` / `d,d → f,f` | Sidestep → dash | Evade, then dash in | ⏳ |
| `u,u → b,b` / `d,d → b,b` | Sidestep → backdash | Evade while opening distance | ⏳ |
| `f,f → b` | Dash guard (fake approach) | Cancel DASH_F (frame 5+) into standing guard | ⏳ |
| `f,f → d/b` | Dash crouch block | Dash into low guard | ⏳ |
| `f,f → u,u` / `d,d` | Dash sidestep | Close distance, step offline | ⏳ |
| `f,f(hold) → b` | Run stop guard | Halt RUN into block | ⏳ |
| `f,f(hold) → u,u` / `d,d` | Run → sidewalk | Sprint into orbit | ⏳ |
| `d → release → f,f` | Crouch → dash | RISING (ws), then dash | ⏳ |
| `d → u,u` / `d,d` | Crouch → sidestep | Step out of crouch | ⏳ |
| PRE_JUMP `u` → `u` | Pre-jump cancel | 2nd `u` in frames 1–6 cancels into SIDESTEP_L | 🔧 |

## Differences vs. current graybox (to resolve)
1. **Cancel windows:** today dash/sidestep/backdash are full lockouts. The spec needs per-state cancel frames (backdash 8+, sidestep 6+, dash 5+). Needs a per-state "cancel from frame N into {states}" table (data, not code branches).
2. **Input buffer:** chains like `b,b → d/b → b,b` need the 16-frame ring buffer + motion detection (planned Phase 2). The minimal tap tracker will not be enough.
3. **Blocking:** `b` / `d/b` auto-block, RISING hurtboxes and crouch hurtbox need hit/hurt boxes (not built).
4. **Naming/sign:** spec says Up/background = `-t`, Down/foreground = `+t`; sim defines Up = +z = `perp(P1.face)` into the screen. Same behavior, different labels. Keep the sim definition; treat the spec's sign as naming only.
5. **Frame counts:** dash 14f / backdash 18f here vs. current constants (dash 16f). Confirm by feel, then update.
6. **Jump shape:** spec says "low-arc short hop" (evades LOW). Tune jump apex/airtime so it is short, not a full jump.
7. **Double-tap asymmetry:** `d,d` window 12f, `u,u` window = pre-jump length (6f). May feel tight; report after first play.

## Next steps (suggested order)
1. Finish 🔧 items (crouch/jump/double-tap), play-test feel.
2. Build the 16-frame input ring buffer + per-state cancel table (Phase 2).
3. Add hit/hurt boxes, then blocking and crouch hurtbox.
