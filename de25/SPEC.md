# N64 on the DE25-Nano: port design and specification

Status: design, revision 2, 2026-12-08, after two reviews (Appendix A is the review log). Nothing here has been
built or run. This file is the work order for the port.

## 0. Conventions

- **Trees and short names.**
  - `N64:` is `/mnt/source/N64_MiSTer`, branch `de25-n64` at a3139ec. Bare paths (`N64.sv`, `rtl/...`) are in it.
  - `FW:` is `/mnt/source/wt-de25-fw` (Template_MiSTer `de25-framework`, HEAD 8b290c9). Since 2026-12-18 the tree
    carries route A, `de25-framework-routea` 89fc960 (`/mnt/source/wt-de25-fw-routea`); `FW:` line numbers in this
    file are 8b290c9's. What route A changed here: `de25/ROUTEA-NOTES.md`.
  - `PSX:` is `/mnt/source/wt-psx-casc` (`de25-psx-r4-casc`, HEAD 462a228).
  - `BR:` is `/mnt/source/Buildroot_MiSTer`. `BENCH:` is `/mnt/source/de25-bench`.
  - `MAIN:` is `/mnt/source/Main_MiSTer_master`, a checkout that follows stock upstream Main. It is cited only for
    what stock Main does. The program that drives LW and OCRAM on the DE25 is called **the host Main** and is
    out of this repository's scope.
- **Evidence marks.**
  - A `file:line` with no mark was re-read by the lead while writing this.
  - `(r)` means the line number comes from a recon report and was not re-read.
  - **INFERRED** means reasoning or arithmetic, not something a file or a board states.
  - **UNMEASURED** means it needs a board or a compile.
- **Code rules for every task.**
  - Comments are at most 2 lines. Rationale goes in `de25/` documents or `README.md`, not in code.
  - Every Verilog edit to a file the DE10 build reads sits under `` `ifdef MISTER_DE25 ``, with the DE10 text kept
    under `` `ifndef `` (FW:de25/CLAUDE.md:529-531). `tb/de25/n64_de10_same.sh` must pass after every such edit.
    It runs the framework's `de10_same.sh` with its base set to the branch `de25-n64-de10base`: a3139ec plus T01
    and T02, the first tree with the framework's `sys/` and the `emu_ports.vh` port list.
    - The script's default base is the Template's fcdd6ff (FW:tb/de25/de10_same.sh:9-13), where no N64 file
      exists. With a3139ec as base it would diff the whole imported `sys/` and T02's unguarded port list.
    - T02 is the one unguarded Verilog change. Its own DE10 compile proves it.
  - VHDL has no preprocessor. A leaf entity is replaced by a DE25 file of the same entity name, listed in
    `de25/files_de25.qip` in place of the original. Behaviour inside a shared VHDL file changes only through a
    generic whose default is the DE10 behaviour. A new input port carries a default that is the DE10 behaviour.
    `de10_same.sh` reads only Verilog, so `tb/de25/n64_vhdl_rules.sh` (T01b) checks these rules.
  - Two framework benches do not apply to this tree and are replaced in T01b. `tb/offstate.sh` compares
    `Template.sv`, `Template.qsf` and `files.qip` with Template upstream (FW:tb/offstate.sh:41, 50, 58-69).
    `tb/de25/top.sh` elaborates the Template's `emu` (FW:tb/de25/top.sh:3, 168).
  - No Quartus build without the owner's approval. At most 2 builds at once (`DE25_BUILD_SLOTS`,
    FW:de25/tools/build.sh:23). No board access without asking.
  - Long builds run as `build.sh --detached` (FW:de25/tools/build.sh:11) or as foreground chunks under 10 minutes.
    Build output and scratch go under `/mnt/source`, never under `~` or `/tmp`.

## 1. Scope and base

### 1.1 Base

- Base commit: **a3139ec**, the commit that added `releases/N64_20260726.rbf`. All equivalence benches compare
  against the a3139ec text.
- Framework: remove N64's `sys/`, then run
  `git -C /mnt/source/wt-de25-fw archive 8b290c9 sys de25 docs tb | tar -x -C /mnt/source/N64_MiSTer`, and name
  that SHA in the commit message, as PSX did (PSX commits 27fa763, 390bf61 (r)).
  - `git archive` copies tracked files only. A plain copy of the worktree would bring Altera's fetched baseline
    and the generated IP, which are git-ignored there (FW:de25/.gitignore:1-11) and are never committed
    (FW:docs/DE25.md:653).
- N64's own `sys/` is unmodified upstream Template 5bc849a (r), so nothing core-private is lost by replacing it.
- The framework's `sys/` is upstream d6324f2 plus the DE25 work (r). Taking it also moves the **DE10** build
  forward by 23 upstream `sys/` commits (r). Consequences for `N64.sv`, on both boards:
  - `HPS_BUS` is `[45:0]`, or `[383:0]` under `MISTER_LW` (FW:sys/emu_ports.vh:35-37). `N64.sv:30` declares
    `[48:0]` (r). The port list (`N64.sv:20-175`) is replaced by `` `include "sys/emu_ports.vh" ``.
  - `hps_io` command `0x2B` at `N64:sys/hps_io.sv:329-331` is not lost. Upstream moved it out of `hps_io`
    (af451dc), and the DE25 shell answers it in `FW:sys/de25/sys_top_de25.sv:919-921`.
  - `ioctl_addr` at the end of a download changed upstream (7768007 (r)). `N64.sv:604-621` reads it for the ROM
    size and the loaded flags. Task T02 checks the value in simulation.

### 1.2 The four later upstream commits

| Commit | What | Decision |
|---|---|---|
| adbf9b5 | ROMs to 112 MiB: three address lines in `rtl/PI.vhd` | Taken in the upstream sync (T20) |
| c386c40 | MPAL: 2-bit region, third PIF ROM slot, third VCLK | Taken in T20; MPAL has its own PLL (§3.4) |
| eb5554a | VCLK constants moved to the console's true values | Its targets are used from day one (§3.2); the DE10 constants arrived with T20 |
| 5725381 | DPS register accesses complete: 4 lines in `rtl/memorymux.vhd` | Taken in T20 |

- **Order.** The port is done on a3139ec alone. The first board-validated build is a3139ec plus the DE25 port,
  so a side-by-side run against the published `N64_20260726.rbf` on a DE10 compares like with like.
- **T20 follows immediately**: one merge of `origin/main`, one rebuild, and that build is the first tagged
  pre-release. None of the four commits touches a file the DE25 port replaces, except `N64.sv`.
- **Why MPAL's T20 cannot wait** (the third PLL is built, §3.4). With a3139ec, a `boot2.rom` on the card is harmful: stock Main sends
  it at index `0x80` (MAIN:user_io.cpp:1613-1617), and the a3139ec core stores index `0x80` over the NTSC PIF
  slot, because it decodes only `ioctl_index[6]` (a3139ec `N64.sv:544`). c386c40 fixes the decode
  (`{ioctl_index[7:6], ioctl_addr[10:2]}`); T20 took it, and H8 is retired (§4.5).
- The turbo line (`releases_turbo/`) is out of scope.

## 2. Memory architecture

### 2.1 What the DE10 core has

- **One DDR master.** `rtl/DDR3Mux.vhd` arbitrates 9 request clients and 5 write FIFOs onto `DDRAM_*` on `clk_2x`,
  125 MHz (`N64.sv:764`). Every address has bits 28:25 = `0011` (`rtl/DDR3Mux.vhd:180`), so the core's window is
  bytes `0x3000_0000` to `0x3FFF_FFFF`.
- Its map (`rtl/DDR3Mux.vhd:35-41`):

  | Offset | Bytes | Use |
  |---|---|---|
  | 0-8 MB | `0x3000_0000` | RDRAM |
  | 8 MB | `0x3080_0000` | read-behind word (`rtl/DDR3Mux.vhd:334`) |
  | 12-16 MB | `0x30C0_0000` | 64DD IPL mirror |
  | 16-32 MB | `0x3100_0000` | VI framebuffer ("Clean HDMI"), 4 buffers 2 MB apart (`rtl/VI_videoout.vhd:289`, `rtl/VI_lineProcess.vhd:157`) |
  | 32-96 MB | `0x3200_0000` | ROM fastload |
  | 96-192 MB | `0x3600_0000` | 64DD disk image |
  | 192-256 MB | `0x3C00_0000` | savestate slots |

- **One read in flight.** The mux sits in `WAITREAD` until the last word has come (`rtl/DDR3Mux.vhd:382-406`).
- **All FIFO writes are single beats**: `BURSTCNT x"01"` at `rtl/DDR3Mux.vhd:289, 348, 362, 376, 442`.
- **Clients take read data straight from the port.** RSP, RDP, VI and both CPU caches use `ddr3_DOUT` and
  `ddr3_DOUT_READY` on `clk_2x` (`rtl/cpu_datacache.vhd:225-245`, `rtl/cpu_instrcache.vhd:140-161`). An adapter
  must keep `DOUT_READY` exact and in order on `clk_2x`.
- **The CPU's RAM floor.** `rtl/memorymux.vhd:324-326` sets 15 `clk_1x` cycles (240 ns) for a RAM read and 6 for
  a write. `rtl/memorymux.vhd:489-494` ends the access when both the DDR answer has come and the count is 0.
  Latency under the floor is invisible to the emulated CPU. Latency over it slows the CPU.
  - That holds only with "Fast RAM access" off, the default. With it on (`FASTRAM`, `status[83]`,
    `N64.sv:364, 802`), `rtl/memorymux.vhd:491` ends the access as soon as `rdram_done` arrives, and all of the
    DDR latency reaches the CPU.
  - The floor covers the CPU only. RSP, RDP, VI, SI, AI and PI reads go through the same one-read-in-flight mux
    with no floor (`rtl/DDR3Mux.vhd:382-406`). Their time follows the DDR latency directly.
- **One SDRAM.** `rtl/SDRamMux.vhd` in front of `rtl/sdram.sv` on `clk_1x`: 9th-bit plane at 0-1 MB, saves at 4 MB,
  paks at 5 MB, Game Boy ROM at 8 MB, cart ROM from 16 MB (`rtl/SDRamMux.vhd:31-35` (r)).
- **Who else touches the DDR window.** Stock Main writes the ROM, the IPL and the expanded disk straight into
  DDR (MAIN:support/n64/n64.cpp:1614-1615, 2444-2445, 2568, 2764), reads the disk back for saving
  (MAIN:support/n64/n64.cpp:1700), and maps RDRAM for cheats (MAIN:support/n64/n64.cpp:1574). The scaler reads
  the VI framebuffer.

### 2.2 Placement on the DE25

| Data | DE10 | DE25 | Why |
|---|---|---|---|
| RDRAM and the read-behind word, `0x3000_0000`-`0x30BF_FFFF` | DDRAM | **DDRAM2** (LPDDR4B) | Gameplay traffic that only the core touches; its reads stop queuing behind the scaler. This is not full isolation without the port-A buffer (below) |
| 64DD IPL mirror | DDRAM | DDRAM | the host writes it |
| VI framebuffer | DDRAM | DDRAM | the scaler reads it there with no extra route; it is an option, off by default (`N64.sv:331`) |
| ROM fastload, 64DD disk, savestate slots | DDRAM | DDRAM | the host writes and reads them at RAM speed |
| Cart ROM, saves, paks, GB ROM, 9th bit | SDRAM | SDRAM | same controller, same timing |
| Caches, TMEM, line buffers, FIFOs | BRAM | BRAM (M20K, MLAB) | unchanged shapes, new primitives (§5.4) |

- This follows the framework rule: `DDRAM` holds what the host loads or reads, `DDRAM2` is the core's workspace
  (FW:docs/DE25.md:397-400, BR:docs/de25-memory-interfaces.md:181-198).
- **Correction to one recon report.** `FB_BASE` does not point into RDRAM. It is `0x3100_0000` plus the buffer
  index (`rtl/VI_videoout.vhd:289`). "Clean HDMI" therefore works with the framebuffer in `DDRAM` and needs no
  `MISTER_DE25_DDRAM2_FB`.
- **Tearing.** VI writes buffer `frameindex` and publishes the previous one, rotating through 4
  (`rtl/VI_videoout.vhd:270-289`). INFERRED: the scaler never reads a buffer being written, unlike PSX's mode
  (FW:docs/DE25.md:570-571). Board test B9 checks it.
- **What stays coupled to the scaler.** Moving RDRAM to DDRAM2 does not by itself take it out of contention.
  - DDR3Mux is one in-order master. In `IDLE` it starts nothing while `ddr3_BUSY = '1' and ddr3_WE = '1'`
    (`rtl/DDR3Mux.vhd:276`). The split's busy is the busy of the current command's own port
    (FW:sys/de25/de25_ddram_split.sv:61). So one write held on port A stops every RDRAM command on port B.
  - Port A's command FIFO holds 4 commands (FW:sys/de25/ddr_axi4.sv:143). The scaler is served first
    (FW:sys/de25/ddr_axi4.sv:75), and its measured longest first word is 28.5 µs
    (BR:docs/de25-memory-interfaces.md:112).
  - Gameplay traffic that stays on A:
    - "Clean HDMI" framebuffer writes: single beats at `0x3100_0000`, about 9 M writes a second at 640x480 and
      60 Hz (INFERRED from 2 pixels a word, `rtl/VI_lineProcess.vhd:216-225`);
    - 64DD disk and dirty-flag traffic at `0x3600_0000` and up (`rtl/PI_DD.vhd:60-66`);
    - IPL mirror reads.
  - Answer: the port-A posted-write buffer (§2.3, T11b). **Until it is in the build, DDRAM2 isolates RDRAM only
    with "Clean HDMI" off and no 64DD.**
  - With the buffer, a write on A no longer holds B. A read on A (a disk sector, the IPL, a savestate, the ROM
    copy) still waits for the scaler and holds the mux while it waits. Of those, only 64DD sector reads happen
    during play.
- **A framebuffer overflow is silent in a3139ec.**
  - The VI framebuffer FIFO's `Full` and `NearFull` are `open` (`rtl/DDR3Mux.vhd:549-550`), and
    `VI_lineProcess` has no back-pressure input (`rtl/VI_lineProcess.vhd:43-44`). An overflow loses pixels.
  - The RDP colour and Z FIFOs' `Full` is `open` too (`rtl/DDR3Mux.vhd:489, 509`).
  - Error bit 17 is the RSP FIFO's `Full` alone (`rtl/DDR3Mux.vhd:469`, `rtl/n64top.vhd:599, 1391`).
  - T25 adds sticky overflow bits on the DE25 (§5.6).
- **Not moved now: the VI framebuffer to DDRAM2.** It would need a second `DDRAM` window in
  `de25_ddram_split` (windows `[12, 16)` MB and `[32, 256)` MB) and the `_FB` route, which has only run under
  PSX's broken mode (FW:docs/DE25.md:583-584). It is task T21d, done only if B9 shows error bit 29 (the
  framebuffer FIFO overflowing) with the port-A buffer in the build.

### 2.3 The adapter

```
n64top ddr3_*  ->  de25_ddram_split  ->  A: n64_ddr_apost -> DDRAM_*   (HPS LPDDR4A, F2SDRAM, shared with the scaler)
   (clk_2x)        A_LO 29'h0618_0000    B: DDRAM2_*                   (fabric LPDDR4B, the core's own)
                   A_HI 29'h0800_0000
