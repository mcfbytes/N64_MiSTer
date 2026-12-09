# T04: the N64 RAM entities on Agilex 5 (`de25/rtl/n64_ram_a5.{vhd,sv}`)

Status: benched in simulation (iverilog against Intel's `altera_mf.v`), 2026-12-08. Not yet built: whether Quartus
Prime Pro infers each form as a RAM block is checked in the first fit (T13), see "Owed" below.

## What replaces what

`de25/files_de25.qip` lists `n64_ram_a5.vhd` (in `mem` and `work`) and `n64_ram_a5.sv` in place of `rtl/dpram.vhd`
and `rtl/RamMLAB.vhd`. The VHDL file declares `dpram`, `dpram_1clk`, `dpram_dif`, `dpram_dif_be` and `RamMLAB` with the
originals' generics and ports (`tb/de25/n64_vhdl_rules.sh` rule (a) compares them). Each architecture picks a form of
the SV file by its generics, from a shape table; a shape that is in no table stops elaboration with a message.

| Entity | Shape table constant | Shapes (generics) | Sites (`n64_ram_sites.py --table`) | Form (`n64_ram_a5.sv`) |
|---|---|---|---|---|
| `dpram` | `TDP` | (5,16), (8,8) | `PI_DD.vhd` 949-976, `RSP.vhd:741` | `n64_a5_tdp`: one clock, both ports read and write |
| `dpram` | `SDP` | (5,64), (6,32), (8,16), (9,22), (11,24) | `RDP.vhd` 800, 927 (clk2x to clk1x), 1063, 1091; `RDRAMRegs.vhd:39`; `cpu_datacache.vhd:164` (tag, clk93); `VI_videoout.vhd` 496, 564 (clk1x to clk_vid) | `n64_a5_sdp`: A writes on `clock_a`, B reads on `clock_b` |
| `dpram` | `DCACHE` | (10,8) | `cpu_datacache.vhd:249` | T05's relay (`de25/bench/t05-dcache.md`): `n64_a5_tdp` on `clock_b`, A's writes relayed from `clock_a` |
| `dpram_1clk` | none | any | no site | `n64_a5_tdp` |
| `dpram_dif` | `TDP_MW` | (4,32,6,8), (7,32,8,16), (9,32,11,8) | `PIF.vhd` 331, 1201; `savemem.vhd:295` | `n64_a5_tdp_mixed`: lanes of `n64_a5_tdp`, A the wide port |
| `dpram_dif` | `SDP` | (6,16,5,32), (6,32,10,2), (8,32,8,32), (9,64,10,32), (10,64,11,32), (10,64,12,16), (11,64,12,32) | `PI.vhd:954` (narrow write, wide read); `VI_videoout.vhd` 379, 355; `RDP.vhd` 1160, 1183, 1114, 1137; `cpu_instrcache.vhd:163` | `n64_a5_sdp` |
| `dpram_dif_be` | `TDP_BE` | (9,64,10,32,8,4) | `RSP.vhd:700` (IMEM) | `n64_a5_tdp_be`: two copies, see below |
| `RamMLAB` | none | any | 18 sites | `n64_a5_mlab`: write registered, read asynchronous |

- The `SDP` forms leave `q_a` at zero: no site reads port A's `q` on those shapes (the census records which ports
  each site reads). `cs_a` and `cs_b` keep the originals' meaning; no site drives them.
- **RSP IMEM.** Port A reads its own `q` (`rtl/RSP.vhd:529, 531, 563`), so section 5.4's "simple dual-port with byte
  enables" is not enough (T03 found it). `n64_a5_tdp_be` keeps two copies written by A: a single-port RAM with byte
  enables read by A, and two 512x32 simple dual-port lanes with byte enables read by B through a lane multiplexer. A
  byte-enabled true dual-port RAM is left in logic by Quartus Prime Pro (276007, PSX's finding). Cost: one more
  512x64 array, 2 M20K.
- **`PI.vhd:954`** writes 16 bits and reads 32: `n64_a5_sdp` has a narrow-write branch (a row of write-width lanes,
  read whole).

## Kept and not kept

Kept, and compared on every clock edge by `tb/de25/n64_ram_tb.sv`:
- read data one clock after the address (altsyncram's `UNREGISTERED` output, address registered);
- a port's clock enable holds its address, data and write enable, so `q` holds;
- a port that writes reads its own new data (`NEW_DATA_NO_NBE_READ`). With byte enables, the masked bytes read their
  old value; Intel's model leaves them undefined, and the bench does not compare undefined bits;
- mixed widths: narrow address n is wide word n / R, lane n mod R, lane 0 the least significant;
- RamMLAB: write address, data and enable registered on `inclock`, read combinational from `rdaddress`.

Not kept: the mixed-port read-during-write (one port reads a word the other wrote in the same clock, or across two
clocks within one period). It is `DONT_CARE` in `rtl/dpram.vhd` and `CONSTRAINED_DONT_CARE` in `rtl/RamMLAB.vhd`, so
the core cannot rely on it; the bench skips those compares (40 ns window) and counts them.

## Bench

`tb/de25/n64_ram.sh ALTERA_MF_V` (Intel's `altera_mf.v` from a Quartus installation's `eda/sim_lib`; never committed):
1. `n64_ram_sites.py --table`, then every `dpram*` site's shape is looked up in the VHDL shape tables and its census
   class checked against the form's;
2. GHDL analyses `n64_ram_a5.vhd` (VHDL-2008);
3. iverilog runs `n64_ram_tb.sv`: 25 cases, one per distinct shape and clock pair of the census (clk1x 16 ns, clk2x
   8 ns, clk93 10.667 ns aligned every 32 ns, and an unrelated clk_vid), 20,000 clk1x cycles each, random addresses
   biased to collide, random clock enables and byte enables.

Result 2026-12-08: `PASSED: n64_ram dispatch, 26 sites against 19 shapes`; `compares 808182, skipped 45347
(mixed-port read-during-write), errors 0`; `PASS n64_ram_a5 808182`.

Planted faults, each caught (run in scratch copies): own-port read returning old data (`n64_a5_tdp`), the narrow-write
lane order swapped, the `tdp_mixed` lane multiplexer swapped, byte enables ignored in either IMEM copy, the read
clock enable ignored, the MLAB writing the read address, one shape dropped from a table.

## Owed

- **Inference on Quartus Prime Pro, UNMEASURED.** The forms follow PSX's, which the PSX DE25 build inferred, but three
  are new: the narrow-write branch of `n64_a5_sdp` (`PI.vhd:954`), the 32-to-2-bit ratio (`VI_videoout.vhd:379`) and the
  byte-enabled lanes of `n64_a5_tdp_be`. After T13's synthesis, every RAM of these files must be reported inferred,
  with no Info 276007 under `emu` (PSX's `tb/de25/psx_ram_inferred.sh` does that check and can be copied).
- `de25/tools/lint-a5.sh` rule (3) (an array written under two clocks) needs the project file (T12); every array in
  `n64_ram_a5.sv` is written under one clock.
