-- SPDX-License-Identifier: GPL-3.0-or-later
-- Agilex 5 replacement of rtl/cpu_mul.vhd: same entity, inferred 65x65 signed multiply, result registered once.
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity cpu_mul is
   port
   (
      clk       : in  std_logic;
      sign      : in  std_logic;
      value1_in : in  std_logic_vector(63 downto 0);
      value2_in : in  std_logic_vector(63 downto 0);
      result    : out std_logic_vector(127 downto 0)
   );
end entity;

architecture arch of cpu_mul is

   signal a_ext : signed(64 downto 0);
   signal b_ext : signed(64 downto 0);

begin

   a_ext <= signed((sign and value1_in(63)) & value1_in);
   b_ext <= signed((sign and value2_in(63)) & value2_in);

   process (clk)
      variable product : signed(129 downto 0);
   begin
      if rising_edge(clk) then
         product := a_ext * b_ext;
         result  <= std_logic_vector(product(127 downto 0));
      end if;
   end process;

end architecture;
