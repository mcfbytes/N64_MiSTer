// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  pll.sv -- the N64 core's clocks on the DE25-Nano (de25/SPEC.md 3.1)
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

// The module N64.sv instantiates as `pll` under MISTER_DE25: de25_pll_core from de25/core_mhz, one VCO, 50 MHz in.
// outclk_0 clk_1x 62.5, outclk_1 clk_93 93.75, outclk_2 clk_2x 125, outclk_3 62.5 at the swept phase (SDRAM_CLK).
// refclk is CLK_50M, which has no edge before the release: `por` holds the IOPLL in reset until 15 cycles later.

module pll
(
	input  wire refclk,
	input  wire rst,
	output wire outclk_0,
	output wire outclk_1,
	output wire outclk_2,
	output wire outclk_3,
	output wire locked
);

reg [3:0] por = 4'hF;
always @(posedge refclk) if (por != 4'd0) por <= por - 4'd1;

de25_pll_core pll_core(.refclk(refclk), .rst(rst | (por != 4'd0)), .outclk_0(outclk_0), .outclk_1(outclk_1),
	.outclk_2(outclk_2), .outclk_3(outclk_3), .locked(locked));

endmodule

`default_nettype wire
