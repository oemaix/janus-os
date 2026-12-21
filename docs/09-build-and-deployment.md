# 09 — Build and Deployment

| Field | Value |
|-------|-------|
| Status | Draft |
| Version | 0.1.0 |
| Last updated | 2026-12-21 |

## 1. Principles

1. The Board never builds and never evaluates Nix. All evaluation,
   compilation, and package fetching happens on the build host
   (C-001, FR-BLD-003/004/007, ADR-0017). Hot overrides are data, not a
   rebuild.
2. One command produces one flashable image (FR-BLD-001).
3. Builds are reproducible except for explicitly impure inputs
   (subscription snapshots), which can be pinned (FR-BLD-006).
4. The build host may sit in an unrestricted network *or* behind its own
   tunnel; Janus does not care how the build host reaches the Internet.

## 2. Flake layout (project)

```nix
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-<release>";
  outputs = { self, nixpkgs, ... }: {
    nixosModules.janus     = ./modules/janus;          # the option layer
    nixosModules.boards    = ./modules/boards;         # all board profiles
    lib.mkRouter           = import ./lib/mk-router.nix;
    templates.default      = { path = ./templates/default; description = "Janus router"; };
    packages.<system>      = { janus-cli; janus-build; docs-options; };
    checks.<system>        = { eval-*; vm-*; limine-bios; uboot-*; };
    overlays.default       = …;                        # pinned sing-box/xray if nixpkgs lags
    devShells.<system>.default = …;                   # `nix develop`; see the root README
  };
}
```

## 3. Flake layout (user template)

`nixosConfigurations` lives in this repo's `flake.nix`. It is not a
router file. `janus-build init` writes the tree below and adds no host
(*16* §0). `janus-build host add <name>` creates one directory under
`hosts/`.

```text
flake.nix                      # one nixosConfigurations.<name> per hosts/<name>/
flake.lock
common/default.nix             # imported for every host; a shared proxy subscription goes here. A host sets enable = false to drop one (D-0044)
hosts/<name>/configuration.nix # this router only
hosts/<name>/overrides.nix     # fleet pull writes static leases here
secrets/                       # one ciphertext file per credential (ADR-0022)
```

`flake.nix` reads the directories under `hosts/` and builds each one as:

```nix
janus.lib.mkRouter {
  modules = [
    ./common/default.nix
    ./hosts/<name>/configuration.nix
    ./hosts/<name>/overrides.nix
  ];
}
```

It also re-exports `packages.<system>.janus-build` and a development
shell that contains only that program. A hand-written flake with one
`configuration.nix` and one attribute remains valid (FR-CFG-006). The
template does not ship that shape.

`hosts/<name>/overrides.nix` is the only Nix file `janus-build fleet pull`
writes. It holds static leases copied back from that router. Proxy
subscription URLs and Wi-Fi passphrases stay in per-credential files under `secrets/`
(ADR-0022). The file name is `configuration.nix`, including under
`hosts/<name>/`. `janus-configuration.nix` and
`janus_configuration.nix` are not used.
Snake case is not the NixOS file convention, and a prefix does not help
the flake find the module.

`mkRouter` reads `janus.hardware.board` from the modules to pick the system
(`aarch64-linux`, `x86_64-linux`, `armv6l-linux`, `armv7l-linux`, `riscv64-linux`) and the
board profile. Splitting one router's `configuration.nix` into further
files is supported (FR-CFG-006, FR-CFG-011). Those files stay under that
host's directory, or under `common/` when every host imports them.

