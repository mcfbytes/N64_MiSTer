// SPDX-License-Identifier: GPL-3.0-or-later
// Bench for tb/de25/n64_ioctl.sh: plays stock Main's download frames into n64dl (hps_io, N64.sv's download blocks,
// sdram) and writes an event trace; with +fio it plays a GB ROM at FIO pace and counts words missing on the pins.
`timescale 1ns/1ps
module n64_ioctl_tb;

reg clk = 0;
always #8 clk = ~clk;   // clk_1x, 62.5 MHz

wire [`HPSW:0] HPS_BUS;
reg        fp_en = 0, io_en = 0, strobe = 0;
reg [15:0] din = 0;
assign HPS_BUS[35:33] = {fp_en, io_en, strobe};
assign HPS_BUS[31:16] = din;

wire [15:0] SDRAM_DQ;
wire [12:0] SDRAM_A;
wire  [1:0] SDRAM_BA;
wire        SDRAM_nCS, SDRAM_nWE, SDRAM_nRAS, SDRAM_nCAS, SDRAM_DQML, SDRAM_DQMH;
reg         sdram_init = 1;
reg  [26:0] c1_addr = 0;
reg  [31:0] c1_din = 0;
reg         c1_req = 0, c1_rnw = 1;
wire        c1_ready;

n64dl dut(.clk_1x(clk), .HPS_BUS(HPS_BUS), .sdram_init(sdram_init), .c1_addr(c1_addr), .c1_din(c1_din),
	.c1_req(c1_req), .c1_rnw(c1_rnw), .c1_ready(c1_ready), .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A),
	.SDRAM_DQML(SDRAM_DQML), .SDRAM_DQMH(SDRAM_DQMH), .SDRAM_BA(SDRAM_BA), .SDRAM_nCS(SDRAM_nCS),
	.SDRAM_nWE(SDRAM_nWE), .SDRAM_nRAS(SDRAM_nRAS), .SDRAM_nCAS(SDRAM_nCAS));

integer fio = 0, ch1load = 0, tf, rf, cyc = 0, last = 0, seed = 1, gc;
always @(posedge clk) cyc <= cyc + 1;

// one link word. SPI: 40-60 cycles apart (about 0.8 us), never while ioctl_wait is up. FIO: sys/lw_lane.sv's
// lw_link_seq at GAP 5: a strobe, then 5 consecutive cycles with ioctl_wait low (the strobe's own first), NEXT, STB.
task word(input [15:0] w);
	integer g;
	begin
		if (fio) begin
			repeat (2) @(posedge clk);
			din <= w; strobe <= 1;
			@(posedge clk); strobe <= 0;
			gc = 0;   // read after an edge, a value is the one of the cycle that edge ends
			while (dut.ioctl_wait || gc != 4) begin gc = dut.ioctl_wait ? 0 : gc + 1; @(posedge clk); end
			last = cyc;
		end
		else begin
			g = 40 + ({$random(seed)} % 21);
			while ((cyc - last) < g || dut.ioctl_wait) @(posedge clk);
			din <= w; strobe <= 1; last = cyc;
			@(posedge clk); strobe <= 0;
		end
	end
