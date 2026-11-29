# sm8450-kernel-build

Сборка GKI-ядра (`Image`) для realme GT Neo5 / OnePlus SM8450 (LineageOS 24.0) в GitHub Actions
с упаковкой в AnyKernel3. Модули не собираются.

## Что собирается

- Только `Image` (`make Image`), без `modules`, `dtbs`, `boot.img`.
- Ядро: [`realme-GT-Neo5-Development/android_kernel_oneplus_sm8450`](https://github.com/realme-GT-Neo5-Development/android_kernel_oneplus_sm8450) (5.10.269, ветка `lineage-24.0`).
- Рядом клонируются репозитории, на которые ведут симлинки в дереве ядра:
  - `android_kernel_oneplus_sm8450-modules-oplus` → каталог `sm8450-modules-oplus/`
  - `android_kernel_oneplus_sm8450-devicetrees` → каталог `sm8450-devicetrees/`
- Конфиг: `config/.config` (снят из `/proc/config.gz` стокового ядра LineageOS).
- Тулчейн: AOSP prebuilt `clang-r596125` (clang 22.0.2, как у стока).

## Параметры запуска

`Actions` → `SM8450 GKI Image` → `Run workflow`.

| Параметр | По умолчанию | Что значит |
|---|---|---|
| `lto` | `full` | `full` — как в стоке (тяжело: чистка диска + swap до 25 ГБ). `thin` — легче, без swap. |
| `kernel_version` | `5.10.269-gki-g2bf2b19f15c0-dirty` | Полная строка релиза (`uname -r`). Подставляется в `CONFIG_LOCALVERSION`, чтобы совпал vermagic со стоковыми vendor-модулями. |
| `kernel_ref` | `lineage-24.0/latest` | Источник ядра. Формат `<ветка>/<ref>`: `latest` — HEAD ветки, хеш — конкретный коммит. Например `lineage-24.0/latest` или `lineage-24.0/2bf2b19f15c0`. Можно указать просто ветку (`lineage-24.0`) или просто SHA (полный или короткий). |

`latest` разворачивается в конкретный коммит в момент запуска, и этот SHA пишется в summary прогона —
так потом видно, из какого именно кода собрано ядро. Короткий SHA тоже работает: workflow сам
дорезолвит его до полного.

`kernel_version` обязан начинаться с базовой версии из `Makefile` (`5.10.269`), иначе workflow
упадёт на проверке. Длина — до 64 символов.

`kernel_version` и `kernel_ref` независимы: первое — это строка vermagic для совместимости со стоковыми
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
в `anykernel/anykernel.sh`. Сейчас там: `RE5860`, `RMX3706`, `RMX3709`, `RMX3709TR`, `REE2B2L1`.
Если твой телефон показывает другое имя — добавь его или выставь `do.devicecheck=0`.
