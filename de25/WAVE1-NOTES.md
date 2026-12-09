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

## 2026-12-08 T10 (N64.sv DE25 guards)

- All under `MISTER_DE25`, the DE10 text under `ifndef`/`else`:
  - `CONF_STR` field 1 is ``"N64;", `SYS_LW_CAPS "SS3C000000:1000000;"``; the DE25 string (with `MISTER_LW`) reads
    `N64;AXI:40000:80000:LW,SS3C000000:1000000;...`. `C,Cheats;`, `O[103],Cheats Enabled,Yes,No;` and the `-;`
    after them are dropped, so the menu has one separator, not two, where the cheat block was. The DE10 string is
    a3139ec's, byte for byte (Icarus print of both).
  - `hps_io` takes `.CONF_STR_BRAM(1)`; the DE10 instance line is kept.
  - `ioctl_wait`: cleared only by `ramdownload_ready`, so it is held from the GB write request until SDRAM channel 2
    has served it. The clear comes before the set in the block (a set in the same cycle would win), and outside
    `cartGB_download`, so a download that ends cannot leave it high.
  - `osd_block`'s `integer timeout = 0` and `rtl/savestate_ui.sv`'s `reg alt = 0` at module scope, same names.
  - `N64.sv`'s `'Z` assignment to the SDRAM pins (T09's note: `SDRAM_CLK` had two drivers) is DE10 only.
  - SNAC: `USER_OUT = '1`; `N64_SNAC` and the SNAC `always` block are not built. The SNAC nets `n64top` connects are
    declared before its instance (they were forward references, implicit 1-bit nets). The inputs are tied to "no pad":
    `toPIF_timeout` = 1 and `toPad_ready` = 1, so `rtl/PIF.vhd:889-891` aborts the exchange at once as for an absent
    pad. With them at 0 (idle), a pad set to SNAC would hang the PIF in `EXTCOMM_SEND`, which has no timeout of its
    own. `toPIF_ena` = 0, `toPIF_data` = 0. The `CONF_STR` keeps the SNAC entries.
  - Forward references: after the SNAC nets, Icarus `-Wimplicit` finds none in the DE25 text (all three arms of
    `n64_elab.sh` pass, see below). The DE10 text's own (reconfig_*, SNAC nets) are unchanged.
- **GB ROM bench (`tb/de25/n64_ioctl.sh fio`).** The player is modelled on `sys/lw_lane.sv`'s `lw_link_seq` at
  GAP 5: a strobe, then 5 consecutive cycles with `ioctl_wait` low counted from the strobe's own cycle, then NEXT and
  STB, so strobes are 7 cycles apart when nothing waits. SDRAM channel 1 takes random reads and writes back to back
  (0-7 idle cycles between). Result: the `MISTER_DE25` text 0 of 16384 words lost or wrong; the DE10 text, as a
  control, 1176 lost and 333 wrong. The loss mechanism: the next word's first half-word rewrites
  `ramdownload_wraddr` and the low half of `ramdownload_wrdata` while the previous request still waits in channel 2,
  which the DE10 wait (one cycle) does not stop.
  - A first bench version saw `ioctl_wait` 2 cycles late and still lost words with the hold: the first half-word
    after a request does not raise the wait, so a player 2 cycles late could strobe it. The real sequencer reads the
    wait in the cycle it is driven (`io_wait` is `HPS_BUS[37]`, `ioctl_wait` itself), and its GAP window covers the
    cycle `ioctl_wait` rises (`ioctl_wr` 2 cycles after the strobe, the wait 1 after that); the framework's "raise
    within GAP - 3 cycles of `ioctl_wr`" rule holds with 1 cycle. A player that samples later than that would need
    the hold to start at the first half-word.
  - `spi` and `de25-spi` arms: the MISTER_DE25 text gives a3139ec's 9239-event trace at SPI pace too.
- `lint-a5.sh --strict`, run in a scratch copy with an `N64_DE25.qsf` stub holding section 4.2's phase-1 macros: no
  rule (1), (2) or (3) finding in `N64.sv`, `rtl/savestate_ui.sv` or `rtl/sdram.sv`. The same run on the pre-T10
  files reports `rtl/savestate_ui.sv:43` and `N64.sv:534` as rule (1) errors. The run fails only on (H), (W) and (S),
  which need the project file (T12).
- `n64_de10_same.sh` passes, 9 checks (`N64.sv`, `rtl/savestate_ui.sv`, `rtl/sdram.sv`). `n64_elab10.sh` (DE10)
  still passes.
