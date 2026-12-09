-- T25: n64top's error-code block (cut out by n64_errbits.sh) at DE25_ERRBITS '1' and at its default, same inputs.
-- Bits 29-31 set and hold at '1' and stay 0 at the default; bits 0-28 equal between the two on random events.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.n64top_errcode_pkg.all;

entity n64_errbits_top_tb is
end entity;

architecture sim of n64_errbits_top_tb is
   signal rst, pll_unlocked : std_logic := '0';
   signal ev  : std_logic_vector(NEV - 1 downto 0) := (others => '0');
   signal e1, e0 : unsigned(31 downto 0);
begin

   i1 : entity work.n64top_errcode generic map (DE25_ERRBITS => '1')
        port map (reset_intern_1x => rst, pll_unlocked => pll_unlocked, ev => ev, errorCode_o => e1);
   i0 : entity work.n64top_errcode
        port map (reset_intern_1x => rst, pll_unlocked => pll_unlocked, ev => ev, errorCode_o => e0);

   process
      variable fails : integer := 0;
      variable s : unsigned(31 downto 0) := x"13579BDF";
      procedure expect(b : integer; v : std_logic; what : string) is
      begin
         if e1(b) /= v then fails := fails + 1; report what & ": bit " & integer'image(b) & " is " & std_logic'image(e1(b)) severity error; end if;
         if e0(31 downto 29) /= "000" then fails := fails + 1; report what & ": bits 29-31 not 0 at the default" severity error; end if;
         if e0(28 downto 0) /= e1(28 downto 0) then fails := fails + 1; report what & ": bits 0-28 differ" severity error; end if;
      end procedure;
      procedure pulse(i : integer) is
      begin
         ev(i) <= '1'; wait for 5 ns; ev(i) <= '0'; wait for 5 ns;
      end procedure;
      procedure reset is
      begin
         rst <= '1'; wait for 10 ns; rst <= '0'; wait for 10 ns;
      end procedure;
   begin
      reset;
      for b in 29 to 31 loop expect(b, '0', "after reset"); end loop;
      pulse(IDX_VIFB);  expect(29, '1', "VI FB overflow pulse"); expect(30, '0', "VI FB overflow pulse");
      wait for 100 ns;  expect(29, '1', "bit 29 held");
      pulse(IDX_RDPF);  expect(30, '1', "RDP FIFO overflow pulse");
      expect(31, '0', "PLLs locked");
      reset;            expect(29, '0', "reset clears"); expect(30, '0', "reset clears");
      pll_unlocked <= '1'; wait for 10 ns; expect(31, '1', "PLL unlocked");
      reset;            expect(31, '1', "PLL still unlocked through a reset");
      pll_unlocked <= '0'; wait for 10 ns; expect(31, '1', "relocked, held until reset");
      reset;            expect(31, '0', "relocked and reset");
      -- random events on every input: the two instances agree on bits 0-28
      for k in 1 to 2000 loop
         s := s xor shift_left(s, 13); s := s xor shift_right(s, 17); s := s xor shift_left(s, 5);
         ev <= std_logic_vector(resize(s, NEV) and resize(s(31 downto 8), NEV));
         pll_unlocked <= s(3) and s(7);
         if s(12 downto 9) = "0000" then rst <= '1'; else rst <= '0'; end if;
         wait for 5 ns;
         expect(0, e1(0), "random");
      end loop;
      if fails = 0 then report "PASS" severity note; else report "FAIL " & integer'image(fails) severity error; end if;
      wait;
   end process;

end architecture;
