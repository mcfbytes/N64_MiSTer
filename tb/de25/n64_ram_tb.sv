// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of de25/rtl/n64_ram_a5.sv (tb/de25/n64_ram.sh): each form at every N64 site shape against Intel's model of the
// Cyclone V original, random traffic; mixed-port read-during-write (DONT_CARE in the originals) is skipped.
`timescale 1ns/1ps

// The original dpram/dpram_dif/dpram_dif_be: altsyncram BIDIR_DUAL_PORT, as rtl/dpram.vhd.
module ref_dpram #(parameter AW = 8, DW = 8, AWB = AW, DWB = DW, BEA = 1, BEB = 1) (
	input clock_a, clken_a, input [AW-1:0] address_a, input [DW-1:0] data_a, input wren_a, input [BEA-1:0] byteena_a,
	output [DW-1:0] q_a,
	input clock_b, clken_b, input [AWB-1:0] address_b, input [DWB-1:0] data_b, input wren_b,
	input [BEB-1:0] byteena_b, output [DWB-1:0] q_b);
	altsyncram #(.address_reg_b("CLOCK1"), .clock_enable_input_a("NORMAL"), .clock_enable_input_b("NORMAL"),
		.clock_enable_output_a("BYPASS"), .clock_enable_output_b("BYPASS"), .indata_reg_b("CLOCK1"),
		.intended_device_family("Cyclone V"), .lpm_type("altsyncram"), .numwords_a(2**AW), .numwords_b(2**AWB),
		.operation_mode("BIDIR_DUAL_PORT"), .outdata_aclr_a("NONE"), .outdata_aclr_b("NONE"),
		.outdata_reg_a("UNREGISTERED"), .outdata_reg_b("UNREGISTERED"), .power_up_uninitialized("FALSE"),
		.read_during_write_mode_port_a("NEW_DATA_NO_NBE_READ"), .read_during_write_mode_port_b("NEW_DATA_NO_NBE_READ"),
		.widthad_a(AW), .widthad_b(AWB), .width_a(DW), .width_b(DWB), .byte_size(8),
		.width_byteena_a(BEA), .width_byteena_b(BEB), .wrcontrol_wraddress_reg_b("CLOCK1"))
	r(.address_a(address_a), .address_b(address_b), .clock0(clock_a), .clock1(clock_b), .clocken0(clken_a),
	  .clocken1(clken_b), .data_a(data_a), .data_b(data_b), .wren_a(wren_a), .wren_b(wren_b), .byteena_a(byteena_a),
	  .byteena_b(byteena_b), .q_a(q_a), .q_b(q_b));
endmodule

// Compare helper: bits the reference leaves undefined (x) are not compared.
module cmp_unit;
	integer errors = 0, compares = 0, skipped = 0;
	task automatic check(input string name, input [127:0] got, input [127:0] want, input integer w, input skip);
		integer j; reg bad;
		if (skip) skipped = skipped + 1;
		else begin
			compares = compares + 1;
			bad = 0;
			for (j = 0; j < w; j = j + 1) if (want[j] !== 1'bx && got[j] !== want[j]) bad = 1;
			if (bad) begin
				errors = errors + 1;
				if (errors <= 3) $display("%t %s: got %h want %h", $time, name, got, want);
			end
		end
	endtask
endmodule

`define SKIP 1.0   // skip only a read at the edge of a write to its address by the other port