- **`tb/de25/n64_elab.sh` does not pass as committed**, for a reason outside T10: Icarus cannot elaborate
  `N64.sv`'s `.sd_lba('{sd_lba})` and `.sd_buff_din('{sd_buff_din})` (a3139ec's text, "assignment patterns using old
  method"). Run from a scratch copy whose only change is a bench copy of `N64.sv` without those two connections, all
  three arms (p1, p1-ddr1, p2) pass, with no implicit net. The fix belongs in `n64_elab.sh` (T01b/T08), as
  `n64_elab10.sh` does it; not made here because the file is not T10's. Quartus Prime Pro's view of those patterns
  is seen at T13.

## 2026-12-08 T06, T07a

### T06 small replacements
- Files: `de25/rtl/Shiftreg_a5.vhd`, `cpu_mul_a5.vhd`, `RSP_divtable_a5.vhd`; `tb/de25/n64_copies.sh`,
  `tb/de25/n64_small.sh` (+ `n64_small_tb.sv`, `n64_small_tb.sv.in`). All three VHDL files analyse in GHDL `--std=08`
  (`Shiftreg_a5` into library `mem`, as `files_de25.qip` has it).
- `Shiftreg_a5`: a DEPTH-stage register chain with enable, cleared at power-up, one body for both `USE_BRAM`
  values (`USE_BRAM` is accepted and unused). The spec says "inferred"; whether Quartus Pro maps a 64x1 or a 8x36
  chain to registers or to RAM is UNMEASURED and shows at T13. The core's two sites are 7x26 and 8x36 bits.
- `cpu_mul_a5`: 65x65 signed multiply, operands extended by `sign and bit63`, low 128 bits registered once.
- `RSP_divtable_a5`: the original with `"M10K"` changed to `"M20K"`; `n64_copies.sh` enforces exactly that
  (`n64_vhdl_rules.sh` rule (c) runs it).
- **Deviation, the reference model.** The spec asks for a bench against Intel's model of `altera_mult_add`.
  `altera_mf.v` has no `altera_mult_add` module (the IP is a wrapper generated at ipgen time and its simulation
  model is not in the Quartus install either) and `altera_mf.vhd` has no `altmult_add` entity. The bench uses
  `altmult_add` from `altera_mf.v`, the legacy model of the same component, with the original's parameters
  (64x64, signs on ports `signa`/`signb`, inputs and sign unregistered, `output_register CLOCK0`). Its family
  must be one that accepts it: "Cyclone V" does, with `port_addnsub1/3 PORT_UNUSED` set. That `altera_mult_add`
  with `latency => 1` registers the output once is read from the original's parameters; it is not proved against
  `altera_mult_add` itself. The bench also checks that neither output changes before the clock edge.
- **Method.** `n64_small.sh` translates the DE25 VHDL to Verilog with `ghdl --synth --out=verilog`, then runs
  iverilog (host or `DE25_TB_IMAGE`) beside Intel's models. Shiftreg: 8 configurations (both `USE_BRAM`, DEPTH 1..64,
  BITS 1..36, the two core sites), 20000 cycles each with random enable, compared at every clock. Multiplier: 512
  corner pairs per sign value plus `N64_MUL_PAIRS` (default 10^6) random pairs with mixed magnitudes, `sign`
  random per pair. Both benches were checked to fail on a planted fault (sign semantics changed; enable forced on).
- `n64_small.sh` takes about 9 minutes for 10^6 pairs: iverilog evaluates the 64x64 model slowly. `N64_MUL_PAIRS`
  lowers it.
- Intel's `altera_mf.v` was taken from `/mnt/source/scratch-n64-t04/intel/` (T04's copy); it is not committed.

### T07a sign-loss audit
- Full list in `de25/bench/t07-vhdl.md`. **For Opus review**: my verdicts, nothing in `rtl/` changed.
- The grep returns 17 lines, as the spec says. 2 are not integer sites, 1 can be negative, the rest cannot.
- **The one real site is `rtl/VI_linefetch.vhd:191`**: `to_unsigned(VI_ORIGIN + ram_offset, 28)` with `ram_offset`
  signed and set to `-lineWidth - prefetch` at frame start (`:164`), so a `VI_ORIGIN` below that gives a negative
  integer. Proposed fix (identical to a two's-complement wrap, not applied):
  `unsigned(to_signed(<same sum>, rdram_address'length))`. What Quartus 17 does with the negative value is INFERRED.
- Beyond the grep: `VI_filter.vhd:188` has a type range that allows negatives, the value cannot (argument in
  the file); the FPU exponent sites are guarded by earlier branches.
- **Deviation:** the spec says "fix those that can be negative". I did not edit the shared file, because the task
  asked for verdicts flagged for review and the edit is a DE10 behaviour question (`n64_de10_same.sh` reads Verilog
  only). One line, to be applied with the review.

## 2026-12-08 T05

- The relay as section 5.4 describes it, in `dpram`'s `DCACHE` branch (`de25/rtl/n64_ram_a5.vhd`, generate
  `gDcache`), names prefixed `n64rl_`. Design, crossings, bench and results: `de25/bench/t05-dcache.md`.
- Obligation 2 failed: the CPU reads a word at the very `clk93` edge the relay writes it (margin 0, 23496 of
  425648 used reads; `FASTRAM` 1 at every L). The word was always in `n64rl_x`, so the spec's step 3 applies:
  forwarding from `n64rl_xd` to `q_b` through `n64rl_fd`/`n64rl_fs`, under the same 8.000 ns exception. The
  `cpu_datacache` fallback is not used.
- Obligation 1 is checked as: all outputs equal on every edge, `read_data` equal on every used read, and every
  other `read_data` difference inside a relay window. A literal compare of `q_b` on every edge cannot pass, since
  the DE10 RAM has a fill's word before the relay writes it.
