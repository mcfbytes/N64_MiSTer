# T07a: VHDL sign-loss audit

Status: list and verdicts by the T07a worker (Tier S), reviewed in the wave-1 review: verdicts confirmed, and the
one fix below applied to `rtl/VI_linefetch.vhd:191`.

## Question

Quartus Pro drops the sign of a negative integer that reaches a `NATURAL` operand (PSX commit 6fa3daa (r); not
re-checked here). The risk is `to_unsigned(<integer expression>, N)` where the integer can be negative.
Unsigned-minus-unsigned expressions are fixed-width modular arithmetic: no integer is involved, so no sign is lost.

## Method

`git grep -n 'to_unsigned(to_integer\|to_unsigned(.*-' -- 'rtl/*.vhd'` at this tree (a3139ec + T01..) returns
**17 lines**, the spec's count. Two of them (`RDP.vhd:692`, `RDP_BlendColor.vhd:155`) are not integer sites at all. The
grep also misses integer arguments built without a `-` or `to_integer`; every other `to_unsigned(` with a
non-literal first argument (146 `to_unsigned(` lines in all) was read as well. Ranges come from the declared
types and the guards cited. "Safe" means the integer cannot be negative.

## The 17 grep hits

| # | Site | Integer expression | Range | Verdict |
|---|---|---|---|---|
| 1 | `PI.vhd:721` | `127 - misAlignSave` | `misAlignSave` is `integer range 0 to 7` (`PI.vhd:116`): 120..127 | Safe |
| 2 | `RDP.vhd:692` | constant `22` | 22 | Not a site |
| 3 | `RDP_BlendColor.vhd:155` | `to_unsigned(16#FF#,8) - color_1_A` | unsigned 8-bit, no integer | Not a site (modular, `FF - x` never wraps) |
| 4 | `RDP_TexFetch.vhd:246` | `TmemAddr + index_T * Tile_line` | all three unsigned (9, 10, 9 bits): 0..262143 | Sign safe. Value can exceed 12 bits; `to_unsigned` truncates (TMEM wrap, as on the DE10); a simulator warns |
| 5 | `RDP_TexFetch.vhd:247` | same with `index_TN` | same | Same as 4 |
| 6 | `RDP_TexTile.vhd:131` | `16 - maskShift` (shift count) | `maskShift` is 0..10 (`RDP_TexTile.vhd:130`): 6..16 | Safe |
| 7 | `RDP_Zbuffer.vhd:232` | `to_unsigned(6,3) - old_Z_mem_2(15:13)` | unsigned 3-bit, guarded by `< 7` | Not a site (no integer; guard keeps it 0..6) |
| 8 | `RDP_Zbuffer.vhd:381` | `15 - to_integer(dzPixEnc)` | inside `dzPixEnc >= 12` (`:380`), 4-bit: 0..3 | Safe |
| 9 | `RSP_core.vhd:1967` | `to_unsigned(i,4) - vectorAddrEleAdd` | unsigned 4-bit, modulo 16 is the intent | Not a site |
| 10 | `RSP_core.vhd:1972` | `('0' & to_unsigned(i,3)) - ...` | same | Not a site |
| 11 | `RSP_core.vhd:1977` | `(to_unsigned(i,2) & "00") - ...` | same | Not a site |
| 12 | `RSP_core.vhd:1980` | `x"8" + (...) - ...` | same | Not a site |
| 13 | `RSP_divsqrt.vhd:79` | `31 - i`, `i` in 0 to 31 | 0..31 | Safe |
| 14 | `VI_filter.vhd:194` | `to_unsigned(7,3) - proc_pixel_Mid.c` | unsigned 3-bit (`VI_package.vhd:55`) | Not a site (no integer; `7 - c` never wraps) |
| 15 | `VI_linefetch.vhd:191` | `VI_ORIGIN + ram_offset`, `ram_offset` is **signed** | see below | **NEGATIVE POSSIBLE** |
| 16 | `VI_videoout_sync.vhd:196` | `vposNew - vDisplayStart` | guarded by `vposNew >= vDisplayStart` (`:195`); max 511 | Safe |
| 17 | `VI_videoout_sync.vhd:202` | same | guarded by `vposNew >= vDisplayStart` (`:201`) | Safe |

