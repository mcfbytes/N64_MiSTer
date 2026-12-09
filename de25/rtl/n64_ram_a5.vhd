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


-- synthesis translate_off
-- Simulation only: what the data cache relay took, wrote and read, for tb/de25/n64_dcache_tb.vhd's checks.
library ieee;
use ieee.std_logic_1164.all;

package n64_ram_a5_sim is
	type t_n64_relay_log is protected
		procedure take(a : natural; phase : natural);
		procedure wrote(a : natural; t : time);
		procedure read_at(a : natural; t : time);
		procedure occupancy(n : natural);
		procedure locked;
		procedure error(m : string);
		procedure margin_write(d : time);
		impure function t_take(a : natural) return time;
		impure function t_wrote(a : natural) return time;
		impure function pending(a : natural) return boolean;
		impure function addr_at(t : time) return integer;
		impure function max_occupancy return natural;
		impure function lock_time return time;
		impure function errors return natural;
		impure function relayed return natural;
		impure function phases(word, phase : natural) return natural;
		impure function min_margin_write return time;
	end protected;
	shared variable n64_relay_log : t_n64_relay_log;
end package;

package body n64_ram_a5_sim is
	type t_n64_relay_log is protected body
		type t_times is array(0 to 1023) of time;
		type t_flags is array(0 to 1023) of boolean;
		type t_ring_t is array(0 to 7) of time;
		type t_ring_a is array(0 to 7) of integer;
		type t_hist is array(0 to 1, 0 to 3) of natural;
		variable tt, tw   : t_times := (others => -1 ns);
		variable pend     : t_flags := (others => false);
		variable ring_t   : t_ring_t := (others => -1 ns);
		variable ring_a   : t_ring_a := (others => -1);
		variable ri       : natural := 0;
		variable occ_max  : natural := 0;
		variable lock_t   : time := -1 ns;
		variable nerr     : natural := 0;
		variable nrel     : natural := 0;
		variable hist     : t_hist := (others => (others => 0));
		variable mw       : time := time'high;

		procedure error(m : string) is
		begin
			nerr := nerr + 1;
			if nerr <= 10 then report "n64_ram_a5 relay: " & m severity error; end if;
		end procedure;
		procedure take(a : natural; phase : natural) is
		begin
			if tt(a) = now then return; end if;   -- the other lanes
			if pend(a) then error("two words for one address in flight"); end if;
			tt(a) := now; pend(a) := true; nrel := nrel + 1;
			hist(a mod 2, phase) := hist(a mod 2, phase) + 1;
		end procedure;
		procedure wrote(a : natural; t : time) is
		begin
			if pend(a) then tw(a) := t; pend(a) := false; end if;
		end procedure;
		procedure read_at(a : natural; t : time) is
		begin
			if ring_t(ri) = t then ring_a(ri) := a; return; end if;
			ri := (ri + 1) mod 8; ring_t(ri) := t; ring_a(ri) := a;
		end procedure;
		procedure occupancy(n : natural) is
		begin
			if n > occ_max then occ_max := n; end if;
		end procedure;
		procedure locked is
		begin
			if lock_t < 0 ns then lock_t := now; end if;
		end procedure;
		procedure margin_write(d : time) is
		begin
			if d < mw then mw := d; end if;
		end procedure;
		impure function t_take(a : natural) return time is begin return tt(a); end function;
		impure function t_wrote(a : natural) return time is begin return tw(a); end function;
		impure function pending(a : natural) return boolean is begin return pend(a); end function;
		impure function addr_at(t : time) return integer is
		begin
			for i in 0 to 7 loop
				if ring_t(i) = t then return ring_a(i); end if;
			end loop;
			return -1;
		end function;
		impure function max_occupancy return natural is begin return occ_max; end function;
		impure function lock_time return time is begin return lock_t; end function;
		impure function errors return natural is begin return nerr; end function;
		impure function relayed return natural is begin return nrel; end function;
		impure function phases(word, phase : natural) return natural is begin return hist(word, phase); end function;
		impure function min_margin_write return time is begin return mw; end function;
	end protected body;
