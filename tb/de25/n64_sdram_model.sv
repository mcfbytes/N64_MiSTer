// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/n64_sdram.sh's SDRAM chip pair (nCS selects), from PSX's psx_sdram_model: one clock, ideal phase, burst 2.
`timescale 1ns/1ps
module n64_sdram_model(input clk, input ncs, input nras, input ncas, input nwe, input [12:0] a, input [1:0] ba,
                       inout [15:0] dq);
reg [2:0] cl = 3'd2;
reg [12:0] row [0:7];
reg [15:0] mem [0:(1<<20)-1];
reg        mv  [0:(1<<20)-1];
reg [15:0] pd [0:4]; reg pv [0:4];
integer i;
reg [15:0] old;
initial begin for (i = 0; i < (1<<20); i = i + 1) mv[i] = 0; for (i = 0; i < 5; i = i + 1) pv[i] = 0; end
// rows 7 bits deep: the bench's rows are a function of their low 7 bits, so this index is exact for it
function [19:0] key(input c, input [1:0] b, input [12:0] r, input [9:0] col);
	begin key = {c, b, r[6:0], col}; end
endfunction
function [15:0] rdw(input c, input [1:0] b, input [12:0] r, input [9:0] col);
	reg [19:0] k; begin k = key(c,b,r,col); rdw = mv[k] ? mem[k] : ({k[7:0], k[15:8]} ^ 16'h5AC3); end
endfunction
wire [2:0] cmd = {nras, ncas, nwe};
assign dq = pv[0] ? pd[0] : 16'bz;
always @(posedge clk) begin
	for (i = 0; i < 4; i = i + 1) begin pd[i] <= pd[i+1]; pv[i] <= pv[i+1]; end
	pv[4] <= 0;
	case (cmd)
		3'b000: cl <= a[6:4];
		3'b011: row[{ncs, ba}] <= a;
		3'b101: begin   // READ, burst 2 sequential: the column's pair, wrapping inside it
			pd[cl-1] <= rdw(ncs, ba, row[{ncs, ba}], a[9:0]);                 pv[cl-1] <= 1;
			pd[cl]   <= rdw(ncs, ba, row[{ncs, ba}], {a[9:1], ~a[0]});        pv[cl]   <= 1;
		end
		3'b100: begin   // WRITE, single; A[12:11] are the byte masks
			old = rdw(ncs, ba, row[{ncs, ba}], a[9:0]);
			mv[key(ncs, ba, row[{ncs, ba}], a[9:0])] <= 1;
			mem[key(ncs, ba, row[{ncs, ba}], a[9:0])] <= {a[12] ? old[15:8] : dq[15:8], a[11] ? old[7:0] : dq[7:0]};
		end
		default: ;
	endcase
end
endmodule