```

- `de25_ddram_split` routes word addresses in `[A_LO, A_HI)` to A and the rest to B, addresses unchanged
  (FW:sys/de25/de25_ddram_split.sv:4-7, 57-58). Word `0x0618_0000` is byte `0x30C0_0000`.
- B then sees word addresses `0x0600_0000` to `0x0617_FFFF`, byte offset 768 MB. `DDRAM2` has no base and 1 GiB
  (FW:docs/DE25.md:416-418), so the unchanged address is valid.
- Instance: ports as PSX.sv:1114-1135, on `clk_2x`, with `assign DDRAM2_CLK = clk_2x;`. All of it under
  `` `ifdef MISTER_DE25 `` / `` `ifdef MISTER_DE25_DDRAM2 ``; without the second macro the core's port goes to
  `DDRAM_*` as on the DE10, which is the fallback build.
- **The split is never reset: `.rst(1'b0)`.** PSX resets its split from the shell's `RESET` through 2 flops
  (PSX.sv:1118-1119, 1122). That is wrong for N64:
  - Under `rst` the split still passes reads (`a_rd = m_rd & ~side & ~hold`,
    FW:sys/de25/de25_ddram_split.sv:72) but holds `owed` at 0 (`:78-79`). `m_dout_ready = din_v & (|owed)`
    (`:66`) then hides every returned word.
  - DDR3Mux has no reset. It leaves `WAITREAD` only on `ddr3_DOUT_READY` (`rtl/DDR3Mux.vhd:382-406`); its
    timeout only sets `error` (`rtl/DDR3Mux.vhd:384-386`). A read in flight when `RESET` rises, or issued under
    it, would hang the whole memory system until the next core load.
  - Both cases are real: a ROM copy can start under `RESET`, and a host reset during play lands on a pending
    read (§2.6).
  - So the split's counters must stay in step with a master that is never reset. They rest on their declaration
    initial values, all 0 (FW:sys/de25/de25_ddram_split.sv:52-55), as DDR3Mux's state does
    (`rtl/DDR3Mux.vhd:130`). `ddr_axi4` delivers every owed word across a reset request
    (FW:sys/de25/ddr_axi4.sv:53-56). T11 checks the four registers in `<rev>.powerup.txt`.
  - Not covered, as on the DE10: a reset of the port's own clock domain (`rst_ram`, `rst_dd2`) with a read in
    flight. INFERRED: that happens only at a warm reboot, after which the core is loaded again.
- **The split's hold rule never fires here.** It delays a read for the other port only while words are owed
  (FW:sys/de25/de25_ddram_split.sv:60-61), and DDR3Mux never has two reads outstanding. INFERRED cost: one 2:1
  mux on `DOUT` and `DOUT_READY`.
- **Port-A posted-write buffer, `de25/rtl/n64_ddr_apost.sv` (T11b), DE25 only.** It sits between the split's A
  side and `DDRAM_*`, so the framework's split is used unchanged.
  - A write on A goes into a FIFO and drains to `DDRAM_*` in order. An entry is a 29-bit address, 64 data bits
    and 8 byte enables. Depth 1024, the VI framebuffer FIFO's (`rtl/DDR3Mux.vhd:539`); about 6 M20K (INFERRED).
  - The split sees A busy on a write only when the FIFO is full. It sees A busy on a read while the FIFO is
    not empty or `DDRAM_BUSY` is high. So a read on A follows every earlier write on A, and the order of every
    byte on A is unchanged. Commands on B never wait for the buffer.
  - It takes `BURSTCNT` 1 writes only. Every FIFO write is one (`rtl/DDR3Mux.vhd:289, 348, 362, 376, 442`); the
    savestate and 64DD clients ask for one word (`rtl/savestates.vhd:170`, `rtl/PI_DD.vhd:316`). T11b's bench
    asserts it for every client.
  - No reset, for the split's reason.
  - A write still in the buffer when the host raises its reset request is dropped by the port (§2.6). The
    window is the buffer's drain time, microseconds. INFERRED harmless: the DE10's port ignores a command
    taken under the request in the same way (FW:sys/de25/ddr_axi4.sv:62-63).
  - The qsf macro `N64_DE25_NO_APOST` wires A straight through, for an A/B run in B9 and as a fit lever.
- **Client clock.** 125 MHz is under `ddr_axi4`'s 160 MHz ceiling for a client clock
  (FW:sys/de25/ddr_axi4.sv:118-122). It is the fastest client clock used so far (PSX: 67.7 MHz), so the 12
  skew groups the header asks for must be checked in the first timing report (T13).

### 2.4 Latency budget, and the gate before RTL depends on DDRAM2

**What is known.**

| Figure | Value | Source |
|---|---|---|
| CPU RAM read floor | 15 `clk_1x` = 240 ns, request to done | `rtl/memorymux.vhd:324, 489-494` |
| Budget at the port (RD to last word), 4-word fill | about 24-26 `clk_2x`, 192-208 ns | INFERRED: floor less request latch, grant, done pipeline and `clk_1x` alignment (`rtl/DDR3Mux.vhd:244-260, 296-318`) |
| DDRAM2 random 32-byte read at the controller's own port | 24 cycles shortest, 27.7 average, 221 longest, at 100 MHz | BR:docs/de25-memory-interfaces.md, §3 table |
| DDRAM2 random 32-byte write at that port | 16.0 cycles average | same |
| DDRAM2 at the core's port | adds two clock crossings; not measured | same, and its "Still owed" list |
| DDRAM (HPS) with the scaler running | scaler's first word after 0.29-0.36 µs average, 3.4-28.5 µs longest | BR:docs/de25-memory-interfaces.md, §2 table |
| DE10 DDR3 at the core's port | not measured anywhere | BR:docs/de25-memory-interfaces.md, "To measure on the DE10" |

**What follows (INFERRED, the reason for the gate).**

- A DDRAM2 read at the core's port costs at least 240 ns at the controller plus both crossings: about 300-330 ns,
  38-41 `clk_2x`. That is over the 240 ns floor. Each cache miss and uncached read would then take about
  21-23 `clk_1x` in place of 15. With "Fast RAM access" on there is no floor and the whole difference shows.
- The RCP clients pay the same 300-330 ns on every RSP DMA, RDP span, texture, colour and Z read and every VI
  line fetch, with no floor to hide it (§2.1). Every extra nanosecond adds to RDP and RSP time, so the heavy
  titles of B10 lose frame rate first. That is the traffic the move is meant to help, so the gate covers it.
- The longest read says nothing about speed. Refresh and maintenance give any DRAM outliers: 195 and 221 cycles
  of 100 MHz, about 2 µs, were measured here (BR:docs/de25-fabric-lpddr4.md:183,
  BR:docs/de25-memory-interfaces.md:129). What the CPU and the RCP lose depends on the mean and on how many
  reads go over the floor.
- The DE10 is probably under the floor: the floor exists to hide the DDR3, and the core's own "DDR3 Delay"
  option starts at small values (`N64.sv:373`, `rtl/DDR3Mux.vhd:303`). Not measured.
- Writes: every single-beat write is its own AXI transaction, at most 4 in flight (FW:sys/de25/de25_lp4b.sv:291,
  FW:sys/de25/ddr_axi4.sv:66-74). At 16 cycles each that is about 25 M writes/s. The RDP colour and Z
  FIFOs can ask for more in fill-heavy scenes (INFERRED; the FIFOs back-pressure at 240 of 256,
  `rtl/DDR3Mux.vhd:481, 501`).
- So the risk is latency and single-beat write rate. Bandwidth is not a risk (3.2 GB/s measured).
- The HPS port is unlikely to be better: same master, same clock, and the scaler ahead of the core.

**Gate G0: measure before a game build runs on the board.** Two instruments.

1. **G0a, no build: a cross-check of the DE10's longest read, from the release rbf.** The "DDR3 Delay" option
   makes each read take `slow*8 + burstcount` `clk_2x` cycles and raises the DDR3 error if the real read was
   slower (`rtl/DDR3Mux.vhd:303, 393-397`; error bit 3, `README.md:139`). On a DE10 with `N64_20260726.rbf`,
   step the option up and note the smallest value that plays 10 minutes without error bit 3. Needs the DE10
   rig (ask the owner).
   - It bounds only the maximum, in steps of 8 `clk_2x` (64 ns), and only up to index 13, 104 + n cycles
     (`N64.sv:373`). It decides no row of the table below. It is kept to cross-check `ddrlat`'s DE10 maximum.
2. **G0b, one build per board: `ddrlat`, a traffic bench.** A MemTest_MiSTer variant with a `DDRAM`-shaped
   master on a 125 MHz clock, selectable between `DDRAM` and `DDRAM2`. It shows its counters as hex on
   MemTest's screen, in pages; the host's screenshot command captures them, as in
   BENCH:memtest-sweep-20261207/RESULTS.md:3-4.
   - **Base.** Branch `de25-memtest-ddrlat` off `de25-memtest-r2-casc` (fe359be). `de25-memtest` has no DDRAM2
     framework: no `de25_lp4b.sv`, no `de25_ddram_split.sv`, no `de25_lp4b_pins.tcl`
     (`git ls-tree de25-memtest sys/de25/ de25/`). `de25-memtest-r2-casc` has all three. The first commit
     re-imports FW 8b290c9's `sys/`, `de25/` and `tb/` by `git archive` (§1.1) and names the SHA, so the bench
     measures the `ddr_axi4` the N64 build will use.
   - **Project file.** `memtest_DE25.qsf` gains `MISTER_DE25_DDRAM2`, `IP_FILE de25/ip/de25_emif_b.ip` and
     `de25/de25_lp4b_pins.tcl`. It moves `pll_pix` to `IOPLL_X63_Y0_N0` and `pll_audio` to
     `IOPLL_X121_Y6_N846`. All copied from PSX:PSX_DE25.qsf:99-110 (FW:docs/DE25.md:408-414).
     `MISTER_DE25_CASC` and `de25/core_casc` are removed.
   - **Clock gate.** MemTest's own `pll_vid` stays at `IOPLL_X106_Y2_N346`. That site and `pll_audio`'s new
     one reach one clock gate between them (FW:docs/DE25_PLL.md:86-88). In this layout the shell's `pll_audio`
     has no gate, which is how PSX's video gate fits. INFERRED to fit here the same way; the fit shows it.
   - **Clocks.** `de25/core_mhz` is `62.500000 125.000000`. MemTest's SDRAM tester loses its 101.5625 MHz
     clock (`de25-memtest:de25/core_mhz`) and is **not built** in this revision: its instance goes under
     `` `ifndef MEMTEST_DDRLAT `` and the SDRAM pins idle. T15 is the SDRAM bench.
   - **Scaler load.** The scaler's share of the port depends on its input frame, so `ddrlat` does not show
     MemTest's picture. It outputs N64's shapes on MemTest's 27 MHz video clock: 640x480 at 59.94 Hz and
     320x240 at about 60 Hz, switchable, with the N64 build's `ascal` macros (§4.2). For P5 it also publishes a
     "Clean HDMI"-shaped framebuffer: `FB_EN`, format `5'b00110`, stride 4096, base `0x3100_0000`
     (`N64.sv:196-202`). RESULTS.md records the scaler's input size for every run.
   - **Phases.** Every phase checks its data. Each runs on `DDRAM2` and on `DDRAM`.
     - **P1 reads**, one in flight, random word addresses in 8 MB, burst lengths 1, 2, 4, 16, 32, 96, 176, 255,
       65,536 samples each. Per length: min, max and sum of RD-accepted to first word and to last word, in
       `clk_2x` cycles. For lengths 1, 2 and 4 also a histogram of RD-accepted to last word, in 1-cycle bins
       from 0 to 126 and one bin for the rest. From it: mean, p50, p99 and the fraction of reads over G1's
       L_floor.
     - **P2 single-beat writes**, issued as DDR3Mux issues them (one command, one idle cycle): 2^20 writes at
       sequential and at random addresses; writes accepted per second and cycles spent with BUSY high.
     - **P3 read after writes**: 16 single-beat writes to one 32-byte line, then a 4-word read of it.
     - **P4 N64 mix**: 32 colour writes, 32 Z writes elsewhere, one 32-word read, four 4-word reads, one 96-word
       read. Cycles per round, mean and maximum over 4096 rounds, at 320x240 and at 640x480.
     - **P5 A-port coupling**: P4 on B while a framebuffer-shaped stream runs on A (sequential single-beat
       writes, 9.2 M a second, into the published framebuffer, with the scaler reading it). Three ways: no A
       stream; the A stream straight through the in-order master; the A stream through a 1024-deep posted
       FIFO. It reports P4's cycles per round for each, and the FIFO's highest fill and overflow count. That is
       the cost of §2.2's coupling and the sizing of §2.3's buffer.
   - The same source builds for the DE10 (no `DDRAM2`, so P1-P4 on `DDRAM` only) and gives the DE10 column
     directly, with the same statistics.

**Gate G1, simulation only: the floor at the port.** A GHDL bench of `memorymux` + `DDR3Mux` with a DDR model of
programmable latency L. It reports:

- per read size 1, 2 and 4 with `FASTRAM` 0: the largest L for which `mem_done` timing equals the L = 4 run.
  That is L_floor. It replaces the INFERRED 24-26 above;
- per read size with `FASTRAM` 1: `mem_done` time against L. There is no floor in this mode, so the table is
  the CPU's cost per cycle of L;
- cycles per RDP span read, VI line fetch and RSP DMA against L. These have no floor in either mode.

**Decision table.** Statistics are of P1's 4-word read, RD-accepted to last word, unless a row says otherwise.
"The DE10's" means the same statistic from the DE10 build of `ddrlat`. M is a margin the owner states (§8);
5 % is proposed.

| # | G0/G1 result | Action |
|---|---|---|
| 1 | DDRAM2's p99 is at or under L_floor, its P2 rate is at or above the DE10's, and row 3's test passes | Split and port-A buffer (§2.3). Nothing else. |
| 2 | Mean or p99 is over L_floor, but both are at or under the DE10's, and row 3's test passes | The same. The DE10 is no better. |
| 3 | The RCP test, required by rows 1 and 2: DDRAM2's P4 cycles per round are at or under the DE10's times (1 + M); and G1's RDP-span and RSP-DMA cycles at DDRAM2's mean L are at or under the same figures at the DE10's mean L times (1 + M) | If it fails: T21a, then T21b, or the fallback build with RDRAM on `DDRAM` behind the port-A buffer. Chosen and measured again with `ddrlat` **before the first board run of a game build (T16)**. |
| 4 | Mean or p99 is over both L_floor and the DE10's | T21a, then T21b, measured again after each. If still over: ship, state the measured mean, p99 and fraction over the floor in the README, owner decides. |
| 5 | `DDRAM` (HPS) is better than `DDRAM2` on mean, p99 and P4 under the N64-shaped scaler load | Report to the owner before going further. The split parameters can keep RDRAM on A, and the build drops `MISTER_DE25_DDRAM2` (saves about 1,930 ALMs, FW:docs/DE25.md:436-437). |

- The maximum decides no row: on any DRAM it is over the floor. G0a's and P1's maxima are recorded only.
- No RTL task waits for G0. T11 and T11b close on their benches. The first fit (T13) is built with DDRAM2, the
  larger configuration.
- The row reached is written to `de25/bench/g0-decision.md`. T16 and T21 wait for that file.

### 2.5 Mitigations (conditional, T21)

- **T21a, write combiner (core side, DE25 only).** A small module between `ddr3_*` and the split. It merges
  consecutive single-beat writes whose word addresses are sequential inside one 32-byte beat into one burst of
  up to 4, with per-beat byte enables. It flushes before any read, before a non-sequential write, and after
  2 idle cycles. Order of every byte is unchanged, so the core cannot tell. `ddr_axi4` packs a burst's words
  into one beat (FW:sys/de25/ddr_axi4.sv header, "Shape"), so up to 4 writes cost one transaction.
- **T21b, shorter read path (framework side).** One experiment with `de25_lp4b_probe`, then a framework change
  if it pays: the controller's AXI clock faster than 100 MHz (`s0_axi4_clock_in`,
  FW:sys/de25/de25_lp4b.sv:113), to see whether the 24 cycles are cycles or nanoseconds. This is work in the
  framework tree, then re-imported. It is not N64 RTL. Only this experiment counts as a mitigation in the
  decision table.
  - **Dropped: a same-clock `ram1` port.** The EMIF's AXI clock is the shell's 100 MHz `clk_ddr_f`
    (FW:sys/de25/sys_top_de25.sv:2713). N64's DDR side must be `clk_2x`, 125 MHz, in one PLL with `clk_1x`
    and `clk_93` (§3.1), and the core PLL has no free output (FW:docs/DE25_PLL.md:56-59). A same-clock port
    would need the EMIF on the core's `clk_2x`. The memory controller outlives warm reboots
    (FW:docs/DE25.md:434-435); it cannot depend on a core PLL that is rebuilt at every load. It would also
    change the shell for every core.
  - A framework study, not a task here: fewer synchroniser stages in `ddr_axi4`'s two crossings. It needs a
    new skew analysis of the twelve groups (FW:sys/de25/ddr_axi4.sv:118-123).
- **T21c, burst romcopy.** The ROM copy reads one 8-byte word at a time from `DDRAM` (`rtl/savestates.vhd:279-296`)
  and each needs two SDRAM writes. INFERRED: 64 MB takes several seconds on a contended port. If board test B4
  shows more than 2x the DE10's load time, give the copy 16-word reads behind a generic that defaults to 1.
  Load time only; no emulation effect.