// dpram, one clock, both ports write: n64_a5_tdp.
module case_tdp #(parameter AW = 5, DW = 16, parameter string NAME = "tdp") (input clk);
	cmp_unit c();
	reg en_a = 1, en_b = 1, we_a = 0, we_b = 0; reg [AW-1:0] ad_a = 0, ad_b = 0; reg [DW-1:0] d_a = 0, d_b = 0;
	wire [DW-1:0] qa, qb, ra, rb;
	real tw [0:2**AW-1];
	reg sa = 0, sb = 0, live = 0;
	integer i;
	n64_a5_tdp #(.AW(AW), .BYTES(1), .BSIZE(DW)) dut(.clk(clk), .en_a(en_a), .addr_a(ad_a), .d_a(d_a), .we_a(we_a),
		.be_a(1'b1), .q_a(qa), .en_b(en_b), .addr_b(ad_b), .d_b(d_b), .we_b(we_b), .be_b(1'b1), .q_b(qb));
	ref_dpram #(.AW(AW), .DW(DW)) rf(.clock_a(clk), .clken_a(en_a), .address_a(ad_a), .data_a(d_a), .wren_a(we_a),
		.byteena_a(1'b1), .q_a(ra), .clock_b(clk), .clken_b(en_b), .address_b(ad_b), .data_b(d_b), .wren_b(we_b),
		.byteena_b(1'b1), .q_b(rb));
	initial for (i = 0; i < 2**AW; i = i + 1) tw[i] = -1000;
	always @(posedge clk) begin
		if (en_a) sa = ((we_b && en_b && ad_b == ad_a) || ($realtime - tw[ad_a] < `SKIP));
		if (en_b) sb = ((we_a && en_a && ad_a == ad_b) || ($realtime - tw[ad_b] < `SKIP));
		if (en_a && we_a) tw[ad_a] = $realtime;
		if (en_b && we_b) tw[ad_b] = $realtime;
		#1;
		if (live) begin c.check({NAME, ".a"}, qa, ra, DW, sa); c.check({NAME, ".b"}, qb, rb, DW, sb); end
		live <= 1;
		en_a <= ($random % 4) != 0; en_b <= ($random % 4) != 0; we_a <= $random; we_b <= ($random % 3) == 0;
		ad_a <= $random % 8; ad_b <= $random % 8; d_a <= {$random, $random}; d_b <= {$random, $random};
		if (($random % 5) == 0) begin ad_a <= $random; ad_b <= $random; end
		#0.1 if (we_a && we_b && ad_a == ad_b) we_b <= 0;
	end
endmodule

// dpram / dpram_dif with A writing and B reading: n64_a5_sdp, one clock or two, either side wider.
module case_sdp #(parameter WAW = 8, WDW = 8, RAW = 8, RDW = 8, parameter string NAME = "sdp") (input wclk, rclk);
	cmp_unit c();
	localparam WIDE_W = WDW >= RDW;
	localparam LB = WIDE_W ? RAW - WAW : WAW - RAW;
	localparam WORDS = WIDE_W ? 2**WAW : 2**RAW;
	reg wen = 1, we = 0, ren = 1; reg [WAW-1:0] wa = 0; reg [RAW-1:0] ra = 0; reg [WDW-1:0] wd = 0;
	wire [RDW-1:0] q, rq; wire [WDW-1:0] unused;
	real tw [0:WORDS-1];
	integer i;
	n64_a5_sdp #(.WAW(WAW), .WDW(WDW), .RAW(RAW), .RDW(RDW)) dut(.wclk(wclk), .wen(wen), .we(we), .waddr(wa),
		.wdata(wd), .rclk(rclk), .ren(ren), .raddr(ra), .q(q));
	ref_dpram #(.AW(WAW), .DW(WDW), .AWB(RAW), .DWB(RDW)) rf(.clock_a(wclk), .clken_a(wen), .address_a(wa),
		.data_a(wd), .wren_a(we), .byteena_a(1'b1), .q_a(unused), .clock_b(rclk), .clken_b(ren), .address_b(ra),
		.data_b({RDW{1'b0}}), .wren_b(1'b0), .byteena_b(1'b1), .q_b(rq));
	initial for (i = 0; i < WORDS; i = i + 1) tw[i] = -1000;
	always @(posedge wclk) begin
		if (wen && we) tw[WIDE_W ? wa : wa >> LB] = $realtime;
		#1 wen <= ($random % 4) != 0; we <= $random; wd <= {$random, $random};
		wa <= ($random % 5) == 0 ? $random : $random % (WIDE_W ? 8 : 8 << LB);
	end
	reg live = 0, s = 0;
	always @(posedge rclk) begin
		#0.5 if (ren) s = ($realtime - 0.5 - tw[WIDE_W ? ra >> LB : ra] < `SKIP);
		#1;
		if (live) c.check(NAME, q, rq, RDW, s);
		live <= 1;
		ren <= ($random % 4) != 0;
		ra <= ($random % 5) == 0 ? $random : $random % (WIDE_W ? 8 << LB : 8);
	end
endmodule

// dpram_dif, one clock, both ports read and write, A wide: n64_a5_tdp_mixed.
module case_mixed #(parameter WAW = 4, WDW = 32, NAW = 6, NDW = 8, parameter string NAME = "mixed") (input clk);
	cmp_unit c();
	localparam LB = NAW - WAW;
	reg ew = 1, en = 1, ww = 0, wn = 0; reg [WAW-1:0] aw = 0; reg [NAW-1:0] an = 0; reg [WDW-1:0] dw = 0;
	reg [NDW-1:0] dn = 0;
	wire [WDW-1:0] qw, rw; wire [NDW-1:0] qn, rn;
	n64_a5_tdp_mixed #(.WAW(WAW), .WDW(WDW), .NAW(NAW), .NDW(NDW)) dut(.clk(clk), .en_w(ew), .addr_w(aw), .d_w(dw),
		.we_w(ww), .q_w(qw), .en_n(en), .addr_n(an), .d_n(dn), .we_n(wn), .q_n(qn));
	ref_dpram #(.AW(WAW), .DW(WDW), .AWB(NAW), .DWB(NDW)) rf(.clock_a(clk), .clken_a(ew), .address_a(aw), .data_a(dw),
		.wren_a(ww), .byteena_a(1'b1), .q_a(rw), .clock_b(clk), .clken_b(en), .address_b(an), .data_b(dn),
		.wren_b(wn), .byteena_b(1'b1), .q_b(rn));
	real tww [0:2**WAW-1], twn [0:2**WAW-1];
	integer i;
	initial for (i = 0; i < 2**WAW; i = i + 1) begin tww[i] = -1000; twn[i] = -1000; end
	reg live = 0, sw = 0, sn = 0;
	always @(posedge clk) begin
		if (ew) sw = ((wn && en && an[NAW-1:LB] == aw) || $realtime - twn[aw] < `SKIP);
		if (en) sn = ((ww && ew && an[NAW-1:LB] == aw) || $realtime - tww[an[NAW-1:LB]] < `SKIP);
		if (ew && ww) tww[aw] = $realtime;
		if (en && wn) twn[an[NAW-1:LB]] = $realtime;
		#1;
		if (live) begin c.check({NAME, ".w"}, qw, rw, WDW, sw); c.check({NAME, ".n"}, qn, rn, NDW, sn); end
		live <= 1;
		ew <= ($random % 4) != 0; en <= ($random % 4) != 0; ww <= ($random % 3) == 0; wn <= $random;
		aw <= $random % 4; an <= $random % (4 << LB); dw <= {$random, $random}; dn <= $random;
		#0.1 if (ww && wn && an[NAW-1:LB] == aw) wn <= 0;
	end
endmodule

// dpram_dif_be, RSP IMEM: A wide reads and writes with byte enables, B narrow reads: n64_a5_tdp_be.
module case_be #(parameter WAW = 9, WDW = 64, NAW = 10, NDW = 32, parameter string NAME = "tdp_be") (input clk);
	cmp_unit c();
	localparam LB = NAW - WAW;
	reg ew = 1, en = 1, ww = 0; reg [WAW-1:0] aw = 0; reg [NAW-1:0] an = 0; reg [WDW-1:0] dw = 0;
	reg [WDW/8-1:0] be = 0;
	wire [WDW-1:0] qw, rw; wire [NDW-1:0] qn, rn;
	n64_a5_tdp_be #(.WAW(WAW), .WDW(WDW), .NAW(NAW), .NDW(NDW)) dut(.clk(clk), .en_w(ew), .addr_w(aw), .d_w(dw),
		.we_w(ww), .be_w(be), .q_w(qw), .en_n(en), .addr_n(an), .q_n(qn));
	ref_dpram #(.AW(WAW), .DW(WDW), .AWB(NAW), .DWB(NDW), .BEA(WDW/8), .BEB(NDW/8)) rf(.clock_a(clk), .clken_a(ew),
		.address_a(aw), .data_a(dw), .wren_a(ww), .byteena_a(be), .q_a(rw), .clock_b(clk), .clken_b(en),
		.address_b(an), .data_b({NDW{1'b0}}), .wren_b(1'b0), .byteena_b({NDW/8{1'b0}}), .q_b(rn));
	real tww [0:2**WAW-1];
	integer i;
	initial for (i = 0; i < 2**WAW; i = i + 1) tww[i] = -1000;
	reg live = 0, sn = 0;
	always @(posedge clk) begin
		if (en) sn = ((ww && ew && an[NAW-1:LB] == aw) || $realtime - tww[an[NAW-1:LB]] < `SKIP);
		if (ew && ww) tww[aw] = $realtime;
		#1;
		if (live) begin c.check({NAME, ".w"}, qw, rw, WDW, 1'b0); c.check({NAME, ".n"}, qn, rn, NDW, sn); end
		live <= 1;
		ew <= ($random % 4) != 0; en <= ($random % 4) != 0; ww <= $random; be <= $random;
		if (($random % 4) == 0) be <= {WDW/8{1'b1}};
		aw <= ($random % 5) == 0 ? $random : $random % 4; an <= ($random % 5) == 0 ? $random : $random % (4 << LB);
		dw <= {$random, $random};
	end
endmodule

// RamMLAB: registered write, asynchronous read, against altdpram; read compared at the edge and mid-cycle.
module case_mlab #(parameter W = 32, AW = 5, parameter string NAME = "mlab") (input clk);
	cmp_unit c();
	reg we = 0; reg [AW-1:0] wa = 0, ra = 0; reg [W-1:0] d = 0;
	wire [W-1:0] q, rq;
	n64_a5_mlab #(.W(W), .AW(AW)) dut(.clk(clk), .we(we), .d(d), .wa(wa), .ra(ra), .q(q));
	altdpram #(.indata_aclr("OFF"), .indata_reg("INCLOCK"), .intended_device_family("Cyclone V"),
		.lpm_type("altdpram"), .ram_block_type("MLAB"), .outdata_aclr("OFF"), .outdata_reg("UNREGISTERED"),
		.rdaddress_aclr("OFF"), .rdaddress_reg("UNREGISTERED"), .rdcontrol_aclr("OFF"), .rdcontrol_reg("UNREGISTERED"),
		.read_during_write_mode_mixed_ports("CONSTRAINED_DONT_CARE"), .width(W), .widthad(AW), .width_byteena(1),
		.wraddress_aclr("OFF"), .wraddress_reg("INCLOCK"), .wrcontrol_aclr("OFF"), .wrcontrol_reg("INCLOCK"))
	rf(.data(d), .inclock(clk), .outclock(clk), .rdaddress(ra), .wraddress(wa), .wren(we), .q(rq), .aclr(1'b0),
	   .byteena(1'b1), .inclocken(1'b1), .outclocken(1'b1), .rdaddressstall(1'b0), .rden(1'b1),
	   .wraddressstall(1'b0));
	reg live = 0;
	always @(posedge clk) begin
		#1;
		if (live) c.check(NAME, q, rq, W, 1'b0);
		live <= 1;
		we <= $random; wa <= ($random % 3) == 0 ? $random : $random % 8; d <= {$random, $random, $random, $random};
		#4 ra = ($random % 3) == 0 ? $random : $random % 8;
		#1 if (live) c.check({NAME, ".mid"}, q, rq, W, we && ra == wa);
	end
endmodule

module n64_ram_tb;

localparam real T = 16.0 * 20000;   // 20000 clk1x cycles
reg clk1 = 0, clk2 = 0, clk93 = 0, clkv = 0;
// clk1x 16 ns, clk2x 8 ns, clk93 10.667 ns (3 per 32 ns frame), rising edges aligned at the frame; clkv unrelated.
always begin clk2 = 1; #4; clk2 = 0; #4; end
always begin clk1 = 1; #8; clk1 = 0; #8; end
always begin clk93 = 1; #5.333; clk93 = 0; #5.334; clk93 = 1; #5.333; clk93 = 0; #5.334; clk93 = 1; #5.333;
	clk93 = 0; #5.333; end
always begin #3.1; clkv = 1; #10.3; clkv = 0; #10.2; end

// dpram, both ports write, one clock (PI_DD x4, RSP DMEM)
case_tdp #(5, 16, "dpram(5,16)")  t0(clk1);
case_tdp #(8, 8,  "dpram(8,8)")   t1(clk1);
// dpram, A writes, B reads
case_sdp #(5, 64, 5, 64,   "dpram(5,64) 2x>1x")   s0(clk2, clk1);
case_sdp #(6, 32, 6, 32,   "dpram(6,32)")         s1(clk1, clk1);
case_sdp #(8, 16, 8, 16,   "dpram(8,16)")         s2(clk1, clk1);
case_sdp #(9, 22, 9, 22,   "dpram(9,22) 93")      s3(clk93, clk93);
case_sdp #(11, 24, 11, 24, "dpram(11,24)")        s4(clk1, clk1);
case_sdp #(11, 24, 11, 24, "dpram(11,24) 1x>vid") s5(clk1, clkv);
// dpram_dif, A writes, B reads
case_sdp #(6, 16, 5, 32,   "dif(6,16,5,32)")          d0(clk1, clk1);
case_sdp #(6, 32, 10, 2,   "dif(6,32,10,2)")          d1(clk1, clk1);
case_sdp #(8, 32, 8, 32,   "dif(8,32,8,32)")          d2(clk1, clk1);
case_sdp #(9, 64, 10, 32,  "dif(9,64,10,32) 2x>1x")   d3(clk2, clk1);
case_sdp #(10, 64, 11, 32, "dif(10,64,11,32) 2x>1x")  d4(clk2, clk1);
case_sdp #(10, 64, 12, 16, "dif(10,64,12,16) 2x>1x")  d5(clk2, clk1);
case_sdp #(11, 64, 12, 32, "dif(11,64,12,32) 2x>93")  d6(clk2, clk93);
// dpram_dif, both ports read and write, one clock
case_mixed #(4, 32, 6, 8,  "dif(4,32,6,8)")   m0(clk1);
case_mixed #(7, 32, 8, 16, "dif(7,32,8,16)")  m1(clk1);
case_mixed #(9, 32, 11, 8, "dif(9,32,11,8)")  m2(clk1);
// dpram_dif_be
case_be #(9, 64, 10, 32, "dif_be(9,64,10,32)") b0(clk1);
// RamMLAB
case_mlab #(47, 3,  "mlab(47,3)")   l0(clk93);
case_mlab #(32, 5,  "mlab(32,5)")   l1(clk93);
case_mlab #(8, 5,   "mlab(8,5)")    l2(clk1);
case_mlab #(101, 5, "mlab(101,5)")  l3(clk93);
case_mlab #(21, 9,  "mlab(21,9)")   l4(clk93);
case_mlab #(108, 3, "mlab(108,3)")  l5(clk93);

integer e, n, k;
`define SUM(u) e = e + u.c.errors; n = n + u.c.compares; k = k + u.c.skipped; \
	if (u.c.errors) $display("  %m: errors in instance %s", `"u`");
initial begin
	#(T);
	e = 0; n = 0; k = 0;
	`SUM(t0) `SUM(t1) `SUM(s0) `SUM(s1) `SUM(s2) `SUM(s3) `SUM(s4) `SUM(s5)
	`SUM(d0) `SUM(d1) `SUM(d2) `SUM(d3) `SUM(d4) `SUM(d5) `SUM(d6)
	`SUM(m0) `SUM(m1) `SUM(m2) `SUM(b0) `SUM(l0) `SUM(l1) `SUM(l2) `SUM(l3) `SUM(l4) `SUM(l5)
	$display("compares %0d, skipped %0d (mixed-port read-during-write), errors %0d", n, k, e);
	if (e == 0 && n > 0) $display("PASS n64_ram_a5 %0d", n);
	else $display("FAIL n64_ram_a5");
	$finish;
end

endmodule
