// SPDX-License-Identifier: GPL-3.0-or-later
// T11, T11b (de25/SPEC.md 2.3, 2.6): the real DDR3Mux (GHDL netlist of rtl/DDR3Mux.vhd) behind de25_ddram_split, against
// two memory models that keep ddr_axi4's reset-request contract (sys/de25/ddr_axi4.sv header, "A client's reset
// request"): while it is high a command is taken and answered as one outside the window (a write dropped, a read
// answered with zeros), and words already owed are still delivered.
// Clients: all nine request clients and the five write FIFOs, each in its own address windows, driven on clk1x as
// the core drives them (a one-cycle request, then wait for done). +CASE=n:
//   1  mixed traffic of every client; the same programs on a second DDR3Mux with one memory and no split; read
//      words, per-client read checksums and both memories' final contents compared word for word
//   2  RESET held, reset request low, port A answering, port B busy (calibrating): a ROM copy (SS client, one-word
//      reads of the fastload area) runs and completes; then B serves, RESET falls, mixed traffic
//   3  a RESET pulse with the reset request in the middle of a VI read burst
//   4  the same pulse while a write to A is held (A stalled), then during a 0x150-word VI read (255 + 81, READAGAIN)
//   5  (T11b) A stalled for 30 us with A reads off: B's command count against the 30 us before
//   6  (T11b) A stalled until the posted-write buffer is full and 2000 clk2x more: nothing lost
//   7  a warm reboot in a VI read: the ports lose the words they owe, RESET for 5000 clk2x; the split's count must be 0
//      after it. DDR3Mux has no reset and stays in WAITREAD, as before: the core must be loaded again (de25/SPEC.md 2.3)
// Every case checks on A: each write the split puts there is one word, and a read reaches A's model only after every
// earlier A write has. Macros: SPLIT_RST_RESET ties the split's rst to RESET through 2 flops (N64.sv's form; without it 0,
// and case 7 must fail); N64_TB_APOST puts de25/rtl/n64_ddr_apost.sv on A (T11b); N64_TB_REF_STRAIGHT makes case 1's
// reference the split without it.
// The verdict is the last line: PASS or FAIL (a hang is a FAIL with the client and cycle).
`timescale 1ns/1ps
`default_nettype none

