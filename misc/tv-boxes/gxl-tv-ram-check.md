# RAM and load check on the Bestv R3300-L

| Field | Value |
|-------|-------|
| Status | Plan. The hung load was power-cycled. A later SD boot reached `=>` after one `sha fail.` boot |
| Date | 2026-12-13 |
| Board | `bestv-r3300-l` |
| Card | `tmp/p212-792-v1070.sd.bin` |
| Log | `tmp/stb-debrick-r3300l/stb-debrick-r3300l-86` |
| Related | T-0170, T-0171, T-0172, T-0173 |

This file is the lab plan for the Bestv RAM and file-load results. It
is not part of the definition suite. It adds no requirement. *24* stays
"not tested" until a Janus userspace has booted.

## 1. What the two results are

The USB stick copy in `tmp/usb-boot-on-disk` matches `tmp/usb-boot`.
`/vmlinuz` is 49441280 bytes, `0x2f26a00`, CRC `29802e81`.

`load usb 0:1 08200000 /vmlinuz` printed `49441280 bytes read`. The
following `crc32 08200000 2f26a00` printed `e69e10b9`, twice. Several
windows matched the file. Five addresses stepped by `0x1e0000`,
`0x0a3830f0`, `0x0a5630f0`, `0x0a7430f0`, `0x0a9230f0`, and
`0x0ab030f0`, each read the same eight words. The file has that window
only at Image offset `0x21830f0`. CPU writes of `a5a5a5a5` at
`0x0c000000` and `5a5a5a5a` at `0x0c1e0000` read back as written.

The next command was `load mmc 2:1 08200000 /vmlinuz`. The log ends on
that line. No byte count and no new prompt follow. Earlier boots of
this unit also stopped in that same eMMC load, with no byte count.

The USB result and the eMMC hang are different shapes. The USB command
finished and left the wrong bytes in RAM. The eMMC command has not
finished. A hang can come from the MMC host, from a DMA wait, or from a
DRAM access that does not return. The hang alone does not show bad RAM.
The two results can still share a cause, because both transfers use
destination `0x08200000` and a file of this size. That is unmeasured.

## 2. Stop rules

Do not type into the hung `load` line. Power-cycle with pin 9 held to
ground, wait for `=>`, and start at step 1.

This RAM check does not write the eMMC. The SD and eMMC compare is a
separate step in `misc/tv-boxes/gxl-tv-flash.md` (T-0174). Do not run
`mmc dev 1` on an empty slot. Do not run `booti`, `sysboot`, `update`,
`usb_burn`, or `usb_update`. Do not copy the stock `ddr_set` body into
this BL2 (T-0170).

Run one batch at a time. If a command prints no result line and no
`=>`, stop. Record the last command. Power-cycle with pin 9 held before
the next batch.

`mw` returns to `=>` with no other line. That prompt is the result.
`Unknown command` is a result. It is not a hang.

## 3. Already ruled out

| Claim | Why it is already out |
|-------|------------------------|
| The USB file is the wrong file | `tmp/usb-boot-on-disk/vmlinuz` matches the host file, CRC `29802e81` |
| The USB load read a short file | The printed count is 49441280 |
| The wrong CRC is a one-time read glitch | The same buffer printed `e69e10b9` twice |
| Every window in that buffer is wrong | The head, `0x083e0000`, `0x09b430f0`, `0x09d230f0`, and `0x0a1a30f0` matched the file |
| Stock firmware exempts a bad-DRAM hole at this range | Stock Linux maps 1024 MB linearly. The reserved nodes are CMA and firmware, not a hole at `0x0a000000` |
| A global CPU alias of `0x1e0000` | `0x0c000000` and `0x0c1e0000` kept two different written words |

## 4. Factors still open

1. The USB DMA wrote the wrong bytes.
2. The DMA wrote the file, and a later CPU read of that range returns another window.
3. The data cache kept stale lines after the DMA.
4. A remaining DDR difference, including `ddrt` and `rd_adj_per`, changes RAM under a long transfer.
5. An address alias exists only in part of the range.
6. The load path reused one buffer and wrote that buffer to several destinations.
7. DRAM cells in this range are bad, and the stock firmware does not know it.
8. The eMMC hang is the MMC path, and the USB CRC fault is a separate fault.

