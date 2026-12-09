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
