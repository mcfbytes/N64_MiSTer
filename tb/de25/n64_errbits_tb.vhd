-- T25 (de25/SPEC.md 5.6): random traffic on every DDR3Mux input against a DDR model with random latency and BUSY.
-- Bits 29/30 (error_VIFB, error_RDPFIFO, DE25_ERRBITS '1') must pulse one clk_2x after each write a full FIFO drops.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pDDR3.all;
use work.n64_errbits_pkg.all;

entity n64_errbits_tb is
   generic
   (
      SEED   : integer := 1;
      CYCLES : integer := 400000
   );
end entity;

architecture sim of n64_errbits_tb is

   signal clk1x, clk2x : std_logic := '0';
   signal running      : boolean := true;
   signal tog1x, tog2x : std_logic := '0';
   signal clk2xIndex   : std_logic := '0';

   signal ddr3_BUSY       : std_logic := '0';
   signal ddr3_DOUT       : std_logic_vector(63 downto 0) := (others => '0');
   signal ddr3_DOUT_READY : std_logic := '0';
   signal ddr3_BURSTCNT   : std_logic_vector(7 downto 0);
   signal ddr3_ADDR       : std_logic_vector(28 downto 0);
   signal ddr3_DIN        : std_logic_vector(63 downto 0);
   signal ddr3_BE         : std_logic_vector(7 downto 0);
   signal ddr3_WE         : std_logic;
   signal ddr3_RD         : std_logic;

   signal rdram_request    : tDDDR3Single := (others => '0');
   signal rdram_rnw        : tDDDR3Single := (others => '1');
   signal rdram_address    : tDDDR3ReqAddr := (others => (others => '0'));
   signal rdram_burstcount : tDDDR3Burstcount := (others => to_unsigned(1, 10));
   signal rdram_writeMask  : tDDDR3BwriteMask := (others => (others => '1'));
   signal rdram_dataWrite  : tDDDR3BwriteData := (others => (others => '0'));
   signal rdram_granted    : tDDDR3Single;
   signal rdram_granted2X  : tDDDR3Single;
   signal rdram_done       : tDDDR3Single;
   signal rdram_dataRead   : std_logic_vector(63 downto 0);

   signal slow_in       : std_logic_vector(3 downto 0) := "0000";
   signal rspfifo_req   : std_logic := '0';
   signal rspfifo_reset : std_logic := '0';
   signal rspfifo_Din   : std_logic_vector(84 downto 0) := (others => '0');
   signal rspfifo_Wr    : std_logic := '0';
   signal rspfifo_empty : std_logic;
   signal rdpfifo_Din   : std_logic_vector(91 downto 0) := (others => '0');
   signal rdpfifo_Wr    : std_logic := '0';
   signal rdpfifoZ_Din  : std_logic_vector(91 downto 0) := (others => '0');
   signal rdpfifoZ_Wr   : std_logic := '0';
   signal PIfifo_Din    : std_logic_vector(92 downto 0) := (others => '0');
   signal PIfifo_Wr     : std_logic := '0';
   signal VIFBfifo_Din  : std_logic_vector(87 downto 0) := (others => '0');
   signal VIFBfifo_Wr   : std_logic := '0';
   signal error_VIFB    : std_logic;
   signal error_RDPFIFO : std_logic;

   signal drain : boolean := false;   -- end of run: stop FIFO writes, BUSY low, let everything reach the model

   -- tags in DIN(63 downto 60): 1 RDP, 2 RDP Z, 3 VI FB, 4 PI, 5 RSP, 0 a client write; serial in (31 downto 0)
   constant NTAG : integer := 6;
   constant MAXSER : integer := 2**20;
   type t_seen is array(0 to MAXSER - 1) of boolean;
   type t_seen_arr is array(1 to 3) of t_seen;
   type t_cnt is array(1 to 3) of integer;

   -- minimal LFSR random (deterministic per SEED)
   type t_rng is record s : unsigned(31 downto 0); end record;
   procedure rnd(variable r : inout t_rng; variable v : out integer; n : integer) is
      variable x : unsigned(31 downto 0) := r.s;
   begin
      x := x xor shift_left(x, 13); x := x xor shift_right(x, 17); x := x xor shift_left(x, 5);
      r.s := x;
      v := to_integer(x(30 downto 0)) mod n;
   end procedure;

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

   -- clk2xIndex as n64top.vhd makes it (use2Xclock '1')
   tog1x <= not tog1x when rising_edge(clk1x);
   process (clk2x)
   begin
      if rising_edge(clk2x) then
         tog2x      <= tog1x;
         clk2xIndex <= '0';
         if (tog2x = tog1x) then clk2xIndex <= '1'; end if;
      end if;
   end process;

   idut : entity work.DDR3Mux
   generic map (use2Xclock => '1')
   port map
   (
      clk1x => clk1x, clk2x => clk2x, clk2xIndex => clk2xIndex, RAMSIZE8 => '1', slow_in => slow_in,
      error => open, error_fifo => open, error_outReq => open, error_outRSP => open,
      error_outRDP => open, error_outRDPZ => open, error_outPI => open,
      error_VIFB => error_VIFB, error_RDPFIFO => error_RDPFIFO,
      ddr3_BUSY => ddr3_BUSY, ddr3_DOUT => ddr3_DOUT, ddr3_DOUT_READY => ddr3_DOUT_READY,
      ddr3_BURSTCNT => ddr3_BURSTCNT, ddr3_ADDR => ddr3_ADDR, ddr3_DIN => ddr3_DIN, ddr3_BE => ddr3_BE,
      ddr3_WE => ddr3_WE, ddr3_RD => ddr3_RD,
      rdram_request => rdram_request, rdram_rnw => rdram_rnw, rdram_address => rdram_address,
      rdram_burstcount => rdram_burstcount, rdram_writeMask => rdram_writeMask, rdram_dataWrite => rdram_dataWrite,
      rdram_granted => rdram_granted, rdram_granted2X => rdram_granted2X, rdram_done => rdram_done,
      rdram_dataRead => rdram_dataRead,
      rspfifo_req => rspfifo_req, rspfifo_reset => rspfifo_reset, rspfifo_Din => rspfifo_Din, rspfifo_Wr => rspfifo_Wr,
      rspfifo_nearfull => open, rspfifo_empty => rspfifo_empty,
      rdpfifo_Din => rdpfifo_Din, rdpfifo_Wr => rdpfifo_Wr, rdpfifo_nearfull => open, rdpfifo_empty => open,
      rdpfifoZ_Din => rdpfifoZ_Din, rdpfifoZ_Wr => rdpfifoZ_Wr, rdpfifoZ_nearfull => open, rdpfifoZ_empty => open,
      PIfifo_Din => PIfifo_Din, PIfifo_Wr => PIfifo_Wr, PIfifo_nearfull => open, PIfifo_empty => open,
      VIFBfifo_Din => VIFBfifo_Din, VIFBfifo_Wr => VIFBfifo_Wr
   );

   -- DDR model: BUSY in random stretches (long ones fill the 1023-word VI FIFO); reads answered after a random latency
   model: process (clk2x)
      variable rg    : t_rng := (s => to_unsigned(16#1234567# + SEED * 7919, 32));
      variable v     : integer;
      variable left  : integer := 0;
      variable lat : integer := 0;
      variable waddr : integer := 0;
      variable bleft : integer := 0;
   begin
      if rising_edge(clk2x) then
         if (ddr3_RD = '1' and ddr3_BUSY = '0') then
            left  := to_integer(unsigned(ddr3_BURSTCNT));
            rnd(rg, v, 40); lat := 1 + v;
            waddr := to_integer(unsigned(ddr3_ADDR(23 downto 0)));
         end if;
         ddr3_DOUT_READY <= '0';
         ddr3_DOUT       <= x"DEADBEEFDEADBEEF";
         if left > 0 then
            if lat > 0 then
               lat := lat - 1;
            else
               ddr3_DOUT_READY <= '1';
               ddr3_DOUT       <= std_logic_vector(to_unsigned(waddr, 32)) & x"0000A5A5";
               waddr := waddr + 1;
               left  := left - 1;
               rnd(rg, v, 4); if v = 0 then lat := 1; end if;
            end if;
         end if;
         if drain then
            ddr3_BUSY <= '0';
         elsif bleft > 0 then
            bleft := bleft - 1;
         else
            rnd(rg, v, 100);
            if v < 3 then
               ddr3_BUSY <= '1'; rnd(rg, v, 4000); bleft := v;          -- long stall
            elsif v < 40 then
               ddr3_BUSY <= '1'; rnd(rg, v, 4); bleft := v;             -- short stall
            else
               ddr3_BUSY <= '0'; rnd(rg, v, 300); bleft := v;
            end if;
         end if;
      end if;
   end process;

   -- clients 0..8 except the FIFO-only paths: random reads and writes, each waits for its done
   gcl: for c in 0 to DDR3MUXCOUNT - 1 generate
      cl: process
         variable rg : t_rng := (s => to_unsigned(16#1E3779B9# + c * 104729 + SEED, 32));
         variable v, n : integer;
         variable k : integer;
      begin
         wait until rising_edge(clk1x);
         loop
            rnd(rg, v, 2000); for i in 0 to v loop wait until rising_edge(clk1x); end loop;
            exit when drain;
            rnd(rg, v, 100);
            if v < 5 then n := 256 + v * 20; else rnd(rg, n, 64); n := n + 1; end if;
            rdram_burstcount(c) <= to_unsigned(n, 10);
            rnd(rg, v, 2**20); rdram_address(c) <= to_unsigned(v * 8, 28);
            rnd(rg, v, 3);
            if v = 0 then rdram_rnw(c) <= '0'; rdram_burstcount(c) <= to_unsigned(1, 10); else rdram_rnw(c) <= '1'; end if;
            rnd(rg, v, 2**24); rdram_dataWrite(c) <= x"0" & std_logic_vector(to_unsigned(v, 60));
            rdram_request(c) <= '1';
            wait until rising_edge(clk1x);
            rdram_request(c) <= '0';
            k := 0;
            loop
               wait until rising_edge(clk1x);
               k := k + 1;
               exit when rdram_done(c) = '1' or k > 200000;
            end loop;
            assert k <= 200000 report "client " & integer'image(c) & " never done" severity error;
         end loop;
         wait;
      end process;
   end generate;

   -- FIFO writers on clk_2x: rates change every few thousand cycles; RDP and Z never write on the same edge
   fw: process
      variable rg : t_rng := (s => to_unsigned(16#2545F491# + SEED, 32));
      variable v, rate_rdp, rate_z, rate_vi, rate_pi, seg : integer := 0;
      variable ser : t_cnt := (others => 0);
      variable pser, rser : integer := 0;
      variable rsp_left : integer := 0;
   begin
      for cyc in 0 to CYCLES loop
         wait until rising_edge(clk2x);
         -- serials first: count the write the FIFO took at this edge, so every tag is unique per FIFO
         if clk2xIndex = '1' then
            if rdpfifo_Wr = '1'  then ser(1) := ser(1) + 1; end if;
            if rdpfifoZ_Wr = '1' then ser(2) := ser(2) + 1; end if;
            if VIFBfifo_Wr = '1' then ser(3) := ser(3) + 1; end if;
            if PIfifo_Wr = '1'   then pser := pser + 1; end if;
            if rspfifo_Wr = '1'  then rser := rser + 1; rsp_left := rsp_left - 1; end if;
         end if;
         if seg = 0 then
            rnd(rg, rate_rdp, 101); rnd(rg, rate_z, 101); rnd(rg, rate_vi, 101); rnd(rg, rate_pi, 8);
            rnd(rg, seg, 6000);
         else
            seg := seg - 1;
         end if;
         rdpfifo_Wr <= '0'; rdpfifoZ_Wr <= '0'; VIFBfifo_Wr <= '0'; PIfifo_Wr <= '0'; rspfifo_Wr <= '0';
         rnd(rg, v, 100);
         if v < rate_rdp then
            rdpfifo_Wr  <= '1';
            rdpfifo_Din <= x"FF" & std_logic_vector(to_unsigned(ser(1) mod 2**19, 20)) & x"1" & x"0000000" & std_logic_vector(to_unsigned(ser(1), 32));
         else
            rnd(rg, v, 100);
            if v < rate_z then
               rdpfifoZ_Wr  <= '1';
               rdpfifoZ_Din <= x"FF" & std_logic_vector(to_unsigned(ser(2) mod 2**19, 20)) & x"2" & x"0000000" & std_logic_vector(to_unsigned(ser(2), 32));
            end if;
         end if;
         rnd(rg, v, 100);
         if v < rate_vi then
            VIFBfifo_Wr  <= '1';
            VIFBfifo_Din <= std_logic_vector(to_unsigned(16#100000# + ser(3) mod 2**20, 24)) & x"3" & x"0000000" & std_logic_vector(to_unsigned(ser(3), 32));
         end if;
         rnd(rg, v, 100);
         if v < rate_pi then
            PIfifo_Wr  <= '1';
            PIfifo_Din <= x"FF" & std_logic_vector(to_unsigned(pser mod 2**20, 21)) & x"4" & x"0000000" & std_logic_vector(to_unsigned(pser, 32));
         end if;
         -- an RSP DMA write block now and then (rspfifo_req held until its FIFO empties)
         if rsp_left = 0 and rspfifo_req = '1' and rspfifo_empty = '1' then
            rspfifo_req <= '0';
         elsif rspfifo_req = '0' then
            rnd(rg, v, 20000);
            if v = 0 then rspfifo_req <= '1'; rnd(rg, rsp_left, 24); rsp_left := rsp_left + 1; end if;
         end if;
         if rsp_left > 0 and rspfifo_req = '1' then
            rspfifo_Wr  <= '1';
            rspfifo_Din <= std_logic_vector(to_unsigned(rser mod 2**20, 21)) & x"5" & x"0000000" & std_logic_vector(to_unsigned(rser, 32));
         end if;
         rnd(rg, v, 50000);
         if v = 0 then rnd(rg, v, 4); slow_in <= std_logic_vector(to_unsigned(v, 4)); end if;
      end loop;
      rdpfifo_Wr <= '0'; rdpfifoZ_Wr <= '0'; VIFBfifo_Wr <= '0'; PIfifo_Wr <= '0'; rspfifo_Wr <= '0';
      wait;
   end process;

   -- Reference: the FIFOs' occupancy rebuilt from what the bench drives and what the mux puts on the DDR port.
   chk: process
      type t_occ is array(1 to 3) of integer;
      constant CAP : t_occ := (255, 255, 1023);   -- SyncFifoFallThrough holds SIZE - 1
      variable occ, pend_rd : t_occ := (others => 0);
      variable full_prev : t_occ := (others => 0);
      variable exp_vi, exp_rdp : std_logic := '0';
      variable lost, pulses, naive_fp, pushes, written : t_cnt := (others => 0);
      variable seen : t_seen_arr;
      variable we_p, busy_p : std_logic := '0';
      variable wr : t_cnt;
      variable tg, s, fails : integer := 0;
      variable full : boolean;
   begin
      for f in 1 to 3 loop seen(f) := (others => false); end loop;
      loop
         wait until rising_edge(clk2x);
         -- pre-edge values: what every register samples at this edge
         if error_VIFB /= exp_vi then
            fails := fails + 1;
            report "bit 29: error_VIFB " & std_logic'image(error_VIFB) & ", expected " & std_logic'image(exp_vi) severity error;
         end if;
         if error_RDPFIFO /= exp_rdp then
            fails := fails + 1;
            report "bit 30: error_RDPFIFO " & std_logic'image(error_RDPFIFO) & ", expected " & std_logic'image(exp_rdp) severity error;
         end if;
         if error_VIFB = '1' then pulses(3) := pulses(3) + 1; end if;
         if error_RDPFIFO = '1' then pulses(1) := pulses(1) + 1; end if;
         -- writes accepted by the model
         if ddr3_WE = '1' and ddr3_BUSY = '0' then
            tg := to_integer(unsigned(ddr3_DIN(63 downto 60)));
            if tg >= 1 and tg <= 3 then
               s := to_integer(unsigned(ddr3_DIN(31 downto 0)));
               if seen(tg)(s) then report "tag written twice" severity error; fails := fails + 1; end if;
               seen(tg)(s) := true;
               written(tg) := written(tg) + 1;
            end if;
         end if;
         -- FIFO model step; a pop is the mux's Rd, registered on the edge that put a new item on the port
         wr(1) := boolean'pos(rdpfifo_Wr = '1' and clk2xIndex = '1');
         wr(2) := boolean'pos(rdpfifoZ_Wr = '1' and clk2xIndex = '1');
         wr(3) := boolean'pos(VIFBfifo_Wr = '1' and clk2xIndex = '1');
         exp_vi := '0'; exp_rdp := '0';
         for f in 1 to 3 loop
            full := occ(f) = CAP(f);
            if wr(f) = 1 then pushes(f) := pushes(f) + 1; end if;
            if wr(f) = 1 and full then
               lost(f) := lost(f) + 1;
               if f = 3 then exp_vi := '1'; else exp_rdp := '1'; end if;
            end if;
            if wr(f) = 1 and not full and full_prev(f) = 1 then naive_fp(f) := naive_fp(f) + 1; end if;
            full_prev(f) := boolean'pos(full);
            if wr(f) = 1 and not full then
               if pend_rd(f) = 0 or occ(f) = 0 then occ(f) := occ(f) + 1; end if;
            elsif pend_rd(f) = 1 and occ(f) > 0 then
               occ(f) := occ(f) - 1;
            end if;
         end loop;
         -- the item now on the port is new if the port took (or had no) command at the last edge
         pend_rd := (others => 0);
         wait for 1 ns;
         if ddr3_WE = '1' and (we_p = '0' or busy_p = '0') then
            tg := to_integer(unsigned(ddr3_DIN(63 downto 60)));
            if tg >= 1 and tg <= 3 then pend_rd(tg) := 1; end if;
         end if;
         we_p := ddr3_WE; busy_p := ddr3_BUSY;
         if drain and occ(1) = 0 and occ(2) = 0 and occ(3) = 0 and ddr3_WE = '0' then
            for i in 1 to 200 loop wait until rising_edge(clk2x); end loop;
            exit;
         end if;
      end loop;
      for f in 1 to 3 loop
         report "fifo " & integer'image(f) & ": pushes " & integer'image(pushes(f)) & ", written " &
                integer'image(written(f)) & ", lost (model) " & integer'image(lost(f)) &
                ", writes Full-and-Wr would flag wrongly " & integer'image(naive_fp(f)) severity note;
         if written(f) + lost(f) /= pushes(f) then
            fails := fails + 1;
            report "fifo " & integer'image(f) & ": written + lost /= pushes" severity error;
         end if;
         if lost(f) = 0 then
            fails := fails + 1;
            report "fifo " & integer'image(f) & ": no overflow reached, stimulus too weak" severity error;
         end if;
         if naive_fp(f) = 0 then
            fails := fails + 1;
            report "fifo " & integer'image(f) & ": the read-from-full case was not reached" severity error;
         end if;
      end loop;
      if pulses(3) /= lost(3) or pulses(1) /= lost(1) + lost(2) then
         fails := fails + 1;
         report "pulse counts differ from lost writes" severity error;
      end if;
      report "bit 29 pulses " & integer'image(pulses(3)) & ", bit 30 pulses " & integer'image(pulses(1)) &
             "; lockstep compares " & integer'image(compares) & ", mismatches " & integer'image(mismatches) severity note;
      if fails = 0 and mismatches = 0 and compares > 0 then
         report "PASS" severity note;
      else
         report "FAIL: " & integer'image(fails) & " check(s), " & integer'image(mismatches) & " mismatch(es)" severity error;
      end if;
      running <= false;
      wait;
   end process;

   process
   begin
      for i in 0 to CYCLES loop wait until rising_edge(clk2x); end loop;
      drain <= true;
      wait;
   end process;

end architecture;