end package body;
-- synthesis translate_on


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.n64_ram_a5_pkg.all;
-- synthesis translate_off
use work.n64_ram_a5_sim.all;
-- synthesis translate_on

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

	-- The relay of de25/bench/t05-dcache.md: B and the relay port share one clock_b RAM; A's writes reach the
	-- relay port through two holding registers and n64rl_x, loaded only at the frame's 24 and 0 ns clock_a edges.
	gDcache : if DCACHE generate
		type t_hold is array(0 to 1) of std_logic_vector(addr_width+data_width-1 downto 0);
		signal n64rl_t93  : std_logic := '0';
		signal n64rl_seen : std_logic := '0';
		signal n64rl_hit  : std_logic;
		signal n64rl_we   : std_logic;
		signal n64rl_fs   : std_logic := '0';
		signal n64rl_fd   : std_logic_vector(data_width-1 downto 0) := (others => '0');
		signal n64rl_q    : std_logic_vector(data_width-1 downto 0);
		signal n64rl_ps   : std_logic := '0';
		signal n64rl_ps_d : std_logic := '0';
		signal n64rl_p2x  : unsigned(1 downto 0) := "00";
		signal n64rl_arm  : std_logic := '0';
		signal n64rl_lock : std_logic := '0';
		signal n64rl_h    : t_hold := (others => (others => '0'));
		signal n64rl_hn   : integer range 0 to 2 := 0;
		signal n64rl_xa   : std_logic_vector(addr_width-1 downto 0) := (others => '0');
		signal n64rl_xd   : std_logic_vector(data_width-1 downto 0) := (others => '0');
		signal n64rl_xt   : std_logic := '0';
	begin
		-- clock_a: n64rl_ps repeats at the edge aligned with clock_b (mark); n64rl_p2x counts the frame from it
		process (clock_a)
			variable h    : t_hold;
			variable n    : integer range 0 to 2;
			variable w    : boolean;
			variable take : boolean;
		begin
			if rising_edge(clock_a) then
				n64rl_ps   <= n64rl_t93;
				n64rl_ps_d <= n64rl_ps;
				if n64rl_ps = n64rl_ps_d then
					n64rl_p2x <= "01";
					n64rl_arm <= '1';
					if n64rl_p2x = 0 and n64rl_arm = '1' then n64rl_lock <= '1'; else n64rl_lock <= '0'; end if;
				else
					n64rl_p2x <= n64rl_p2x + 1;
					if n64rl_p2x = 0 then n64rl_lock <= '0'; end if;
				end if;

				h    := n64rl_h;
				n    := n64rl_hn;
				w    := wren_a = '1' and clken_a = '1';
				take := n64rl_lock = '1' and n64rl_p2x(1) = '1' and (n > 0 or w);
				if take then
					if n > 0 then
						n64rl_xa <= h(0)(addr_width+data_width-1 downto data_width);
						n64rl_xd <= h(0)(data_width-1 downto 0);
						h(0) := h(1);
						n    := n - 1;
					else
						n64rl_xa <= address_a;
						n64rl_xd <= data_a;
						w        := false;
					end if;
					n64rl_xt <= not n64rl_xt;
				end if;
				if w and n < 2 then
					h(n) := address_a & data_a;
					n    := n + 1;
				end if;
				n64rl_h  <= h;
				n64rl_hn <= n;
			end if;
		end process;

		n64rl_we  <= n64rl_xt xor n64rl_seen;
		n64rl_hit <= '1' when n64rl_xa = address_b else '0';

		process (clock_b)
		begin
			if rising_edge(clock_b) then
				n64rl_t93  <= not n64rl_t93;
				n64rl_seen <= n64rl_xt;
			end if;
		end process;

		-- port a: the relay, write only; port b: the original port B
		ram : n64_a5_tdp
			generic map (AW => addr_width, BYTES => 1, BSIZE => data_width)
			port map (clk => clock_b,
			          en_a => '1', addr_a => n64rl_xa, d_a => n64rl_xd, we_a => n64rl_we, be_a => "1", q_a => open,
			          en_b => clken_b, addr_b => address_b, d_b => data_b, we_b => wren_b, be_b => "1", q_b => n64rl_q);

		-- port B reads the relay's word written at the same edge from n64rl_x (de25/bench/t05-dcache.md)
		process (clock_b)
		begin
			if rising_edge(clock_b) then
				if clken_b = '1' then
					n64rl_fs <= n64rl_we and n64rl_hit;
					n64rl_fd <= n64rl_xd;
				end if;
			end if;
		end process;

		q_b <= n64rl_fd when n64rl_fs = '1' else n64rl_q;
		q_a <= (others => '0');

		-- synthesis translate_off
		simA : process (clock_a)
			variable full : boolean;
		begin
			if rising_edge(clock_a) then
				full := n64rl_hn = 2 and wren_a = '1' and clken_a = '1' and
				        not (n64rl_lock = '1' and n64rl_p2x(1) = '1');
				if full then n64_relay_log.error("holding registers overflow"); end if;
				if n64rl_lock = '1' and ((n64rl_ps = n64rl_ps_d) /= (n64rl_p2x = 0)) then
					n64_relay_log.error("phase mark not every 4 clock_a cycles");
				end if;
				if n64rl_lock = '1' then n64_relay_log.locked; end if;
				if wren_a = '1' and clken_a = '1' then
					n64_relay_log.take(to_integer(unsigned(address_a)), to_integer(n64rl_p2x + 1));
				end if;
				n64_relay_log.occupancy(n64rl_hn);
			end if;
		end process;

		simB : process
			variable a    : natural;
			variable wb   : boolean;
			variable rw   : boolean;
			variable ra   : natural;
			variable t    : time;
		begin
			wait until rising_edge(clock_b);
			t  := now;
			a  := to_integer(unsigned(address_b));
			wb := wren_b = '1' and clken_b = '1';
			rw := n64rl_we = '1';
			ra := to_integer(unsigned(n64rl_xa));
			if n64rl_xt'last_event < 8 ns or n64rl_xa'last_event < 8 ns or n64rl_xd'last_event < 8 ns then
				n64_relay_log.error("n64rl_x changed less than 8 ns before a clock_b edge");
			end if;
			if rw and n64rl_lock = '0' and n64_relay_log.lock_time < 0 ns then
				n64_relay_log.error("n64rl_x loaded before the phase locked");
			end if;
			wait for 1 ps;
			if clken_b = '1' then n64_relay_log.read_at(a, t); end if;
			if wb and (n64_relay_log.pending(a) or (rw and ra = a)) then
				n64_relay_log.error("port B writes a word the relay has not written yet");
			elsif wb and n64_relay_log.t_wrote(a) >= 0 ns then
				n64_relay_log.margin_write(t - n64_relay_log.t_wrote(a));
			end if;
			if rw then n64_relay_log.wrote(ra, t); end if;
		end process;
		-- synthesis translate_on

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