## 5. Step 1. CPU writes, no storage DMA

This step uses only the CPU. It rules factor 7 in or out for the tested
addresses, and it rules factor 5 in or out for CPU reads.

After `=>`:

```text
mw.l 0a3830f0 11111111 1
mw.l 0a5630f0 22222222 1
mw.l 0a7430f0 33333333 1
mw.l 0a9230f0 44444444 1
mw.l 0ab030f0 55555555 1
md.l 0a3830f0 1
md.l 0a5630f0 1
md.l 0a7430f0 1
md.l 0a9230f0 1
md.l 0ab030f0 1
mw.l 08200000 a5a5a5a5 400
crc32 08200000 1000
mw.l 0c000000 a5a5a5a5 400
crc32 0c000000 1000
```

| Result | Meaning |
|--------|---------|
| The five `md` lines print `11111111`, `22222222`, `33333333`, `44444444`, `55555555` | CPU reads of those five addresses are distinct. A CPU alias of `0x1e0000` is out for this chain |
| Two or more of those `md` lines print the same word | CPU reads of this chain alias, or the later write did not land. Factor 5 stays open for CPU access |
| Both `crc32` lines print `4a9d36c6` | The CPU can fill and read `0x1000` bytes at `0x08200000` and at `0x0c000000` |
| A `crc32` line differs from `4a9d36c6`, or an `md` word differs from the written word | That address does not hold a CPU write. Factor 7 stays open for that address |
| A command prints no `=>` | Stop. This CPU access did not return |

This step overwrites the previous kernel buffer. That buffer is already
not the file.

## 6. Step 2. Data cache

This step rules factor 3 in or out, if the command exists.

```text
dcache
dcache flush
```

| Result | Meaning |
|--------|---------|
| `Unknown command 'dcache'` | This image has no `dcache` command. Record that. Leave factor 3 open. Continue at step 3 |
| `Data (writethrough) Cache is ON` or `OFF` | The command exists. Continue with the next batch |

If `dcache` exists:

```text
dcache off
mw.l 0a3830f0 11111111 1
mw.l 0a5630f0 22222222 1
mw.l 0a7430f0 33333333 1
mw.l 0a9230f0 44444444 1
mw.l 0ab030f0 55555555 1
md.l 0a3830f0 1
md.l 0a5630f0 1
md.l 0a7430f0 1
md.l 0a9230f0 1
md.l 0ab030f0 1
```

Then do step 3 with the cache still off. After that USB CRC, run
`dcache on` before any later boot of the kernel. Do not boot the kernel
in this plan.

| Result | Meaning |
|--------|---------|
| With cache off, the USB CRC at `0x0c000000` is `29802e81`, and with cache on it was not | Factor 3 is the fault for that load |
| With cache off, the USB CRC is still wrong | Factor 3 is not the only fault |
| The five CPU words stay distinct with cache off and aliased with cache on | The alias is in the cache path |

## 7. Step 3. USB load to the other address

This step separates the USB path from destination `0x08200000`.
`0x0c000000` plus `0x2f26a00` ends at `0x0ef26a00`, inside the 1 GiB.

```text
usb start
usb storage
load usb 0:1 0c000000 /vmlinuz
crc32 0c000000 2f26a00
md.l 0c000000 4
md.l 0e1830f0 4
```

`0x0e1830f0` is `0x0c000000 + 0x21830f0`. The file words there are
`00657461 63617274`.

| Result | Meaning |
|--------|---------|
| `49441280 bytes read`, CRC `29802e81`, and both `md` lines match the file | USB DMA can place this file in RAM at `0x0c000000`. The earlier fault is tied to destination `0x08200000`, or to that earlier boot |
| The byte count is right and the CRC is not `29802e81` | The USB path can finish and still leave the wrong bytes. Factor 1 or factor 2 stays open for this destination too |
| `load` prints no byte count | Stop. The USB load to this address did not return |
| `usb start` finds no storage device | Stop. Do not load |

## 8. Step 4. eMMC file size, then eMMC load to `0x0c000000`

