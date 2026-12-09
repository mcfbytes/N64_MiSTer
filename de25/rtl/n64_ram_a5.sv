// SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//  n64_ram_a5.sv -- the N64 core's RAM cores on the DE25-Nano (Agilex 5)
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

// The N64 core's RAM cores behind de25/rtl/n64_ram_a5.vhd, one per instance shape (de25/SPEC.md 5.4).
// What each keeps from the Cyclone V original, and what not: de25/bench/t04-ram.md.

// Single clock, both ports read and write, BYTES lanes of BSIZE bits; M20K true dual-port.
module n64_a5_tdp #(
	parameter AW    = 8,
	parameter BYTES = 1,
	parameter BSIZE = 8
) (
	input  wire                   clk,
	input  wire                   en_a,
	input  wire [AW-1:0]          addr_a,
	input  wire [BYTES*BSIZE-1:0] d_a,
	input  wire                   we_a,
	input  wire [BYTES-1:0]       be_a,
	output reg  [BYTES*BSIZE-1:0] q_a,
	input  wire                   en_b,
	input  wire [AW-1:0]          addr_b,
	input  wire [BYTES*BSIZE-1:0] d_b,
	input  wire                   we_b,
	input  wire [BYTES-1:0]       be_b,
	output reg  [BYTES*BSIZE-1:0] q_b
);

(* ramstyle = "M20K, no_rw_check" *) reg [BYTES*BSIZE-1:0] mem [0:2**AW-1];
integer i;

// zero at configuration, as the originals (power_up_uninitialized FALSE)
initial begin
	for (i = 0; i < 2**AW; i = i + 1) mem[i] = 0;
	q_a = 0;
	q_b = 0;
end

always @(posedge clk) if (en_a) begin
	for (i = 0; i < BYTES; i = i + 1) begin
		if (we_a && be_a[i]) begin
			mem[addr_a][i*BSIZE +: BSIZE] <= d_a[i*BSIZE +: BSIZE];
			q_a[i*BSIZE +: BSIZE] <= d_a[i*BSIZE +: BSIZE];
		end else q_a[i*BSIZE +: BSIZE] <= mem[addr_a][i*BSIZE +: BSIZE];
	end
end

always @(posedge clk) if (en_b) begin
	for (i = 0; i < BYTES; i = i + 1) begin
		if (we_b && be_b[i]) begin
			mem[addr_b][i*BSIZE +: BSIZE] <= d_b[i*BSIZE +: BSIZE];
			q_b[i*BSIZE +: BSIZE] <= d_b[i*BSIZE +: BSIZE];
		end else q_b[i*BSIZE +: BSIZE] <= mem[addr_b][i*BSIZE +: BSIZE];
	end
end

endmodule


// Simple dual-port, write on wclk and read on rclk (may be one clock); either side may be the wider one.
// Quartus Prime Pro's mixed-width template: a row of narrow lanes.
module n64_a5_sdp #(
	parameter WAW = 8,
	parameter WDW = 8,
	parameter RAW = 8,
	parameter RDW = 8
) (
	input  wire           wclk,
	input  wire           wen,
	input  wire           we,
	input  wire [WAW-1:0] waddr,
	input  wire [WDW-1:0] wdata,
	input  wire           rclk,
	input  wire           ren,
	input  wire [RAW-1:0] raddr,
	output reg  [RDW-1:0] q
);

integer i;
initial q = 0;

generate
if (WDW >= RDW) begin : g_ww
	localparam R = WDW / RDW;
	localparam LB = RAW - WAW;
	(* ramstyle = "M20K, no_rw_check" *) reg [R-1:0][RDW-1:0] sdp_mem [0:2**WAW-1];
	initial for (i = 0; i < 2**WAW; i = i + 1) sdp_mem[i] = 0;
	always @(posedge wclk) if (wen && we) sdp_mem[waddr] <= wdata;
	if (LB == 0) begin : g_eq
		always @(posedge rclk) if (ren) q <= sdp_mem[raddr];
	end else begin : g_mixed
		always @(posedge rclk) if (ren) q <= sdp_mem[raddr[RAW-1:LB]][raddr[LB-1:0]];
	end
end else begin : g_wr
	localparam R = RDW / WDW;
	localparam LB = WAW - RAW;
	(* ramstyle = "M20K, no_rw_check" *) reg [R-1:0][WDW-1:0] sdp_mem [0:2**RAW-1];
	initial for (i = 0; i < 2**RAW; i = i + 1) sdp_mem[i] = 0;
	always @(posedge wclk) if (wen && we) sdp_mem[waddr[WAW-1:LB]][waddr[LB-1:0]] <= wdata;
	always @(posedge rclk) if (ren) q <= sdp_mem[raddr];
end
endgenerate

endmodule


// Single clock, wide port W and narrow port N, both read and write: WDW / NDW lanes of n64_a5_tdp;
// N writes the lane its address names and reads it through a multiplexer.
module n64_a5_tdp_mixed #(
	parameter WAW = 4,
	parameter WDW = 32,
	parameter NAW = 6,
	parameter NDW = 8
) (
	input  wire           clk,
	input  wire           en_w,
	input  wire [WAW-1:0] addr_w,
	input  wire [WDW-1:0] d_w,
	input  wire           we_w,
	output wire [WDW-1:0] q_w,
	input  wire           en_n,
	input  wire [NAW-1:0] addr_n,
	input  wire [NDW-1:0] d_n,
	input  wire           we_n,
	output wire [NDW-1:0] q_n
);

localparam R  = WDW / NDW;
localparam LB = NAW - WAW;

