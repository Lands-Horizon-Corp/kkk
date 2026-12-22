#!/usr/bin/env python3
"""Install/build third-party deps into third_party/ on macOS, Linux or Windows. Idempotent.

Prereqs: odin, git, a C/C++ compiler (Xcode CLT / gcc|clang / MSVC in a Developer prompt).
Linux packages:  sudo apt install build-essential libx11-dev libxi-dev libxcursor-dev \
                 libgl1-mesa-dev libasound2-dev libpulse-dev libenet-dev
macOS: brew install enet     Windows: nothing extra (ENet ships with Odin).
"""
import os
import tempfile
from pathlib import Path

from common import *  # noqa

PINS = {
    "sokol-odin": ("floooh/sokol-odin", "f9b96f427929d1eb8445ecd553a7763d6569b46e"),
    "sokol-tools-bin": ("floooh/sokol-tools-bin", "4f5b2796806875dcf0a5a5dfa9f9dab462726a5e"),
    "dcimgui": ("floooh/dcimgui", "ebdf876388cbd51e94c5e888eaa68f887c6528a9"),
}
IMGUI_MODULES = [("imgui", "imgui"), ("gfx_imgui", "gfximgui"), ("app_imgui", "appimgui")]


def fetch(name, repo, sha):
    d = TP / name
    if not (d / ".git").exists():
        d.mkdir(parents=True, exist_ok=True)
        run(["git", "init", "-q"], cwd=d)
        run(["git", "remote", "add", "origin", f"https://github.com/{repo}.git"], cwd=d)
    run(["git", "fetch", "--depth", "1", "origin", sha], cwd=d)
    run(["git", "checkout", "-q", "-f", sha], cwd=d)


def system_deps():
    need("git", "install git")
    if OS == "Darwin":
        need("cc", "xcode-select --install")
        if shutil.which("brew") and subprocess.run(["brew", "list", "enet"], capture_output=True).returncode:
            run(["brew", "install", "enet"])
    elif OS == "Linux":
        need("cc", "sudo apt install build-essential")
        need("c++", "sudo apt install build-essential")
        if subprocess.run(["pkg-config", "--exists", "libenet"], capture_output=True).returncode:
            sys.exit("missing libenet: sudo apt install libenet-dev (see header of this script for all packages)")
    else:
        need("cl", "run from a 'x64 Native Tools Command Prompt for VS' (MSVC)")


def build_sokol_libs():
    script = {"Darwin": ["sh", "build_clibs_macos.sh"],
              "Linux": ["sh", "build_clibs_linux.sh"],
              "Windows": ["cmd", "/c", "build_clibs_windows.cmd"]}[OS]
    run(script, cwd=SOKOL)


def build_imgui():
    src = DCIMGUI / "src"
    cpp = sorted(src.glob("*.cpp"))
    with tempfile.TemporaryDirectory() as t:
        if OS == "Windows":
            objs = []
            run(["cl", "/nologo", "/c", "/O2", "/MD", "/std:c++17", f"/Fo{t}\\", *cpp])
            objs = sorted(Path(t).glob("*.obj"))
            run(["lib", "/nologo", f"/OUT:{imgui_lib()}", *objs])
        else:
            objs = []
            for c in cpp:
                o = Path(t) / (c.stem + ".o")
                run(["c++", "-c", "-O2", "-std=c++17", "-fPIC", "-o", o, c])
                objs.append(o)
            if imgui_lib().exists():
                imgui_lib().unlink()
            run(["ar", "rcs", imgui_lib(), *objs])


def build_sokol_imgui():
    src = DCIMGUI / "src"
    with tempfile.TemporaryDirectory() as t:
        for cname, dname in IMGUI_MODULES:
            csrc = SOKOL / "c" / f"sokol_{cname}.c"
            for cfg in ("debug", "release"):
                obj = Path(t) / "o.obj"
                if OS == "Darwin":
                    arch = "arm64" if ARCH == "arm64" else "x86_64"
                    out = SOKOL / dname / f"sokol_{dname}_macos_{ARCH}_metal_{cfg}.a"
                    env = dict(os.environ, MACOSX_DEPLOYMENT_TARGET="14.0")
                    run(["cc", "-c", "-g" if cfg == "debug" else "-O2", "-x", "objective-c", "-arch", arch,
                         "-std=c11", "-DIMPL", "-DSOKOL_METAL", "-I", src, "-o", obj, csrc], env=env)
                    out.unlink(missing_ok=True)
                    run(["ar", "rcs", out, obj])
                elif OS == "Linux":
                    out = SOKOL / dname / f"sokol_{dname}_linux_x64_gl_{cfg}.a"
                    run(["cc", "-c", "-pthread", "-fPIC", "-g" if cfg == "debug" else "-O2", "-std=c11",
                         "-DIMPL", "-DSOKOL_GLCORE", "-I", src, "-o", obj, csrc])
                    out.unlink(missing_ok=True)
                    run(["ar", "rcs", out, obj])
                else:
                    out = SOKOL / dname / f"sokol_{dname}_windows_x64_d3d11_{cfg}.lib"
                    fl = ["/Z7", "/D_DEBUG"] if cfg == "debug" else ["/O2", "/DNDEBUG"]
                    run(["cl", "/nologo", "/c", *fl, "/DIMPL", "/DSOKOL_D3D11", f"/I{src}", f"/Fo{obj}", csrc])
                    run(["lib", "/nologo", f"/OUT:{out}", obj])


if __name__ == "__main__":
    system_deps()
    check_odin_version()
    TP.mkdir(exist_ok=True)
    for name, (repo, sha) in PINS.items():
        fetch(name, repo, sha)
    build_sokol_libs()
    build_imgui()
    build_sokol_imgui()
    print("deps ready for", OS, ARCH)
