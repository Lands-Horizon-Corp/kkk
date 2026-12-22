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
    check_odin_version()
    cmd, pkg, extra = sys.argv[1], Path(sys.argv[2]), sys.argv[3:]
    flags = odin_flags()
    if cmd == "check":  # check does not accept linker flags
        flags = [f for f in flags if not f.startswith("-extra-linker-flags")]
    args = ["odin", cmd, str(pkg), *flags]
    if cmd == "check":
        args += ["-vet", "-strict-style"]
    if cmd in ("build", "run"):
        (ROOT / "bin").mkdir(exist_ok=True)
        args += [f"-out:{ROOT / 'bin' / pkg.resolve().name}", "-debug"]
    run(args + extra, cwd=ROOT)