endtask
task cmd_begin(input [15:0] c); begin fp_en <= 1; @(posedge clk); word(c); end endtask
task cmd_end; begin while ((cyc - last) < 5) @(posedge clk); fp_en <= 0; repeat (6) @(posedge clk); end endtask
task set_index(input [7:0] i); begin cmd_begin(16'h55); word({8'd0, i}); cmd_end; end endtask
task set_download(input en, input [31:0] size);
	begin
		cmd_begin(16'h53); word(en ? 16'h00FF : 16'h0000);
		if (en && size) begin word(size[15:0]); word(size[31:16]); end
		cmd_end;
	end
endtask

localparam GBW = 16384;   // GB ROM words in the bench (32 KiB)
reg [15:0] src[0:GBW-1];
reg [15:0] got[0:GBW-1];
reg        hit[0:GBW-1];
task send_data(input integer n);   // n words of src, 512 words per FILE_TX_DAT frame as Main's chunks
	integer k;
	begin
		for (k = 0; k < n; k = k + 1) begin
			if (k % 512 == 0) begin if (k) cmd_end; cmd_begin(16'h54); end
			word(src[k]);
		end
		cmd_end;
	end
endtask
task stream(input [7:0] idx, input integer n);
	begin set_index(idx); set_download(1, 0); send_data(n); set_download(0, 0); repeat (40) @(posedge clk); end
endtask
task sized(input [7:0] idx, input [31:0] size);   // a bulk load: only the start, the size and the end
	begin set_index(idx); set_download(1, size); repeat (100) @(posedge clk); set_download(0, 0); repeat (40) @(posedge clk); end
endtask

// event trace: what the core does with each download, cycle-free so both hps_io revisions compare
reg [2:0] flags_q = 0;
always @(posedge clk) begin
	if (dut.romcopy_start) $fdisplay(tf, "ROMCOPY size=%h", dut.romcopy_size);
	if ({dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded} !== flags_q) begin
		flags_q <= {dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded};
		$fdisplay(tf, "FLAGS cart=%b disk=%b ipl=%b", dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded);
	end
	if (dut.pifrom_wren) $fdisplay(tf, "PIF a=%h d=%h", dut.pifrom_wraddress, dut.pifrom_wrdata);
	if (dut.ramdownload_wr) $fdisplay(tf, "GBREQ a=%h d=%h", dut.ramdownload_wraddr, dut.ramdownload_wrdata);
end
reg dl_q = 0;
always @(posedge clk) begin
	dl_q <= dut.ioctl_download;
	if (dl_q & ~dut.ioctl_download) $fdisplay(rf, "end idx %0d ioctl_addr %h", dut.ioctl_index, dut.ioctl_addr);
end

// SDRAM pins: rows per chip and bank, each write decoded to its byte address (ch2's map in rtl/sdram.sv)
reg [12:0] row[0:7];
always @(posedge clk) begin : pins
	reg [26:0] a;
	integer w;
	if (!SDRAM_nRAS && SDRAM_nCAS && SDRAM_nWE) row[{SDRAM_nCS, SDRAM_BA}] <= SDRAM_A;
	if (SDRAM_nRAS && !SDRAM_nCAS && !SDRAM_nWE) begin
		a = {SDRAM_nCS, SDRAM_A[9], SDRAM_BA, row[{SDRAM_nCS, SDRAM_BA}], SDRAM_A[8:0], 1'b0};
		if (a >= 27'h0800000 && a < 27'h0800000 + 2 * GBW) begin
			w = (a - 27'h0800000) / 2;
			if (SDRAM_DQML || SDRAM_DQMH) $display("NOTE masked write at %h", a);
			got[w] = SDRAM_DQ; hit[w] = 1;
		end
	end
end

// SDRAM channel 1 kept busy below 8 MB: a request, its ready, then 0-7 idle cycles
initial begin
	if ($test$plusargs("ch1load")) ch1load = 1;
	wait (!sdram_init);
	repeat (13000) @(posedge clk);
	while (ch1load) begin
		c1_addr <= {$random(seed)} % 27'h0400000 & 27'h7FFFFFC; c1_rnw <= $random(seed); c1_din <= $random(seed);
		c1_req <= 1; @(posedge clk); c1_req <= 0;
		while (!c1_ready) @(posedge clk);
		repeat ({$random(seed)} % 8) @(posedge clk);
	end
end

integer k, lost, bad;
reg [8*256-1:0] tfn, rfn;
initial begin
	if (!$value$plusargs("trace=%s", tfn)) tfn = "n64_ioctl.trace";
	if (!$value$plusargs("raw=%s", rfn)) rfn = "n64_ioctl.raw";
	tf = $fopen(tfn, "w"); rf = $fopen(rfn, "w");
	if ($test$plusargs("fio")) fio = 1;
	for (k = 0; k < GBW; k = k + 1) begin src[k] = $random(seed); hit[k] = 0; got[k] = 0; end
	for (k = 0; k < 8; k = k + 1) row[k] = 0;
	repeat (4) @(posedge clk); sdram_init <= 0;
	repeat (13100) @(posedge clk);   // the controller's startup
	if (!fio) begin
		stream(8'h00, 1024);              // PIF ROM, NTSC slot (2 KB)
		stream(8'h40, 1024);              // PIF ROM, PAL slot
		sized(8'h01, 32'h00800000);       // cart, 8 MB
		sized(8'h01, 32'h00C00000);       // cart, 12 MB
		sized(8'h01, 32'h04000000);       // cart, 64 MB
		sized(8'h01, 32'h00001000);       // cart, 4 KB
		sized(8'h01, 32'h00000F00);       // a cart Main rejects (< 4096 bytes): start and end only
		sized(8'h01, 32'h00000000);       // a start with no size
		sized(8'h03, 32'h06E28000);       // 64DD disk, expanded
		sized(8'h04, 32'h00400000);       // 64DD IPL
		sized(8'h05, 32'h00400000);       // index 5, with and without a size
		sized(8'h05, 32'h00000000);
		sized(8'h03, 32'h00000000);
	end
	stream(8'h02, GBW);                   // GB ROM, 32 KB, into SDRAM channel 2
	repeat (400) @(posedge clk);
	lost = 0; bad = 0;
	for (k = 0; k < GBW; k = k + 1) begin
		if (!hit[k]) lost = lost + 1;
		else if (got[k] !== src[k]) bad = bad + 1;
	end
	$display("RESULT lost=%0d wrong=%0d of %0d GB words (%s pace, channel 1 %s)", lost, bad, GBW,
		fio ? "FIO" : "SPI", ch1load ? "busy" : "idle");
	$fclose(tf); $fclose(rf);
	$finish;
end

endmodule
