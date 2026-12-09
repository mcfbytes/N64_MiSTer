# What the host Main must do for the N64 core on the DE25-Nano

Status: 2026-12-08, written from `de25/SPEC.md` (revision 2) sections 4.5, 2.6 and 2.7. Nothing here has run on a
board. These are dependencies of this core on **the host Main**, the program that drives the DE25's LW bridge, OCRAM
rings and DDR aperture. The host Main is out of this repository's scope; nothing here is work for it.

## 0. How to read this

- **Source marks.** Every requirement names the line it comes from. Short names:
  - `N64.sv:N`, `rtl/...:N`, `sys/...:N`, `docs/...:N` are files in this repository.
  - `upstream Main <path>:N` is the upstream MiSTer Main source (a checkout of its master), cited only for what that
    program does today on the DE10. Those lines were re-read when this was written.
  - `BR docs/...:N` is `/mnt/source/Buildroot_MiSTer/docs/` (the system image's documents).
- **INFERRED** means the statement is reasoning, not something a file or a board shows. **UNMEASURED** means it
  needs a board.
- **Phase 1** is the first board build; **phase 2** adds features one at a time when the host Main serves them
  (SPEC.md section 4.2). Phase-1 requirements have the weight stated in the "Without it" column.
- The core on the DE25 is a build of `N64.sv` with `MISTER_DE25`. Where upstream Main's N64 code is mentioned, it is
  what the DE10 core is served by now.

## 1. The three that come first

If only these are met, a cart can load. Each has no fallback.

| # | Requirement | Without it |
|---|---|---|
| **H0** | Never run upstream Main's N64 DDR code untranslated on this board. | Upstream writes the physical addresses `0x3200_0000` (ROM) and `0x30C0_0000` (IPL) (upstream Main `support/n64/n64.cpp:1614-1615`; the mapping call is `:2444-2445, 2568, 2764`). INFERRED: on this board those CPU addresses are not DDR. Nothing loads, or the CPU hangs on an access nothing answers (`docs/DE25.md:590-591`). |
| **H1** | Translate every DDR load address: CPU address = core address + `0x8000_0000` (`docs/DE25.md:332-334`). ROM `0xB200_0000`, IPL `0xB0C0_0000`, disk `0xB600_0000`, savestates `0xBC00_0000`. | The same as H0: no cart, disk, IPL or savestate arrives, and the 64DD save-back (section 4.3) reads the wrong memory. |
| **H10** | The phase-1 OCRAM session: raise RUN, complete the hello, bind the OSD (`H_BIND` bit 11, in effect when `C_BIND` shows it), send the PIF and GB ROM downloads as ring-1 frames, and wait for `C_IDX[1]` before the next link word (`docs/OCRAM_MAILBOX.md:234, 244, 298-299, 543-544`). | The SPI arms stay in the core and carry the same traffic, so the core still works. Board test B3a (which proves the OCRAM carriers) fails, and the build's claim that its OSD and downloads use OCRAM is untested. |

H0 and H1 are one rule seen twice: the aperture is the only way the host reaches the core's DDR window, and it is
reached by core address + `0x8000_0000` (`BR docs/de25-memory-interfaces.md:167`). The aperture reaches core
addresses `0x1E00_0000` up to `0x4000_0000` only, that is CPU `0x9E00_0000` up to `0xC000_0000`
(`docs/DE25.md:332-334`); every address in section 2 is inside it except RDRAM (section 2, last row).

## 2. Addresses and indices

The core's `CONF_STR` states them; the host reads them from it as it does for the DE10 core
(`N64.sv:296-300`; upstream Main `user_io.cpp:720-746` for the savestate range, `menu.cpp:2434-2440` for a load address).

| What | Index | Core address (DDR window) | CPU address on the DE25 | Source |
|---|---|---|---|---|
| Cart ROM fastload (`FS1`) | 1 | `0x3200_0000` | `0xB200_0000` | `N64.sv:297`; `upstream Main support/n64/n64.cpp:1614` |
| 64DD disk image (`F3`) | 3 | `0x3600_0000` | `0xB600_0000` | `N64.sv:298`; `rtl/DDR3Mux.vhd:35-41` |
| 64DD IPL (`F4`) | 4 (boot IPL) or 5 | `0x30C0_0000` | `0xB0C0_0000` | `N64.sv:299`; `upstream Main support/n64/n64.cpp:1615, 2547` |
| Savestate slot | none (`SS` field) | `0x3C00_0000`, size `0x100_0000` | `0xBC00_0000` | `N64.sv:296`; `rtl/DDR3Mux.vhd:35-41` |
| PIF ROMs `boot0.rom`, `boot1.rom` | `0x00`, `0x40` | none: a stream into the core | none | `upstream Main user_io.cpp:1613-1617`; `N64.sv:544` |
| `boot2.rom` | `0x80` | do not send before T20 (H8) | | `SPEC.md` section 1.2 |
| Game Boy transfer ROM (`F2`) | 2 | none: a stream into the core | none | `N64.sv:300` |
| RDRAM (cheats, phase 2 only) | none | `0x3000_0000` (LPDDR4B; not in the aperture) | `0x7000_0000` through the CPU window `0x4000_0000` + `0x3000_0000` | `SPEC.md` section 2.7; `docs/DE25.md:427-430` |

- The core decodes the download index as `ioctl_index[5:0]` equal to 1 (cart), 3 (disk), 4 (boot IPL) or 5 (IPL)
  at the falling edge of `ioctl_download` (`N64.sv:579-583, 605-622`).
- A download that ends with index 1 starts the ROM copy: the core reads the size from `ioctl_addr` at that moment
  (`N64.sv:605-609`). Upstream Main puts that size there by sending it with the start of the download
  (`upstream Main user_io.cpp:2056-2067`; `sys/hps_io.sv:1299-1300`). The host sends the size, with no data bytes
  for the cart, the IPL or the disk, whose bytes go through the aperture.
- With the "Clean HDMI" option the core writes its framebuffer at `0x3100_0000` + buffer number (`rtl/VI_videoout.vhd:289`).
  The host does not touch it.

## 3. Requirements, all of them

| # | Requirement | Why | Source |
|---|---|---|---|
| H0, H1, H10 | Section 1 | | Section 1 |
| H2 | Finish the memory copy, and make it visible in DDR, before the frame that ends the download. | The core starts its ROM copy on the falling edge of `ioctl_download` (`N64.sv:605-609`). The aperture is mapped write-combining, so a store barrier is needed. INFERRED. | `N64.sv:605-609`; `BR docs/de25-memory-interfaces.md:167` |
| H3 | Mount the save image while the cart download is still active, then end the download. Send N64's start and end frames on the link; if the host sends them on ring 1, wait for `C_IDX[1]` before the link's mount. | The core's save load needs `img_mounted` during the download (`bk_load`). The fabric does not order ring 1 against the link. Upstream Main does this order today: it mounts the saves, then ends the download. | `N64.sv:734`; `docs/OCRAM_MAILBOX.md:543-544`; `upstream Main support/n64/n64.cpp:2942-2945` |
| H4 | Apply upstream Main's N64 save split and merge to mount-slot `REQUEST` and `WRITE` records (phase 2 only). | The core's save format is the DE10's, a pak or EEPROM image the host splits by size. | `upstream Main user_io.cpp:3338` |
| H5 | After a load, wait for `SHELL_STAT` bit 3 (ready) or bit 4 (failed) before the cart load, and report bit 4 to the user. PIF ROM uploads may start at once. Release the reset request before the frame that ends a cart download. | The LPDDR4B calibrates after every load, 1.19 s on the bench. Under the reset request the DDR ports answer a read with zeros, and a ROM copy started then copies zeros. The DE10's rule is the same. | `docs/DE25.md:419-426`; `sys/de25/ddr_axi4.sv:53-57, 62-63`; `sys/de25/sys_top_de25.sv:1145, 1160-1165` |
| H6 | Before any load: clear RUN and wait for `C_HELLO` = `0x51540000`. After any load or reset: enable the PAD window again. | A load abandons a transaction in flight and can hang the HPS. The PAD enable clears on a load, a warm reboot and an HPS reset. | `docs/DE25.md:480-488, 319-323` |
| H7 | Cheats, phase 2: poke RDRAM at CPU `0x7000_0000`. Until then offer none for this core. | With RDRAM on LPDDR4B, upstream Main's pokes at `0x3000_0000` land in unused HPS memory and do nothing. The phase-1 `CONF_STR` has no cheat lines. | `SPEC.md` section 2.7; `upstream Main support/n64/n64.cpp:1574`; `N64.sv:302-303` |
| H8 | Until the T20 build, never send index `0x80` (`boot2.rom`) to this core. | The core stores index `0x80` over the NTSC PIF ROM slot, because it decodes `ioctl_index[6]` alone. A `boot2.rom` on the card is therefore harmful. Upstream Main sends it (`i` = 2 gives index `2 << 6`). | `N64.sv:544`; `upstream Main user_io.cpp:1613-1617`; `SPEC.md` section 1.2 |
| H9 | Do not rely on `vsync_adjust`, direct video, or the PLL words of command `0x20`. | The DE25 pixel clock is fixed at 148.5 MHz; the PLL words are accepted and ignored. | `docs/DE25.md:496-497` |

Also from the core's choices, not numbered in the spec:

- **Pads** go over LW PAD: a pad word is a full 32-bit store at `PAD + (opcode << 10) + (index << 2)`, once per
  change. Opcodes `0x02`, `0x03`, `0x10`, `0x11` for pads 1-4 and `0x1A` index 0-3 for the left sticks
  (`docs/LW_BRIDGE.md:494-497`; `docs/DE25.md:319-323`). The SPI arms stay as the fallback (SPEC.md section 4.3).
- **The phase-1 session.** Rumble, mouse and the RandNet keyboard stay on SPI in phase 1 (SPEC.md section 4.3).

## 4. The order of steps

### 4.1 Core load and session start

1. Clear RUN. Read `C_HELLO` until it is `0x51540000` (bounded at 1 ms). If it never comes, do not load over a
   master that cannot be proved stopped, and say so (H6; `docs/DE25.md:480-488`).
2. Load the core.
3. Wait for `SHELL_STAT` bit 3, or bit 4: on bit 4 the memory failed and the core stays in reset; report it
   (H5; `docs/DE25.md:422-426`).
4. Raise RUN, complete the hello, bind the OSD (H10; `docs/OCRAM_MAILBOX.md:234, 244, 298-299`).
5. Enable the PAD window: store the key `0x4C57_0001` to ENABLE and read OPEN until the PAD entry is set; a store
   before that is dropped (H6; `docs/DE25.md:319-323`).
6. PIF ROMs (index `0x00`, `0x40`) and the Game Boy transfer ROM (index 2) are streams (SPI, or ring 1 with H10) and may start as soon as
   step 4 is done: they do not need the memory (H5).

### 4.2 Cart load (the fast path)

1. Step 3 above has passed, and the reset request is released (H5).
2. Set the index to 1 and start the download with the cart's size, as upstream Main does
   (`upstream Main support/n64/n64.cpp:2733, 2771`; section 2 here for why the size is sent).
3. Map the aperture at CPU `0xB200_0000` (H0, H1) and copy the file into it (`upstream Main support/n64/n64.cpp:2764`).
   Upstream Main maps the region the same way (`upstream Main support/n64/n64.cpp:2764`), so only the mapping changes.
4. Make the copy visible (H2).
5. Mount the save image for this cart, before the download ends (H3; `upstream Main support/n64/n64.cpp:2942-2945`).
6. End the download. The core starts the ROM copy on that edge (`N64.sv:605-609`); the copy runs inside the core.
7. Enable the PAD window again if the load reset the core (H6).

### 4.3 64DD: IPL, then disk

1. IPL: set the index to 4 (boot IPL) or 5, start the download with the IPL's size, copy the file to CPU
   `0xB0C0_0000`, and for index 4 also to `0xB200_0000` (the boot copy), then end the download
   (`upstream Main support/n64/n64.cpp:2440-2464, 2547`; `N64.sv:613-618`). Upstream clears both regions first. Visible before the end (H2).
2. Disk: set the index to 3, start the download with the expanded disk size, copy to CPU `0xB600_0000`, end the download
   (`upstream Main support/n64/n64.cpp:2564-2614`; `N64.sv:610-612`).
3. **Write-back.** The 64DD writes sectors in DDR and leaves dirty markers; the host reads the image back from the
   same region to save it (`upstream Main support/n64/n64.cpp:1696-1700`; `rtl/PI_DD.vhd:60-61, 860-935`). Through the
   aperture that read is at CPU `0xB600_0000` (H1). On the DE25 a read here shares the HPS port with the scaler;
   only 64DD sector reads from the core happen during play (SPEC.md section 2.2).

### 4.4 Saves

- **Phase 1.** Block slot 0 over SPI, as on the DE10: the core asks for and writes back pak, EEPROM, SRAM and Flash
  images in blocks (SPEC.md section 4.3, `rtl/savemem.vhd`). Nothing new for the host except H3's order.
- **Phase 2 (T19).** Mount slot 0 over OCRAM, with the SECTOR tier on a placeholder slot (SPEC.md section 4.3). The
  host must bind the mount slot (`H_SECTOR`, `docs/OCRAM_MAILBOX.md:235`) and serve `REQUEST` and `WRITE` records in 128-word frames (BLKSZ 2),
  applying H4. Not before the build with `MISTER_OCRAM_MOUNT0_SLOT` exists and the host serves it.

### 4.5 Savestate load

Saving is disabled in the core (`N64.sv:826`); only the load is wired (`N64.sv:827`). The host fills the slot at CPU
`0xBC00_0000` (core `0x3C00_0000`, size `0x100_0000`) through the aperture (H1, H2), then triggers the load the way upstream Main does for the DE10 core. The core reads the slot on the port that serves HPS memory and writes RDRAM, which is on the fabric
memory (SPEC.md section 2.7).

### 4.6 Cheats (phase 2)

Map RDRAM through the CPU window at `0x4000_0000 + 0x3000_0000 = 0x7000_0000` and poke it there (H7). Each poke costs
0.5-0.9 microseconds (`docs/DE25.md:427-430`). Only when the build has `MISTER_DE25_DDRAM2_CPU`. Until then the
`CONF_STR` has no cheat entries, and a host that offers cheats for this core does nothing.

### 4.7 A host reset during play

Words the core is owed by DDR still arrive (`sys/de25/ddr_axi4.sv:53-57`), and the core resumes. Release the reset
request when the host is done with it (`sys/de25/sys_top_de25.sv:1160-1165`); a cart download must not end while the
request is up (H5).

## 5. What fails, summarised

| If the host Main | Then |
|---|---|
| does not translate (H0, H1) | no cart, disk, IPL or savestate loads; INFERRED, the CPU may hang |
| ends the cart download with the reset request up (H5) | the ROM copy copies zeros; the core boots a blank cart |
| skips the visibility barrier (H2) | INFERRED: the core's ROM copy may read part of the ROM as stale data; UNMEASURED |
| mounts the save after the download ends (H3) | the core's save load has no `img_mounted` to act on |
| sends index `0x80` before T20 (H8) | the NTSC PIF ROM is overwritten |
| offers cheats (H7), phase 1 | no effect, the pokes land in unused memory |
| does not meet H10 | the SPI arms carry the OSD and the PIF and GB ROM streams; the core works, board test B3a fails |
