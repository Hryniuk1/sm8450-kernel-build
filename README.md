# sm8450-kernel-build

Builds a GKI kernel (`Image`) for the realme GT Neo5 / OnePlus SM8450 (LineageOS 24.0) in GitHub
Actions and packages it with AnyKernel3. Modules are not built.

## What gets built

- Only `Image` (`make Image`) — no `modules`, `dtbs`, or `boot.img`.
- Kernel: [`realme-GT-Neo5-Development/android_kernel_oneplus_sm8450`](https://github.com/realme-GT-Neo5-Development/android_kernel_oneplus_sm8450) (5.10.269, branch `lineage-24.0`).
- Repositories that the kernel tree symlinks to are cloned next to it:
  - `android_kernel_oneplus_sm8450-modules-oplus` → `sm8450-modules-oplus/`
  - `android_kernel_oneplus_sm8450-devicetrees` → `sm8450-devicetrees/`
- Vermagic and `.config` come from the stock `boot.img` (release asset `stock-boot`).
  `config/.config` is the fallback when `boot.img` is unavailable.
- Toolchain: AOSP prebuilt `clang-r596125` (clang 22.0.2, same as stock). The tarball is cached
  between runs, so it is downloaded only once.

## Where vermagic and the config come from

The phone may be running a custom kernel, so `uname -r` does not show the string that vendor
modules expect. The only reliable source is the `boot.img` of the ROM build that the installed
vendor modules came from. The workflow does this:

1. downloads `boot.img` from the release tagged `stock-boot`
   (or uses `boot/boot.img` if that file is present in the checkout);
2. extracts `.config` (IKCONFIG) and vermagic (`... SMP preempt mod_unload ...`) from it;
3. with `kernel_version = auto` (default) pins exactly that vermagic.

To update `boot.img` (for example after a new LineageOS build):

```bash
tools/update-boot-image.sh /path/to/boot.img
```

Or manually:

```bash
gh release upload stock-boot boot.img -R Hryniuk1/sm8450-kernel-build --clobber
```

Important: `boot.img` must come from the same ROM build as the installed `vendor_dlkm`
(that is where vendor modules are loaded from). If you update the ROM, update `boot.img` too.

## Run parameters

`Actions` → `SM8450 GKI Image` → `Run workflow`.

| Parameter | Default | Meaning |
|---|---|---|
| `lto` | `full` | `full` — same as stock: full disk cleanup + 25 GB swap. `thin` — lighter: no disk cleanup and no swap (the runner already has ~90 GB free). |
| `kernel_version` | `auto` | `auto` — take vermagic from `boot.img`. You can enter the string manually (as in `uname -r`); it must start with the base version from the `Makefile` (`5.10.269-`). Maximum length is 64 characters. |
| `kernel_ref` | `lineage-24.0/latest` | Kernel source. Format `<branch>/<ref>`: `latest` is the branch HEAD, a hash is a specific commit. For example `lineage-24.0/latest` or `lineage-24.0/2bf2b19f15c0`. You may also pass just a branch (`lineage-24.0`) or just a SHA (full or short). |
| `enable_root` | `true` | Integrate the pinned root stack: KernelSU-Next + SUSFS + NoMount + Droidspaces. `false` builds a plain `Image` without root components. |

`latest` is resolved to a concrete commit at run time, and that SHA is written to the run summary,
so you can always see which exact code the kernel was built from. Short SHAs also work: the
workflow resolves them to the full SHA.

`kernel_version` and `kernel_ref` are independent: the first is the vermagic string needed for
compatibility with stock vendor modules, the second is the code to build from. When building
`latest`, the code may be newer than stock, so the chance of CRC mismatch in exported symbols is
higher than when pinning a specific commit.

## Root stack (KernelSU-Next + SUSFS + NoMount + Droidspaces)

With `enable_root = true` (the default) the kernel gets these pinned components:

| Component | Source | Pin |
|---|---|---|
| KernelSU-Next | `KernelSU-Next/KernelSU-Next`, branch `dev` | `51b6423` (`v3.4.2`, kernel version `33749`) |
| SUSFS | `susfs4ksu`, branch `gki-android12-5.10` | `6205b1e` (`v2.4.0`) |
| Fix/extra patches | `WildKernels/kernel_patches` | `70c394f` |
| NoMount | `maxsteeel/nomount`, branch `dev` | `6849f00` |
| Droidspaces | `kernel_patches/common/droidspaces` | set for `sm8450/sm8475` + `android12-5.10` |

The commits are pinned in the workflow `env:`. This is intentional: WildKernels also keeps
verified pins per component together with matching fix patches, rather than "main at build time".

### Why the WildKernels fix patches are needed

SUSFS `v2.4.0` was written against an older KernelSU-Next. On the official `dev` branch the
`10_enable_susfs_for_ksu.patch` patch rejects 8 hunks: `init.c`, `kernel_umount.c`,
`sucompat.c`, `setuid_hook.c`, `Kbuild`, `rules.c`, `dispatch.c`, `supercall.c`.
For each of them there is a matching `fix_*.patch` in `next/susfs_fix_patches/v2.4.0/`, plus
`overwrite_hook_mode.patch` and `ksu_toolkit.patch`. Without them the tree either does not build
or loses SUSFS functionality.

The `50_add_susfs_in_gki-android12-5.10.patch` patch applies cleanly (`--fuzz=0`).
A separate `fix_50` is not needed for 5.10: it only exists for `android16-6.12`.

### Droidspaces

For `sm8450`/`sm8475` + `android12-5.10`, WildKernels applies exactly three patches:

- `fix_sysvipc_kabi_bypass_a16-6.12_below.patch` — enables `SYSVIPC` without breaking module CRCs;
- `fix_abi_padding_for_posix_mqueue.patch` — preserves the `user_struct` layout with `POSIX_MQUEUE`;
- `0001-Return-ghost-task-if-task-is-null-and-is-requested-b.patch` — fixes the `oplus_bsp_midas` panic.

### NoMount

NoMount is built into the kernel (`CONFIG_NOMOUNT=y`, `fs/nomount`), not as an LKM.
For userspace you need the NoMount metamodule built from the same commit (`6849f00`) or one
compatible with it — it is installed separately and is not part of AnyKernel3. Without the
metamodule the kernel still works, but there is no way to configure redirections.

### SUSFS userspace

To control hiding (`sus_path`, `sus_mount`, `spoof_uname`, etc.) you need the SUSFS userspace
component: the `ksu_module_susfs` module and the `ksu_susfs` binary from susfs4ksu `v2.4.0`
(the same commit `6205b1e`). It is installed as a regular KernelSU-Next module. Without it the
kernel has SUSFS, but you cannot define hiding rules.

### KernelSU manager

The kernel reports version `33749` (`v3.4.2`). Install the KernelSU-Next `v3.4.2` APK from the
official release: a different manager version may refuse to work with this kernel.

### Config

`root/config.fragment` is appended to the stock `.config` before `olddefconfig`.
After `syncconfig` the workflow verifies that the key `CONFIG_*=y` options were not dropped and
fails otherwise. The base (vermagic and `.config`) still comes from the stock `boot.img`.

## Artifacts

- `Image-<lto>-<run>`: `Image`, `.kernelrelease`, the final `.config`, `build.log`.
- `AnyKernel3-<lto>-<run>`: a ready-to-flash zip for recovery.

## Flashing

1. Back up the stock `boot.img` (fastboot/recovery) — mandatory.
2. Flash `AnyKernel3-Senna-*.zip` via TWRP/OrangeFox (Install → zip) or `adb sideload`.
3. Rollback: `fastboot flash boot_a|boot_b boot-stock.img` (the slot depends on the device).

### Post-flash checks (root stack)

1. `uname -r` — the string must match the stock vermagic.
2. KernelSU-Next Manager `v3.4.2` must show KernelSU installed and version `33749`.
3. Install the SUSFS `v2.4.0` module; check with `su -c 'ksu_susfs show'`.
4. Install the NoMount metamodule (built from commit `6849f00`); check with `su -c 'nm'`.
5. `lsmod` and `dmesg | grep -i 'disagrees about version'` — vendor modules must load without
   CRC errors.

## A note on vermagic and vendor modules

The version string is replaced with the stock one so that modules from `vendor_dlkm` (Wi-Fi,
touch, audio, etc.) load. This is necessary but not always sufficient: with
`CONFIG_MODVERSIONS=y` the CRCs of exported symbols are also checked. The stock kernel was built
from commit `0eae1b49b001` plus local changes (`-dirty`), which is not in the public history, so
it cannot be reproduced byte for byte. If a module complains `disagrees about version of symbol`,
restore the stock `boot.img`.

## Device names in AnyKernel3

AnyKernel3 compares the phone's `ro.product.device` / `ro.build.product` against the `device.name*`
list in `anykernel/anykernel.sh`. Currently it contains: `RE5860`, `RMX3706`, `RMX3708`,
`RMX3709`, `RMX3709TR`, `REE2B2L1`, `senna`. If your phone reports a different name, add it or set
`do.devicecheck=0`.

## How AnyKernel3 flashes

- `BLOCK=boot` — the kernel is written to the `boot` partition (192 MiB), not `init_boot` (8 MiB).
  The device uses boot header v4, so `init_boot` exists, and `BLOCK=auto` would pick it by mistake.
- `IS_SLOT_DEVICE=auto` — the slot (`_a`/`_b`) is detected automatically.
- `split_boot; flash_boot;` — the kernel is replaced without unpacking/repacking the ramdisk:
  the stock ramdisk and all vendor modules stay untouched.
- `do.modules=0` — modules are not installed.
