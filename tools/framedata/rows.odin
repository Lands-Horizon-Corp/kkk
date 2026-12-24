// Dev tooling (not game code): `framedata rows` prints EVERY row of `sim.ATTACKS` (1..53) as tab separated values for
// scripts/framedata_attacks.py (docs/systems/framedata.md, the Jin reference comparison and the punish-floor audit, ADR 0033).
// All numbers come from the data table and `sim.frame_advantage`; `make framedata` separately proves them against the real sim.
package framedata

import "core:fmt"
import "core:strings"
import sim "../../src/sim"

ROW_COLUMNS :: "id\tinput\tname\tsource\tlevels\tstartup\town_startup\tactive\trecovery\ttotal\tblockstun\thitstun\tch_hitstun\tadv_block\tadv_hit\tadv_ch\tcrush_from\tcrush_until\thoming\tlinks\tflags\tkind\tdir\tchord"

rows_main :: proc() {
	fmt.println(ROW_COLUMNS)
	rows := sim.ATTACKS
	for m in rows {
		id := m.id
		wake := !sim.is_move_row(id)
		input := wake ? "(wake)" : string_input(id)
		// hit levels of the whole string, first move first
		levels := ""
		root := id
		if wake {
			levels = fmt.tprintf("%v", m.level)
		} else {
			chain: [8]i32
			cn := chain_of(id, &chain)
			root = chain[0]
			for k in 0 ..< cn {
				levels = k == 0 ? fmt.tprintf("%v", sim.attack_row(chain[k]).level) : fmt.tprintf("%s/%v", levels, sim.attack_row(chain[k]).level)
			}
		}
		links := strings.builder_make(context.temp_allocator)
		for k in 0 ..< sim.MAX_BRANCHES {
			b := sim.row_branch(m, k)
			if b.to == 0 {continue}
			if strings.builder_len(links) > 0 {fmt.sbprint(&links, ",")}
			fmt.sbprintf(&links, "%d@%d-%d:%v", b.to, b.from, b.until, b.dir)
		}
		ls := strings.builder_len(links) > 0 ? strings.to_string(links) : "-"
		flags := strings.builder_make(context.temp_allocator)
		for f in sim.Move_Flag {
			if f in m.flags {
				if strings.builder_len(flags) > 0 {fmt.sbprint(&flags, ",")}
				fmt.sbprintf(&flags, "%v", f)
			}
		}
		fs := strings.builder_len(flags) > 0 ? strings.to_string(flags) : "-"
		kind := "single"
		switch {
		case wake:
			kind = "wake"
		case .String_Link in m.flags:
			kind = "link"
		case m.chord != .None:
			kind = "chord"
		case m.level == .Absolute:
			kind = "graybox"
		}
		ab := sim.frame_advantage(m, .Blocked)
		hb := sim.frame_advantage(m, .Hit)
		cb := sim.frame_advantage(m, .Hit, true)
		fmt.printfln("%d\t%s\t%s\t%v\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%v\t%s\t%s\t%s\t%v\t%v", id, input, m.name, m.source, levels, sim.attack_row(root).startup, m.startup, m.active, m.recovery, sim.attack_total(m), m.blockstun, m.hitstun, m.ch_hitstun, ab, hb, cb, m.crush_from, m.crush_until, .Homing in m.flags, ls, fs, kind, m.dir, m.chord)
	}
}
