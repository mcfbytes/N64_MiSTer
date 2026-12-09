// SPDX-License-Identifier: GPL-3.0-or-later
// T11b (de25/SPEC.md 2.3): de25/rtl/n64_ddr_apost.sv alone, against a queue model. The s side issues commands as
// DDR3Mux does (each held until BUSY is low, one read in flight); the m side is a memory with random BUSY and
// latency. Checked on every clock:
//   - every write taken on s reaches m once, in order, with its address, byte enables and data, BURSTCNT 1;
//   - a read reaches m only after every earlier write has, with its address and BURSTCNT; its words come back;
//   - s BUSY on a write only when 2^AW + 2 writes are held (the RAM, its output register, the m register).
// Phases: random traffic and BUSY; m stalled with writes offered every clock (the buffer fills, s waits, nothing
// is lost); throughput with m never busy (one write a clock); reads offered while writes drain.
// +AW is informational; the macro APOST_AW sets the buffer's size. The verdict is the last line: PASS or FAIL.
`timescale 1ns/1ps
`default_nettype none
`ifndef APOST_AW
`define APOST_AW 10
`endif

module n64_apost_tb;
	localparam AW = `APOST_AW, CAP = (1 << AW) + 2;
	reg clk = 0; always #4 clk = ~clk;

	reg  [28:0] s_addr = 0; reg [7:0] s_burstcnt = 0; reg s_rd = 0, s_we = 0; reg [63:0] s_din = 0; reg [7:0] s_be = 0;
	wire        s_busy, s_dout_ready; wire [63:0] s_dout;
	wire [28:0] m_addr; wire [7:0] m_burstcnt, m_be; wire m_rd, m_we; wire [63:0] m_din;
	reg         m_busy = 0, m_dout_ready = 0; reg [63:0] m_dout = 0;

	n64_ddr_apost #(.AW(AW)) dut(.clk(clk),
		.s_addr(s_addr), .s_burstcnt(s_burstcnt), .s_busy(s_busy), .s_dout(s_dout), .s_dout_ready(s_dout_ready),
		.s_rd(s_rd), .s_din(s_din), .s_be(s_be), .s_we(s_we),
		.m_addr(m_addr), .m_burstcnt(m_burstcnt), .m_busy(m_busy), .m_dout(m_dout), .m_dout_ready(m_dout_ready),
		.m_rd(m_rd), .m_din(m_din), .m_be(m_be), .m_we(m_we));

	// expected writes at m, in order
	reg [100:0] wq [0:65535]; integer wh = 0, wt = 0;
	integer errs = 0, cyc = 0, nw = 0, nr = 0, words = 0, maxheld = 0, s = 1, busy_pct = 30, stuck = 0;
	reg [28:0] rd_addr; reg [7:0] rd_bc; integer rd_left = 0;
	// m side read answers
	reg [63:0] rq [0:4095]; integer rqh = 0, rqt = 0, rdel = 0;
	function [63:0] rdata(input [28:0] a);
		rdata = {a, 3'b110, ~a, 3'b001};
	endfunction
	task fail(input [8*80-1:0] what);
		begin errs = errs + 1; if (errs < 20) $display("ERROR at %0d: %0s", cyc, what); end
	endtask

	always @(posedge clk) begin
		cyc = cyc + 1;
		// s side: a command taken
		if (s_we && !s_busy) begin wq[wt % 65536] = {s_addr, s_be, s_din}; wt = wt + 1; nw = nw + 1; end
		if (s_we && s_busy && wt - wh < CAP) fail("s BUSY on a write with room left");
		if (wt - wh > maxheld) maxheld = wt - wh;
		if (wt - wh > CAP) fail("more writes held than the buffer's size");
		// m side
		if (m_we && m_rd) fail("m write and read together");
		if (m_we && !m_busy) begin
			if (wh == wt) fail("a write at m that s never gave");
			else begin
				if ({m_addr, m_be, m_din} !== wq[wh % 65536]) fail("a write at m differs from the next one taken on s");
				if (m_burstcnt != 8'd1) fail("a write at m with BURSTCNT != 1");
				wh = wh + 1;
			end
		end
		if (m_rd && !m_busy) begin
			nr = nr + 1;
			if (wh != wt) fail("a read at m before every earlier write");
			if (m_addr !== rd_addr || m_burstcnt !== rd_bc) fail("a read at m differs from s's");
			for (rdel = 0; rdel < m_burstcnt; rdel = rdel + 1) begin rq[rqt % 4096] = rdata(m_addr + rdel); rqt = rqt + 1; end
		end
		// read words straight back
		if (s_dout_ready !== m_dout_ready || (m_dout_ready && s_dout !== m_dout)) fail("read data not passed back");
		if (s_dout_ready) begin
			words = words + 1;
			if (rd_left == 0) fail("a read word with no read open");
			else begin if (s_dout !== rdata(rd_addr + rd_bc - rd_left)) fail("read word wrong"); rd_left = rd_left - 1; end
		end
		m_dout_ready <= 0;
		if (rqh != rqt && ($unsigned($random(s)) % 3) == 0) begin m_dout <= rq[rqh % 4096]; m_dout_ready <= 1; rqh = rqh + 1; end
		m_busy <= stuck ? 1'b1 : ($unsigned($random(s)) % 100) < busy_pct;
	end

	// s driver: one command at a time, held until BUSY is low; one read in flight
	task cmd_write;
		begin
			s_addr <= $random(s); s_be <= $random(s); s_din <= {$random(s), $random(s)}; s_burstcnt <= 8'd1; s_we <= 1;
			@(posedge clk); while (s_busy) @(posedge clk);
			s_we <= 0;
		end
	endtask
	task cmd_read;
		reg [7:0] bc;
		begin
			bc = 1 + ($unsigned($random(s)) % 8);
			rd_addr = $random(s); rd_bc = bc; rd_left = bc;
			s_addr <= rd_addr; s_burstcnt <= bc; s_rd <= 1;
			@(posedge clk); while (s_busy) @(posedge clk);
			s_rd <= 0;
			while (rd_left) @(posedge clk);
		end
	endtask
	task idle(input integer n);
		repeat (n) @(posedge clk);
	endtask

	integer i, t0, n0;
	initial begin
		if (!$value$plusargs("SEED=%d", s)) s = 1;
		idle(5);
		// 1 random traffic
		for (i = 0; i < 40000; i = i + 1) begin
			case ($unsigned($random(s)) % 8)
				0: cmd_read;
				1: idle($unsigned($random(s)) % 4);
				default: cmd_write;
			endcase
			if (($unsigned($random(s)) % 2000) == 0) begin stuck = 1; idle(200 + $unsigned($random(s)) % 3000); stuck = 0; end
		end
		$display("random: %0d writes, %0d reads, %0d words, highest held %0d", nw, nr, words, maxheld);
		// 2 m stalled, a write offered every clock: the buffer fills, then s waits; nothing lost
		while (wh != wt) @(posedge clk);
		stuck = 1; idle(3); n0 = nw; t0 = cyc;
		for (i = 0; i < CAP + 200; i = i + 1) begin
			s_addr <= $random(s); s_be <= $random(s); s_din <= {$random(s), $random(s)}; s_burstcnt <= 8'd1; s_we <= 1;
			@(posedge clk); while (s_busy && cyc - t0 < 20 * CAP) @(posedge clk);
			if (cyc - t0 >= 20 * CAP) i = CAP + 200;
		end
		s_we <= 0;
		$display("stall: %0d writes taken while m was stalled (size %0d), held %0d, s BUSY %0d", nw - n0, CAP, wt - wh, s_busy);
		if (nw - n0 != CAP) fail("the stalled buffer did not take exactly its size");
		stuck = 0; idle(10);
		// the write left waiting is taken once m moves
		if (wt - wh > CAP) fail("over capacity after the stall");
		// 3 throughput: m never busy, a write offered every clock
		while (wh != wt) @(posedge clk);
		busy_pct = 0; idle(4); n0 = nw; t0 = cyc;
		s_we <= 1;
		for (i = 0; i < 10000; i = i + 1) begin
			s_addr <= $random(s); s_be <= $random(s); s_din <= {$random(s), $random(s)};
			@(posedge clk); while (s_busy) @(posedge clk);
		end
		s_we <= 0;
		$display("throughput: %0d writes in %0d clocks with m never busy", nw - n0, cyc - t0);
		if ((cyc - t0) > (nw - n0) + 8) fail("less than one write a clock");
		// 4 reads offered while writes drain
		busy_pct = 60;
		for (i = 0; i < 3000; i = i + 1) begin
			repeat (1 + $unsigned($random(s)) % 20) cmd_write;
			cmd_read;
		end
		while (wh != wt || rd_left) @(posedge clk);
		idle(20);
		$display("total: %0d writes, %0d reads, %0d words; %0d writes not at m", nw, nr, words, wt - wh);
		if (wh != wt) fail("writes left in the buffer");
		$display("%s n64_apost AW %0d", errs ? "FAIL" : "PASS", AW);
		$finish;
	end
	initial begin #400000000; $display("TIMEOUT"); $display("FAIL n64_apost"); $finish; end
endmodule

`default_nettype wire
