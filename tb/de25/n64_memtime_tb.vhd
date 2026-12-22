-- SPDX-License-Identifier: GPL-3.0-or-later
-- cpu + memorymux + DDR3Mux running n64_memtime.py's image from a DDRAM-shaped memory whose latency is fixed (L) or drawn
-- from a board's measured spread (DIST 10: DE10, 25: DE25 build 2). Prints each result word as "P n" (de25/bench/memtime.md).
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use ieee.std_logic_textio.all; use std.textio.all; use ieee.math_real.all; use work.pDDR3.all; use work.pexport.all;
entity n64_memtime_tb is generic (PROG : string := "p.hex"; DIST : integer := 0; L : integer := 24; NREC : integer := 400; SEED : integer := 1; CW, FASTRAM : std_logic := '0'); end;
architecture s of n64_memtime_tb is
 signal clk1x, clk2x, clk93 : std_logic := '0'; signal run : boolean := true;
 signal reset, SS_reset, ss_wr : std_logic := '1'; signal ss_adr : unsigned(11 downto 0) := (others=>'0'); signal ss_dat : std_logic_vector(63 downto 0) := (others=>'0');
 signal pc : unsigned(31 downto 0);
 signal mem_request, mem_rnw, mem_req64, mem_done : std_logic; signal mem_address : unsigned(31 downto 0); signal mem_size : unsigned(2 downto 0);
 signal mem_writeMask : std_logic_vector(7 downto 0); signal mem_dataWrite, mem_dataRead : std_logic_vector(63 downto 0);
 signal BUSY : std_logic := '0'; signal DOUT, DIN : std_logic_vector(63 downto 0) := (others=>'0'); signal DV, WE, RD : std_logic := '0';
 signal BC, BE : std_logic_vector(7 downto 0); signal ADDR : std_logic_vector(28 downto 0);
 signal rq, rnw, gr, gr2, dn : tDDDR3Single := (others=>'0'); signal ad : tDDDR3ReqAddr := (others=>(others=>'0')); signal bu : tDDDR3Burstcount := (others=>(others=>'0'));
 signal wm : tDDDR3BwriteMask := (others=>(others=>'0')); signal wd : tDDDR3BwriteData := (others=>(others=>'0')); signal rdata : std_logic_vector(63 downto 0);
 signal mr, mw : std_logic; signal ma : unsigned(27 downto 0); signal mb : unsigned(9 downto 0); signal mm : std_logic_vector(7 downto 0); signal md : std_logic_vector(63 downto 0);
 signal e_i, e_s, e_x, e_f : std_logic;
 constant Z32 : std_logic_vector(31 downto 0) := (others=>'0');

 -- RD to first word on the boards, clk_2x (ddrlat's 4-word histograms less 3): DE25 build 2 and DE10; the tails are grouped
 type tab is array(natural range <>) of integer;
 constant V25 : tab := (25,26,27,28,30,34,38,42,55); constant N25 : tab := (17801,44036,1238,291,658,653,337,360,162);
 constant V10 : tab := (15,16,17,18,19,20,24,30,36,42,48,55); constant N10 : tab := (80,19434,12436,26756,1996,439,1400,700,900,500,700,195);
 function pick(d : integer; x : real) return integer is variable t, n : integer := 0; begin
  if d = 25 then for k in N25'range loop t := t + N25(k); end loop; for k in N25'range loop n := n + N25(k); if x * real(t) < real(n) then return V25(k); end if; end loop; return V25(0);
  else for k in N10'range loop t := t + N10(k); end loop; for k in N10'range loop n := n + N10(k); if x * real(t) < real(n) then return V10(k); end if; end loop; return V10(0); end if; end;
begin
 -- 24 ns frame: clk_2x 6 ns, clk_1x 12 ns, clk_93 8 ns, all rising together at 0 (ratio 125 : 62.5 : 93.75)
 process variable t : integer := 0; begin
  while run loop
   if t mod 6 = 0 then clk2x <= '1'; elsif t mod 6 = 3 then clk2x <= '0'; end if;
   if t mod 12 = 0 then clk1x <= '1'; elsif t mod 12 = 6 then clk1x <= '0'; end if;
   if t mod 8 = 0 then clk93 <= '1'; elsif t mod 8 = 4 then clk93 <= '0'; end if;
   wait for 1 ns; t := (t + 1) mod 24;
  end loop; wait; end process;

 icpu : entity work.cpu port map (clk1x=>clk1x, clk93=>clk93, clk2x=>clk2x, ce_1x=>'1', ce_93=>'1', reset_1x=>reset, reset_93=>reset, preNMI=>'0',
  INSTRCACHEON=>'1', DATACACHEON=>'1', DATACACHESLOW=>"0000", DATACACHEFORCEWEB=>'0', DATACACHETLBON=>'1', RANDOMMISS=>"0000", DISABLE_BOOTCOUNT=>'0', DISABLE_DTLBMINI=>'0',
  irqRequest=>'0', irqCartRequest=>'0', cpuPaused=>'0', error_instr=>e_i, error_stall=>e_s, error_exception=>e_x, error_fifo=>e_f, dbg_pc=>pc, dbg_epc=>open, dbg_code=>open,
  mem_request=>mem_request, mem_rnw=>mem_rnw, mem_address=>mem_address, mem_req64=>mem_req64, mem_size=>mem_size, mem_writeMask=>mem_writeMask, mem_dataWrite=>mem_dataWrite,
  mem_dataRead=>mem_dataRead, mem_done=>mem_done, rdram_granted2x=>gr2(DDR3MUX_MEMMUX), rdram_done=>dn(DDR3MUX_MEMMUX), ddr3_DOUT=>DOUT, ddr3_DOUT_READY=>DV,
  ram_done=>'0', ram_rnw=>'0', ram_dataRead=>Z32, SS_reset=>SS_reset, loading_savestate=>'0', SS_DataWrite=>ss_dat, SS_Adr=>ss_adr, SS_wren_CPU=>ss_wr, SS_rden_CPU=>'0');

 imm : entity work.memorymux generic map (CONSOLEWAITS=>CW) port map (clk1x=>clk1x, ce=>'1', reset=>reset, FASTBUS=>'0', FASTRAM=>FASTRAM, error=>open, mem_request=>mem_request, mem_rnw=>mem_rnw, mem_address=>mem_address,
  mem_req64=>mem_req64, mem_size=>mem_size, mem_writeMask=>mem_writeMask, mem_dataWrite=>mem_dataWrite, mem_dataRead=>mem_dataRead, mem_done=>mem_done,
  rdram_request=>mr, rdram_rnw=>mw, rdram_address=>ma, rdram_burstcount=>mb, rdram_writeMask=>mm, rdram_dataWrite=>md, rdram_done=>dn(DDR3MUX_MEMMUX), rdram_dataRead=>rdata,
  bus_RDR_dataRead=>Z32, bus_RDR_done=>'0', bus_RSP_dataRead=>Z32, bus_RSP_done=>'0', bus_RDP_dataRead=>Z32, bus_RDP_done=>'0', bus_MI_dataRead=>Z32, bus_MI_done=>'0',
  repeatCount=>(others=>'0'), repeatOn=>'0', bus_VI_dataRead=>Z32, bus_VI_done=>'0', bus_AI_dataRead=>Z32, bus_AI_done=>'0', bus_PIreg_dataRead=>Z32, bus_PIreg_done=>'0',
  bus_RI_dataRead=>Z32, bus_RI_done=>'0', bus_SI_dataRead=>Z32, bus_SI_done=>'0', bus_PIcart_dataRead=>Z32, bus_PIcart_done=>'0', bus_PIF_dataRead=>Z32, bus_PIF_done=>'0');
 rq(DDR3MUX_MEMMUX)<=mr; rnw(DDR3MUX_MEMMUX)<=mw; ad(DDR3MUX_MEMMUX)<=ma; bu(DDR3MUX_MEMMUX)<=mb; wm(DDR3MUX_MEMMUX)<=mm; wd(DDR3MUX_MEMMUX)<=md;

 imux : entity work.DDR3Mux generic map (use2Xclock=>'1') port map (clk1x=>clk1x, clk2x=>clk2x, clk2xIndex=>'1', RAMSIZE8=>'1', slow_in=>"0000", ddr3_BUSY=>BUSY, ddr3_DOUT=>DOUT,
  ddr3_DOUT_READY=>DV, ddr3_BURSTCNT=>BC, ddr3_ADDR=>ADDR, ddr3_DIN=>DIN, ddr3_BE=>BE, ddr3_WE=>WE, ddr3_RD=>RD, rdram_request=>rq, rdram_rnw=>rnw, rdram_address=>ad,
  rdram_burstcount=>bu, rdram_writeMask=>wm, rdram_dataWrite=>wd, rdram_granted=>gr, rdram_granted2X=>gr2, rdram_done=>dn, rdram_dataRead=>rdata, rspfifo_req=>'0', rspfifo_reset=>'0',
  rspfifo_Din=>(others=>'0'), rspfifo_Wr=>'0', rdpfifo_Din=>(others=>'0'), rdpfifo_Wr=>'0', rdpfifoZ_Din=>(others=>'0'), rdpfifoZ_Wr=>'0', PIfifo_Din=>(others=>'0'), PIfifo_Wr=>'0',
  VIFBfifo_Din=>(others=>'0'), VIFBfifo_Wr=>'0');

 -- n64_floor_tb.vhd's DDR model on a 1 MiB memory: first word sampled L edges after RD, the next one a cycle
 process(clk2x) type t is array(0 to 131071) of std_logic_vector(63 downto 0); variable m : t := (others=>(others=>'0'));
  variable init : boolean := false; file f : text; variable ln : line; variable w : std_logic_vector(31 downto 0); variable i, cyc, nxt, left, wa, lat : integer := 0; variable s1 : integer := SEED; variable s2 : integer := 77; variable x : real;
 begin
  if not init then init := true; file_open(f, PROG, read_mode); i := 0;
   while not endfile(f) loop readline(f, ln); hread(ln, w);
    w := w(7 downto 0) & w(15 downto 8) & w(23 downto 16) & w(31 downto 24);
    if i mod 2 = 0 then m(16#1000#/8 + i/2)(31 downto 0) := w; else m(16#1000#/8 + i/2)(63 downto 32) := w; end if; i := i + 1; end loop; end if;
  if rising_edge(clk2x) then cyc := cyc + 1;
   if WE = '1' then for b in 0 to 7 loop if BE(b)='1' then m(to_integer(unsigned(ADDR(16 downto 0))))(8*b+7 downto 8*b) := DIN(8*b+7 downto 8*b); end if; end loop; end if;
   if RD = '1' then left := to_integer(unsigned(BC)); uniform(s1, s2, x); lat := L; if DIST > 0 then lat := pick(DIST, x); end if; nxt := cyc + lat; wa := to_integer(unsigned(ADDR(16 downto 0))); end if;
   DV <= '0'; DOUT <= x"DEADBEEFDEADBEEF";
   if left > 0 and cyc + 1 = nxt then DV <= '1'; DOUT <= m(wa); wa := wa + 1; left := left - 1; nxt := nxt + 1; end if;
  end if; end process;

 process begin
  reset <= '1'; SS_reset <= '1'; ss_wr <= '0'; for i in 1 to 20 loop wait until rising_edge(clk93); end loop;
  SS_reset <= '0'; for i in 1 to 4 loop wait until rising_edge(clk93); end loop;
  ss_adr <= to_unsigned(0, 12); ss_dat <= x"FFFFFFFF80001000"; ss_wr <= '1'; wait until rising_edge(clk93);
  ss_adr <= to_unsigned(80, 12); ss_dat <= x"000000007006E463"; wait until rising_edge(clk93); ss_wr <= '0';
  for i in 1 to 700 loop wait until rising_edge(clk1x); end loop; reset <= '0'; wait; end process;

 process(clk2x) variable n, cyc : integer := 0; variable ln : line; begin
  if rising_edge(clk2x) then cyc := cyc + 1;
   if WE = '1' and unsigned(ADDR(16 downto 0)) = 16#7FE0# then n := n + 1; write(ln, string'("P ")); write(ln, to_integer(signed(std_logic_vector'(DIN(7 downto 0) & DIN(15 downto 8) & DIN(23 downto 16) & DIN(31 downto 24))))); writeline(output, ln);
    if n > NREC then run <= false; end if; end if;
   if e_x = '1' and reset = '0' then report "exception" severity failure; end if; if cyc > 3000 * NREC + 50000 then report "timeout pc " & to_hstring(pc) severity failure; end if;
  end if; end process;
end;
