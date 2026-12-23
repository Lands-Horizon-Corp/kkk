# 0003. Memory strategy

- **Status:** accepted
- **Date:** 2026-12-22

## Context

Sim state is POD and fixed-size (0002). Everything else (assets, UI, tools) needs a clear lifetime story to avoid leaks and per-frame allocation.

## Decision

- **Sim:** zero heap allocation during `step`. `Game_State` lives on the stack/in a single owner; snapshot ring buffer for rollback is a fixed array of `Game_State`.
- **App lifetime arena:** assets, loaded move data, config. Created at startup, freed at exit.
- **Match arena:** per-match data (stage, character selections). `free_all` between matches.
- **Frame scratch:** `context.temp_allocator` for render/UI scratch; `free_all(context.temp_allocator)` once per frame in the main loop.
- Debug builds use `mem.Tracking_Allocator` on the app allocator and print leaks at exit.

## Consequences

- Allocation sites are obvious (arena name = lifetime).
- Any `new`/`make` inside `src/sim` is a bug.