module n64tb_mem #(parameter [28:0] LO = 29'h0, parameter [28:0] HI = 29'h1FFF_FFFF, parameter SEED = 1)
(
	input  wire        clk,
	input  wire [28:0] addr,
	input  wire  [7:0] burstcnt,
	output wire        busy,
	output reg  [63:0] dout = 0,
	output reg         dout_ready = 0,
	output reg         dout_zero = 0,
	input  wire        rd,
	input  wire [63:0] din,
	input  wire  [7:0] be,
	input  wire        we,
	input  wire        hold,
	input  wire        reset_req,
	input  wire        lose          // a warm reboot: the port forgets the words it owes
);
	localparam NP = 32, PW = 14;
	reg [14:0] ptag [0:NP-1];
	reg        pval [0:NP-1];
	reg [63:0] mem  [0:NP*(1<<PW)-1];
	reg [63:0] qd [0:8191]; reg qz [0:8191]; integer qt [0:8191];
	integer qh = 0, qtl = 0, cyc = 0, last_t = 0, i, k, p, s = SEED;
	integer lat_min = 4, lat_max = 24, busy_pct = 15, long_pct = 0, long_add = 200, gap_pct = 10;
	integer nwr = 0, nrd = 0, nwdrop = 0, nrzero = 0, errs = 0, maxburst_w = 0;
	reg rbusy = 0;
	assign busy = hold | rbusy | (qtl - qh > 4096);

	function automatic [63:0] hinit(input [28:0] a);
		hinit = {a, 3'b101, ~a, 3'b011};
	endfunction
	function automatic integer pfind(input [28:0] a);
		integer j;
		begin
			pfind = -1;
			for (j = 0; j < NP; j = j + 1) if (pval[j] && ptag[j] == a[28:PW]) pfind = j;
		end
	endfunction
	task automatic palloc(input [28:0] a, output integer pi);
		integer j;
		begin
			pi = pfind(a);
			if (pi < 0) begin
				for (j = NP - 1; j >= 0; j = j - 1) if (!pval[j]) pi = j;
				if (pi < 0) begin $display("ERROR %m: out of pages"); $finish; end
				pval[pi] = 1; ptag[pi] = a[28:PW];
				for (j = 0; j < (1 << PW); j = j + 1) mem[pi * (1 << PW) + j] = hinit({a[28:PW], j[PW-1:0]});
			end
		end
	endtask
	function automatic [63:0] peek(input [28:0] a);
		integer pi;
		begin
			pi = pfind(a);
			peek = pi < 0 ? hinit(a) : mem[pi * (1 << PW) + a[PW-1:0]];
		end
	endfunction
	function automatic inwin(input [28:0] a);
		inwin = a >= LO && a < HI;
	endfunction
	function automatic integer rnd(input integer n);
		rnd = $unsigned($random(s)) % n;
	endfunction

	initial for (i = 0; i < NP; i = i + 1) pval[i] = 0;

	always @(posedge clk) begin
		cyc = cyc + 1;
		if (we && !busy) begin
			if (burstcnt != 8'd1) begin errs = errs + 1; $display("ERROR %m: write burst %0d at %h", burstcnt, addr); end
			if (!inwin(addr)) begin errs = errs + 1; $display("ERROR %m: write outside the port's window %h", addr); end
			if (reset_req) nwdrop = nwdrop + 1;
			else begin
				palloc(addr, p);
				for (k = 0; k < 8; k = k + 1) if (be[k]) mem[p * (1 << PW) + addr[PW-1:0]][k*8 +: 8] = din[k*8 +: 8];
				nwr = nwr + 1;
			end
		end
		if (rd && !busy) begin
			nrd = nrd + 1;
			if (burstcnt == 0) begin errs = errs + 1; $display("ERROR %m: read of 0 words"); end
			if (!inwin(addr) || !inwin(addr + burstcnt - 1)) begin
				errs = errs + 1; $display("ERROR %m: read outside the port's window %h+%0d", addr, burstcnt);
			end
			if (reset_req) nrzero = nrzero + 1;
			last_t = cyc + lat_min + rnd(lat_max - lat_min + 1) + (rnd(100) < long_pct ? long_add : 0);
			for (k = 0; k < burstcnt; k = k + 1) begin
				qd[qtl % 8192] = reset_req ? 64'd0 : peek(addr + k);
				qz[qtl % 8192] = reset_req;
				if (k > 0) last_t = last_t + 1 + (rnd(100) < gap_pct ? rnd(4) : 0);
				qt[qtl % 8192] = last_t;
				qtl = qtl + 1;
			end
		end
		dout_ready <= 0;
		if (qh != qtl && qt[qh % 8192] <= cyc) begin
			dout <= qd[qh % 8192]; dout_zero <= qz[qh % 8192]; dout_ready <= 1; qh = qh + 1;
		end
		rbusy <= rnd(100) < busy_pct;
		if (lose) begin qh = qtl; dout_ready <= 0; rbusy <= 1; end
	end
endmodule

// One DDR3Mux, its clients and its memory side: KIND 0 one memory, no split; KIND 1 split, ports A and B.
module n64tb_side #(parameter KIND = 1, parameter SEED = 1, parameter TR = 0)
(
	input wire clk1x,
	input wire clk2x,
	input wire RESET,
	input wire reset_req,
	input wire a_hold,
	input wire b_hold,
	input wire lose
);
	localparam [28:0] A_LO = 29'h0618_0000, A_HI = 29'h0800_0000;
	localparam NC = 9;
	reg trace = 0;
	initial trace = $test$plusargs("TRACE");
	// regions: word base (16K words each; phase p uses words p*4096 .. p*4096+4095)
	localparam NR = 14;
	reg [28:0] rbase [0:NR-1];
	initial begin
		rbase[0]  = 29'h0600_0000;  // RSP, RDRAM
		rbase[1]  = 29'h0601_0000;  // RDP colour
		rbase[2]  = 29'h0602_0000;  // SS, RDRAM
		rbase[3]  = 29'h0603_0000;  // PI
		rbase[4]  = 29'h0604_0000;  // SI
		rbase[5]  = 29'h0605_0000;  // memorymux (CPU)
		rbase[6]  = 29'h0606_0000;  // AI (read only)
		rbase[7]  = 29'h0607_0000;  // VI line fetch (read only)
		rbase[8]  = 29'h0620_0000;  // VI framebuffer FIFO, 0x3100_0000 (A)
		rbase[9]  = 29'h0780_0000;  // savestate slots, 0x3C00_0000 (A)
		rbase[10] = 29'h0640_0000;  // ROM fastload, 0x3200_0000 (A, read only)
		rbase[11] = 29'h0618_0000;  // 64DD IPL mirror, 0x30C0_0000 (A, read only)
		rbase[12] = 29'h06C0_0000;  // 64DD disk, 0x3600_0000 (A)
		rbase[13] = 29'h0608_0000;  // RDP Z
	end

	// clk2xIndex as n64top makes it (rtl/n64top.vhd:549-563)
	reg clk1xToggle = 0, clk1xToggle2x = 0, clk2xIndex = 0;
	always @(posedge clk1x) clk1xToggle <= ~clk1xToggle;
	always @(posedge clk2x) begin
		clk1xToggle2x <= clk1xToggle;
		clk2xIndex <= 1'b0;
		if (clk1xToggle2x == clk1xToggle) clk2xIndex <= 1'b1;
	end

	// DDR3Mux ports (netlist: element 0 of a VHDL array is the most significant slice)
	reg  [NC-1:0] req = 0, rnw = 0;
	reg  [27:0] c_addr [0:NC-1];
	reg   [9:0] c_bc   [0:NC-1];
	reg   [7:0] c_mask [0:NC-1];
	reg  [63:0] c_data [0:NC-1];
	wire [NC-1:0] granted, granted2X, done;
	reg  [NC-1:0] req_f, rnw_f;
	reg  [251:0] addr_f; reg [89:0] bc_f; reg [71:0] mask_f; reg [575:0] data_f;
	integer fi;
	always @* begin
		for (fi = 0; fi < NC; fi = fi + 1) begin
			req_f[NC-1-fi] = req[fi]; rnw_f[NC-1-fi] = rnw[fi];
			addr_f[(NC-1-fi)*28 +: 28] = c_addr[fi]; bc_f[(NC-1-fi)*10 +: 10] = c_bc[fi];
			mask_f[(NC-1-fi)*8 +: 8] = c_mask[fi]; data_f[(NC-1-fi)*64 +: 64] = c_data[fi];
		end
	end
	initial for (fi = 0; fi < NC; fi = fi + 1) begin c_addr[fi] = 0; c_bc[fi] = 0; c_mask[fi] = 0; c_data[fi] = 0; end
	function automatic cbit(input [NC-1:0] v, input integer i);
		cbit = v[NC-1-i];
	endfunction

	reg rspfifo_req = 0, rspfifo_Wr = 0; reg [84:0] rspfifo_Din = 0;
	reg rdpfifo_Wr = 0; reg [91:0] rdpfifo_Din = 0;
	reg rdpfifoZ_Wr = 0; reg [91:0] rdpfifoZ_Din = 0;
	reg PIfifo_Wr = 0; reg [92:0] PIfifo_Din = 0;
	reg VIFBfifo_Wr = 0; reg [87:0] VIFBfifo_Din = 0;
	wire rspfifo_nearfull, rspfifo_empty, rdpfifo_nearfull, rdpfifo_empty, rdpfifoZ_nearfull, rdpfifoZ_empty;
	wire PIfifo_nearfull, PIfifo_empty;
	wire err, err_fifo, err_req, err_rsp, err_rdp, err_rdpz, err_pi;
	wire [63:0] dataRead;

	wire        m_busy, m_dout_ready, m_rd, m_we, m_zero;
	wire  [7:0] m_burstcnt, m_be;
	wire [28:0] m_addr;
	wire [63:0] m_dout, m_din;

	DDR3Mux mux(
		.clk1x(clk1x), .clk2x(clk2x), .clk2xIndex(clk2xIndex), .RAMSIZE8(1'b1), .slow_in(4'd0),
		.error(err), .error_fifo(err_fifo), .error_outReq(err_req), .error_outRSP(err_rsp), .error_outRDP(err_rdp),
		.error_outRDPZ(err_rdpz), .error_outPI(err_pi),
		.ddr3_BUSY(m_busy), .ddr3_DOUT(m_dout), .ddr3_DOUT_READY(m_dout_ready), .ddr3_BURSTCNT(m_burstcnt),
		.ddr3_ADDR(m_addr), .ddr3_DIN(m_din), .ddr3_BE(m_be), .ddr3_WE(m_we), .ddr3_RD(m_rd),
		.rdram_request(req_f), .rdram_rnw(rnw_f), .rdram_address(addr_f), .rdram_burstcount(bc_f),
		.rdram_writeMask(mask_f), .rdram_dataWrite(data_f), .rdram_granted(granted), .rdram_granted2X(granted2X),
		.rdram_done(done), .rdram_dataRead(dataRead),
		.rspfifo_req(rspfifo_req), .rspfifo_reset(1'b0), .rspfifo_Din(rspfifo_Din), .rspfifo_Wr(rspfifo_Wr),
		.rspfifo_nearfull(rspfifo_nearfull), .rspfifo_empty(rspfifo_empty),
		.rdpfifo_Din(rdpfifo_Din), .rdpfifo_Wr(rdpfifo_Wr), .rdpfifo_nearfull(rdpfifo_nearfull),
		.rdpfifo_empty(rdpfifo_empty),
		.rdpfifoZ_Din(rdpfifoZ_Din), .rdpfifoZ_Wr(rdpfifoZ_Wr), .rdpfifoZ_nearfull(rdpfifoZ_nearfull),
		.rdpfifoZ_empty(rdpfifoZ_empty),
		.PIfifo_Din(PIfifo_Din), .PIfifo_Wr(PIfifo_Wr), .PIfifo_nearfull(PIfifo_nearfull), .PIfifo_empty(PIfifo_empty),
		.VIFBfifo_Din(VIFBfifo_Din), .VIFBfifo_Wr(VIFBfifo_Wr)
	);

	// memory side: ma is port A's model (the one memory for KIND 0), mb port B's; pa_* is ma's port
	localparam [28:0] MA_LO = KIND == 0 ? 29'h0 : A_LO, MA_HI = KIND == 0 ? 29'h1FFF_FFFF : A_HI;
	wire        a_busy, a_dout_ready, a_rd, a_we, a_zero, b_busy, b_dout_ready, b_rd, b_we, b_zero;
	wire  [7:0] a_burstcnt, a_be, b_burstcnt, b_be;
	wire [28:0] a_addr, b_addr;
	wire [63:0] a_dout, a_din, b_dout, b_din;
	wire        pa_busy, pa_dout_ready, pa_rd, pa_we;
	wire  [7:0] pa_burstcnt, pa_be;
	wire [28:0] pa_addr;
	wire [63:0] pa_dout, pa_din;
	n64tb_mem #(.LO(MA_LO), .HI(MA_HI), .SEED(SEED + 11)) ma(.clk(clk2x), .addr(pa_addr), .burstcnt(pa_burstcnt),
		.busy(pa_busy), .dout(pa_dout), .dout_ready(pa_dout_ready), .dout_zero(a_zero), .rd(pa_rd), .din(pa_din),
		.be(pa_be), .we(pa_we), .hold(a_hold), .reset_req(reset_req), .lose(lose));
	n64tb_mem #(.LO(29'h0600_0000), .HI(A_LO), .SEED(SEED + 13)) mb(.clk(clk2x), .addr(b_addr),
		.burstcnt(b_burstcnt), .busy(b_busy), .dout(b_dout), .dout_ready(b_dout_ready), .dout_zero(b_zero),
		.rd(b_rd), .din(b_din), .be(b_be), .we(b_we), .hold(b_hold), .reset_req(reset_req), .lose(lose));
	wire quiet_mem = ma.qh == ma.qtl && mb.qh == mb.qtl;
	wire [11:0] fill_now;
	wire        apfull;
	generate if (KIND == 0) begin : one
		assign {a_addr, a_burstcnt, a_rd, a_din, a_be, a_we} = {m_addr, m_burstcnt, m_rd, m_din, m_be, m_we};
		assign {m_busy, m_dout, m_dout_ready} = {a_busy, a_dout, a_dout_ready};
		assign {b_addr, b_burstcnt, b_rd, b_din, b_be, b_we} = '0;
		assign m_zero = a_dout_ready & a_zero;
	end else begin : two
