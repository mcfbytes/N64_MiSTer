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

Its VCLK bullets (3.2, 3.3 and the accuracy one) are superseded by "VCLK after the owner's decision" at the end.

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
   VI_linefetch fix, the `RDP_pipeline` port maps (below), and now also for the DE10 `sys/` moved to 89fc960.
2. `de25/tools/fetch-baseline.sh` (not Quartus), then T13a `de25/tools/build.sh --ipgen-only N64_DE25` in
   `/mnt/source/N64_MiSTer`.
3. T13b, the first DE25 build: `de25/tools/build.sh --detached N64_DE25`, then `--from reports`. Expect the HPS IO
   hash `DF9589F2…` at 0x6A374, 8 of 11 PLLs at the SPEC 5.5 sites, `lint-a5` (P, T, U) and `port-check --post`
   passing.

No tester needs a rebuild.

## VCLK after the owner's decision (2026-12-18)

The owner's rule: VCLK as accurate as route A allows, extra PLLs if they help, never less accurate than the DE10.
Detail and the rejected options: SPEC 3.2-3.4, 5.5, 8 item 2, T26.

| Rate | DE25 now | Before | DE10 a3139ec | DE10 after T20 |
|---|---|---|---|---|
| NTSC | 48.681973 MHz, +3.18 ppm (cascade from `clk_1x`, `clk_93` to fit 3) | +49.14 | -37.35 | under 0.001 ppm |
| PAL | 49.655172 MHz, -27.34 ppm | -27.34 | -131.50 | under 0.001 ppm |
| MPAL | 48.627451 MHz, -17.91 ppm (third PLL) | +1100 on the NTSC PLL | none | under 0.001 ppm |

- **Not both of the owner's two options as named.** The `pll_up` cascade needs both free IO96B sites, which moves
  the 4-output core PLL and `SDRAM_CLK` to an HVIO site with three gated clocks where bank 6F reaches one gate.
  The cascade comes from the core PLL instead (FW 7c9ca80, `de25/vid_casc`), so the core PLL keeps its site,
  counters and SDRAM phase, and the HVIO site the NTSC PLL leaves takes the MPAL PLL.
- PLLs: 8 of 11 until T20 sets `N64_DE25_MPAL` (fit 2, below). `N91` core (upstream), `N0` NTSC (downstream),
  `X121_Y31` PAL, `X106_Y2` MPAL (reserved), `de25_clkmux4`.
- **std_logic generics** (found in the SNES port): Quartus Pro maps a Verilog value to a VHDL std_logic generic by
  position, so `1'b1` reached n64top's `use2Xclock` and `DE25_ERRBITS` as 'X'. Under `MISTER_DE25` both are `3`
  now ('1'), 79a99f4. No build had run with the bad values.

