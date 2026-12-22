# KKK: Kataas-taasang, Kagalang-galangang Katipunan ng mga Anak ng Bayan

A deterministic, **60 FPS Tekken-light 3D fighting game** featuring historical figures from the Philippines. Built from scratch in **Odin + Sokol**, with snappy 3D-plane movement, a data-driven moveset architecture, and a fixed-point simulation designed for replays and rollback netcode.

> Status: pre-alpha. macOS is the supported platform for now; Linux/Windows scripts exist but are unverified. See [docs/setup.md](docs/setup.md).

---

## Features
- **3D-plane "Tekken-light" movement:** radial spacing, Z-axis sidestep/sidewalk, auto-block high/mid, simplified backdash-cancel (KBD), crouch/rising (`ws`) transitions.
- **4-button limb combat:** `1 (LP)`, `2 (RP)`, `3 (LK)`, `4 (RK)`; string combos, counter-hits (`CH`), high/low crush, armor/power crush, wall splats, air juggle scaling.
- **Deterministic 60 Hz simulation:** fixed timestep, fixed-point math ([ADR 0005](docs/decisions/0005-sim-math-float-vs-fixed.md)), one flat heap-free `Game_State` ([ADR 0002](docs/decisions/0002-deterministic-sim-entity-model.md)), so any frame can be snapshotted, replayed or rolled back.
- **Data-driven roster:** every fighter uses the same universal moveset template loaded from JSON (`assets/moves/*.json`).

---

## Planned roster
| Faction / Era | Fighters |
| :--- | :--- |
| **Revolutionaries** | José Rizal, Andrés Bonifacio, Emilio Aguinaldo, Antonio Luna, Gregorio del Pilar, Apolinario Mabini, Melchora Aquino, Emilio Jacinto, Macario Sakay |
| **Propagandists & Martyrs** | GOMBURZA (Gómez, Burgos, Zamora — tag/stance), Marcelo H. del Pilar, Graciano López Jaena, Juan Luna |
| **Heroines & Warriors** | Gabriela Silang, Diego Silang, Teresa Magbanua, Trinidad Tecson, Agueda Kahabagan, Marcela Agoncillo |
| **Pre-Colonial Leaders** | Lapu-Lapu, Rajah Sulayman, Rajah Humabon, Sultan Kudarat, Datu Puti, Sikatuna |
| **Early Revolt Leaders** | Francisco Dagohoy, Hermano Pule, Tamblot |

First playable match: **José Rizal vs. Emilio Aguinaldo**, stage: Luneta.

---

## Controls

### Movement (relative to facing)
| Input | Action |
| :--- | :--- |
| `f` / `b` | Walk forward / backward (**auto-blocks HIGH & MID**) |
| `u` (tap) | **Jump** (12f pre-jump; a second `u` inside it becomes a sidestep; `u/f`, `u/b` jump after only 3f; hold `u` = keeps hopping) |
| `d` (hold 8f) | **Crouch** (starts after 8f so `d,d` can sidestep first; release = 8f rising) |
| `u~u` / `d~d` (double-tap, <= 12f apart, no other direction between) | **Sidestep** into background / foreground (Z-axis) |
| `u~u` / `d~d` then hold the direction | **Sidewalk** (continuous lateral orbit); releasing stops it |
| `d/b` | **Crouch block** (instant; ducks HIGH, blocks LOW) |
| `u` or `d` while **Run** | Immediate sidestep (no jump from Run); `b` in Run = guard stop |
| `f, f` (hold) | **Forward dash**, into **Run** (`wr`) |
| `b, b` | **Backdash** (cancel from frame 8 into `d/b` or `u,u`/`d,d`; KBD) |
| `u/f`, `u`, `u/b` | Jump forward / up / back (26f air, evades LOW) |

Full rules, frame data and the play-test checklist: [docs/systems/movement.md](docs/systems/movement.md). In game: `F1` debug overlay, `F2` render mode (LOW LATENCY / SMOOTH).

### Attacks & keybindings
| Button | Role | P1 Keyboard | P2 Keyboard | Gamepad (Xbox / PS) |
| :--- | :--- | :--- | :--- | :--- |
| **`1`** | Left Punch — fast jab (`10f`) | `U` | `Numpad 7` | `X` / `Square` |
| **`2`** | Right Punch — cross / extender | `I` | `Numpad 8` | `Y` / `Triangle` |
| **`3`** | Left Kick — mid / low poke | `J` | `Numpad 4` | `A` / `Cross` |
| **`4`** | Right Kick — launcher / ender | `K` | `Numpad 5` | `B` / `Circle` |
| **`1+3` / `2+4`** | Universal throw (break with `1` or `2`) | `U+J` / `I+K` | `7+4` / `8+5` | — |