The player is `janus.setTop` on `lib.mkRouter` (D-0082). It is not a
second constructor. The options are in the tree (*08* §1i). The player
is embedded and stays off unless `player.enable` is true. `bestv-r3300-l`
and `jiesai-s65` are board ids. They share one image: the p212 FIP at
sector 1, `meson-gxl-s905x-p212.dtb`, and the D-0055 disk layout
(*10* §3.9, D-0088). U-Boot waits 2 seconds for any key and then runs
`distro_bootcmd` (T-0135). The profile does not choose a RAM size or a CMA
size. The image rules are the same: the workstation builds it, the
board only runs it, and the root and the store are read-only. The
measured user area is 7456 MiB, so the slot layout has to fit that
part. The image build measures the Nix partition and refuses a layout
over 7456 MiB. The image has not been booted on either unit. Writing the image this tree builds to the soldered eMMC bricks the unit, because the DRAM frequency is still the published p212 clock (D-0089, T-0175). The later bootloader is <https://github.com/oemaix/gxl-tv-boot>, once the faults still open there are closed.
`toybrick-tb-rk3399prod` is a board id of the same kind (*10* §3.11,
D-0087). It does not choose a bootloader, a device tree, or an eMMC
size. The lab unit is 32 GiB eMMC and 6 GiB RAM, with 4 GiB usable and
2 GiB reserved for the NPU. Other variants exist, so the profile sets
no eMMC limit. The 7456 MiB check is the television boards' user area.
`intel-nuc-d54250wyk` and `khadas-vim1` are board ids of that
kind (*10* §3.12, §3.13, D-0090, D-0091). The NUC image installs
Limine for legacy BIOS and for UEFI (D-0092). Secure Boot must be
off. The kernel takes RAM from the firmware memory map. The VIM1
image installs the `khadas-vim` FIP and
`meson-gxl-s905x-khadas-vim.dtb`. That ACS trains DDR3 at 768 MHz.
The VIM1 lab revision is unread, so the profile sets no eMMC size.

This template is a **separate git repository** from Janus OS. The user
clones nothing of the OS for day-to-day use. The first command is
`nix run github:oemaix/janus-os#janus-build -- init <dir>` (*16* §0).
`inputs.janus.url` is the train branch of the Janus that provided that
`janus-build` (`main`, or `X.Y`). `flake.lock` records the commit.
`janus-build update` follows the branch. Another train is
`janus-build update --train` (ADR-0024, §10). They do not fork Janus OS
per router, and they do not keep one branch per device inside the OS repo.
A second router is `janus-build host add <name>` in this same repo.

A **local** git repository is mandatory (FR-CFG-010). Flakes skip
uncommitted files, so the sequence is edit, commit, `nix build`. A
**remote** (GitHub or otherwise) is how that repo survives a dead laptop.
It is recommended and not required. Someone who cannot operate a remote
host can still build. The user manual, not the router, is what teaches
`git init`.

The board never holds a credential for that remote, never pushes, and
never pulls the repo to apply it (FR-OPS-010). `janus-build fleet pull`
on the build host reads the current overrides over SSH. The operator
reviews the diff and commits there.

On-site `nixos-rebuild` was considered and rejected (ADR-0017). It would
not rewrite the Nix store; it would add store paths. Doing that on the
board would still require the Nix evaluator, a writable store, and the
nixpkgs source (hundreds of megabytes) for evaluation, and a dirty tree
would silently not apply. A Raspberry Pi Zero 2 W does not have the RAM
for a NixOS evaluation. Parameter changes that humans actually make on the
router go through hot overrides instead.

## 4. Target architectures and how they are built

| Board | System | Binary cache | Default build strategy |
|-------|--------|--------------|------------------------|
| RPi 3/4, RPi Zero 2 W, NanoPi R4S, ROCK Pi 4C, Le Potato, Bestv R3300-L, Jiesai S65, Khadas VIM1 | `aarch64-linux` | cache.nixos.org | `boot.binfmt.emulatedSystems = ["aarch64-linux"]` on x86_64 host (transparent, slow for local builds but most packages come from cache) **or** native aarch64 builder **or** cross (`pkgsCross.aarch64-multiplatform`) |
| RPi 2 (BCM2836) | `armv7l-linux` | none (community only) | cross-compilation required; expect long builds; Tier 3 |
| RPi 1 Model B (BCM2835) | `armv6l-linux` | none | cross-compilation; the host platform is `armv6kz` with VFPv2, and Go binaries use `GOARM=6` (D-0095, T-0208). After 1.0. The first lab boot reached login. The fixed image has not been rebooted. |
| VisionFive 2 | `riscv64-linux` | none | cross-compilation; Tier 3 |
| Yanyu STX-R19F and the test target | `x86_64-linux` | yes | native on the build host. The STX-R19F image boots with Limine on legacy BIOS, not UEFI. |
| Intel NUC D54250WYK | `x86_64-linux` | yes | native on the build host. The image installs Limine for legacy BIOS and for UEFI (D-0092). Secure Boot must be off. |