- **T21d**: the framebuffer on DDRAM2 (§2.2).
- **"DDR3 Delay" is not a parity tool.** Revision 1 proposed the same delay value on both boards to make DDR
  timing equal. The code does not support that:
  - The largest setting is index 13 (`N64.sv:373`). `slowcnt` is then 13*8 + burst count, about 104 + n
    `clk_2x`, 0.85 µs (`rtl/DDR3Mux.vhd:303`). DDRAM2's measured longest read is 2.2 µs at the controller
    (BR:docs/de25-memory-interfaces.md:129). Such a read overruns the counter: error bit 3 is set and the
    completion is not pinned (`rtl/DDR3Mux.vhd:393-397`).
  - The delay pads reads only. Every write is dispatched on `ddr3_BUSY = '0' or ddr3_WE = '0'`
    (`rtl/DDR3Mux.vhd:276, 436`), with the RSP and PI FIFOs ahead of reads (`rtl/DDR3Mux.vhd:278-296`). Write
    back-pressure differs between the DE10's DDR3 and `ddr_axi4`, and it moves the start of reads.
  - VCLK differs too: +86.5 ppm NTSC against a3139ec's DE10 value (§3.2). INFERRED: VI interrupts drift
    against the CPU clock, so a 5-minute demo is not equal frame for frame.
  - **Parity with the DE10 cannot be checked bit for bit or frame for frame on hardware.** B8 is a statistical
    comparison.
  - Not planned: a debug generic that also pads writes (a shared VHDL change; owner's approval and a bench),
    or a wider slow counter on the DE25 (no use: the DE10 release cannot match it).

### 2.6 Calibration and reset

- LPDDR4B calibrates after every core load, 1.19 s on the bench; its content is then undefined, not zero. The
  shell holds the core's `RESET` until it serves, and for good if it fails
  (FW:docs/DE25.md:419-426, FW:sys/de25/sys_top_de25.sv:1145).
- `N64.sv:284` ORs `RESET` into the core's reset, so the core simply starts 1.2 s later.
- **Downloads during the hold.** `RESET` is `~init_done | hps_hold | reset_req | ~cram_ok_lw`
  (FW:sys/de25/sys_top_de25.sv:1145). Two conditions are inside it, and they differ for the DDR ports.
  - *LPDDR4B not yet serving, the host's reset request already released.*
    - Port A serves: its `ddr_axi4` port is reset only by `rst_ram` (FW:sys/de25/sys_top_de25.sv:561, 2819),
      not by `RESET`. Port B holds `DDRAM2_BUSY` (FW:docs/DE25.md:416-418).
    - `rtl/savestates.vhd:238-250` tests `romcopy_latched` before `reset_in`. A cart download that ends now
      starts the ROM copy at once, reading the fastload area on port A (`rtl/savestates.vhd:242, 289`).
    - With the split not reset (§2.3) those reads complete. Revision 1 reset the split from `RESET` and would
      have hung here.
    - The PIF ROM writer has no reset term (`N64.sv:533-552`), and the SDRAM controller is initialised by
      `~pll_locked` only (`N64.sv:671`).
    - INFERRED: the load completes. T11's bench proves the DDR side.
  - *The host's reset request high* (`reset_req`: latched at every rise of `reset` and cleared only by the
    host, FW:sys/de25/sys_top_de25.sv:1160-1165).
    - Both ports then take a command and answer it as one outside the window: a write is dropped, a read
      returns zeros. Words already owed are still delivered (FW:sys/de25/ddr_axi4.sv:53-57;
      FW:sys/de25/sys_top_de25.sv:2642, 2660).
    - A ROM copy started now would copy zeros. On the DE10 the same read gets no data at all
      (FW:sys/de25/ddr_axi4.sv:62-63). So the rule for the host is the DE10's: release the reset request
      before the frame that ends a cart download (H5).
- **A host reset during play** almost always lands on a pending VI or CPU read. The owed words still arrive
  (above), the split counts them because it is not reset, and DDR3Mux leaves `WAITREAD`. T11's bench has this
  case.
- **Undefined RDRAM content** is also the DE10's condition after a core load. No clear is added.
- **Warm reboot.** `de25_lp4b` drains before resetting (FW:docs/DE25.md:434-435). Nothing for the core to do.
- **Host.** Wait for `SHELL_STAT` bit 3 (ready) or 4 (failed) after a load before starting the cart load, and
  report bit 4 to the user (FW:docs/DE25.md:422-426).
- **Core reset in the middle of a burst.** DDR3Mux's state machine has no reset; its one reset port clears the
  RSP FIFO (`rtl/DDR3Mux.vhd:50-118`, `:94`). `ddr_axi4` finishes every AXI burst whatever the client does
  (FW:sys/de25/ddr_axi4.sv:50-52).

### 2.7 Savestates and cheats: what the host sees

- **Savestates.** Saving is disabled in the core (`N64.sv:826`); loading is wired (`N64.sv:827`). The host fills
  the slot at `0x3C00_0000` in HPS memory; the core's SS client reads it (port A) and writes RDRAM (port B).
  The split handles it as for PSX. The host's code is the DE10's with the DE25 address translation
  (core address + `0x8000_0000`, FW:docs/DE25.md:332). If saving is ever enabled the same holds in reverse.
- **Cheats.** Stock Main pokes RDRAM at `0x3000_0000` in HPS memory (MAIN:support/n64/n64.cpp:1574). With RDRAM
  on DDRAM2 those pokes would land in unused HPS memory and do nothing.
  - Phase 1: the DE25 `CONF_STR` omits the `C,Cheats;` and `O[103]` lines (`N64.sv:302-303`). Cheats are listed
    as missing in the README.
  - Phase 2 (T22): build `MISTER_DE25_DDRAM2_CPU` (about 880 ALMs, FW:docs/DE25.md:437). The host Main maps RDRAM
    at CPU `0x4000_0000 + 0x3000_0000 = 0x7000_0000`. Each poke costs 0.5-0.9 µs (FW:docs/DE25.md:427-429),
    which cheats can afford. Only if the fit has room.

### 2.8 SDRAM

- Same controller, same clock (62.5 MHz), CL2, burst 2 (`rtl/sdram.sv:71-77`).
- **tRCD is already 2 clocks**, 32 ns: ACTIVE in `STATE_IDLE`, a NOP in `STATE_WAIT`, READ or WRITE in
  `STATE_RW1` (`rtl/sdram.sv:231, 261-272`). The NES failure (1 clock, FW:docs/DE25.md:54-57) does not apply.
- **Both chips are used**: `chip <= ch1_addr[26]` (`rtl/sdram.sv:225`), matching the board's two 64 MB parts
  (FW:docs/DE25.md:34-36).
- **Read sample point**: the first word is taken from the pins 3 clocks after READ (`rtl/sdram.sv:138-142,
  272`), the same point as MemTest's and NES's controllers (BENCH:memtest-sweep-20261207/RESULTS.md, last
  bullet).
- **Clock phase.** The DE10's 11556 ps (`rtl/pll/pll_0002.v:40-41` (r)) is not evidence here
  (FW:docs/DE25_PLL.md:341). First guess, INFERRED:
  - With this sample point the lower edge of the clean window is set by data hold and sits a fixed time below
    the clock period. At 85.9 MHz (11.64 ns) it lay between 2.9 ns (fails) and 4.4 ns (clean)
    (BENCH:memtest-sweep-20261207/RESULTS.md table), so the fixed time is 7.3-8.7 ns.
  - At 62.5 MHz (16 ns) the lower edge is then 7.3-8.7 ns, which is 164-196 degrees. **180 degrees (8000 ps)
    is on that edge and is a poor first choice.**
  - The upper edge is the command's hold at the chip, near 14-15 ns.
  - Start at **11500 ps (259 degrees)** and sweep 8000, 9500, 11500, 13000, 14500 ps (T15). The centre of the
    clean range goes into `de25/core_mhz`.
- **Pin and clock changes** (T09): `SDRAM_DQ` becomes a wire driven from `dq_out`/`dq_oe` registers for both
  write beats (`rtl/sdram.sv:26, 152, 266, 283`), as PSX did (PSX:rtl/sdram.sv:134-139, 343-345 (r)); the clock
  leaves through `de25_sdram_clk`; `init` is the lock synchronised by 2 flops into `clk_1x`;
  `reg [3:0] state = STATE_STARTUP` (`rtl/sdram.sv:117`) moves to module scope.
- **Channel 2** (GB ROM download) loses to channel 1 (`rtl/sdram.sv:219, 237`). §4.3 makes its wait a real
  handshake on the DE25.
- **Request capture.** Requests are levels on the controller's own clock (`ch1_rq <= ch1_rq | ch1_req`,
  `rtl/sdram.sv:122`). There is no cross-clock capture of the kind that failed in PSX
  (BENCH:psx-sdram-writeup.md:174-273 (r)).

### 2.9 Block RAM

No placement change. The primitives change (§5.4). The recon census puts N64 at roughly 110-150 M20K
(INFERRED from generics). With the shell (50), DDRAM2 (29), the port-A buffer (about 6) and the configuration
string in block memory (about 4, §5.1) that is about 200-240 of 358.

## 3. Clocks

### 3.1 Core PLL: exact, from 50 MHz, and the cascade's upstream

`python3 -I de25/tools/pll-search.py 62.5 93.75 125 62.5@11500ps` (run by the lead with `@8000ps`; the phase
does not change the counters):

```
outputs 62.500000 93.750000 125.000000 62.500000 MHz    ppm +0.00 +0.00 +0.00 +0.00
e.g. M 60, N 1, C 48 32 24 48, VCO 3000 MHz
```

`de25/core_mhz`:

```
62.500000 93.750000 125.000000 62.500000@11500ps
```

| Output | Net | MHz | Error | Use |
|---|---|---|---|---|
| 0 | `clk_1x` | 62.5 | 0 ppm | RCP, SDRAM controller, `hps_io` (`N64.sv:216, 464, 672`) |
| 1 | `clk_93` | 93.75 | 0 ppm | CPU (`N64.sv:217`) |
| 2 | `clk_2x` | 125 | 0 ppm | DDR side, `DDRAM_CLK`, `DDRAM2_CLK` (`N64.sv:218, 764`) |
| 3 | `SDRAM_CLK` | 62.5 at the swept phase | 0 ppm | the pin, through `de25_sdram_clk` |

- All four fabric outputs of the core site are used; four is the limit (FW:docs/DE25_PLL.md:56-59).
- The three logic clocks must stay in one PLL and be timed as related: `rtl/n64top.vhd:548-563` samples a
  `clk_1x` toggle in `clk_2x` with no synchroniser, and `N64.sdc` cuts only the video clock.
- Site `IOPLL_X63_Y0_N91`. Wrapper `de25/rtl/pll.sv`: the DE10 module's name and ports around `de25_pll_core`,
  with the `por` counter (PSX:de25/rtl/pll.sv:37-56 (r)), reference `CLK_50M`.
- **The core PLL takes no cascade for its own clocks**, which are exact. It is the upstream of the NTSC video PLL
  (§3.2): generated with `gui_enable_upstream_out_clk`, `outclk_0` (`clk_1x`) also the NTSC PLL's reference.
  Its counters, site and phase are unchanged by that.
- Route A (2026-12-18): `CLK_50M` is BF23's `clk50`, which no Si5332 trim reaches. Counters, site and ppm are
  unchanged (both board pins are 50 MHz from one Si5332 VCO).

### 3.2 Video clock (VCLK): a cascade for NTSC, two fixed PLLs, one selector

VCLK clocks VI scan-out and the AI DAC timer (`rtl/AI.vhd:262-290` (r)), so its error is the error of the field
rate and of the audio pitch. The DE10 retunes one fractional PLL (`N64.sv:223-282`). The DE25 has no retune and
no fractional PLL (FW:docs/DE25_PLL.md:42-44).

**Owner's decision (2026-12-18, §8 item 2):** VCLK as accurate as route A allows, with extra PLLs if they help, and
never less accurate than the DE10. Built: NTSC cascaded from the core PLL, and a third PLL for MPAL.

Targets are the console's true values, which upstream adopted in eb5554a. All ppm figures are `pll-search.py`
output (log: `/mnt/source/n64-pll-out/pll-search.log`); the DE10 columns are arithmetic from its fractional words.

| Rate | Target (MHz) | File and value | Counters | DE25 error | DE10 a3139ec | DE10 after T20 (eb5554a) |
|---|---|---|---|---|---|---|
| NTSC | 48.6818182 (1071/22) | `de25/vid_casc` `0 229 6 49` | `clk_1x` 62.5 / N 6 x M 229, VCO 2385.42, / C 49 | **+3.18 ppm** (48.681973) | 48.680000, -37.35 ppm | 48.6818182, -0.000003 ppm |
| PAL | 49.65653 | `de25/vid_alt_mhz` `49.655172` | M 288, N 5, C 58, VCO 2880 | **-27.34 ppm** | 49.650000, -131.50 ppm | 49.6565300, +0.000002 ppm |
| MPAL | 48.6283217 (6953.85/143) | `de25/vid_alt2_mhz` `48.627451` | M 248, N 5, C 51, VCO 2480 | **-17.91 ppm** | none (no MPAL) | 48.6283217, -0.000005 ppm |

- The DE10 column after T20 is recomputed from `N64.sv`'s `VCLK_DSM_NTSC`/`_PAL`/`_MPAL` (3275888692, 4029432661,
  3234530860) with `rtl/pll2/pll2_0002.v`'s M 8, C 9 (5 + 4) and 50 MHz: f = 50 x (8 + K / 2^32) / 9.

- **Against the DE10 the port is built from (a3139ec)**, every rate is closer: NTSC 11.8 times, PAL 4.8 times,
  and MPAL exists where a3139ec has none. **Against the DE10 after T20** (32-bit fractional words, under 0.001 ppm)
  every rate is further off, by 3 to 27 ppm. No route-A layout reaches sub-ppm for all three: that needs three
  cascades, and the board has one (§3.3). It is inside a
  crystal's own tolerance (about ±50 ppm, FW:docs/DE25_PLL.md:211-216). 27 ppm is 0.1 s an hour.
- **NTSC: a cascade from the core PLL** (FW 7c9ca80, FW:docs/DE25_PLL.md 2.5). `de25_pll_core` is generated as an
  upstream (`gui_enable_upstream_out_clk`) and `de25_pll_vid` takes its `outclk_0`, `clk_1x`, as reference, with
  `permit_cal` on the core PLL's `locked` and the core IOPLL's own reset (`por`), the order PSX's `core_up`
  cascade runs in on the board. The core PLL's counters, site, phase and outputs are unchanged. All three core
  clocks give +3.18 ppm (`pll-search.py`). Fit 3 cascaded from `clk_93`, and every `clk_93` transfer carried
  0.740 ns of clock uncertainty (other pairs 0.060), failing the relay's phase sampler (ROUTEA-NOTES, fit 3). The
  reference is now `clk_1x` (M 229, N 6, C 49, 10.42 MHz phase detector), to show in one fit whether the
  uncertainty follows the cascade. The reference is BF23 through the core PLL, so no Si5332 trim reaches it.
- **PAL and MPAL** are fixed IOPLLs at HVIO sites on `PLL_REFCLK`/`PLL_REFRST` (BF23, never trimmed; never
  `CLK_50M`, FW:docs/DE25_PLL.md:121-133). Both use a 10 MHz phase detector (N 5), as `pll_pix` (297/5/20) does
  on the board. PAL's fallback if ipgen refuses it or it does not lock: `49.659864` (M 146, N 3, +67.14 ppm);
  MPAL's: `48.632812` (+92.35 ppm).
- **VCLK is the core's own clock**, not the HDMI pixel clock: it sets N64's field rate and audio pitch, as on the
  DE10. Route A's pixel path (`pll_pix` on V16, the Si5332 trim, `vsync_adjust=2`) is after the scaler and may
  not clock it (FW:docs/DE25-VIDEO-INTERFACE.md section 9).
