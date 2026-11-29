# sm8450-kernel-build

Сборка GKI-ядра (`Image`) для realme GT Neo5 / OnePlus SM8450 (LineageOS 24.0) в GitHub Actions
с упаковкой в AnyKernel3. Модули не собираются.

## Что собирается

- Только `Image` (`make Image`), без `modules`, `dtbs`, `boot.img`.
- Ядро: [`realme-GT-Neo5-Development/android_kernel_oneplus_sm8450`](https://github.com/realme-GT-Neo5-Development/android_kernel_oneplus_sm8450) (5.10.269, ветка `lineage-24.0`).
- Рядом клонируются репозитории, на которые ведут симлинки в дереве ядра:
  - `android_kernel_oneplus_sm8450-modules-oplus` → каталог `sm8450-modules-oplus/`
  - `android_kernel_oneplus_sm8450-devicetrees` → каталог `sm8450-devicetrees/`
- Vermagic и `.config` берутся из стокового `boot.img` (release-ассет `stock-boot`).
  `config/.config` — резервный вариант, если boot.img недоступен.
- Тулчейн: AOSP prebuilt `clang-r596125` (clang 22.0.2, как у стока). Tarball кэшируется
  между запусками, так что скачивается один раз.

## Источник vermagic и конфига

На телефоне может стоять кастомное ядро, поэтому `uname -r` показывает не ту строку, которую ждут
vendor-модули. Единственный надёжный источник — `boot.img` той сборки ROM, с которой работают
установленные vendor-модули. Workflow делает так:

1. скачивает `boot.img` из release с тегом `stock-boot`
   (либо использует `boot/boot.img`, если файл лежит в чекауте);
2. вытаскивает из него `.config` (IKCONFIG) и vermagic (`... SMP preempt mod_unload ...`);
3. при `kernel_version = auto` (по умолчанию) пинит именно этот vermagic.

Обновить boot.img (например, после новой сборки LineageOS):

```bash
tools/update-boot-image.sh /path/to/boot.img
```

Или вручную:

```bash
gh release upload stock-boot boot.img -R Hryniuk1/sm8450-kernel-build --clobber
```

Важно: boot.img должен быть из той же сборки ROM, что и установленный `vendor_dlkm`
(оттуда грузятся vendor-модули). Обновил ROM — обнови и boot.img.

## Параметры запуска

`Actions` → `SM8450 GKI Image` → `Run workflow`.

| Параметр | По умолчанию | Что значит |
|---|---|---|
| `lto` | `full` | `full` — как в стоке: полная очистка диска + swap 25 ГБ. `thin` — легче: без очистки диска и без swap (на раннере и так ~90 ГБ свободно). |
| `kernel_version` | `auto` | `auto` — взять vermagic из `boot.img`. Можно вписать строку вручную (как `uname -r`); она обязана начинаться с базовой версии `Makefile` (`5.10.269-`). Длина — до 64 символов. |
| `kernel_ref` | `lineage-24.0/latest` | Источник ядра. Формат `<ветка>/<ref>`: `latest` — HEAD ветки, хеш — конкретный коммит. Например `lineage-24.0/latest` или `lineage-24.0/2bf2b19f15c0`. Можно указать просто ветку (`lineage-24.0`) или просто SHA (полный или короткий). |
| `enable_root` | `true` | Интегрировать закреплённый root-стек: KernelSU-Next + SUSFS + NoMount + Droidspaces. `false` — собрать обычный `Image` без root-компонентов. |

`latest` разворачивается в конкретный коммит в момент запуска, и этот SHA пишется в summary прогона —
так потом видно, из какого именно кода собрано ядро. Короткий SHA тоже работает: workflow сам
дорезолвит его до полного.

`kernel_version` и `kernel_ref` независимы: первое — строка vermagic для совместимости со стоковыми
vendor-модулями, второе — из какого кода собирать. При сборке `latest` код может быть новее стока,
поэтому шанс несовпадения CRC экспортируемых символов выше, чем при пине на конкретный коммит.

## Root-стек (KernelSU-Next + SUSFS + NoMount + Droidspaces)

При `enable_root = true` (по умолчанию) в ядро интегрируются закреплённые компоненты:

| Компонент | Источник | Пин |
|---|---|---|
| KernelSU-Next | `KernelSU-Next/KernelSU-Next`, ветка `dev` | `51b6423` (`v3.4.2`, kernel version `33749`) |
| SUSFS | `susfs4ksu`, ветка `gki-android12-5.10` | `6205b1e` (`v2.4.0`) |
| Fix/extra патчи | `WildKernels/kernel_patches` | `70c394f` |
| NoMount | `maxsteeel/nomount`, ветка `dev` | `6849f00` |
| Droidspaces | `kernel_patches/common/droidspaces` | набор для `sm8450/sm8475` + `android12-5.10` |

Коммиты закреплены в `env:` workflow. Это сделано намеренно: WildKernels тоже держит
проверенные пины под каждый компонент и парные fix-патчи, а не «main на момент сборки».

### Зачем нужны fix-патчи WildKernels

SUSFS `v2.4.0` писался под более старый KernelSU-Next. На официальном `dev` патч
`10_enable_susfs_for_ksu.patch` даёт 8 отклонённых ханков: `init.c`, `kernel_umount.c`,
`sucompat.c`, `setuid_hook.c`, `Kbuild`, `rules.c`, `dispatch.c`, `supercall.c`.
Для каждого в `next/susfs_fix_patches/v2.4.0/` есть парный `fix_*.patch`, плюс
`overwrite_hook_mode.patch` и `ksu_toolkit.patch`. Без них дерево не собирается или
теряет функциональность SUSFS.

Патч `50_add_susfs_in_gki-android12-5.10.patch` применяется чисто (`--fuzz=0`).
Отдельный `fix_50` для 5.10 не нужен: он существует только для `android16-6.12`.

### Droidspaces

Для `sm8450`/`sm8475` + `android12-5.10` WildKernels применяет ровно три патча:

- `fix_sysvipc_kabi_bypass_a16-6.12_below.patch` — `SYSVIPC` без поломки CRC модулей;
- `fix_abi_padding_for_posix_mqueue.patch` — сохраняет layout `user_struct` при `POSIX_MQUEUE`;
- `0001-Return-ghost-task-if-task-is-null-and-is-requested-b.patch` — паника `oplus_bsp_midas`.

### NoMount

NoMount встраивается в ядро (`CONFIG_NOMOUNT=y`, `fs/nomount`), а не собирается как LKM.
Для userspace нужен метамодуль NoMount, собранный из того же коммита (`6849f00`) или
совместимый с ним — он ставится отдельно и в AnyKernel3 не входит. Без метамодуля
ядро работает, но настраивать перенаправления нечем.

### SUSFS userspace

Для управления скрытием (`sus_path`, `sus_mount`, `spoof_uname` и т.д.) нужен
userspace-компонент SUSFS: модуль `ksu_module_susfs` и бинарь `ksu_susfs` из
susfs4ksu `v2.4.0` (тот же коммит `6205b1e`). Он ставится как обычный модуль
KernelSU-Next. Без него в ядре есть SUSFS, но задать правила скрытия нельзя.

### Менеджер KernelSU

Ядро сообщает версию `33749` (`v3.4.2`). Ставь APK KernelSU-Next `v3.4.2` с официального
релиза: другая версия менеджера может отказаться работать с этим ядром.

### Конфиг

`root/config.fragment` добавляется к стоковому `.config` перед `olddefconfig`.
После `syncconfig` workflow проверяет, что ключевые `CONFIG_*=y` не потерялись, иначе
падает. База (vermagic и `.config`) по-прежнему берётся из стокового `boot.img`.

## Артефакты

- `Image-<lto>-<run>`: `Image`, `.kernelrelease`, финальный `.config`, `build.log`.
- `AnyKernel3-<lto>-<run>`: готовый zip для recovery.

## Прошивка

1. Сделай backup стокового `boot.img` (fastboot/recovery) — обязательно.
2. Прошей `AnyKernel3-Senna-*.zip` через TWRP/OrangeFox (Install → zip) или `adb sideload`.
3. Откат: `fastboot flash boot_a|boot_b boot-stock.img` (слот зависит от устройства).

### Проверка после прошивки (root-стек)

1. `uname -r` — строка должна совпасть со стоковым vermagic.
2. KernelSU-Next Manager `v3.4.2` должен показать установленный KernelSU и версию `33749`.
3. Установи модуль SUSFS `v2.4.0`; проверка: `su -c 'ksu_susfs show'`.
4. Установи метамодуль NoMount (собранный из коммита `6849f00`); проверка: `su -c 'nm'`.
5. `lsmod` и `dmesg | grep -i 'disagrees about version'` — vendor-модули должны грузиться
   без ошибок CRC.

## Важно про vermagic и vendor-модули

Строка версии подменяется на стоковую, чтобы грузились модули из `vendor_dlkm` (Wi-Fi, тач, звук и т.п.).
Это необходимое, но не всегда достаточное условие: при `CONFIG_MODVERSIONS=y` проверяются ещё и CRC
экспортируемых символов. Стоковое ядро собрано из коммита `0eae1b49b001` + локальные правки (`-dirty`),
которого нет в публичной истории, поэтому байт-в-байт повторить его нельзя. Если модуль ругнётся
`disagrees about version of symbol` — возвращай стоковый `boot.img`.

## Имена устройств в AnyKernel3

AnyKernel3 сверяет `ro.product.device` / `ro.build.product` телефона со списком `device.name*`
в `anykernel/anykernel.sh`. Сейчас там: `RE5860`, `RMX3706`, `RMX3708`, `RMX3709`, `RMX3709TR`,
`REE2B2L1`, `senna`. Если твой телефон показывает другое имя — добавь его или выставь
`do.devicecheck=0`.

## Как AnyKernel3 прошивает

- `BLOCK=boot` — ядро пишется в раздел `boot` (192 МиБ), а не в `init_boot` (8 МиБ).
  Устройство использует boot header v4, поэтому `init_boot` существует, и `BLOCK=auto`
  ошибочно выбрал бы его.
- `IS_SLOT_DEVICE=auto` — слот (`_a`/`_b`) определяется автоматически.
- `split_boot; flash_boot;` — ядро заменяется без распаковки/перепаковки ramdisk:
  стоковый ramdisk и все vendor-модули остаются нетронутыми.
- `do.modules=0` — модули не устанавливаются.

