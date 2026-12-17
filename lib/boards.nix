# SPDX-License-Identifier: Apache-2.0
# Board name → Nix system. The table is docs/09-build-and-deployment.md §4
# and docs/10-hardware-support.md §3. The mapping is fixed. lib.mkRouter
# still throws for a name whose boot path is not implemented.
# bestv-r3300-l and jiesai-s65 install the p212 FIP and device tree
# (FR-STB-007, D-0088, docs/10 §3.9). toybrick-tb-rk3399prod is
# accepted the same way (FR-STB-008, docs/10 §3.11). The ROCK Pi 4C
# boot path is not that recipe (T-0115). intel-nuc-d54250wyk installs
# Limine for legacy BIOS and for UEFI (FR-HW-013, D-0092).
# khadas-vim1 installs the khadas-vim FIP (FR-HW-014, D-0091).
{
  rpi-zero-2w = "aarch64-linux";
  rpi2 = "armv7l-linux";
  # BCM2835 is ARM1176. armv7l does not boot. Every strategy uses
  # lib.systems.examples.raspberryPi (armv6kz, vfpv2). D-0095, T-0194.
  rpi1 = "armv6l-linux";
  rpi3 = "aarch64-linux";
  rpi4 = "aarch64-linux";
  nanopi-r4s = "aarch64-linux";
  rockpi-4c = "aarch64-linux";
  le-potato = "aarch64-linux";
  bestv-r3300-l = "aarch64-linux";
  jiesai-s65 = "aarch64-linux";
  toybrick-tb-rk3399prod = "aarch64-linux";
  visionfive2 = "riscv64-linux";
  yanyu-stx-r19f = "x86_64-linux";
  intel-nuc-d54250wyk = "x86_64-linux";
  khadas-vim1 = "aarch64-linux";
  x86_64-test = "x86_64-linux";
}
