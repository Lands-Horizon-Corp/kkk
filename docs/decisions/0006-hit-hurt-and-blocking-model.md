# 0006. Hit / hurt volumes and Tekken-style blocking by hit level

- **Status:** accepted; partly superseded: damage / health / KO removed (amendment below), layout since changed by ADR 0009 (`Fighter` 164 B, `Game_State` 336 B)
- **Date:** 2026-12-22

## Amendment (2026-12-22): blocking-only scope

By user decision ("we just do blocking and not health") **health, damage and KO were removed**. `Fighter.health` and `Fighter.out_dmg`, `START_HEALTH`, the `damage` column of `ATTACKS`, the `KO` state and its absorbing logic, and the HP bars / damage text / K.O. banner are gone. `Fighter` is now 156 B, `Game_State` 320 B (still no padding, `#assert`ed). The model otherwise stands: an unblocked hit still gives `Hit_Stun` + pushback, a block `Block_Stun` + pushback, Absolute is still unblockable and evadable, an air hit is recorded but has no reaction, stun re-evaluation has no immunity (`STUN_CAP` bounds every stun). Points 4, 7 and 8 below describe the original design; read them with this amendment applied. The golden hashes changed only because the hashed layout shrank (behaviour verified identical field by field).

## Context

The movement sim (ADR 0002/0005) had no combat: `Guard`, `Crouch_Block` and `Walk_B` were states only, and `health` was never touched. The game needs Tekken-like blocking (High / Mid / Low / Absolute) and the smallest combat loop that proves it: attacks, hit and hurt volumes, damage, blockstun, hitstun, pushback and KO. The sim must stay fixed-point, contextless, free of pointers and padding, and rollback-safe (hashed `Game_State`).

## Decision

1. **Stance decides blocking, not input.** After the movement update, a defender guards from its *state*: `Walk_B` and `Guard` = standing guard, `Crouch_Block` = crouch guard, `Block_Stun` keeps the stance it started with. Everything else (including `Neutral`, `Rising`, `Run`, `Sidestep`, `Backdash`, `Attack`, `Hit_Stun`) does not guard. No separate "block button".
2. **A hit needs geometry first, the level table second.** The attack is a vertical-banded cylinder (hit volume) centred `reach` in front of the attacker along its *locked* facing; the defender is a hurt cylinder (radius `PUSHBOX_RADIUS`, height by stance, floor = `y`). Each level has a height band, so High whiffs over a crouch and Low whiffs under a jump by geometry. If the volumes touch, the defender's guard decides: standing guard blocks High/Mid, crouch guard blocks Low, Absolute is never blocked.
3. **Attack = const data row** (`ATTACKS` in `src/sim/combat.odin`: startup/active/recovery, level, damage, blockstun, hitstun, pushback, reach, radius). Four graybox rows on buttons 1..4. JSON/per-character data comes later and replaces the table, not the model.
4. **Four new states** appended to `Fighter_State`: `Attack`, `Hit_Stun`, `Block_Stun`, `KO`. Nine new 4-byte `Fighter` fields (`atk`, `has_hit`, `stun_len`, `block_stance`, `push_left`, `out_kind`, `out_level`, `out_dmg`, `out_frame`): `Fighter` 128 -> 164 bytes, `Game_State` 264 -> 336, still no padding, `#assert`ed.
5. **Facing is locked during `Attack`** (like `Jump`). This is what makes sidestep, sidewalk and backdash evade: the hit volume does not follow the opponent.
6. **Simultaneous, symmetric resolution.** After movement, both directions are decided from one snapshot, then attacker bookkeeping, then defender reactions. No player-index bias; trades hit both; mirrored inputs give mirrored state (tested every frame under fuzz).
7. **Scope kept small:** one hit per move (`has_hit`), no chip damage, damage 0 on block, an air hit is damage only (no air stun, no juggle), KO is absorbing and snaps a jumper to the floor. Pushback goes to the defender only, radially, `PUSH_SPEED` per frame.
8. **Sanitize** clamps every combat field and health (0..`START_HEALTH`), so poisoned state cannot stick.

## Consequences

- Golden hashes change (layout +36 bytes per fighter, and the 900-frame script presses `1`). Movement itself is unchanged: with the attack bit stripped from the script, the final movement state is byte-identical to the previous build (checked against the old commit).
- Because guard is state based, Rising and Run are vulnerable and `d/b` costs the 8 f pending bypass nothing: it is the only instant low guard. Tuning the matrix later means changing `guard_kind`/`guard_blocks` and the bands, not the model.
- Fixed per-row geometry means a very fast jab beats a sidestep that starts after the move began (true to the genre); only slow moves are evaded. Tune `reach`/`radius`/startups per character later.
- Not built (backlog): counter-hit, launchers, juggles, throws, chip, wall splat, per-character JSON moves, round logic, side switching, ducking crouch-attacks (an `Attack` always has the standing hurt volume).
- See [docs/systems/combat.md](../systems/combat.md) for the matrix, numbers, tests and play-test checklist.

## Current numbers (docs pass 2026-12-23)

Decision items 3, 4, 7 and 8 above describe the first pass: the `KO` state, `health`, `out_dmg` and the damage column no longer exist (amendment). `Fighter` is 164 B and `Game_State` 336 B (the layout size in item 4 and in the amendment are historical; the +2 knockdown words are ADR 0009). The blocking matrix, bands and tests are current in [combat.md](../systems/combat.md).
