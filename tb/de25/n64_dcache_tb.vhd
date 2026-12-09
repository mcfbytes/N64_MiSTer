-- SPDX-License-Identifier: GPL-3.0-or-later
-- T05 (de25/SPEC.md 5.4): rtl/cpu_datacache.vhd twice, on the DE10 RAM (library ref) and on the relay (library a5),
-- driven alike by a CPU stage-4 model, memorymux, DDR3Mux and a DDR model of latency L; see de25/bench/t05-dcache.md.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
use work.pDDR3.all;
library mem;
library ref;
library a5;
use a5.n64_ram_a5_sim.all;

entity n64_dcache_tb is
   generic
   (
      L       : integer := 8;    -- clk_2x edges from RD taken to the edge that samples the first word
      FASTRAM : integer := 0;
      FORCEWB : integer := 0;    -- DATACACHEFORCEWEB: every store also writes back
      GAPS    : integer := 0;    -- 1: random 0-2 idle clk_2x between the words of a burst
      SEED    : integer := 1;
      NOPS    : integer := 2000
   );
end entity;

architecture sim of n64_dcache_tb is

   signal clk1x, clk2x, clk93 : std_logic := '0';
   signal running             : boolean := true;

   -- DDR side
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
   signal rdram_burstcount : tDDDR3Burstcount := (others => (others => '0'));
   signal rdram_writeMask  : tDDDR3BwriteMask := (others => (others => '0'));
   signal rdram_dataWrite  : tDDDR3BwriteData := (others => (others => '0'));
   signal rdram_granted    : tDDDR3Single;
   signal rdram_granted2X  : tDDDR3Single;
   signal rdram_done       : tDDDR3Single;
   signal rdram_dataRead   : std_logic_vector(63 downto 0);

   signal mm_request : std_logic;
   signal mm_rnw     : std_logic;
   signal mm_address : unsigned(27 downto 0);
   signal mm_burst   : unsigned(9 downto 0);
   signal mm_wmask   : std_logic_vector(7 downto 0);
   signal mm_wdata   : std_logic_vector(63 downto 0);

   signal PIfifo_Wr  : std_logic := '0';
   signal PIfifo_Din : std_logic_vector(92 downto 0) := (others => '0');

   signal clk1xToggle, clk1xToggle2x, clk2xIndex : std_logic := '0';

   -- memorymux and the CPU's write FIFO (rtl/cpu.vhd 684-860, the data cache's part)
   signal mem_request     : std_logic := '0';
   signal mem_rnw         : std_logic := '0';
   signal mem_address     : unsigned(31 downto 0) := (others => '0');
   signal mem_req64       : std_logic := '0';
   signal mem_size        : unsigned(2 downto 0) := (others => '0');
   signal mem_writeMask   : std_logic_vector(7 downto 0) := (others => '0');
   signal mem_dataWrite   : std_logic_vector(63 downto 0) := (others => '0');
   signal mem_dataRead    : std_logic_vector(63 downto 0);
   signal mem_done        : std_logic;
   signal FASTRAM_s       : std_logic;
   signal forcewb_s       : std_logic;

   signal writefifo_wr    : std_logic := '0';
   signal writefifo_Din   : std_logic_vector(107 downto 0) := (others => '0');
   signal writefifo_Rd    : std_logic := '0';
   signal writefifo_Dout  : std_logic_vector(107 downto 0);
   signal writefifo_Empty : std_logic;
   signal writefifo_cnt   : integer range 0 to 15 := 0;
   signal writefifo_rd_1x : std_logic := '0';
   signal writefifo_rd_93 : std_logic := '0';
   signal writefifo_block : std_logic;
   signal mem_done_1      : std_logic := '0';
   signal mem_finished_read : std_logic := '0';
   signal memoryMuxStage4 : std_logic := '0';
   signal datacache_active : std_logic := '0';
   type tMemstate is (MEMSTATE_IDLE, MEMSTATE_BUSY);
   signal memstate        : tMemstate := MEMSTATE_IDLE;

   -- the CPU's stage 3/4 (model)
   type t_op is record
      kind  : integer;                   -- 0 none, 1 load, 2 store, 3 cache command
      addr  : unsigned(31 downto 0);
      is64  : std_logic;
      be    : std_logic_vector(7 downto 0);
      data  : std_logic_vector(63 downto 0);
      cmd   : unsigned(4 downto 0);
   end record;
   constant OP_NONE : t_op := (0, (others => '0'), '1', x"00", (others => '0'), (others => '0'));
   signal opD, opE      : t_op := OP_NONE;
   signal executeNew    : std_logic := '0';
   signal stall4        : std_logic := '0';
   signal stall1        : std_logic := '0';
   signal stall         : unsigned(4 downto 0);
   signal stallNew4     : std_logic;
   signal read_ena      : std_logic;
   signal write_ena     : std_logic;
   signal cmd_ena       : std_logic;
   signal TagLo_Valid, TagLo_Dirty : std_logic := '0';
   signal TagLo_Addr    : unsigned(19 downto 0) := (others => '0');
   signal ops_done      : boolean := false;

   -- the two caches' outputs: r = DE10 RAM (drives the model), a = relay
   type t_out is record
      ram_request, writeback_ena, read_busy, read_done, write_done : std_logic;
      CachecommandStall, CachecommandDone, writeTagEna : std_logic;
      ram_reqAddr, writeback_addr : unsigned(31 downto 0);
      writeback_data, read_data : std_logic_vector(63 downto 0);
      writeTagValue : unsigned(21 downto 0);
   end record;
   signal r, a : t_out;

   -- DDR model memory: 8192 words; the cache uses words 0-4095, the injected PI writes 4096-8191
   type t_mem is array(0 to 8191) of std_logic_vector(63 downto 0);

   function word0(i : integer) return std_logic_vector is
      variable v : unsigned(63 downto 0);
   begin
      v := to_unsigned(i, 16) & to_unsigned((i * 40503) mod 65536, 16) & x"C0DE" & to_unsigned((i * 7919) mod 65536, 16);
      return std_logic_vector(v);
   end function;

