---
name: odin-conventions
description: Odin code style and engine conventions for this project. Use when writing or reviewing any Odin code.
---

# Odin conventions

- Naming: `snake_case` procs/vars, `Ada_Case` types, `SCREAMING_SNAKE` constants. One package per directory; package name = directory name.
- Prefer data-oriented design: plain structs, `#soa` / slices, handles (index + generation) over pointers between entities.
- Memory: arenas per lifetime (`mem/virtual` or `core:mem` arena). Use `context.temp_allocator` for per-frame scratch and `free_all` it each frame. Never leak; pair every `make`/`new` with an owner and `delete`/`free`.
- Use `defer` right after acquiring a resource. Beware: `defer` runs at scope end, not proc end.
- Don't hold slices/pointers into a `[dynamic]` across an `append`.
- Errors: return `(value, ok: bool)` or an enum/union error; use `or_return` / `or_else`. No panics for recoverable conditions; `assert` for invariants.
- Use `distinct` types for ids/units (e.g. `Entity_Id :: distinct u32`).
- Hot paths: no allocation, no `fmt` calls, avoid copying large structs (pass by pointer / `#by_ptr`).
- Keep procs small; `@(private)` for package-internal; export a minimal API.
- Debug-only code behind `when ODIN_DEBUG`.
- Sim procs (`src/sim`) are `proc "contextless"`: no allocator, no `fmt`, no context use. Enums/fields in `Game_State` must be 4-byte (`i32`-backed) so the struct has no padding and byte-compare/hash stays valid.
- Always finish with `odin check <pkg> -vet -strict-style` (add `-no-entry-point` for packages without `main`).
- Tests live in `/tests` (`tests/sim`, `tests/anim`, `tests/pace`), never in `src/`; import the package under test with `import "game:sim"` and use only its public API. If a test needs a private internal, add a thin public `test_*` wrapper in that package's `testing.odin` (documented "test support, not for game code"); do not make large internals public. See `docs/systems/tests.md`.