Movement defaults: P1 = `WASD`, P2 = arrow keys.

**Graybox attack buttons (current build, see [combat.md](docs/systems/combat.md)):** `1` = High jab, `2` = Mid, `3` = Low, `4` = Absolute (very slow, unblockable, evadable). P1 `U I J K`, P2 numpad `7 8 4 5`. Block by holding `b` (stands: stops High/Mid) or `d/b` (crouch: stops Low). Hit/blockstun and pushback are live (no health, damage or KO yet: blocking only); a HIT / BLOCKED / WHIFF flash shows at the top, `F1` shows hit/hurt volumes.

### Universal moveset template
- **Standing:** `1` (jab), `1,2,4` (BnB string), `4` (CH launcher), `1+2` (power crush/armor), `3+4` (signature/stance)
- **Command:** `d/f+1` (mid check), `d/f+2` (primary launcher), `f+4` (homing anti-step), `u/f+4` (low-crush hopkick), `d/b+4` (low poke)
- **Crouch / rising:** `FC+1` (crouch jab), `FC+d/f+4` (low sweep), `ws+2` (rising launcher), `ws+4` (safe rising punish)
- **Movement states:** `SS+2`, `SS+4`, `wr+2` (plus on block), `f,f+1+2` (comeback super below 25% HP)

---

## Tech stack
Decisions and pins: [ADR 0004](docs/decisions/0004-rendering-sokol-3d.md), [docs/setup.md](docs/setup.md).

| Layer | Library | Purpose |
| :--- | :--- | :--- |
| Window, input, GFX | `sokol-odin` (`app`, `gfx`, `time`) | Metal / D3D11 / GL backend, timing |
| Shaders | `sokol-shdc` | One `.glsl` → Metal/HLSL/GLSL + Odin bindings |
| Math | fixed-point (`src/sim`), `core:math/linalg` (render only) | Sim determinism vs. rendering convenience |
| 3D models & anim | `vendor:cgltf` | `.glb` meshes, skeletons, keyframes |
| Textures | `vendor:stb/image` | PNG/JPG decoding |
| Audio | `vendor:miniaudio` | SFX, hit sparks, music |
| HUD / fonts | `sokol_gl` + fontstash | Health bars, timer, combo counter |
| Debug overlay | Dear ImGui (`dcimgui`) + `sokol_imgui` | Hitbox viewer, frame-data inspector |
| Move data | `core:encoding/json` | Movesets loaded at startup |
| Netcode (future) | `vendor:ENet` + own rollback layer | `vendor:ggpo` is Windows-only, so not used |

---

## Project structure
```text
src/                  # game code (empty until Phase 1)
  main.odin           # sokol_app callbacks, fixed 60 Hz accumulator loop   (planned)
  sim/                # pure deterministic logic, no rendering deps         (planned)
  render/             # sokol presentation: scene, anim, hud, audio         (planned)
assets/
  models/  moves/  shaders/
docs/                 # knowledge base: GDD, architecture, ADRs, journal
scripts/              # setup_deps.py, build.py, shaders.py (cross-platform)
tools/smoke/          # stack sanity check
third_party/          # downloaded deps (gitignored)
```

---

## Roadmap
- [ ] **Phase 1 — Graybox engine:** Sokol window, 60 Hz fixed loop, capsule fighters, midpoint camera, radial/tangent movement.
- [ ] **Phase 2 — Core combat:** 16-frame input buffer, FSM states, hit/hurtbox collision, ImGui frame-data viewer.
- [ ] **Phase 3 — First playable match:** JSON movesets for Rizal vs. Aguinaldo, air juggles, hitstop, HUD.
- [ ] **Phase 4 — 3D art & audio:** `.glb` skeletal models, custom shaders, miniaudio SFX, stage walls (wall splat).
- [ ] **Phase 5 — Netcode & roster:** rollback over ENet, more historical fighters.

---

## Build (macOS)
Requires [Odin](https://odin-lang.org/), Xcode command-line tools, Python 3, git, Homebrew.

```bash
python3 scripts/setup_deps.py          # once: fetches and builds pinned deps into third_party/
python3 scripts/build.py run tools/smoke   # expect: "smoke ok"
python3 scripts/shaders.py             # compile assets/shaders/*.glsl -> .odin
python3 scripts/build.py run src       # once src/main.odin exists
```

## License
TBD
