// SPDX-License-Identifier: GPL-3.0-or-later
// tb/de25/n64_sdram.sh's bench: rtl/sdram.sv as the DE10 reads it (A) and with MISTER_DE25 (B), one stimulus.
`timescale 1ns/1ps
// B is checked: a scoreboard of its read data; tRCD 2 on its pins; no READ or WRITE into a bank whose auto precharge
// has begun; ACTIVE 4 and REFRESH 3 clocks after a WRITE with auto precharge. A (the DE10's) only counts its own.
module n64_sdram_tb;
parameter N = 200000;      // requests, all channels together
parameter STRICT = 1;      // kept for tb/de25/n64_sdram.sh's command line; nothing reads it
reg clk = 0;
always #8 clk = ~clk;      // 62.5 MHz

// B synchronises init itself (2 flops); A gets the same 2-flop delay here, as N64.sv's DE10 init has none.
reg init = 1; reg [1:0] init_d = 2'b11;
always @(posedge clk) init_d <= {init_d[0], init};

reg [26:0] ch1_addr = 0; reg [31:0] ch1_din = 0; reg ch1_req = 0, ch1_rnw = 1; reg [3:0] ch1_be = 0;
reg [26:0] ch2_addr = 0; reg [31:0] ch2_din = 0; reg ch2_req = 0, ch2_rnw = 1;
reg [26:0] ch3_addr = 0; reg [15:0] ch3_din = 0; reg ch3_req = 0, ch3_rnw = 1;

`define DUT(X) \
wire [15:0] X``_dq; wire [12:0] X``_a; wire [1:0] X``_ba; wire X``_cs, X``_we, X``_ras, X``_cas, X``_cke, X``_dqml, X``_dqmh; \
wire [31:0] X``_d1, X``_d2; wire [15:0] X``_d3; wire X``_r1, X``_rp1, X``_r2, X``_r3; \
n64_sdram_model X``_m(.clk(clk), .ncs(X``_cs), .nras(X``_ras), .ncas(X``_cas), .nwe(X``_we), .a(X``_a), .ba(X``_ba), .dq(X``_dq));
`define PORTS(X) \
     .SDRAM_DQ(X``_dq), .SDRAM_A(X``_a), .SDRAM_DQML(X``_dqml), .SDRAM_DQMH(X``_dqmh), .SDRAM_BA(X``_ba), .SDRAM_nCS(X``_cs), \
     .SDRAM_nWE(X``_we), .SDRAM_nRAS(X``_ras), .SDRAM_nCAS(X``_cas), .SDRAM_CKE(X``_cke), \
     .ch1_addr(ch1_addr), .ch1_dout(X``_d1), .ch1_din(ch1_din), .ch1_req(ch1_req), .ch1_rnw(ch1_rnw), .ch1_be(ch1_be), \
     .ch1_ready(X``_r1), .ch1_reqprocessed(X``_rp1), \
     .ch2_addr(ch2_addr), .ch2_dout(X``_d2), .ch2_din(ch2_din), .ch2_req(ch2_req), .ch2_rnw(ch2_rnw), .ch2_ready(X``_r2), \
     .ch3_addr(ch3_addr), .ch3_dout(X``_d3), .ch3_din(ch3_din), .ch3_req(ch3_req), .ch3_rnw(ch3_rnw), .ch3_ready(X``_r3)

`DUT(A)
`DUT(B)
wire B_sclk;
sdram_a A(.init(init_d[1]), .clk(clk), `PORTS(A));
sdram_b B(.init(init), .clk(clk), .clk_sdram(clk), .SDRAM_CLK(B_sclk), `PORTS(B));

// SDRAM_CLK, every clock
integer errs = 0, cyc = 0;
always @(posedge clk) if (!init_d[1]) begin
	cyc <= cyc + 1;
	if (B_sclk !== clk) begin errs = errs + 1; $display("DIFF SDRAM_CLK is not clk_sdram at t=%0t", $time); end
end

// Auto precharge on each side's pins: a READ or WRITE with A10 starts its bank's precharge. Using that bank again
// before an ACTIVE is a violation (APUSE); so are an ACTIVE under 4 clocks and a REFRESH of its chip under 3 clocks
// after a WRITE with A10 (TDAL: tWR + tRP at 62.5 MHz, the margins the DE10 text gives its first write beat).
`define APCHK(X, NAME) \
integer X``_apc [0:7]; reg X``_app [0:7]; reg X``_apw [0:7]; integer X``_apuse = 0, X``_tdal = 0, X``_apn = 0, X``_j; \
initial for (X``_j = 0; X``_j < 8; X``_j = X``_j + 1) begin X``_app[X``_j] = 0; X``_apw[X``_j] = 0; X``_apc[X``_j] = 0; end \
always @(posedge clk) if (!init_d[1] && X``_cke !== 1'b0) begin \
	if ({X``_ras, X``_cas, X``_we} == 3'b101 || {X``_ras, X``_cas, X``_we} == 3'b100) begin \
		if (X``_app[{X``_cs, X``_ba}]) begin \
			X``_apuse = X``_apuse + 1; \
			if (X``_apuse < 4) $display("APUSE %s %0d clocks into bank %0d's auto precharge at cycle %0d", NAME, \
				cyc - X``_apc[{X``_cs, X``_ba}], {X``_cs, X``_ba}, cyc); \
		end \
		if (X``_a[10]) begin X``_app[{X``_cs, X``_ba}] = 1; X``_apc[{X``_cs, X``_ba}] = cyc; \
			X``_apw[{X``_cs, X``_ba}] = X``_we == 1'b0; X``_apn = X``_apn + (X``_we == 1'b0); end \
	end \
	if ({X``_ras, X``_cas, X``_we} == 3'b011) begin \
		if (X``_app[{X``_cs, X``_ba}] && X``_apw[{X``_cs, X``_ba}] && cyc - X``_apc[{X``_cs, X``_ba}] < 4) begin \
			X``_tdal = X``_tdal + 1; \
			if (X``_tdal < 4) $display("TDAL %s ACTIVE %0d clocks after a WRITE with A10 at cycle %0d", NAME, cyc - X``_apc[{X``_cs, X``_ba}], cyc); \
		end \
		X``_app[{X``_cs, X``_ba}] = 0; \
	end \
	if ({X``_ras, X``_cas, X``_we} == 3'b001) \
		for (X``_j = 0; X``_j < 4; X``_j = X``_j + 1) begin \
			if (X``_app[{X``_cs, X``_j[1:0]}] && X``_apw[{X``_cs, X``_j[1:0]}] && cyc - X``_apc[{X``_cs, X``_j[1:0]}] < 3) begin \
				X``_tdal = X``_tdal + 1; \
				if (X``_tdal < 4) $display("TDAL %s REFRESH %0d clocks after a WRITE with A10 at cycle %0d", NAME, cyc - X``_apc[{X``_cs, X``_j[1:0]}], cyc); \
			end \
			X``_app[{X``_cs, X``_j[1:0]}] = 0; \
		end \
end
`APCHK(A, "A")
`APCHK(B, "B")

// tRCD on B's pins: a READ or WRITE needs its bank open; the first one after ACTIVE comes exactly 2 clocks later
integer act [0:7]; reg first [0:7]; reg opened [0:7]; integer trcd_n = 0, trcd_bad = 0, k;
initial for (k = 0; k < 8; k = k + 1) begin act[k] = 0; first[k] = 0; opened[k] = 0; end
always @(posedge clk) if (!init_d[1]) begin
	if ({B_ras, B_cas, B_we} == 3'b011) begin act[{B_cs, B_ba}] = cyc; first[{B_cs, B_ba}] = 1; opened[{B_cs, B_ba}] = 1; end
	if ({B_ras, B_cas, B_we} == 3'b101 || {B_ras, B_cas, B_we} == 3'b100) begin
		if (!opened[{B_cs, B_ba}] || cyc - act[{B_cs, B_ba}] < 2 || (first[{B_cs, B_ba}] && cyc - act[{B_cs, B_ba}] != 2)) begin
			trcd_bad = trcd_bad + 1;
			if (trcd_bad < 10) $display("TRCD %0d clocks at cycle %0d (bank %0d)", cyc - act[{B_cs, B_ba}], cyc, {B_cs, B_ba});
		end
		if (first[{B_cs, B_ba}]) trcd_n = trcd_n + 1;
		first[{B_cs, B_ba}] = 0;
	end
end

reg [31:0] seed = 32'h2468ACE1;
function [31:0] rnd(input integer dummy); begin seed = seed * 32'd1664525 + 32'd1013904223; rnd = seed; end endfunction
// an address of channel C: both chips, every bank, a row from its low 7 bits (the model's index), column bits 3:2 = C
function [26:0] addr(input [1:0] c);
	reg [31:0] r; reg [6:0] r7; begin
		r = rnd(0); r7 = r[6:0];
		if (r[31]) begin r7[6:2] = 0; r[16:14] = 0; r[8] = 0; end   // half the time a hot set, so reads meet writes
		addr = {r[7], r[8], r[10:9], r7[5:0] ^ {6{r7[6]}}, r7, r[16:13], c, 4'b0000};
	end
endfunction

// scoreboard of 16-bit halves at addr[26:1]; channels use disjoint columns, so their order does not matter
reg [15:0] sb [0:(1<<21)-1]; reg sv [0:(1<<21)-1];
function [20:0] sbk(input [26:0] a);   // the model's index for the half at a
	begin sbk = {a[26], a[24:23], a[16:10], a[25], a[9:1]}; end
endfunction
integer chk = 0, bad = 0, nreq = 0, nr [1:3], nw [1:3];
initial begin for (k = 0; k < (1<<21); k = k + 1) sv[k] = 0; for (k = 1; k < 4; k = k + 1) begin nr[k] = 0; nw[k] = 0; end end
task sbw(input [26:0] a, input [31:0] d, input [3:0] be);
	reg [20:0] i0, i1; begin
		i0 = sbk(a); i1 = sbk(a | 27'd2);
		sb[i0] = {be[1] ? d[15:8]  : sb[i0][15:8], be[0] ? d[7:0]   : sb[i0][7:0]};
		sb[i1] = {be[3] ? d[31:24] : sb[i1][15:8],  be[2] ? d[23:16] : sb[i1][7:0]};
		if (be[1:0] == 2'b11) sv[i0] = 1;   // a partial write keeps a known half known, an unknown one unknown
		if (be[3:2] == 2'b11) sv[i1] = 1;
	end
endtask
task sbr(input integer c, input [26:0] a, input [31:0] got);
	reg [20:0] i0, i1; reg [31:0] e; begin
		i0 = sbk(a); i1 = sbk(a | 27'd2);
		e = (c == 3) ? {16'd0, sb[i1][7:0], sb[i0][7:0]} : {sb[i1], sb[i0]};
		if (sv[i0] && sv[i1]) begin
			chk = chk + 1;
			if (got !== e) begin bad = bad + 1; if (bad < 10) $display("DATA ch%0d addr %h read %h expected %h", c, a, got, e); end
		end
	end
endtask

// three request loops, one request in flight per channel; quiesce stops them for the mid-run init
reg quiesce = 0; reg [3:1] busy = 0;
task gap; integer g; begin g = rnd(0) % 16; g = (g < 8) ? 0 : (g < 13) ? (rnd(0) % 4) : (rnd(0) % 60); repeat (g) @(posedge clk); end endtask
initial begin : ch1_loop
	reg [26:0] a; reg [3:0] be;
	@(negedge init);
	repeat (12200) @(posedge clk);
	while (nreq < N) begin
		while (quiesce) @(posedge clk);
		a = addr(1); be = (rnd(0) % 3 == 0) ? rnd(0) : 4'hF; busy[1] = 1;
		ch1_addr <= a; ch1_rnw <= rnd(0) % 2; ch1_din <= rnd(0); ch1_be <= be; ch1_req <= 1; @(posedge clk); ch1_req <= 0;
		while (!B_r1) @(posedge clk);
		if (ch1_rnw) begin nr[1] = nr[1] + 1; sbr(1, a, B_d1); end else begin nw[1] = nw[1] + 1; sbw(a, ch1_din, be); end
		busy[1] = 0; nreq = nreq + 1;
		gap;
	end
end
initial begin : ch2_loop
	reg [26:0] a;
	@(negedge init);
	repeat (12200) @(posedge clk);
	while (nreq < N) begin
		while (quiesce) @(posedge clk);
		a = addr(2); busy[2] = 1;
		ch2_addr <= a; ch2_rnw <= rnd(0) % 3 == 0; ch2_din <= rnd(0); ch2_req <= 1; @(posedge clk); ch2_req <= 0;
		while (!B_r2) @(posedge clk);
		if (ch2_rnw) begin nr[2] = nr[2] + 1; sbr(2, a, B_d2); end else begin nw[2] = nw[2] + 1; sbw(a, ch2_din, 4'hF); end
		busy[2] = 0; nreq = nreq + 1;
		gap;
	end
end
initial begin : ch3_loop
	reg [26:0] a; reg [15:0] d;
	@(negedge init);
	repeat (12200) @(posedge clk);
	while (nreq < N) begin
		while (quiesce) @(posedge clk);
		a = addr(3); d = rnd(0); busy[3] = 1;
		ch3_addr <= a; ch3_rnw <= rnd(0) % 2; ch3_din <= d; ch3_req <= 1; @(posedge clk); ch3_req <= 0;
		while (!B_r3) @(posedge clk);
		if (ch3_rnw) begin nr[3] = nr[3] + 1; sbr(3, a, {16'd0, B_d3}); end
		else begin nw[3] = nw[3] + 1; sbw(a, {8'hFF, d[15:8], 8'hFF, d[7:0]}, 4'hF); end
		busy[3] = 0; nreq = nreq + 1;
		repeat (rnd(0) % 8) gap;
	end
end

// one init pulse in the middle, with every channel idle: both controllers start up again
initial begin
	repeat (20) @(posedge clk); init <= 0;
	wait (nreq >= N / 2);
	quiesce <= 1; @(posedge clk); while (busy != 0) @(posedge clk);
	repeat (10) @(posedge clk); init <= 1; repeat (5) @(posedge clk); init <= 0;
	repeat (12200) @(posedge clk); quiesce <= 0;
	$display("init pulse at cycle %0d", cyc);
end

initial begin
	wait (nreq >= N); repeat (40) @(posedge clk);
	$display("requests %0d, cycles %0d, SDRAM_CLK differences %0d", nreq, cyc, errs);
	$display("B: writes with A10 %0d, APUSE %0d, TDAL %0d; A (the DE10 text): writes with A10 %0d, APUSE %0d, TDAL %0d",
		B_apn, B_apuse, B_tdal, A_apn, A_apuse, A_tdal);
	$display("ch1 reads %0d writes %0d, ch2 reads %0d writes %0d, ch3 reads %0d writes %0d",
		nr[1], nw[1], nr[2], nw[2], nr[3], nw[3]);
	$display("reads checked %0d, data errors %0d; tRCD checked %0d, violations %0d", chk, bad, trcd_n, trcd_bad);
	if (errs || bad || trcd_bad || B_apuse || B_tdal || chk < N / 20 || trcd_n < N / 2 || B_apn < N / 20) $display("FAIL");
	else $display("PASS");
	$finish;
end
initial begin #4000000000; $display("TIMEOUT n=%0d", nreq); $finish; end
endmodule
