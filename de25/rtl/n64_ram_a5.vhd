-- SPDX-License-Identifier: GPL-3.0-or-later
-- n64_ram_a5.vhd -- the N64 core's RAM entities on the DE25-Nano (Agilex 5)
--
-- This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public
-- License as published by the Free Software Foundation; either version 3 of the License, or (at your option) any
-- later version. It is distributed WITHOUT ANY WARRANTY; see <https://www.gnu.org/licenses/>.

-- rtl/dpram.vhd's and rtl/RamMLAB.vhd's entities, each picking a form of n64_ram_a5.sv by its shape table below.
-- Shapes and forms: de25/bench/t04-ram.md; tb/de25/n64_ram.sh checks every site in rtl/ against the tables.

library ieee;
use ieee.std_logic_1164.all;

package n64_ram_a5_pkg is
	component n64_a5_tdp
		generic (AW : integer; BYTES : integer; BSIZE : integer);
		port (
			clk    : in  std_logic;
			en_a   : in  std_logic;
			addr_a : in  std_logic_vector(AW-1 downto 0);
			d_a    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			we_a   : in  std_logic;
			be_a   : in  std_logic_vector(BYTES-1 downto 0);
			q_a    : out std_logic_vector(BYTES*BSIZE-1 downto 0);
			en_b   : in  std_logic;
			addr_b : in  std_logic_vector(AW-1 downto 0);
			d_b    : in  std_logic_vector(BYTES*BSIZE-1 downto 0);
			we_b   : in  std_logic;
			be_b   : in  std_logic_vector(BYTES-1 downto 0);
			q_b    : out std_logic_vector(BYTES*BSIZE-1 downto 0));
	end component;

	component n64_a5_sdp
		generic (WAW : integer; WDW : integer; RAW : integer; RDW : integer);
		port (
			wclk  : in  std_logic;
			wen   : in  std_logic;
			we    : in  std_logic;
			waddr : in  std_logic_vector(WAW-1 downto 0);
			wdata : in  std_logic_vector(WDW-1 downto 0);
			rclk  : in  std_logic;
			ren   : in  std_logic;
			raddr : in  std_logic_vector(RAW-1 downto 0);
			q     : out std_logic_vector(RDW-1 downto 0));
	end component;

	component n64_a5_tdp_mixed
		generic (WAW : integer; WDW : integer; NAW : integer; NDW : integer);
		port (
			clk    : in  std_logic;
			en_w   : in  std_logic;
			addr_w : in  std_logic_vector(WAW-1 downto 0);
			d_w    : in  std_logic_vector(WDW-1 downto 0);
			we_w   : in  std_logic;
			q_w    : out std_logic_vector(WDW-1 downto 0);
			en_n   : in  std_logic;
			addr_n : in  std_logic_vector(NAW-1 downto 0);
			d_n    : in  std_logic_vector(NDW-1 downto 0);
			we_n   : in  std_logic;
			q_n    : out std_logic_vector(NDW-1 downto 0));
	end component;

	component n64_a5_tdp_be
		generic (WAW : integer; WDW : integer; NAW : integer; NDW : integer);
		port (
			clk    : in  std_logic;
			en_w   : in  std_logic;
			addr_w : in  std_logic_vector(WAW-1 downto 0);
			d_w    : in  std_logic_vector(WDW-1 downto 0);
			we_w   : in  std_logic;
			be_w   : in  std_logic_vector(WDW/8-1 downto 0);
			q_w    : out std_logic_vector(WDW-1 downto 0);
			en_n   : in  std_logic;
			addr_n : in  std_logic_vector(NAW-1 downto 0);
			q_n    : out std_logic_vector(NDW-1 downto 0));
	end component;

	component n64_a5_mlab
		generic (W : integer; AW : integer);
		port (
			clk : in  std_logic;
			we  : in  std_logic;
			d   : in  std_logic_vector(W-1 downto 0);
			wa  : in  std_logic_vector(AW-1 downto 0);
			ra  : in  std_logic_vector(AW-1 downto 0);
			q   : out std_logic_vector(W-1 downto 0));
	end component;
end package;


library ieee;
use ieee.std_logic_1164.all;
use work.n64_ram_a5_pkg.all;

entity dpram is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock_a   : in  std_logic;
		clken_a   : in  std_logic := '1';
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0);
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width-1 downto 0);

		clock_b   : in  std_logic;
		clken_b   : in  std_logic := '1';
		address_b : in  std_logic_vector(addr_width-1 downto 0);
		data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width-1 downto 0)
	);
end dpram;

