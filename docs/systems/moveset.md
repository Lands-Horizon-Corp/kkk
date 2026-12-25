# System: Universal moveset & combat rules ("Tekken-light")

- **Package:** `src/sim` (`combat.odin`, `moves.odin`) + data in `assets/moves/*.json`
- **Status:** design, with Phase 1 BUILT (2026-12-23, [ADR 0019](../decisions/0019-hand-moves.md)): buttons `1` and `2` with directions (`1`, `2`, `d/f+1`, `d/f+2`, `f+2`, `b+2`, `b+1`, `d+1`, `d/b+2`) and the strings `1,2`, `2,1`, `d/b+2,2`, `b+2,1`; their real numbers are in [combat.md](combat.md) section 2 (the tables below stay the design spec and differ in places: e.g. built `2` is i10 0 / +9 and `d/f+2` is i15 -9 / +6 with the CH launch only declared). Everything else here is still unbuilt (kicks Phase 2, hand+foot strings Phase 3, chords Phase 4, `ws+1` / `ws+2` and crouch / run / sidestep attacks Phase 6). Input notation (`d/f+2`, `1+2`) already exists as code in `src/replay` ([replay.md](replay.md), ADR 0016); the move matcher reads moves in that notation. All numbers are **tuning placeholders**.
- **Phase 3 BUILT** (2026-12-23, [ADR 0024](../decisions/0024-hand-foot-strings.md)): hand + foot strings `1,3`, `1,d+3`, `1,3,4`, `1,2,3`, `1,2,4`, `2,4`, `2,1,4`, `d/f+1,4`, `d/b+2,3`, `d/b+2,2,3`, `3,1`, `3,1,4` and the stress chains `1,3,2,1` / `1,3,2,1,4`; numbers in [combat.md](combat.md) section 2e. **Phase 4 BUILT** (2026-12-23, [ADR 0028](../decisions/0028-chords.md)): chords `1+2` (Jin_TK8), `f+1+2` (Jin_TK8, one of two hits), `d/f+1+2` (**Placeholder**, Jin has none), `b+1+2` (Jin_TK8, sabaki Phase 8), `3+4` (**Placeholder**, Jin has no standing `3+4`), `d+3+4` (Jin_TK8, launcher flag, crush window Placeholder); numbers in [combat.md](combat.md) section 2f. `d/b+1+2` (Power Stance) is Phase 7.
- **Phase 2 BUILT** (2026-12-23, [ADR 0023](../decisions/0023-leg-moves.md)): buttons `3` and `4` with directions (`3`, `4`, `f+3`, `f+4`, `d+3`, `d+4`, `d/b+4`, `b+3`, `b+4`, `d/f+3`, `d/f+4`) and the strings `d+3,3`, `d/f+3,3`, `f+3~3`; numbers in [combat.md](combat.md). The tables below stay the design spec (built `f+4` is not homing, `4` is). WS+4 is Phase 6.
- **Source:** user design spec, 2026-12-22. Frames at 60 FPS (1f = 16.67 ms). Every fighter inherits this template; archetypes only retune values/animations/reach.
- Notation: `f b u d` directions, `1 2 3 4` = LP RP LK RK, `FC` fully crouched, `ws` while-standing (rising from crouch), `SS` sidestep, `wr` while running, `KND` knockdown. "On block / on hit" are frame advantage.

## 1. Combat rules

| System | Rule | Why |
| --- | --- | --- |
| Counter-hit (CH) | Hit during opponent's attack **startup**: +20% damage; some moves (`4`, `b+1`) become launchers | Rewards timing / frame traps |
| Whiff punish | Hit during **recovery** of a missed move | Spacing game: backdash/sidestep, then punish (`d/f+2`, `f+2`) |
| High crush | Move flag `highCrush`: hurtbox drops under HIGH attacks | Beats jab strings. e.g. `FC+1`, `d/b+4` |
| Low crush | Move flag `lowCrush`: hurtbox lifts over LOW attacks | Beats low pokes/sweeps. e.g. `u/f+4` |
| Armor / power crush | Move flag `hasArmor`: absorbs HIGH/MID during armor frames, damage becomes recoverable gray health | Panic button; loses to LOW and throws |
| Wall splat | Knockback into stage boundary sticks opponent upright for 30f | Combo extension (`f+2 → 1+2`) |
| Balcony/floor break | Optional stage gimmick from heavy MID enders (`1+2`, `3+4`) | Cinematic combo extension |

## 2. Universal moves (startup / block / hit)

### A. Neutral strings

| Input | Role | Level | Startup / Block / Hit | Use |
| --- | --- | --- | --- | --- |
| `1` | Fast jab | HIGH | 10 / +1 / +8 | Universal check, keeps turn on block |
| `1,2` | Jab-cross | HIGH,HIGH | 10 / -1 / +8 | Safe hit-confirmable poke |
| `1,2,4` | 3-hit string | HIGH,HIGH,MID | 10 / -10 / KND | BnB ender, wall splat; hit-confirm (unsafe) |
| `2` | Straight | HIGH | 11 / -1 / +7 | Longer reach, catches backdash |
| `3` | Mid kick poke | MID | 14 / -7 / +4 | Space control, hits crouchers |
| `4` | "Magic 4" | HIGH | 12 / -7 / +5 (CH launch) | Fast counter-hit tool |
| `1+2` | Power mid / armor | MID | 18 / -12 / KND | `hasArmor`, unsafe |
| `3+4` | Signature / stance | MID | 20 / -5 / KND | Character identity (Rizal fencing stance, Bonifacio bolo charge) |

### B. Directional commands

