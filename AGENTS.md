# AGENTS.md — notes for AI agents working on this repository

This file is for automated agents and maintainers. User-facing documentation lives in `README.md`;
do not duplicate build instructions here.

## Branch model

| Branch | Contents |
|---|---|
| `main` (this branch) | Plain GKI `Image`. No root stack, no `enable_root` input. |
| `feature/kernelsu-susfs` | Adds `enable_root` and the pinned KernelSU-Next + SUSFS + NoMount + Droidspaces stack. |

Do not move root-stack work onto `main` unless the user explicitly asks. All root-stack changes
belong on `feature/kernelsu-susfs`.

**For the detailed component list, patch provenance, and the exact checks required when updating
KernelSU-Next, SUSFS, `WildKernels/kernel_patches` or NoMount, read `AGENTS.md` on the
`feature/kernelsu-susfs` branch.** This file only covers the plain-Image invariants.

## Repository layout

| Path | Purpose |
|---|---|
| `.github/workflows/build.yml` | The whole build: inputs, stock boot image handling, config, packaging. |
| `config/.config` | Fallback config when the stock `boot.img` is unavailable. |
| `anykernel/anykernel.sh` | AnyKernel3 template. `BLOCK=boot`, `do.modules=0`. |
| `tools/update-boot-image.sh` | Uploads a new stock `boot.img` to the `stock-boot` release. |
| `README.md` | User-facing docs. |

Only `Image` is built. Modules, DTBs and `boot.img` are intentionally not produced.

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
- **No root stack here**: this branch must stay buildable as a plain GKI `Image`.

## Common failure modes

| Symptom | Likely cause |
|---|---|
| Vendor module `disagrees about version of symbol` | Stock kernel was built from an unpublished commit + local changes; CRCs cannot match. Restore stock `boot.img`; do not "fix" by disabling `MODVERSIONS`. |
| Wrong vermagic in the built kernel | `boot.img` is stale or from a different ROM build; re-upload the matching one. |
| AnyKernel3 refuses to flash | Device name not in `device.name*`; add it or set `do.devicecheck=0`. |

## Verification before pushing

1. Validate every `run:` block parses: extract them and run `bash -n`.
2. Run the workflow with a pinned `kernel_ref` before claiming success.

## Things not to commit

- `HOW_TO_BUILD.txt` and other local scratch files.
- Kernel source, cloned component trees, or build output.
- Any root-stack behavior on `main`.