`ifdef SPLIT_RST_RESET
		reg [1:0] dds_rst = 2'b11;
		always @(posedge clk2x) dds_rst <= {dds_rst[0], RESET};
		wire split_rst = dds_rst[1];
`else
		wire split_rst = 1'b0;
`endif
		de25_ddram_split #(.A_LO(A_LO), .A_HI(A_HI)) ddr_split
		(
			.clk(clk2x), .rst(split_rst),
			.m_addr(m_addr), .m_burstcnt(m_burstcnt), .m_busy(m_busy), .m_dout(m_dout),
			.m_dout_ready(m_dout_ready), .m_rd(m_rd), .m_din(m_din), .m_be(m_be), .m_we(m_we),
			.a_addr(a_addr), .a_burstcnt(a_burstcnt), .a_busy(a_busy), .a_dout(a_dout),
			.a_dout_ready(a_dout_ready), .a_rd(a_rd), .a_din(a_din), .a_be(a_be), .a_we(a_we),
			.b_addr(b_addr), .b_burstcnt(b_burstcnt), .b_busy(b_busy), .b_dout(b_dout),
			.b_dout_ready(b_dout_ready), .b_rd(b_rd), .b_din(b_din), .b_be(b_be), .b_we(b_we)
		);
		assign m_zero = (a_dout_ready & a_zero) | (b_dout_ready & b_zero);
	end endgenerate
	generate if (KIND == 2) begin : ap
		n64_ddr_apost ddr_apost
		(
			.clk(clk2x),
			.s_addr(a_addr), .s_burstcnt(a_burstcnt), .s_busy(a_busy), .s_dout(a_dout),
			.s_dout_ready(a_dout_ready), .s_rd(a_rd), .s_din(a_din), .s_be(a_be), .s_we(a_we),
			.m_addr(pa_addr), .m_burstcnt(pa_burstcnt), .m_busy(pa_busy), .m_dout(pa_dout),
			.m_dout_ready(pa_dout_ready), .m_rd(pa_rd), .m_din(pa_din), .m_be(pa_be), .m_we(pa_we)
		);
		assign fill_now = ddr_apost.used + ddr_apost.qv + ddr_apost.ov;
		assign apfull = ddr_apost.full;
	end else begin : st
		assign {pa_addr, pa_burstcnt, pa_rd, pa_din, pa_be, pa_we} = {a_addr, a_burstcnt, a_rd, a_din, a_be, a_we};
		assign {a_busy, a_dout, a_dout_ready} = {pa_busy, pa_dout, pa_dout_ready};
		assign fill_now = 12'd0;
		assign apfull = 1'b0;
	end endgenerate
	function automatic [63:0] peek(input [28:0] a);
		peek = KIND == 0 || (a >= A_LO && a < A_HI) ? ma.peek(a) : mb.peek(a);
	endfunction

	// A side checks (T11b): every write the split puts on A is one word; an A read reaches A's model only after
	// every write the split put on A has reached it (taken, or dropped under the reset request)
	integer a_wr_split = 0, a_wr_model = 0, a_rd_model = 0, a_bad_bc = 0, a_order = 0, maxfill = 0, fullcyc = 0;
	integer a_wr_by_r [0:NR-1];
	integer ri;
	initial for (ri = 0; ri < NR; ri = ri + 1) a_wr_by_r[ri] = 0;
	always @(posedge clk2x) if (KIND != 0) begin
		if (a_we && !a_busy) begin
			a_wr_split = a_wr_split + 1;
			if (a_burstcnt != 8'd1) begin a_bad_bc = a_bad_bc + 1; $display("ERROR %m: write burst %0d on A", a_burstcnt); end
			for (ri = 0; ri < NR; ri = ri + 1) if (a_addr >= rbase[ri] && a_addr < rbase[ri] + 16384) a_wr_by_r[ri] = a_wr_by_r[ri] + 1;
		end
		if (pa_rd && !pa_busy) begin
			a_rd_model = a_rd_model + 1;
			if (a_wr_model != a_wr_split) begin
				a_order = a_order + 1;
				$display("ERROR %m: a read on A taken with %0d earlier A writes not yet at the model", a_wr_split - a_wr_model);
			end
		end
		if (pa_we && !pa_busy) a_wr_model = a_wr_model + 1;
		if (fill_now > maxfill) maxfill = fill_now;
		if (apfull) fullcyc = fullcyc + 1;
	end


	// golden: what each client expects, by region and offset
	reg [63:0] gold [0:NR*16384-1];
	reg        gval [0:NR*16384-1];
	integer gi;
	initial for (gi = 0; gi < NR * 16384; gi = gi + 1) gval[gi] = 0;
	function automatic [63:0] hinit(input [28:0] a);
		hinit = {a, 3'b101, ~a, 3'b011};
	endfunction
	function automatic [63:0] gexp(input integer r, input integer off);
		gexp = gval[r * 16384 + off] ? gold[r * 16384 + off] : hinit(rbase[r] + off);
	endfunction
	task automatic gwrite(input integer r, input integer off, input [63:0] d, input [7:0] m);
		integer j; reg [63:0] v;
		begin
			v = gexp(r, off);
			for (j = 0; j < 8; j = j + 1) if (m[j]) v[j*8 +: 8] = d[j*8 +: 8];
			gold[r * 16384 + off] = v; gval[r * 16384 + off] = 1;
			if (trace && TR) $display("%0t gold %0d %h = %h (mask %h)", $time, r, rbase[r] + off, v, m);
		end
	endtask

	// client random streams: the same on every side, so each client's program does not depend on timing
	reg [31:0] cseed [0:NC-1];
	integer ci;
	initial for (ci = 0; ci < NC; ci = ci + 1) cseed[ci] = SEED * 7919 + ci * 104729 + 1;
	task automatic reseed(input integer sd);
		integer j;
		for (j = 0; j < NC; j = j + 1) cseed[j] = sd * 7919 + j * 104729 + 1;
	endtask
	function automatic integer rnd(input integer i, input integer n);
		begin
			cseed[i] = cseed[i] * 32'd1103515245 + 32'd12345;
			rnd = (cseed[i] >> 8) % n;
		end
	endfunction
	function automatic [63:0] rnd64(input integer i);
		reg [15:0] h0, h1, h2, h3;
		begin
			h0 = rnd(i, 65536); h1 = rnd(i, 65536); h2 = rnd(i, 65536); h3 = rnd(i, 65536);
			rnd64 = {h3, h2, h1, h0};
		end
	endfunction

	// control, from the top
	reg go = 0, romcopy_go = 0, a_rd_off = 0, vi_fb_only = 0, only_vi = 0;
	integer b_cmds = 0;
	always @(posedge clk2x) if ((b_rd | b_we) && !b_busy) b_cmds = b_cmds + 1;
	integer nops = 200, phase = 0, romcopy_n = 2048;
	reg [NC-1:0] fin = 0; reg romcopy_done = 0;
	integer errs = 0, nchecked = 0, nzero = 0, nreads = 0, nwrites = 0;

	// read monitor: one read in flight at DDR3Mux's port
	integer cur_r [0:NC-1], cur_off [0:NC-1], cur_bc [0:NC-1];
	reg [63:0] cs [0:NC-1]; integer cwords [0:NC-1];
	reg [NC-1:0] rdone = 0;
	integer owner = -1, k = 0, oi;
	initial for (oi = 0; oi < NC; oi = oi + 1) begin cs[oi] = 0; cwords[oi] = 0; end
	reg [63:0] e;
	always @(posedge clk2x) begin
		if (m_dout_ready) begin
			if (owner < 0) begin errs = errs + 1; $display("ERROR %m: a read word with no read in flight"); end
			else begin
				e = gexp(cur_r[owner], cur_off[owner] + k);
				if (m_zero) nzero = nzero + 1;
				else begin
					nchecked = nchecked + 1;
					if (m_dout !== e) begin
						errs = errs + 1;
						if (errs < 20) $display("ERROR %m: client %0d region %0d word %h+%0d read %h, expected %h",
							owner, cur_r[owner], rbase[cur_r[owner]] + cur_off[owner], k, m_dout, e);
					end
				end
				cs[owner] = cs[owner] * 64'd1000003 + (m_zero ? 64'd0 : m_dout); cwords[owner] = cwords[owner] + 1;
				k = k + 1;
				if (k == cur_bc[owner]) begin rdone[owner] = 1; owner = -1; end
			end
		end
		for (oi = 0; oi < NC; oi = oi + 1) if (cbit(granted2X, oi)) begin
			if (owner >= 0) begin errs = errs + 1; $display("ERROR %m: grant to %0d while %0d's read is open", oi, owner); end
			owner = oi; k = 0;
		end
	end

	// +TRACE: every command at the port and every request, grant and done
	reg [2:0] st_q = 0;
	always @(posedge clk2x) if (trace && TR) begin
		if (req_f) $display("%0t req %b", $time, req_f);
		if (granted2X) $display("%0t granted2X %b", $time, granted2X);
		if (done) $display("%0t done %b", $time, done);
		if (mux.ddr3state !== st_q) $display("%0t state %0d", $time, mux.ddr3state);
		st_q = mux.ddr3state;
		if ((m_rd | m_we) & ~m_busy) $display("%0t %s %h bc %0d din %h be %h", $time, m_rd ? "RD" : "WR", m_addr, m_burstcnt, m_din, m_be);
		if (m_dout_ready) $display("%0t word %h owner %0d k %0d", $time, m_dout, owner, k);
	end

	// VI framebuffer FIFO: words pushed less words taken at the port (its Full is open in DDR3Mux)
	integer vifb_out = 0;
	always @(posedge clk2x) if (m_we && !m_busy && m_addr >= rbase[8] && m_addr < rbase[8] + 16384) vifb_out = vifb_out - 1;

	// one request on DDR3Mux's request port, then wait for done (a hang is caught by the top's watchdog)
	integer opstart [0:NC-1];
	initial for (oi = 0; oi < NC; oi = oi + 1) opstart[oi] = 0;
	integer c2 = 0;
	always @(posedge clk2x) c2 = c2 + 1;
	task automatic request(input integer i, input integer r, input integer off, input integer bc, input rd,
	                       input [63:0] d, input [7:0] m);
		reg [28:0] wa;
		begin
			wa = rbase[r] + off;
			cur_r[i] = r; cur_off[i] = off; cur_bc[i] = bc; rdone[i] = 0; opstart[i] = c2;
			if (!rd) gwrite(r, off, d, m);
			@(posedge clk1x);
			req[i] <= 1; rnw[i] <= rd; c_addr[i] <= {wa[24:0], 3'b000}; c_bc[i] <= bc; c_mask[i] <= m; c_data[i] <= d;
			@(posedge clk1x);
			req[i] <= 0;
			@(posedge clk1x);
			while (!cbit(done, i)) @(posedge clk1x);
			if (rd) begin
				nreads = nreads + 1;
				if (!rdone[i]) begin errs = errs + 1; $display("ERROR %m: client %0d done before its words (%0t)", i, $time); end
			end else nwrites = nwrites + 1;
			opstart[i] = 0;
		end
	endtask
	task automatic gap(input integer i, input integer n);
		integer g;
		begin
			g = rnd(i, n + 1);
			repeat (g) @(posedge clk1x);
		end
	endtask
	task automatic wait_go(input integer i);
		begin
			@(posedge clk1x);
			while (!go || RESET || (only_vi && i != 7)) @(posedge clk1x);
		end
	endtask
	function automatic integer poff(input integer i, input integer n);
		poff = phase * 4096 + rnd(i, 4097 - n);
	endfunction
	function automatic [7:0] rmask(input integer i);
		rmask = rnd(i, 4) == 0 ? 8'hFF : rnd(i, 256);
	endfunction

	// 0 RSP: DMA reads of 1-16 words; DMA writes through its FIFO (rtl/RSP.vhd:546-575)
	integer n0, o0, b0, j0;
	reg [63:0] d0;
	initial begin
		for (n0 = 0; n0 < nops; n0 = n0 + 1) begin
			wait_go(0); gap(0, 6);
			b0 = 1 + rnd(0, 16); o0 = poff(0, b0);
			if (rnd(0, 2)) request(0, 0, o0, b0, 1, 0, 0);
			else begin
				opstart[0] = c2;
				@(posedge clk1x) rspfifo_req <= 1;
				for (j0 = 0; j0 < b0; j0 = j0 + 1) begin
					@(posedge clk1x);
					while (rspfifo_nearfull) @(posedge clk1x);
					d0 = rnd64(0); gwrite(0, o0 + j0, d0, 8'hFF);
					rspfifo_Din <= {rbase[0][20:0] + o0[20:0] + j0[20:0], d0};
					rspfifo_Wr <= 1;
				end
				@(posedge clk1x) rspfifo_Wr <= 0;
				@(posedge clk1x);
				while (!rspfifo_empty) @(posedge clk1x);
				rspfifo_req <= 0;
				nwrites = nwrites + b0; opstart[0] = 0;
			end
		end
		fin[0] = 1;
	end

	// 1 RDP: texture (32), command (22), span reads; colour and Z writes through its two FIFOs
	integer n1, o1, b1, j1, r1;
	reg [63:0] d1; reg [7:0] m1;
	initial begin
		for (n1 = 0; n1 < nops; n1 = n1 + 1) begin
			wait_go(1); gap(1, 6);
			r1 = rnd(1, 2) ? 1 : 13;
			case (rnd(1, 4))
				0: begin b1 = 32; end
				1: begin b1 = 22; end
				2: begin b1 = 1 + rnd(1, 80); end
				default: b1 = 0;
			endcase
			if (b1) begin
				@(posedge clk1x);
				while (!rdpfifo_empty || !rdpfifoZ_empty) @(posedge clk1x);
				o1 = poff(1, b1); request(1, r1, o1, b1, 1, 0, 0);
			end else begin
				b1 = 1 + rnd(1, 32); o1 = poff(1, b1); opstart[1] = c2;
				for (j1 = 0; j1 < b1; j1 = j1 + 1) begin
					@(posedge clk1x);
					while (rdpfifo_nearfull || rdpfifoZ_nearfull) @(posedge clk1x);
					d1 = rnd64(1); m1 = rmask(1);
					gwrite(r1, o1 + j1, d1, m1);
					if (r1 == 1) begin rdpfifo_Din <= {m1, rbase[1][19:0] + o1[19:0] + j1[19:0], d1}; rdpfifo_Wr <= 1; end
					else begin rdpfifoZ_Din <= {m1, rbase[13][19:0] + o1[19:0] + j1[19:0], d1}; rdpfifoZ_Wr <= 1; end
				end
				@(posedge clk1x) begin rdpfifo_Wr <= 0; rdpfifoZ_Wr <= 0; end
				nwrites = nwrites + b1; opstart[1] = 0;
			end
		end
		fin[1] = 1;
	end

	// 2 savestates: one-word reads and writes, RDRAM (B) and the slots (A); ROM copy reads (A)
	integer n2, o2, r2;
	initial begin
		@(posedge romcopy_go or posedge go);
		if (romcopy_go) begin
			for (n2 = 0; n2 < romcopy_n; n2 = n2 + 1) request(2, 10, phase * 4096 + n2, 1, 1, 0, 0);
			romcopy_done = 1;
		end
		for (n2 = 0; n2 < nops; n2 = n2 + 1) begin
			wait_go(2); gap(2, 4);
			r2 = rnd(2, 3) == 0 ? 2 : (rnd(2, 2) ? 9 : 10);
			o2 = poff(2, 1);
			if (a_rd_off && r2 != 2) request(2, 9, o2, 1, 0, rnd64(2), 8'hFF);
			else if (r2 != 10 && rnd(2, 2)) request(2, r2, o2, 1, 0, rnd64(2), 8'hFF);
			else request(2, r2, o2, 1, 1, 0, 0);
		end
		fin[2] = 1;
	end

	// 3 PI: one-word reads; writes through its FIFO
	integer n3, o3;
	reg [63:0] d3; reg [7:0] m3;
	initial begin
		for (n3 = 0; n3 < nops; n3 = n3 + 1) begin
			wait_go(3); gap(3, 8);
			o3 = poff(3, 1);
			if (rnd(3, 2)) begin
				@(posedge clk1x);
				while (!PIfifo_empty) @(posedge clk1x);
				request(3, 3, o3, 1, 1, 0, 0);
			end else begin
				@(posedge clk1x);
				while (PIfifo_nearfull) @(posedge clk1x);
				d3 = rnd64(3); m3 = rmask(3); gwrite(3, o3, d3, m3);
				PIfifo_Din <= {m3, rbase[3][20:0] + o3[20:0], d3}; PIfifo_Wr <= 1;
				@(posedge clk1x) PIfifo_Wr <= 0;
				nwrites = nwrites + 1;
			end
		end
		fin[3] = 1;
	end

	// 4 SI, 5 memorymux (1, 2, 4 words), 6 AI
	integer n4, o4;
	initial begin
		for (n4 = 0; n4 < nops; n4 = n4 + 1) begin
			wait_go(4); gap(4, 10); o4 = poff(4, 1);
			if (rnd(4, 2)) request(4, 4, o4, 1, 0, rnd64(4), 8'hFF); else request(4, 4, o4, 1, 1, 0, 0);
		end
		fin[4] = 1;
	end
	integer n5, o5, b5;
	initial begin
		for (n5 = 0; n5 < nops; n5 = n5 + 1) begin
			wait_go(5); gap(5, 3);
			if (rnd(5, 3) == 0) begin o5 = poff(5, 1); request(5, 5, o5, 1, 0, rnd64(5), rmask(5)); end
			else begin b5 = 1 << rnd(5, 3); o5 = poff(5, b5); request(5, 5, o5, b5, 1, 0, 0); end
		end
		fin[5] = 1;
	end
	integer n6;
	initial begin
		for (n6 = 0; n6 < nops; n6 = n6 + 1) begin wait_go(6); gap(6, 20); request(6, 6, poff(6, 1), 1, 1, 0, 0); end
		fin[6] = 1;
	end

	// 7 VI: line fetches of 0xB0, 0x60 and 0x150 words (rtl/VI_linefetch.vhd:125-133); framebuffer FIFO writes
	integer n7, b7, j7, o7, vfb = 0;
	reg [63:0] d7;
	initial begin
		for (n7 = 0; n7 < nops; n7 = n7 + 1) begin
			wait_go(7); gap(7, 10);
			if (rnd(7, 2) && !vi_fb_only) begin
				case (rnd(7, 3)) 0: b7 = 'hB0; 1: b7 = 'h60; default: b7 = 'h150; endcase
				request(7, 7, poff(7, b7), b7, 1, 0, 0);
			end else begin
				b7 = 1 + rnd(7, 64); opstart[7] = c2;
				@(posedge clk1x);
				while (vifb_out > 900) @(posedge clk1x);
				for (j7 = 0; j7 < b7; j7 = j7 + 1) begin
					if (j7) @(posedge clk1x);
					o7 = phase * 4096 + (vfb % 4096); vfb = vfb + 1;
					d7 = rnd64(7); gwrite(8, o7, d7, 8'hFF); vifb_out = vifb_out + 1;
					VIFBfifo_Din <= {rbase[8][23:0] + o7[23:0], d7}; VIFBfifo_Wr <= 1;
				end
				@(posedge clk1x) VIFBfifo_Wr <= 0;
				nwrites = nwrites + b7; opstart[7] = 0;
			end
		end
		fin[7] = 1;
	end

	// 8 64DD: IPL reads, disk reads and writes (one word, rtl/PI_DD.vhd:316)
	integer n8, r8;
	initial begin
		for (n8 = 0; n8 < nops; n8 = n8 + 1) begin
			wait_go(8); gap(8, 8);
			r8 = rnd(8, 3) == 0 ? 11 : 12;
			if (a_rd_off || (r8 == 12 && rnd(8, 2))) request(8, 12, poff(8, 1), 1, 0, rnd64(8), 8'hFF);
			else request(8, r8, poff(8, 1), 1, 1, 0, 0);
		end
		fin[8] = 1;
	end

	// everything taken and written: the FIFOs empty, the mux idle with no command up, the memories' queues empty
	// sticky DDR3Mux error outputs (each is a one-cycle pulse)
	reg errflag = 0;
	always @(posedge clk2x) if (err | err_fifo | err_req | err_rsp | err_rdp | err_rdpz | err_pi) errflag <= 1;
	wire quiet = rspfifo_empty && rdpfifo_empty && rdpfifoZ_empty && PIfifo_empty && vifb_out == 0 &&
	             mux.ddr3state == 0 && !m_we && !m_rd && quiet_mem && fill_now == 0 && owner < 0;
endmodule

module n64_split_tb;
	reg clk2x = 0, clk1x = 0;
	always #4 clk2x = ~clk2x;
	initial begin #4; forever begin clk1x = ~clk1x; #8; end end

	integer CASE = 1, SEED = 1, NOPS = 400, WATCH = 60000, IDLEBOUND = 4096;
	reg RESET = 0, reset_req = 0, a_hold = 0, b_hold = 0, lose = 0;
	reg ref_on = 0;

`ifdef N64_TB_APOST
	localparam DUT_KIND = 2;