- The relay RAM is `n64_a5_tdp` (T04's SV form) on `clock_b`. GHDL cannot read SV, so the bench uses a VHDL model
  of it, `tb/de25/n64_a5_tdp_model.vhd`; T04's bench is what ties the SV module to Intel's model.
- The relay's sim-only log and assertions (package `n64_ram_a5_sim`, processes `simA`/`simB`) sit in the RTL file
  under `translate_off`: GHDL 5.0.1 here fails on VHDL-2008 external names, so the bench reads them via a shared
  protected variable.
- SDC: one `set_max_delay 8.000` from `n64rl_xa`/`n64rl_xd`/`n64rl_xt` to clk_93, a critical warning when the
  registers or the clock are missing or the count is not 152. `n64rl_t93 -> n64rl_ps` has no exception.
- `de25/bench/t04-ram.md`'s `DCACHE` row now points to T05.
- Owed at T13: M20K inference, the 152-register match, the timing report lines (t05-dcache.md "Owed").

## 2026-12-08 T12, T07b

### T12 (aaf336f)
- `N64_DE25.qpf` and `.qsf` from PSX's, with the section 4.2 phase-1 macros (`MISTER_OCRAM_FIO_GAP=5` included),
  `MISTER_DE25_DDRAM2` with `de25_emif_b.ip` and `de25_lp4b_pins.tcl`, the section 5.5 PLL sites, and the phase-2
  macros and fit levers 2, 5-8 as commented lines. No `_DDRAM2_FB` or `_CASC` (spec 2.2, 3.1).
- `N64_DE25.sdc` is listed in the qsf after both qips (T08 left it unlisted), not in `files_de25.qip`, which T03 owns.
- The root `.gitignore` already had the five section 5.5 lines (T01). `de25/ip/*.ip` and `baseline_hps.tcl` are
  generated and ignored; `lint-a5.sh --strict --allow-missing` passes ((S), (W) and the macros read), but (H)'s
  baseline check and (P) are skipped until `fetch-baseline.sh` and a fit.
- Lever 5 (n64top generics) and 7 (`N64_DE25_NO_APOST`) name things T11b and T25 create; the macro line only
  comments them out.

### T07b
- `tb/de25/n64_ghdl_top.sh`: GHDL 5.0.1, `--std=08 -frelaxed -fsynopsys`, 74 VHDL files in `files_de25.qip`'s order and
  libraries (`mem`, `work`), `n64top` elaborated (0 unbound-component messages).
- GHDL cannot read `n64_ram_a5.sv`: `n64_a5_tdp` is the bench model; the other four forms are port-only stub entities
  generated from `n64_ram_a5.vhd`'s component declarations (so port and generic maps are checked, behaviour is not).
- **GHDL-only error, workaround in the bench:** `rtl/VI_videoout.vhd:625, 626, 646, 647` pass `to_integer(overlay_xpos)`
  to `VI_overlay`'s `integer range 0 to 2047 / 1023` ports; GHDL reports "bounds or direction of actual don't match"
  at elaboration (the values fit: 10-bit unsigned). Quartus accepts it. The bench analyses a copy of
  `VI_overlay.vhd` with the two port subtypes widened to `integer`; the source is untouched. Fixing it in the source
  (an intermediate signal of the port's subtype) is DE10-neutral but touches shared VHDL: owner's call.

## 2026-12-08 T25 (DE25 error bits 29-31)

- Generic `DE25_ERRBITS` (default `'0'`) on `n64top` and `DDR3Mux`; set to `'1'` only in `N64.sv`'s `MISTER_DE25`
  instance, which also connects T08's `pll_unlocked` to `n64top`'s new input `pll_unlocked` (default `'0'`). New
  `DDR3Mux` outputs `error_VIFB` (bit 29) and `error_RDPFIFO` (bit 30, colour or Z), clk_2x registered one-clock
  pulses into the existing set-and-hold latches, as `error_fifo` already feeds bit 17. At `'0'`, bits 29-31 are
  a3139ec's `"000"` and the three `Full` outputs drive nothing.
- **Deviation: the overflow test is exact, not `Full and Wr`.** `SyncFifoFallThrough`'s registered `Full` stays
  high one clock after a read from full (`Full <= ... or full_wire`), so `Full and Wr` also flags a write the FIFO
  accepts. `DDR3Mux` rebuilds the FIFO's internal "full now" from `Full`, the previous clock's value and the
  previous `Rd` (signals `*_fq`, `*_rq`, `*_fx` in generate `gErrbits`); the FIFO file is unchanged. In the random
  bench `Full and Wr` would have flagged 7-3689 accepted writes per FIFO and seed; the exact form flags none.
- `tb/de25/n64_errbits.sh` (GHDL, about 40 s):
  1. `n64_errbits_lockstep.vhd` stands in for `DDR3Mux`: the a3139ec text (from git), the tree's text at the
     generic's default and at `'1'`, same inputs, every output compared on both clk_2x edges. G1's
     `n64_floor_tb.vhd` runs through it unchanged (4032 runs; its tables still equal `g1-floor.md`), and so does
     `n64_errbits_tb.vhd`: random traffic on all 9 clients (reads to 336 words, writes), the RSP, PI, RDP, Z and VI
     FIFOs, random `slow_in`, a DDR model with random latency and BUSY stretches up to 4000 clocks. About 800000
     compares per seed, 0 mismatches.
  2. `n64_errbits_tb.vhd` rebuilds each FIFO's occupancy from the writes it drives and the pops seen on the DDR port,
     and checks bits 29/30 on every clock against it; written + lost = pushed per FIFO, by unique data tags.
     Seeds 1-3: 41439-51403 bit-29 and 55279-57221 bit-30 pulses, each equal to the lost writes.
  3. `n64_errbits_top_tb.vhd`: `n64top.vhd`'s error-code block, cut out as text by the script, at both generic
     values: bits 29/30 set on a pulse and held, cleared by reset; bit 31 set while `pll_unlocked` is high, also
     through a reset; bits 29-31 0 at the default; bits 0-28 equal under random events.
  Planted faults that fail it: `Full and Wr` (random), a bit driven at the default (random), a VI write byte enable
  changed (random), a read-grant pulse shortened at the default (G1 and random), bits 29/30 swapped in `n64top`.
- `n64_vhdl_rules.sh` passes (5 additions checked; it fails when `pll_unlocked` loses its default).
  `n64_de10_same.sh` passes. T07b's `n64_ghdl_top.sh` passes; its `n64top` also elaborates and runs 200 ns with
  `-gDE25_ERRBITS='1'`. `n64_elab10.sh` passes.
- `tb/de25/n64_elab.sh` (T01b's file) changed: its `n64top` stub took fixed parameters and now reads the entity's
  generics, or `.DE25_ERRBITS` would not elaborate. The script still fails at HEAD on `N64.sv`'s `'{sd_lba}`
  patterns (T10's note); from a scratch copy without those two lines, p1, p1-ddr1 and p2 pass with T25.
- `README.md`: bits 29-31 in the error list, marked DE25 only.
- Not run: the DE10 Quartus compile with these edits (T20), board (B1, B9, B10).

## 2026-12-08 T18 (FIO and OSD over OCRAM, simulation)

- Files: `tb/de25/n64_fio.sh`, `tb/de25/n64_fio_tb.sv`. No RTL changed. Run with `DE25_TB_IMAGE=de25-tb-iv:local`
  (the host has no iverilog); about 7 minutes, most of it the `hello` arm. All at clk_1x 62.5 MHz (`de25/core_mhz`).
- Arm `fio`: `tb/fio_tb.sv` (run.sh arm D) at GAP 5, WIDE 1, seeds 1-3, plain and with the crossing models: all pass
  (51 and 49 checks). F2's "wait raised GAP - 3 cycles after `ioctl_wr`" case is the rule N64's GB block must meet:
  its wait rises 1 cycle after `ioctl_wr`, 2 at GAP 5 is allowed. As in run.sh, built without `MISTER_OCRAM_FIO`
  (the bench pairs the player with the LW lane, `link_on_two_players`).
- Arm `hello`: `tb/ocram_tb.sv` compiled with section 4.2's link-side phase-1 macros (`MISTER_DE25 MISTER_LW
  MISTER_LW_PAD MISTER_OCRAM MISTER_OCRAM_OSD MISTER_OCRAM_FIO MISTER_OCRAM_FIO_GAP=5`), seeds 1-3, plain and
  crossing models: 423 checks pass each, its OSD cases (osd over the ring equal to osd over SPI, byte for byte) and its
  download cases included. The script also checks the hello's words against literals: C_CAPS `0x0000000E` (rings 1,
  2, 3; no removal bit), C_RING[1] `0x29680400`, C_K[8] `0x00100100` (16 rows, 256 bytes), C_K[9] `0x00020005`
  (select mask 0x0002, gap 5). The host Main gates its ring-1 frames on these.
- Arm `n64`: N64.sv's download blocks (DE25 text, extracted as `n64_ioctl.sh` does) behind `hps_io` with the phase-1
  macros and `CONF_STR_BRAM(1)`, DE25 `rtl/sdram.sv`, SDRAM channel 1 busy. Fed by `hps_ocram_fplay` (GAP 5) through
  `lw_link` as `sys_top_de25.sv` wires it (`l_wait` = `io_wait`), and, in a second run, by SPI-paced link words.
  Downloads: PIF ROM index 0 and `0x40`, eleven sized start/end frames (cart, disk, IPL, index 5, with and without a
  size, the 0xF00 cart), GB ROM 32 KiB. Result: both carriers lose no word (GB 0 of 16384, PIF 0 of 1024 against
  the source), no player strobe while `ioctl_wait` is up, and the event trace (9239 lines, the same count as T10's
  a3139ec trace), the end `ioctl_addr` values, the GB SDRAM image and the PIF RAM image are equal between SPI and
  the mailbox. Control: the DE10 text at the player's pace loses 1206 and corrupts 296 GB words.
- **Deviation.** In arm `n64` the player is fed by an ideal ring source (as `fio_tb` feeds it), not by the walker
  over a modelled OCRAM: the core sits behind the player only, and the walker's side is what arm `hello` covers with
  `ocram_tb`'s own core model. Putting N64's block into `ocram_tb` would mean editing a framework bench.
- Icarus warnings, harmless here: `ioctl_index` is 8 bits in `N64.sv` and 16 in `hps_io` (a3139ec's text); the
  bench's `CONF_STR` "N64;;" is shorter than `confstr_rom`'s address.
- Not covered: the board (B3a, R17); H3's order between ring 1 and the link (a host rule, not core logic); the
  start/end frames of the cart download over ring 1 in a real session (H3 keeps them on the link by default).

## 2026-12-08 T11 (DDRAM2 split)

- `N64.sv`, under `MISTER_DE25`: `n64top`'s `ddr3_*` ports go to `dds_*` nets. With `MISTER_DE25_DDRAM2` they feed
  `de25_ddram_split` (A_LO `29'h0618_0000`, A_HI `29'h0800_0000`, `clk_2x`, `.rst(1'b0)`), A on `DDRAM_*`, B on
  `DDRAM2_*`, `DDRAM2_CLK = clk_2x`. Without it (the fallback build) `dds_*` are wired straight to `DDRAM_*`. The
  DE10 text is unchanged (`n64_de10_same.sh` passes, 4 macro sets for `N64.sv`).
- Bench `tb/de25/n64_split.sh` + `n64_split_tb.sv`. **How the real DDR3Mux runs in Icarus:** GHDL's `synth
  --out=verilog` turns `rtl/DDR3Mux.vhd` (with `SyncFifoFallThrough`, `use2Xclock='1'`) into a Verilog netlist each
  run; the framework's `de25_ddram_split.sv` is used as it is. The netlist keeps the VHDL initial values; a VHDL
  array port is flattened with element 0 in the most significant slice.
- The clients are the nine request clients and five write FIFOs **as patterns**, not their RTL entities: burst
  lengths and address areas from the client files (RSP 1-16 words, RDP 32/22/1-80, VI 0xB0/0x60/0x150, memorymux
  1/2/4, the rest 1 word; RSP, RDP colour and Z, PI and VI framebuffer writes through DDR3Mux's FIFOs, the RSP's
  `rspfifo_req` hold as `rtl/RSP.vhd:546-575`), each client in its own windows, driven on `clk_1x` with
  `clk2xIndex` made as `n64top` makes it. A client reads its own writes only after its FIFO is empty.
- Memory models keep `ddr_axi4`'s reset-request contract: a command taken while the request is high is answered as
  one outside the window (write dropped, read answered with zeros, flagged to the checker), owed words are still
  delivered. Random BUSY (15-20 %), first word 4-48 `clk_2x` with 1-2 % outliers of +200/+300, gaps between words.
  Each model asserts that every address it takes is in its own window.
- Results (400 ops per client): case 1, seeds 1-3, about 2,300 reads (56,000-58,000 words) and 10,000 writes per
  seed, read streams of all 9 clients and 229,376 words of both memories equal to the one-memory reference and the
  expected data. Case 2: a 2,048-word ROM copy completes under `RESET` with B busy (83,088 `clk_2x`), then mixed
  traffic passes. Case 3: DDR3Mux back in `IDLE` 368 `clk_2x` after a 40-cycle pulse began at word 16 of a
  0x150-word VI read. Case 4: 43 `clk_2x` after a pulse over a held write to A (dropped by the port), 166 after a
  150-cycle pulse at word 240 of a 0x150 read (the READAGAIN part answered with zeros). Stated bound 4096 `clk_2x`;
  after each pulse more than 55,000 read words are checked.
- With the split's `rst` from `RESET` through 2 flops (PSX's form, `-DSPLIT_RST_RESET`): case 2 hangs at the first
  ROM-copy read, case 3 does not reach `IDLE` (owed 0, state WAITREAD), case 4 hangs too; case 1 (no reset) passes.
  The script fails unless cases 2 and 3 fail in this form.
- The PIF upload and the cart download have no DDR side in the bench (the host writes the ROM into HPS memory and the
  PIF ROM into block RAM); case 2 models the ROM copy as the savestate client's one-word reads of the fastload area
  (`rtl/savestates.vhd:279-296`), not the `savestates` entity.
- `n64_elab.sh` still fails at HEAD on `N64.sv`'s `'{sd_lba}` (T25's note). From a scratch copy without the two
  patterns, p1 (split), p1-ddr1 (fallback) and p2 elaborate with no implicit net.
- Owed to T13: the split's four registers (`wleft`, `wside`, `owed`, `rside`) at 0 in `<rev>.powerup.txt`.

## 2026-12-08 T11b (port-A posted-write buffer)

- `de25/rtl/n64_ddr_apost.sv`: a 1024-entry FIFO of `{addr, be, data}` (101 bits, about 6 M20K at 1024 x 20)
  between the split's A side and `DDRAM_*`, `clk_2x`, no reset (declaration initial values only). A write is taken
  unless the RAM holds 1024; two more sit in the RAM's output register and on `DDRAM_*`, so 1026 writes can be
  held. It drains one write a clock when `DDRAM_BUSY` is low. A read goes to `DDRAM_*` only once nothing is held,
  and is combinational from then on (address, burst count and read data pass straight through).
- `N64.sv`, under `MISTER_DE25_DDRAM2`: the split's A side is the `dda_*` nets; `n64_ddr_apost ddr_apost` joins
  them to `DDRAM_*` unless `N64_DE25_NO_APOST`, which wires them straight (for B9's A/B run and as a fit lever; the
  qsf line is T12's file and is not added here). `n64_de10_same.sh` passes (6 macro sets for `N64.sv`).
- **Deviation: `de25/files_de25.qip` (T03's file) gains one line**, `rtl/n64_ddr_apost.sv`, or the Quartus build
  would not find the module. `lint-a5.sh --strict --allow-missing` passes with it.
- `tb/de25/n64_apost.sh`:
  - U, `n64_apost_tb.sv`, the buffer alone against a queue model at sizes 2^10 and 2^3: about 72,000 writes and
    7,900 reads each; with the master stalled it takes exactly 1026 (resp. 10) writes and then holds BUSY; one write
    a clock with the master never busy (10,000 in 10,000 clocks); no read reaches the master before an earlier
    write. Planted faults caught: the read not waiting for the drain, and no full test.
  - S, T11's bench (`n64_split_tb.sv`, extended in this commit) with `N64_TB_APOST`: case 1 seeds 1-3 against one
    memory and seed 1 against the split without the buffer (`N64_TB_REF_STRAIGHT`), every read word, the 9
    clients' read streams and 229,376 words of memory equal; T11's cases 2-4 pass with the buffer (case 4's held
    write is now held at A's model, behind the buffer). On every run: every write the split puts on A has
    `BURSTCNT` 1 (6,200-12,800 per run: VI framebuffer, savestate and 64DD writes; both models also reject any
    longer write from any client), and no read reaches A's model before every earlier A write (0 of 464-2,164).
  - Case 5 (A stalled 30 us, A reads off): B took 72 commands during the stall against 73 in the 30 us before,
    buffer fill at most 45. Without the buffer the same case gives 1 against 65 and fails, which the script requires.
  - Case 6 (A stalled until full, then 2,000 `clk_2x` more): full after 2,252 `clk_2x`, highest fill 1026, DDR3Mux's
    write held (WE and BUSY high) while full; after release all memory equals the expected data.
  - With the split reset from `RESET` cases 2 and 3 still hang with the buffer in, as the script requires.
- The B traffic in case 5 is light (the clients' programs, not a game's): it shows that B is not held, not the
  rate a game reaches. G0b's P5 measures that on the board.
- The bench's write-burst assertion covers the bench's client patterns. That the RTL clients write one word is from
  their source: `rtl/savestates.vhd:170`, `rtl/PI_DD.vhd:316`, `rtl/cpu.vhd:841` (memorymux writes size 1), the
  FIFO paths `rtl/DDR3Mux.vhd:289, 348, 362, 376, 442`.
- `n64_elab.sh` from a scratch copy (T11's note): p1, p1-ddr1, p2 and an extra arm with `N64_DE25_NO_APOST` pass.
- Owed to T13: the buffer's M20K count and its registers (`wp`, `rp`, `qv`, `ov`) at 0 in `<rev>.powerup.txt`.

## 2026-12-08 T15 (SDRAM phase sweep: tester, simulation, builds)

- MemTest_MiSTer branch `de25-memtest-n64ctl` (local commit 24e3fe7 off `de25-memtest-nesctl` 310bba1, not pushed),
  worktree `/mnt/source/MemTest_MiSTer-n64ctl`: `rtl/sdram_n64.sv` is this branch's `rtl/sdram.sv` at af62620 (T09's
  DE25 form, blob fba06ce), module renamed; `rtl/tester_n64.sv` drives it as N64 does: ch1 32-bit burst reads with
  the next word requested on `ch1_reqprocessed` (SDRamMux), ch1 byte-masked writes, ch2 single writes held to
  `ch2_ready` (GB ROM download), ch3 tied off, both chips. Loop: fill (ch1 even words, ch2 odd), verify in bursts of
  1-256, 2^19 random groups (inverted writes under random byte enables on ch1 and on ch2, read back, restored, read
  back, a random 1-64 burst), verify. `de25/core_mhz` there is `62.500000 62.500000@<P>ps`.
- **Deviation: MemTest's `de25/tools/build.sh` replaced by the framework's 8b290c9 copy** (the nesctl branch had the
  one without the build-slot lock; the only difference).
- Simulation (`/mnt/source/de25-bench/n64ctl-tester/SIM.md`, iverilog 14 against two timing-model chips, burst 2):
  9500, 11500, 13000, 14500 ps clean over 2 loops; 8000 ps errors everywhere; model sweep clean 9500-15000 ps. Stuck
  bits on each chip, and a chip that ignores a WRITE to a closed bank, are caught and flagged by chip and by phase.
  The model's delays are guesses; the board decides the window.
- **Found by the model, in the controller (DE10 behaviour too, not changed here):**
  - every ch1 write puts A10=1 (auto precharge) on its first beat (`rtl/sdram.sv` `{~ch1_be[1:0], 1'b1, ...}`), so
    the second WRITE one clock later goes to a bank already in write recovery; ch2's first beat has A10=0. The
    DE10's 3.3 V parts accept it. If the 1.8 V parts drop that beat, the sweep shows first digit B (1+2+8) at
    every phase; that would go back to T09 before any game.
  - a REFRESH 32 ns after a ch1 write's second beat on chip 0 (IDLE_2, IDLE_1), against tWR 15 + tRP 18 ns in the
    model: about 1 ns short, datasheet values not checked.
- Builds (owner-approved for T15): all five done with the framework's `build.sh` (slot lock, 2 slots), Quartus Pro
  26.3.0 Build 114. Every core PLL implemented as asked; `sta.rpt` shows outclk1 at exactly 8.000, 9.500, 11.500,
  13.000, 14.500 ns. Timing met in all (TNS 0; the controller's clock setup 8.432 ns, hold 0.092 ns); stage 1 PASS;
  HPS IO hash `DF9589F2...` at 0x6A374. Images, manifests, timing and fit summaries, README with the board steps:
  `/mnt/source/de25-bench/T15/` (also `n64-sdram-sweep-20261208`).
- Not done: the board run (3 minutes a phase, `T15/run.sh`) and so the chosen phase; `de25/core_mhz` here keeps
  11500 ps. No DE10 build (T15 names none).

## 2026-12-08 G0b (ddrlat bench core)

- MemTest_MiSTer branch `de25-memtest-ddrlat` (local, not pushed): 09b65e0 imports FW 8b290c9's `sys/`, `de25/`,
  `docs/`, `tb/` by `git archive` (MemTest's own `de25/files_de25.qip` and `de25/rtl/pll.sv` kept); 1f28824 is
  ddrlat: `rtl/ddrlat.sv`, `rtl/ddrlat_vid.sv`, `rtl/ddrlat_pll.v` (DE10), `memtest.sv` hooks, both qsf files,
  `de25/core_mhz` `62.500000 125.000000`, `tb/ddrlat_tb.sv`, `tb/ddrlat.sh`, `DDRLAT.md` (the result layout).
  Worktrees `/mnt/source/MemTest_MiSTer-ddrlat` and `-ddrlat-de10`. Builds and the board procedure:
  `BENCH:G0b/README.md`.
- Simulation (`tb/ddrlat.sh`, Icarus 12 + Verilator 5 in `r513-vl:local`): every record word equals its closed
  form for L 4, 5, 13, 32, 64 and W 1, 2, 3, 9, 32 on both ports (30 runs), L 130 for the last histogram bin,
  a model corrupting every 97th returned word gives exactly that error count on either port, and with port A
  held the posted FIFO shortens P5's longest round and queue. 17,399 checks, 0 failed. Sizes scaled down in the
  bench (1024-word regions, 32 samples a length, 16 rounds).
- Builds: DE25 (Quartus Pro 26.3) timing met, `lint-a5.sh` PASS (P, T), HPS IO hash `DF9589F2…` at 0x6A374, 13,230
  ALMs. DE10 (Quartus 17.0.2 in `theypsilon/quartus-lite-c5:17.0.2`) timing met. The DE10 build ran twice: the
  first missed timing by 13 ns because the PLL lacked the `pll_inst` level `sys/sys_top.sdc`'s clock groups
  match; fixed in the commit, no RTL change. Not run on a board.
- Deviations from section 2.4:
  1. P1 lengths 2 and 4 are aligned to their size (N64's cache fills are); 16 and up are random word addresses
     kept inside the 8 MB region.
  2. P5's stream and the program take turns when the stream's queue is not empty. Strict stream priority
     livelocked in the bench whenever a port-A write costs more than the stream's 13.6-cycle interval (W 32).
  3. P5 also runs on the DE10 (stream and FIFO on its one port): the DE10's "Clean HDMI" reference. P1-P4 as
     specified.
  4. The published framebuffer is always 640x480 at 9.2 M writes/s; during P5 the scaler's input is that frame,
     whatever the input-size option. RESULTS.md must record it so.
  5. P2's "cycles spent with BUSY high" is the cycles a presented write waited on BUSY.
  6. With `FB_EN` set, P5 waits 2^24 cycles (134 ms) before way 0 for the scaler to switch to the frame.
  7. The DE25 SDRAM tester no longer builds on this branch (`de25/core_casc` removed, `pll` has the ddrlat
     ports); it stays under `` `ifndef MEMTEST_DDRLAT ``. The DE10 one still does.
- Open: no auto-run, so a board run needs the OSD, a pad or a keyboard to press Run and turn pages (OSD "Page
  cycle" turns them every 4 s for unattended screenshots). The fraction over L_floor and p50/p99 are computed
  from the histogram pages after the run. `de25/bench/g0-decision.md` waits for the board runs.

## 2026-12-08 Wave-1 review and summary

Reviewed: every commit in `2677c85..286d6ab` (22 commits) against the spec and the workers' reports. Fixes are in
ac7f6b0 ("wave-1 review fixes").

### Checks re-run by the review (all at ac7f6b0 unless noted)

| Check | Result |
|---|---|
| The forbidden-name grep of the task rules, tree and commit messages | empty |
| `n64_de10_same.sh` (base `de25-n64-de10base` 3cfe4fa) | PASS, 13 checks: `N64.sv` (6 macro sets), `rtl/sdram.sv`, `rtl/savestate_ui.sv` |
| `n64_elab10.sh` (DE10 `sys_top.v` + `N64.sv`) | PASS |
| `n64_elab.sh` | FAILED at 286d6ab (Icarus and `'{sd_lba}`); PASS after ac7f6b0, arms p1, p1-ddr1, p2, p1-noapost, no implicit net |
| `n64_filelists.sh`, `n64_vhdl_rules.sh` (with `n64_copies.sh`), `n64_ram_sites.py` | PASS |
| `lint-a5.sh --strict --allow-missing` | PASS: rule (1) and (2) clean on the 57 Verilog files read; (H) and (P) listed, not run (no baseline, no fit) |
| Cyclone primitives in `files_de25.qip`'s files | none (two `lpm_*` hits are comments in `rtl/sdram.sv`) |
| `n64_ram.sh` | PASS, 837,227 compares, 0 errors (with the narrower skip; 808,182 before) |
| `n64_dcache.sh` | PASS, 236 runs, 0 failed |
| `n64_small.sh` | PASS, Shiftreg 8 configurations 0 mismatches, multiplier 1,000,512 pairs 0 mismatches |
| `n64_floor.sh` | PASS, tables equal `g1-floor.md` |
| `n64_ioctl.sh` spi, de25-spi, fio | PASS (9239 events equal a3139ec's; GB 0 words lost, DE10 control loses 1176) |
| `n64_sdram.sh` | PASS, planted faults caught |
| `n64_split.sh` | PASS, the `rst`-from-`RESET` control hangs in cases 2 and 3 as required |
| `n64_apost.sh` | PASS, all 5 criteria; the no-buffer and `rst`-from-`RESET` controls fail as required |
| `n64_errbits.sh` | PASS |
| `n64_fio.sh` | PASS (fio, hello, n64 arms; SPI and mailbox give equal RAM images; DE10 control loses words) |
| `n64_ghdl_top.sh` | PASS (74 files, `n64top` elaborated), also after the `VI_linefetch` fix |

### Defects found and fixed (ac7f6b0)

1. `N64_DE25.sdc` cut `{*|emu|sdram_init_sr[0]}`, which matches nothing (the register is
   `emu|sdram|sdram_init_sr`, T09), and `-nowarn` hid it: the lock crossing into the SDRAM controller would have
   been timed. Fixed, and both lock false paths now post a critical warning unless they match one register.
2. T07a's one negative site, `rtl/VI_linefetch.vhd:191`, fixed as T07a proposed (`unsigned(to_signed(...))`). It
   is the DE10's wrap for every value (GHDL check); that Quartus 17 builds the old line as that wrap rests on
   PSX 6fa3daa and is proven by the DE10 compile owed at T20 (or T02's, if run after this commit).
3. `tb/de25/n64_elab.sh` (T01b's acceptance) did not pass on the tree. It now elaborates a bench copy without
   the two assignment patterns, as `n64_elab10.sh` does, and has a `N64_DE25_NO_APOST` arm.
4. `tb/de25/n64_ram_tb.sv` skipped every read within 40 ns (2.5 `clk_1x` cycles) of a write to its address, so a
   read the cycle after a write was never compared. It now skips only the same-edge mixed-port case, the one
   the originals leave undefined. No form changed; all pass.
5. Comment rule: `de25/rtl/pll.sv` and `pll2.sv` had 3- and 4-line comments.

### Reviewed and accepted as reported

- T02's unguarded download-end fix (`ioctl_got_wr`, `ioctl_size`): checked against both `hps_io` texts. The new
  one adds 2 to `ioctl_addr` at the end of every download; with data that equals a3139ec's value, with none it is
  the size + 2. The fix changes only the no-data case. It is on both boards and in the base branch, so
  `de10_same` does not see it: the DE10 compile owed for T02 is its proof on hardware tools.
- T10's DE25 `ioctl_wait` hold, SNAC stub (inputs answer "no pad"), `'Z` line under `ifndef`, module-scope
  initial values; T09's DQ wire and synchroniser; T08's PLL guards and lock net; T11/T11b's split and buffer
  (no reset, reads only when drained; DDR3Mux never has a read outstanding when a write enters the buffer);
  T25's generic (exact overflow test, default `'0'` drives constants); T12's qsf (PLL sites as SPEC 5.5).
- The census corrections of T03 (`tdp_be` for RSP IMEM, 4 PI_DD sites, the extra sites) stand; T04 follows them.

### Remaining failures and open items

- **T02 acceptance** needs the DE10 Quartus 17 compile (not approved yet). It now also covers the
  `VI_linefetch` and T25 shared-VHDL edits.
- **T15 acceptance** needs the board run; the phase in `de25/core_mhz` stays 11500 ps until then.
- **G0b acceptance (board)** and `de25/bench/g0-decision.md` need both boards.
- **T12 (H)**: the baseline check runs only after `de25/tools/fetch-baseline.sh`; not run.
- **Owed to T13**: M20K inference of every `n64_ram_a5` form and of the relay; the relay's 152 registers and its
  timing lines (8.000 ns, 2.667 ns, no other `clk_2x`/`clk_93` path); the 12 skew groups at 125 MHz;
  `powerup.txt` (split, buffer, relay at 0); whether Quartus Pro accepts `'{sd_lba}` and maps `Shiftreg_a5`.
- **T06**: the multiplier is benched against `altmult_add` (no `altera_mult_add` model exists); R14 stays open.
- **T07b**: GHDL needs a widened copy of `VI_overlay`'s port subtypes (`VI_videoout.vhd:625-647`); Quartus is
  expected to accept the source. Not changed.
- **Sign-loss class beyond the spec's grep** (review note): PSX 6fa3daa also found integer *comparisons* and
  products whose operand came from a signed vector. T07a read every `to_unsigned(` but not those; the
  `cpu_FPU` exponent tests (`MUL_exp_calc < 0` and the like) are of that shape. Owed: a GHDL-vs-Quartus Pro
  netlist check at small width, as PSX did, if T13's build shows FPU or VI differences on the board.
- **SDRAM controller (DE10 behaviour, found by T15's model)**: channel-1 writes put A10=1 on the first of two
  WRITE commands; a refresh may come about 1 ns short of tWR+tRP. Decided by T15's board run.
- Untracked iverilog core dumps (`core.*`) in the checkout root were deleted by the review.

### Builds owed the owner's approval

1. DE10 Quartus 17 compile of `de25-n64` (T02's acceptance; now also the shared VHDL edits of T25 and this
   review).
2. T13a `build.sh --ipgen-only` and T13b the first DE25 N64 build (DDRAM2 and the port-A buffer). All its
   prerequisites (T03-T12, T11b, T18, T25) are merged with their benches passing.
3. Later: the B3a test-only build (T16), T20's DE25 and DE10 builds.

### Board runs needed (ask first)

1. **T15**, DE25: `/mnt/source/de25-bench/T15/`: `./deploy.sh 8000 9500 11500 13000 14500`, then
   `./run.sh 11500:180 9500:180 13000:180 8000:180 14500:180`, then fill `RESULTS.md`. Pass: 3 adjacent clean
   phases; the middle one goes into `de25/core_mhz`. First digit B at every phase means the A10 problem above.
2. **G0b**, DE25 and DE10: rbf files in `/mnt/source/de25-bench/G0b/de25/` and `.../de10/`, procedure in
   `/mnt/source/de25-bench/G0b/README.md` (pages 0-4 per port, both input sizes; OSD "Page cycle" for unattended
   screenshots). Results to `BENCH:ddrlat-<date>/RESULTS.md`, then `de25/bench/g0-decision.md`.
3. **G0a**, DE10 rig: the release rbf with "DDR3 Delay" swept, attract demos of Super Mario 64 and GoldenEye
   007, 10 minutes each (`de25/bench/g0a-de10.md`).

### Pushed

`de25-n64` and `de25-n64-de10base` to `fork` (mcfbytes/N64_MiSTer); MemTest_MiSTer `de25-memtest-ddrlat` and
`de25-memtest-n64ctl` to its `fork` (mcfbytes/MemTest_MiSTer).