- **Switching** (`de25/rtl/pll2.sv`): all three PLLs run all the time and `de25_clkmux4`, Altera's clock-control
  block with four inputs and glitch-free switchover, selects one. Inputs 0, 1, 2 are NTSC, PAL, MPAL; input 3 is
  tied low and never selected (select 3 maps to NTSC, as the DE10's `cfg_block` default does), since a
  glitch-free switch away from a stopped clock never completes. The select may come from any clock domain; the
  output stops low between two rates, so no runt pulse reaches the core. Its enable is a 2-flop register on
  `CLK_50M`, so stage 2 sees no edge before the release.
- **Against the DE10's switching.** The DE10 rewrites its PLL (`cfg_block`: M, C and K through `pll_cfg_small`) on
  every change of region; VCLK is disturbed while the PLL relocks. The DE25 switches between running clocks: a
  stop of a few cycles, never a short pulse. Same trigger, same three rates; a region change in the middle of a
  game is UNMEASURED on both (FW:docs/DE25_PLL.md caveat 11).
- **The select** (since T20): `pll2_region` is `status[80:79]`, the region the DE10's `cfg_block` reads. The MPAL PLL
  is built only with `N64_DE25_MPAL`, which `N64_DE25.qsf` sets with its site line (fit 2: an IOPLL with no used
  output fails, Error 19252). Without the macro input 2 is tied low and select 2 maps to NTSC (`n64_elab` p1-nompal).
- The DE10's `pll2`, `pll_cfg_small` and `cfg_block` (`N64.sv:223-282`) go under `` `ifndef MISTER_DE25 ``.
- **Every `locked` (core, NTSC, PAL, MPAL) reaches the error overlay.** An unlocked IOPLL still makes a clock, and
  the shell has no lock status word (FW:docs/DE25_PLL.md:241-243).
  - `status_in` is no carrier. `status_set` is tied to 0 (`N64.sv:489`), so it never reaches the host, and it
    is the saved option word (`N64.sv:431`), so lock bits there would overwrite user settings.
  - Carrier: error-overlay bit 31, set while any of the four is not locked (§5.6, T25). B1 reads it from a
    screenshot with "Error Overlay" on.

### 3.3 The alternatives, and why this one

| Option | NTSC / PAL / MPAL (ppm) | Verdict |
|---|---|---|
| **Chosen: NTSC cascaded from the core PLL's `clk_1x` (`clk_93` until fit 3), PAL and MPAL on HVIO PLLs** | +3.18 / -27.34 / -17.91 | 9 of 11 PLLs. The core PLL keeps its site, counters and SDRAM phase. Needs the framework feature of FW 7c9ca80 |
| One PLL each from 50 MHz, no cascade | +49.14 / -27.34 / -17.91 | NTSC less accurate than a3139ec's -37.35: refused by the rule. It is the fallback if the cascade fails ipgen or the fit (`de25/vid_mhz` `48.684211`, `pll_vid` at `IOPLL_X63_Y0_N0` on `PLL_REFCLK`) |
| NTSC cascaded from `pll_up` on BF23 (the old T26: `63 1 20 17 1 55`), PAL from the same downstream, MPAL on HVIO | 0.00 / -21.66 / -17.91 | Not built. `pll_up` and its downstream need both free IO96B sites (`N0`, `N91`; the LPDDR4B holds `N84`), so the 4-output core PLL moves to an HVIO site on `PLL_REFCLK` with 3 gated clocks. Bank 6F reaches one clock gate (Error 175001, FW:docs/DE25_PLL.md:121-123); `SDRAM_CLK` from an HVIO site is untried, and T15's phase sweep would start again. PAL then has to be a second output of the NTSC downstream (`289 5 10 189 22 51 50`), as every HVIO site is taken. Costs fit and the measured SDRAM clock for 3 ppm |
| The same, without the third PLL | 0.00 / -27.34 / +1100 | MPAL less accurate than T20's DE10 by 1100 ppm, and the same move of the core PLL |
| The core PLL as upstream, with the cascade made exact | not possible | An exact NTSC from 62.5, 93.75 or 125 MHz needs M = 1071 or more (limit 320); a fifth output for a dedicated reference fails at `N91` (four outputs, Error 175006) |
| PAL or MPAL on the cascade instead of NTSC | NTSC +49.14 | NTSC is the rate that broke the rule; the cascade's gain is largest there |
| NTSC and PAL, or NTSC and MPAL, from one VCO | -80/-487 at best (reference 62.5 MHz) | No: MPAL/NTSC is exactly 909/910 |
| A second cascade | | No: one per project, and the IP refuses a PLL that is both ends |
| One fixed clock with a fractional clock enable in VI and AI | sub-ppm for all regions | Changes core RTL and the clock structure; rejected for a port that must track the DE10 text |

The `pll_pix` cascade (old T26 first form) is refused on route A: no core clock from `pll_pix`.

### 3.4 MPAL (after T20)

- MPAL keeps NTSC geometry and differs only in VCLK, 48.6283217 MHz (c386c40).
- **Decision (2026-12-18): a third PLL**, `de25_pll_vid_alt2` at 48.627451 MHz (-17.91 ppm), at
  `IOPLL_X106_Y2_N346`, the HVIO site the NTSC PLL left, and input 2 of `de25_clkmux4`. It replaces the earlier
  plan of running MPAL on the NTSC PLL (+1100 ppm).
- Built since T20 (§3.2, "The select").

### 3.5 What is dropped

- Run-time retune of VCLK: replaced by the two fixed PLLs. Nothing else in the core retunes
  (`N64.sv:252-282` is the only `pll_cfg` use). There is no fast-forward clock to lose.
- Nothing of VCLK: MPAL has its own PLL since 2026-12-18 (§3.4).
- Board-wide, not N64-specific: no direct video; `direct_video` stays wired and reads 0. Before route A the
  output was fixed 1080p60 at 60.000 Hz. Route A makes `pll_pix` follow the host's video mode
  (`vsync_adjust=1`) and, with `vsync_adjust=2`, trims V16 so the output frame follows the core's
  (FW:docs/DE25-VIDEO-INTERFACE.md sections 2-5). Only the output side moves; VCLK does not. N64's 59.94 Hz
  is -1000 ppm from 60 Hz, inside the trim's ±2000 ppm window (INFERRED; the host Main must drive it).

### 3.6 Constraints

`N64_DE25.sdc`, modelled on PSX:PSX_DE25.sdc:9-20:

- core PLL clocks asynchronous to both video clocks;
- the three video clocks logically exclusive (NTSC is derived from `clk_1x` through the cascade, and still cut);
- a false path into `sdram_init_sr[0]`;
- nothing between `clk_1x`, `clk_93` and `clk_2x`: they stay related, as on the DE10 (`N64.sdc` has no such cut);
- the datacache relay's two named constraints (§5.4), and nothing else between `clk_93` and `clk_2x`.

## 4. Interconnect

### 4.1 What N64 puts through `hps_io` today

- `hps_io #(.CONF_STR(CONF_STR), .WIDE(1))`, `VDNUM` 1, `BLKSZ` 2, on `clk_1x` (`N64.sv:462-464`).
- **Bulk data does not go through it.** The cart ROM, IPL, disk and savestates are written by the host CPU into
  DDR; `ioctl` carries the start, the size and the end (`N64.sv:604-621`).
- Streamed downloads: PIF ROMs, index 0 and `0x40`, into block RAM (`N64.sv:533-552`); the Game Boy ROM, index 2,
  into SDRAM channel 2 (`N64.sv:622-635`).
- One block slot carries every save: cart save then pak data, 512-byte blocks, at most 512 blocks
  (`rtl/savemem.vhd:97-102, 183-232` (r)). Stock Main splits it over up to five files
  (MAIN:user_io.cpp:3338, MAIN:support/n64/n64.cpp:562-585).
- Pads: `joystick_0..3`, `joystick_l_analog_0..3` (`N64.sv:494-497`), mouse, keyboard, rumble out
  (`N64.sv:499-502`). `status_set` is tied to 0 (`N64.sv:489`).

### 4.2 Macro sets

**Phase 1, the first board build.** What the board has shown for each carrier:

- **LW PAD.** NES plays with a pad on a build with LW pads (FW:docs/DE25.md:561). PSX ships without the SPI pad
  arms (PSX:PSX_DE25.qsf:54), so its pads went over LW (INFERRED).
- **OCRAM OSD.** PSX ships without the SPI OSD row writes (PSX:PSX_DE25.qsf:55) and was operated on the board
  (FW:docs/DE25.md:562), so its OSD went over the ring (INFERRED).
- **`MISTER_OCRAM_FIO` is hardware-unproven.**
  - It is PROVISIONAL (FW:docs/OCRAM_MAILBOX.md:62).
  - NES's release notes list its OCRAM download and OSD with RUN raised as untested (FW:docs/DE25.md:620-621).
  - The bench log shows an OCRAM session up for PSX (BENCH:bench-log.md:398) and no download over ring 1.
  - No macro removes the SPI download arm, so on NES and PSX a ROM load may have gone over SPI unnoticed.
  - Board test B3a proves the carriers for N64.

```
MISTER_DE25  MISTER_LW  MISTER_DE25_VIDEO
MISTER_DE25_DDRAM2                      # with IP_FILE de25/ip/de25_emif_b.ip and de25_lp4b_pins.tcl
MISTER_LW_PAD                           # 4 pads and 4 left sticks
MISTER_OCRAM  MISTER_OCRAM_OSD          # OSD rows over ring 3
MISTER_OCRAM_FIO  MISTER_OCRAM_FIO_GAP=5   # PIF ROMs, GB ROM, download frames
MISTER_FB  MISTER_DOWNSCALE_NN  MISTER_DISABLE_ALSA      # N64.qsf:54-66
MISTER_DISABLE_YC  MISTER_DISABLE_VGA_SCALER  MISTER_DISABLE_DOWNSCALE   # no analog out; source never exceeds 1080p
```

**Phase 2, added one at a time when the host Main serves it and the fit has room.**

```
MISTER_OCRAM_SECTOR_SLOT=1  MISTER_OCRAM_SECTOR_FRAME=128  MISTER_OCRAM_SECTOR_GAP=2  MISTER_OCRAM_BLKSZ=2
MISTER_OCRAM_MOUNT0_SLOT=0  MISTER_OCRAM_MOUNT_FRAME=128        # saves (T19)
MISTER_OCRAM_EVT                                                # rumble as RUMBLE records
MISTER_LW_KBM                                                   # mouse and keyboard as PAD stores
MISTER_DE25_DDRAM2_CPU                                          # cheats (T22)
```

**Never in a release build, unless the owner picks §5.1's lever 6:** `MISTER_DISABLE_SPI_PAD`, `_OSD`, `_BLK`,
`_EVT`, `_KBM`. They remove the link's arms (FW:docs/OCRAM_MAILBOX.md:65-68). Keeping the arms is the fallback
for pads, OSD, streamed downloads and saves: a host that binds no tier drives those over the SPI link as stock
Main drives the DE10 core. It is no fallback for the bulk paths (§4.3). B3a uses a test-only build with two of
these macros to prove the carriers.

**Not built:** `MISTER_LW_EVT` (the core writes no status, and the board's host does not serve it,
FW:docs/DE25.md:327-328), `MISTER_LW_OSD`, `MISTER_LW_SECTOR_SLOT`, `MISTER_LW_SAVE*`, `MISTER_LW_LANE` (not
served on this board; LANE also conflicts with OCRAM FIO, FW:docs/OCRAM_MAILBOX.md:62).

`CONF_STR` field 1 becomes ``"N64;", `SYS_LW_CAPS "SS3C000000:1000000;"`` (FW:sys/emu_ports.vh:1-9,
`N64.sv:296`).

### 4.3 Per function

| Function | DE10 path | DE25 phase 1 | DE25 phase 2 | Fallback |
|---|---|---|---|---|
| Digital pads 1-4 | SPI | **LW PAD**, opcodes `0x02`, `0x03`, `0x10`, `0x11` | same | SPI arms stay |
| Left sticks 1-4 | SPI | **LW PAD**, opcode `0x1A`, index 0-3 (FW:docs/LW_BRIDGE.md:496-497) | same | SPI |
| Rumble (core to host) | SPI poll `0x?3F` | SPI poll over the link pair | `MISTER_OCRAM_EVT` RUMBLE records (FW:docs/OCRAM_MAILBOX.md:67, 356) | SPI poll |
| Mouse, RandNet keyboard | SPI | SPI | `MISTER_LW_KBM` (PROVISIONAL, FW:docs/LW_BRIDGE.md:79); legal here because `PS2DIV` is 0 | SPI |
| OSD | SPI | **OCRAM OSD** | same | SPI |
| PIF ROMs (index 0, `0x40`) | SPI stream | **OCRAM FIO** (hardware-unproven; B3a) | same | SPI |
| GB ROM (index 2) | SPI stream | **OCRAM FIO**, with the wait fix below | same | SPI |
| Cart ROM, IPL, 64DD disk bytes | host memcpy into DDR | host memcpy into the DDR aperture (HPS memory) | same | **none: blocked on H0 and H1** |
| Their start/size/end frames | SPI | SPI link (H3 in §4.5); FIO allowed under H3's rule | same | SPI |
| Saves (EEPROM, SRAM, Flash, paks) | SPI block slot 0 | SPI block slot 0 over the link pair | **OCRAM mount slot 0** | SPI |
| 64DD writes | host reads DDR | host reads the DDR aperture | same | **none: blocked on H1** |
| Savestate slots | host writes DDR | host writes the DDR aperture | same | **none: blocked on H1** |
| Cheats | host pokes DDR | not available | host pokes the DDRAM2 CPU window | none |

Decisions and their reasons:

- **Cart ROM, IPL and disk stay a direct memory copy.** That path is already the fast one: the host writes RAM.
  The OCRAM rings are about 60 KB in all (FW:docs/OCRAM_MAILBOX.md:603) and would be slower for 8-110 MB. The
  modern part on the DE25 is the aperture mapping, not a ring.
- **The bulk paths have a hard host dependency and no fallback.**
  - The core never takes ROM bytes over `ioctl` for index 1. It reads only `ioctl_addr` when the download ends
    (`N64.sv:604-608`).
  - The bytes arrive only if the host writes CPU address core + `0x8000_0000` (FW:docs/DE25.md:332).
  - Stock Main writes physical `0x3200_0000` and `0x30C0_0000` (MAIN:support/n64/n64.cpp:1614-1615). INFERRED:
    on this board those CPU addresses are not DDR. An untranslated host loads nothing, or touches a region
    where an unanswered access can hang the CPU (FW:docs/DE25.md:590-591).
  - H0 and H1 in §4.5 cover this.
- **64DD is not a mount.** Nothing in the core is a block device for the disk: PI_DD reads and writes sectors in
  DDR and leaves dirty markers for the host (`rtl/PI_DD.vhd:60-61, 860-935` (r)). It stays in `DDRAM`.
- **GB ROM over FIO needs one core change, DE25 only.** `ioctl_wait` is cleared every cycle (`N64.sv:588`) and
  set for one cycle with the second half-word (`N64.sv:631`), so it never holds the sender. SPI is slow enough
  to hide that. The FIO player strobes every GAP cycles and stops only while `ioctl_wait` is up
  (FW:docs/OCRAM_MAILBOX.md:521-526). INFERRED: at FIO speed a word can be overwritten while SDRAM channel 2
  waits behind channel 1. Under `MISTER_DE25`, `ioctl_wait` is held from the write request until
  `ramdownload_ready`. `FIO_GAP` 5 gives the one-cycle-late rise its margin, as in NES
  (NES_DE25.qsf:51-56 (r)). Download pacing only; no emulation effect.
- **Saves on an OCRAM mount slot (T19).** INFERRED to have run on the board in PSX: it ships both memory cards
  as mount slots with the SPI block arms removed (PSX:PSX_DE25.qsf:46-57), and an in-game memory-card save was
  written back to the SD card (FW:docs/DE25.md:562). With no block arm, that save can only have gone through
  the mount slots. FW:docs/OCRAM_MAILBOX.md:631-632 still calls the SECTOR tier and the mount slots "benched
  only ... not fitted, not run on hardware". That line is stale; the two framework documents disagree. N64
  differs from PSX in three ways, each to be benched before a build:
  1. A mount slot needs the SECTOR tier (`ocram_mount_needs_MISTER_OCRAM_SECTOR_SLOT`, FW:sys/hps_io.sv:400-403),
     and N64 has no disc. Use a placeholder: `hps_io` `VDNUM(2)` under `MISTER_DE25`, SECTOR slot 1 with
     `lw_blk_mux`'s `core_req` tied to 0. INFERRED legal; FW:Template.sv:276-291 is the hookup to copy.
  2. Geometry is BLKSZ 2, 128 words; PSX ran BLKSZ 3, 256 words.
  3. The core steps its LBA on the ack's rise and uses its own buffer, not the Template's reader
     (`rtl/savemem.vhd:163-167, 263-267, 295-315` (r)). GAP 2 covers one registered read stage
     (FW:docs/OCRAM_MAILBOX.md:485-487).
- **Rumble.** `MISTER_OCRAM_EVT` is PROVISIONAL and benched only (FW:docs/OCRAM_MAILBOX.md:631-634). It is safe
  to build because the SPI reply stays. It goes in when the host Main binds `H_BIND` bit 8.
- **Analog over LW** has been validated on the DE10 only (FW:docs/LW_BRIDGE.md:999-1002 (r)). Board test B6
  covers the DE25.

### 4.4 Core-side changes this needs

All in `N64.sv`, all under `MISTER_DE25`:

1. the emu port include (also needed on the DE10, §1.1);
2. `` `SYS_LW_CAPS `` in field 1; the cheat lines removed (phase 1); `CONF_STR_BRAM(1)` on `hps_io` (§5.1);
3. the `ioctl_wait` hold;
4. phase 2: `VDNUM(2)`, the `sd_*` arrays widened to 2 slots, `lw_blk_mux` (placeholder) and `lw_save_mux` on
   slot 0 with `core_din` = `sd_buff_din` (FW:docs/OCRAM_MAILBOX.md:468-469).

`HPS_BUS` goes only to `hps_io` (`N64.sv:465`), so no other module widens.

### 4.5 What the host Main must do (dependencies, not work in this repository)

| # | Requirement | Why |
|---|---|---|
| H0 | Never run stock Main's N64 DDR code untranslated on this board | It writes physical `0x3200_0000` and `0x30C0_0000` (MAIN:support/n64/n64.cpp:1614-1615), which are not DDR here: nothing loads, or the CPU hangs (§4.3, INFERRED) |
| H1 | Translate every DDR load address: CPU = core + `0x8000_0000`. ROM `0xB200_0000`, IPL `0xB0C0_0000`, disk `0xB600_0000`, savestates `0xBC00_0000` | FW:docs/DE25.md:332-334 |
| H2 | Finish the memory copy, and make it visible in DDR, before the frame that ends the download | The core starts the ROM copy on the falling edge of `ioctl_download` (`N64.sv:604-608`). The aperture is mapped write-combining (BR:docs/de25-memory-interfaces.md:167), so a barrier is needed. INFERRED |
| H3 | Mount the save image while the cart download is still active, then end the download. Send N64's start/end frames on the link; if on ring 1, wait for `C_IDX[1]` before the link's mount | `bk_load` needs `img_mounted` during the download (`N64.sv:734`); the fabric does not order ring 1 against the link (FW:docs/OCRAM_MAILBOX.md:543-544) |
| H4 | Apply stock Main's N64 save split and merge to mount-slot REQUEST and WRITE records (phase 2) | MAIN:user_io.cpp:3338 |
| H5 | After a load, wait for `SHELL_STAT` bit 3 or 4 before the cart load; PIF ROM uploads may start at once. Release the reset request before the frame that ends a cart download | §2.6: under the reset request the DDR ports answer a read with zeros |
| H6 | Before any load: clear RUN, wait for `C_HELLO` = `0x51540000`. After any load or reset: enable PAD again | FW:docs/DE25.md:480-488, 319-323 |
| H7 | Cheats, phase 2: poke RDRAM at CPU `0x7000_0000`; until then offer none for this core | §2.7 |
| H8 | Retired at T20: c386c40's decode stores index `0x80` (`boot2.rom`) in the third PIF ROM slot | §1.2 |
| H9 | Do not rely on `vsync_adjust`, direct video, or the PLL words of command `0x20` | FW:docs/DE25.md:496-497 |
| H10 | The phase-1 OCRAM session: raise RUN, complete the hello, bind the OSD (`H_BIND` bit 11, in effect when `C_BIND` shows it), send the PIF and GB ROM downloads as ring-1 frames, and wait for `C_IDX[1]` before the next link word | FW:docs/OCRAM_MAILBOX.md:234, 244, 298-299, 543-544. If H10 is not met, the SPI arms carry this traffic and the core still works, but B3a fails |

- H0 and H1 have no fallback: without them no cart, disk or savestate loads. The rest of phase 1 falls back
  to SPI.
- T17 writes these out as `de25/HOST.md` for the host Main's author.

## 5. Fit, timing, `sys/` and Quartus Pro

### 5.1 Fit

- **No N64 fit report exists on disk** (recon searched `/mnt/source` and `~`). N64's DE10 area is unknown.
- Device: A5EB013BB23BE4SCS, 46,800 ALMs, 358 M20K, 188 DSP, 11 PLLs (PSX:output_files/PSX_DE25.fit.summary).
  The DE10 has 41,910 ALMs (r).
- Fixed costs, from measured figures where they exist:
  - The shell and the mailbox floor: the Template's DE25 fit is 9,692 ALMs without `MISTER_OCRAM` and 10,821
    with it, +1,129 (FW:docs/DE25.md:446-448). Which tiers that build had is not stated there.
  - The OSD tier alone measured 399 ALMs on the DE10, "about five times the first estimate"
    (FW:docs/OCRAM_MAILBOX.md:613-614). FIO is ESTIMATED at 110-150 ALMs (FW:docs/OCRAM_MAILBOX.md:62). LW PAD
    is ESTIMATED at 150-185 ALMs and one block (FW:docs/LW_BRIDGE.md:109); whether the Template's 9,692
    includes it is not stated.
  - DDRAM2: 1,930 ALMs and 29 M20K (FW:docs/DE25.md:436).
  - The split and the port-A buffer: small in logic, about 6 M20K (INFERRED).
- Sum (INFERRED): about 12.8K ALMs if the +1,129 already holds the OSD and FIO tiers, about 13.3K if it does
  not. Phase 1's tiers are then 1.1K to 1.7K ALMs. Revision 1's "0.8-1.0K" came from the ESTIMATED column and
  was too low.
- That leaves about **33.5-34K ALMs for N64's own logic** (INFERRED). PSX with the same fixed set is at 44,293
  ALMs, 95 % (PSX:output_files/PSX_DE25.fit.summary). Expect N64 to be as tight or tighter.
- **Get the number first (T13a).** One synthesis-and-fit of the DE25 revision as soon as it elaborates, before
  any tuning. Needs the owner's approval.
- **Levers, in the order to pull them:**
  1. `hps_io`'s `CONF_STR_BRAM(1)` under `MISTER_DE25`, with the DE10 instance line kept under `ifndef`. In
     from the first build (T10).
     - N64's `CONF_STR` is about 3.8 KB of source text (`N64.sv:295` on; size INFERRED), and the parameter is
       at its default 0 (`N64.sv:462`, FW:sys/hps_io.sv:68).
     - PSX did this for its 3,412-byte string (PSX commit 3ae7051, PSX:PSX.sv:510). The framework's figure is
       about -350 ALMs for 4 blocks (ESTIMATED, FW:docs/OCRAM_MAILBOX.md:86).
  2. Shell: `MISTER_DISABLE_ADAPTIVE` (FW:sys/de25/sys_top_de25.sv:918 (r)). YC, VGA scaler and downscale are
     already off in the phase-1 set.
  3. Phase-2 tiers stay out.
  4. `MISTER_DE25_DDRAM2_CPU` stays out (cheats stay missing).
  5. Core levers through new generics on `n64top`, default on: the FPS and error overlays
     (`rtl/VI_overlay.vhd`), then the "Clean HDMI" writer and its 1024x88 FIFO (`rtl/DDR3Mux.vhd:536-554`).
     Sized from the first report's per-entity area before choosing.
  6. Owner's decision: remove the SPI arms the tiers replace, `MISTER_DISABLE_SPI_PAD` and `_OSD` (and `_BLK`
     in phase 2), as PSX shipped (PSX:PSX_DE25.qsf:54-57). ESTIMATED -85, -36 and -60 ALMs
     (FW:docs/OCRAM_MAILBOX.md:86, 65, 66). The price is §4.2's fallback: a host that binds no tier can no
     longer drive the core at all.
  7. `N64_DE25_NO_APOST`: the port-A buffer out (about 6 M20K, little logic). It gives back §2.2's coupling.
  8. Last resort: drop `MISTER_DE25_DDRAM2` (RDRAM on the shared port). Owner's decision.
