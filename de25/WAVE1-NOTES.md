# Wave 1 notes

Deviations and findings of the wave-1 tasks, one dated section per task group.

## 2026-12-08 T01, T01b, T03 (sections written with T03's commit)

### T01 (5a33fec)
- Done as the spec says: `git rm -rq sys`, `git archive 8b290c9 sys de25 docs tb`, the five `.gitignore` lines.
  The archive did not touch `de25/SPEC.md`. `git ls-files 'de25/baseline*' 'de25/ip/*.ip'` is empty;
  `tb/de25/n64_filelists.sh` passes.
- The archive brings the Template's own `de25/files_de25.qip`, `de25/rtl/pll.sv` and `de25/rtl/ram_a5.{sv,vhd}`.
  They are the Template's, not N64's: T03 replaced the qip; T07 and T04 replace the other three.
- `de25/rtl/ram_a5.vhd` is skipped by `n64_vhdl_rules.sh` rule (a) by name for that reason.

### T01b (6d528fd)
- `n64_elab.sh` does not pass yet and cannot before T02 and T07: N64.sv still has the DE10 port list (17 ports
  the shell connects are missing) and the DE10 `pll` ports. It compiles the whole framework side, so the
  failures are exactly those. Its three arms (p1, p1-ddr1, p2) are untested past that. A DE25 `pll`, `pll2`
  and `pll_cfg_small` that the DE25 files do not define are stubbed from the DE10 headers and listed as STUBBED.
  The script needs `ghdl` on the host and Icarus 12 (`DE25_TB_IMAGE=de25-tb-iv:local`; that image has no verilator).
- `n64_de10_same.sh` is vacuous (notice, exit 0) until T02 creates `de25-n64-de10base`.
- `n64_vhdl_rules.sh` rule (b) checks the DE10 instance by name only in N64.sv; VHDL-side mappings of a new
  generic (n64top passing it down) are not checked.
- `chmod +x` on the new scripts only; the framework's scripts keep mode 644.

