# Ubuntu Touch 24.04 для Xiaomi Mi 9T / Redmi K20 (davinci)

Устройство-репозиторий для сборки UT standalone-методом
(`halium-generic-adaptation-build-tools`), Halium 11.

Статус: **каркас собран и проверен локально (config-мерж, серия патчей);
на устройстве ничего не прошито.** Разведка и обоснование — в `../recon.md`,
общий план — в `../plan.md`.

## Состав

| Путь | Назначение |
|---|---|
| `deviceinfo` | описание устройства, ядра, boot.img, rootfs |
| `build.sh` | обёртка над build tools (клонирует их в `build/`) |
| `kernel-patches/` | серия патчей ядра + `apply.sh` |
| `kernel-fragments/halium.config` | UT-фрагмент конфига ядра |
| `scripts/prepare-kernel.sh` | клон LOS 23.2 + патчи + фрагмент |
| `overlay/` | файлы в `system/opt/halium-overlay/` |
| `ramdisk-recovery-overlay/` | файлы в recovery-ramdisk (позже) |
| `.github/workflows/build.yml` | сборка в CI |

## Сборка

Локально ничего тяжёлого не собираем. В CI (GitHub Actions):

- `workflow_dispatch` без `full` → `boot.img`, `dtbo.img`, `vbmeta.img`;
- с `full` → ещё `system.img` (rootfs 24.04-2.x + overlay).

Локально можно подготовить и проверить ядро:

```sh
./scripts/prepare-kernel.sh          # клонирует ядро в kernel-src/, применяет патчи
```

Скрипт создаёт ветку `ut-halium-11` с 9 патчами и `halium.config`.
`build.sh` сам подхватывает `kernel-src/` (через `UT_KERNEL_SOURCE=file://...`),
поэтому локально достаточно:

```sh
./scripts/prepare-kernel.sh
./build.sh -k
```

В CI ровно то же самое, но `UT_KERNEL_SOURCE` выставляется явно.

## Запуск CI

Репозиторий ещё не создан на GitHub. Один раз:

```sh
# создать на github.com пустой репозиторий intycat/ut-davinci (без README)
git remote add origin git@github.com:intycat/ut-davinci.git
git push -u origin master
```

Дальше: Actions → `build` → Run workflow. Без `full` — только ядро,
`boot.img`, `dtbo.img`, `vbmeta.img`. С `full` — плюс `system.img`.
Артефакт называется `ut-davinci-images`.

## Артефакты

| Файл | Куда | Обязателен |
|---|---|---|
| `boot.img` | `boot` | да |
| `dtbo.img` | `dtbo` | нет, стоковый уже подходит |
| `vbmeta.img` | `vbmeta` | да при установке с чистого стока (AVB off) |
| `system.img` | `system` | да |

## Установка (порядок)

Прошивает пользователь вручную, из fastboot:

```sh
fastboot flash vbmeta vbmeta.img      # AVB off (flags=3)
fastboot flash boot   boot.img
fastboot flash dtbo   dtbo.img        # опционально
fastboot flash system system.img
fastboot erase userdata               # стирает LVM Droidian
```

`erase userdata` достаточно: halium-init при первой загрузке видит нулевой
начало раздела и сам делает `mke2fs -t ext4` (проверено по скрипту
`mountroot` в `initrd.img-touch-arm64`). Оставлять LVM нельзя — init не
сможет смонтировать PV как ext4 и не разметит userdata. Если `erase` на
davinci не зануляет раздел, fallback:

```sh
fastboot format:ext4 userdata
```

`vbmeta.img` собирается из `avbtool make_vbmeta_image --flags 3
--padding_size 4096`; он же сейчас лежит на устройстве после Droidian, так что
при переходе «Droidian → UT» этот шаг можно пропустить. `boot.img` при этом
допадится до 128 МиБ и несёт AVB-footer без ключа (`algorithm NONE`) — как у
`gauguin`; загрузчик его принимает только вместе с vbmeta, где верификация
выключена.

Ожидаемый первый boot: halium-init монтирует `system`, поднимает
`/data` на userdata, дальше — systemd/Lomiri. Логи — по SSH/USB.

**Внимание:** `fastboot -w` / format userdata уничтожает LVM Droidian.
Откат — только полная прошивка стока A11 `V12.1.4.0.RFJMIXM`.

## Важные оговорки

- **Bluetooth пока не включать.** На этом ядре живёт дедлок
  `hci_power_on` vs bluebinder, который вешает всю систему (см. Droidian
  `docs/decisions.md`). В UT тот же bluebinder — сначала лечим ядро.
- `systempart=/dev/disk/by-partlabel/system` — **проверено на устройстве**:
  `/dev/disk/by-partlabel/{system,userdata,boot,dtbo,vbmeta,vendor}` есть
  (`/dev/sda24`, `/dev/sda32`, `/dev/sde48`, `/dev/sde44`, `/dev/sde10`,
  `/dev/sda23`).
- `ro.boot.dtbo_idx=1` на устройстве → загрузчик берёт второй оверлей.
  Порядок в `deviceinfo_dtbo` (davinci, m0a, m0b) совпадает со стоковым dtbo,
  поэтому индекс остаётся валидным.
- Радио: vendor manifest публикует `IRadio 1.4` на `slot1` и `slot2`,
  поэтому в ofono `radioInterface = 1.4`.
- `deviceinfo_dtb`/`dtbo` — проверить, что build tools находят файлы в
  `KERNEL_OBJ/arch/arm64/boot/dts/qcom/`. Имена сверены с LOS-деревом.
- `deviceinfo_system_partition_size="3072M"` — меньше реальных 3584 MiB.
  Это осознанно: образ должен гарантированно влезать в раздел. Если позже
  добавим recovery, нужно продублировать размер в
  `ramdisk-recovery-overlay/prop.halium` (`ro.systemimage.system_partition_size`),
  иначе OTA-апгрейдер упадёт.
- Отпечаток подэкранный: у laurel_sprout он заработал только на Halium 12.
- Recovery пока не собираем: для установки и первых загрузок он не нужен.