architecture a5 of dpram is
	-- both ports write, one clock
	constant TDP : boolean :=
		(addr_width = 5 and data_width = 16) or
		(addr_width = 8 and data_width = 8);
	-- A writes on clock_a, B reads on clock_b (one clock or two)
	constant SDP : boolean :=
		(addr_width = 5 and data_width = 64) or
		(addr_width = 6 and data_width = 32) or
		(addr_width = 8 and data_width = 16) or
		(addr_width = 9 and data_width = 22) or
		(addr_width = 11 and data_width = 24);
	-- the CPU data cache lanes: A writes on clk2x, B reads and writes on clk93
	constant DCACHE : boolean :=
		(addr_width = 10 and data_width = 8);
begin

	assert TDP or SDP or DCACHE
		report "n64_ram_a5: dpram(" & integer'image(addr_width) & "," & integer'image(data_width) &
		       ") has no row in the shape table" severity failure;

	gTdp : if TDP generate
		ram : n64_a5_tdp
			generic map (AW => addr_width, BYTES => 1, BSIZE => data_width)
			port map (clk => clock_a,
			          en_a => clken_a, addr_a => address_a, d_a => data_a, we_a => wren_a, be_a => "1", q_a => q_a,
			          en_b => clken_b, addr_b => address_b, d_b => data_b, we_b => wren_b, be_b => "1", q_b => q_b);
	end generate;

	gSdp : if SDP generate
		ram : n64_a5_sdp
			generic map (WAW => addr_width, WDW => data_width, RAW => addr_width, RDW => data_width)
			port map (wclk => clock_a, wen => clken_a, we => wren_a, waddr => address_a, wdata => data_a,
			          rclk => clock_b, ren => clken_b, raddr => address_b, q => q_b);
		q_a <= (others => '0');
	end generate;

	gDcache : if DCACHE generate
		assert false report "n64_ram_a5: dpram(10,8) is the CPU data cache on two clocks; its form is task T05"
			severity failure;
	end generate;

end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.n64_ram_a5_pkg.all;

entity dpram_1clk is
	generic (
		addr_width : integer := 8;
		data_width : integer := 8
	);
	port (
		clock     : in  std_logic;

		clken_a   : in  std_logic := '1';
		address_a : in  std_logic_vector(addr_width-1 downto 0);
		data_a    : in  std_logic_vector(data_width-1 downto 0);
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width-1 downto 0);

		clken_b   : in  std_logic := '1';
		address_b : in  std_logic_vector(addr_width-1 downto 0);
		data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width-1 downto 0)
	);
end dpram_1clk;

architecture a5 of dpram_1clk is
begin
	ram : n64_a5_tdp
		generic map (AW => addr_width, BYTES => 1, BSIZE => data_width)
		port map (clk => clock,
		          en_a => clken_a, addr_a => address_a, d_a => data_a, we_a => wren_a, be_a => "1", q_a => q_a,
		          en_b => clken_b, addr_b => address_b, d_b => data_b, we_b => wren_b, be_b => "1", q_b => q_b);
end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.n64_ram_a5_pkg.all;

entity dpram_dif is
	generic (
		addr_width_a : integer := 8;
		data_width_a : integer := 8;
		addr_width_b : integer := 8;
		data_width_b : integer := 8
	);
	port (
		clock_a   : in  std_logic;
		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0) := (others => '0');
		clken_a   : in  std_logic := '1';
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a      : in  std_logic := '1';

		clock_b   : in  std_logic;
		address_b : in  std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(data_width_b-1 downto 0) := (others => '0');
		clken_b   : in  std_logic := '1';
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic := '1'
	);
end entity;

architecture a5 of dpram_dif is
	-- both ports read and write, one clock, A the wide port
	constant TDP_MW : boolean :=
		(addr_width_a = 4 and data_width_a = 32 and addr_width_b = 6 and data_width_b = 8) or
		(addr_width_a = 7 and data_width_a = 32 and addr_width_b = 8 and data_width_b = 16) or
		(addr_width_a = 9 and data_width_a = 32 and addr_width_b = 11 and data_width_b = 8);
	-- A writes on clock_a, B reads on clock_b (one clock or two)
	constant SDP : boolean :=
		(addr_width_a = 6 and data_width_a = 16 and addr_width_b = 5 and data_width_b = 32) or
		(addr_width_a = 6 and data_width_a = 32 and addr_width_b = 10 and data_width_b = 2) or
		(addr_width_a = 8 and data_width_a = 32 and addr_width_b = 8 and data_width_b = 32) or
		(addr_width_a = 9 and data_width_a = 64 and addr_width_b = 10 and data_width_b = 32) or
		(addr_width_a = 10 and data_width_a = 64 and addr_width_b = 11 and data_width_b = 32) or
		(addr_width_a = 10 and data_width_a = 64 and addr_width_b = 12 and data_width_b = 16) or
		(addr_width_a = 11 and data_width_a = 64 and addr_width_b = 12 and data_width_b = 32);
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
begin

	assert TDP_MW or SDP
		report "n64_ram_a5: dpram_dif(" & integer'image(addr_width_a) & "," & integer'image(data_width_a) & "," &
		       integer'image(addr_width_b) & "," & integer'image(data_width_b) & ") has no row in the shape table"
		severity failure;

	q_a <= q0 when cs_a = '1' else (others => '1');
	q_b <= q1 when cs_b = '1' else (others => '1');

	gTdpMw : if TDP_MW generate
		ram : n64_a5_tdp_mixed
			generic map (WAW => addr_width_a, WDW => data_width_a, NAW => addr_width_b, NDW => data_width_b)
			port map (clk => clock_a,
			          en_w => clken_a, addr_w => address_a, d_w => data_a, we_w => wren_a and cs_a, q_w => q0,
			          en_n => clken_b, addr_n => address_b, d_n => data_b, we_n => wren_b and cs_b, q_n => q1);
	end generate;

	gSdp : if SDP generate
		ram : n64_a5_sdp
			generic map (WAW => addr_width_a, WDW => data_width_a, RAW => addr_width_b, RDW => data_width_b)
			port map (wclk => clock_a, wen => clken_a, we => wren_a and cs_a, waddr => address_a, wdata => data_a,
			          rclk => clock_b, ren => clken_b, raddr => address_b, q => q1);
		q0 <= (others => '0');
	end generate;