### T03
- `de25/files_de25.qip` lists 6 SV and 74 VHDL entries (the RAM form twice, once per library). `de25/rtl/n64_ram_a5.{sv,vhd}`, `Shiftreg_a5.vhd`,
  `cpu_mul_a5.vhd`, `RSP_divtable_a5.vhd`, `pll.sv` (N64's) and `pll2.sv` do not exist yet: lint needs
  `--allow-missing` until T04, T05, T06, T07a land. `rtl/N64_SNAC.v` and `rtl/pll_cfg_small.v` are not listed.
- Libraries: `mem` for the two FIFO entities `SyncFifoFallThrough` and `SyncFifoFallThroughMLAB` (the latter is
  used, `rtl/cpu.vhd:788`), the RAM entities in `mem` and `work`, `Shiftreg_a5` in `mem` only (it is only ever
  `mem.Shiftreg`, `rtl/RDP_pipeline.vhd:443, 446`), everything else in `work`. Unlisted: `SyncFifo`,
  `SyncRam`, `SyncRamDual`, `SyncRamDualNotPow2`, `SyncRamDualByteEnable` (no instance).
- `rtl/dpram.vhd` has a fourth entity `dpram_1clk` (no instance). It is in the census as a name only.
- Census, `python3 tb/de25/n64_ram_sites.py --table`: 46 sites. Differences from section 5.4:
  1. **`rtl/RSP.vhd:700` (`dpram_dif_be`, IMEM) is not "B read-only".** Port A writes and its `q_a` is read
     (`rtl/RSP.vhd:529, 531, 563`) while B reads. The "simple dual-port with byte enables" form of section 5.4
     does not give a read on the writing port. The script puts it in its own class `tdp_be` (mixed-width,
     one clock, byte enables, A reads and writes). T04 must build that form, not a simple dual-port one.
  2. `rtl/PI_DD.vhd` has 4 `tdp1c` instances (949, 958, 967, 976), not 2.
  3. Sites section 5.4 does not name, all inside its "one clock, B read-only" row: `rtl/PI.vhd:954`,
     `rtl/RDP.vhd:1063, 1091, 1160, 1183`, `rtl/RDRAMRegs.vhd:39`, `rtl/VI_videoout.vhd:379, 496`,
     `rtl/cpu_datacache.vhd:164` (the tag RAM, `dpram(9,22)`, one clock `clk93`).
  4. The sites of 5.4 were found where it says: I$ `cpu_instrcache.vhd:163`; RDP 800, 927, 1114, 1137;
     VI_videoout 355, 564 (`sdp2c`); `RSP.vhd:741` (`tdp1c`); `PIF.vhd:331, 1201`, `savemem.vhd:295`
     (`tdp1c_mw`); the data cache lanes `cpu_datacache.vhd:249` (`dcache`). 18 `RamMLAB`, 2 `Shiftreg`.
  - The 2-clock `sdp2c` sites are `clk2x`/`clk1x` (RDP), `clk2x`/`clk93` (I$) and `clk1x`/`clkvid` (VI line
    buffer 564); the last one is a third clock pair, which section 5.4 does not mention.
- `lint-a5.sh` was run in a scratch tree (its qsf stub made it fail on three project-file rules that belong to a
  later task): no rule (1), (2) or (3) error. It lists the five rule (1) sites section 5.4 names
  (`N64.sv:253, 254, 645`, `rtl/savestate_ui.sv:43`, `rtl/sdram.sv:117`) as core-file list entries.
  `lint-a5.sh` reads only Verilog list entries, so the VHDL list is checked by `n64_ram_sites.py` against
  `rtl/*.vhd` (every file listed, replaced or knowingly unlisted; library placement of five files).

## 2026-12-08 T17

- `de25/HOST.md` written from SPEC.md sections 4.5, 2.6, 2.7 and 4.3. Every line cited was re-read in this
  tree, in the upstream Main checkout or in the Buildroot documents; no cited line was found wrong.
- Added to the spec's H0-H10, from upstream Main's code (cited in the file):
  - the addresses and indices come from the core's `CONF_STR` (`N64.sv:296-300`), which the host reads;
  - the host sends the download size with the start frame (`user_io_set_download(1, size)`), because the core reads
    its ROM size from `ioctl_addr` at the end of the download (`N64.sv:605-609`, `sys/hps_io.sv:1299-1300`);
  - upstream Main clears the IPL and boot regions with `memset` before copying (`support/n64/n64.cpp:2456-2457`):
    through the aperture those are stores, which the write-combining mapping must also make visible (H2);
  - the order of steps for a cart load, a 64DD load, a save, a savestate load and cheats.
- The aperture reaches core addresses `0x1E00_0000` to `0x4000_0000` only (`docs/DE25.md:332-334`), so RDRAM at
  `0x3000_0000` is the one core window the aperture does not hold; HOST.md says so under H0/H1.
- Not decided here (stated in HOST.md as INFERRED): that H2's barrier is needed, and what the host sees when it
  reads the 64DD image back through the aperture while the scaler is busy.
- `upstream Main` is the checkout `/mnt/source/Main_MiSTer_master` as it was on 2026-12-08; HOST.md does not name that
  path's last commit message.

## 2026-12-08 T08 (clocks)

- Files: `de25/core_mhz`, `vid_mhz`, `vid_alt_mhz`, `rtl/pll.sv` (4 outputs, `por` on `CLK_50M`), `rtl/pll2.sv`,
  `N64_DE25.sdc`, `N64.sv` guards. All three `pll-search.py` results equal the spec (section 3.1, 3.2).
- `pll2` has two lock outputs, `locked_ntsc` and `locked_pal`, not one: both must reach `pll_unlocked`
  (a selected-only lock would hide a dead PAL PLL). `N64.sv` ORs them with `pll_locked` through 2 flops on `clk_1x`
  into `wire pll_unlocked`, which T25 connects to `n64top`.
- `pll2`'s `pal` input is `status[79]` through `pll2_pal`, assigned after `status` is declared (a port bit-select of
  an undeclared name is an implicit net). MPAL's `region == 2'b01` select waits for T20.
- `SDRAM_CLK` is not driven in the DE25 branch: PLL output 3 is the net `clk_sdram`, for T09's `de25_sdram_clk`.
- `N64_DE25.sdc` names `*|emu|pll_unlocked_sr[0]` and `*|emu|sdram_init_sr[0]` in false paths; the second register
  is T09's (the name is PSX's) and the first is this commit's. The datacache relay constraints (spec 5.4) are T05's
  and are not in the file yet. The file is not yet listed in any qip/qsf (T12/T13).
- `tb/de25/n64_elab.sh` (T01b's) now makes `$O/de25_stubs_n64.sv`: the framework's one-output `de25_pll_core` stub
  replaced by N64's four outputs, plus stubs for `de25_pll_vid`, `de25_pll_vid_alt` and `de25_clkmux`.
- Not run: ipgen (T13) and any timing report; the SDC is unexercised.

## 2026-12-08 T09

- `rtl/sdram.sv` under `MISTER_DE25`, as section 2.8 says and nothing more: `SDRAM_DQ` is a wire driven from
  `dq_out`/`dq_oe` (both write beats, same cycles as the DE10's register); `reg [3:0] state` at module scope; `init`
  through two flops `sdram_init_sr` on `clk` (`clk_1x`); `de25_sdram_clk sdramclk` drives a new `SDRAM_CLK` output
  from a new input `clk_sdram`, as PSX puts it inside its controller.
- Placement of the init synchroniser: inside `sdram`, because T09 owns `rtl/sdram.sv` and not `N64.sv`. Its
  register is `emu|sdram|sdram_init_sr[0]`. **`N64_DE25.sdc:17` (T08) names `*|emu|sdram_init_sr[0]`, which does
  not match it, and `-nowarn` hides that**: the line must become `{*|emu|sdram|sdram_init_sr[0]}`.
- `N64.sv`'s `sdram` instance uses `.*`, so the new ports connect by name: `clk_sdram` (T08's wire from
  `pll.outclk_3`) and `SDRAM_CLK` (the emu port). `N64.sv:194`'s `'Z` assignment to `SDRAM_CLK` and `SDRAM_DQ`
  must be under `ifndef MISTER_DE25` (T10, section 5.4), or `SDRAM_CLK` has two drivers on the DE25.
