-- T25 (de25/SPEC.md 5.6): stands in for DDR3Mux. Runs the a3139ec text, the tree's text with DE25_ERRBITS at its
-- default and at '1' on the same inputs; drives the a3139ec outputs and counts every edge an output differs.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pDDR3.all;

package n64_errbits_pkg is
   shared variable mismatches : integer := 0;
   shared variable compares   : integer := 0;
end package;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.pDDR3.all;
use work.n64_errbits_pkg.all;

entity DDR3Mux is
   generic
   (
      use2Xclock       : in  std_logic;
      DE25_ERRBITS     : in  std_logic := '0'
   );
   port
   (
      clk1x            : in  std_logic;
      clk2x            : in  std_logic;
      clk2xIndex       : in  std_logic;
      RAMSIZE8         : in  std_logic;
      slow_in          : in  std_logic_vector(3 downto 0);
      error            : out std_logic;
      error_fifo       : out std_logic;
      error_outReq     : out std_logic;
      error_outRSP     : out std_logic;
      error_outRDP     : out std_logic;
      error_outRDPZ    : out std_logic;
      error_outPI      : out std_logic;
      error_VIFB       : out std_logic := '0';
      error_RDPFIFO    : out std_logic := '0';
      ddr3_BUSY        : in  std_logic;
      ddr3_DOUT        : in  std_logic_vector(63 downto 0);
      ddr3_DOUT_READY  : in  std_logic;
      ddr3_BURSTCNT    : out std_logic_vector(7 downto 0);
      ddr3_ADDR        : out std_logic_vector(28 downto 0);
      ddr3_DIN         : out std_logic_vector(63 downto 0);
      ddr3_BE          : out std_logic_vector(7 downto 0);
      ddr3_WE          : out std_logic;
      ddr3_RD          : out std_logic;
      rdram_request    : in  tDDDR3Single;
      rdram_rnw        : in  tDDDR3Single;
      rdram_address    : in  tDDDR3ReqAddr;
      rdram_burstcount : in  tDDDR3Burstcount;
      rdram_writeMask  : in  tDDDR3BwriteMask;
      rdram_dataWrite  : in  tDDDR3BwriteData;
      rdram_granted    : out tDDDR3Single;
      rdram_granted2X  : out tDDDR3Single;
      rdram_done       : out tDDDR3Single;
      rdram_dataRead   : out std_logic_vector(63 downto 0);
      rspfifo_req      : in  std_logic;
      rspfifo_reset    : in  std_logic;
      rspfifo_Din      : in  std_logic_vector(84 downto 0);
      rspfifo_Wr       : in  std_logic;
      rspfifo_nearfull : out std_logic;
      rspfifo_empty    : out std_logic;
      rdpfifo_Din      : in  std_logic_vector(91 downto 0);
      rdpfifo_Wr       : in  std_logic;
      rdpfifo_nearfull : out std_logic;
      rdpfifo_empty    : out std_logic;
      rdpfifoZ_Din     : in  std_logic_vector(91 downto 0);
      rdpfifoZ_Wr      : in  std_logic;
      rdpfifoZ_nearfull: out std_logic;
      rdpfifoZ_empty   : out std_logic;
      PIfifo_Din       : in  std_logic_vector(92 downto 0);
      PIfifo_Wr        : in  std_logic;
      PIfifo_nearfull  : out std_logic;
      PIfifo_empty     : out std_logic;
      VIFBfifo_Din     : in  std_logic_vector(87 downto 0);
      VIFBfifo_Wr      : in  std_logic
   );
end entity;

