# SPDX-License-Identifier: GPL-3.0-or-later
# The N64 core's own constraints on the DE25-Nano (de25/SPEC.md 3.6), read after the shell's.
# Core clocks: de25_pll_core outclk0..3 (clk_1x, clk_93, clk_2x, SDRAM_CLK), one VCO, so related and timed as such.
# clk_vid is de25_pll_vid (NTSC) or de25_pll_vid_alt (PAL) through a selector: asynchronous to the core, and the
# two exclusive. Nothing is cut between clk_1x, clk_93 and clk_2x; the datacache relay's constraints come with T05.
set n64_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set n64_ntsc [get_clocks -nowarn {*|emu|pll2|pll_vid|de25_pll_vid_outclk*}]
set n64_pal  [get_clocks -nowarn {*|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*}]
if {[get_collection_size $n64_core] == 0 || [get_collection_size $n64_ntsc] == 0 || [get_collection_size $n64_pal] == 0} {
	post_message -type critical_warning "N64_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk*, *|emu|pll2|pll_vid|de25_pll_vid_outclk* or *|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*: clk_vid's crossings are timed as synchronous"
} else {
	set_clock_groups -asynchronous -group $n64_core -group [get_clocks {*|emu|pll2|pll_vid*|de25_pll_vid*_outclk*}]
	set_clock_groups -logically_exclusive -group $n64_ntsc -group $n64_pal
}

# the core PLL's locked, two flops into the SDRAM clock domain (N64.sv: sdram_init_sr; T09 adds it)
set_false_path -to [get_registers -nowarn {*|emu|sdram_init_sr[0]}]
# the three PLLs' locked, two flops into clk_1x (N64.sv: pll_unlocked_sr)
set_false_path -to [get_registers -nowarn {*|emu|pll_unlocked_sr[0]}]
