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

// The module N64.sv instantiates as `pll2` under MISTER_DE25: clk_vid from one of two fixed IOPLLs and a selector.
//   de25_pll_vid     (de25/vid_mhz)      48.684211 MHz, NTSC, +49.14 ppm from 48.6818182
//   de25_pll_vid_alt (de25/vid_alt_mhz)  49.655172 MHz, PAL, -27.34 ppm from 49.65653
// MPAL selects the NTSC PLL (SPEC 3.4). Both sit at HVIO sites on PLL_REFCLK, never on CLK_50M.

module pll2
(
	input  wire refclk,    // PLL_REFCLK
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
