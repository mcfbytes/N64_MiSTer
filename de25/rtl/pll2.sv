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

// N64.sv's `pll2` under MISTER_DE25: clk_vid from de25_pll_vid (NTSC) or de25_pll_vid_alt (PAL) by a selector,
// both fixed IOPLLs at HVIO sites on PLL_REFCLK, BF23 on route A (rates and ppm: de25/SPEC.md 3.2, MPAL 3.4).

module pll2
(
	input  wire refclk,    // PLL_REFCLK: BF23 (clk_br), never trimmed
	input  wire rst,       // PLL_REFRST
	input  wire clk_fab,   // CLK_50M: its first edges are the fabric's release
	input  wire pal,       // 1 selects the PAL PLL (any clock domain)
	output wire outclk_0,
	output wire locked_ntsc,
	output wire locked_pal
);

wire clk_ntsc, clk_pal;
de25_pll_vid     pll_vid    (.refclk(refclk), .rst(rst), .outclk_0(clk_ntsc), .locked(locked_ntsc));
de25_pll_vid_alt pll_vid_alt(.refclk(refclk), .rst(rst), .outclk_0(clk_pal),  .locked(locked_pal));

// Stage 2 has no clock edge before the release: the selector's enable opens on CLK_50M's second edge.
reg [1:0] rel = 2'b00;
always @(posedge clk_fab) rel <= {rel[0], 1'b1};

de25_clkmux sel_vid(.inclk0x(clk_ntsc), .inclk1x(clk_pal), .clkselect(pal), .ena(rel[1]), .outclk(outclk_0));

endmodule

`default_nettype wire