Checks (logs: `/mnt/source/n64-pll-out/bench/`, framework's `/mnt/source/n64-pll-out/fw/`), all PASS:

| Check | Result |
|---|---|
| `n64_filelists`, `n64_vhdl_rules`, `n64_copies`, `n64_ram_sites.py` | PASS |
| `n64_de10_same` (base `de25-n64-de10base`) | PASS, 223 checks, 69 allowlisted deltas (also after 79a99f4) |
| `n64_elab` (p1, p1-ddr1, p2, p1-noapost), `n64_elab10`, `n64_ghdl_top` | PASS |
| `n64_split`, `n64_apost`, `n64_errbits`, `n64_floor`, `n64_sdram`, `n64_ioctl`, `n64_fio`, `n64_small` | PASS |
| `n64_dcache`, `n64_ram` | PASS; `n64_ram` 837,227 compares, 0 errors |
| FW `static.sh` (9276 here; 10956 in the framework), `parity.sh`, `de10_same.sh` (framework, 404 checks) | PASS |
| `port-check.py --pre N64_DE25`, `lint-a5.sh --strict --allow-missing` | PASS; lint (U)'s three new errors fire on planted faults |
| `make-ip.sh` dry run with a logging `ip-deploy` stand-in | the parameters below; 8 refusal cases refused |

What ipgen will be asked (dry run): `de25_pll_core` 62.5 93.75 125 62.5@11500ps with `gui_enable_upstream_out_clk`;
`de25_pll_vid` on 93.75 MHz, M 229 N 7 C 63 (62.5 MHz, M 229 N 6 C 49 since fit 3), `gui_enable_permit_cal`; `de25_pll_vid_alt` 49.655172;
`de25_pll_vid_alt2` 48.627451; `de25_clkmux4` NUM_CLOCKS 4, glitch-free. The DE10 compile owed above (item 1) is
unchanged by this work: no DE10 text moved.

## Fit 1 (2026-12-18): Pro synthesis traps

Fit 1 stopped at Error 17821: `rtl/RDP_pipeline.vhd` mapped `unsigned(data_out(35 downto 27))` and
`unsigned(data_out)` as formals. Both Shiftregs now drive a whole `std_logic_vector` signal, converted by concurrent
assignments: the same hardware, so the change is unconditional, as the VI_linefetch fix was (item 1 above).

The sweep of N64's own VHDL and Verilog for the Pro traps found so far (scratch scripts and GHDL `--synth` per
entity; `sys/` is the framework's):

| Trap | Found |
|---|---|
| (a) sliced or converted formals | the two above only |
| (b) unequal widths in and/or/xor | none (Verilator `-Wall` on the Verilog, a width scan of the VHDL) |
| (c) case without others, choices incomplete | none in VHDL (GHDL analyses every file); `N64.sv` 973/979 lack `2'b11` in a clocked block, which holds the registers on both Quartus versions |
| (d) `output reg` driven by an instance | none |
| (e) nets used before declaration | 15 at module scope (`N64.sv`, `sdram.sv`), none in a generate block; Pro warns (16749) and resolves them, as in NES |
| (g) loops over 5000 iterations | none: the largest RAM is 2^12 words (GHDL elaboration of every RAM form's generics) |

Fit 1's three 16788 warnings in N64 files are fields never assigned upstream, the same on the DE10:
`rdram_writeMask`/`rdram_dataWrite` index 3 (PI only reads) and `videoout_request.lineInNext` in
`VI_videoout_async` (its initial value 0). To check in fit 2's report: no latch on `color_1_A`
(`RDP_BlendColor.vhd:72`, choices 0-3 complete with `others => null`); GHDL infers one.

## Fit 2 (2026-12-18): the MPAL PLL waits for T20

Synthesis passed (214 RAM blocks, 82 DSPs). The plan stage failed, Error 19252: with the select
`{0, status[79]}` the selector's MPAL input was removed, leaving `pll_vid_alt2`'s output unused. The PLL is now
built only with `N64_DE25_MPAL`; its qsf macro and site lines are commented until T20. The IP files, `vid_alt2_mhz`
and the 4-input selector stay, so lint (U) holds. `n64_elab` arm `p1-mpal` elaborates the T20 form. Fit 2's latch
table has 31 entries, all `errorCode` (upstream's set/reset latches); none for `color_1_A`.

## Fit 3 (2026-12-18): fits, clk_2x setup fails

44,280 ALMs (95%), 212 RAM blocks, 82 DSPs, 8 PLLs. The three N64 16788s are proven unused and allowed (8c592fe).
Setup on clk_2x fails by -0.626 ns (TNS -4.588, slow fix4a 0C), on 8 paths only: each `gcache[i]` relay's
`n64rl_t93` (clk_93) to `n64rl_ps` (clk_2x), the T05 phase detector (de25/bench/t05-dcache.md, "Hold at the
aligned edge ... not looked at until the first fit"). The DE10 has no such path (its RAM is mixed-clock).

- The window is setup 2.667 ns (21.33 to 24 ns) and hold 0 (the aligned edge), both real: the detector must see
  the 21.33 ns toggle at 24 ns and not the 32 ns one at 32 ns. Every transfer with clk_93 carries 0.740 ns of
  clock uncertainty (clk_93 to clk_93 too); every other core-PLL pair carries 0.060, and SNES's at most 0.070.
  The fitter's hold fix (3 LUTs, 0.93 ns at the fast corner) is 2.06 ns at the slow corner, over the 1.69 ns
  setup leaves. No seed closes that.
- Likely cause, not proven: clk_93 is the cascade's upstream output (`de25/vid_casc` S=1). The NTSC PLL could
  take clk_1x (62.5 MHz: N 6, M 229, C 49) or clk_2x as its reference at the same +3.18 ppm.
- Options, none taken: the cascade from clk_1x, after a fit shows where the 0.740 ns goes (it would then sit on
  clk_1x's crossings and SDRAM paths); or a detector that samples clk_93 on clk_1x (a window of 5.333 ns),
  which needs a clock port the `_a5` entity cannot add without a shared-file edit. No SDC exception: the path is
  a real single-cycle path.
- Taken (owner, 2026-12-18): the cascade from `clk_1x`, `de25/vid_casc` `0 229 6 49` (`pll-search.py --ref 62.5`:
  48.681973 MHz, +3.18 ppm). Fit 4 shows whether the 0.740 ns follows the reference.

## Debug status word (2026-12-18)

Board run of fit 4: black picture, no error bits, FPS 00. The shell reads calibrated, released, RUN set, so the start
stalls in the core. `N64_DE25_DBGSTAT` (commented in the qsf, never in a release) puts a live word on the error
overlay: forced on, never cleared by reset, eight hex digits, leftmost = bits 31:28.

| Digit (from left) | Bits | Field |
|---|---|---|
| 1 | 31:28 | count of savestates' `rdram_done` acks, mod 16 (moves while the reset or load pass runs) |
| 2 | 27 | `dds_busy` (the split's master side) |
| 2 | 26 | shell `RESET` |
| 2 | 25 | all PLLs locked |
| 2 | 24 | `cart_loaded` |
| 3-4 | 23:16 | savestates `RAMAddrNext[20:13]` (copy and clear progress: 0x00 to about 0x81) |
| 5 | 15 | `dda_busy` (port A as the split sees it: the posted-write FIFO full, or a read held) |
| 5 | 14:12 | DDR3Mux state: 0 IDLE, 1 WAITREAD, 2 READAGAIN, 3 WAITSLOW, 4 RSPFIFO |
| 6 | 11 | 0 |
| 6 | 10 | `DDRAM_BUSY` |
| 6 | 9 | `DDRAM2_BUSY` |
| 6 | 8 | `sdrammux_idle` |
| 7 | 7 | n64top `reset` (`reset_or`) |
| 7 | 6 | `romcopy_active` |
| 7 | 5 | `savestate_pause` |
| 7-8 | 4:0 | savestates state (bit 4 is digit 7's lowest bit): 0 IDLE, 1 ROMCOPY_REQUEST, 2 ROMCOPY_READ, 3 SOFTRESET_START, 4 WAITPAUSE, 5 WAITIDLE, 6 SAVE_WAITSETTLE, 7 SAVESIZEAMOUNT, 8 LOAD_WAITSETTLE, 9 LOAD_HEADERAMOUNTCHECK, 10 LOADMEMORY_NEXT, 11 LOADMEMORY_READ, 12 LOADMEMORY_WRITE_RDRAM, 13 LOADMEMORY_WRITE_NEXT, 14 RESETTING, 15 INITRAMSIZE1, 16 INITRAMSIZE2 |

A healthy start ends in state 0 with `savestate_pause` 0. Take two screenshots a few seconds apart: a state that holds
with digits 1 and 3-4 frozen is the wait that never ends.

The OSD's Error Overlay and FPS Overlay options (both under Video & Audio) pick the view; the overlay is always on:

| Error Overlay | FPS Overlay | Shows |
|---|---|---|
| Off | Off | the status word above |
| On | Off | the CPU PC, live, sampled every 2^20 clk_1x cycles (16.8 ms) |
| Off | On | the EPC of the first error exception (codes 4, 5, 9, A, C), 0 until one happens |
| On | On | sixteen words in turn, 0.27 s each (4.3 s a cycle), told apart by their first digit (below) |

The On/On rotation. `T1..hhhh` and `T0..hhhh` are the high and low 16 bits of one 32-bit value. SDRAM words are
raw, as `devmem` reads the DDR fastload area: cart byte 0 should read 0x40123780 (devmem 0xB200_0000), byte 0x40 as
devmem 0xB200_0040.

| First digit | Word |
|---|---|
| `9` | VI_ORIGIN (digits 3-8) |
| `C` | the first error exception's code (digits 2-3) and VI_CTRL bits 9:0 (digits 6-8) |
| `E` | the first unmapped memorymux address, bits 31:4 (append a 0) |
| `D` | the first out-of-range DDR3Mux request: client (digit 2), address bits 27:4 (digits 3-8, append a 0) |
| `A1`, `A0` | the first PI read of cart byte 0 from SDRAM (0x1000000) |
| `B1`, `B0` | the first PI read of cart byte 0x40 (SDRAM 0x1000040) |
| `71`, `70` | the ROM copy's first word written to SDRAM 0x1000000 (from DDR) |
| `6` | PI's SDRAM reads, counted (28 bits) |
| `51`, `50` | the XOR of every word PI read from SDRAM |
| `4` | the ROM copy's DDR words, counted (two SDRAM words each; SM64's 8 MiB gives 0x100000) |
| `3` | flags: digit 2 PI read byte 0, digit 3 PI read byte 0x40, digit 4 the ROM copy wrote (1 = seen) |
| `2` | a free-running clk_1x count (the overlay is live) |

None of the first-event latches is ever cleared: they hold the first event since the core was loaded.

## SDRAM write precharge (2026-12-19)

Board run of fb70170: PI's first read of cart byte 0 returned 0x0DFF3780 for 0x40123780. The low half (the first
write beat) was right and the high half (the second) wrong; the ROM copy wrote 0x4012 correctly, and the copy's DDR
side was complete (0x100000 words).

Cause, structural: `rtl/sdram.sv` writes 32 bits as two single WRITEs to one bank, the first with A10, so it starts
the bank's auto precharge, and the second lands one clock later inside it. The datasheet forbids a READ or WRITE to
a bank between a command with auto precharge and the next ACTIVE. The DE10's 3.3 V modules take the second beat
anyway; the DE25's IS42VM16320G does not. The phase (11500 ps, tap 0x17 of the swept window) is not involved: a
whole beat is lost, not bits at a window edge.

Fix, `MISTER_DE25` only: no A10 on the first beat; A10 on the second, as before; then `STATE_IDLE_3` instead of
`STATE_IDLE_2`, so REFRESH comes 3 and ACTIVE 4 clocks after the precharging WRITE. A write's `ch*_ready` is
unchanged; only the controller's next command waits one clock more after a write. ch2's writes already carried no
A10 on the first beat (A10 = rnw).

`tb/de25/n64_sdram.sh` now checks B against the model and the precharge rules instead of lockstep with the DE10 text
(which shows about 54,000 writes into its own precharge in a 200,000-request run), with three planted faults: tRCD 1,
the missing second beat, and each half of this fix reverted.

## T20 upstream sync (2026-12-19)

`origin/main` (adbf9b5, c386c40, eb5554a, 5725381) merged into `de25-n64` and into `de25-n64-de10base`, with no
conflicts. The DE10 text is upstream's. The DE25 side:
- `pll2_region` is `status[80:79]`.
- `N64_DE25.qsf` sets `N64_DE25_MPAL` and the MPAL PLL's site `IOPLL_X106_Y2_N346`.
- `N64_DE25.sdc` names the MPAL clock literally again.
- `n64_elab`'s release arms carry `N64_DE25_MPAL`; `p1-nompal` elaborates pll2's fallback.
- `n64_vhdl_rules` and `n64_elab10` now take upstream 5725381 as their base, not a3139ec, so upstream's own
  `REGION` ports are not read as DE25 additions.
- H8 is retired: c386c40 decodes `ioctl_index[7:6]`.

| Check | Result |
|---|---|
| `n64_vhdl_rules` (base 5725381), `n64_de10_same` (base `de25-n64-de10base` after the merge) | PASS; 19 additions; 225 checks, 69 allowlisted deltas |
| `n64_elab` (p1 p1-ddr1 p2 p1-noapost p1-nompal p1-dbg p1-ddr1-dbg), `n64_elab10` (base 5725381) | PASS; elab10 152 warnings, each also upstream's |
| `n64_filelists`, `n64_copies`, `n64_errbits`, `n64_ghdl_top`, `n64_ioctl`, `n64_fio`, `n64_sdram` | PASS |
| `n64_apost`, `n64_dcache`, `n64_floor`, `n64_ram`, `n64_small`, `n64_split` | PASS |
| `port-check.py --pre N64_DE25`, `lint-a5.sh --strict --allow-missing` | PASS, 0 findings; PASS (30 listed) |

`de25/tools/fwdref16788.allow` is unchanged: none of its five nets is in a file upstream changed except `n64top.vhd`,
whose two entries (`rdram_dataWrite[3]`, `rdram_writeMask[3]`) the merge does not touch. The build's reports step is the check.

## The memory test builds (2026-12-22)

- **Framework.** Now `de25-framework-ddr` 254863e: the diff `7c9ca80..254863e -- sys de25 docs tb`. Every framework
  path equals 254863e except the port's nine changed files, whose changes are kept.
- **Build A** (`N64_DE25_MEMTEST`): RDRAM through the low-latency port (`MISTER_DE25_DDRAM2_LL`, `_FAST`, `_AP`), its
  clock at 266.67 MHz and the memory at 1333.33 MHz. The core's waits are unchanged. The OSD's main page names the build.
- **Port A keeps `ddr_axi4`.** It carries posted writes, 64DD data and savestates; no game-speed read waits on it, and
  `MISTER_DE25_DDRAM_LL` costs an estimated 600 to 750 ALMs.
- **Build B** (`N64_DE25_CONSOLEWAITS` as well): A, plus a minimum time for each kind of CPU read of RDRAM, set to land
  on a console's figures. `de25/bench/memtime.md` has the figures, the sources and the unknowns.
