# AGENTS.md — notes for AI agents working on this repository

This file is for automated agents and maintainers. It explains where every patch and component
comes from, what is pinned to an exact commit, and what to verify when the user asks to "update"
something. User-facing documentation lives in `README.md`; do not duplicate build instructions
here.

## Repository layout

| Path | Purpose |
|---|---|
| `.github/workflows/build.yml` | The whole build. Inputs, pinned `env:`, root-stack integration, config verification, packaging. |
| `root/config.fragment` | Kernel options appended to the stock `.config` before `olddefconfig` when `enable_root` is true. |
| `root/crypto.fragment` | Crypto options appended the same way when `enable_crypto` is true. |
| `root/patches/susfs_50_5.10.276_fix.patch` | Local rebase of the two SUSFS 50 hunks whose context changed in 5.10.276. |
| `root/patches/hide_adb_jdwp_sockets_susfs_fix.patch` | Local rebase of the `hide_adb_jdwp_sockets.patch` `fs/susfs.c` hunk for the SUSFS v2.4.0 `susfs_is_inode_sus_path()` shape. |
| `config/.config` | Fallback config when the stock `boot.img` is unavailable. |
| `anykernel/anykernel.sh` | AnyKernel3 template. `BLOCK=boot`, `do.modules=0`. |
| `tools/update-boot-image.sh` | Uploads a new stock `boot.img` to the `stock-boot` release. |
| `README.md` | User-facing docs. |

Only `Image` is built. Modules, DTBs and `boot.img` are intentionally not produced.

## Branch model

| Branch | Contents |
|---|---|
| `main` | Plain GKI `Image`, no root stack. No `enable_root` input. |
| `feature/kernelsu-susfs` | Adds `enable_root` and `enable_crypto`, plus the pinned KernelSU-Next + SUSFS + Droidspaces stack. |

Do not move root-stack work onto `main` unless the user explicitly asks. The feature branch is the
place for all root-stack changes.

## Pinned components

Everything below is pinned in the workflow `env:` block. **Do not replace a pin with `main`,
`master`, `dev`, `latest`, or a tag** unless the user explicitly asks for a floating build. The
pins exist because SUSFS fix patches must match an exact KernelSU-Next tree; a floating KSU
commit will silently invalidate them.

| Component | Repo | Pin | Why pinned |
|---|---|---|---|
| KernelSU-Next | `KernelSU-Next/KernelSU-Next` | `5f62366c8d74fafea80c6911068fdc37b1cc7312` (kernel version `33777`; newest tag still `v3.4.2` but it is not at the pin) | Kernel and manager versions must match; the version is derived from git history. |
| SUSFS | `https://gitlab.com/simonpunk/susfs4ksu.git` | `22cb310d506c77c81df6901724abf9fb28302690` (`v2.4.0`, branch `gki-android12-5.10`) | Kernel patch and userspace module versions must match. |
| SUSFS fix/extra patches | `Bouteillepleine/kernel_patches` | `b07035bd70af342d40cbac42fd98d0ea56d519a7` | `next/susfs_fix_patches/v2.4.0-dda7ee7` is the set keyed to SUSFS enable patch sha256 `22707a1e…`. |
| Droidspaces + hide_adb patches | `WildKernels/kernel_patches` | `9200df190a872d735d2c8ea41c691926bb094539` | OnePlus/SM8450 KABI fixes, `common/droidspaces/fix_anon_dev_order_5.10.patch` and `common/hide_adb_jdwp_sockets.patch`. |

Derived values that must stay consistent:

- KernelSU kernel version = `30000 + git rev-list --count HEAD` = **33777** at the pin
  (`5f62366c`, 3777 commits).
- KernelSU manager versionCode uses the same formula, so the manager APK must be built from the
  same commit (`5f62366c`, versionCode `33777`). The `v3.4.2` tag is an older ancestor; do not
  assume its release APK matches.
