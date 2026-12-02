# Патчи ядра для Ubuntu Touch на davinci

База: `LineageOS/android_kernel_xiaomi_sm6150`, ветка `lineage-23.2`
(4.14.357-openela). Проверено на чистом `git clone --depth 1` этой ветки:
`./apply.sh` (он же вызывается из `scripts/prepare-kernel.sh`) применяет все
9 патчей через `git am` без конфликтов.

## Серия

| # | Файл | Что делает | Зачем UT |
|---|---|---|---|
| 01 | `01-dtc-ext.patch` | не передаёт vendor `dtc_ext` флаги, которых он не знает | сборка с `deviceinfo_kernel_use_dtc_ext` |
| 02 | `02-apparmor-enabled-aaintbool.patch` | `apparmor/enabled` читается как `Y/N`, а не `1/0` | LXC/UT иначе считает, что AppArmor выключен, и не применяет профили |
| 03 | `03-pidfd-P_PIDFD.patch` | добавляет `P_PIDFD` в `waitid()` и разрешает ненулевой `parent_tidptr` | иначе GLib/Qt ломаются на child watch: lightdm/Lomiri не стартуют |
| 04 | `04-fmtp-second-setup.patch` | переживает второй configfs-setup MTP | UT поднимает USB-gadget раньше Android init |
| 05 | `05-apparmor-query-label.patch` | backport `query_label` из AppArmor 3.0 | нужен сетевой медиации |
| 06 | `06-apparmor-network-socket.patch` | сетевая и socket-медиация | конфайнмент приложений UT |
| 07 | `07-apparmor-hash-hex.patch` | функции печати hash в hex | часть серии network mediation |
| 08 | `08-apparmor-af-unix.patch` | af_unix медиация | конфайнмент приложений UT |
| 09 | `09-hostldflags-env.patch` | не выбрасывает `HOSTLDFLAGS` из окружения | host-tools линкуются через `ld.lld` из clang-prebuilt, а не системный `ld`, которого нет в sandbox `PATH` на x86_64 |

Источник: `ubports/porting/community-ports/android11/xiaomi-mi-a3/kernel-xiaomi-laurel_sprout`,
ветка `halium-11` — проверенный порт на том же ядре.

Патч 09 — не из laurel, а наш: build tools при `deviceinfo_kernel_llvm_compile=true`
создают sandbox `PATH` без `gcc`/`ld` и рассчитывают, что clang сам найдёт
`ld.lld` через `HOSTLDFLAGS="-fuse-ld=lld --rtlib=compiler-rt"`. В 4.14
`HOSTLDFLAGS :=` затирает это значение, поэтому на x86_64-раннере сборка
падает на `scripts/basic/fixdep` (`Executable "ld" doesn't exist!`). На
aarch64-раннере UBports та же сборка работает, потому что там в sandbox
добавлены `gcc g++ as ld` и `HOSTCC=gcc`; наш патч чинит x86_64-путь, не
меняя поведение для laurel/UBports CI.

## Что НЕ нужно

- **`init/initramfs.c` / `skip_initramfs`.** У laurel_sprout это A/B-устройство,
  и ядро выбрасывало Halium-ramdisk. У davinci в базовом defconfig уже стоит
  `CONFIG_INITRAMFS_IGNORE_SKIP_FLAG=y` (`vendor/sdmsteppe-perf_defconfig:34`),
  то есть `skip_initramfs` и так игнорируется. Патч не нужен
  (лежит в `old/` для истории).
- Старые apparmor-фиксы из `old/` (утечки, `->free_inode`, лимиты namespace):
  они уже есть в 4.14.357-openela. Проверять отдельно не стали — если
  понадобятся, применять после основной серии.

## Ещё два фикса (не скачаны)

Из-за rate limit GitLab не удалось забрать два commit'а:

- `46d6abad` — `apparmor: fix memory leak in verify_header`
- `1dc00c07` — `apparmor: validate DFA start states are in bounds in unpack_pdb`

Оба — security-хардening, не блокеры загрузки. Забрать позже и добавить
в серию (или проверить, что они уже есть в 4.14.357 — по коду похоже, что
нет).

## Применение

```sh
git clone --depth 1 -b lineage-23.2 \
  https://github.com/LineageOS/android_kernel_xiaomi_sm6150.git
./apply.sh android_kernel_xiaomi_sm6150
```

`scripts/prepare-kernel.sh` делает это и добавляет
`arch/arm64/configs/halium.config`. После этого проверен мерж
`vendor/sdmsteppe-perf_defconfig vendor/davinci.config halium.config`:
AppArmor включается, `CONFIG_LSM` идёт с apparmor перед selinux,
`STATIC_USERMODEHELPER` выключен.
