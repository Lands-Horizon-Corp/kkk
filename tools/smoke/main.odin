// Dev tooling (not game code): proves every third-party lib compiles, links and runs on this OS.
package smoke

import "core:fmt"
import sg "sokol:gfx"
import sapp "sokol:app"
import stm "sokol:time"
import sgl "sokol:gl"
import simgui "sokol:imgui"
import "vendor:cgltf"
import ma "vendor:miniaudio"
import stbi "vendor:stb/image"
import enet "vendor:ENet"

main :: proc() {
	stm.setup()
	_ = sg.query_backend
	_ = sapp.width
	_ = sgl.setup
	_ = simgui.setup
	_ = cgltf.parse
	_ = ma.engine_init
	_ = stbi.load
	_ = enet.initialize
	fmt.println("smoke ok")
}