`mkRouter` sets `nixpkgs.hostPlatform` to the board and
`nixpkgs.buildPlatform` to the build machine when
`janus.build.strategy` is `"cross"`. The default is `"emulated"` for
aarch64 and x86_64 and `"cross"` for armv6l, armv7l, and riscv64.
Every Pi 1 build sets `nixpkgs.hostPlatform` to `armv6kz` with VFPv2,
including `"emulated"` and `"native"` (D-0095). A bare `armv6l-linux`
string leaves those flags unset. Users with an aarch64 machine set
`"native"`.

nixpkgs `buildGoModule` copies `GOOS` and `GOARCH` from the host
platform and leaves `GOARM` unset. A cross build then keeps the build
compiler default `GOARM=7`. The Pi 1 needs `GOARM=6`. `mkRouter`
overlays the Go builders so `GOARM` follows `stdenv.hostPlatform.go`
on every board, including after `buildGoModule.override` (T-0208).
Drop the overlay when that builder inherits `GOARM` with `GOOS` and
`GOARCH`.

A cross image does not build nixpkgs' `cronet-go`. That package's
`build-naive` passes the host triple to the build platform's wrapped
clang with `use_sysroot` off, and the build platform's glibc then asks
for `gnu/stubs-32.h` (NixOS/nixpkgs#599930, T-0131). `mkRouter` turns
`withNaiveOutbound` and `withStaticCronet` off for that sing-box only.
Naive is not a Janus protocol. Emulated and native images keep the
nixpkgs sing-box, including cronet. Remove the overlay when that issue
is fixed.

libmad 0.16.5 in this nixos-26.11 pin fails CMake configure on 32-bit
ARM. After the 64-bit test, the ARM branch is
`elseif(CMAKE_SYSTEM_PROCESSOR MATCHES ".*(arm|ARM).*")`, and the next
condition is `if(ASO and FALSE)`. CMake does not treat lowercase `and`
as an operator. `armv7l` and `armv6l` take that branch, including the
Pi 1 platform `raspberryPi`, whose processor string stays `armv6l`.
`aarch64`, `x86_64`, and `riscv64` are 64-bit, so they take the first
branch. `aarch64` does not match `arm`. `mkRouter` applies the one-line
`AND` patch on armv6l and armv7l for every strategy. PipeWire reaches
libmad through roc-toolkit and SoX, so an rpi2 image with Soloist or
local speech needs the patch. Drop the overlay once the pin's
`pkgs/by-name/li/libmad/package.nix` fetches commit `9dd96b40` (T-0197).

`foo2zjs` 20210116 writes the build sandbox `PATH` into every installed
wrapper. That path includes gcc, so a `janus.print` image with a
`foo2xqx` queue fails `system.forbiddenDependenciesRegexes` (T-0204).
`mkRouter` rewrites the inserted `PATH` to the package's own `bin`,
`bc` (it ships `dc`), `pkgs.ghostscript`, `coreutils`, and `gnused`.
The overlay takes those four from the final package set. An overlay's
`prev.coreutils` and `prev.gnused` are rebuilt with the final stdenv
and are not the system packages (T-0204).
The wrappers call `gs`, `dc`, `basename`, `cat`, `expr`, `sed`, `rm`,
`head`, and `tr`. `foo2xqx` and `foo2zjs-pstops` are in the package. `make install`
checks `foomatic-rip` and `ex`. The wrappers do not run them, so those
stay build inputs. `pkgs.ghostscript` is the CUPS build. Its pname is
`ghostscript-with-X` because `x11Support` follows `cupsSupport`. The
queue filter already runs that `gs`. The wrapper uses the same store
path. `pbmraw` does not open an X server. A second Ghostscript with X
turned off would sit beside this one. Drop the overlay when
`pkgs/by-name/fo/foo2zjs/package.nix` no longer copies `$PATH` into
`*-wrapper`.

A path written into a build script is the package `callPackage` passed.
On a cross package set that is the board ELF. `nativeBuildInputs`
splices through `__spliced.buildHost`. The string does not, and an
explicit `PATH` hides the spliced tools. `mktemp` then exits 126.
`pkgs/image.nix` and `pkgs/slot-images.nix` take build tools from
`buildPackages`. The `/bin/sh` and `/usr/bin/env` links stay the board
`bash` and `coreutils`. The arm2hpdl check starts `buildPackages.bash`,
because `pkgs.bash` is the board's `bashInteractive`. `armv6l`,
`armv7l`, and `riscv64` take that path by default. An aarch64 board
takes it when `janus.build.strategy` is `cross` (T-0198).

A cross stdenv sets `strictDeps`. The cc wrapper and the pkg-config
wrapper export `$CC` and `$PKG_CONFIG` as the prefixed tools and do
not put `cc` or `pkg-config` on `PATH`. A build phase that calls the
bare names exits 127. `janus-usb-one` and `janus-bt-agent` call `$CC`
and `$PKG_CONFIG`. `janus-hmi-panel` and `janus-gpt-fix` already call
`$CC`. An emulated or native build still has the unprefixed names,
and `$CC` is that compiler. `armv6l`, `armv7l`, and `riscv64` take
the prefixed names by default. An aarch64 board takes them when
`janus.build.strategy` is `cross`. A Bluetooth dongle on a 32-bit or
riscv64 board builds `janus-bt-agent` on that same path (T-0200).

`lib.mkRouter` takes `buildSystem`, the machine that runs the compiler.
Pure flake evaluation has no `builtins.currentSystem`, so the default is
`x86_64-linux`. `janus-build` on any other machine evaluates the fleet
flake with `--impure`, which makes `builtins.currentSystem` that machine,
and refuses the image when the cross build is still aimed at a different
machine.

## 5. Build-time fetches

| Data | Mechanism | Purity |
|------|-----------|--------|
| nixpkgs, Janus, engines | flake inputs, fixed hashes | pure |
| Geo data | flake inputs `sing-geosite`, `sing-geoip`, and `iran-sing-box-rules`. The URL names the `rule-set` branch. `flake.lock` records the commit and the narHash. A fleet takes that lock with `janus-build update`. The router re-fetches that commit (*07* §8). | pure |
| Soloist | flake inputs `soloist-x86_64`, `soloist-aarch64`, and `soloist-armv7l`. The URL has no version. `flake.lock` records the narHash. `nix flake update` moves it. The `soloist-lock` workflow runs that update hourly through 2026-12-15 UTC, then once per UTC day. It builds the Soloist eval checks before the commit. The push uses the automatic `GITHUB_TOKEN` and does not start the eval workflow. An enabled image installs that locked build (T-0010). | pure |
| Speech | flake inputs for a released `whisper.cpp`, the released multilingual `base` weights, a released Piper from <https://github.com/OHF-Voice/piper1-gpl>, and each locked voice. `flake.lock` records the tag and the narHash. `nix flake update` moves them. A commit that is not a release is not a pin (D-0062, T-0020). An enabled image installs the program it switched on. | pure |
| Player | flake input `oh-my-nix-channel`. The URL names branch `main`. `flake.lock` records the commit and the narHash. `nix flake update` moves it. A commit hash in the URL does not move (D-0082, T-0136). An enabled image installs that locked `kodi-gbm`. | pure |
| Subscription snapshot | impure derivation (`__impure = true` or `--impure` with `builtins.fetchurl`) unless `snapshot.hash` is set (then fixed-output) | impure by default |

DoH and DoT hostnames are not resolved at build time. `janus.dns.bootstrap`
is a list of IP literals. Unset, it follows the region preset (D-0040).
There is no refresh timer for those addresses.

The build fails with a clear message if a subscription cannot be fetched
and no previous snapshot is cached (`janus.proxy.subscriptions.<n>.
allowMissingAtBuild = false` by default; when `true`, the image boots with
an empty subscription and refreshes at runtime). The field is part of the
subscription shape (*07* §3.2, *08* §6).

## 6. Image assembly

The image builder is a Nix derivation (no root, no loop mounts) that:

1. Computes the closure of `config.system.build.toplevel`.
2. Creates file system images:
   * `nix.img` — `mkfs.f2fs` sized to the closure plus 15 %, one 4 KiB
     node block per file, and 128 MiB, and at least `nix.minimumSize`
     (default 2.5 GiB). `JANUS_NIX.size` may be smaller than that floor
     and is then used as given. Populated with
     `sload.f2fs` from the closure and `/nix/var` (db, profiles);
   * `root.img` — `mkfs.f2fs`, populated with the skeleton (`/bin/sh`,
     `/usr/bin/env`, mount points, `/etc` lower dir is in the store);
   * `boot.img` — `mkfs.vfat` + `mcopy` of kernel, initrd, DTBs,
     board firmware and boot script (`extlinux.conf`, `config.txt`,
     `cmdline.txt`, `limine.conf`, U-Boot binaries as the profile dictates);
   * `state.img` — empty `mkfs.f2fs` of `state.minimumSize`; expanded on
     boot by `janus-grow-state.service` up to `state.maximumSize`
     (default 4 GiB) or the end of the media.
3. Writes the partition table with labels and PARTUUIDs, installs raw
   U-Boot/SPL at the profile offsets, concatenates partitions. Le Potato
   keeps the FIP at sector 1 and a DOS table plus a backup GPT (D-0055,
   *10* §3.6). The Khadas VIM1 image uses that same GXL layout with the
   `khadas-vim` FIP (*10* §3.13). On the Yanyu image, `limine
   bios-install` writes stage 1 into the image file and stage 2 into
   `JANUS_BIOS`. The NUC image does that and also writes
   `EFI/BOOT/BOOTX64.EFI` (D-0092).
4. Emits `janus-<host>.img` plus `.img.zst`, `SHA256SUMS`,
   `build.json` (provenance, including `configRevision`), and
   `layout.env`. `layout.env` records `boot_start_mib`. Other boards
   also record `state_start_mib`. Le Potato records `state_start_lba`
   and `state_sectors` instead: the EBR sector before each logical
   filesystem puts `JANUS_STATE` off a 1 MiB boundary (D-0055).

`systemd-repart` is not the builder (ADR-0010). Revisit it when it can
create and populate f2fs.

## 7. Preventing on-device builds (FR-BLD-004)

Multiple independent guards:

* `system.switch.enable = false` — no `switch-to-configuration`.
* `nix.enable = false` — no daemon, no channels. The `nix` binary stays
  for boot-time activation and for `nix-store --import` in §8.2. nixpkgs
  sources are not on the image, and `/nix` is read-only except during
  that deploy, so the board does not evaluate.
* `/nix` mounted read-only.
* No compilers/`stdenv` in the closure: `system.forbiddenDependenciesRegexes`
  rejects `gcc`, `binutils`, `glibc.dev`, `cmake`, `meson`, and
  `janus-build` in the runtime closure. `eval-foo2zjs-path` checks the
  rewritten wrapper `PATH`. `eval-foo2zjs-wrapper` builds `foo2zjs` and
  checks that closure against the same regexes (T-0204).
* `janus-build deploy` (build-host tool) uses `--max-jobs 0` and `--substituters
  ""` when pushing a closure, so any missing path is an error rather than a
  build/download attempt on the Board.

## 8. Deployment methods

### 8.1 Full image re-flash (1.0, always available)

Flash `janus-<host>.img` to the SD card, eMMC, or NVMe. On the VisionFive 2
that disk is not the bootloader. The boot ROM loads U-Boot 2026.04 from
QSPI (D-0047). The operator updates the QSPI before the first boot, using
the U-Boot board document cited there. The image does not write the flash.
`janus-build deploy --preserve-state <host>` does not flash. It copies
this set to the build host:

* `/var/lib/janus/etc`
* `/var/lib/janus/secrets`
* `/var/lib/janus/subscriptions`
* `/var/lib/janus/geodata`
* `/var/lib/janus/overrides.json`
* `/var/lib/janus/engine/selection.json`
* `/var/lib/janus/engine/cache.db`

The operator flashes the image. After the board boots, `janus restore`
of that archive puts the set back, decrypts the restored secrets,
reloads DHCP hosts, restarts the Wi-Fi access points whose passphrase
files were restored, re-renders the engine, and restarts SSH (*14* §6,
D-0103, T-0235). A flash without that copy starts from an empty state
partition.

### 8.2 Remote closure deployment (P2)

`janus-build deploy <host>` (a build-host program):

1. Build closure locally; verify no derivation needs building on target.
2. `ssh` to router; remount `/nix` and `/boot` read-write for the session.
3. `nix copy --to ssh://router` the closure (`nix-store --import` fallback
   as there is no daemon).
4. Update boot entry and `/nix/var/nix/profiles/system`. A closure that
   ships `etc/janus/BOOTX64.EFI` also replaces `EFI/BOOT/BOOTX64.EFI`.
   Remount read-only; `reboot`.
5. Rollback: previous generation is kept in the boot menu for one boot
   (`janus-build deploy --confirm` after successful boot marks it good; otherwise
   the boot script falls back).

Requires spare space on `JANUS_NIX` (`janus.storage.layout.partitions.
JANUS_NIX.slack = "40%"`).

### 8.3 Hot overrides, without a new image (P2)

`janus-build fleet apply` and `janus-build fleet pull` run on the build host. The
contract is *16*. `fleet apply` pushes the committed projection. Secret
files go as ciphertext; the router decrypts. Static leases are plaintext.
A commit that also changes anything else is refused until the user passes
`--only-overrides`, which still does not deploy those other changes.
`fleet pull` with no host reads every reachable router. It writes leases
into `hosts/<host>/overrides.nix` and names secret overrides without
fetching them. `--with-secrets` writes the secret files after the router
decrypts.

`build.json` includes `configRevision`, the git revision of the private
repo that built the image. `fleet apply` uses it to see what `HEAD` would
change beyond the projection.

### 8.4 A/B slots

`janus.storage.slots.enable` (default false) duplicates `ROOT` and `NIX`.
`JANUS_STATE` stays one partition and stays last, so it can still grow.
The first flash writes the same system into both slots and boots slot A.
Partition 5 stays the Limine BIOS gap. Slot B is GPT partitions 6 and 7.

`janus-build deploy` on a host with the option set writes the new root
and store images onto the inactive slot, updates that slot's kernel and
command line, and then changes the boot entry. A closure that ships
`etc/janus/BOOTX64.EFI` also replaces `EFI/BOOT/BOOTX64.EFI`, and a slot
rollback puts the previous EFI file back (T-0183). `kernel` and `initrd` in
that closure are absolute symlinks into `/nix/store`. The installer reads
those targets from the inactive Nix partition. The command line still
carries `init=<closure>/init`. On a Raspberry Pi image
the same step rewrites `kernel=` and `initramfs` in `config.txt`, so
slot B loads `initrd-b`. A power loss before that
change leaves the active slot bootable. The state partition is shared.
`janus-build deploy --confirm` marks the boot good. Without it, the next
boot changes the boot entry back. The other slot's files stay where they
are.

The slot partitions are the size fixed by the flashed image. If the new
Nix image does not fit the Nix partition, deploy names that partition
and stops. The operator flashes a larger image. Without A/B slots,
4 GiB holds the image while each Nix partition stays at the 2.5 GiB
floor (3394 MiB with no firmware gap). 8 GiB or more is recommended.
With A/B slots that floor makes a 6018 MiB image, so 8 GiB is the
minimum and 16 GiB or more is recommended. A larger closure needs a
larger card by the same amount.
A disk that was flashed without the option has no inactive slot; deploy
says so and does not resize the table.

## 9. Testing strategy

| Level | What | Where |
|-------|------|-------|
| Evaluation | assertions fire for known-bad configs; option docs render; the rendered Shadowsocks outbound completes a hop to `127.0.0.1`; `eval-foo2zjs-wrapper` builds `foo2zjs` and checks the wrapper `PATH` | `checks.eval-*` |
| Rendering | eval checks read the generated engine configs, nftables rulesets, and networkd units. Golden files are still absent | `checks.eval-*` |
| VM | `x86_64-test` boots with two virtual NICs. `vm-x86_64-test` checks the mount model. `vm-x86_64-debug` checks the serial root login, the shell after a failed state check, a missing stamp that does not reach multi-user, and a failed grow that still reaches multi-user. `vm-x86_64-slots` checks that `janus.slot` mounts slot A or slot B. `vm-x86_64-net` checks DHCP, NAT, a static DNS answer, the WAN/LAN firewall, `from <wan-address> lookup 100`, and the WAN reply path from the WAN address to an on-link neighbour. A later player check on this same guest may boot with the player enabled. It does not show a picture (D-0082, Q-0081). | `checks.vm-*` |
| Board build | `janus-build build` produces `system.build.janusImage`. CI runs the eval checks and the options document | `janus-build build` |
| Hardware | Tier-1 boards boot-and-route on a lab bench (manual/semi-automated) | release checklist |
| Chaos | power-cut loop on Tier-1 hardware (NFR-008) | release checklist |

## 10. Release

Versions and trains are ADR-0024. A train is the branch `janus-build
update` follows. A version is a tag on that branch.

| Name | Role |
|------|------|
| `main` | Development train. The file `train` in this repository contains `main`. |
| `X.Y` | Release train, major.minor, no leading zeros. End users follow this branch. The file `train` on that branch contains `X.Y`. |
| `vX.Y.Z` | Immutable tag. The tip of branch `X.Y` is always one of these tags. |
| `X.Y-<topic>` | Short-lived branch for a bugfix or a backport, cut from the tip of `X.Y`. Not a train. |

There is no `X.Y-dev` branch. Maintenance of train `1.3` is
`1.3-<topic>`, for example `1.3-dhcp-lease`. The `train` file on that
branch stays `1.3`. The branch merges into `1.3` as the commit tagged
`v1.3.N`. `janus-build update` on a fleet that follows `1.3` then moves
to that tag. A standing `1.3-dev` would be a second line, and an update
would deliver commits that are not tagged.

* **Patch** (`v1.3.4`): same train, same Nixpkgs stable branch. The pinned
  Nixpkgs commit may advance. Fleets on `1.3` take it with
  `janus-build update`.
* **Minor** (`v1.4.0`): new branch `1.4`. New options, and it may move to
  the next Nixpkgs stable. An existing fleet changes with
  `janus-build update --train 1.4`.
* **Major** (`v2.0.0`): new branch `2.0`. Removed options, or an image
  layout that is not a closure deploy.

Cutting train `1.3` is a commit on branch `1.3` that sets `train` to
`1.3` and is tagged `v1.3.0`. `main` keeps `main`. Nix does not expose
the fetched ref to the flake, so `init` reads this file rather than the
branch name.

`inputs.janus.url` is `github:oemaix/janus-os/<train>`. `flake.lock`
holds the commit. The lock's `original` names the branch and has no
`rev`, which is what lets `nix flake update janus` move. A dirty tree
has no revision; `init` writes a `path:` URL, and `--train` joins a
branch later.

Each release pins one nixpkgs release-branch commit and one version each
of sing-box, Xray, and Geo data. Release artifacts are images for Tier-1
boards with the template configuration, `SHA256SUMS`, the options
reference HTML, and a changelog. Users are expected to rebuild rather
than download images, but stock images make first contact easy. The
image records a git revision in `build.json`. The version to compare
with the changelog is the tag on that revision.