`else
	localparam DUT_KIND = 1;
`endif
`ifdef N64_TB_REF_STRAIGHT
	localparam REF_KIND = 1;
`else
	localparam REF_KIND = 0;
`endif
	n64tb_side #(.KIND(DUT_KIND), .TR(1)) dut(.clk1x(clk1x), .clk2x(clk2x), .RESET(RESET), .reset_req(reset_req), .a_hold(a_hold),
		.b_hold(b_hold), .lose(lose));
	n64tb_side #(.KIND(REF_KIND)) ref_(.clk1x(clk1x), .clk2x(clk2x), .RESET(1'b0), .reset_req(1'b0), .a_hold(1'b0),
		.b_hold(1'b0), .lose(1'b0));

	integer c2 = 0, i, fails = 0, t0, t1, tidle, w, post = -1;
	reg gold_check = 0;
	always @(posedge clk2x) c2 = c2 + 1;

	// watchdog: any client op open longer than WATCH clk2x cycles is a hang
	always @(posedge clk2x) for (i = 0; i < 9; i = i + 1) begin
		if (dut.opstart[i] != 0 && c2 - dut.opstart[i] > WATCH) begin
			$display("HANG: client %0d's op open since clk2x %0d (now %0d), DDR3Mux state %0d, split owed %0d",
				i, dut.opstart[i], c2, dut.mux.ddr3state, dut.two.ddr_split.owed);
			$display("FAIL case %0d", CASE); $finish;
		end
		if (ref_on && ref_.opstart[i] != 0 && c2 - ref_.opstart[i] > WATCH) begin
			$display("HANG: reference client %0d", i); $display("FAIL case %0d", CASE); $finish;
		end
	end

	task settle(input integer bound);
		integer t;
		begin
			t = c2;
			while (!(dut.quiet && (!ref_on || ref_.quiet))) begin
				@(posedge clk2x);
				if (c2 - t > bound) begin
					$display("HANG: not quiet after %0d clk2x (state %0d, owed %0d)", bound, dut.mux.ddr3state,
						dut.two.ddr_split.owed);
					$display("FAIL case %0d", CASE); $finish;
				end
			end
		end
	endtask

	task wait_fin;
		begin
			while (dut.fin != 9'h1FF || (ref_on && ref_.fin != 9'h1FF)) @(posedge clk2x);
		end
	endtask

	// mux back to IDLE after a pulse that began at t: measured and bounded
	task idle_after(input integer t, input [8*24-1:0] what);
		begin
			while (dut.mux.ddr3state != 0) begin
				@(posedge clk2x);
				if (c2 - t > IDLEBOUND) begin
					$display("HANG: DDR3Mux not in IDLE %0d clk2x after the pulse (%0s), state %0d, owed %0d",
						IDLEBOUND, what, dut.mux.ddr3state, dut.two.ddr_split.owed);
					$display("FAIL case %0d", CASE); $finish;
				end
			end
			$display("  %0s: DDR3Mux in IDLE %0d clk2x after the pulse began (bound %0d)", what, c2 - t, IDLEBOUND);
		end
	endtask

	task pulse(input integer len);
		begin
			RESET = 1; reset_req = 1;
			repeat (len) @(posedge clk2x);
			RESET = 0; reset_req = 0;
			dut.phase = dut.phase + 1; post = dut.nchecked;
		end
	endtask

	task config_mem(input integer busy_a, input integer busy_b);
		begin
			dut.ma.lat_min = 4; dut.ma.lat_max = 48; dut.ma.busy_pct = busy_a; dut.ma.long_pct = 2;
			dut.ma.long_add = 300;
			dut.mb.lat_min = 4; dut.mb.lat_max = 30; dut.mb.busy_pct = busy_b; dut.mb.long_pct = 1;
			ref_.ma.lat_min = 4; ref_.ma.lat_max = 40; ref_.ma.busy_pct = 15;
		end
	endtask

	task report;
		integer e, r, off; reg [28:0] a; reg [63:0] x, y, g;
		begin
			e = dut.errs + dut.ma.errs + dut.mb.errs;
			$display("  dut: %0d reads (%0d words checked, %0d zero words under the reset request), %0d writes",
				dut.nreads, dut.nchecked, dut.nzero, dut.nwrites);
			$display("  port A: %0d writes, %0d reads, %0d writes dropped / %0d reads zero under the request",
				dut.ma.nwr, dut.ma.nrd, dut.ma.nwdrop, dut.ma.nrzero);
			$display("  port B: %0d writes, %0d reads, %0d writes dropped / %0d reads zero under the request",
				dut.mb.nwr, dut.mb.nrd, dut.mb.nwdrop, dut.mb.nrzero);
			if (dut.errflag) begin e = e + 1; $display("ERROR: a DDR3Mux error output was raised"); end
			if (ref_on) begin
				e = e + ref_.errs + ref_.ma.errs + ref_.errflag;
				for (i = 0; i < 9; i = i + 1)
					if (dut.cs[i] !== ref_.cs[i] || dut.cwords[i] != ref_.cwords[i]) begin
						e = e + 1; $display("ERROR: client %0d read stream differs from the reference (%0d/%0d words)",
							i, dut.cwords[i], ref_.cwords[i]);
					end
				w = 0;
				for (r = 0; r < 14; r = r + 1) for (off = 0; off < 16384; off = off + 1) begin
					a = dut.rbase[r] + off;
					x = dut.peek(a); y = ref_.peek(a); g = dut.gexp(r, off);
					if (x !== y || x !== g) begin
						e = e + 1; if (e < 30) $display("ERROR: word %h: split %h, one memory %h, expected %h", a, x, y, g);
					end
					w = w + 1;
				end
				$display("  reference: %0d reads, %0d writes; %0d words compared in 14 regions; read streams of 9 clients compared",
					ref_.nreads, ref_.nwrites, w);
			end
			if (DUT_KIND != 0) begin
				$display("  A side: %0d writes put on A by the split (VI framebuffer %0d, savestate %0d, 64DD %0d), %0d with BURSTCNT != 1",
					dut.a_wr_split, dut.a_wr_by_r[8], dut.a_wr_by_r[9], dut.a_wr_by_r[12], dut.a_bad_bc);
				$display("  A side: %0d reads at A's model, %0d of them before an earlier A write had reached it; %0d writes reached it",
					dut.a_rd_model, dut.a_order, dut.a_wr_model);
				if (DUT_KIND == 2) $display("  A buffer: highest fill %0d, full for %0d clk2x", dut.maxfill, dut.fullcyc);
				e = e + dut.a_bad_bc + dut.a_order;
				if (dut.a_wr_split != dut.a_wr_model) begin
					e = e + 1; $display("ERROR: %0d A writes never reached A's model", dut.a_wr_split - dut.a_wr_model);
				end
			end
			if (gold_check) begin
				w = 0;
				for (r = 0; r < 14; r = r + 1) for (off = 0; off < 16384; off = off + 1) begin
					a = dut.rbase[r] + off; x = dut.peek(a); g = dut.gexp(r, off);
					if (x !== g) begin e = e + 1; if (e < 30) $display("ERROR: word %h: %h, expected %h", a, x, g); end
					w = w + 1;
				end
				$display("  %0d words of both memories compared with the expected data", w);
			end
			if (post >= 0) begin
				$display("  after the last pulse: %0d read words checked against the expected data", dut.nchecked - post);
				if (dut.nchecked - post < 1000) begin e = e + 1; $display("ERROR: too few reads after the pulse"); end
			end
			fails = fails + e;
		end
	endtask

	initial begin
		if (!$value$plusargs("CASE=%d", CASE)) CASE = 1;
		if (!$value$plusargs("NOPS=%d", NOPS)) NOPS = 400;
		if (!$value$plusargs("SEED=%d", SEED)) SEED = 1;
		dut.reseed(SEED); ref_.reseed(SEED);
		dut.ma.s = SEED * 3 + 1; dut.mb.s = SEED * 5 + 2; ref_.ma.s = SEED * 7 + 3;
		dut.nops = NOPS; ref_.nops = NOPS;
		config_mem(20, 15);
		repeat (10) @(posedge clk2x);
		$display("case %0d, seed %0d, %0d ops per client%s", CASE, SEED, NOPS,
`ifdef SPLIT_RST_RESET
			", split rst = RESET through 2 flops"
