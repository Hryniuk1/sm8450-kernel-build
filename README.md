# sm8450-kernel-build

Builds a GKI kernel (`Image`) for the realme GT Neo5 / OnePlus SM8450 (LineageOS 24.0) in GitHub
Actions and packages it with AnyKernel3. Modules are not built.

## What gets built

- Only `Image` (`make Image`) — no `modules`, `dtbs`, or `boot.img`.
- Kernel: [`realme-GT-Neo5-Development/android_kernel_oneplus_sm8450`](https://github.com/realme-GT-Neo5-Development/android_kernel_oneplus_sm8450) (5.10.269, branch `lineage-23.2` — the branch carries the 24.x tree despite its name).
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
| `kernel_ref` | `lineage-23.2/latest` | Kernel source. Format `<branch>/<ref>`: `latest` is the branch HEAD, a hash is a specific commit. For example `lineage-23.2/latest` or `lineage-23.2/2bf2b19f15c0`. You may also pass just a branch (`lineage-23.2`) or just a SHA (full or short). |

`latest` is resolved to a concrete commit at run time, and that SHA is written to the run summary,
so you can always see which exact code the kernel was built from. Short SHAs also work: the
workflow resolves them to the full SHA.

`kernel_version` and `kernel_ref` are independent: the first is the vermagic string needed for
compatibility with stock vendor modules, the second is the code to build from. When building
`latest`, the code may be newer than stock, so the chance of CRC mismatch in exported symbols is
higher than when pinning a specific commit.

## Artifacts

- `Image-<lto>-<run>`: `Image`, `.kernelrelease`, the final `.config`, `build.log`.
- `AnyKernel3-<lto>-<run>`: a ready-to-flash zip for recovery.

## Flashing

1. Back up the stock `boot.img` (fastboot/recovery) — mandatory.
2. Flash `AnyKernel3-Senna-*.zip` via TWRP/OrangeFox (Install → zip) or `adb sideload`.
3. Rollback: `fastboot flash boot_a|boot_b boot-stock.img` (the slot depends on the device).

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

## Root stack

This branch builds a plain `Image`. The KernelSU-Next + SUSFS + Droidspaces stack lives
on the `feature/kernelsu-susfs` branch, behind the `enable_root` input. See `AGENTS.md` on that
branch for component pins and update rules.
