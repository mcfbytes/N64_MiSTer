-- SPDX-License-Identifier: GPL-3.0-or-later
-- Plain models of the three RAM entities the CPU uses, for n64_memtime_tb.vhd (library mem)
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity RamMLAB is generic (width : natural; width_byteena : natural := 1; widthad : natural);
 port (inclock : in std_logic; wren : in std_logic; data : in std_logic_vector(width-1 downto 0);
  wraddress : in std_logic_vector(widthad-1 downto 0); rdaddress : in std_logic_vector(widthad-1 downto 0);
  q : out std_logic_vector(width-1 downto 0)); end;
architecture m of RamMLAB is type t is array(0 to 2**widthad-1) of std_logic_vector(width-1 downto 0);
 signal mem : t := (others => (others => '0')); begin
 process(inclock) begin if rising_edge(inclock) then if wren='1' then mem(to_integer(unsigned(wraddress))) <= data; end if; end if; end process;
 process(all) begin if is_x(rdaddress) then q <= (others=>'0'); else q <= mem(to_integer(unsigned(rdaddress))); end if; end process;
end;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity dpram is generic (addr_width : integer := 8; data_width : integer := 8);
 port (clock_a : in std_logic; clken_a : in std_logic := '1'; address_a : in std_logic_vector(addr_width-1 downto 0);
  data_a : in std_logic_vector(data_width-1 downto 0); wren_a : in std_logic := '0'; q_a : out std_logic_vector(data_width-1 downto 0);
  clock_b : in std_logic; clken_b : in std_logic := '1'; address_b : in std_logic_vector(addr_width-1 downto 0);
  data_b : in std_logic_vector(data_width-1 downto 0) := (others => '0'); wren_b : in std_logic := '0'; q_b : out std_logic_vector(data_width-1 downto 0)); end;
architecture m of dpram is type t is array(0 to 2**addr_width-1) of std_logic_vector(data_width-1 downto 0);
 shared variable mem : t := (others => (others => '0')); begin
 process(clock_a) begin if rising_edge(clock_a) and clken_a='1' then
  if wren_a='1' then mem(to_integer(unsigned(address_a))) := data_a; end if; q_a <= mem(to_integer(unsigned(address_a))); end if; end process;
 process(clock_b) begin if rising_edge(clock_b) and clken_b='1' then
  if wren_b='1' then mem(to_integer(unsigned(address_b))) := data_b; end if; q_b <= mem(to_integer(unsigned(address_b))); end if; end process;
end;
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
entity dpram_dif is generic (addr_width_a : integer := 8; data_width_a : integer := 8; addr_width_b : integer := 8; data_width_b : integer := 8);
 port (clock_a : in std_logic; address_a : in std_logic_vector(addr_width_a-1 downto 0); data_a : in std_logic_vector(data_width_a-1 downto 0) := (others => '0');
  clken_a : in std_logic := '1'; wren_a : in std_logic := '0'; q_a : out std_logic_vector(data_width_a-1 downto 0); cs_a : in std_logic := '1';
  clock_b : in std_logic; address_b : in std_logic_vector(addr_width_b-1 downto 0) := (others => '0'); data_b : in std_logic_vector(data_width_b-1 downto 0) := (others => '0');
  clken_b : in std_logic := '1'; wren_b : in std_logic := '0'; q_b : out std_logic_vector(data_width_b-1 downto 0); cs_b : in std_logic := '1'); end;
-- the instruction cache's shape only: port A 64 bits write, port B 32 bits read
architecture m of dpram_dif is type t is array(0 to 2**addr_width_b-1) of std_logic_vector(data_width_b-1 downto 0);
 shared variable mem : t := (others => (others => '0')); begin
 process(clock_a) variable a : integer; begin if rising_edge(clock_a) and clken_a='1' and wren_a='1' then a := to_integer(unsigned(address_a));
  mem(2*a) := data_a(31 downto 0); mem(2*a+1) := data_a(63 downto 32); end if; end process;
 process(clock_b) begin if rising_edge(clock_b) and clken_b='1' then q_b <= mem(to_integer(unsigned(address_b))); end if; end process;
 q_a <= (others => '0');
end;
