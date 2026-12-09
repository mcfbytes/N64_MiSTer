# G1: the CPU read floor and the RCP read cost at the DDR port (simulation)

Gate G1 of `de25/SPEC.md` §2.4 and §6.2. Simulation only; nothing here ran on a board.

- Bench: `tb/de25/n64_floor_tb.vhd`, run by `tb/de25/n64_floor.sh` (GHDL 5.0.1, `--std=08 -frelaxed`). The script
  checks that the tables below are exactly what the run prints; `--update` rewrites them.
- Design under test: `rtl/memorymux.vhd`, `rtl/DDR3Mux.vhd`, `rtl/SyncFifoFallThrough.vhd` (library `mem`) and
  `rtl/functions.vhd`, all as at a3139ec (unchanged on `de25-n64` when this was run).
  `N64_FLOOR_REV=a3139ec tb/de25/n64_floor.sh` takes them from that commit, which T25 uses.
- Instance settings as `rtl/n64top.vhd:1376-1385, 1497-1505`: `use2Xclock` 1 (`N64.sv:769`), `slow_in` 0
  ("DDR3 Delay" off), `RAMSIZE8` 1, `FASTBUS` 0, `clk2xIndex` 1.

## Definitions

- **DDR model.** `ddr3_BUSY` stays 0. A read is taken on the `clk_2x` edge that samples `ddr3_RD` = 1. Its first
  word is sampled `L` edges later, the next ones `1 + gap` edges apart. **L is ddrlat P1's "RD-accepted to first
  word"**; **RD to last word** is `L + (n - 1)(1 + gap)`, P1's "RD-accepted to last word", the statistic of the
  §2.4 decision table. The data word is its own word address.
- **CPU timing, mem_done.** `clk_1x` cycles from the edge after which the CPU drives `mem_request` to the first
  edge that samples `mem_done` high. memorymux samples the request one edge later and counts 15
  (`rtl/memorymux.vhd:324-326`), and `mem_done` is a register, so the floor reads 18 here.
- **L_floor.** The largest L whose `mem_done` equals the L = 4 run's. Every L above it is later (checked).
- **RCP timing.** From the `clk_1x` edge after which the client drives `rdram_request` for one `clk_1x` cycle,
  as `RSP.vhd`, `RDP.vhd` and `VI_linefetch.vhd` do, to the first `clk_2x` edge that samples `rdram_done`, then
  to the first `clk_1x` edge that does. The clients are driven by the bench; burst lengths are theirs
  (`rtl/RSP.vhd:607`, `rtl/RDP.vhd:637, 650, 652, 692`, `rtl/VI_linefetch.vhd:125-133`).

## Alignment cases covered

- `clk_1x` and `clk_2x` rise together on every other `clk_2x` edge, as from one PLL (§3.1: the three logic
  clocks stay in one PLL and are timed as related). Both are driven in one process, so their edges share a delta.
- **Case A:** the read issues on a `clk_2x` edge that is also a `clk_1x` edge. That is every read that finds the
  mux idle, because every client requests on `clk_1x`.
- **Case B:** a PI FIFO write wins the mux on that edge (`rtl/DDR3Mux.vhd:282-289`), so the read issues one
  `clk_2x` later, between `clk_1x` edges, as after any FIFO write or a read that ended on an odd edge. The bench
  checks the issue edge's parity in every run.
- L from 1 to 96 covers both parities of the first and the last word against the `clk_1x` edge. Gap 0 and gap 1
  (one word every other `clk_2x`) for the CPU; gap 0 for the RCP clients.
- Not covered: a `clk_2x` phase other than 0, and any delay in front of the port (the split and `n64_ddr_apost`
  add none to a read on B; the clock crossings are inside L).

## Results

- **L_floor, RD to last word: 26 `clk_2x` (208 ns) in case B, 27 (216 ns) in case A, for 1, 2 and 4 words and
  for both gaps.** The floor depends only on the last word: `DDR3Mux` sets `done` on it
  (`rtl/DDR3Mux.vhd:391-400`), and the gap-1 rows give the same RD-to-last-word floor. This replaces the
  INFERRED 24-26 of §2.4. For the decision table: **a 4-word read whose RD to last word is 26 `clk_2x` or less
  costs the CPU nothing** in either case; 27 costs one `clk_1x` in case B only.
  - In first-word terms the 4-word floor is 23-24 at gap 0 and 20-21 at gap 1.
  - Each 2 `clk_2x` over the floor add one `clk_1x` to the miss (Table 2).
