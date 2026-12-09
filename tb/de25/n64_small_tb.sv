// cpu_mul_a5 (via GHDL's Verilog netlist) against Intel's altmult_add: output register on CLOCK0, inputs unregistered.
module tb_mul;
	reg clk = 0, sign = 0; reg [63:0] a = 0, b = 0;
	wire [127:0] dut, ref_o;
	cpu_mul d (.clk(clk), .sign(sign), .value1_in(a), .value2_in(b), .result(dut));
	altmult_add #(.number_of_multipliers(1), .width_a(64), .width_b(64), .width_result(128),
		.representation_a("UNSIGNED"), .representation_b("UNSIGNED"), .port_signa("PORT_USED"), .port_signb("PORT_USED"),
		.port_addnsub1("PORT_UNUSED"), .port_addnsub3("PORT_UNUSED"), .signed_register_a("UNREGISTERED"), .signed_register_b("UNREGISTERED"),
		.input_register_a0("UNREGISTERED"), .input_register_b0("UNREGISTERED"), .multiplier_register0("UNREGISTERED"),
		.output_register("CLOCK0"), .intended_device_family("Cyclone V"), .lpm_type("altmult_add"))
		r (.dataa(a), .datab(b), .signa(sign), .signb(sign), .clock0(clk), .clock1(1'b0), .clock2(1'b0), .clock3(1'b0),
		   .aclr0(1'b0), .aclr1(1'b0), .aclr2(1'b0), .aclr3(1'b0), .ena0(1'b1), .ena1(1'b1), .ena2(1'b1), .ena3(1'b1),
		   .result(ref_o));
	always #5 clk = ~clk;
	integer i, bad = 0, n = 0, seed = 7, k;
	reg [63:0] corner [0:15];
	reg [127:0] pd, pr;
	task check; begin // called at a negedge just after the inputs changed: no change before the posedge, new product after it
		pd = dut; pr = ref_o; #2;
		if (dut !== pd || ref_o !== pr) begin bad = bad + 1; if (bad < 6) $display("EARLY CHANGE dut=%b ref=%b", dut !== pd, ref_o !== pr); end
		@(posedge clk); #1;
		n = n + 1;
		if (dut !== ref_o) begin bad = bad + 1; if (bad < 6) $display("MISMATCH sign=%b a=%h b=%h dut=%h ref=%h", sign, a, b, dut, ref_o); end
		@(negedge clk);
	end endtask
	initial begin
		corner[0] = 0; corner[1] = 1; corner[2] = 64'hFFFFFFFFFFFFFFFF; corner[3] = 64'h8000000000000000;
		corner[4] = 64'h7FFFFFFFFFFFFFFF; corner[5] = 64'h00000000FFFFFFFF; corner[6] = 64'h0000000080000000;
		corner[7] = 64'hFFFFFFFF80000000; corner[8] = 64'hFFFFFFFF00000000; corner[9] = 64'h0000000100000000;
		corner[10] = 2; corner[11] = 64'hFFFFFFFFFFFFFFFE; corner[12] = 64'h8000000000000001; corner[13] = 64'h00000000FFFFFFFE;
		corner[14] = 64'h5555555555555555; corner[15] = 64'hAAAAAAAAAAAAAAAA;
		@(negedge clk);
		for (k = 0; k < 2; k = k + 1) begin
			sign = k[0];
			for (i = 0; i < 256; i = i + 1) begin a = corner[i[7:4]]; b = corner[i[3:0]]; check; end
		end
		for (i = 0; i < `MUL_PAIRS; i = i + 1) begin
			a = {$random(seed), $random(seed)}; b = {$random(seed), $random(seed)};
			case ($random(seed) & 7) // vary magnitude so small and sign-extended operands occur too
				0: a = {{32{a[31]}}, a[31:0]};
				1: b = {{32{b[31]}}, b[31:0]};
				2: a = {32'b0, a[31:0]};
				3: b = {32'b0, b[31:0]};
				default: ;
			endcase
			sign = $random(seed);
			check;
		end
		$display("%s cpu_mul pairs=%0d (corner set both signs: 512) mismatches=%0d t=%0t", bad ? "FAIL" : "PASS", n, bad, $time);
		#250000; $finish; // the Shiftreg benches run 200000 time units
	end
endmodule
