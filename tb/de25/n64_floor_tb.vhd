-- G1 (de25/SPEC.md 2.4): memorymux and DDR3Mux on a DDR model whose first word comes L clk_2x after RD is taken.
-- Writes the tables of de25/bench/g1-floor.md to OUTMD and one line per run to OUTCSV.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.pDDR3.all;

entity n64_floor_tb is
   generic
   (
      OUTMD  : string  := "g1-floor.tables.md";
      OUTCSV : string  := "g1-floor.csv";
      LMAX   : integer := 96
   );
end entity;

architecture sim of n64_floor_tb is

   constant NRCP : integer := 9;
   type t_int_arr is array(natural range <>) of integer;
   type t_str_arr is array(natural range <>) of string(1 to 40);
   constant RCP_IDX   : t_int_arr(0 to NRCP - 1) := (DDR3MUX_RSP, DDR3MUX_RDP, DDR3MUX_RDP, DDR3MUX_RDP, DDR3MUX_RDP,
                                                     DDR3MUX_RDP, DDR3MUX_VI, DDR3MUX_VI, DDR3MUX_VI);
   constant RCP_N     : t_int_arr(0 to NRCP - 1) := (16, 22, 32, 9, 81, 161, 96, 176, 336);
   constant RCP_NAME  : t_str_arr(0 to NRCP - 1) := (
      "RSP DMA block                           ",
      "RDP command fetch                       ",
      "RDP texture load (32-word read)         ",
      "RDP span read, 16-bit, 32 px            ",
      "RDP span read, 16-bit, 320 px           ",
      "RDP span read, 32-bit, 320 px           ",
      "VI line fetch, 16-bit 320 (96-word read)",
      "VI line fetch, 16-bit 640 / 32-bit 320  ",
      "VI line fetch, 32-bit 640               ");
   constant SHOW_L : t_int_arr := (1, 2, 3, 4, 6, 8, 12, 16, 20, 24, 28, 32, 40, 48, 64, 80, 96);
   constant CPU_N  : t_int_arr(0 to 2) := (1, 2, 4);

   signal clk1x, clk2x : std_logic := '0';
   signal running      : boolean := true;

   signal ddr3_BUSY       : std_logic := '0';
   signal ddr3_DOUT       : std_logic_vector(63 downto 0) := (others => '0');
   signal ddr3_DOUT_READY : std_logic := '0';
   signal ddr3_BURSTCNT   : std_logic_vector(7 downto 0);
   signal ddr3_ADDR       : std_logic_vector(28 downto 0);
   signal ddr3_DIN        : std_logic_vector(63 downto 0);
   signal ddr3_BE         : std_logic_vector(7 downto 0);
   signal ddr3_WE         : std_logic;
   signal ddr3_RD         : std_logic;

   signal rdram_request    : tDDDR3Single;
   signal rdram_rnw        : tDDDR3Single;
   signal rdram_address    : tDDDR3ReqAddr;
   signal rdram_burstcount : tDDDR3Burstcount;
   signal rdram_writeMask  : tDDDR3BwriteMask;
   signal rdram_dataWrite  : tDDDR3BwriteData;
   signal rdram_granted    : tDDDR3Single;
   signal rdram_granted2X  : tDDDR3Single;
   signal rdram_done       : tDDDR3Single;
   signal rdram_dataRead   : std_logic_vector(63 downto 0);

   signal cl_request : tDDDR3Single := (others => '0');
   signal cl_address : tDDDR3ReqAddr := (others => (others => '0'));
   signal cl_burst   : tDDDR3Burstcount := (others => (others => '0'));

   signal mm_request : std_logic;
   signal mm_rnw     : std_logic;
   signal mm_address : unsigned(27 downto 0);
   signal mm_burst   : unsigned(9 downto 0);
   signal mm_wmask   : std_logic_vector(7 downto 0);
   signal mm_wdata   : std_logic_vector(63 downto 0);

   signal PIfifo_Wr  : std_logic := '0';
   signal PIfifo_Din : std_logic_vector(92 downto 0) := (others => '0');

   signal FASTRAM      : std_logic := '0';
   signal mem_request  : std_logic := '0';
   signal mem_address  : unsigned(31 downto 0) := (others => '0');
   signal mem_size     : unsigned(2 downto 0) := "001";
   signal mem_dataRead : std_logic_vector(63 downto 0);
   signal mem_done     : std_logic;

   signal L   : integer := 4;
   signal GAP : integer := 0;
   signal model_overlap : integer := 0;

   function word(a : integer) return std_logic_vector is
   begin
      return std_logic_vector(to_unsigned(a mod 2**30, 32)) & x"5A00" & std_logic_vector(to_unsigned(a mod 2**16, 16));
   end function;