| Input | Role | Level | Startup / Block / Hit | Use |
| --- | --- | --- | --- | --- |
| `f+2` | Long-range mid | MID | 16 / -8 / +4 | Whiff punish, gap close |
| `f+3` | Approach strike | MID | 15 / -4 / +6 | Pushback keeps you safe |
| `f+4` | **Homing** attack | HIGH | 17 / -2 / KND | `homing`; beats sidestepping |
| `d/f+1` | Mid check | MID | 13 / -2 / +6 | Offense engine; 50/50 with `d/b+4` |
| `d/f+2` | **Primary launcher** | MID | 15 / -12 / LAUNCH | Main combo starter |
| `d/b+4` | Quick low poke | LOW | 17 / -12 / +2 | `highCrush` |
| `d+3` | Extended low | LOW | 15 / -14 / 0 | Faster low, extra reach |
| `b+1` | Defensive evade | HIGH | 14 / -6 / +5 (CH launch) | Backsway beats jab mashing |
| `b+4` | Keep-out kick | MID | 15 / -9 / KND | Heavy pushback |
| `u/f+4` | **Hopkick** | MID | 15 / -13 / LAUNCH | `lowCrush`; launches |

### C. Crouch & rising

| Input | Role | Level | Startup / Block / Hit | Use |
| --- | --- | --- | --- | --- |
| `FC+1` | Crouch jab | MID (`highCrush`) | 10 / -5 / +6 | Ducks high strings |
| `FC+d/f+4` | Low sweep | LOW | 22 / -26 / KND | Slow; launch-punishable (`ws+2`) |
| `ws+1` | Fast punisher | MID | 11 / -5 / +6 | Punish blocked low poke |
| `ws+2` | **Crouch launcher** | MID | 15 / -14 / LAUNCH | After ducking HIGH / blocking sweep |
| `ws+4` | Safe rising kick | MID | 11 / -6 / +5 | Default safe punish |

### D. Movement states, throws, comeback

| Input | Role | Level | Tracking / notes |
| --- | --- | --- | --- |
| `SS+2` | Sidestep punish | MID | LINEAR, 14f |
| `SS+4` | Sidestep sweep | LOW | HOMING, 18f |
| `wr+2` | Running approach | MID | LINEAR, +5 on block |
| `1+3` / `2+4` | Throws | HIGH (grab) | LINEAR 12f; break `1` for `1+3`, `2` for `2+4` within 15f |
| `f,f+1+2` | Comeback super | MID | ARMORED cinematic; once/round when HP < 25% |

## 3. Wake-up (after KND)

`hold b` stand up to guard · tap `u`/`d` side roll · `3` low wake-up kick · `4` mid wake-up kick · `hold d/b` stay down (delays timing).

## 4. Archetype tuning

| Archetype | Example | Tuning |
| --- | --- | --- |
| Balanced / counter-hit | Rizal (cane, fencing) | Longer `f+2`/`b+1` reach, faster `ws+2`, avg walk, slightly lower damage |
| Rushdown / mixup | Bonifacio (bolo) | Faster walk/dash, better `d/f+1`/`d/b+4` plus-frames, short reach |
| Power / armor | Lapu-Lapu (kampilan) | +15% damage, huge `f+4` homing range, stronger `1+2` armor, slower walk/sidestep |
| Stance / mixup | Aguinaldo / GOMBURZA | `3+4` swaps stance or ally, changing `1 2 3 4` properties |

## Implementation notes

- Move = data record (id, input, level, startup/active/recovery, block/hit adv, flags: `highCrush lowCrush hasArmor homing launch`, tracking, damage, hitstop). Loaded from JSON into fixed arrays; sim refers to moves by index (ADR 0002).
- Frame advantage must be **derived/verified** from startup/active/recovery + hitstun/blockstun in the training-mode overlay, not hand-typed twice.
- Per-character values override a universal template.
- **Built move data (Phase 1):** each `Move_Def` carries `source` (`Jin_TK8` = startup and advantage adopted from the Jin reference list `assets/moves/reference/jin_tk8.json`, `Placeholder` = ours, `Graybox` = the pre-Phase-1 rows). The Jin numbers are archetype defaults only; every number is retuned per Filipino fighter when the roster is authored (roadmap lock-in 5). WS+1 / WS+2 / WS+4 and FC.d/f+4 are built (Phase 6a, ADR 0034, rows 54..57).

## Decisions (2026-12-22, user)

- `d/b+4` = LOW hit level with **`highCrush`** (ducks HIGH attacks). Removed from Low-crush examples; `u/f+4` is the low-crush example.
- `FC+1` **hits as MID** (must be blocked standing) and has the `highCrush` property.
- Graybox scope = movement only (walk, sidestep, dash, backdash, camera); no attacks, no input ring buffer yet.

- **Vertical/lateral controls (user, 2026-12-22):** single `d` = crouch (hold), single `u` = jump, **double-tap** `u`/`d` = sidestep, then holding the same direction = sidewalk orbit. Resolved the jump conflict with a ~6-frame grounded pre-jump: a second `u` tap in that window cancels into a sidestep, otherwise the jump leaves the ground. Supersedes the earlier "tap u/d = sidestep" rows. Crouch is harmless, so the first `d` tap needs no delay.

## Open questions / inconsistencies in the spec

1. `1` is +1 on block and `1,2` is -1, but `1,2,4` is -10: confirm intended string-gap/interrupt rules.
2. Wake-up lists 5 options but says "4".
3. Gray-health recovery rate and armor frame ranges undefined.
4. Throw break: window 15f vs. 12f startup, and what happens on throw vs. throw?
5. Juggle scaling numbers, CH damage on launchers, wall-splat combo damage cap undefined.
6. Tracking model for `f+4` homing and sidestep distances depend on 3D movement spec (see `systems/sim.md` once written).