- `tb/de25/n64_sdram.sh` (Icarus 12, `DE25_TB_IMAGE=de25-tb-iv:local`; the host has no iverilog): the DE10 text and
  the DE25 text, each on its own chip model (`n64_sdram_model.sv`, from PSX's), 200,000 requests over the three
  channels (ch1 32-bit reads and writes with random byte enables, ch2 reads and writes, ch3 8-bit-lane reads and
  writes), both chips, every bank, refreshes, and one `init` pulse in the middle. Result: every pin (command,
  address, bank, DQM, CKE, DQ) and every output equal on every clock; 36,413 reads checked against a scoreboard, 0
  errors; 200,001 first column commands after ACTIVE, all exactly 2 clocks (tRCD), none sooner. The DE10 side's
  `init` is delayed 2 clocks in the bench, the synchroniser's delay. Planted faults caught: tRCD 1 (ACTIVE straight
  to RW1) and a missing second write beat.
- `n64_de10_same.sh` is still vacuous (no `de25-n64-de10base`). The same check was run by hand with base a3139ec on
  `rtl/sdram.sv` alone: token stream equal under both macro sets, different with `MISTER_DE25`; a planted
  unguarded edit fails it.
- `lint-a5.sh` was not run: no DE25 qsf yet (T12). The preprocessed DE25 text has no initial value inside an
  `always` block.

## 2026-12-08 G1

- `tb/de25/n64_floor.sh` + `tb/de25/n64_floor_tb.vhd`; result `de25/bench/g1-floor.md`. L_floor, RD to last word:
  26 `clk_2x` (208 ns) when the read issues between `clk_1x` edges, 27 (216 ns) when it issues on one; the same
  for 1, 2 and 4 words and for one-word gaps between beats. Section 2.4's INFERRED 24-26 is replaced by that.
- Beyond the spec's list: a second alignment case (a PI FIFO write delays the read by one `clk_2x`), beats one
  edge apart as well as back to back, and data checks. The RSP, RDP and VI are not instantiated: the bench
  drives their requests with their burst lengths and checks the words with RDP's fill logic (`RDP.vhd:773-795`).
- Finding for T11b and T21a: RDP-style fills lose words if the first word comes less than 3 `clk_2x` after RD
  (`rdram_granted` is high on 2 edges). No DE25 adapter may answer a read that fast, e.g. from a write buffer.
- The spec's floor of 15 `clk_1x` reads as 18 in the bench's count (CPU request edge to the edge that sees
  `mem_done`); the extra 3 are the request register, the count's last step and the `mem_done` register.
- `N64_FLOOR_REV=a3139ec` takes the four rtl files from that commit, for T25's equality check; it passes today.
  A planted change (memorymux floor 15 to 16) makes the table comparison fail.

## 2026-12-08 T02 (N64.sv on the new sys/)

- `N64.sv`'s port list is `` `include "sys/emu_ports.vh" ``. Every port a3139ec's list declared is still there; the
  include adds `LFB_FMT`, `LFB_BASE`, `LFB_WIDTH`, `LFB_HEIGHT`, `LFB_STRIDE` (inputs, unused by N64) and the DE25
  ports, and `HPS_BUS` is `[45:0]` (`[383:0]` with `MISTER_LW`). Every `hps_io` port `N64.sv` connects exists.
