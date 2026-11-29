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

`latest` разворачивается в конкретный коммит в момент запуска, и этот SHA пишется в summary прогона —
так потом видно, из какого именно кода собрано ядро. Короткий SHA тоже работает: workflow сам
дорезолвит его до полного.

`kernel_version` и `kernel_ref` независимы: первое — строка vermagic для совместимости со стоковыми
vendor-модулями, второе — из какого кода собирать. При сборке `latest` код может быть новее стока,
поэтому шанс несовпадения CRC экспортируемых символов выше, чем при пине на конкретный коммит.

## Артефакты

- `Image-<lto>-<run>`: `Image`, `.kernelrelease`, финальный `.config`, `build.log`.
- `AnyKernel3-<lto>-<run>`: готовый zip для recovery.

## Прошивка

1. Сделай backup стокового `boot.img` (fastboot/recovery) — обязательно.
2. Прошей `AnyKernel3-Senna-*.zip` через TWRP/OrangeFox (Install → zip) или `adb sideload`.
3. Откат: `fastboot flash boot_a|boot_b boot-stock.img` (слот зависит от устройства).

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