begin

   process
   begin
      while running loop
         clk1x <= '1'; clk2x <= '1'; wait for 4 ns;
         clk2x <= '0';               wait for 4 ns;
         clk1x <= '0'; clk2x <= '1'; wait for 4 ns;
         clk2x <= '0';               wait for 4 ns;
      end loop;
      wait;
   end process;

   gclients: for i in 0 to DDR3MUXCOUNT - 1 generate
      gmm: if i = DDR3MUX_MEMMUX generate
         rdram_request(i)    <= mm_request;
         rdram_rnw(i)        <= mm_rnw;
         rdram_address(i)    <= mm_address;
         rdram_burstcount(i) <= mm_burst;
         rdram_writeMask(i)  <= mm_wmask;
         rdram_dataWrite(i)  <= mm_wdata;
      end generate;
      gcl: if i /= DDR3MUX_MEMMUX generate
         rdram_request(i)    <= cl_request(i);
         rdram_rnw(i)        <= '1';
         rdram_address(i)    <= cl_address(i);
         rdram_burstcount(i) <= cl_burst(i);
         rdram_writeMask(i)  <= (others => '0');
         rdram_dataWrite(i)  <= (others => '0');
      end generate;
   end generate;

   iDDR3Mux : entity work.DDR3Mux
   generic map ( use2Xclock => '1' )
   port map
   (
      clk1x => clk1x, clk2x => clk2x, clk2xIndex => '1',
      RAMSIZE8 => '1', slow_in => "0000",
      error => open, error_fifo => open, error_outReq => open, error_outRSP => open,
      error_outRDP => open, error_outRDPZ => open, error_outPI => open,
      ddr3_BUSY => ddr3_BUSY, ddr3_DOUT => ddr3_DOUT, ddr3_DOUT_READY => ddr3_DOUT_READY,
      ddr3_BURSTCNT => ddr3_BURSTCNT, ddr3_ADDR => ddr3_ADDR, ddr3_DIN => ddr3_DIN, ddr3_BE => ddr3_BE,
      ddr3_WE => ddr3_WE, ddr3_RD => ddr3_RD,
      rdram_request => rdram_request, rdram_rnw => rdram_rnw, rdram_address => rdram_address,
      rdram_burstcount => rdram_burstcount, rdram_writeMask => rdram_writeMask, rdram_dataWrite => rdram_dataWrite,
      rdram_granted => rdram_granted, rdram_granted2X => rdram_granted2X, rdram_done => rdram_done,
      rdram_dataRead => rdram_dataRead,
      rspfifo_req => '0', rspfifo_reset => '0', rspfifo_Din => (others => '0'), rspfifo_Wr => '0',
      rspfifo_nearfull => open, rspfifo_empty => open,
      rdpfifo_Din => (others => '0'), rdpfifo_Wr => '0', rdpfifo_nearfull => open, rdpfifo_empty => open,
      rdpfifoZ_Din => (others => '0'), rdpfifoZ_Wr => '0', rdpfifoZ_nearfull => open, rdpfifoZ_empty => open,
      PIfifo_Din => PIfifo_Din, PIfifo_Wr => PIfifo_Wr, PIfifo_nearfull => open, PIfifo_empty => open,
      VIFBfifo_Din => (others => '0'), VIFBfifo_Wr => '0'
   );

   imemorymux : entity work.memorymux
   port map
   (
      clk1x => clk1x, ce => '1', reset => '0', FASTBUS => '0', FASTRAM => FASTRAM, error => open,
      mem_request => mem_request, mem_rnw => '1', mem_address => mem_address, mem_req64 => '1',
      mem_size => mem_size, mem_writeMask => (others => '0'), mem_dataWrite => (others => '0'),
      mem_dataRead => mem_dataRead, mem_done => mem_done,
      rdram_request => mm_request, rdram_rnw => mm_rnw, rdram_address => mm_address,
      rdram_burstcount => mm_burst, rdram_writeMask => mm_wmask, rdram_dataWrite => mm_wdata,
      rdram_done => rdram_done(DDR3MUX_MEMMUX), rdram_dataRead => rdram_dataRead,
      bus_RDR_addr => open, bus_RDR_dataWrite => open, bus_RDR_read => open, bus_RDR_write => open,
      bus_RDR_dataRead => (others => '0'), bus_RDR_done => '0',
      bus_RSP_addr => open, bus_RSP_dataWrite => open, bus_RSP_read => open, bus_RSP_write => open,
      bus_RSP_dataRead => (others => '0'), bus_RSP_done => '0',
      bus_RDP_addr => open, bus_RDP_dataWrite => open, bus_RDP_read => open, bus_RDP_write => open,
      bus_RDP_dataRead => (others => '0'), bus_RDP_done => '0',
      clearRepeat => open,
      bus_MI_addr => open, bus_MI_dataWrite => open, bus_MI_read => open, bus_MI_write => open,
      bus_MI_dataRead => (others => '0'), bus_MI_done => '0', repeatCount => (others => '0'), repeatOn => '0',
      bus_VI_addr => open, bus_VI_dataWrite => open, bus_VI_read => open, bus_VI_write => open,
      bus_VI_dataRead => (others => '0'), bus_VI_done => '0',
      bus_AI_addr => open, bus_AI_dataWrite => open, bus_AI_read => open, bus_AI_write => open,
      bus_AI_dataRead => (others => '0'), bus_AI_done => '0',
      bus_PIreg_addr => open, bus_PIreg_dataWrite => open, bus_PIreg_read => open, bus_PIreg_write => open,
      bus_PIreg_dataRead => (others => '0'), bus_PIreg_done => '0',
      bus_RI_addr => open, bus_RI_dataWrite => open, bus_RI_read => open, bus_RI_write => open,
      bus_RI_dataRead => (others => '0'), bus_RI_done => '0',
      bus_SI_addr => open, bus_SI_dataWrite => open, bus_SI_read => open, bus_SI_write => open,
      bus_SI_dataRead => (others => '0'), bus_SI_done => '0',
      bus_PIcart_addr => open, bus_PIcart_dataWrite => open, bus_PIcart_read => open, bus_PIcart_write => open,
      bus_PIcart_dataRead => (others => '0'), bus_PIcart_done => '0',
      bus_PIF_addr => open, bus_PIF_dataWrite => open, bus_PIF_read => open, bus_PIF_write => open,
      bus_PIF_dataRead => (others => '0'), bus_PIF_done => '0'
   );

   -- DDR model: BUSY never set; words of a burst GAP+1 clk_2x apart; the data word is its word address
   model: process (clk2x)
      variable cyc   : integer := 0;
      variable nxt   : integer := 0;
      variable left  : integer := 0;
      variable waddr : integer := 0;
   begin
      if rising_edge(clk2x) then
         cyc := cyc + 1;
         if (ddr3_RD = '1' and ddr3_BUSY = '0') then
            if (left /= 0) then model_overlap <= model_overlap + 1; end if;
            left  := to_integer(unsigned(ddr3_BURSTCNT));
            nxt   := cyc + L;
            waddr := to_integer(unsigned(ddr3_ADDR(24 downto 0)));
         end if;
         ddr3_DOUT_READY <= '0';
         ddr3_DOUT       <= x"DEADBEEFDEADBEEF";
         if (left > 0 and cyc + 1 = nxt) then
            ddr3_DOUT_READY <= '1';
            ddr3_DOUT       <= word(waddr);
            waddr := waddr + 1;
            left  := left - 1;
            nxt   := nxt + 1 + GAP;
         end if;
      end if;
   end process;

   stim: process
      type t_cpu is array(0 to 2, 0 to 1, 0 to 1, 0 to 1, 1 to LMAX) of integer;
      type t_rcp is array(0 to NRCP - 1, 0 to 1, 1 to LMAX) of integer;
      variable cpu_d1, cpu_ok, cpu_last : t_cpu;
      variable rcp_d1, rcp_d2, rcp_ok   : t_rcp;
      variable fails : integer := 0;
      variable runno : integer := 0;
      file fcsv : text;
      file fmd  : text;
      variable ln : line;

      type t_run is record
         k_issue, k_rd, k_last, words, k_d2, k_d1 : integer;
         ok : boolean;
      end record;

      procedure wline(s : string) is
         variable l : line;
      begin
         write(l, s); writeline(fmd, l);
      end procedure;

      function trim(s : string) return string is
         variable e : integer := s'right;
      begin
         while e > s'left and s(e) = ' ' loop e := e - 1; end loop;
         return s(s'left to e);
      end function;

      function img(i : integer) return string is
      begin
         return integer'image(i);
      end function;

      function ab(c : integer) return string is
      begin
         if c = 0 then return "A"; end if;
         return "B";
      end function;

      function words(n : integer) return string is
      begin
         if n = 1 then return "1 word"; end if;
         return integer'image(n) & " words";
      end function;

      procedure fail(m : string) is
      begin
         report m severity error;
         fails := fails + 1;
      end procedure;

      -- One read: cpu through memorymux (n = mem_size), else client idx with burst n. caseb: a PI FIFO write
      -- (2 clk_2x Wr to not-Empty) wins the mux on the edge the read would issue, so RD issues one clk_2x later.
      procedure one(cpu : boolean; idx, n : integer; caseb : boolean; r : out t_run) is
         variable k     : integer := 0;
         variable kpi   : integer;
         variable fa    : integer := 0;
         variable st    : boolean := false;
         variable got   : t_int_arr(0 to 511) := (others => -1);
         variable base  : integer;
         variable dw    : integer;
      begin
         runno := runno + 1;
         base  := 16#1000# + (runno mod 4000) * 8;
         r := (k_issue => -1, k_rd => -1, k_last => -1, words => 0, k_d2 => -1, k_d1 => -1, ok => true);
         if cpu then kpi := 1; else kpi := -1; end if;
         loop
            wait until rising_edge(clk2x);
            exit when clk1x = '0';
         end loop;
         if caseb and kpi = -1 then PIfifo_Wr <= '1'; end if;
         wait until rising_edge(clk2x);
         PIfifo_Wr <= '0';
         if cpu then
            mem_address <= to_unsigned(base * 8, 32);
            mem_size    <= to_unsigned(n, 3);
            mem_request <= '1';
         else
            cl_address(idx) <= to_unsigned(base * 8, 28);
            cl_burst(idx)   <= to_unsigned(n, 10);
            cl_request(idx) <= '1';
         end if;
         loop
            wait until rising_edge(clk2x);
            k := k + 1;
            PIfifo_Wr <= '0';
            if caseb and k = kpi then PIfifo_Wr <= '1'; end if;
            if k = 2 then
               mem_request <= '0';
               cl_request  <= (others => '0');
            end if;
            -- values read here are the ones the DUT samples at this edge
            if ddr3_RD = '1' and r.k_rd < 0 then r.k_rd := k; r.k_issue := k - 1; end if;
            dw := to_integer(unsigned(ddr3_DOUT(15 downto 0))) - base;
            if cpu then
               -- cache fill, as cpu_instrcache.vhd:144-161 and cpu_datacache.vhd:228-245
               if st and ddr3_DOUT_READY = '1' and fa <= 511 then got(fa) := dw; end if;
               if rdram_granted2X(DDR3MUX_MEMMUX) = '1' then
                  fa := 0; st := true;
               elsif ddr3_DOUT_READY = '1' then
                  if st and fa = n - 1 then st := false; end if;
                  fa := fa + 1;
               end if;
            else
               -- RDP fill, as RDP.vhd:773-795 and 811
               if st and ddr3_DOUT_READY = '1' and fa <= 511 then got(fa) := dw; end if;
               if rdram_granted(idx) = '1' then
                  fa := 0; st := true;
               elsif ddr3_DOUT_READY = '1' then
                  fa := fa + 1;
               end if;
               if rdram_done(idx) = '1' then st := false; end if;
            end if;
            if ddr3_DOUT_READY = '1' then r.words := r.words + 1; r.k_last := k; end if;
            if cpu then
               if clk1x = '1' and mem_done = '1' then
                  r.k_d1 := k;
                  if n = 1 then r.ok := mem_dataRead = word(base); end if;
                  exit;
               end if;
            else
               if rdram_done(idx) = '1' and r.k_d2 < 0 then r.k_d2 := k; end if;
               if clk1x = '1' and rdram_done(idx) = '1' then r.k_d1 := k; exit; end if;
            end if;
            if k > 20000 then
               fail("timeout");
               r.ok := false;
               exit;
            end if;
         end loop;
         if r.words /= n then r.ok := false; end if;
         if not (cpu and n = 1) then
            for i in 0 to n - 1 loop
               if got(i) /= i then r.ok := false; end if;
            end loop;
         end if;
         for i in 1 to 16 loop wait until rising_edge(clk2x); end loop;
      end procedure;

      -- smallest b with d = ceil((L + b) / 2) for every L in [lo, LMAX]; -999 if none
      impure function fit(d : t_int_arr; lo : integer) return integer is
         variable okb : boolean;
      begin
         for b in -20 to 200 loop
            okb := true;
            for li in lo to LMAX loop
               if d(li) /= (li + b + 1) / 2 then okb := false; end if;
            end loop;
            if okb then return b; end if;
         end loop;
         return -999;
      end function;

      variable r : t_run;
      variable ref, lf, lfl, sl, ic, b : integer;
      variable mono, s_ok : boolean;
      variable d : t_int_arr(1 to LMAX);
      constant RCP_SHOW : t_int_arr := (4, 16, 24, 32, 40, 48, 64);
   begin
      file_open(fcsv, OUTCSV, write_mode);
      write(ln, string'("path,name,words,fastram,case,gap,L,k_issue,k_rd,k_last,k_done2x,k_done1x,data_ok"));
      writeline(fcsv, ln);
      for i in 1 to 8 loop wait until rising_edge(clk2x); end loop;

      for s in 0 to 2 loop
         for f in 0 to 1 loop
            for c in 0 to 1 loop
               for g in 0 to 1 loop
                  for li in 1 to LMAX loop
                     L <= li; GAP <= g;
                     if f = 1 then FASTRAM <= '1'; else FASTRAM <= '0'; end if;
                     one(true, DDR3MUX_MEMMUX, CPU_N(s), c = 1, r);
                     if (r.k_issue mod 2) /= c then fail("alignment case not reached"); end if;
                     cpu_d1(s, f, c, g, li)   := r.k_d1 / 2;
                     cpu_last(s, f, c, g, li) := r.k_last - r.k_rd;
                     cpu_ok(s, f, c, g, li)   := boolean'pos(r.ok);
                     write(ln, "cpu,size " & img(CPU_N(s)) & "," & img(CPU_N(s)) & "," & img(f) & "," & ab(c) &
                           "," & img(g) & "," & img(li) & "," & img(r.k_issue) & "," & img(r.k_rd) & "," &
                           img(r.k_last) & ",," & img(r.k_d1) & "," & boolean'image(r.ok));
                     writeline(fcsv, ln);
                  end loop;
               end loop;
            end loop;
         end loop;
      end loop;

      for p in 0 to NRCP - 1 loop
         for c in 0 to 1 loop
            for li in 1 to LMAX loop
               L <= li; GAP <= 0;
               one(false, RCP_IDX(p), RCP_N(p), c = 1, r);
               if (r.k_issue mod 2) /= c then fail("alignment case not reached"); end if;
               rcp_d1(p, c, li) := r.k_d1;
               rcp_d2(p, c, li) := r.k_d2;
               rcp_ok(p, c, li) := boolean'pos(r.ok);
               write(ln, "rcp," & trim(RCP_NAME(p)) & "," & img(RCP_N(p)) & ",," & ab(c) & ",0," & img(li) &
                     "," & img(r.k_issue) & "," & img(r.k_rd) & "," & img(r.k_last) & "," & img(r.k_d2) & "," &
                     img(r.k_d1) & "," & boolean'image(r.ok));
               writeline(fcsv, ln);
            end loop;
         end loop;
      end loop;
      file_close(fcsv);
      if model_overlap /= 0 then fail("two reads in flight at the model"); end if;

      file_open(fmd, OUTMD, write_mode);
      wline("Table 1. CPU RAM read through `memorymux`, `FASTRAM` 0. mem_done in `clk_1x` cycles; L and L_floor in");
      wline("`clk_2x` cycles.");
      wline("");
      wline("| Read | Case | Gap | mem_done at L = 4 | L_floor (to first word) | L_floor, RD to last word | ns | mem_done at L_floor + 1 |");
      wline("|---|---|---|---|---|---|---|---|");
      for s in 0 to 2 loop
         for c in 0 to 1 loop
            for g in 0 to 1 loop
               ref := cpu_d1(s, 0, c, g, 4);
               lf  := 0;
               for li in 1 to LMAX loop
                  exit when cpu_d1(s, 0, c, g, li) /= ref;
                  lf := li;
               end loop;
               mono := true;
               for li in lf + 1 to LMAX loop
                  if cpu_d1(s, 0, c, g, li) <= ref then mono := false; end if;
                  if li > lf + 1 and cpu_d1(s, 0, c, g, li) < cpu_d1(s, 0, c, g, li - 1) then mono := false; end if;
               end loop;
               if not mono or lf = LMAX or lf < 4 then fail("floor not monotone or not inside the sweep"); end if;
               lfl := cpu_last(s, 0, c, g, lf);
               wline("| " & words(CPU_N(s)) & " | " & ab(c) & " | " & img(g) & " | " & img(ref) & " | " &
                     img(lf) & " | " & img(lfl) & " | " & img(lfl * 8) & " | " & img(cpu_d1(s, 0, c, g, lf + 1)) & " |");
            end loop;
         end loop;
      end loop;
      wline("");

      wline("Table 2. CPU RAM read: mem_done (`clk_1x`) against L, gap 0. F0/F1 = `FASTRAM` 0/1; A/B = case.");
      wline("");
      wline("| L | 1 word F0 A | 2 words F0 A | 4 words F0 A | 1 word F1 A | 2 words F1 A | 4 words F1 A | 1 word F1 B | 2 words F1 B | 4 words F1 B |");
      wline("|---|---|---|---|---|---|---|---|---|---|");
      for i in SHOW_L'range loop
         if SHOW_L(i) <= LMAX then
            write(ln, "| " & img(SHOW_L(i)));
            for s in 0 to 2 loop write(ln, " | " & img(cpu_d1(s, 0, 0, 0, SHOW_L(i)))); end loop;
            for s in 0 to 2 loop write(ln, " | " & img(cpu_d1(s, 1, 0, 0, SHOW_L(i)))); end loop;
            for s in 0 to 2 loop write(ln, " | " & img(cpu_d1(s, 1, 1, 0, SHOW_L(i)))); end loop;
            write(ln, string'(" |"));
            writeline(fmd, ln);
         end if;
      end loop;
      wline("");
      wline("`FASTRAM` 1, fitted over every L from 3 to " & img(LMAX) & ": mem_done = ceil((L + b) / 2) `clk_1x`.");
      wline("");
      wline("| Read | b, case A, gap 0 | case B, gap 0 | case A, gap 1 | case B, gap 1 |");
      wline("|---|---|---|---|---|");
      for s in 0 to 2 loop
         write(ln, "| " & words(CPU_N(s)));
         for g in 0 to 1 loop
            for c in 0 to 1 loop
               for li in 1 to LMAX loop d(li) := cpu_d1(s, 1, c, g, li); end loop;
               b := fit(d, 3);
               if b = -999 then fail("FASTRAM 1 table is not ceil((L + b) / 2)"); end if;
               write(ln, " | " & img(b));
            end loop;
         end loop;
         write(ln, string'(" |"));
         writeline(fmd, ln);
      end loop;
      wline("");

      wline("Table 3. RCP clients straight on `DDR3Mux`, gap 0: request to `rdram_done`, exact in `clk_2x` for every L");
      wline("from 1 to " & img(LMAX) & ", then as the `clk_1x` client sees it.");
      wline("");
      write(ln, string'("| Client | Words | done, case A (clk_2x) | case B (clk_2x)"));
      for i in RCP_SHOW'range loop write(ln, " | clk_1x at L = " & img(RCP_SHOW(i))); end loop;
      write(ln, string'(" |")); writeline(fmd, ln);
      write(ln, string'("|---|---|---|---"));
      for i in RCP_SHOW'range loop write(ln, string'("|---")); end loop;
      write(ln, string'("|")); writeline(fmd, ln);
      for p in 0 to NRCP - 1 loop
         write(ln, "| " & trim(RCP_NAME(p)) & " | " & img(RCP_N(p)));
         for c in 0 to 1 loop
            sl := rcp_d2(p, c, 2) - rcp_d2(p, c, 1);
            ic := rcp_d2(p, c, 1) - sl;
            for li in 1 to LMAX loop
               if rcp_d2(p, c, li) /= ic + sl * li then fail("RCP done not linear in L"); end if;
            end loop;
            if sl = 1 then write(ln, " | L + " & img(ic)); else write(ln, " | " & img(sl) & "L + " & img(ic)); end if;
         end loop;
         for i in RCP_SHOW'range loop
            if RCP_SHOW(i) <= LMAX then write(ln, " | " & img(rcp_d1(p, 0, RCP_SHOW(i)) / 2)); end if;
         end loop;
         write(ln, string'(" |"));
         writeline(fmd, ln);
      end loop;
      wline("");

      wline("Table 4. Data: the smallest L from which every L up to " & img(LMAX) & " delivers every word where the");
      wline("client stores it (both `FASTRAM` values and both gaps for the CPU).");
      wline("");
      wline("| Path | Case A | Case B |");
      wline("|---|---|---|");
      for s in 0 to 2 loop
         if s = 0 then write(ln, string'("| CPU, 1 word, uncached (mem_dataRead)"));
         else write(ln, "| CPU, " & words(CPU_N(s)) & ", cache fill"); end if;
         for c in 0 to 1 loop
            lf := LMAX + 1;
            for li in LMAX downto 1 loop
               s_ok := true;
               for f in 0 to 1 loop
                  for g in 0 to 1 loop
                     if cpu_ok(s, f, c, g, li) = 0 then s_ok := false; end if;
                  end loop;
               end loop;
               exit when not s_ok;
               lf := li;
            end loop;
            write(ln, " | " & img(lf));
         end loop;
         write(ln, string'(" |"));
         writeline(fmd, ln);
      end loop;
      for p in 0 to NRCP - 1 loop
         write(ln, "| " & trim(RCP_NAME(p)) & ", RDP-style fill");
         for c in 0 to 1 loop
            lf := LMAX + 1;
            for li in LMAX downto 1 loop
               exit when rcp_ok(p, c, li) = 0;
               lf := li;
            end loop;
            write(ln, " | " & img(lf));
         end loop;
         write(ln, string'(" |"));
         writeline(fmd, ln);
      end loop;
      file_close(fmd);

      if fails = 0 then report "PASS" severity note; else report "FAIL " & img(fails) severity note; end if;
      running <= false;
      wait;
   end process;

end architecture;
