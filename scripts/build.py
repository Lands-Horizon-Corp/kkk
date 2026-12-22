#!/usr/bin/env python3
"""Cross-platform odin wrapper that adds the sokol collection + linker flags.

  python3 scripts/build.py check <dir> [odin args]   (adds -vet -strict-style)
  python3 scripts/build.py build <dir> [odin args]   -> bin/<dirname>
  python3 scripts/build.py run   <dir> [odin args]
  python3 scripts/build.py test  <dir> [odin args]
Library packages (no main): pass -no-entry-point to check.
"""
import sys

from common import *  # noqa

if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("check", "build", "run", "test"):
        sys.exit(__doc__)
    cmd, pkg, extra = sys.argv[1], Path(sys.argv[2]), sys.argv[3:]
    args = ["odin", cmd, str(pkg), *odin_flags()]
    if cmd == "check":
        args += ["-vet", "-strict-style"]
    if cmd in ("build", "run"):
        (ROOT / "bin").mkdir(exist_ok=True)
        args += [f"-out:{ROOT / 'bin' / pkg.resolve().name}", "-debug"]
    run(args + extra, cwd=ROOT)