### Site 15: `rtl/VI_linefetch.vhd:191`

- `ram_offset` is `signed(24 downto 0)` (`:76`). At the first `REQUESTLINE` of a frame it is set to
  `-lineWidth - line_prefetch` (`:164`), and for a serrate field in direct mode to `-lineWidth` (`:161`).
  `line_prefetch` is 4 or 8 (`:96`).
- The sum `VI_ORIGIN + ram_offset` is negative whenever `VI_ORIGIN < lineWidth + prefetch`. A game that points
  `VI_ORIGIN` at the bottom of RDRAM, or at 0 while the VI is on, gets it. Reachable. INFERRED; no trace was run.
- On Quartus 17 the result is the 28-bit two's-complement wrap (the address `0xFFFxxxx`). INFERRED, not
  checked on any compile; it is what makes the fix below behaviour-preserving.
- Fix, applied by the wave-1 review:
  `rdram_address <= unsigned(to_signed(to_integer("0000" & VI_ORIGIN) + to_integer(ram_offset), rdram_address'length));`
  `to_signed` accepts a negative integer and the `unsigned()` cast reinterprets the same 28 bits. It is
  identical to the wrap for every value, so DE10 behaviour is unchanged in a simulator that does not trap.
  In GHDL the original traps on a negative argument, the fixed form does not.

## Sites the grep does not find

| Site | Integer | Range | Verdict |
|---|---|---|---|
| `VI_filter.vhd:188` | `to_unsigned(dedither_clamp(i),8)`; type `integer range -8 to 263` (`:52`) | `dedither_clamp = mid + add` (`:132`), `add` in -8..+8 | Type allows negative, **value cannot**: `add = -k` needs a neighbour with `(7:3)` below `mid(7:3)`, so `mid >= 8`, so `mid + add >= 0` (INFERRED). Safe; the type range is the only reason it looks open |
| `cpu_FPU.vhd:1393` | `MUL_exp_calc`, `range -4095..4095` | the `< 0` branch at `:1384` takes the negatives; `0` falls to the else and is fine | Safe |
| `cpu_FPU.vhd:1480` | `DIV_exp_calc` | the `<= 0` branch at `:1472` takes it | Safe |
| `cpu_FPU.vhd:1602` | `CDS_exp`, `range -2047..2047` | `< 0` (`:1585`) and `= 0` (`:1597`) are earlier branches; else is 1..254 | Safe |
| `cpu_FPU.vhd:1655` | `CID_exp` | `0`, or `127/1023 + (55 - clz)` with `clz <= 56` (`:1637-1648`): at least 126 | Safe |
| `cpu_FPU.vhd:1538, 1540` | `(to_integer(expA_1) + 1023) / 2` | unsigned sum | Safe |
| `RDP.vhd:648-733` | `(to_integer(FBsize) + n) / d` | unsigned | Safe |
| `PI_DD.vhd:864-913`, `savestates.vhd:344-551`, `SyncRamDualByteEnable.vhd:117-118` | counts and addresses | `natural`/`unsigned` sources | Safe (not traced further) |

## Result

One site can be negative: `VI_linefetch.vhd:191`. Everything else is safe or not a site. The spec's rule is
"fix only sites where the integer can be negative", so the fix list has one entry. It touches a shared VHDL
file, so it was left for the reviewer, who applied it. A GHDL check over 100,000 operand pairs (16,617 negative
sums) gave the fixed line equal to the 29-bit vector sum's low 28 bits, and to the old line for every sum >= 0.
That Quartus 17 builds the old line as that wrap is PSX 6fa3daa's finding, not re-checked by a compile here.
