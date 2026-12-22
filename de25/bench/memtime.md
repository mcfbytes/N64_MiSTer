# CPU read times against a console (`tb/de25/n64_memtime.sh`)

CPU cycles of 10.67 ns. The script runs nemu64-test's own measurement loop on the real `cpu`, `memorymux` and `DDR3Mux`
in GHDL. The memory behind them answers with a board's measured latency spread (ddrlat, 4-word histogram, 2026-12-22).

## Does the bench agree with the boards?

Median / mean. Boards: nemu64-test 4e5d72c with a paging patch, video off, 2026-12-22.

| Read | DE10 board | DE10 bench | DE25 before the new port, board | Bench, fixed latency |
|---|---|---|---|---|
| Uncached word | 33 / 33.5-33.6 | 33 / 33.66 | 48 / 47.7-47.8 | 49 / 48.53 |
| Data line, clean | 34 / 34.1-34.4 | 34 / 34.56 | 49 / 49.4-49.5 | 49 / 49.34 |
| Data line, dirty victim | 68 / 68.3 | 68 / 68.44 | 83 / 82.8 | 82 / 82.00 |
| Instruction line (cold less warm) | 32 / 33.1 | 32 / 32.51 | 48 / 48.6 | 49 / 49.00 |

## Builds A and B

Port latency as measured on the DE25 with the new port. A keeps one minimum time for every RAM read (15 `clk_1x`
cycles, `bus_slow`). B (`N64_DE25_CONSOLEWAITS`) has one for each kind.

| Read | Console | A [S] | B [S] | B's minimum, `clk_1x` | Source of the console figure |
|---|---|---|---|---|---|
| Uncached word | 32 / 32.54 | 33 / 33.41 | 33 / 33.41 | 15, unchanged | nemu64-test `timing/cache.rs` |
| Uncached doubleword | word + 3 | 33 / 33.41 | 37 / 36.78 | 17 | rasky/n64-systembench `main.c`: U64R 37, U32R 34 |
| Data line, clean | 41 / 42.5 | 34 / 34.33 | 42 / 41.72 | 20 | nemu64-test `timing/cache.rs` |
| Instruction line | about 43 | 33 / 33.64 | 43 / 43.04 | 22 | nemu64-test `timing/mod.rs`, a comment |

- **One step is 16 ns, 1.5 CPU cycles.** So these are the nearest steps, not exact matches: a data line at 19 gives 40,
  at 21 it gives 43.
- **Uncached word.** 14 leaves the median at 33 and lets some reads finish in 31, below the console's minimum of 32.
- **Instruction line.** The suite's author gives "~43 extra cycles" for reloading a line, the same quantity as cold less
  warm. The only other figure, 47, is derived from the bus width (wScottSh/ares `docs/research/cpu-memory-costs.md`).
  25 would give 48.
- **Writes** are unchanged. A console takes up to four uncached stores without a stall, and so does the core.
- **"Fast RAM access"** ends every read when the data is there, in B as in A.

## No console figure, so nothing was tuned

- A data line whose victim is dirty. B moves it from 68 to 74, because the fill inside it is slower.
- How fast the write buffer drains, and the fifth and later stores in a row.
- Instruction fetches from uncached memory. They keep the uncached word's time.
- Extra time when the video reads the same RDRAM bank: a console's uncached word goes from 32 to 36. Not modelled.
- RSP and RDP reads. They do not pass through `memorymux`, and nothing about them changed.

## Upstream

The change is a generic of `rtl/memorymux.vhd` that defaults to the old behaviour, and it holds nothing specific to the
DE25. A DE10 reads well inside every minimum above, so the same values would serve there. Not proposed yet.