- SUSFS kernel patch and the `ksu_module_susfs` / `ksu_susfs` userspace must both be `v2.4.0`
  from the pinned SUSFS tree.
- Bouteillepleine's fix-set directory is chosen by the sha256 of
  `kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch` (`22707a1e…`), not only by
  `SUSFS_VERSION`: newer SUSFS commits still report `v2.4.0`.

NoMount is intentionally **not** part of this kernel. The user runs the upstream NoMount LKM
from `maxsteeel/nomount` separately, so there is no NoMount pin, config or wiring here.

## Where the patches come from

All patches are applied in `Integrate root stack` in `.github/workflows/build.yml`. Order matters:

1. **SUSFS kernel-side** — copy `fs/*` and `include/linux/*` from the susfs4ksu tree, then apply
   `kernel_patches/50_add_susfs_in_gki-android12-5.10.patch` with `-p1 --fuzz=0`.
   The pinned 50 patch targets 5.10.269. On 5.10.276 exactly two hunks reject because of context
   changes: `fs/namespace.c` (`clone_mnt()` also clears `MNT_UMOUNT`) and `fs/stat.c`
   (`vfs_statx()` gained a `vfs_getattr()` error path). The workflow permits only that exact
   reject set (one known hunk per file, checked by markers), applies
   `root/patches/susfs_50_5.10.276_fix.patch` with `--fuzz=0` to finish them, and fails on any
   other reject. If the 50 patch applies cleanly (older tree), the local fix is skipped.
   There is no upstream `fix_50` for 5.10; that file only exists for `android16-6.12`.
   The current 50 patch moved `CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS` filtering from
   `kernel/kallsyms.c` to compile-time `scripts/kallsyms.c` + `scripts/link-vmlinux.sh`; both
   hunks apply cleanly on 5.10.276 and the config symbol is unchanged. The 2026-12-29 SUSFS
   update also switched the `selinuxfs` `fake_status` accesses to `READ_ONCE`/`WRITE_ONCE`; the
   two 5.10.276 rejects are unchanged.
   Immediately after SUSFS, apply `common/hide_adb_jdwp_sockets.patch` from the WildKernels pin.
   It needs the SUSFS files, and its `readdir.c` hunks only apply after the 50 patch, so keep this
   order. Apply it with `--fuzz=0`: its `fs/susfs.c` hunk targets an older
   `susfs_is_inode_sus_path()` that had a `susfs_is_current_proc_umounted_app()` early return,
   whereas SUSFS v2.4.0 has a uid guard and `inode->i_mapping` guard instead. Default fuzz would
   silently insert the adbd socket check inside the `if (!inode->i_mapping)` block, so the workflow
   accepts only that single known reject and places the block with
   `root/patches/hide_adb_jdwp_sockets_susfs_fix.patch` (after the uid guard, before the mapping
   check). If the upstream patch applies cleanly, the local fix is skipped.
