// SPDX-License-Identifier: GPL-3.0-or-later
// n64_ddr_apost: posted writes on port A of N64's DDRAM split (de25/SPEC.md 2.3), DE25 only, never reset.
//  - Between de25_ddram_split's A side (s_*) and DDRAM_* (m_*), one clock. A write (BURSTCNT 1 only) is taken
//    into a FIFO of 2^AW entries and drains to m_* in order; s_busy on a write means the FIFO is full.
//  - A read passes to m_* only once every earlier write has been taken there; until then s_busy is high, so the
//    order of every byte on A is the order DDR3Mux issued. Read data passes straight back.

`default_nettype none

module n64_ddr_apost #(parameter AW = 10)
(
	input  wire        clk,

	input  wire [28:0] s_addr,
	input  wire  [7:0] s_burstcnt,
	output wire        s_busy,
	output wire [63:0] s_dout,
	output wire        s_dout_ready,
	input  wire        s_rd,
	input  wire [63:0] s_din,
	input  wire  [7:0] s_be,
	input  wire        s_we,

	output wire [28:0] m_addr,
	output wire  [7:0] m_burstcnt,
	input  wire        m_busy,
	input  wire [63:0] m_dout,
	input  wire        m_dout_ready,
	output wire        m_rd,
	output wire [63:0] m_din,
	output wire  [7:0] m_be,
	output wire        m_we
);

reg [100:0] ram [0:(1 << AW) - 1];   // {addr, be, data}
reg  [AW:0] wp = '0, rp = '0;
reg [100:0] q;                       // the RAM's registered output, valid when qv
reg         qv = 1'b0;
reg [100:0] o = '0;                  // the write on m_*, valid when ov
reg         ov = 1'b0;

wire [AW:0] used    = wp - rp;
wire        full    = used[AW];
wire        drained = ~|used & ~qv & ~ov;
wire        o_free  = ~ov | ~m_busy;
wire        rd_ram  = (|used) & (~qv | o_free);

assign s_busy       = s_we ? full : (~drained | m_busy);
assign s_dout       = m_dout;
assign s_dout_ready = m_dout_ready;

assign m_rd       = s_rd & drained;
assign m_we       = ov;
assign m_addr     = ov ? o[100:72] : s_addr;
assign m_burstcnt = ov ? 8'd1 : s_burstcnt;
assign m_be       = o[71:64];
assign m_din      = o[63:0];

always @(posedge clk) begin
	if (s_we & ~full) begin
		ram[wp[AW-1:0]] <= {s_addr, s_be, s_din};
		wp <= wp + 1'd1;
	end
	if (rd_ram) begin
		q  <= ram[rp[AW-1:0]];
		rp <= rp + 1'd1;
	end
	if (rd_ram) qv <= 1'b1;
	else if (qv & o_free) qv <= 1'b0;
	if (o_free) begin
		ov <= qv;
		if (qv) o <= q;
	end
end

endmodule

`default_nettype wire
