// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll2.sv -- the N64 core's video clock on the DE25-Nano (de25/SPEC.md 3.2)
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program.  If not, see <https://www.gnu.org/licenses/>.
//============================================================================

`default_nettype none

// N64.sv's `pll2` under MISTER_DE25: clk_vid at the region's rate (de25/SPEC.md 3.2-3.4). NTSC is de25_pll_vid,
// cascaded from the core pll's clk_1x (de25/vid_casc); PAL and MPAL are fixed IOPLLs at HVIO sites on PLL_REFCLK.
// The MPAL PLL is built only with N64_DE25_MPAL (T20, with the 2-bit region); without it input 2 is tied low.

module pll2
(
	input  wire       refclk,      // PLL_REFCLK: BF23 (clk_br), never trimmed
	input  wire       rst,         // PLL_REFRST
	input  wire       clk_fab,     // CLK_50M: its first edges are the fabric's release
	input  wire       casc_ref,    // clk_1x, the core pll's outclk_0: the NTSC PLL's reference
	input  wire       casc_rst,    // the core IOPLL's own reset (pll's iopll_rst)
	input  wire       casc_permit, // the core pll's locked: the NTSC PLL calibrates after it
	input  wire [1:0] region,      // 0 NTSC, 1 PAL, 2 MPAL, 3 NTSC (as the DE10's cfg_block); any clock domain
	output wire       outclk_0,
	output wire       locked_ntsc,
	output wire       locked_pal,
	output wire       locked_mpal
);

wire clk_ntsc, clk_pal, clk_mpal;
de25_pll_vid      pll_vid     (.refclk(casc_ref), .rst(casc_rst), .permit_cal(casc_permit), .outclk_0(clk_ntsc),
                               .locked(locked_ntsc));
de25_pll_vid_alt  pll_vid_alt (.refclk(refclk), .rst(rst), .outclk_0(clk_pal),  .locked(locked_pal));
`ifdef N64_DE25_MPAL
de25_pll_vid_alt2 pll_vid_alt2(.refclk(refclk), .rst(rst), .outclk_0(clk_mpal), .locked(locked_mpal));
localparam [1:0] MPAL_SEL = 2'b10;
`else
assign clk_mpal = 1'b0;
assign locked_mpal = 1'b1;
localparam [1:0] MPAL_SEL = 2'b00;
`endif

// Stage 2 has no clock edge before the release: the selector's enable opens on CLK_50M's second edge.
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

// A tied-low input is never selected: a glitch-free switch away from a stopped clock never completes.
wire [1:0] sel = (region == 2'b11) ? 2'b00 : (region == 2'b10) ? MPAL_SEL : region;
de25_clkmux4 sel_vid(.inclk0x(clk_ntsc), .inclk1x(clk_pal), .inclk2x(clk_mpal), .inclk3x(1'b0), .clkselect(sel),
	.ena(rel[1]), .outclk(outclk_0));

endmodule

`default_nettype wire