wire [LB-1:0]  lane = addr_n[LB-1:0];
reg  [LB-1:0]  lane_q = 0;
wire [WDW-1:0] q_lanes;

always @(posedge clk) if (en_n) lane_q <= lane;

genvar k;
generate
for (k = 0; k < R; k = k + 1) begin : g_lane
	n64_a5_tdp #(.AW(WAW), .BYTES(1), .BSIZE(NDW)) ram (
		.clk(clk),
		.en_a(en_w), .addr_a(addr_w), .d_a(d_w[k*NDW +: NDW]), .we_a(we_w), .be_a(1'b1), .q_a(q_w[k*NDW +: NDW]),
		.en_b(en_n), .addr_b(addr_n[NAW-1:LB]), .d_b(d_n), .we_b(we_n && lane == k), .be_b(1'b1),
		.q_b(q_lanes[k*NDW +: NDW])
	);
end
endgenerate

assign q_n = q_lanes[lane_q*NDW +: NDW];

endmodule


// Simple dual-port, one width, byte enables on the write port (wclk), the read port on rclk.
module n64_a5_sdp_be #(
	parameter AW    = 8,
	parameter BYTES = 4
) (
	input  wire               wclk,
	input  wire               wen,
	input  wire               we,
	input  wire [BYTES-1:0]   be,
	input  wire [AW-1:0]      waddr,
	input  wire [BYTES*8-1:0] wdata,
	input  wire               rclk,
	input  wire               ren,
	input  wire [AW-1:0]      raddr,
	output reg  [BYTES*8-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [BYTES-1:0][7:0] be_mem [0:2**AW-1];
integer i;

initial begin
	for (i = 0; i < 2**AW; i = i + 1) be_mem[i] = 0;
	q = 0;
end

always @(posedge wclk) if (wen && we) begin
	for (i = 0; i < BYTES; i = i + 1) if (be[i]) be_mem[waddr][i] <= wdata[i*8 +: 8];
end

always @(posedge rclk) if (ren) q <= be_mem[raddr];

endmodule


// Single port with byte enables, the address registered and read through: a write reads its new bytes and the
// masked bytes' old ones.
module n64_a5_spram_be #(
	parameter AW    = 8,
	parameter BYTES = 8
) (
	input  wire               clk,
	input  wire               en,
	input  wire [AW-1:0]      addr,
	input  wire [BYTES*8-1:0] d,
	input  wire               we,
	input  wire [BYTES-1:0]   be,
	output wire [BYTES*8-1:0] q
);

(* ramstyle = "M20K, no_rw_check" *) reg [BYTES-1:0][7:0] sp_mem [0:2**AW-1];
reg [AW-1:0] addr_q = 0;
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) sp_mem[i] = 0;

always @(posedge clk) if (en) begin
	for (i = 0; i < BYTES; i = i + 1) if (we && be[i]) sp_mem[addr][i] <= d[i*8 +: 8];
	addr_q <= addr;
end

assign q = sp_mem[addr_q];

endmodule


// RSP IMEM: wide port W reads and writes with byte enables, narrow port N only reads, one clock. Two copies written
// by W: a single-port RAM read by W, and lanes of n64_a5_sdp_be read by N.
module n64_a5_tdp_be #(
	parameter WAW = 9,
	parameter WDW = 64,
	parameter NAW = 10,
	parameter NDW = 32
) (
	input  wire             clk,
	input  wire             en_w,
	input  wire [WAW-1:0]   addr_w,
	input  wire [WDW-1:0]   d_w,
	input  wire             we_w,
	input  wire [WDW/8-1:0] be_w,
	output wire [WDW-1:0]   q_w,
	input  wire             en_n,
	input  wire [NAW-1:0]   addr_n,
	output wire [NDW-1:0]   q_n
);

localparam R  = WDW / NDW;
localparam LB = NAW - WAW;
localparam NB = NDW / 8;

n64_a5_spram_be #(.AW(WAW), .BYTES(WDW/8)) copy_w (
	.clk(clk), .en(en_w), .addr(addr_w), .d(d_w), .we(we_w), .be(be_w), .q(q_w)
);

reg  [LB-1:0]  lane_q = 0;
wire [WDW-1:0] q_lanes;
always @(posedge clk) if (en_n) lane_q <= addr_n[LB-1:0];

genvar k;
generate
for (k = 0; k < R; k = k + 1) begin : g_lane
	n64_a5_sdp_be #(.AW(WAW), .BYTES(NB)) ram (
		.wclk(clk), .wen(en_w), .we(we_w), .be(be_w[k*NB +: NB]), .waddr(addr_w), .wdata(d_w[k*NDW +: NDW]),
		.rclk(clk), .ren(en_n), .raddr(addr_n[NAW-1:LB]), .q(q_lanes[k*NDW +: NDW])
	);
end
endgenerate

assign q_n = q_lanes[lane_q*NDW +: NDW];

endmodule


// RamMLAB: write registered, read asynchronous from ra, as the original altdpram.
module n64_a5_mlab #(
	parameter W  = 8,
	parameter AW = 5
) (
	input  wire          clk,
	input  wire          we,
	input  wire [W-1:0]  d,
	input  wire [AW-1:0] wa,
	input  wire [AW-1:0] ra,
	output wire [W-1:0]  q
);

(* ramstyle = "MLAB, no_rw_check" *) reg [W-1:0] mlab_mem [0:2**AW-1];
integer i;

initial for (i = 0; i < 2**AW; i = i + 1) mlab_mem[i] = 0;

always @(posedge clk) if (we) mlab_mem[wa] <= d;

assign q = mlab_mem[ra];

endmodule

`default_nettype wire