- **Deviation: the download-end value did change (R8), and `N64.sv` now corrects it.** Since Template 7768007,
  `hps_io` ends a download that carried no data word at the address the start frame set **plus 2** (it adds 2 at
  the end, where a3139ec's copied its running `addr`). Stock Main sends the cart, disk and IPL that way
  (`user_io_set_download(1, size)` then `user_io_set_download(0)`), so the cart's `romcopy_size` read size + 2.
  `rtl/PI.vhd:485, 702, 926` take it as the cart's end, so 2 bytes past the ROM would read as ROM. Downloads with
  data (PIF, GB ROM) end at the same value as before.
  - The fix, unguarded (it is T02's change, both boards): `ioctl_got_wr` is set by any `ioctl_wr` and cleared at a
    download's start; `ioctl_size = ioctl_got_wr ? ioctl_addr : ioctl_addr - 2` replaces `ioctl_addr` in the
    index 1, 3 and 5 end terms (`romcopy_size`, `cart_loaded`, `ddDisk_loaded`, `ddIpl_loaded`).
  - Bench `tb/de25/n64_ioctl.sh spi`: a3139ec's blocks behind a3139ec's `hps_io`, against this tree's behind the
    new one, both with a3139ec's `rtl/sdram.sv`; PIF (both slots), carts of 8, 12 and 64 MB, 4 KB, a rejected one
    and one with no size, the 64DD disk, IPL, index 5 with and without a size, a 32 KB GB ROM. Without the fix the
    trace differs at the first `ROMCOPY size=0800002`; with it all 9239 events are equal. The raw end values the
    bench prints show the +2 for every data-less download.
  - The SPI pace in the bench is 40-60 `clk_1x` cycles a word. At 8-14 the a3139ec text itself lost GB words: the
    first half-word overwrites `ramdownload_wraddr` while a write waits behind a refresh. That is the hazard T10's
    `ioctl_wait` hold closes on the DE25.
- `tb/de25/n64_elab10.sh`: the DE10 `sys_top.v` with `N64.sv` elaborates in Icarus (stubs for the Cyclone V
  atoms, the PLLs, `n64top`). Its warnings are the ones a3139ec's `N64.sv` gives in the same `sys/` (with the LFB
  inputs added so it elaborates at all) less the two `HPS_BUS` width warnings (49 against 46). Bench copies drop
  `N64.sv`'s `'{sd_lba}` / `'{sd_buff_din}` patterns and turn the SNAC block's procedural writes to nets into
  regs, both a3139ec constructs Icarus refuses and Quartus takes.
- **Base branch.** T08 committed guarded `N64.sv` edits before T02, so `de25-n64-de10base` is not a commit of
  `de25-n64`: it is 3cfe4fa, a commit on T01 (5a33fec) whose only change is `N64.sv` with T02's edits and nothing
  else. `n64_de10_same.sh` then checks T08's guards and T09's `rtl/sdram.sv` as well; it passes (6 checks).
- **Owed: the DE10 Quartus 17 compile** (T02's acceptance "compiles and meets timing with the same settings as
  a3139ec"). Not approved in this run; nothing was built.

## 2026-12-08 T04

- Done as section 5.4 says, with T03's correction: `RSP.vhd:700` (IMEM) needs port A's read too, so its form is
  `n64_a5_tdp_be` (two copies written by A, one read by each port), not a simple dual-port RAM. Forms, shape tables,
  bench and what is not kept: `de25/bench/t04-ram.md`.
- The dispatch is by explicit shape tables (`TDP`, `SDP`, `DCACHE`, `TDP_MW`, `TDP_BE`), not by a default branch: a
  shape in no table stops elaboration. `tb/de25/n64_ram.sh` checks every census site's class against them, which
  is the check T03's description gives `n64_ram_sites.py` (that script does not read the VHDL; the cross-check sits
  in T04's script so T03's file is not touched).
- `dpram_1clk` (no instance) is carried as `n64_a5_tdp` so the replaced file's entities are all present.
- `PI.vhd:954` writes 16 bits and reads 32: `n64_a5_sdp` gained a narrow-write branch (PSX's had wide writes only).
- Intel's models came from the Quartus 17.0.2 image's `eda/sim_lib` (the DE10's toolchain), into a scratch directory.
- Owed: Quartus Prime Pro inference of the three forms PSX's build did not prove (t04-ram.md "Owed"), at T13.
