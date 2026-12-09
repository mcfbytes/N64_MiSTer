# T05: the data cache relay (`dpram` shape (10,8), `rtl/cpu_datacache.vhd:249`)

Status: benched in simulation (GHDL 5.0.1, against the DE10 `altsyncram` form), 2026-12-08. Not yet built: whether
Quartus Prime Pro infers the RAM and meets the 8.000 ns exception is checked in the first fit (T13), see "Owed".

## Design (de25/SPEC.md 5.4, as built)

The `DCACHE` branch of `dpram`'s architecture in `de25/rtl/n64_ram_a5.vhd` (generate `gDcache`). The names carry
the prefix `n64rl_` (the spec's `rl_`), so the SDC can find them in the netlist.

- **RAM.** `n64_a5_tdp` (AW 10, 1 byte of 8) on `clock_b` (`clk93`) only. Its port a is the relay's, write only;
  its port b is the original port B (read and write, `clken_b`). `q_a` is 0, as no site reads port A.
- **Phase (`clock_a`, `clk2x`).** `n64rl_t93` toggles on `clk93`; `n64rl_ps` samples it on `clk2x`, `n64rl_ps_d` one
  cycle later. `n64rl_ps = n64rl_ps_d` marks the cycle that starts at the aligned edge; `n64rl_p2x` is set to 1 at a
  mark and counts. A mark while `n64rl_p2x` = 0 and `n64rl_arm` (one mark seen) sets `n64rl_lock`; a mark anywhere
  else, or no mark when `n64rl_p2x` = 0, clears it. With that numbering, the process sees `n64rl_p2x` = 2 at the
  frame's 24 ns edge and 3 at its 0 ns edge.
- **Holding (`clk2x`).** `n64rl_h(0..1)`, `n64rl_hn` the count: a port A write is appended.
- **Launch (`clk2x`).** At the 24 and 0 ns edges (`n64rl_lock` and `n64rl_p2x(1)`), if a word is held or a write
  arrives: `n64rl_xa`/`n64rl_xd` take the older held word (or port A's inputs when none is held) and `n64rl_xt`
  toggles.
- **Capture (`clk93`).** `n64rl_we = n64rl_xt xor n64rl_seen` is the relay port's write enable; `n64rl_seen` takes
  `n64rl_xt` on every edge.
- **Forwarding (obligation 3, `clk93`).** When the relay writes the word port B reads at the same edge
  (`n64rl_hit`: `n64rl_xa = address_b`), `n64rl_fs` is set and `n64rl_fd` takes `n64rl_xd`; `q_b` is `n64rl_fd`
  while `n64rl_fs`, else the RAM's. Obligation 2 failed without it (below), always with the word in `n64rl_x`,
  never while it was still held, so the spec's forwarding applies and the fallback is not needed.

## Crossings and their constraint (`N64_DE25.sdc`)

| From (clock) | To (clock) | Constraint |
|---|---|---|
| `n64rl_t93` (`clk93`) | `n64rl_ps` (`clk2x`) | none: timed as related, 2.667 ns setup at the worst pair (21.33 to 24 ns), ordinary hold |
| `n64rl_xa[9:0]` (`clk2x`) | relay port address (RAM, `clk93`); `n64rl_fs` through `n64rl_hit` | `set_max_delay 8.000` |
| `n64rl_xd[7:0]` (`clk2x`) | relay port data (RAM); `n64rl_fd` | `set_max_delay 8.000` |
| `n64rl_xt` (`clk2x`) | relay port write enable (RAM); `n64rl_seen`; `n64rl_fs` | `set_max_delay 8.000` |

The exception is `set_max_delay -from {*n64rl_xa[*] *n64rl_xd[*] *n64rl_xt} -to <clk_93> 8.000`: from these registers
only, to every `clk93` register they reach (all listed above). Hold keeps the ordinary related-clock check at the
aligned edge. A maximum delay, not a multicycle: the loads at 24 ns (seen at 32) and at 0 ns (seen at 10.67) have
different edge pairs, and one number covers both. The SDC posts a critical warning if the collection is empty, if
clk_93 is not found, or if the count is not 152 (8 lanes x (10 + 8 + 1)). Everything else in `gDcache` stays in one
clock: the holding registers, `n64rl_ps`, `n64rl_ps_d`, `n64rl_p2x`, `n64rl_arm`, `n64rl_lock` (`clk2x`);
`n64rl_t93`, `n64rl_seen`, `n64rl_fs`, `n64rl_fd` and the RAM (`clk93`).

## Bench (`tb/de25/n64_dcache.sh`, `tb/de25/n64_dcache_tb.vhd`)

- `cpu_datacache` twice, compiled into two libraries: `ref` with `rtl/dpram.vhd` (Intel's `altsyncram` model, the
  DE10 form) and `a5` with `de25/rtl/n64_ram_a5.vhd`. GHDL cannot read the SV file, so `tb/de25/n64_a5_tdp_model.vhd`
  stands in for `n64_a5_tdp` (same ports and behaviour; the SV module is benched against Intel's model by T04).
- Around them the real `DDR3Mux` (`use2Xclock` 1) and `memorymux`, `n64top`'s `clk2xIndex`, `cpu.vhd`'s write FIFO and
  request pump, a stage 3/4 model issuing loads, stores and cache commands over 16 indices x 4 tags, then a flush.
  A DDR model with latency `L` (clk2x cycles), random BUSY after writes, PI writes into other words, and with `GAPS`
  idle cycles inside a burst. Both caches see the same inputs; the CPU model is driven by `ref`.
- Checks on every `clk93` edge: every output of the two equal except `read_data`; `read_data` equal when the CPU
  uses it (`read_done`), and any other difference must be a word inside a relay window (taken by `clk2x`, not yet
  written). For each used read (the load's address at the edge before, the writeback's two edges before) the
  relay log must show the word written at or before that edge. The relay's sim-only code (under `translate_off`)
  logs and asserts: no overflow, the mark every 4 cycles once locked, no load before lock, `n64rl_x` stable 8 ns
  before every `clk93` edge, no port B write of a word in flight.
- Sweep: `L` 2..60 x `FASTRAM` 0/1 x `DATACACHEFORCEWEB` 0/1, `GAPS` 1 when `L` is a multiple of 4; 4000 ops each,
  236 runs, about 4 minutes on 8 jobs.

## Results

```
runs 236, fills 535985, relayed words 1071970, used reads 425648, used writebacks 794372, explained transients 587784
smallest margin, relay write to a used read of that word: 0.000 ns
smallest margin, relay write to a port B write of that word: 10.666 ns
smallest DE10 margin, word taken to a used read of it: 21.333 ns
largest holding occupancy 2; lock at ['48'] ns
arrival phases (clk_2x edge in the 32 ns frame, both words of a fill): all 4 at every L
runs 236, failed 0
PASSED: n64_dcache
```

- **Obligation 1.** Equal outputs on every edge and equal `read_data` on every used read, all 236 runs. The
  literal "`cache_q_b` equal on every edge" cannot hold: during a fill the DE10 RAM has the word before the relay
  does. Those 587784 edges are all inside a relay window and none is used. Both words of a fill arrived at all four
  `clk2x` edges of the frame at every `L`.
- **Obligation 2: margin 0.** The smallest margin is 0: the CPU reads a word at the very `clk93` edge the relay
  writes it (the spec's latency model says "from the next edge"). It happens with `FASTRAM` 1 at every `L` and
  with `FASTRAM` 0 at `L` 23 and 25-60 (24 ran with `GAPS`): 23496 of 425648 used reads in the sweep. In every case the word was in `n64rl_x`,
  none was still held, so forwarding (obligation 3) fixes it. Port B writes: smallest 10.666 ns after the relay
  wrote the word. On the DE10 the same reads come 21.333 ns or more after the word was taken.
- **Obligation 4.** Never more than 2 held, no overflow, no load before lock (locked at 48 ns, the second mark).
- **Mutations** (16 runs each, `L` 8-11; all caught): no forwarding; one load per frame; loads at 8 and 16 ns (the
  8 ns stability check); the phase counter off by one; the older/newer held word swapped; `n64rl_seen` never
  updated; lock at the first mark; one holding register.

## Owed

- **UNVERIFIED** at T13: Quartus Prime Pro infers `n64_a5_tdp` on one clock as an M20K for this shape (T04 owes the
  same for the form); the 152 registers are found by the SDC's pattern; the report shows `n64rl_t93 -> n64rl_ps` at
  2.667 ns and the relay's paths at 8.000 ns, and no other `clk2x`/`clk93` path out of `gDcache`.
- Hold at the aligned edge is the ordinary check; not looked at until the first fit.
