// SPDX-License-Identifier: GPL-3.0-or-later
// Bench for tb/de25/n64_fio.sh (de25/SPEC.md T18): N64's download blocks behind hps_io, fed either by the OCRAM
// download player (hps_ocram_fplay -> lw_link, as sys_top_de25 wires it) or by the SPI link; an event trace and RAM images.
`timescale 1ns/1ps
module n64_fio_tb;

reg clk = 0;
always #8 clk = ~clk;   // clk_1x, 62.5 MHz (de25/core_mhz)

integer fio = 0, ch1load = 0, tf, rf, cyc = 0, last = 0, dseed = 7, cseed = 11, pseed = 3;
always @(posedge clk) cyc <= cyc + 1;

wire [383:0] HPS_BUS;
wire         io_wait = HPS_BUS[37];
assign (weak0, weak1) HPS_BUS[383:46] = 338'd0;
assign HPS_BUS[45:38] = 8'd0;

// the SPI side: the link's selects and strobe as stock Main drives them
reg        fp_en = 0, io_en = 0, strobe = 0;
reg [15:0] din = 0;

// the mailbox side: an ideal ring source (each entry in the cycle the one before is answered), the player, lw_link
reg  [31:0] ent_d [0:65535];
reg         ent_h [0:65535];
integer     ent_n = 0, ent_i = 0;
reg         out_q = 0, hen = 0;
reg  [31:0] w_hold = 0;
reg         h_hold = 0;
wire        a_go, rest_b;
wire        w_v  = (!out_q || a_go) && ent_i < ent_n;
wire [31:0] w_d  = w_v ? ent_d[ent_i] : w_hold;
wire        w_hd = w_v ? ent_h[ent_i] : h_hold;
always @(posedge clk) begin
	if (w_v) begin w_hold <= w_d; h_hold <= w_hd; ent_i <= ent_i + 1; out_q <= 1'b1; end
	else if (a_go) out_q <= 1'b0;
end
wire        p_own, p_hold, p_stb;
wire  [3:0] p_sel, io_sel;
wire [15:0] p_din, io_din;
wire        io_strobe;
hps_ocram_fplay #(.GAP(`N64_FIO_GAP)) u_play
(
	.clk_sys(clk), .hen_s(hen), .w_v(w_v), .w_head(w_hd), .w_d(w_d), .a_go(a_go), .a_d(), .rest(rest_b),
	.l_dout(16'd0), .l_busy(1'b0), .l_wait(io_wait),
	.own(p_own), .hold(p_hold), .sel(p_sel), .strobe(p_stb), .din(p_din)
);
lw_link u_link
(
	.clk_sys(clk), .l_sel(4'd0), .l_clk(1'b0), .l_din(16'd0), .l_wait(io_wait),
	.p_own(p_own), .p_hold(p_hold), .p_sel(p_sel), .p_strobe(p_stb), .p_din(p_din),
	.io_sel(io_sel), .io_strobe(io_strobe), .io_din(io_din), .io_ack()
);

assign HPS_BUS[35:33] = fio ? {io_sel[1], io_sel[0], io_strobe} : {fp_en, io_en, strobe};
assign HPS_BUS[31:16] = fio ? io_din : din;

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

// a link frame (opcode, then words): SPI at stock pace, 40-60 cycles a word and never while ioctl_wait is up; on the
// mailbox one LFRAME on sel 1, two link words a ring word, low half first, odd dropping the last high half
reg  [15:0] fw [0:1023];
integer     fn = 0;
task fr_word(input [15:0] w); begin fw[fn] = w; fn = fn + 1; end endtask
task fr_send;
	integer k, len, g;
	begin
		if (fio) begin
			len = (fn + 1) / 2;
			ent_d[ent_n] = {8'h30, fn[0], 5'd0, 2'd1, len[15:0]}; ent_h[ent_n] = 1; ent_n = ent_n + 1;
			for (k = 0; k < len; k = k + 1) begin
				ent_d[ent_n] = {(2 * k + 1 < fn) ? fw[2 * k + 1] : 16'd0, fw[2 * k]}; ent_h[ent_n] = 0;
				ent_n = ent_n + 1;
			end
		end
		else begin
			fp_en <= 1; @(posedge clk);
			for (k = 0; k < fn; k = k + 1) begin
				g = 40 + ({$random(pseed)} % 21);
				while ((cyc - last) < g || io_wait) @(posedge clk);
				din <= fw[k]; strobe <= 1; last = cyc;
				@(posedge clk); strobe <= 0;
			end
			while ((cyc - last) < 5) @(posedge clk);
			fp_en <= 0; repeat (6) @(posedge clk);
		end
		fn = 0;
	end
endtask
// the mailbox: wait until every entry is played and the player rests
task settle;
	begin
		if (fio) begin
			@(posedge clk);
			while (ent_i < ent_n || out_q || !rest_b) @(posedge clk);
		end
	end
endtask

task set_index(input [7:0] i); begin fr_word(16'h55); fr_word({8'd0, i}); fr_send; end endtask
task set_download(input en, input [31:0] size);
	begin
		fr_word(16'h53); fr_word(en ? 16'h00FF : 16'h0000);
		if (en && size) begin fr_word(size[15:0]); fr_word(size[31:16]); end
		fr_send;
	end
endtask

localparam GBW = 16384;   // GB ROM words (32 KiB)
localparam PIFW = 1024;   // a PIF ROM's words (2 KiB)
reg [15:0] src[0:GBW-1];
reg [15:0] got[0:GBW-1];
reg        hit[0:GBW-1];
reg [15:0] psrc[0:2*PIFW-1];
reg [31:0] pif[0:1023];   // N64's PIF ROM RAM: {ioctl_index[6], word}
task send_data(input integer n, input integer base);   // 512 words a FILE_TX_DAT frame, as stock Main's chunks
	integer k;
	begin
		for (k = 0; k < n; k = k + 1) begin
			if (k % 512 == 0) begin if (k) fr_send; fr_word(16'h54); end
			fr_word(base < 0 ? src[k] : psrc[base + k]);
		end
		fr_send;
	end
endtask
task stream(input [7:0] idx, input integer n, input integer base);
	begin set_index(idx); set_download(1, 0); send_data(n, base); set_download(0, 0); settle; repeat (40) @(posedge clk); end
endtask
task sized(input [7:0] idx, input [31:0] size);   // a bulk load: the start with the size, then the end
	begin
		set_index(idx); set_download(1, size); settle; repeat (100) @(posedge clk);
		set_download(0, 0); settle; repeat (40) @(posedge clk);
	end
endtask

// the event trace: cycle-free, so the two carriers compare
reg [2:0] flags_q = 0;
always @(posedge clk) begin
	if (dut.romcopy_start) $fdisplay(tf, "ROMCOPY size=%h", dut.romcopy_size);
	if ({dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded} !== flags_q) begin
		flags_q <= {dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded};
		$fdisplay(tf, "FLAGS cart=%b disk=%b ipl=%b", dut.cart_loaded, dut.ddDisk_loaded, dut.ddIpl_loaded);
	end
	if (dut.pifrom_wren) begin
		$fdisplay(tf, "PIF a=%h d=%h", dut.pifrom_wraddress, dut.pifrom_wrdata);
		pif[dut.pifrom_wraddress] <= dut.pifrom_wrdata;
	end
	if (dut.ramdownload_wr) $fdisplay(tf, "GBREQ a=%h d=%h", dut.ramdownload_wraddr, dut.ramdownload_wrdata);
end
reg dl_q = 0;
always @(posedge clk) begin
	dl_q <= dut.ioctl_download;
	if (dl_q & ~dut.ioctl_download) $fdisplay(rf, "end idx %0d ioctl_addr %h", dut.ioctl_index, dut.ioctl_addr);
end

// SDRAM pins: rows per chip and bank, each GB write decoded to its byte address (ch2's map in rtl/sdram.sv)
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
		c1_addr <= {$random(cseed)} % 27'h0400000 & 27'h7FFFFFC; c1_rnw <= $random(cseed); c1_din <= $random(cseed);
		c1_req <= 1; @(posedge clk); c1_req <= 0;
		while (!c1_ready) @(posedge clk);
		repeat ({$random(cseed)} % 8) @(posedge clk);
	end
end

// the player's strobes against ioctl_wait: none while the wait is up (the link's ack would be withheld)
integer stb_in_wait = 0;
always @(posedge clk) if (fio && io_strobe && io_wait) stb_in_wait = stb_in_wait + 1;

integer k, lost, bad, pbad;
reg [8*256-1:0] tfn, rfn, gfn, pfn;
initial begin
	if (!$value$plusargs("trace=%s", tfn)) tfn = "n64_fio.trace";
	if (!$value$plusargs("raw=%s", rfn)) rfn = "n64_fio.raw";
	if (!$value$plusargs("gbimg=%s", gfn)) gfn = "n64_fio.gb";
	if (!$value$plusargs("pifimg=%s", pfn)) pfn = "n64_fio.pif";
	if ($value$plusargs("seed=%d", dseed)) ;
	tf = $fopen(tfn, "w"); rf = $fopen(rfn, "w");
	if ($test$plusargs("fio")) fio = 1;
	for (k = 0; k < GBW; k = k + 1) begin src[k] = $random(dseed); hit[k] = 0; got[k] = 0; end
	for (k = 0; k < 2 * PIFW; k = k + 1) psrc[k] = $random(dseed);
	for (k = 0; k < 1024; k = k + 1) pif[k] = 32'hxxxxxxxx;
	for (k = 0; k < 8; k = k + 1) row[k] = 0;
	repeat (4) @(posedge clk); sdram_init <= 0; hen <= 1;
	repeat (13100) @(posedge clk);   // the controller's startup
	stream(8'h00, PIFW, 0);           // PIF ROM, NTSC slot (2 KB)
	stream(8'h40, PIFW, PIFW);        // PIF ROM, PAL slot
	sized(8'h01, 32'h00800000);       // cart, 8 MB
	sized(8'h01, 32'h00C00000);       // cart, 12 MB
	sized(8'h01, 32'h04000000);       // cart, 64 MB
	sized(8'h01, 32'h00001000);       // cart, 4 KB
	sized(8'h01, 32'h00000F00);       // a cart stock Main rejects (< 4096 bytes): start and end only
	sized(8'h01, 32'h00000000);       // a start with no size
	sized(8'h03, 32'h06E28000);       // 64DD disk, expanded
	sized(8'h04, 32'h00400000);       // 64DD IPL
	sized(8'h05, 32'h00400000);       // index 5, with and without a size
	sized(8'h05, 32'h00000000);
	sized(8'h03, 32'h00000000);
	stream(8'h02, GBW, -1);           // GB ROM, 32 KB, into SDRAM channel 2
	repeat (400) @(posedge clk);
	lost = 0; bad = 0; pbad = 0;
	for (k = 0; k < GBW; k = k + 1) begin
		if (!hit[k]) lost = lost + 1;
		else if (got[k] !== src[k]) bad = bad + 1;
	end
	// each PIF word as N64.sv stores it: the two link words byte-swapped, first word high
	for (k = 0; k < PIFW; k = k + 2)
		if (pif[k / 2] !== {psrc[k][7:0], psrc[k][15:8], psrc[k + 1][7:0], psrc[k + 1][15:8]}) pbad = pbad + 1;
	for (k = 0; k < PIFW; k = k + 2)
		if (pif[512 + k / 2] !== {psrc[PIFW + k][7:0], psrc[PIFW + k][15:8], psrc[PIFW + k + 1][7:0],
		                          psrc[PIFW + k + 1][15:8]}) pbad = pbad + 1;
	$writememh(gfn, got);
	$writememh(pfn, pif);
	$display("RESULT lost=%0d wrong=%0d of %0d GB words, pif_wrong=%0d of %0d, strobes_in_wait=%0d (%s, channel 1 %s)",
		lost, bad, GBW, pbad, PIFW, stb_in_wait, fio ? "mailbox player" : "SPI", ch1load ? "busy" : "idle");
	$fclose(tf); $fclose(rf);
	$finish;
end

initial begin #2_000_000_000; $display("RESULT timeout"); $finish; end

endmodule
