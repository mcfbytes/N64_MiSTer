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

// N64.sv's `pll` under MISTER_DE25: de25_pll_core (de25/core_mhz) gives clk_1x, clk_93, clk_2x and the SDRAM clock.
// refclk is CLK_50M, with no edge before the release: `por` holds the IOPLL in reset until 15 cycles after it.
// It is also the upstream of pll2's NTSC PLL (de25/vid_casc), which takes clk_93 and this IOPLL's reset.

module pll
(
	input  wire refclk,
	input  wire rst,
	output wire outclk_0,
	output wire outclk_1,
	output wire outclk_2,
	output wire outclk_3,
	output wire locked,
	output wire iopll_rst   // de25_pll_core's reset, for pll2's cascaded NTSC PLL
);

reg [3:0] por = 4'hF;
always @(posedge refclk) if (por != 4'd0) por <= por - 4'd1;

assign iopll_rst = rst | (por != 4'd0);
de25_pll_core pll_core(.refclk(refclk), .rst(iopll_rst), .outclk_0(outclk_0), .outclk_1(outclk_1),
	.outclk_2(outclk_2), .outclk_3(outclk_3), .locked(locked));

endmodule

`default_nettype wire