- M20K and DSP are not expected to limit (§2.9; PSX's DSP count fell from 122 to 81 on this device (r)).

### 5.2 Timing

- Clocks: 62.5, 93.75 and 125 MHz, related. The tightest related-edge spacing is 5.33 ns for
  `clk_1x` to `clk_93`, 8 ns for `clk_1x` to `clk_2x`, and 2.67 ns for `clk_93` to `clk_2x` (arithmetic on a
  32 ns common period).
- INFERRED: the DE10 design has no direct register path between `clk_93` and `clk_2x`. The caches pass
  addresses through `clk_1x` (`rtl/cpu_datacache.vhd:219, 227`) and data through two-clock RAMs. **The DE25 port
  adds exactly two such paths, both inside the datacache relay and both listed by name (§5.4).** T13's timing
  report must show no other.
- The CPU at 93.75 MHz is the known pressure point on the DE10 (`rtl/cpu.vhd:1066, 2143, 2217` (r)); the 64x64
  multiplier is single-cycle with unregistered inputs (`rtl/cpu_mul.vhd:32, 56-71`).
- Reference: PSX met 101.6 MHz on this device with 2.767 ns of slack (r). INFERRED: N64's clocks are reachable.
- Fitter settings start from PSX:PSX_DE25.qsf. `ALLOW_POWER_UP_DONT_CARE` is OFF on the DE25
  (PSX:PSX_DE25.qsf:26-28 (r)), unlike `N64.qsf:32`.
- Closure loop (T14): read the 20 worst paths per clock; seeds before RTL; no RTL retiming edits in shared VHDL.

### 5.3 `sys/` conflicts

- None to merge: N64 has no `sys/` edits of its own (§1.1). The framework's `sys/` replaces it whole.
- The guarded shared-file sites that apply are A, B, C, H, J, K and the emu ports
  (FW:docs/DE25.md:510-545). Site L does not: N64 instantiates no `video_mixer`.
- `de25/files_de25.qip` needs no shared video files beyond `de25.qip`.
- The DE10 revision must still compile after the `sys/` change (T02, a Quartus 17 build, owner's approval).

### 5.4 Quartus Pro replacements

| Item | Where | Problem on Agilex 5 | Replacement | Proof |
|---|---|---|---|---|
| `pll` | `rtl/pll/`, `N64.sv:210-219` | `altera_pll` | `de25/rtl/pll.sv` around `de25_pll_core` | ipgen log "Able to implement"; lock on the board |
| `pll2`, `pll_cfg_small`, `cfg_block` | `rtl/pll2/`, `rtl/pll_cfg_small.v`, `N64.sv:221-282` | fractional, retuned | `de25/rtl/pll2.sv` (§3.2); DE10 text under `ifndef` | same |
| `dpram`, `dpram_dif`, `dpram_dif_be` and the fourth entity of `rtl/dpram.vhd` | `rtl/dpram.vhd:7-300` | `altsyncram` `BIDIR_DUAL_PORT` is refused (FW:docs/DE25.md:126-133) | `de25/rtl/n64_ram_a5.{vhd,sv}`: same entities, generics and ports, dispatched by instance shape, started from PSX:de25/rtl/psx_ram_a5.{vhd,sv} | `tb/de25/n64_ram.sh` against Intel's models; `tb/de25/n64_ram_sites.py` checks every instance against the shape table |
| `RamMLAB` | `rtl/RamMLAB.vhd` | `altdpram` | inferred MLAB, asynchronous read (PSX:de25/rtl/psx_ram_a5.sv:300-312) | same bench |
| `Shiftreg` | `rtl/Shiftreg.vhd:30-69`, used in `rtl/RDP_pipeline.vhd:443, 446` (r) | `altshift_taps`, `M10K` hint | `de25/rtl/Shiftreg_a5.vhd`: same entity; inferred, same depth and `clk_en` behaviour | bench against Intel's model, both `USE_BRAM` values |
| `cpu_mul` | `rtl/cpu_mul.vhd:5-6, 26-32` | `altera_mult_add`; acceptance by Quartus Pro 26.3 is UNVERIFIED | `de25/rtl/cpu_mul_a5.vhd`: same entity; inferred 65x65 signed multiply, output registered, 1 cycle | bench against Intel's model: random and corner operands, both `sign` values |
| `RSP_divtable` | `rtl/RSP_divtable.vhd:89-90` | `ramstyle "M10K"` is an error (272006) | `de25/rtl/RSP_divtable_a5.vhd`: a copy with `"M20K"` | `tb/de25/n64_copies.sh` fails if the copy differs from the original in any other line |
| Unused files | `rtl/mem.qip:1-7`: `SyncRam*`, `SyncFifo` | legacy atoms; lint fails on any listed file (FW:de25/tools/lint-a5.sh:135-137) | not listed in `files_de25.qip` | lint |
| Libraries | `files.qip`, `rtl/N64.qip`, `rtl/mem.qip` | Quartus Pro does not name a library after a qip (PSX:de25/files_de25.qip:10-12) | flat `de25/files_de25.qip`, `-library mem` for `mem.qip`'s files, `work` for the rest, the RAM entities in both | elaboration |
| In-`always` initial values (Warning 16754) | `N64.sv:253-254` (dropped with `cfg_block`), **`N64.sv:645`** (`integer timeout = 0`, missed by recon), `rtl/savestate_ui.sv:43`, `rtl/sdram.sv:117` | re-applied every clock (FW:docs/DE25.md:135-149) | module scope under `ifdef`, DE10 text under `ifndef` | lint rule (1); `<rev>.powerup.txt` |
| `'Z` on SDRAM pins | `N64.sv:194` | a second driver beside `sdram` and the PLL | under `ifndef MISTER_DE25` | compile |
| SNAC | `N64.sv:1017-1043` | procedural assignment to the `USER_OUT` net; the board has no user port | stub under `MISTER_DE25`: `USER_OUT = '1`, `N64_SNAC` not built, its outputs tied idle. The `CONF_STR` keeps the SNAC entries so option indices do not move | compile; pad type SNAC reads as no pad |
| Forward references (Warning 16746) | `N64.sv:228-233` (`reconfig_*` used before declared) and others found by the report | 1-bit implicit nets | declare early under `ifdef`, DE10 declarations under `ifndef` | `<rev>.fwdref.txt` empty for core files |
| VHDL sign loss | 17 candidate sites (`grep 'to_unsigned(to_integer\|to_unsigned(.*-' rtl/*.vhd`) | Quartus Pro drops the sign of a negative integer into a NATURAL operand (PSX commit 6fa3daa (r)) | fix only sites where the integer can be negative | T07a audit list, reviewed |
| `N64.sdc` | `N64.sdc:1-17` | Cyclone V clock names | `N64_DE25.sdc` (§3.6) | timing report shows the groups applied |

**The one RAM with no legal form: the CPU data cache.**

- `rtl/cpu_datacache.vhd:247-265`: 8 lanes of `dpram(10,8)`. Port A writes on `clk2x` (the DDR fill,
  `cache_wr_a`, `rtl/cpu_datacache.vhd:245`). Port B reads **and writes** on `clk93` (CPU stores). Agilex 5 has
  no true dual-port RAM on two clocks (FW:docs/DE25.md:128). The clocks are 4:3, so PSX's "run it on the
  faster clock" form does not apply.
- **Design: a write relay inside the RAM form.** `cpu_datacache.vhd` is not edited. The `n64_ram_a5` dispatch for
  shape `dpram(10,8)` with two different clocks builds:
  - a single-clock true dual-port RAM on `clock_b` (`clk93`), the inferred form of the "one clock, both ports
    write" row below. Port B is the original port B, unchanged. The other port is the relay's write port, so
    there is no arbitration and port B never waits;
  - port A's writes captured on `clock_a` (`clk2x`) in two holding registers. A fill is 2 words and they can
    come on consecutive `clk2x` cycles (`rtl/cpu_datacache.vhd:233-239`);
  - a **deterministic transfer indexed by phase**, in the pattern of `clk2xIndex` (`rtl/n64top.vhd:548-563`).
    Revision 1's toggle handshake through a 2-flop synchroniser is gone: it was itself an unconstrained
    `clk2x` to `clk93` path, and its latency depended on the clock alignment.
- **The transfer.** `clk2x` and `clk93` come from one VCO and share a 32 ns frame. `clk2x` edges fall at 0, 8,
  16 and 24 ns; `clk93` edges at 0, 10.67 and 21.33 ns (arithmetic). All of the following is INFERRED: worked
  by hand and checked with a throwaway model of the edges, not a bench. T05 implements and proves it.
  - *Phase.* `rl_t93` toggles on every `clk93` edge. `rl_ps` samples it on every `clk2x` edge, and `rl_ps_d` is
    `rl_ps` one cycle later. `rl_ps` alternates from sample to sample, except that the sample at the aligned
    edge repeats the one before it: the toggle launched at the aligned edge is not yet visible there. So
    `rl_ps = rl_ps_d` marks the `clk2x` cycle that starts at the aligned edge, once in every 4, and a 2-bit
    counter `rl_p2x` follows it. The first mark after power-up can be false, because the two samples start
    equal; the relay is enabled from the second mark. T05's bench asserts that the mark then recurs every
    4 cycles.
  - *Launch.* One transfer register `rl_x` (address and data) with a toggle `rl_xt` is loaded only on the
    `clk2x` edges at 24 ns and at 0 ns. It takes the older holding register, or port A's inputs directly when
    nothing is held and a write arrives on that edge.
  - *Capture.* On every `clk93` edge, if `rl_xt` differs from `rl_seen`, the relay port writes `rl_x` into the
    RAM and `rl_seen` takes `rl_xt`. The `clk93` side needs no phase.
  - *Why every sample is clean.* `rl_x` changes only at 24 ns and at 0 ns. A `clk93` edge sees a load at least
    8 ns after it (the load at 24 ns, seen at 32 ns) or 10.67 ns after it (the load at 0 ns). The `clk93` edge
    that coincides with a load sees the old value, as inside one clock domain. A load at 24 ns followed by
    one at 32 ns is seen once each, at 32 ns and at 42.67 ns.
  - *Latency*, from the `clk2x` edge that takes a word to the `clk93` edge that writes it: 8 ns at best,
    26.67 ns at worst (the second of two words arriving at 8 and 16 ns). The word can be read on port B from
    the next `clk93` edge. The latency depends only on the arrival phase, so it is the same on every run.
- **Proof obligations (T05), all in simulation against the DE10 form:**
  1. `cache_q_b` equal on every `clk93` edge, with the real `cpu_datacache` FSM driving, for all 4 arrival
     phases of `DOUT_READY` in the frame, for `FASTRAM` 0 and 1, and for DDR latencies 2-60.
  2. An assertion that port B never reads or writes a relayed address between the `clk2x` edge that took the
     word and the `clk93` edge that wrote it. INFERRED to hold: the CPU waits for `ram_done`, which reaches
     `clk93` through DDR3Mux, memorymux and the CPU. The margin is UNMEASURED; T05 reports the smallest one
     found.
  3. If 2 fails while the word is in `rl_x`, add forwarding from `rl_x` to `q_b` (same constraint as the write
     path) and repeat 1. If it fails while the word is still in a holding register, no clean forward exists:
     use the fallback.
  4. The holding registers never overflow, and `rl_x` is never loaded before `rl_p2x` has locked.
- **Timing: every `clk2x`/`clk93` register pair the relay creates.** `N64_DE25.sdc` lists them by name, per
  lane. T13's report is checked for these two and for no other path between the two clocks.

  | From | To | What the analyser must show |
  |---|---|---|
  | `rl_t93` (`clk93`) | `rl_ps` (`clk2x`) | No exception. Timed as related: 2.667 ns setup at the worst edge pair (21.33 to 24 ns), one flop to one flop, and the ordinary hold check at the aligned edge |
  | `rl_x*`, `rl_xt` (`clk2x`, loaded at 24 and 0 ns only) | the relay port's address, data and write enable, and `rl_seen` (`clk93`) | Setup 8.000 ns, the tightest edge pair in use (24 to 32 ns). Hold: the ordinary related-clock check at the aligned edge. Written as a maximum delay or a multicycle on these registers only; T05 chooses and T13 shows the report lines |

  - The holding registers, `rl_ps_d` and `rl_p2x` are `clk2x` only. `rl_seen` and the RAM are `clk93` only.
  - Nothing is cut and nothing is asynchronous, so §5.2's rule and §3.6's last line hold.
- **Fallback** if the relay cannot be made cycle-equal: a generic on `cpu_datacache` (default: DE10 form) that
  moves the fill write into the `clk93` state machine. That edits a shared VHDL file and needs the same bench.

**Other RAM shapes** (census from recon, all `(r)`; T03's site script is the authority):

| Shape | Instances | Agilex 5 form |
|---|---|---|
| A writes on one clock, B reads on another | I$ `rtl/cpu_instrcache.vhd:163`; `rtl/RDP.vhd:800, 927, 1114, 1137`; `rtl/VI_videoout.vhd:355, 564` | simple dual-port, two clocks; mixed width by Quartus Pro's lane template (PSX:de25/rtl/psx_ram_a5.sv:94-116) |
| One clock, both ports write, equal width | `rtl/RSP.vhd:741`; `rtl/PI_DD.vhd:949-976` | inferred true dual-port |
| One clock, both write, mixed width | `rtl/PIF.vhd:331, 1201`; `rtl/savemem.vhd:295` | lanes of true dual-port (PSX:de25/rtl/psx_ram_a5.sv:138-182) |
| `dpram_dif_be`, B read-only | `rtl/RSP.vhd:700` | new form: simple dual-port with byte enables on the wide side |
| One clock, B read-only | the rest | simple dual-port |
| `SyncFifoFallThrough*` | `rtl/DDR3Mux.vhd:456-559`, `rtl/SDRamMux.vhd:326-363`, others | inferred already; `SyncFifoFallThroughMLAB` uses `RamMLAB` and follows it |

A side effect worth using: with these replacements the DE25 file set has no vendor primitive, so GHDL should be
able to elaborate `n64top` (T07b checks, after T05).

### 5.5 Project files

- `N64_DE25.qpf`, `N64_DE25.qsf` from PSX:PSX_DE25.qsf: `de25_top`; power-up settings OFF; `baseline_hps.tcl`,
  `de25_pins.tcl`, `de25_lp4b_pins.tcl`; `SDC_FILE de25/de25.sdc` before every `IP_FILE`
  (FW:docs/DE25.md:95-98); the §4.2 macros; `VHDL_2008`, `SYSTEMVERILOG_2005`; `de25/de25.qip` then
  `de25/files_de25.qip`.
- PLL sites, all outside bank 3A (an unassigned PLL changed the HPS IO hash in PSX, FW:docs/DE25_PLL.md:81-83).
  Route A (2026-12-18, `de25/ROUTEA-NOTES.md`):

  | PLL | Site | Reference |
  |---|---|---|
  | `pll_pix` | `IOPLL_X106_Y53_N346` (HVIO) | V16, its pad, ungated |
  | `pll_ddr` | `IOPLL_X1_Y3_N346` (HVIO) | BF23 (`clk_br`) |
  | `pll_audio` | `IOPLL_X121_Y6_N846` (HVIO) | BF23 (`clk_br`, with the LPDDR4B) |
  | LPDDR4B controller | `IOPLL_X63_Y0_N84` (the fitter's only choice) | its own |
  | core `pll` (the cascade's upstream) | `IOPLL_X63_Y0_N91` (IO96B) | BF23 (`CLK_50M`) |
  | `pll2|pll_vid`, NTSC (the downstream) | `IOPLL_X63_Y0_N0` (IO96B) | `clk_1x`, the core `pll`'s `outclk_0` |
  | `pll2|pll_vid_alt`, PAL | `IOPLL_X121_Y31_N846` (HVIO, 6H) | BF23 (`PLL_REFCLK`) |
  | `pll2|pll_vid_alt2`, MPAL (`N64_DE25_MPAL`, since T20) | `IOPLL_X106_Y2_N346` (HVIO, 6F) | BF23 (`PLL_REFCLK`) |

  9 of 11 PLLs with MPAL (8 until T20; 2026-12-18, §3.2), counting the HPS's EMIF at `IOPLL_X63_Y53_N84`: every bank-2A IO96B site and
  every HVIO site, PSX's route-A count. The cascade's two ends are IO96B sites, as a cascade needs
  (FW:docs/DE25_PLL.md 2.4); `pll_up`'s usual site `N0` holds the NTSC PLL. Free: `IOPLL_X63_Y53_N0` (bank 3A,
  never ours) and the eleventh, which no fit here has shown. One clock-control block more than before: none.
  `de25_clkmux4` replaces `de25_clkmux` as the video clock's gate; its three inputs come from `N0`, 6H and 6F.
  Before route A, `pll_ddr` was at `IOPLL_X106_Y53_N346` and `pll_pix` at `N0`.
- Root `.gitignore` gains `/gen/ /dni/ /qdb/ /tmp-clearbox/ /.quartus-run/` **before the first build**. NES
  committed those by accident (recon: 94 tracked files under `tmp-clearbox`).
- Every build must report HPS IO hash `DF9589F2…` at `0x6A374` (FW:docs/DE25.md:446-448). Any other value stops
  the work: a PLL in bank 3A changes it (FW:docs/DE25_PLL.md:81-83).
- Release names, by analogy with PSX (INFERRED): tag `de25-n64-YYYYMMDD`, files `N64_DE25.core.rbf` and
  `.core.json`, on the card `_Console/N64_YYYYMMDD.{rbf,json}`.

### 5.6 Error-overlay bits added on the DE25 (T25)

Error bits 29-31 are constant 0 in a3139ec (`rtl/n64top.vhd:612`) and on `origin/main` (line 620 there). The
overlay prints all 32 bits (`rtl/VI_videoout.vhd:632-639`). A new generic `DE25_ERRBITS` on `n64top` and
`DDR3Mux`, default `'0'` (the DE10 behaviour), is set to `'1'` only in `N64.sv`'s `MISTER_DE25` instance.

| Bit | Meaning | Source |
|---|---|---|
| 29 | VI framebuffer FIFO overflow: a write while `iVIFBFifo` is full | `Full` and `Wr` of `iVIFBFifo` (`rtl/DDR3Mux.vhd:548-549`), on a new output of `DDR3Mux` |
| 30 | RDP colour or Z FIFO overflow: the same test | `iRDPFifo`, `iRDPFifoZ` (`rtl/DDR3Mux.vhd:488-489, 508-509`) |
| 31 | A PLL is not locked: core, NTSC video or PAL video | a new input `pll_unlocked` of `n64top`, default `'0'`; driven in `N64.sv` under `MISTER_DE25` through 2 flops on `clk_1x` |

- Each bit uses the existing set-and-hold process (`rtl/n64top.vhd:582-610`): set by the event, cleared by the
  core's reset. A level, as an unlocked PLL is, keeps its bit set.
- With the generic at `'0'` the three bits are a3139ec's constant 0, and the FIFOs' `Full` outputs drive
  nothing, as with `open`.
- This edits two shared VHDL files. `n64_vhdl_rules.sh` checks the defaults. T25's bench shows `DDR3Mux` with
  the generic at `'0'` equal to the a3139ec text on G1's stimulus. The DE10 revision is compiled once more at
  the release candidate (T20).
- `README.md`'s error list gains the three bits, marked DE25 only.
- Uses: bit 29 is B9's pass test and T21d's trigger; bit 30 belongs to R2 and B10; bit 31 to B1 and R7.

## 6. Work breakdown

Tiers: **S** = Sonnet 5.5 (mechanical, pattern-following), **O** = Opus 5.5 (RTL design, verification, triage).
**[Q]** needs a Quartus build (owner's approval, at most 2 at once). **[B]** needs a board (ask first).
Every task ends with `tb/de25/n64_de10_same.sh` passing if it touched a Verilog file the DE10 build reads, and
with `tb/de25/n64_vhdl_rules.sh` passing if it touched VHDL (§0).

### 6.1 Order and dependencies

```
Wave 0 (now, parallel):   G0a[B]  G0b[Q][B]  G1  T01 + T01b
Wave 1 (after T01):       T02[Q-DE10]  T03  T04  T06  T07a  T08  T09  T10 (after T02)  T17
Wave 2:                   T05 (after T04)   T07b (after T04, T05, T06)   T11 (after T10)   T11b (after T11)
                          T12 (after T03, T08, T10)   T18 (after T10)   T25 (after T08, T10, G1)
Wave 3:                   T13[Q] (after T03-T12, T11b, T18, T25; benches passing; not G0)   T15[Q][B] (after T09)
Wave 4:                   T14[Q]   T16[Q][B] (after T13, T15, the G0 decision, host H0-H3, H5, H6, H10)
Wave 5:                   T20[Q]   T21* (per G0 and T16)   T19[Q][B]   T22[Q][B]   T23   T24[B]   (T26 is in the tree, built with T13b)
```

- G0 is not on the path to the first fit. It is on the path to the first board run of a game build (T16).
- T07b is in wave 2 because the datacache shape does not elaborate before T05.
- T18 is in wave 2 because T13 builds, and T16 runs, the macro set it benches.

### 6.2 Tasks

**G0a. DE10 longest DDR read, from the release rbf (cross-check).** Tier S. [B: DE10 rig]
- In: `releases/N64_20260726.rbf`; the "DDR3 Delay" and error-overlay options (`N64.sv:373`, `README.md:128-155`).
- Do: for each delay value from the smallest up, play the attract demos of Super Mario 64 and GoldenEye 007 for
  10 minutes; record whether error bit 3 appears.
- Out: a table in `de25/bench/g0a-de10.md`: smallest clean value, and what it means in `clk_2x` cycles per
  burst length (`slow*8 + burstcount`).
- Accept: the table, with the option-to-`slow` mapping read from `rtl/n64top.vhd` and `rtl/DDR3Mux.vhd:232-235`,
  not assumed from the menu labels. It decides no row of §2.4.

**G0b. `ddrlat` bench core.** Tier O. [Q: 1 DE25 build, 1 DE10 Quartus 17 build] [B: both boards]
- In: MemTest_MiSTer `de25-memtest-r2-casc`; FW 8b290c9; §2.4's base, project-file, clock, scaler-load and
  phase lists. `de25_ddram_split` is not used here.
- Files, MemTest_MiSTer branch `de25-memtest-ddrlat`: the framework import; `memtest_DE25.qsf` (the DDRAM2
  macro, `de25_emif_b.ip`, `de25_lp4b_pins.tcl`, the two moved PLL sites, `MEMTEST_DDRLAT`); `de25/core_mhz`;
  `rtl/ddrlat.sv`; `memtest.sv` hooks (the tester under `ifndef`, the two video timings, the framebuffer
  ports); `tb/ddrlat_tb.sv`.
- Accept (simulation): against a DDR model with known latency L and write cost W, every counter and histogram
  bin reads the value the model implies, for L 4-64 and W 1-32. Data errors are counted when the model
  corrupts a word.
- Accept (build): the fit passes `lint-a5.sh` check (P) and the hash check (§5.5).
- Accept (board): screenshots of every page per port per board, at both input sizes; results in
  `BENCH:ddrlat-<date>/RESULTS.md` with mean, p50, p99, fraction over L_floor, P4, P5 and the scaler's input
  size; `de25/bench/g0-decision.md` names the §2.4 row.
- Depends: nothing. The fraction over L_floor needs G1's number, which is applied to the histogram afterwards.

**G1. Floor at the port.** Tier O.
- In: `rtl/memorymux.vhd`, `rtl/DDR3Mux.vhd`, `rtl/SyncFifoFallThrough.vhd`.
- Files: `tb/de25/n64_floor.sh`, `tb/de25/n64_floor_tb.vhd`, a DDR model with latency L.
- Out: `de25/bench/g1-floor.md`: L_floor for read sizes 1, 2, 4 with `FASTRAM` 0; `mem_done` time against L
  with `FASTRAM` 1; cycles per RDP span read, VI line fetch, RSP DMA, 32-word and 96-word read against L.
- Accept: GHDL run reproducible from the script; the table states the `clk_1x`/`clk_2x` alignment cases covered.
- Depends: nothing (uses original VHDL; the FIFOs are inferred).

**T01. Import the framework; repository hygiene.** Tier S.
- Do: `.gitignore` lines (§5.5); `git rm -rq sys`; the `git archive` command of §1.1; keep this file.
- Accept: `git status` shows no build product; the commit message names 8b290c9;
  `git ls-files 'de25/baseline*' 'de25/ip/*.ip'` is empty; `tb/de25/n64_filelists.sh` (T01b) passes.
  `tb/offstate.sh` is not an acceptance here (§0).
- Depends: nothing. Blocks everything in wave 1.

**T01b. Benches that fit this tree.** Tier S, reviewed by O.
- Do, four scripts:
  - `tb/de25/n64_filelists.sh`: the DE10 file lists (`files.qip`, `rtl/*.qip`, `N64.qsf`) name no file under
    `de25/` or `sys/de25/`. It stands where the Template's `tb/offstate.sh` stood.
  - `tb/de25/n64_de10_same.sh`: runs `tb/de25/de10_same.sh de25-n64-de10base`. T02 creates that branch at its
    own commit. Before it exists the wrapper passes with a notice, because no guarded edit exists yet.
  - `tb/de25/n64_elab.sh`: elaborates `de25_top`, `sys_top_de25` and `N64.sv` under §4.2's macros with a stub
    for `n64top` and the framework's `tb/de25/de25_stubs.sv`, in Icarus or verilator. It stands where
    `tb/de25/top.sh` stood.
  - `tb/de25/n64_vhdl_rules.sh`: (a) every `de25/rtl/*_a5.vhd` declares the original's entity name, generics
    and ports, compared as text without comments and whitespace; (b) every generic or input port added to a
    shared `rtl/*.vhd` since a3139ec has a default, and no DE10 instance sets it; (c) it runs
    `n64_copies.sh` (T06).
- Accept: each script fails on a planted violation, named in the commit message, and passes on the tree.
- Depends: T01 (same wave; one worker may do both).

**T02. `N64.sv` on the new `sys/`, DE10 first.** Tier S, reviewed by O. [Q: one DE10 Quartus 17 compile]
- Do: port list to `` `include "sys/emu_ports.vh" ``; check every port N64 used still exists; check
  `ioctl_addr` at download end against `N64.sv:604-621` in a small `hps_io` bench (cart size, disk, IPL flags);
  create the branch `de25-n64-de10base` at this commit.
- Accept: bench passes; the DE10 revision compiles and meets timing with the same settings as a3139ec.
- Depends: T01.

**T03. `de25/files_de25.qip` and the RAM site census.** Tier S.
- Do: flatten `files.qip`, `rtl/N64.qip`, `rtl/mem.qip`, `rtl/pll2.qip` with libraries (§5.4);
  `tb/de25/n64_ram_sites.py` lists every `dpram*`, `RamMLAB`, `Shiftreg` instance with generics, clocks and
  which ports write, and fails on a shape the table in `n64_ram_a5.vhd` does not name.
- Accept: the script's table matches §5.4's census or corrects it; `lint-a5.sh` rule (2) clean on the list.
- Depends: T01.

**T04. `n64_ram_a5`.** Tier O.
- Do: the RAM entities on Agilex 5 forms (§5.4), including `dpram_dif_be`; everything except the datacache
  shape. For that shape the dispatch fails elaboration with a message naming T05, so nothing that needs
  `n64top` elaborated can pass before T05.
- Files: `de25/rtl/n64_ram_a5.vhd`, `de25/rtl/n64_ram_a5.sv`, `tb/de25/n64_ram.sh`, `tb/de25/n64_ram_tb.sv`.
- Accept: each form equals Intel's model of the original on outputs, every clock edge, random traffic, including
  read-during-write on the cases the core uses; the site script passes. Intel's `altera_mf.v` is a script
  argument, never committed (PSX:tb/de25/psx_ram.sh:5-6).
- Depends: T03.

**T05. Datacache relay.** Tier O.
- Do: §5.4's design, its four proof obligations, and the two SDC entries.
- Files: `de25/rtl/n64_ram_a5.{vhd,sv}` (the shape), `tb/de25/n64_dcache.sh`, `tb/de25/n64_dcache_tb.vhd`,
  `N64_DE25.sdc` fragment.
- Accept: obligations 1, 2 and 4 pass in GHDL (`cpu_datacache.vhd` unmodified, DE10 RAM model on one side, relay
  on the other). A short note `de25/bench/t05-dcache.md` states the margin found in obligation 2 and lists
  every register of the relay that crosses `clk2x`/`clk93`, by name, with its constraint. "No unlisted
  `clk2x`/`clk93` path" is part of this task's acceptance and is checked in T13's timing report.
- Depends: T04.

**T06. Small replacements.** Tier S, bench reviewed by O.
- Do: `Shiftreg_a5.vhd`, `cpu_mul_a5.vhd`, `RSP_divtable_a5.vhd`, `tb/de25/n64_copies.sh`, benches against
  Intel's models (§5.4).
- Accept: benches pass; the multiplier bench covers 10^6 random operand pairs and the corner set, both signs.
- Depends: T01.

**T07a. VHDL sign-loss audit.** Tier S for the list, O for the verdicts.
- Do: list the 17 sign-loss candidates with the range of each integer; fix those that can be negative.
- Accept: `de25/bench/t07-vhdl.md` with a verdict per site.
- Depends: T01.

**T07b. GHDL elaboration of `n64top`.** Tier S.
- Do: analyse and elaborate `n64top` in GHDL (`--std=08`) with the DE25 file set.
- Accept: GHDL elaborates without error.
- Depends: T04, T05, T06.

**T08. Clocks.** Tier S, reviewed by O.
- Do: `de25/core_mhz`, `de25/vid_mhz`, `de25/vid_alt_mhz` (§3); `de25/rtl/pll.sv`, `de25/rtl/pll2.sv`;
  `N64.sv` guards for both PLLs and `cfg_block`; the three `locked` signals combined into one `pll_unlocked`
  net for T25 (§5.6); `N64_DE25.sdc`.
- Accept: `pll-search.py` output pasted in the commit message for each file; `tb/de25/n64_elab.sh` elaborates
  `N64.sv` with both wrappers; `n64_de10_same.sh` passes. The ipgen check is part of T13.
- Depends: T01 (and T01b's scripts).

**T09. SDRAM controller.** Tier O.
- Do: §2.8's pin and clock changes under `MISTER_DE25`; nothing else.
- Files: `rtl/sdram.sv`, `tb/de25/n64_sdram.sh`, `n64_sdram_tb.sv`, an SDRAM model (start from
  PSX:tb/de25/psx_sdram_model.sv).
- Accept: with the macro off the text is the DE10's (`n64_de10_same.sh`); with it on, command, address and data
  pins equal the DE10 controller's on every clock under random 3-channel traffic, and tRCD is asserted
  to be 2 clocks. Amended 2026-12-19 after the board run (ROUTEA-NOTES "SDRAM write precharge"): the first write
  beat carries no auto precharge and the second gets one more idle clock, so the bench checks B's data, tRCD and the
  precharge rules instead of lockstep.
- Depends: T01.

**T10. `N64.sv` DE25 guards.** Tier S, reviewed by O.
- Do: §4.4 items 2-3, including `CONF_STR_BRAM(1)`; §5.4's rows for in-`always` initial values, the `'Z`
  line, SNAC, forward references.
- Accept: `lint-a5.sh --strict` clean for `N64.sv`, `rtl/savestate_ui.sv`; `n64_de10_same.sh` passes; a bench of
  the GB ROM path shows no lost word with strobes 5 cycles apart while channel 1 is busy.
- Depends: T02.

**T11. DDRAM2 split.** Tier O.
- Do: §2.3 in `N64.sv`, with `.rst(1'b0)`. A bench with the real `DDR3Mux`, the split and two memory models
  that follow `ddr_axi4`'s reset-request contract (FW:sys/de25/ddr_axi4.sv:53-64). Cases:
  1. all 9 clients' patterns, compared word for word with one memory and no split;
  2. `RESET` held, reset request released, port A answering, port B busy: a PIF upload and a cart download
     end; the ROM copy completes (§2.6);
  3. a `RESET` pulse with the reset request in the middle of a VI read burst: the burst completes, the mux
     returns to `IDLE`, and later reads return data;
  4. the same pulse during a write and during a 255-word read that continues in `READAGAIN`.
- Files: `N64.sv`, `tb/de25/n64_split.sh`, `n64_split_tb.vhd`/`.sv`.
- Accept: every case finishes without a hang (the mux back in `IDLE` within a stated bound); case 2 and 3
  fail when the bench ties the split's `rst` to `RESET`, which shows the bench sees the fault.
- Depends: T10. Not G0: the decision row is recorded in `de25/bench/g0-decision.md` by G0b.

**T11b. Port-A posted-write buffer.** Tier O.
- Do: §2.3's `n64_ddr_apost`, its hook in `N64.sv`, the `N64_DE25_NO_APOST` bypass.
- Files: `de25/rtl/n64_ddr_apost.sv`, `N64.sv`, `tb/de25/n64_apost.sh`, `n64_apost_tb.sv`.
- Accept (T11's bench, extended):
  1. memory contents and all read data equal the straight-through path under random mixed A and B traffic;
  2. with port A's model stalled for 30 µs, commands on B proceed while the FIFO has room;
  3. a read on A returns only after every earlier write on A has reached the model;
  4. an assertion that every write reaching A has `BURSTCNT` 1, for every client;
  5. a full FIFO back-pressures and loses nothing; T11's reset cases still pass.
- Depends: T11.

**T12. Revision files.** Tier S.
- Do: §5.5. Levers present as commented lines.
- Accept: `lint-a5.sh --strict` passes its pre-fit checks, including (S) SDC order and (H).
- Depends: T03, T08, T10.

**T13. First build.** Tier O. [Q]
- T13a `build.sh --ipgen-only`: every PLL "Able to implement PLL with user settings"; note the counters chosen.
- T13b full build, with DDRAM2 and the port-A buffer.
- Out: `de25/bench/t13-first-fit.md`: ALMs, M20K, DSP, per-entity area, worst 20 paths per clock,
  every path between `clk_2x` and `clk_93`, the 12 skew groups, `powerup.txt`, `fwdref.txt`, `lint.txt` (P),
  the hash.
- Accept: it fits, or the report names which §5.1 levers are needed; the hash is `DF9589F2…`; the only
  `clk_2x`/`clk_93` register paths are §5.4's two, with the relations stated there.
- Depends: T03-T12, T11b, T18 and T25 merged with their benches passing. It does not wait for G0.

**T14. Fit and timing closure.** Tier O. [Q, repeated]
- Accept: timing met (`build.sh` exit 0), hash unchanged, the levers used are listed in `README.md`.
- Depends: T13.

**T15. SDRAM phase sweep.** Tier S for builds, O for the wrapper. [Q: 5 builds, 2 at a time] [B]
- Do: MemTest_MiSTer branch `de25-memtest-n64ctl`, as `de25-memtest-nesctl` wraps NES's controller: N64's
  `rtl/sdram.sv` (T09 form) at 62.5 MHz under N64-shaped traffic (32-bit reads on channel 1, writes on
  channel 2, both chips). Phases 8000, 9500, 11500, 13000, 14500 ps; 3 minutes each.
- Out: `BENCH:n64-sdram-sweep-<date>/RESULTS.md`; the chosen phase in `de25/core_mhz`.
- Accept: at least 3 adjacent clean phases; the chosen one is not at an edge.
- Depends: T09.

**T16. First board run.** Tier O. [B] [Q: one test-only build for B3a]
- Do: §7.2, B1-B5 with B3a.
- Accept: B1-B5 as written; for B3a, **the carrier was observed** for the OSD, the pads and each streamed
  download.
- Depends: T13 (or T14); T15; `de25/bench/g0-decision.md`; the host Main meeting H0-H3, H5, H6 and H10.

**T17. Host interface note.** Tier S.
- Do: `de25/HOST.md` from §4.5 and §2.6-2.7, with the addresses and the order of steps for a cart load, a
  64DD load and a save. H0, H1 and H10 come first, with what fails without each.
- Accept: every requirement cites its source line. No name of the host program beyond "the host Main".
- Depends: T01.

**T18. FIO and OSD over OCRAM, verified in simulation.** Tier O.
- Do: run `tb/fio_tb.sv`'s arms against N64's download block (PIF, GB ROM, start/end frames with sizes) at
  GAP 5; confirm C_K and C_CAPS words.
- Accept: bench passes with the SPI path giving the same RAM contents.
- Depends: T10. T13 depends on it.

**T19. Saves on a mount slot (phase 2).** Tier O. [Q] [B]
- Do: §4.3's three checks in simulation first (placeholder SECTOR slot elaborates and is idle; BLKSZ 2 /
  128 words; `savemem` against the feeder's ack and strobes for a load and a save of each save type), then
  the build.
- Accept: bench: SDRAM and EEPROM contents after a load, and the WRITE records after a save, equal the SPI
  path's blocks. Board: B7, and B3a's phase-2 line.
- Depends: T16; the host Main meeting H4.

**T20. Upstream sync.** Tier S, reviewed by O. [Q: one DE25 build, one DE10 Quartus 17 build]
- Do: merge `origin/main` into `de25-n64-de10base` and into `de25-n64`; `pll2_region` becomes `status[80:79]`;
  uncomment `N64_DE25_MPAL` and the MPAL site line in `N64_DE25.qsf` (§3.2); re-run T04's site script, the T05, T09-T11b and T25 benches and both rule scripts.
- Accept: benches pass; the DE25 build meets timing; the DE10 revision of `de25-n64` compiles and meets
  timing with every shared VHDL edit in it (§5.6); README states the three rates' ppm (§3.2).
- Depends: T16.

**T21. Conditional mitigations.** Tier O. [Q] [B]
- T21a write combiner; T21b framework read path, the faster AXI clock only; T21c burst romcopy; T21d
  framebuffer on DDRAM2 (§2.5).
- Each: a bench proving byte order and data equal to the unmodified path, then `ddrlat` or the N64 build on
  the board.
- Depends: `de25/bench/g0-decision.md` (a, b), T16 (c, d).

**T22. Cheats through the CPU window (phase 2).** Tier S. [Q] [B]
- Do: `MISTER_DE25_DDRAM2_CPU`; restore the cheat lines in the DE25 `CONF_STR`.
- Accept: fits; a poke at CPU `0x7000_0000 + offset` changes the game. Needs H7.
- Depends: T14.

**T23. README and release.** Tier S.
- Do: a DE25 section in PSX's form: build, files, clocks with ppm, memory placement, the measured DDR
  latency (mean, p99, P4), the three DE25 error bits, what is missing (cheats, SNAC, direct
  video), board runs. It states that "Fast RAM access" widens the CPU-visible gap to the DE10 (§2.1), and
  that parity with the DE10 is statistical (§2.5).
- Depends: T16, T20.

**T24. Regression on the board.** Tier S to run, O to triage. [B]
- Do: §7.2, B6-B12, after each release candidate.
- Accept: as written per test; and for every release candidate the host's log shows **the carrier observed**
  (B3a's first line) for the OSD bind and each streamed download.

**T25. DE25 error-overlay bits.** Tier O.
- Do: §5.6. The generic `DE25_ERRBITS` on `n64top` and `DDR3Mux`; bits 29, 30 and 31; README's error list.
- Files: `rtl/DDR3Mux.vhd`, `rtl/n64top.vhd`, `N64.sv`, `README.md`, `tb/de25/n64_errbits.sh` and its bench.
- Accept: with the generic at `'1'`, a write into a full VI framebuffer FIFO sets bit 29, into a full RDP
  FIFO bit 30, and `pll_unlocked` high sets bit 31; with it at `'0'`, `DDR3Mux`'s outputs equal the a3139ec
  text's on G1's stimulus and bits 29-31 stay 0; `n64_vhdl_rules.sh` passes.
- Depends: T08, T10; G1's bench for the stimulus.

**T26. NTSC VCLK by cascade, and the MPAL PLL (owner's decision 2026-12-18, §8 item 2).** Tier O. [Q] [B]
- Done in the tree: FW 7c9ca80 (`de25/vid_casc`, `de25/vid_alt2_mhz`, `de25_clkmux4`), synced; `de25/vid_casc`
  `0 229 6 49` (`1 229 7 63` to fit 3) and `de25/vid_alt2_mhz` `48.627451`; `pll.sv` gives `iopll_rst`, `pll2.sv` the cascade, three
  PLLs and `de25_clkmux4`; the qsf sites of §5.5; `N64_DE25.sdc` with three exclusive video clocks. Benches pass
  (`de25/ROUTEA-NOTES.md`, "VCLK after the owner's decision").
- Accept: ipgen reads "Able to implement PLL with user settings" for `de25_pll_core` (as an upstream),
  `de25_pll_vid` (62.5 MHz reference), `de25_pll_vid_alt2` and `de25_clkmux4`; the fit places 8 of 11 PLLs (9 after T20) at the
  §5.5 sites with the hash `DF9589F2...` and timing met; `lint-a5` (U) passes. Board: B1's lock bit clear, and VCLK
  counted against BF23 in each region (NTSC 48.681973, PAL 49.655172, MPAL after T20 48.627451 MHz).
- If ipgen or the fit refuses the cascade: the no-cascade fallback of §3.3 (`de25/vid_mhz` `48.684211`, NTSC
  +49.14 ppm), MPAL kept; record the error in `de25/bench/t26-casc.md` and ask the owner.
- Depends: nothing more; the first DE25 build (T13b) carries it.

## 7. Risks and the board test plan

### 7.1 Risks

| # | Risk | Likelihood | Effect | Answer |
|---|---|---|---|---|
| R1 | DDRAM2 read latency over the CPU floor, and over the DE10's for the RCP clients, which have no floor | High (INFERRED, §2.4) | CPU slower than the DE10 on every cache miss; RSP, RDP and VI slower on every read; lower frame rate in the heavy titles; the CPU gap is wider with "Fast RAM access" on; not cycle-equal | G0 (mean, p99, P4), G1, decision rows 3 and 4, T21a/b; state the measured cost |
| R2 | Single-beat write rate too low for RDP fill | Medium | RDP stalls, lower frame rate; a colour or Z FIFO overflow is silent in a3139ec | G0b P2, T21a; error bit 30 (T25) |
| R3 | The design does not fit | Medium; unknown until T13 | Levers cost features | T13a early; §5.1 order |
| R4 | Datacache relay not cycle-equal, its margin too small, or its 2.67 ns phase path missing timing | Medium | CPU timing differs, or stale data | T05 obligations; T13 path check; fallback generic |
| R5 | 93.75 MHz CPU paths miss timing | Medium | No build | T14; seeds; `cpu_mul_a5` is the first suspect |
| R6 | SDRAM phase window narrow at 62.5 MHz, or 180 degrees assumed | Medium | Corrupt ROM reads, random crashes | T15 before any game; start at 11500 ps |
| R7 | PAL PLL at a 10 MHz phase detector does not lock | Low-medium | PAL at wrong speed | Error bit 31 (T25) and B1; fallback 49.659864 |
| R8 | `ioctl_addr` end value changed with the new `sys/` | Low | ROM size wrong, on the DE10 too | T02 bench |
| R9 | "Clean HDMI" and 64DD traffic on port A hold RDRAM behind the scaler | Medium; certain without the buffer | RCP stalls as on a shared port; framebuffer FIFO overflow, lost pixels | T11b; G0b P5; error bit 29 (T25); B9; T21d |
| R10 | ROM copy slow on the shared port; a 28 µs scaler burst trips the 32.8 µs DDR timeout (`rtl/DDR3Mux.vhd:383-386`) | Medium | Long loads; a false error flag | B4; T21c |
| R11 | Host ordering (H2, H3, H5) wrong | Medium | ROM copy reads stale memory or zeros; saves never load | T17; B4, B7 |
| R12 | First 125 MHz client clock on `ddr_axi4` | Low | Crossing skew violations | T13 report check (§2.3) |
| R13 | Non-zero initial values on Agilex 5 | Low; four cores ran | Odd reset state | `powerup.txt` triage in T13 (FW:docs/DE25.md:585-589) |
| R14 | `altera_mult_add` behaviour differs from the inferred multiply in a corner | Low | Wrong MULT/DMULT results | T06 bench against Intel's model |
| R15 | Placeholder SECTOR slot is not legal | Low | Phase-2 saves need a framework change | T19 simulation first |
| R16 | The 60.000 Hz output against 59.94 Hz | Certain | A repeated frame about every 17 s | Board-wide; documented |
| R17 | `MISTER_OCRAM_FIO` has never moved a download on the board | Medium | PIF or GB ROM loads fail, or fall back to SPI unnoticed | T18; B3a; the SPI arms stay |
| R18 | The host runs stock N64 DDR code untranslated, or is not ready with H1 | Low-medium | Nothing loads, or the CPU hangs; no fallback | H0, H1; T17; T16 waits for them |
| R19 | A reset with a read in flight hangs the memory system | Removed by design (§2.3); low | Hang until the next core load | T11 cases 2-4 |
| R20 | The DE10 build changes through the shared VHDL edits of T25 | Low | A DE10 regression | Generic default; `n64_vhdl_rules.sh`; the DE10 compile in T20 |

### 7.2 Board test plan

Test software is named only. Nothing here ships ROM content.

**Before any game (T16):**

- **B1 Load and lock.** Load the core 12 times after a power cycle. Each time: `SHELL_STAT` bit 3 within about
  1.2 s, bit 4 clear; with "Error Overlay" on, a screenshot shows error bit 31 clear (§5.6). As a rate check,
  the FPS overlay of an NTSC and of a PAL title reads that title's rate: an unlocked video PLL ran PSX at
  37 % speed (FW:docs/DE25_PLL.md:121-124).
- **B2 SDRAM.** The T15 sweep result holds in the N64 build: boot a 64 MB title (Resident Evil 2 or Conker's
  Bad Fur Day) to its title screen 5 times; error bit 13 never set.
- **B3 PIF and boot.** With `boot.rom` and `boot1.rom` on the card, an NTSC and a PAL title reach their logos.
- **B3a Carriers.** It proves which carrier moved the bytes. Without it, a host that binds nothing passes B3,
  B6 and B7 over SPI.
  - Streamed downloads (no macro removes the SPI download arm): the host logs `C_BIND` and `C_IDX[1]` before
    and after each PIF ROM and GB ROM load. `C_IDX[1]` must advance by the frames it posted
    (FW:docs/OCRAM_MAILBOX.md:243-244). The same log shows the OSD bind in `C_BIND`.
  - OSD and pads: a test-only build with `MISTER_DISABLE_SPI_OSD` and `MISTER_DISABLE_SPI_PAD`, as PSX shipped
    (PSX:PSX_DE25.qsf:54-55), shows the OSD, takes pad input, and loads the PIF and GB ROMs.
  - Phase 2 (T19): the same with `MISTER_DISABLE_SPI_BLK` and `MISTER_DISABLE_SPI_BLK_UNUSED` for the saves.
- **B4 ROM load time.** Time from file pick to first frame for a 12 MB, a 32 MB and a 64 MB ROM, against the
  DE10. More than 2x triggers T21c.
- **B5 CPU, RCP and timing tests.** n64-systemtest; Krom's N64 CPU and RDP test ROMs; 240p Test Suite for
  N64.
  - If G0 landed in decision row 1 or 2: the pass/fail pattern must equal the DE10 release's on the same ROMs.
  - If it landed in row 4 (shipped over the floor and the DE10): cycle-counting tests can differ for a real
    reason (INFERRED). Every differing test is listed with its cause traced to the measured latency, for the
    owner's decision. An untraced difference fails B5.

**Regression (T24):**

- **B6 Pads.** Four pads over LW in Mario Kart 64; analog range and centre in the 240p Test Suite's controller
  test; Rumble Pak in Star Fox 64; then the same with the host on the SPI path.
- **B7 Saves, each type, save then power-cycle then load:** EEPROM4 Super Mario 64; EEPROM16 Conker's Bad Fur
  Day or Yoshi's Story; SRAM The Legend of Zelda: Ocarina of Time; Flash The Legend of Zelda: Majora's Mask or
  Paper Mario; Controller Pak Mario Kart 64 ghost data; Transfer Pak Pokémon Stadium with a Game Boy ROM;
  cart RTC Dōbutsu no Mori.
- **B8 Comparison with the DE10 (statistical).** Parity cannot be checked bit for bit (§2.5). Both boards at
  default settings, "DDR3 Delay" 0, FPS and error overlays on (`N64.sv:345-346`).
  - Run the attract demos of Super Mario 64, Mario Kart 64 and GoldenEye 007 for 5 minutes from a reset.
    Take a screenshot every 10 s: 30 FPS readings a demo a board.
  - Record per demo and board: the average and the minimum of the readings, and whether error bit 3 appeared.
  - Accept: the DE25's average and minimum are no more than M below the DE10's (§2.4's margin, 5 % proposed);
    error bit 3 never appears; by eye, each demo is in the same scene at 1, 3 and 5 minutes.
  - The difference recorded here is the cost of R1 in play.
- **B9 Video.** "Original (VI)" and "Clean HDMI" in a 320x240 title and a 640x480 interlaced title
  (Perfect Dark hi-res, or Indiana Jones and the Infernal Machine); no tearing; **error bit 29 clear** after
  10 minutes of "Clean HDMI" (bit 17 cannot show a framebuffer overflow, §2.2); PAL title at 50 Hz; a region
  switch from the menu while running. If a `N64_DE25_NO_APOST` build exists, the FPS readings of both in
  "Clean HDMI".
- **B10 Heavy scenes.** GoldenEye 007 (Dam, Frigate), Perfect Dark (with 8 MB), Star Wars: Rogue Squadron,
  World Driver Championship, Donkey Kong 64, Banjo-Tooie; 30 minutes each; error overlay clear, bit 30
  included; FPS against the DE10.
- **B11 64DD.** The IPL to its menu; F-Zero X Expansion Kit with F-Zero X; Mario Artist Paint Studio with the
  mouse; a disk save, power cycle, reload.
- **B12 Soak and reloads.** 2 hours of The Legend of Zelda: Ocarina of Time; 20 core reloads between N64 and
  the Menu with the mailbox running (H6); a warm reboot during play; 20 resets from the menu during play
  (§2.6's host-reset case), each followed by a normal boot.

## 8. Decisions the owner should confirm

1. First build is a3139ec only; the four upstream commits follow in T20 (§1.2).
2. **Decided 2026-12-18** (owner: as accurate as route A allows, extra PLLs if they help). VCLK targets the
   console's true values: NTSC +3.18 ppm by a cascade from the core PLL's `clk_1x`, PAL -27.34 ppm, MPAL -17.91
   ppm on a third PLL (§3.2-3.4). Every rate is closer than a3139ec's DE10 (-37.35, -131.50 ppm, no MPAL). The
   `pll_up` cascade (0.00 ppm NTSC) is not built: it moves the core PLL and its SDRAM clock to an HVIO site, where
   the clock gates do not fit (§3.3). After T20 the DE10 is
   under 0.001 ppm on all three, so each DE25 rate is 3 to 27 ppm further off; no route-A layout avoids that.
3. Cheats are missing in phase 1 and return only if `MISTER_DE25_DDRAM2_CPU` fits (§2.7).
4. Cart ROM, IPL and 64DD disk stay direct memory copies into HPS memory; OCRAM carries the OSD, the streamed
   downloads and, in phase 2, saves and rumble (§4.3). The direct copies have no fallback: the port cannot
   load a game until the host Main meets H0 and H1.
5. **DDRAM2 isolates RDRAM from the scaler only in part.** With "Clean HDMI" on, or a 64DD in use, traffic on
   the shared port still holds RDRAM, until the port-A buffer (T11b) is in the build. Confirm the buffer as
   part of the first build.
6. The margin M of §2.4's RCP test and of B8: how much slower than the DE10 the RCP traffic and the frame
   rate may be before a mitigation is required. 5 % is proposed.
7. If G0 shows DDRAM2 over both the floor and the DE10: do T21a/T21b first, or ship with the measured cost.
8. Parity with the DE10 cannot be checked bit for bit on hardware (§2.5). B8 is statistical. Confirm that is
   acceptable, or approve a debug generic that pads writes (a shared VHDL change).
9. T25 edits two shared VHDL files, `rtl/DDR3Mux.vhd` and `rtl/n64top.vhd`, behind a generic that defaults to
   the DE10 behaviour, for three DE25 error bits (§5.6). Confirm, or the overflow and lock checks of B1, B9
   and B10 have no carrier.
10. `MISTER_OCRAM_FIO` has never moved a download on the board (§4.2). Phase 1 builds it with the SPI arms as
    fallback and proves it in B3a. Confirm.
11. Fit lever 6: whether a release may ship without the SPI arms, as PSX did, if the fit needs the area
    (§5.1).
12. Approvals needed soon: the DE10 rig for G0a; one DE25 and one DE10 build for G0b; one DE10 build for T02
    and one more at T20; the first DE25 N64 build (T13); five MemTest builds for T15; one test-only build
    for B3a.

## Appendix A. Review log

Two reviews of revision 1, 23 issues. Each was checked against the files before the verdict. "Blk" is a
blocker, "Maj" major, "Min" minor.

| # | Sev | Issue | Verdict | Reason, and where it went |
|---|---|---|---|---|
| 1 | Blk | Split reset from `RESET` hangs DDR3Mux | Accept | Confirmed at FW:sys/de25/de25_ddram_split.sv:66, 72, 78-79 and `rtl/DDR3Mux.vhd:382-406`; §2.3 `.rst(1'b0)`, §2.6 rewritten, T11 cases 2-4 |
| 2 | Maj | DDRAM2 does not isolate RDRAM while port A is held | Accept, placement changed | Confirmed at `rtl/DDR3Mux.vhd:276`; buffer added, but on the split's A side so the framework's split stays unchanged; §2.2, §2.3, T11b, G0b P5, §8 item 5 |
| 3 | Maj | Error bit 17 cannot show a framebuffer FIFO overflow | Accept | `Full` is `open` at `rtl/DDR3Mux.vhd:489, 509, 549`; bits 29 and 30 in §5.6, T25, B9, B10 |
| 4 | Maj | Decision row 1 used the maximum | Accept | The measured maximum is about 2 µs on any run; table now on mean and p99, G0b P1 histogram, G0a a cross-check only |
| 5 | Maj | Gates ignored the RCP clients | Accept | No floor outside memorymux; decision row 3, R1 extended; margin M to the owner |
| 6 | Maj | T21b same-clock port impossible for N64 | Accept | EMIF clock is `clk_ddr_f` (FW:sys/de25/sys_top_de25.sv:2713), core PLL full; option dropped, §2.5 |
| 7 | Maj | B8's "deterministic and equal" not reachable (delay range) | Accept | Index 13 gives 104 + n cycles, under DDRAM2's 2.2 µs outlier; claim removed, B8 statistical |
| 8 | Min | CPU floor holds only with "Fast RAM access" off | Accept | `rtl/memorymux.vhd:491`; §2.1, G1's `FASTRAM` 1 table, R1, T23 |
| 9 | Min | Relay toggle is itself a `clk2x`/`clk93` path; latency depends on alignment | Accept | §5.4 redesigned as a phase-indexed transfer; both paths named with their relations |
| 10 | Min | G0b scaler load was MemTest's picture | Accept | `ddrlat` outputs 640x480 and 320x240 with N64's `ascal` macros; size recorded |
| 11 | Blk | Framework benches cannot run in this tree; no VHDL check | Accept | Confirmed at FW:tb/offstate.sh:58-69, FW:tb/de25/top.sh:168, FW:tb/de25/de10_same.sh:13; §0, T01b's four scripts, base branch `de25-n64-de10base` |
| 12 | Maj | "Every carrier has run on the board" false for FIO | Accept | FW:docs/OCRAM_MAILBOX.md:62, FW:docs/DE25.md:620-621; §4.2 rewritten, B3a, T16 and T24 acceptance, R17 |
| 13 | Maj | Bulk paths have no fallback; no phase-1 OCRAM host requirement | Accept, one citation dropped | H0, H10, §4.3 rows, T16 depends on them; MAIN:support/n64/n64.cpp:1603-1604 is cheat code, only :1614-1615 holds the addresses |
| 14 | Maj | Relay toggle path contradicts §5.2 | Accept | Same change as 9; §5.2, §3.6, T05 and T13 acceptance |
| 15 | Maj | B8 parity invalid (writes not padded, VCLK differs) | Accept | Same change as 7; write padding listed as not planned, §8 item 8 |
| 16 | Maj | Three dependency errors in the waves | Accept | T07 split, T07b after T05; T13 no longer waits for G0; T18 moved to wave 2 and T13 depends on it |
| 17 | Maj | G0b base and file list cannot build DDRAM2 | Accept, one point already solved | Base is `de25-memtest-r2-casc` plus FW 8b290c9; qsf lines listed; SDRAM tester not built; the gate conflict is already handled by the framework (FW:docs/DE25_PLL.md:88) and is stated as INFERRED to fit |
| 18 | Maj | No carrier for the `locked` signals | Accept | Error bit 31 (§5.6, T25); T08 and B1 rewritten |
| 19 | Maj | Fit budget used estimates; `CONF_STR_BRAM` missing | Accept | §5.1 restated from FW:docs/DE25.md:446-448 and FW:docs/OCRAM_MAILBOX.md:613-614; levers 1 and 6 added |
| 20 | Min | Mount-tier board claim rests on inference; documents disagree | Accept | §4.3 cites PSX:PSX_DE25.qsf:46-57 and FW:docs/DE25.md:562, marked INFERRED, stale line named |
| 21 | Min | B5 would block a build the owner chose to ship | Accept | B5 conditional on the decision row |
| 22 | Min | Wrong citation for the hash | Accept | §5.5 now cites FW:docs/DE25.md:446-448 and FW:docs/DE25_PLL.md:81-83 |
| 23 | Min | "Copy" would bring Altera's ignored files | Accept | `git archive` in §1.1 and T01, with the `git ls-files` check |

Found while checking, not in either review:

- Under the host's reset request both DDR ports answer a read with zeros (FW:sys/de25/ddr_axi4.sv:53-57). A
  cart download that ends then would copy zeros. §2.6 and H5 state the rule.
- T20 must also merge `origin/main` into the base branch of `n64_de10_same.sh`, or the upstream changes to
  `N64.sv` read as unguarded edits.