- **`FASTRAM` 1: mem_done = ceil((RD to last word + 9) / 2) `clk_1x`, +1 in case B**, for every size and gap
  (Table 2's b, less the burst's own `(n - 1)(1 + gap)`). It beats the floor's 18 only while RD to last word
  is 25 or less (24 in case B). Over the floor both settings give the same `mem_done`.
- **RCP clients: `rdram_done` = RD to last word + 5 `clk_2x` after the request, +1 in case B**, for every
  client with 255 words or fewer (Table 3: L + n + 4). A read of more than 255 words is split
  (`rtl/DDR3Mux.vhd:408-423`): the 336-word VI fetch pays L twice, 2L + 341. Every `clk_2x` of DDR latency
  reaches these clients one for one.
- **Data (Table 4).** The RCP fill as `RDP.vhd:773-795` loses or overwrites words when L < 3: `rdram_granted`
  is high on 2 edges and resets the fill address on the second one. The uncached CPU read needs L >= 2 in case A
  (`rtl/DDR3Mux.vhd:182-200`). Any DE25 path that answers a read faster than 3 `clk_2x` after RD, for example
  a read forwarded out of T11b's write buffer, would break these clients.
- Example (INFERRED, from §2.4's DDRAM2 estimate of 38-41 `clk_2x` RD to last word, not a measurement): a CPU
  miss then takes about 25 `clk_1x` in place of 18, and an RSP DMA block about 23 `clk_1x` in place of 12 at L = 4.

## Tables

<!-- n64_floor.sh tables begin -->
Table 1. CPU RAM read through `memorymux`, `FASTRAM` 0. mem_done in `clk_1x` cycles; L and L_floor in
`clk_2x` cycles.

| Read | Case | Gap | mem_done at L = 4 | L_floor (to first word) | L_floor, RD to last word | ns | mem_done at L_floor + 1 |
|---|---|---|---|---|---|---|---|
| 1 word | A | 0 | 18 | 27 | 27 | 216 | 19 |
| 1 word | A | 1 | 18 | 27 | 27 | 216 | 19 |
| 1 word | B | 0 | 18 | 26 | 26 | 208 | 19 |
| 1 word | B | 1 | 18 | 26 | 26 | 208 | 19 |
| 2 words | A | 0 | 18 | 26 | 27 | 216 | 19 |
| 2 words | A | 1 | 18 | 25 | 27 | 216 | 19 |
| 2 words | B | 0 | 18 | 25 | 26 | 208 | 19 |
| 2 words | B | 1 | 18 | 24 | 26 | 208 | 19 |
| 4 words | A | 0 | 18 | 24 | 27 | 216 | 19 |
| 4 words | A | 1 | 18 | 21 | 27 | 216 | 19 |
| 4 words | B | 0 | 18 | 23 | 26 | 208 | 19 |
| 4 words | B | 1 | 18 | 20 | 26 | 208 | 19 |

Table 2. CPU RAM read: mem_done (`clk_1x`) against L, gap 0. F0/F1 = `FASTRAM` 0/1; A/B = case.

| L | 1 word F0 A | 2 words F0 A | 4 words F0 A | 1 word F1 A | 2 words F1 A | 4 words F1 A | 1 word F1 B | 2 words F1 B | 4 words F1 B |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 18 | 18 | 18 | 5 | 6 | 7 | 6 | 6 | 7 |
| 2 | 18 | 18 | 18 | 6 | 6 | 7 | 6 | 7 | 8 |
| 3 | 18 | 18 | 18 | 6 | 7 | 8 | 7 | 7 | 8 |
| 4 | 18 | 18 | 18 | 7 | 7 | 8 | 7 | 8 | 9 |
| 6 | 18 | 18 | 18 | 8 | 8 | 9 | 8 | 9 | 10 |
| 8 | 18 | 18 | 18 | 9 | 9 | 10 | 9 | 10 | 11 |
| 12 | 18 | 18 | 18 | 11 | 11 | 12 | 11 | 12 | 13 |
| 16 | 18 | 18 | 18 | 13 | 13 | 14 | 13 | 14 | 15 |
| 20 | 18 | 18 | 18 | 15 | 15 | 16 | 15 | 16 | 17 |
| 24 | 18 | 18 | 18 | 17 | 17 | 18 | 17 | 18 | 19 |
| 28 | 19 | 19 | 20 | 19 | 19 | 20 | 19 | 20 | 21 |
| 32 | 21 | 21 | 22 | 21 | 21 | 22 | 21 | 22 | 23 |
| 40 | 25 | 25 | 26 | 25 | 25 | 26 | 25 | 26 | 27 |
| 48 | 29 | 29 | 30 | 29 | 29 | 30 | 29 | 30 | 31 |
| 64 | 37 | 37 | 38 | 37 | 37 | 38 | 37 | 38 | 39 |
| 80 | 45 | 45 | 46 | 45 | 45 | 46 | 45 | 46 | 47 |
| 96 | 53 | 53 | 54 | 53 | 53 | 54 | 53 | 54 | 55 |

`FASTRAM` 1, fitted over every L from 3 to 96: mem_done = ceil((L + b) / 2) `clk_1x`.

| Read | b, case A, gap 0 | case B, gap 0 | case A, gap 1 | case B, gap 1 |
|---|---|---|---|---|
| 1 word | 9 | 10 | 9 | 10 |
| 2 words | 10 | 11 | 11 | 12 |
| 4 words | 12 | 13 | 15 | 16 |

Table 3. RCP clients straight on `DDR3Mux`, gap 0: request to `rdram_done`, exact in `clk_2x` for every L
from 1 to 96, then as the `clk_1x` client sees it.

| Client | Words | done, case A (clk_2x) | case B (clk_2x) | clk_1x at L = 4 | clk_1x at L = 16 | clk_1x at L = 24 | clk_1x at L = 32 | clk_1x at L = 40 | clk_1x at L = 48 | clk_1x at L = 64 |
|---|---|---|---|---|---|---|---|---|---|---|
| RSP DMA block | 16 | L + 20 | L + 21 | 12 | 18 | 22 | 26 | 30 | 34 | 42 |
| RDP command fetch | 22 | L + 26 | L + 27 | 15 | 21 | 25 | 29 | 33 | 37 | 45 |
| RDP texture load (32-word read) | 32 | L + 36 | L + 37 | 20 | 26 | 30 | 34 | 38 | 42 | 50 |
| RDP span read, 16-bit, 32 px | 9 | L + 13 | L + 14 | 9 | 15 | 19 | 23 | 27 | 31 | 39 |
| RDP span read, 16-bit, 320 px | 81 | L + 85 | L + 86 | 45 | 51 | 55 | 59 | 63 | 67 | 75 |
| RDP span read, 32-bit, 320 px | 161 | L + 165 | L + 166 | 85 | 91 | 95 | 99 | 103 | 107 | 115 |
| VI line fetch, 16-bit 320 (96-word read) | 96 | L + 100 | L + 101 | 52 | 58 | 62 | 66 | 70 | 74 | 82 |
| VI line fetch, 16-bit 640 / 32-bit 320 | 176 | L + 180 | L + 181 | 92 | 98 | 102 | 106 | 110 | 114 | 122 |
| VI line fetch, 32-bit 640 | 336 | 2L + 341 | 2L + 342 | 175 | 187 | 195 | 203 | 211 | 219 | 235 |

Table 4. Data: the smallest L from which every L up to 96 delivers every word where the
client stores it (both `FASTRAM` values and both gaps for the CPU).

| Path | Case A | Case B |
|---|---|---|
| CPU, 1 word, uncached (mem_dataRead) | 2 | 1 |
| CPU, 2 words, cache fill | 1 | 1 |
| CPU, 4 words, cache fill | 1 | 1 |
| RSP DMA block, RDP-style fill | 3 | 3 |
| RDP command fetch, RDP-style fill | 3 | 3 |
| RDP texture load (32-word read), RDP-style fill | 3 | 3 |
| RDP span read, 16-bit, 32 px, RDP-style fill | 3 | 3 |
| RDP span read, 16-bit, 320 px, RDP-style fill | 3 | 3 |
| RDP span read, 32-bit, 320 px, RDP-style fill | 3 | 3 |
| VI line fetch, 16-bit 320 (96-word read), RDP-style fill | 3 | 3 |
| VI line fetch, 16-bit 640 / 32-bit 320, RDP-style fill | 3 | 3 |
| VI line fetch, 32-bit 640, RDP-style fill | 3 | 3 |
<!-- n64_floor.sh tables end -->

## Reproduce

```
tb/de25/n64_floor.sh             # compile, run L 1..96, compare with the tables above
N64_FLOOR_REV=a3139ec tb/de25/n64_floor.sh
```

Every run is in `tb/out/de25/floor/runs.csv` (edges counted from the request edge: `k_issue`, `k_rd`, `k_last`,
`k_done2x`, `k_done1x`).
