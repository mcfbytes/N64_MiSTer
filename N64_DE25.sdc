# SPDX-License-Identifier: GPL-3.0-or-later
# The N64 core's own constraints on the DE25-Nano (de25/SPEC.md 3.6), read after the shell's.
# Core clocks: de25_pll_core outclk0..3 (clk_1x, clk_93, clk_2x, SDRAM_CLK), one VCO, so related and timed as such.
# clk_vid is de25_pll_vid (NTSC, cascaded from clk_1x), de25_pll_vid_alt (PAL) or de25_pll_vid_alt2 (MPAL) through a
# selector: asynchronous to the core, as on the DE10, and exclusive (MPAL only with N64_DE25_MPAL). Nothing is cut between clk_1x, clk_93
# and clk_2x; the datacache relay's one exception is below.
set n64_core [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk*}]
set n64_ntsc [get_clocks -nowarn {*|emu|pll2|pll_vid|de25_pll_vid_outclk*}]
set n64_pal  [get_clocks -nowarn {*|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*}]
# MPAL's PLL exists only with N64_DE25_MPAL (T20): a variable, so port-check's literal-name check skips it
set n64_mpal_pat {*|emu|pll2|pll_vid_alt2|de25_pll_vid_alt2_outclk*}
set n64_mpal [get_clocks -nowarn $n64_mpal_pat]
if {[get_collection_size $n64_core] == 0 || [get_collection_size $n64_ntsc] == 0 || [get_collection_size $n64_pal] == 0} {
	post_message -type critical_warning "N64_DE25.sdc: no clock *|emu|pll|pll_core|de25_pll_core_outclk*, *|emu|pll2|pll_vid|de25_pll_vid_outclk* or *|emu|pll2|pll_vid_alt|de25_pll_vid_alt_outclk*: clk_vid's crossings are timed as synchronous"
} else {
	set_clock_groups -asynchronous -group $n64_core -group [get_clocks {*|emu|pll2|pll_vid*|de25_pll_vid*_outclk*}]
	if {[get_collection_size $n64_mpal] == 0} {
		set_clock_groups -logically_exclusive -group $n64_ntsc -group $n64_pal
	} else {
		set_clock_groups -logically_exclusive -group $n64_ntsc -group $n64_pal -group $n64_mpal
	}
}

# PLL locked into clk_1x through two flops: rtl/sdram.sv's sdram_init_sr and N64.sv's pll_unlocked_sr
foreach n64_sr {{*|emu|sdram|sdram_init_sr[0]} {*|emu|pll_unlocked_sr[0]}} {
	set n64_r [get_registers -nowarn $n64_sr]
	if {[get_collection_size $n64_r] == 1} {
		set_false_path -to $n64_r
	} else {
		post_message -type critical_warning "N64_DE25.sdc: [get_collection_size $n64_r] registers match $n64_sr, 1 expected"
	}
}

# The data cache relay (de25/bench/t05-dcache.md): n64rl_xa/xd/xt load at the frame's 24 and 0 ns clk_2x edges only,
# so clk_93 samples them 8 ns or more later. 8 lanes x (10 + 8 + 1); n64rl_t93 -> n64rl_ps has no exception.
set n64_rl  [get_registers -nowarn {*n64rl_xa[*] *n64rl_xd[*] *n64rl_xt}]
set n64_c93 [get_clocks -nowarn {*|emu|pll|pll_core|de25_pll_core_outclk1}]
if {[get_collection_size $n64_rl] == 0 || [get_collection_size $n64_c93] != 1} {
	post_message -type critical_warning "N64_DE25.sdc: no data cache relay register *n64rl_xa/xd/xt or no clk_93: the relay is timed at 2.667 ns"
} else {
	if {[get_collection_size $n64_rl] != 152} {
		post_message -type critical_warning "N64_DE25.sdc: [get_collection_size $n64_rl] data cache relay registers, 152 expected"
	}
	post_message -type info "N64_DE25.sdc: data cache relay, [get_collection_size $n64_rl] registers to clk_93 at 8.000 ns"
	set_max_delay -from $n64_rl -to $n64_c93 8.000
}

# N64_DE25_DBGSTAT only: the debug overlay samples other clock domains into its dbgx_* registers (n64top gDbg1)
set n64_dbgx [get_registers -nowarn -nocase {*dbgx_*}]
if {[get_collection_size $n64_dbgx] > 0} {
	set_false_path -to $n64_dbgx
}