This step asks whether the eMMC copy of `/vmlinuz` can land in the
address that step 3 just tested. It does not repeat the hung load at
`0x08200000`.

```text
mmc dev 2
size mmc 2:1 /vmlinuz
printenv filesize
```

| Result | Meaning |
|--------|---------|
| `filesize=2f26a00` | The eMMC file size matches. Continue |
| `mmc dev 2` or `size` prints no result | Stop |
| `filesize` is another value | The eMMC file is not this `/vmlinuz`. Stop this step |

```text
load mmc 2:1 0c000000 /vmlinuz
crc32 0c000000 2f26a00
md.l 0c000000 4
md.l 0e1830f0 4
```

| Result | Meaning |
|--------|---------|
| `49441280 bytes read` and CRC `29802e81` | The eMMC path can place this file at `0x0c000000`. The hang at `0x08200000` is tied to that destination or to that earlier command |
| The byte count is right and the CRC is wrong | The eMMC path can finish and still leave the wrong bytes. Compare the CRC with the USB CRC from step 3 |
| `load` prints no byte count | Stop. The eMMC hang also happens at `0x0c000000`. Factor 8 stays open, and the hang is not limited to `0x08200000` |

## 9. Step 5. One short eMMC read at `0x08200000`

Run this only after step 1 has shown that the CPU can fill
`0x08200000`. The length is `0x100000`. The file CRC of those bytes is
`cd28b66c`.

```text
load mmc 2:1 08200000 /vmlinuz 100000 0
crc32 08200000 100000
md.l 08200000 4
```

| Result | Meaning |
|--------|---------|
| `1048576 bytes read` and CRC `cd28b66c` | A 1 MiB eMMC read can land at `0x08200000`. The hang is in the longer transfer |
| The byte count is right and the CRC is wrong | The short eMMC read finished and the bytes are wrong |
| `load` prints no byte count | Stop. The hang starts inside the first 1 MiB at this destination |

Do not start the full `load mmc 2:1 08200000 /vmlinuz` again in this
plan. That command is the hang already recorded.

## 10. Step 6. Buffer reuse

Run this only after one load in step 3 or step 4 has printed the byte
count. Read the loaded window and the window `0x1e0000` later, before
any second load.

For a load at `0x0c000000`:

```text
md.l 0e1830f0 8
md.l 0e3630f0 8
md.l 0e5430f0 8
```

The file words at those offsets are the string window, then
`94005d5a 94005d6f`, then zeros.

| Result | Meaning |
|--------|---------|
| The three windows match the file | This load did not repeat the string window at `+0x1e0000` |
| The three windows are the same string | Factor 6 stays open for this load path |
| Step 3 and step 4 disagree | The repeat follows one load path |

## 11. Step 7. DDR parameters, last

Do not change `ddrt`, `rd_adj_per`, or the `ddr_set` body until steps 1
through 6 have a result. A DDR change is a new card. The stock
`ddr_set` body already restarted this BL2 after `DataBus test pass!`
(T-0170). `AddrBus test pass!` on the current card does not close
factor 4. It also does not make factor 4 the first test.

## 12. How a factor is closed

| Factor | Closed when |
|--------|-------------|
| 1. USB DMA wrote the wrong bytes | A USB load prints the byte count and the CRC is `29802e81` |
| 2. Later CPU read returns another window | Step 1 keeps the five CPU words distinct, and a load whose CRC matches still reads those file windows |
| 3. Data cache | `dcache off` and `dcache` on give the same CRC, or the command is absent and a later image is needed |
| 4. Remaining DDR differences | Steps 1 through 6 already give a matching CRC and a returning eMMC load. A DDR change is then a separate card |
| 5. Partial address alias | Step 1 keeps the five words distinct, and step 6 reads three different file windows |
| 6. Reused load buffer | Step 6 reads three different file windows after the load |
| 7. Bad DRAM cells | Step 1 holds the CPU writes, and one DMA load into that range keeps CRC `29802e81` |
| 8. eMMC hang is only the MMC path | Step 4 returns at `0x0c000000`, and step 5 shows whether `0x08200000` accepts a 1 MiB eMMC read |

A matching CRC is the condition for any later `booti`. This plan does
not boot the kernel.