end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.n64_ram_a5_pkg.all;

entity dpram_dif_be is
	generic (
		addr_width_a    : integer := 8;
		data_width_a    : integer := 8;
		addr_width_b    : integer := 8;
		data_width_b    : integer := 8;
		width_byteena_a : integer := 1;
		width_byteena_b : integer := 1
	);
	port (
		clock_a   : in  std_logic;
		address_a : in  std_logic_vector(addr_width_a-1 downto 0);
		data_a    : in  std_logic_vector(data_width_a-1 downto 0) := (others => '0');
		clken_a   : in  std_logic := '1';
		byteena_a : in  std_logic_vector(width_byteena_a - 1 downto 0) := (others => '1');
		wren_a    : in  std_logic := '0';
		q_a       : out std_logic_vector(data_width_a-1 downto 0);
		cs_a      : in  std_logic := '1';

		clock_b   : in  std_logic;
		address_b : in  std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
		data_b    : in  std_logic_vector(data_width_b-1 downto 0) := (others => '0');
		clken_b   : in  std_logic := '1';
		byteena_b : in  std_logic_vector(width_byteena_b - 1 downto 0) := (others => '1');
		wren_b    : in  std_logic := '0';
		q_b       : out std_logic_vector(data_width_b-1 downto 0);
		cs_b      : in  std_logic := '1'
	);
end entity;

architecture a5 of dpram_dif_be is
	-- A reads and writes with byte enables, B only reads, one clock (RSP IMEM)
	constant TDP_BE : boolean :=
		(addr_width_a = 9 and data_width_a = 64 and addr_width_b = 10 and data_width_b = 32 and
		 width_byteena_a = 8 and width_byteena_b = 4);
	signal q0 : std_logic_vector(data_width_a-1 downto 0);
	signal q1 : std_logic_vector(data_width_b-1 downto 0);
begin

	assert TDP_BE
		report "n64_ram_a5: dpram_dif_be(" & integer'image(addr_width_a) & "," & integer'image(data_width_a) & "," &
		       integer'image(addr_width_b) & "," & integer'image(data_width_b) & ") has no row in the shape table"
		severity failure;

	q_a <= q0 when cs_a = '1' else (others => '1');
	q_b <= q1 when cs_b = '1' else (others => '1');

	gTdpBe : if TDP_BE generate
		ram : n64_a5_tdp_be
			generic map (WAW => addr_width_a, WDW => data_width_a, NAW => addr_width_b, NDW => data_width_b)
			port map (clk => clock_a,
			          en_w => clken_a, addr_w => address_a, d_w => data_a, we_w => wren_a and cs_a, be_w => byteena_a,
			          q_w => q0, en_n => clken_b, addr_n => address_b, q_n => q1);
	end generate;

end a5;


library ieee;
use ieee.std_logic_1164.all;
use work.n64_ram_a5_pkg.all;

entity RamMLAB is
	generic (
		width         : natural;
		width_byteena : natural := 1;
		widthad       : natural
	);
	port (
		inclock   : in  std_logic;
		wren      : in  std_logic;
		data      : in  std_logic_vector(width-1 downto 0);
		wraddress : in  std_logic_vector(widthad-1 downto 0);
		rdaddress : in  std_logic_vector(widthad-1 downto 0);
		q         : out std_logic_vector(width-1 downto 0)
	);
end;

architecture a5 of RamMLAB is
begin
	ram : n64_a5_mlab
		generic map (W => width, AW => widthad)
		port map (clk => inclock, we => wren, d => data, wa => wraddress, ra => rdaddress, q => q);
end a5;
