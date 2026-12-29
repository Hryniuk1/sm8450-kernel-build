# sm8450-kernel-build

Builds a GKI kernel (`Image`) for the realme GT Neo5 / OnePlus SM8450 (LineageOS 24.0) in GitHub
Actions and packages it with AnyKernel3. Modules are not built.

## What gets built

- Only `Image` (`make Image`) — no `modules`, `dtbs`, or `boot.img`.
- Kernel: [`realme-GT-Neo5-Development/android_kernel_oneplus_sm8450`](https://github.com/realme-GT-Neo5-Development/android_kernel_oneplus_sm8450) (5.10.276, branch `lineage-24.0`).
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
| `kernel_version` | `auto` | `auto` — take vermagic from `boot.img`. You can enter the string manually (as in `uname -r`); it must start with the base version from the `Makefile` (`5.10.276-`). Maximum length is 64 characters. |
| `kernel_ref` | `lineage-24.0/latest` | Kernel source. Format `<branch>/<ref>`: `latest` is the branch HEAD, a hash is a specific commit. For example `lineage-24.0/latest` or `lineage-24.0/09e2725fdcbc`. You may also pass just a branch (`lineage-24.0`) or just a SHA (full or short). |
| `enable_root` | `true` | Integrate the pinned root stack: KernelSU-Next + SUSFS + Droidspaces. `false` builds a plain `Image` without root components. |
| `enable_crypto` | `true` | Add AF_ALG crypto (`algif_skcipher`/`algif_hash`) and the full in-tree VeraCrypt cipher/hash set for `cryptsetup --type tcrypt`. `false` keeps the stock crypto config. |

`latest` is resolved to a concrete commit at run time, and that SHA is written to the run summary,
so you can always see which exact code the kernel was built from. Short SHAs also work: the
workflow resolves them to the full SHA.

`kernel_version` and `kernel_ref` are independent: the first is the vermagic string needed for
compatibility with stock vendor modules, the second is the code to build from. When building
`latest`, the code may be newer than stock, so the chance of CRC mismatch in exported symbols is
higher than when pinning a specific commit.

## Root stack (KernelSU-Next + SUSFS + Droidspaces)

With `enable_root = true` (the default) the kernel gets these pinned components:

| Component | Source | Pin |
|---|---|---|
| KernelSU-Next | `KernelSU-Next/KernelSU-Next`, branch `dev` | `5f62366c` (kernel/manager version `33777`) |
| SUSFS | `susfs4ksu`, branch `gki-android12-5.10` | `22cb310d` (`v2.4.0`) |
| SUSFS fix/extra patches | `Bouteillepleine/kernel_patches` | `b07035b` (fix set `v2.4.0-dda7ee7`) |
| Droidspaces + `hide_adb` | `WildKernels/kernel_patches` | `9200df1` (Droidspaces set for `sm8450/sm8475` + `android12-5.10`) |

NoMount is **not** built into this kernel. Use the upstream NoMount LKM from
`maxsteeel/nomount` and load it separately; this keeps the kernel side minimal and lets NoMount
be updated without rebuilding the kernel. `hide_adb_jdwp_sockets.patch` is a separate patch and
is not NoMount.

The commits are pinned in the workflow `env:`. This is intentional: the KernelSU-Next + SUSFS
fix patches must match the exact SUSFS enable patch and KernelSU-Next tree, rather than "main at
build time".

### Why the Bouteillepleine fix patches are needed

SUSFS `v2.4.0` was written against an older KernelSU-Next. On the official `dev` branch the
`10_enable_susfs_for_ksu.patch` patch rejects 9 files: `init.c`, `kernel_umount.c`,
`sucompat.c`, `setuid_hook.c`, `Kbuild`, `pkg_observer.c`, `rules.c`, `dispatch.c`,
`supercall.c`. For each of them there is a matching `fix_*.patch` in Bouteillepleine's
`next/susfs_fix_patches/v2.4.0-dda7ee7/`, plus `overwrite_hook_mode.patch` and
`ksu_toolkit.patch`. Without them the tree either does not build or loses SUSFS functionality.

The fix set is selected by the sha256 of SUSFS's `10_enable_susfs_for_ksu.patch`, not only by
`SUSFS_VERSION` (newer SUSFS commits still report `v2.4.0`). If no set matches or a rejected file
has no fix patch, the build fails instead of ignoring the reject.

After the KSU/SUSFS glue, the workflow also runs Bouteillepleine's two SUSFS-only repairs from the
same pin: `scripts/fix_susfs_selinuxfs.py` (keeps the KernelSU "Hide SELinux modification" switch
and status handlers wired, answers `/sys/fs/selinux/access` from the stock `backup_sepolicy`, and
makes the backup teardown RCU-safe) and `scripts/fix_susfs_sulog.py` (records the SU log event
before the UID escape and when `argv` is empty). They do not require NoMount; the script's NoMount
`sel_poison_ctx` branch is skipped in this tree.

The `50_add_susfs_in_gki-android12-5.10.patch` patch targets 5.10.269. On 5.10.276 two hunks
have stale context (`clone_mnt()` clears `MNT_UMOUNT`, `vfs_statx()` gained a `vfs_getattr()`
error path). The workflow accepts only those two known rejects and completes them with
`root/patches/susfs_50_5.10.276_fix.patch`; any other reject fails the build. This local fix is
temporary and must be removed once the pinned SUSFS patch applies cleanly on its own. A separate
`fix_50` is not needed for 5.10: it only exists for `android16-6.12`.

After SUSFS, the workflow also applies `common/hide_adb_jdwp_sockets.patch` from the WildKernels
pin, mirroring WildKernels: it hides the `adbd`/JDWP unix sockets from app UIDs (this can affect
JDWP debugging from app UIDs). Its `fs/susfs.c` hunk targets an older
`susfs_is_inode_sus_path()` and rejects on SUSFS v2.4.0, where applying it with default fuzz
would silently place the check inside the `if (!inode->i_mapping)` guard where it is dead. The
workflow therefore requires `--fuzz=0`, accepts only that single known reject, and applies the
local rebased hunk `root/patches/hide_adb_jdwp_sockets_susfs_fix.patch` after the uid guard and
before the mapping check.

### Droidspaces

For `sm8450`/`sm8475` + `android12-5.10`, WildKernels applies exactly three patches:

- `fix_sysvipc_kabi_bypass_a16-6.12_below.patch` — enables `SYSVIPC` without breaking module CRCs;
- `fix_abi_padding_for_posix_mqueue.patch` — preserves the `user_struct` layout with `POSIX_MQUEUE`;
- `0001-Return-ghost-task-if-task-is-null-and-is-requested-b.patch` — fixes the `oplus_bsp_midas` panic;
- `fix_anon_dev_order_5.10.patch` — from the pinned `kernel_patches`; gives devtmpfs and mqueue
  high anon-dev minors so enabling the DS configs leaves the stock boot-time numbering of the
  other pseudo filesystems unchanged and does not break Play Integrity.

### NoMount

NoMount is not part of this kernel. Install the upstream NoMount LKM (and its userspace
metamodule/CLI) from `maxsteeel/nomount` separately. The kernel does not need to be rebuilt to
update NoMount.

### SUSFS userspace

To control hiding (`sus_path`, `sus_mount`, `spoof_uname`, etc.) you need the SUSFS userspace
component: the `ksu_module_susfs` module and the `ksu_susfs` binary from susfs4ksu `v2.4.0`
(the same commit `22cb310d`). It is installed as a regular KernelSU-Next module. Without it the
kernel has SUSFS, but you cannot define hiding rules.

### KernelSU manager

The kernel reports version `33777` (`30000 + 3777` commits at `5f62366c`). Build the manager APK
from the same `5f62366c` commit so its versionCode is also `33777`. The newest tag is still
`v3.4.2`, but that tag points to an older ancestor and its release APK does not match this kernel
versionCode; a mismatched manager may refuse to work.

### Config

`root/config.fragment` is appended to the stock `.config` before `olddefconfig` when
`enable_root = true`; `root/crypto.fragment` is appended the same way when `enable_crypto = true`.
After `syncconfig` the workflow verifies that the key `CONFIG_*=y` options were not dropped and
fails otherwise. The base (vermagic and `.config`) still comes from the stock `boot.img`.

## VeraCrypt / cryptsetup

With `enable_crypto = true` (the default) the workflow appends `root/crypto.fragment` and verifies
the symbols after `syncconfig`. This is config-only: no kernel patching is involved. It enables
the AF_ALG userspace API that `cryptsetup --type tcrypt --veracrypt` needs:

- `CONFIG_CRYPTO_USER_API_SKCIPHER=y` — `algif_skcipher` (the interface cryptsetup reports as
  missing in `Required kernel crypto interface not available`);
- `CONFIG_CRYPTO_USER_API_HASH=y` — `algif_hash`;
- `CONFIG_CRYPTO_RMD160`, `CONFIG_CRYPTO_WP512`, `CONFIG_CRYPTO_TWOFISH`, `CONFIG_CRYPTO_SERPENT`,
  `CONFIG_CRYPTO_CAMELLIA` — the remaining VeraCrypt ciphers and hashes.

XTS/AES/SHA-256/SHA-512/CTR and `DM_CRYPT` are already `=y` in the stock config. Everything is
built in (`=y`), not as a module, because only `Image` is packaged and modules are not built.
`CONFIG_CRYPTO_USER` (netlink) is not required; `CONFIG_CRYPTO_USER_API` is selected by the two
API options.

With `enable_crypto = false` the stock crypto config is left untouched.

Limitations:

- `CONFIG_CRYPTO_KUZNYECHIK` does not exist in the 5.10 tree, so VeraCrypt volumes using
  Kuznyechik cannot be opened.
- `cryptsetup` itself is userspace; the kernel only provides `dm-crypt` and AF_ALG.

Check after flashing:

```bash
grep -E 'xts\(aes\)|sha512|rmd160|wp512|twofish|serpent|camellia' /proc/crypto
sudo cryptsetup open --type tcrypt --veracrypt /path/to/container my_vc
```

## Artifacts

- `Image-<lto>-<run>`: `Image`, `.kernelrelease`, the final `.config`, `build.log`.
- `AnyKernel3-<lto>-<run>`: a ready-to-flash zip for recovery.

## Flashing

1. Back up the stock `boot.img` (fastboot/recovery) — mandatory.
2. Flash `AnyKernel3-Senna-*.zip` via TWRP/OrangeFox (Install → zip) or `adb sideload`.
3. Rollback: `fastboot flash boot_a|boot_b boot-stock.img` (the slot depends on the device).

### Post-flash checks (root stack)

1. `uname -r` — the string must match the stock vermagic.
2. KernelSU-Next Manager built from commit `5f62366c` must show KernelSU installed and version
   `33777`.
3. Install the SUSFS `v2.4.0` module; check with `su -c 'ksu_susfs show'`.
4. `lsmod` and `dmesg | grep -i 'disagrees about version'` — vendor modules must load without
   CRC errors. If you use NoMount, load the upstream LKM now and check `su -c 'nm'`.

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
