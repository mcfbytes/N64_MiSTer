# Route A notes (2026-12-18)

The port's restart on the route-A framework: Template_MiSTer `de25-framework-routea` 89fc960, applied as the diff
`8b290c9..89fc960 -- sys de25 docs tb` (T01's file set), three-way. Every framework path equals 89fc960 except the
port's own `de25/files_de25.qip` and `de25/rtl/pll.sv`. Route A: FW:docs/DE25-VIDEO-INTERFACE.md section 1 and 9,
FW:docs/DE25_PLL.md sections 1.1 and 2.4.

## What route A moves

| Clock | Before (8b290c9) | Route A |
|---|---|---|
| `CLK_50M`, the core `pll`'s reference | V16 through the stage-2 gate | BF23 (`clk50`), never trimmed |
| `PLL_REFCLK`, `pll_vid` and `pll_vid_alt` | V16 from user mode | BF23 (`clk_br`) |
| `pll_pix` | V16, `IOPLL_X63_Y0_N0` | V16 alone, `IOPLL_X106_Y53_N346`; reconfigured per mode, V16 trimmed by the Si5332 |
| `pll_ddr`, `pll_audio` | V16 / `clk50` | BF23 |

Both pins are 50 MHz from one Si5332 VCO, so no N64 frequency changes. A V16 trim now reaches no N64 clock.

## SPEC section 3 against route A

- **3.1 holds.** The core PLL is exact from 50 MHz, at `IOPLL_X63_Y0_N91`, with no cascade; its reference is now BF23.
- **3.2 holds in structure.** VCLK is the core's own clock: VI scan-out and the AI DAC timer, so the field rate and the
  pitch. It is not something route A's pixel path provides. The pixel path is the scaler's output side, and its
  clock may not clock a core. VCLK stays on two fixed PLLs and `de25_clkmux` on `PLL_REFCLK`, which is BF23.
- **3.3 changed.** The `pll_pix` cascade (old T26) is refused. An exact NTSC VCLK by cascade is now `pll_up` on BF23:
  `63 1 20 17 1 55` gives 48.681818 MHz at 0 ppm. Both ends need IO96B sites, and the LPDDR4B holds N84, so it takes N0
  and N91. The core PLL then needs an HVIO site with 4 gated outputs. The framework would also have to generate a
  cascaded video PLL; it cascades only `de25_pll_core` today. T26 is rewritten on that basis.
- **Accuracy against the DE10 (owner's rule).** The a3139ec DE10 makes 48.680000 and 49.650000 MHz: -37.35 and
  -131.47 ppm from the console.
  - PAL here (-27.34 ppm) is closer.
  - NTSC here (+49.14 ppm) is 11.8 ppm further off, and no Integer-N PLL from 50 MHz does better.
  - MPAL on the NTSC PLL (+1149 ppm, 3.4) is far from T20's exact DE10 retune.
  
  Route A did not cause either gap, but they break the rule. SPEC section 8 item 2 now asks the owner to choose:
  T26, a third PLL for MPAL, or a stated exception.
- **3.5 changed.** The output is no longer a fixed 60.000 Hz: `vsync_adjust=1` and `2` exist on route A. Only the output
  side moves.
- **3.6 holds.** `N64_DE25.sdc` is unchanged. `de25_lw.sdc` groups every `emu` clock together, and this file keeps
  core and VCLK asynchronous to each other, and NTSC and PAL exclusive.

## Changed in this tree

- `N64_DE25.qsf`: PSX's route-A sites less `pll_up` (SPEC 5.5 table), `IOPLL_X63_Y0_N0` free; `MISTER_DE25_SI5332`.
- `de25/sdc_disposition`: `N64.sdc|ported as N64_DE25.sdc` (`port-check.py --pre` passes).
- `tb/de25/n64_elab.sh`: route A's seven shell files and `MISTER_DE25_SI5332`.
- `de25/core_mhz`, `vid_mhz`, `vid_alt_mhz`, `de25/rtl/pll.sv`, `pll2.sv` (comment only), `N64.sv`: unchanged.

## Board-run images T15 and G0b

Both were built on FW 8b290c9: MemTest `de25-memtest-n64ctl` 24e3fe7 (T15, five phases) and `de25-memtest-ddrlat`
1f28824 (G0b). Their shells predate route A: no pixel-clock page, no Si5332 block, and SHELL_CAPS without bits 7-8.
**Reuse them; do not rebuild.**

- **Loading.** U-Boot's SHELL_CAPS test (bits 0-4) applies only to the Menu at boot. Main v0.7.7 holds 1080p60 on a
  shell without the pixel-clock page.
- **Clocks.** Their core PLL takes V16. The route-A Menu runs V16 at nominal, and nothing in these shells trims it, so
  their clocks equal route A's (both pins come from one VCO).
  - After a latched Si5332 fault V16 may stay trimmed (up to ±2035 ppm) until the next route-A load. Power-cycle the
    board before the runs.
- **T15** measures the SDRAM_CLK phase window of N64's controller at `IOPLL_X63_Y0_N91`. Route A keeps that site and a
  50 MHz reference. NES carried its phase across route A unchanged and plays on the board. The first N64 build's STA
  (`sdramclk` paths) is the cross-check.
- **G0b** measures DDRAM and DDRAM2 latency in `clk_2x` cycles. The framework's LPDDR4B changes since 8b290c9 are
  fault-path changes: `drained`, status gated on lock, the dropout zero-fill and rresp. They leave the steady-state
  read path alone, and `clk_ddr` is the same 100 MHz.
- Rebuild only if a load fails under Main v0.7.7. That would mean the two MemTest branches on `de25-memtest-routea`
  plus route A's qsf sites, which is not done here.

## Checks after the sync (2026-12-18)

All of them pass. Images: `de25-tb-iv:diffutils` (iverilog 12, verilator), GHDL on the host, Intel's `altera_mf` from
`/mnt/source/scratch-n64-t04/intel/`. Logs: `/mnt/source/n64-sync-out/`.

| Check | Result |
|---|---|
| `n64_filelists`, `n64_vhdl_rules` (with `n64_copies`), `n64_ram_sites.py` | PASS |
| `n64_de10_same` (base `de25-n64-de10base`, left unchanged) | PASS, 223 checks, 69 allowlisted deltas |
| `n64_elab10` | PASS |
| `n64_elab` | FAILED after the sync (`de25_pclk` unknown); PASS after 7a8725b: p1, p1-ddr1, p2, p1-noapost |
| `n64_split`, `n64_apost`, `n64_errbits`, `n64_floor`, `n64_sdram` | PASS; the controls fail as they must |
| `n64_ioctl` (spi, de25-spi, fio), `n64_fio` (fio, hello, n64), `n64_ghdl_top` | PASS |
| `n64_small`, `n64_dcache` (236 runs), `n64_ram` (837,227 compares) | PASS, 0 mismatches |
| FW `tb/de25/static.sh` (9276 checks), `tb/de25/parity.sh` | PASS |
| `port-check.py --pre N64_DE25`, `lint-a5.sh --strict --allow-missing` | PASS; (H) and (P) are listed, not run (no baseline, no fit) |

These framework checks do not apply to this tree: `tb/offstate.sh` and `tb/static.sh` read `Template.*`, and
`tb/de25/top.sh` elaborates the Template's `emu`. `n64_filelists` and `n64_elab` stand in for them (SPEC section 0).

## Builds owed (ask first; at most two at once)

1. The DE10 compile, Quartus 17.0.2 (`theypsilon/quartus-lite-c5:17.0.2`), revision `N64`. Run it in a
   `git archive` export of this commit, so it cannot clash with the DE25 build's `output_files/`. Use
   `/mnt/source/de25-bench/G0b/de10-build.sh`'s slot pattern. It is the acceptance for T02, T25 and the
   VI_linefetch fix, and now also for the DE10 `sys/` moved to 89fc960.
2. `de25/tools/fetch-baseline.sh` (not Quartus), then T13a `de25/tools/build.sh --ipgen-only N64_DE25` in
   `/mnt/source/N64_MiSTer`.
3. T13b, the first DE25 build: `de25/tools/build.sh --detached N64_DE25`, then `--from reports`. Expect the HPS IO
   hash `DF9589F2…` at 0x6A374, 8 of 11 PLLs at the SPEC 5.5 sites, `lint-a5` (P, T, U) and `port-check --post`
   passing.

No tester needs a rebuild.
