-- SPDX-License-Identifier: GPL-3.0-or-later
-- GHDL's stand-in for de25/rtl/n64_ram_a5.sv's n64_a5_tdp (benched against Intel's model by tb/de25/n64_ram.sh):
-- same ports and behaviour, so the VHDL relay around it simulates in tb/de25/n64_dcache.sh.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity n64_a5_tdp is
	generic (AW : integer; BYTES : integer; BSIZE : integer);
	port (
		clk    : in  std_logic;
		en_a   : in  std_logic;
		addr_a : in  std_logic_vector(AW-1 downto 0);
		d_a    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
		we_a   : in  std_logic;
		be_a   : in  std_logic_vector(BYTES-1 downto 0);
		q_a    : out std_logic_vector(BYTES*BSIZE-1 downto 0) := (others => '0');
		en_b   : in  std_logic;
		addr_b : in  std_logic_vector(AW-1 downto 0);
		d_b    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
		we_b   : in  std_logic;
		be_b   : in  std_logic_vector(BYTES-1 downto 0);
		q_b    : out std_logic_vector(BYTES*BSIZE-1 downto 0) := (others => '0'));
end entity;

architecture model of n64_a5_tdp is
begin
	process (clk)
		type t_mem is array(0 to 2**AW-1) of std_logic_vector(BYTES*BSIZE-1 downto 0);
		variable mem    : t_mem := (others => (others => '0'));
		variable ia, ib : integer;
		variable qa, qb : std_logic_vector(BYTES*BSIZE-1 downto 0);
	begin
		if rising_edge(clk) then
			ia := to_integer(unsigned(addr_a));
			ib := to_integer(unsigned(addr_b));
			qa := mem(ia);
			qb := mem(ib);
			for i in 0 to BYTES-1 loop
				if en_a = '1' and we_a = '1' and be_a(i) = '1' then
					mem(ia)(i*BSIZE+BSIZE-1 downto i*BSIZE) := d_a(i*BSIZE+BSIZE-1 downto i*BSIZE);
					qa(i*BSIZE+BSIZE-1 downto i*BSIZE)      := d_a(i*BSIZE+BSIZE-1 downto i*BSIZE);
				end if;
			end loop;
			for i in 0 to BYTES-1 loop
				if en_b = '1' and we_b = '1' and be_b(i) = '1' then
					mem(ib)(i*BSIZE+BSIZE-1 downto i*BSIZE) := d_b(i*BSIZE+BSIZE-1 downto i*BSIZE);
					qb(i*BSIZE+BSIZE-1 downto i*BSIZE)      := d_b(i*BSIZE+BSIZE-1 downto i*BSIZE);
				end if;
			end loop;
			if en_a = '1' then q_a <= qa; end if;
			if en_b = '1' then q_b <= qb; end if;
		end if;
	end process;
end architecture;