`else
			", split rst = 0"
`endif
		);
		case (CASE)
		1: begin
			ref_on = 1;
			dut.go = 1; ref_.go = 1;
			wait_fin; settle(20000);
		end
		2: begin
			dut.nops = NOPS / 4;
			RESET = 1; b_hold = 1;
			repeat (40) @(posedge clk2x);
			$display("  PIF upload and cart download end under RESET (no DDR access); ROM copy of %0d words starts",
				dut.romcopy_n);
			t0 = c2;
			dut.romcopy_go = 1;
			while (!dut.romcopy_done) @(posedge clk2x);
			$display("  ROM copy complete in %0d clk2x with B busy and RESET high", c2 - t0);
			repeat (100) @(posedge clk2x);
			b_hold = 0; repeat (20) @(posedge clk2x); RESET = 0;
			dut.go = 1;
			wait_fin; settle(20000);
		end
		3: begin
			dut.go = 1;
			// a VI burst with words still owed
			while (!(dut.owner == 7 && dut.k >= 16 && dut.k + 40 < dut.cur_bc[7])) @(posedge clk2x);
			$display("  pulse at VI word %0d of %0d", dut.k, dut.cur_bc[7]);
			t0 = c2; pulse(40); idle_after(t0, "VI burst");
			wait_fin; settle(20000);
		end
		4: begin
			dut.go = 1;
			repeat (2000) @(posedge clk2x);
			// stall A until a write to A is held; a read to A caught by the stall is let through first
			a_hold = 1;
			while (!(dut.pa_we && dut.pa_busy)) begin
				@(posedge clk2x);
				if (dut.m_rd && dut.m_addr >= 29'h0618_0000) begin a_hold = 0; repeat (100) @(posedge clk2x); a_hold = 1; end
			end
			repeat (20) @(posedge clk2x);
			$display("  pulse while a write to A (%h) is held at A's port", dut.pa_addr);
			t0 = c2;
			RESET = 1; reset_req = 1;
			repeat (20) @(posedge clk2x); a_hold = 0;
			repeat (20) @(posedge clk2x); RESET = 0; reset_req = 0; dut.phase = dut.phase + 1; post = dut.nchecked;
			idle_after(t0, "held write");
			while (!(dut.owner == 7 && dut.cur_bc[7] == 'h150 && dut.k >= 240 && dut.k < 250)) @(posedge clk2x);
			$display("  pulse at VI word %0d of 0x150 (READAGAIN at 255)", dut.k);
			t0 = c2; pulse(150); idle_after(t0, "0x150 burst");
			wait_fin; settle(20000);
		end
		5: begin
			// A stalled 30 us (3750 clk2x) with A reads off: B's commands against the same window before the stall
			dut.a_rd_off = 1; dut.go = 1;
			repeat (3000) @(posedge clk2x);
			t0 = dut.b_cmds; repeat (3750) @(posedge clk2x); t1 = dut.b_cmds - t0;
			dut.maxfill = 0; a_hold = 1; t0 = dut.b_cmds; repeat (3750) @(posedge clk2x); a_hold = 0;
			tidle = dut.b_cmds - t0;
			$display("  B commands: %0d in 30 us before the stall, %0d in the 30 us A was stalled; buffer fill at most %0d",
				t1, tidle, dut.maxfill);
			if (tidle * 2 < t1) begin fails = fails + 1; $display("ERROR: B's commands did not proceed while A was stalled"); end
			if (dut.maxfill >= 1024) begin fails = fails + 1; $display("ERROR: the buffer filled; the case needs room"); end
			wait_fin; settle(20000); gold_check = 1;
		end
		6: begin
			// A stalled until the buffer is full and 2000 clk2x longer; meanwhile only the VI framebuffer writes start
			dut.a_rd_off = 1; dut.vi_fb_only = 1; dut.go = 1;
			repeat (2000) @(posedge clk2x);
			a_hold = 1; dut.only_vi = 1; t0 = c2;
			while (!dut.apfull && c2 - t0 < 40000) @(posedge clk2x);
			$display("  buffer full %0d clk2x after A stalled (fill %0d)", c2 - t0, dut.fill_now);
			if (!dut.apfull) begin fails = fails + 1; $display("ERROR: the buffer never filled"); end
			repeat (2000) @(posedge clk2x);
			$display("  while full: DDR3Mux's write held (WE %0d, BUSY %0d)", dut.m_we, dut.m_busy);
			if (!(dut.m_we && dut.m_busy)) begin fails = fails + 1; $display("ERROR: no back-pressure while full"); end
			a_hold = 0; dut.only_vi = 0;
			wait_fin; settle(40000); gold_check = 1;
			$display("  buffer full for %0d clk2x; highest fill %0d", dut.fullcyc, dut.maxfill);
			if (dut.maxfill != 1024 + 2 && dut.maxfill != 1024 + 1 && dut.maxfill != 1024) begin
				fails = fails + 1; $display("ERROR: highest fill %0d, not the buffer's size", dut.maxfill);
			end
		end
		7: begin
			dut.go = 1;
			while (!(dut.owner == 7 && dut.k >= 16 && dut.k + 40 < dut.cur_bc[7])) @(posedge clk2x);
			$display("  warm reboot at VI word %0d of %0d, split owed %0d", dut.k, dut.cur_bc[7], dut.two.ddr_split.owed);
			RESET = 1; reset_req = 1; lose = 1; repeat (60) @(posedge clk2x);
			lose = 0; repeat (5000) @(posedge clk2x);
			RESET = 0; reset_req = 0; repeat (10) @(posedge clk2x);
			$display("  split owed %0d after it, DDR3Mux state %0d", dut.two.ddr_split.owed, dut.mux.ddr3state);
			if (dut.two.ddr_split.owed != 0) begin $display("ERROR: the split still counts %0d words", dut.two.ddr_split.owed); $display("FAIL case 7"); end
			else $display("PASS case 7");
			$finish;
		end
		endcase
		if (CASE == 2) gold_check = 1;
		report;
		$display("%s case %0d", fails ? "FAIL" : "PASS", CASE);
		$finish;
	end
endmodule

`default_nettype wire