architecture lockstep of DDR3Mux is

   type t_out is record
      error, error_fifo, error_outReq, error_outRSP, error_outRDP, error_outRDPZ, error_outPI : std_logic;
      ddr3_BURSTCNT : std_logic_vector(7 downto 0);
      ddr3_ADDR     : std_logic_vector(28 downto 0);
      ddr3_DIN      : std_logic_vector(63 downto 0);
      ddr3_BE       : std_logic_vector(7 downto 0);
      ddr3_WE, ddr3_RD : std_logic;
      rdram_granted, rdram_granted2X, rdram_done : tDDDR3Single;
      rdram_dataRead : std_logic_vector(63 downto 0);
      rspfifo_nearfull, rspfifo_empty, rdpfifo_nearfull, rdpfifo_empty : std_logic;
      rdpfifoZ_nearfull, rdpfifoZ_empty, PIfifo_nearfull, PIfifo_empty : std_logic;
   end record;
   type t_outs is array(0 to 2) of t_out;
   signal o : t_outs;
   signal vifb0, rdpf0 : std_logic;

begin

   gdut: for i in 0 to 2 generate
      gref: if i = 0 generate
         idut : entity work.DDR3Mux_a3139ec
         generic map (use2Xclock => use2Xclock)
         port map
         (
            clk1x => clk1x, clk2x => clk2x, clk2xIndex => clk2xIndex, RAMSIZE8 => RAMSIZE8, slow_in => slow_in,
            error => o(i).error, error_fifo => o(i).error_fifo, error_outReq => o(i).error_outReq,
            error_outRSP => o(i).error_outRSP, error_outRDP => o(i).error_outRDP,
            error_outRDPZ => o(i).error_outRDPZ, error_outPI => o(i).error_outPI,
            ddr3_BUSY => ddr3_BUSY, ddr3_DOUT => ddr3_DOUT, ddr3_DOUT_READY => ddr3_DOUT_READY,
            ddr3_BURSTCNT => o(i).ddr3_BURSTCNT, ddr3_ADDR => o(i).ddr3_ADDR, ddr3_DIN => o(i).ddr3_DIN,
            ddr3_BE => o(i).ddr3_BE, ddr3_WE => o(i).ddr3_WE, ddr3_RD => o(i).ddr3_RD,
            rdram_request => rdram_request, rdram_rnw => rdram_rnw, rdram_address => rdram_address,
            rdram_burstcount => rdram_burstcount, rdram_writeMask => rdram_writeMask,
            rdram_dataWrite => rdram_dataWrite, rdram_granted => o(i).rdram_granted,
            rdram_granted2X => o(i).rdram_granted2X, rdram_done => o(i).rdram_done,
            rdram_dataRead => o(i).rdram_dataRead,
            rspfifo_req => rspfifo_req, rspfifo_reset => rspfifo_reset, rspfifo_Din => rspfifo_Din,
            rspfifo_Wr => rspfifo_Wr, rspfifo_nearfull => o(i).rspfifo_nearfull, rspfifo_empty => o(i).rspfifo_empty,
            rdpfifo_Din => rdpfifo_Din, rdpfifo_Wr => rdpfifo_Wr, rdpfifo_nearfull => o(i).rdpfifo_nearfull,
            rdpfifo_empty => o(i).rdpfifo_empty, rdpfifoZ_Din => rdpfifoZ_Din, rdpfifoZ_Wr => rdpfifoZ_Wr,
            rdpfifoZ_nearfull => o(i).rdpfifoZ_nearfull, rdpfifoZ_empty => o(i).rdpfifoZ_empty,
            PIfifo_Din => PIfifo_Din, PIfifo_Wr => PIfifo_Wr, PIfifo_nearfull => o(i).PIfifo_nearfull,
            PIfifo_empty => o(i).PIfifo_empty, VIFBfifo_Din => VIFBfifo_Din, VIFBfifo_Wr => VIFBfifo_Wr
         );
      end generate;
      gnew: if i > 0 generate
         signal vifb, rdpf : std_logic;
      begin
         g0: if i = 1 generate   -- DE25_ERRBITS left at its default
            idut : entity work.DDR3Mux_t25
            generic map (use2Xclock => use2Xclock)
            port map
            (
               clk1x => clk1x, clk2x => clk2x, clk2xIndex => clk2xIndex, RAMSIZE8 => RAMSIZE8, slow_in => slow_in,
               error => o(i).error, error_fifo => o(i).error_fifo, error_outReq => o(i).error_outReq,
               error_outRSP => o(i).error_outRSP, error_outRDP => o(i).error_outRDP,
               error_outRDPZ => o(i).error_outRDPZ, error_outPI => o(i).error_outPI,
               error_VIFB => vifb, error_RDPFIFO => rdpf,
               ddr3_BUSY => ddr3_BUSY, ddr3_DOUT => ddr3_DOUT, ddr3_DOUT_READY => ddr3_DOUT_READY,
               ddr3_BURSTCNT => o(i).ddr3_BURSTCNT, ddr3_ADDR => o(i).ddr3_ADDR, ddr3_DIN => o(i).ddr3_DIN,
               ddr3_BE => o(i).ddr3_BE, ddr3_WE => o(i).ddr3_WE, ddr3_RD => o(i).ddr3_RD,
               rdram_request => rdram_request, rdram_rnw => rdram_rnw, rdram_address => rdram_address,
               rdram_burstcount => rdram_burstcount, rdram_writeMask => rdram_writeMask,
               rdram_dataWrite => rdram_dataWrite, rdram_granted => o(i).rdram_granted,
               rdram_granted2X => o(i).rdram_granted2X, rdram_done => o(i).rdram_done,
               rdram_dataRead => o(i).rdram_dataRead,
               rspfifo_req => rspfifo_req, rspfifo_reset => rspfifo_reset, rspfifo_Din => rspfifo_Din,
               rspfifo_Wr => rspfifo_Wr, rspfifo_nearfull => o(i).rspfifo_nearfull, rspfifo_empty => o(i).rspfifo_empty,
               rdpfifo_Din => rdpfifo_Din, rdpfifo_Wr => rdpfifo_Wr, rdpfifo_nearfull => o(i).rdpfifo_nearfull,
               rdpfifo_empty => o(i).rdpfifo_empty, rdpfifoZ_Din => rdpfifoZ_Din, rdpfifoZ_Wr => rdpfifoZ_Wr,
               rdpfifoZ_nearfull => o(i).rdpfifoZ_nearfull, rdpfifoZ_empty => o(i).rdpfifoZ_empty,
               PIfifo_Din => PIfifo_Din, PIfifo_Wr => PIfifo_Wr, PIfifo_nearfull => o(i).PIfifo_nearfull,
               PIfifo_empty => o(i).PIfifo_empty, VIFBfifo_Din => VIFBfifo_Din, VIFBfifo_Wr => VIFBfifo_Wr
            );
            vifb0 <= vifb; rdpf0 <= rdpf;
         end generate;
         g1: if i = 2 generate
            idut : entity work.DDR3Mux_t25
            generic map (use2Xclock => use2Xclock, DE25_ERRBITS => '1')
            port map
            (
               clk1x => clk1x, clk2x => clk2x, clk2xIndex => clk2xIndex, RAMSIZE8 => RAMSIZE8, slow_in => slow_in,
               error => o(i).error, error_fifo => o(i).error_fifo, error_outReq => o(i).error_outReq,
               error_outRSP => o(i).error_outRSP, error_outRDP => o(i).error_outRDP,
               error_outRDPZ => o(i).error_outRDPZ, error_outPI => o(i).error_outPI,
               error_VIFB => vifb, error_RDPFIFO => rdpf,
               ddr3_BUSY => ddr3_BUSY, ddr3_DOUT => ddr3_DOUT, ddr3_DOUT_READY => ddr3_DOUT_READY,
               ddr3_BURSTCNT => o(i).ddr3_BURSTCNT, ddr3_ADDR => o(i).ddr3_ADDR, ddr3_DIN => o(i).ddr3_DIN,
               ddr3_BE => o(i).ddr3_BE, ddr3_WE => o(i).ddr3_WE, ddr3_RD => o(i).ddr3_RD,
               rdram_request => rdram_request, rdram_rnw => rdram_rnw, rdram_address => rdram_address,
               rdram_burstcount => rdram_burstcount, rdram_writeMask => rdram_writeMask,
               rdram_dataWrite => rdram_dataWrite, rdram_granted => o(i).rdram_granted,
               rdram_granted2X => o(i).rdram_granted2X, rdram_done => o(i).rdram_done,
               rdram_dataRead => o(i).rdram_dataRead,
               rspfifo_req => rspfifo_req, rspfifo_reset => rspfifo_reset, rspfifo_Din => rspfifo_Din,
               rspfifo_Wr => rspfifo_Wr, rspfifo_nearfull => o(i).rspfifo_nearfull, rspfifo_empty => o(i).rspfifo_empty,
               rdpfifo_Din => rdpfifo_Din, rdpfifo_Wr => rdpfifo_Wr, rdpfifo_nearfull => o(i).rdpfifo_nearfull,
               rdpfifo_empty => o(i).rdpfifo_empty, rdpfifoZ_Din => rdpfifoZ_Din, rdpfifoZ_Wr => rdpfifoZ_Wr,
               rdpfifoZ_nearfull => o(i).rdpfifoZ_nearfull, rdpfifoZ_empty => o(i).rdpfifoZ_empty,
               PIfifo_Din => PIfifo_Din, PIfifo_Wr => PIfifo_Wr, PIfifo_nearfull => o(i).PIfifo_nearfull,
               PIfifo_empty => o(i).PIfifo_empty, VIFBfifo_Din => VIFBfifo_Din, VIFBfifo_Wr => VIFBfifo_Wr
            );
            error_VIFB <= vifb; error_RDPFIFO <= rdpf;
         end generate;
      end generate;
   end generate;

   error <= o(0).error; error_fifo <= o(0).error_fifo; error_outReq <= o(0).error_outReq;
   error_outRSP <= o(0).error_outRSP; error_outRDP <= o(0).error_outRDP; error_outRDPZ <= o(0).error_outRDPZ;
   error_outPI <= o(0).error_outPI;
   ddr3_BURSTCNT <= o(0).ddr3_BURSTCNT; ddr3_ADDR <= o(0).ddr3_ADDR; ddr3_DIN <= o(0).ddr3_DIN;
   ddr3_BE <= o(0).ddr3_BE; ddr3_WE <= o(0).ddr3_WE; ddr3_RD <= o(0).ddr3_RD;
   rdram_granted <= o(0).rdram_granted; rdram_granted2X <= o(0).rdram_granted2X; rdram_done <= o(0).rdram_done;
   rdram_dataRead <= o(0).rdram_dataRead;
   rspfifo_nearfull <= o(0).rspfifo_nearfull; rspfifo_empty <= o(0).rspfifo_empty;
   rdpfifo_nearfull <= o(0).rdpfifo_nearfull; rdpfifo_empty <= o(0).rdpfifo_empty;
   rdpfifoZ_nearfull <= o(0).rdpfifoZ_nearfull; rdpfifoZ_empty <= o(0).rdpfifoZ_empty;
   PIfifo_nearfull <= o(0).PIfifo_nearfull; PIfifo_empty <= o(0).PIfifo_empty;

   -- both clk2x edges: registered outputs after the rising edge, anything combinational at the falling one
   check: process (clk2x)
   begin
      if clk2x'event then
         compares := compares + 1;
         for i in 1 to 2 loop
            if o(i) /= o(0) then
               mismatches := mismatches + 1;
               report "LOCKSTEP MISMATCH: DUT " & integer'image(i) & " differs from a3139ec" severity std.standard.error;
            end if;
         end loop;
         if vifb0 /= '0' or rdpf0 /= '0' then
            mismatches := mismatches + 1;
            report "LOCKSTEP MISMATCH: new bit set with DE25_ERRBITS at its default" severity std.standard.error;
         end if;
      end if;
   end process;

end architecture;