2. **Droidspaces** — three patches from `kernel_patches/common/droidspaces/`, the exact set
   WildKernels uses for `sm8450`/`sm8475` + `android12-5.10`:
   - `fix_sysvipc_kabi_bypass_a16-6.12_below.patch`
   - `fix_abi_padding_for_posix_mqueue.patch`
   - `0001-Return-ghost-task-if-task-is-null-and-is-requested-b.patch`

   Then apply `$KP/common/droidspaces/fix_anon_dev_order_5.10.patch` from the pinned WildKernels
   `kernel_patches` (the same file once carried locally from PR #99). It gives devtmpfs and mqueue
   high anon dev minors (`FS_ANON_DEV_HIGH`) so enabling `DEVTMPFS`/`POSIX_MQUEUE` does not shift
   the stock boot-time numbering of the other pseudo filesystems (which breaks Play Integrity).
   Our stock config has both off, so the patch is always applied. In `Configure kernel`, the
   workflow removes the high-minor flag for a filesystem if the stock `boot.img` config already had
   it enabled (`DEVTMPFS` or `POSIX_MQUEUE`).
3. **KernelSU-Next + SUSFS glue** — compute the sha256 of susfs4ksu's
   `kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch`, select the Bouteillepleine fix set
   whose `next/susfs_fix_patches/<set>/enable_patch.sha256` contains it (newest first, matching
   their workflow), apply the enable patch, then for every rejected file apply
   `fix_<file>.patch` with `--fuzz=0`, then `overwrite_hook_mode.patch` and `ksu_toolkit.patch`
   with `--fuzz=0`. Then run Bouteillepleine's two SUSFS-only KernelSU repairs from the pinned
   `scripts/` directory: `fix_susfs_selinuxfs.py` (SELinux hide switch/status wiring, answers
   `/sys/fs/selinux/access` from `backup_sepolicy`, and makes its teardown RCU-safe) and
   `fix_susfs_sulog.py` (captures the SU log event before the UID escape and on empty argv). They
   do not require NoMount; the `sel_poison_ctx` branch of the SELinux script runs only when that
   NoMount hook is present. Do not apply `preinit_close_fd.patch` or `fastbootd_input_hook.patch`;
   they belong to Bouteillepleine's builder stack and are already present or unrelated here.
4. **Wiring** — symlink `KernelSU-Next/kernel` to `drivers/kernelsu`; add `obj-$(CONFIG_KSU)` and the
   `source "drivers/kernelsu/Kconfig"` line before the final `endmenu`.
5. **Config** — append `root/config.fragment`, run `olddefconfig`, then verify the symbols after
   `syncconfig`.

### Local SUSFS 50 compatibility patch (temporary)

`root/patches/susfs_50_5.10.276_fix.patch` and the exact-reject handling in `Integrate root stack` exist only because the pinned SUSFS `50_add_susfs_in_gki-android12-5.10.patch` targets 5.10.269 and two hunks reject on 5.10.276 due to changed context.

When updating SUSFS, `kernel_patches`, or the kernel source (`kernel_ref` / default kernel branch), re-evaluate it every time:

- First try the pinned 50 patch alone with `--fuzz=0`. If it applies cleanly (newer SUSFS/`kernel_patches` carries the rebased hunks, or the tree matches the old context), delete `root/patches/susfs_50_5.10.276_fix.patch` and restore the workflow to a plain failing `patch --fuzz=0` call. Do not apply both.
- If only the two known context hunks still reject (`fs/namespace.c` `MNT_UMOUNT` context and `fs/stat.c` `vfs_getattr()` error path), read the new hunks to confirm SUSFS semantics are unchanged, rebase the local patch, and update the exact-reject markers/checks in the workflow if needed.
- If the reject set or reject contents differ, stop and inspect. Adapt deliberately only after understanding the new hunks; never blanket-ignore rejects or blindly delete `.rej` files.

### Local hide_adb compatibility patch (temporary)

`root/patches/hide_adb_jdwp_sockets_susfs_fix.patch` and the exact-reject handling around
`common/hide_adb_jdwp_sockets.patch` exist because the WildKernels patch was cut against an older
`fs/susfs.c`. In SUSFS v2.4.0 `susfs_is_inode_sus_path()` no longer has the
`if (!susfs_is_current_proc_umounted_app())` early return the patch expects. Applying it with
default fuzz is dangerous: it reports success but inserts the adbd socket check inside the
`if (!inode->i_mapping)` guard where it is effectively dead. The workflow therefore requires
`--fuzz=0`, permits only the one `fs/susfs.c.rej` hunk, checks its markers, and applies the local
hunk after the uid guard and before the `inode->i_mapping` check.

When updating SUSFS or the WildKernels `kernel_patches` pin, re-evaluate this first:

- If `hide_adb_jdwp_sockets.patch` applies cleanly with `--fuzz=0`, delete the local patch and its
  workflow special case.
- If only `fs/susfs.c` rejects because `susfs_is_inode_sus_path()` drifted, verify the intended
  placement and rebase the local hunk. Never restore default fuzz.
- If any other file rejects, stop and inspect; the patch needs a deliberate rebase.

### Why step 3 is not a plain `patch` call

SUSFS `v2.4.0` predates the current KernelSU-Next `dev`. `10_enable_susfs_for_ksu.patch`
(sha256 `22707a1e…`) rejects exactly these files on the pinned KSU tree:

`core/init.c`, `feature/kernel_umount.c`, `feature/sucompat.c`, `hook/setuid_hook.c`, `Kbuild`,
`manager/pkg_observer.c`, `selinux/rules.c`, `supercall/dispatch.c`, `supercall/supercall.c`.

Each has a matching `fix_*.patch` under Bouteillepleine's
`next/susfs_fix_patches/v2.4.0-dda7ee7/`, selected by the enable patch sha256 (not by
`SUSFS_VERSION` alone). The older `v2.4.0-d76cbfa` set had extra `fix_selinux_hide.c.patch`,
`fix_allowlist.c.patch` and `fix_app_profile.c.patch`; they are not needed now because the new
enable patch applies those files cleanly (with KSU #4128/#4129/#4141, and `fix_rules.c.patch`
moves the sepolicy hunk that otherwise lands in the wrong function). If the selector finds no set,
or a reject has no matching fix patch, the integration step must fail — do not `|| true` past it,
and do not delete the reject without understanding it. Rejects and `.orig` files are removed only
after all fixes are applied, and the workflow asserts none remain before deleting the `.orig`
backups.

## Optional crypto (`enable_crypto`)

`enable_crypto` is independent of `enable_root` and defaults to `true`. When it is on, the workflow
appends `root/crypto.fragment` before `olddefconfig` and verifies the symbols after `syncconfig`.
This is config-only: no patch is applied and no pinned component is involved.

It exists for `cryptsetup --type tcrypt --veracrypt`, which needs AF_ALG rather than `dm-crypt`
alone. The fragment enables `CRYPTO_USER_API_SKCIPHER`/`_HASH` and the remaining VeraCrypt
ciphers/hashes (RMD160, WP512, Twofish, Serpent, Camellia). XTS/AES/SHA-256/SHA-512/CTR and
`DM_CRYPT` are already `=y` in the stock config.

Rules:

- Use `=y`, never `=m`: only `Image` is packaged, modules are not built.
- `CONFIG_CRYPTO_KUZNYECHIK` does not exist in 5.10; do not add it or claim Kuznyechik support.
- Keep the symbol list in `root/crypto.fragment` and the verification list in the workflow in sync.
- When `enable_crypto` is off, the stock crypto config must remain untouched.

## What to check when the user asks to update a component

Treat "update X" as a multi-part request. Do not bump one pin in isolation.

### "Update KernelSU-Next"

1. Pick the new commit on `KernelSU-Next/KernelSU-Next` (`dev`; the old `next` branch no longer exists).
2. Record the new kernel version: `30000 + git rev-list --count <commit>`. Tell the user which
   manager APK versionCode that corresponds to (build the manager from the same commit).
3. Re-run the integration offline against the kernel tree and list the files rejected by
   `10_enable_susfs_for_ksu.patch`.
4. Compare that reject list with the Bouteillepleine fix set selected by the enable patch sha256
   (`next/susfs_fix_patches/<set>/enable_patch.sha256`):
   - every reject needs a `fix_<file>.patch`;
   - if any is missing, the update is blocked until either Bouteillepleine ships a matching fix or
     the KSU commit is chosen differently.
5. Check whether the SUSFS enable patch sha256 (and therefore the fix-set directory) changed too.
6. Update `KSU_NEXT_COMMIT`, and update `README.md` + this file with the new commit/version.

### "Update SUSFS"

1. Choose the susfs4ksu commit on the `gki-android12-5.10` branch.
2. Read `SUSFS_VERSION` from `include/linux/susfs.h` after applying the kernel patch.
3. Compute the sha256 of `kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch` and select the
   Bouteillepleine fix set whose `enable_patch.sha256` lists it. If none matches, update the
   Bouteillepleine pin first (see next section).
4. Re-check `50_add_susfs_in_gki-android12-5.10.patch` with `--fuzz=0` and follow
   `Local SUSFS 50 compatibility patch (temporary)` above: remove the local patch/workflow
   special case if it now applies cleanly, or rebase it if only the known context hunks reject.
5. Re-check `hide_adb_jdwp_sockets.patch` with `--fuzz=0` and follow
   `Local hide_adb compatibility patch (temporary)` above.
6. Update the userspace expectation (`ksu_module_susfs` / `ksu_susfs` version) in the docs.

### "Update the fix patches" / `kernel_patches`

There are two patch sources:

- **`Bouteillepleine/kernel_patches`** provides `next/susfs_fix_patches/<set>/` for
  KernelSU-Next + SUSFS glue.
- **`WildKernels/kernel_patches`** provides `common/droidspaces/*.patch` and
  `common/hide_adb_jdwp_sockets.patch`.

When updating Bouteillepleine:

1. Choose the new `Bouteillepleine/kernel_patches` commit.
2. Verify it contains a set whose `enable_patch.sha256` matches our pinned SUSFS enable patch.
3. Verify that set contains one `fix_*.patch` per rejected file, plus `overwrite_hook_mode.patch`
   and `ksu_toolkit.patch`. Do not add builder-only `preinit_close_fd.patch` or
   `fastbootd_input_hook.patch`.
4. Diff the fix patches against the previous pin and read the changes. These patches touch KSU
   internals; a silent semantic change is worse than a build failure.
5. Diff `scripts/fix_susfs_selinuxfs.py` and `scripts/fix_susfs_sulog.py` and re-run the integration
   offline against the current kernel tree; they must apply cleanly and stay free of NoMount
   dependencies (the `sel_poison_ctx` branch remains conditional).
6. Update `SUSFS_FIX_PATCHES_COMMIT`.

The same repo also carries Bouteillepleine's NoMount-builder machinery:
`scripts/apply_susfs_kernel.sh`, `scripts/susfs_patch_surgery.py`,
`scripts/fix_susfs_runtime.py` and `common/_susfs/*` (`marks.patch`). This repository does not use
that builder stack and does not apply those files. We do apply the two independent KernelSU-SUSFS
repairs `scripts/fix_susfs_selinuxfs.py` and `scripts/fix_susfs_sulog.py`; keep them in sync when
updating the Bouteillepleine pin (the SELinux script verifies the KSU `selinux_hide.c` shape and
the kernel `selinuxfs.c`/`services.c` wiring, and the su-log script verifies `sucompat.c`).

When updating WildKernels:

1. Choose the new `WildKernels/kernel_patches` commit.
2. Verify it still contains the three `common/droidspaces/*.patch` files used here, plus
   `common/droidspaces/fix_anon_dev_order_5.10.patch` and `common/hide_adb_jdwp_sockets.patch`.
3. Re-check `fix_anon_dev_order_5.10.patch` with `--fuzz=0` on the current kernel tree.
4. Re-check `hide_adb_jdwp_sockets.patch` with `--fuzz=0`; remove or rebase the local
   `fs/susfs.c` hunk per `Local hide_adb compatibility patch (temporary)`.
5. Update `KERNEL_PATCHES_COMMIT`.

### "Update NoMount"

NoMount is an external LKM and is not managed by this repository. Do not add a NoMount pin,
`CONFIG_NOMOUNT`, `fs/nomount` wiring or a metamodule step back unless the user explicitly asks.

### "Update the kernel source"

This is separate from the root stack. `kernel_ref` is a workflow input, not a pin. Only change the
default if the user asks. Always keep `kernel_version=auto` behavior: vermagic and the base config
must come from the stock `boot.img`.

Kernel updates can change context for the pinned SUSFS patches. Re-check the SUSFS 50 patch against
the target tree and follow `Local SUSFS 50 compatibility patch (temporary)` above: remove the local
fix if it is no longer needed, rebase it if the same context hunks drift, and never ignore new
rejects.

## Invariants — do not break these

- **Vermagic/config source**: stock `boot.img` (release `stock-boot`) is the source of truth.
  `config/.config` is only a fallback. Never replace the stock config with a hand-written one.
- **`kernel_version=auto`** must keep extracting vermagic from `boot.img`; the manual path must
  still require the `Makefile` base version prefix.
- **Only `Image`**: do not start building modules, DTBs, or `boot.img`.
- **LTO choice**: keep both `full` and `thin` working. `full` needs the disk cleanup + swap step;
  `thin` must not require them.
- **KASAN/UBSAN** stay enabled as in the stock config. Do not disable them to make a build pass.
- **No `CONFIG_LOCALVERSION_AUTO`**: it is cleared deliberately so the version string matches
  stock. The workflow fails if it survives in `auto.conf`.
- **Config verification**: every `CONFIG_*=y` listed in `root/config.fragment` must survive
  `syncconfig`. If a symbol is dropped, fix the fragment or its dependencies — do not remove the
  check.
- **Crypto gate**: `root/crypto.fragment` is appended only with `enable_crypto=true`, and every
  symbol in it is verified after `syncconfig`. Keep the fragment and verification list in sync;
  never use `=m` for these options because modules are not packaged.
- **`CONFIG_CFI_CLANG=y`**: keep upstream `__nocfi` annotations when touching patched code.
- **Full history for KSU clone**: it derives its version from `git rev-list --count HEAD`.
  A shallow clone reports the wrong version. Use `--filter=blob:none` (full history, small
  download), never `--depth=1`.

## Common failure modes

| Symptom | Likely cause |
|---|---|
| `10_enable_susfs_for_ksu.patch` rejects a file with no `fix_*` | KSU-Next moved; pick a commit covered by the pinned `kernel_patches`, or update both together. |
| SUSFS 50 patch reports unexpected rejects | Kernel source drifted from the 5.10.276 context handled by `root/patches/susfs_50_5.10.276_fix.patch`; inspect the rejects, do not bypass the check. |
| Kernel builds but manager says "unsupported" | Kernel and manager were built from different KSU commits; versionCode mismatch. |
| SUSFS present but `ksu_susfs` commands fail | Userspace module version does not match kernel SUSFS version. |
| Vendor module `disagrees about version of symbol` | Stock kernel was built from an unpublished commit + local changes; CRCs cannot match. Restore stock `boot.img`; do not "fix" by disabling `MODVERSIONS`. |
| `root stack options were dropped` | A fragment symbol lost its dependency after `syncconfig`; inspect `out/.config` and the dependency, do not delete the check. |
| `crypto options were dropped` / `cryptsetup` says the interface is unavailable | `algif_skcipher`/`algif_hash` are not `=y`; check `enable_crypto` and `out/.config`, do not switch to `=m`. |
| AnyKernel3 refuses to flash | Device name not in `device.name*`; add it or set `do.devicecheck=0`. |

## Verification before pushing

1. Validate every `run:` block parses: extract them and run `bash -n` (no YAML parser is required).
2. Replay the integration offline against a local kernel tree and confirm:
   - all expected SUSFS rejects get fixed;
   - no `.rej` / `.orig` remain;
   - `drivers/kernelsu` symlink resolves;
   - the `Kconfig` sources were inserted exactly once.
3. Confirm `root/config.fragment` and `root/crypto.fragment` symbols match their verification
   lists in the workflow.
4. Run the workflow on `feature/kernelsu-susfs` with a pinned `kernel_ref` before claiming success.

## Things not to commit

- `HOW_TO_BUILD.txt` and other local scratch files.
- Kernel source, cloned component trees, or build output.
- Any change to `main` that adds root-stack behavior.