begin

   -- one 32 ns frame: clk_1x 16 ns, clk_2x 8 ns, clk_93 32/3 ns, rising edges aligned at the frame start
   process
      variable base : time := 0 ns;
      procedure at(t : time) is begin if base + t > now then wait for base + t - now; end if; end procedure;
   begin
      while running loop
         at(0 fs);           clk1x <= '1'; clk2x <= '1'; clk93 <= '1';
         at(4 ns);           clk2x <= '0';
         at(5333333 fs);     clk93 <= '0';
         at(8 ns);           clk2x <= '1'; clk1x <= '0';
         at(10666667 fs);    clk93 <= '1';
         at(12 ns);          clk2x <= '0';
         at(16 ns);          clk2x <= '1'; clk1x <= '1'; clk93 <= '0';
         at(20 ns);          clk2x <= '0';
         at(21333333 fs);    clk93 <= '1';
         at(24 ns);          clk2x <= '1'; clk1x <= '0';
         at(26666667 fs);    clk93 <= '0';
         at(28 ns);          clk2x <= '0';
         base := base + 32 ns;
         at(0 fs);
      end loop;
      wait;
   end process;

   -- rtl/n64top.vhd 547-563
   process (clk1x) begin if rising_edge(clk1x) then clk1xToggle <= not clk1xToggle; end if; end process;
   process (clk2x)
   begin
      if rising_edge(clk2x) then
         clk1xToggle2x <= clk1xToggle;
         clk2xIndex    <= '0';
         if (clk1xToggle2x = clk1xToggle) then clk2xIndex <= '1'; end if;
      end if;
   end process;

   rdram_request(DDR3MUX_MEMMUX)    <= mm_request;
   rdram_rnw(DDR3MUX_MEMMUX)        <= mm_rnw;
   rdram_address(DDR3MUX_MEMMUX)    <= mm_address;
   rdram_burstcount(DDR3MUX_MEMMUX) <= mm_burst;
   rdram_writeMask(DDR3MUX_MEMMUX)  <= mm_wmask;
   rdram_dataWrite(DDR3MUX_MEMMUX)  <= mm_wdata;

   iDDR3Mux : entity work.DDR3Mux
   generic map ( use2Xclock => '1' )
   port map
   (
      clk1x => clk1x, clk2x => clk2x, clk2xIndex => clk2xIndex,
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

   FASTRAM_s <= '1' when FASTRAM /= 0 else '0';
   forcewb_s <= '1' when FORCEWB /= 0 else '0';

   imemorymux : entity work.memorymux
   port map
   (
      clk1x => clk1x, ce => '1', reset => '0', FASTBUS => '0', FASTRAM => FASTRAM_s, error => open,
      mem_request => mem_request, mem_rnw => mem_rnw, mem_address => mem_address, mem_req64 => mem_req64,
      mem_size => mem_size, mem_writeMask => mem_writeMask, mem_dataWrite => mem_dataWrite,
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

   -- DDR model: a command is taken at a clk_2x edge with BUSY low; the first word is sampled L edges later
   model: process (clk2x)
      variable m     : t_mem;
      variable init  : boolean := false;
      variable cyc   : integer := 0;
      variable nxt   : integer := 0;
      variable left  : integer := 0;
      variable waddr : integer := 0;
      variable busyn : integer := 0;
      variable s1, s2 : positive := 7;
      variable rnd   : real;
   begin
      if not init then
         for i in m'range loop m(i) := word0(i); end loop;
         s1 := SEED + 11; s2 := 3 * SEED + 5; init := true;
      end if;
      if rising_edge(clk2x) then
         cyc := cyc + 1;
         if ddr3_BUSY = '0' then
            if ddr3_RD = '1' then
               left  := to_integer(unsigned(ddr3_BURSTCNT));
               nxt   := cyc + L;
               waddr := to_integer(unsigned(ddr3_ADDR(12 downto 0)));
            elsif ddr3_WE = '1' then
               waddr := to_integer(unsigned(ddr3_ADDR(12 downto 0)));
               for b in 0 to 7 loop
                  if ddr3_BE(b) = '1' then m(waddr)(b*8+7 downto b*8) := ddr3_DIN(b*8+7 downto b*8); end if;
               end loop;
               uniform(s1, s2, rnd);
               if rnd < 0.25 then busyn := 1 + integer(trunc(rnd * 12.0)); end if;
            end if;
         end if;
         ddr3_BUSY <= '0';
         if busyn > 0 then ddr3_BUSY <= '1'; busyn := busyn - 1; end if;
         ddr3_DOUT_READY <= '0';
         ddr3_DOUT       <= x"DEADBEEFDEADBEEF";
         if (left > 0 and cyc + 1 = nxt) then
            ddr3_DOUT_READY <= '1';
            ddr3_DOUT       <= m(waddr);
            waddr := waddr + 1;
            left  := left - 1;
            nxt   := nxt + 1;
            if GAPS /= 0 then uniform(s1, s2, rnd); nxt := nxt + integer(trunc(rnd * 3.0)); end if;
         end if;
      end if;
   end process;

   -- other clients' traffic: single-beat PI writes into words 4096-8191, so the memory mux's start phase moves
   pi: process (clk2x)
      variable s1, s2 : positive := 1;
      variable rnd    : real;
      variable init   : boolean := false;
   begin
      if not init then s1 := SEED + 101; s2 := SEED + 7; init := true; end if;
      if rising_edge(clk2x) then
         PIfifo_Wr <= '0';
         uniform(s1, s2, rnd);
         if rnd < 0.04 then
            PIfifo_Wr <= '1';
            uniform(s1, s2, rnd);
            PIfifo_Din(92 downto 85) <= x"FF";
            PIfifo_Din(84 downto 64) <= std_logic_vector(to_unsigned(4096 + integer(trunc(rnd * 4095.0)), 21));
            PIfifo_Din(63 downto 0)  <= std_logic_vector(to_unsigned(integer(trunc(rnd * 1.0e6)), 64));
         end if;
      end if;
   end process;

   -- the CPU's write FIFO and request pump (rtl/cpu.vhd 684-860, the data cache's requests only)
   process (clk93)
   begin
      if rising_edge(clk93) then
         writefifo_wr    <= '0';
         writefifo_Rd    <= '0';
         writefifo_rd_93 <= writefifo_rd_1x;
         if (writefifo_rd_93 = '0' and writefifo_rd_1x = '1') then writefifo_Rd <= '1'; end if;
         if (writefifo_wr = '1' and writefifo_Rd = '0') then writefifo_cnt <= writefifo_cnt + 1; end if;
         if (writefifo_Rd = '1' and writefifo_wr = '0') then writefifo_cnt <= writefifo_cnt - 1; end if;
         if (r.writeback_ena = '1') then
            writefifo_wr                 <= '1';
            writefifo_Din( 63 downto  0) <= r.writeback_data;
            writefifo_Din( 95 downto 64) <= std_logic_vector(r.writeback_addr);
            writefifo_Din(103 downto 96) <= x"FF";
            writefifo_Din(104)           <= '1';
            writefifo_Din(105)           <= '0';
            writefifo_Din(106)           <= '1';
            writefifo_Din(107)           <= '0';
         elsif (r.ram_request = '1') then
            writefifo_wr                 <= '1';
            writefifo_Din( 95 downto 64) <= std_logic_vector(r.ram_reqAddr(31 downto 4)) & "0000";
            writefifo_Din(104)           <= '1';
            writefifo_Din(105)           <= '1';
            writefifo_Din(106)           <= opE.is64;
            writefifo_Din(107)           <= '1';
         end if;
         mem_finished_read <= '0';
         mem_done_1        <= mem_done;
         if (mem_done = '1' and mem_done_1 = '0' and memoryMuxStage4 = '1' and mem_rnw = '1') then
            mem_finished_read <= '1';
         end if;
      end if;
   end process;

   iSyncFifo: entity mem.SyncFifoFallThroughMLAB
   generic map ( SIZE => 8, DATAWIDTH => 108, NEARFULLDISTANCE => 4 )
   port map
   (
      clk => clk93, reset => '0', Din => writefifo_Din, Wr => writefifo_wr, Full => open, NearFull => open,
      Dout => writefifo_Dout, Rd => writefifo_Rd, Empty => writefifo_Empty, NearEmpty => open
   );

   writefifo_block <= '1' when (writefifo_cnt >= 4 or (writefifo_cnt = 3 and writefifo_wr = '1')) else '0';

   process (clk1x)
   begin
      if rising_edge(clk1x) then
         writefifo_rd_1x <= '0';
         mem_request     <= '0';
         case (memstate) is
            when MEMSTATE_IDLE =>
               if (writefifo_Empty = '0') then
                  writefifo_rd_1x <= '1';
                  memstate        <= MEMSTATE_BUSY;
                  mem_request     <= '1';
                  mem_dataWrite   <= writefifo_Dout(63 downto 0);
                  mem_address     <= unsigned(writefifo_Dout(95 downto 64));
                  mem_writeMask   <= writefifo_Dout(103 downto 96);
                  memoryMuxStage4 <= writefifo_Dout(104);
                  mem_rnw         <= writefifo_Dout(105);
                  mem_req64       <= writefifo_Dout(106);
                  mem_size        <= "001";
                  if (writefifo_Dout(104) = '1' and writefifo_Dout(107) = '1') then
                     mem_size         <= "010";
                     datacache_active <= '1';
                  end if;
               end if;
            when MEMSTATE_BUSY =>
               if (mem_done = '1') then
                  memstate <= MEMSTATE_IDLE;
                  if (memoryMuxStage4 = '1') then datacache_active <= '0'; end if;
               end if;
         end case;
      end if;
   end process;

   -- stage 4 (rtl/cpu.vhd 2880-2965, 2976-3130, the data cache's part)
   stall <= '0' & stall4 & '0' & '0' & stall1;
   read_ena  <= '1' when stall = 0 and executeNew = '1' and opE.kind = 1 else '0';
   write_ena <= '1' when stall = 0 and executeNew = '1' and opE.kind = 2 else '0';
   cmd_ena   <= '1' when stall = 0 and executeNew = '1' and opE.kind = 3 else '0';
   stallNew4 <= '1' when (write_ena = '1' and r.write_done = '0') or (read_ena = '1' and r.read_done = '0') else stall4;

   ref_dc : entity ref.cpu_datacache
   port map
   (
      clk1x => clk1x, clk93 => clk93, clk2x => clk2x, reset_93 => '0', ce_93 => '1', stall => stall,
      stall4 => stall4, fifo_block => writefifo_block, slow_in => "0000", force_wb_in => forcewb_s,
      ram_request => r.ram_request, ram_reqAddr => r.ram_reqAddr, ram_active => datacache_active,
      ram_grant => rdram_granted2X(DDR3MUX_MEMMUX), ram_done => mem_finished_read, ddr3_DOUT => ddr3_DOUT,
      ddr3_DOUT_READY => ddr3_DOUT_READY, writeback_ena => r.writeback_ena, writeback_addr => r.writeback_addr,
      writeback_data => r.writeback_data, tag_addr => opD.addr, read_ena => read_ena, RW_addr => opE.addr,
      RW_64 => opE.is64, read_busy => r.read_busy, read_done => r.read_done, read_data => r.read_data,
      write_ena => write_ena, write_be => opE.be, write_data => opE.data, write_done => r.write_done,
      CacheCommandEna => cmd_ena, CacheCommand => opE.cmd, CachecommandStall => r.CachecommandStall,
      CachecommandDone => r.CachecommandDone, TagLo_Valid => TagLo_Valid, TagLo_Dirty => TagLo_Dirty,
      TagLo_Addr => TagLo_Addr, writeTagEna => r.writeTagEna, writeTagValue => r.writeTagValue, SS_reset => '0'
   );

   a5_dc : entity a5.cpu_datacache
   port map
   (
      clk1x => clk1x, clk93 => clk93, clk2x => clk2x, reset_93 => '0', ce_93 => '1', stall => stall,
      stall4 => stall4, fifo_block => writefifo_block, slow_in => "0000", force_wb_in => forcewb_s,
      ram_request => a.ram_request, ram_reqAddr => a.ram_reqAddr, ram_active => datacache_active,
      ram_grant => rdram_granted2X(DDR3MUX_MEMMUX), ram_done => mem_finished_read, ddr3_DOUT => ddr3_DOUT,
      ddr3_DOUT_READY => ddr3_DOUT_READY, writeback_ena => a.writeback_ena, writeback_addr => a.writeback_addr,
      writeback_data => a.writeback_data, tag_addr => opD.addr, read_ena => read_ena, RW_addr => opE.addr,
      RW_64 => opE.is64, read_busy => a.read_busy, read_done => a.read_done, read_data => a.read_data,
      write_ena => write_ena, write_be => opE.be, write_data => opE.data, write_done => a.write_done,
      CacheCommandEna => cmd_ena, CacheCommand => opE.cmd, CachecommandStall => a.CachecommandStall,
      CachecommandDone => a.CachecommandDone, TagLo_Valid => TagLo_Valid, TagLo_Dirty => TagLo_Dirty,
      TagLo_Addr => TagLo_Addr, writeTagEna => a.writeTagEna, writeTagValue => a.writeTagValue, SS_reset => '0'
   );

   -- the op stream: loads, stores and cache commands on 16 line indices x 4 tags, then a flush of every index
   cpu: process (clk93)
      variable s1, s2   : positive := 1;
      variable rnd      : real;
      variable init     : boolean := false;
      variable issued   : integer := 0;
      variable flushi   : integer := 0;
      variable started  : boolean := false;
      variable cyc      : integer := 0;

      impure function rand return real is
      begin
         uniform(s1, s2, rnd);
         return rnd;
      end function;

      impure function rint(n : integer) return integer is
      begin
         return integer(trunc(rand * real(n)));
      end function;

      impure function addr_of(idx, tag : integer; is64 : std_logic) return unsigned is
         variable v : unsigned(31 downto 0);
      begin
         v := to_unsigned(tag * 8192 + ((idx * 37) mod 512) * 16 + rint(2) * 8, 32);
         if is64 = '0' then v(2) := to_unsigned(rint(2), 1)(0); end if;
         return v;
      end function;

      impure function new_op return t_op is
         variable o : t_op := OP_NONE;
         variable k : real;
         constant CMDS : integer_vector(0 to 6) := (1, 5, 9, 13, 17, 21, 25);
      begin
         if flushi > 0 then
            o.kind := 3; o.cmd := to_unsigned(1, 5);
            o.addr := to_unsigned(((flushi - 1) * 37 mod 512) * 16, 32);
            flushi := flushi + 1;
            if flushi > 16 then flushi := -1; end if;
            return o;
         elsif flushi < 0 or issued >= NOPS then
            if issued >= NOPS and flushi = 0 then flushi := 1; end if;
            return OP_NONE;
         end if;
         issued := issued + 1;
         k := rand;
         if rand < 0.5 then o.is64 := '1'; else o.is64 := '0'; end if;
         o.addr := addr_of(rint(16), rint(4), o.is64);
         o.data := std_logic_vector(to_unsigned(rint(2**30), 32)) & std_logic_vector(to_unsigned(rint(2**30), 32));
         if o.is64 = '1' then
            o.be := std_logic_vector(to_unsigned(1 + rint(255), 8));
         else
            o.be := "0000" & std_logic_vector(to_unsigned(1 + rint(15), 4));
         end if;
         if k < 0.45 then o.kind := 1;
         elsif k < 0.75 then o.kind := 2;
         elsif k < 0.80 then o.kind := 3; o.cmd := to_unsigned(CMDS(rint(7)), 5);
         end if;
         return o;
      end function;
   begin
      if not init then s1 := SEED; s2 := SEED * 7 + 3; init := true; end if;
      if rising_edge(clk93) then
         cyc := cyc + 1;
         -- stage 4
         stall4 <= stallNew4;
         if (stall = 0 and executeNew = '1' and opE.kind = 3 and r.CachecommandStall = '1') then stall4 <= '1'; end if;
         if (r.CachecommandDone = '1') then stall4 <= '0'; end if;
         if (r.write_done = '1') then stall4 <= '0'; end if;
         if (r.read_done = '1') then stall4 <= '0'; end if;
         -- stage 3 advances when nothing stalls; the other stages stall at random
         if cyc > 40 then started := true; end if;
         if started and stall = 0 then
            opE        <= opD;
            executeNew <= '1';
            opD        <= new_op;
         end if;
         stall1 <= '0';
         if started and rand < 0.1 then stall1 <= '1'; end if;
         TagLo_Valid <= to_unsigned(rint(2), 1)(0);
         TagLo_Dirty <= to_unsigned(rint(2), 1)(0);
         TagLo_Addr  <= to_unsigned(rint(4), 20);
         if flushi < 0 and stall = 0 and opD.kind = 0 and opE.kind = 0 then ops_done <= true; end if;
      end if;
   end process;

   -- checks: the two caches' outputs at every clk_93 edge; the relay's windows (obligation 2) from its log
   check: process
      variable e0, e1, e2      : time := -1 ns;   -- this, the previous and the one before clk_93 edge
      variable rr, aa          : t_out;
      variable consumed, rawcmp, explained, errs, cmp_out : natural := 0;
      variable fills, wbs, consumed_wb, pretake, forwarded : natural := 0;
      variable mread, mde10    : time := time'high;
      variable rd_edge         : time;
      variable ad              : integer;
      variable ln              : line;
      variable tail            : integer := -1;
      variable done            : boolean := false;
      variable phase_ok        : boolean;

      procedure err(m : string) is
      begin
         errs := errs + 1;
         if errs <= 10 then report "FAIL " & m & " at " & time'image(now) severity error; end if;
      end procedure;

      -- a read of port B at edge t whose data is used: classify against the relay's window of its address
      procedure use_read(t : time; what : string) is
         variable tt, tw : time;
      begin
         ad := n64_relay_log.addr_at(t);
         if ad < 0 then err(what & ": no port B address logged for " & time'image(t)); return; end if;
         tt := n64_relay_log.t_take(ad);
         tw := n64_relay_log.t_wrote(ad);
         if tt < 0 ns then return; end if;
         if tt > t then pretake := pretake + 1; return; end if;
         if n64_relay_log.pending(ad) or tw < tt or t < tw then
            err(what & ": port B used address " & integer'image(ad) & " read at " & time'image(t) &
                " inside the relay window " & time'image(tt) & " .. " & time'image(tw));
            return;
         end if;
         if t = tw then forwarded := forwarded + 1; end if;
         if t - tw < mread then mread := t - tw; end if;
         if t - tt < mde10 then mde10 := t - tt; end if;
      end procedure;

   begin
      if now < 300 ns then wait for 300 ns - now; end if;   -- before the first op: power-up values only
      wait until rising_edge(clk93);
      e2 := e1; e1 := e0; e0 := now;
      rr := r; aa := a;
      wait for 2 ps;   -- the relay's log of this edge is complete
      if rr.ram_request = '1' then fills := fills + 1; end if;
      if rr.writeback_ena = '1' then wbs := wbs + 1; end if;
      -- every output but read_data, at every edge
      cmp_out := cmp_out + 1;
      if rr.ram_request /= aa.ram_request or rr.writeback_ena /= aa.writeback_ena or rr.read_busy /= aa.read_busy or
         rr.read_done /= aa.read_done or rr.write_done /= aa.write_done or
         rr.CachecommandStall /= aa.CachecommandStall or rr.CachecommandDone /= aa.CachecommandDone or
         rr.writeTagEna /= aa.writeTagEna or rr.ram_reqAddr /= aa.ram_reqAddr or
         rr.writeback_addr /= aa.writeback_addr or rr.writeTagValue /= aa.writeTagValue or
         rr.writeback_data /= aa.writeback_data then
         err("outputs differ");
      end if;
      -- read_data: used when read_done; otherwise a difference must be the relay's window
      if e1 >= 0 ns then
         if rr.read_done = '1' then
            consumed := consumed + 1;
            if rr.read_data /= aa.read_data then err("read_data differs on a used read"); end if;
            use_read(e1, "load");
         else
            rawcmp := rawcmp + 1;
            if rr.read_data /= aa.read_data then
               ad := n64_relay_log.addr_at(e1);
               if ad >= 0 and n64_relay_log.t_take(ad) >= 0 ns and n64_relay_log.t_take(ad) <= e1 and
                  (n64_relay_log.pending(ad) or e1 < n64_relay_log.t_wrote(ad)) then
                  explained := explained + 1;
               else
                  err("read_data differs outside a relay window");
               end if;
            end if;
         end if;
      end if;
      -- writeback_data was taken from q_b at the previous edge, read at the one before
      if rr.writeback_ena = '1' and e2 >= 0 ns then
         consumed_wb := consumed_wb + 1;
         use_read(e2, "writeback");
      end if;
      if ops_done and tail < 0 then tail := 400; end if;
      if tail > 0 then tail := tail - 1; end if;
      if tail = 0 or now > 50 ms then
         running <= false;
         if now > 50 ms then err("timeout"); end if;
         errs := errs + n64_relay_log.errors;
         phase_ok := true;
         for p in 0 to 3 loop
            if n64_relay_log.phases(0, p) = 0 or n64_relay_log.phases(1, p) = 0 then phase_ok := false; end if;
         end loop;
         write(ln, string'("RUN L=") & integer'image(L) & " FASTRAM=" & integer'image(FASTRAM) &
            " FORCEWB=" & integer'image(FORCEWB) & " GAPS=" & integer'image(GAPS) & " SEED=" & integer'image(SEED) &
            " ops=" & integer'image(NOPS) & " fills=" & integer'image(fills) & " writebacks=" & integer'image(wbs) &
            " relayed=" & integer'image(n64_relay_log.relayed) & " edges=" & integer'image(cmp_out) &
            " used_reads=" & integer'image(consumed) & " used_wb=" & integer'image(consumed_wb) &
            " raw=" & integer'image(rawcmp) & " explained=" & integer'image(explained) &
            " pretake=" & integer'image(pretake) & " forwarded=" & integer'image(forwarded) &
            " margin_read_ps=" & integer'image(mread / 1 ps) &
            " margin_write_ps=" & integer'image(n64_relay_log.min_margin_write / 1 ps) &
            " de10_margin_ps=" & integer'image(mde10 / 1 ps) &
            " occ_max=" & integer'image(n64_relay_log.max_occupancy) &
            " lock_ns=" & integer'image(n64_relay_log.lock_time / 1 ns) & " phases=");
         for w in 0 to 1 loop
            for p in 0 to 3 loop
               write(ln, integer'image(n64_relay_log.phases(w, p)));
               if p < 3 then write(ln, string'(",")); end if;
            end loop;
            if w = 0 then write(ln, string'("/")); end if;
         end loop;
         write(ln, string'(" errors=") & integer'image(errs));
         if errs = 0 and fills > 0 then write(ln, string'(" PASS")); else write(ln, string'(" FAIL")); end if;
         writeline(output, ln);
         wait;
      end if;
   end process;

end architecture;
