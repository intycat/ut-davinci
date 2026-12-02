# overlay

При `deviceinfo_use_overlaystore="true"` (наш случай) build tools переносят
всё из `overlay/system/` в `system/opt/halium-overlay/` device-тарбола. На
устройстве `/usr/libexec/lxc-android-config/mount-halium-overlay` обходит
`/opt/halium-overlay/` и bind-mount'ит каждый файл поверх `/`:

```
overlay/system/etc/deviceinfo/devices/halium.yaml
  -> /opt/halium-overlay/etc/deviceinfo/devices/halium.yaml
  -> bind-mount поверх /etc/deviceinfo/devices/halium.yaml
```

Правила (те же, что у laurel_sprout, см. их DEVELOPMENT.md):

| Маркер в каталоге | Поведение |
|---|---|
| `.halium-overlay-dir` | каталог мержится overlayfs: файлы из оверлея побеждают, новые файлы и подкаталоги добавляются |
| `.halium-override-dir` | каталог заменяется целиком |
| нет маркера | каждый файл bind-mount'ится отдельно, **цель должна уже существовать**, иначе файл молча игнорируется |

Поэтому в `usr/lib/systemd/system` стоит `.halium-overlay-dir`: иначе наш
новый drop-in `usb-moded.service.d/00-davinci-unbind-udc.conf` некуда
bind-mount'ить. В `etc/ofono` маркер нужен по той же причине — каталога
`binder.d` в rootfs нет.

## Что лежит

| Файл | Зачем |
|---|---|
| `etc/deviceinfo/devices/halium.yaml` | перекрывает пустой rootfs-файл: имя устройства, GridUnit 21, ориентации |
| `etc/gbinder.conf` | libgbinder API level 30 |
| `etc/ofono/binder.d/qti.conf` | два слота, `IRadio 1.4`, ext-плагин qti (проверено на устройстве) |
| `etc/ofono/ril_subscription.conf` | `ril_0`/`ril_1` → `slot1`/`slot2` |
| `etc/ubuntu-touch-session.d/android.conf` | `GRID_UNIT_PX=21`, DPR 2.5 |
| `etc/default/usb-moded.d/device-specific-config.conf` | USB VID/PID QTI-композиций из стокового `init.msm.usb.configfs.rc` |
| `etc/usb-moded/90-device-specific-config.ini` | стартовый режим `rndis_adb` |
| `usr/lib/systemd/system/usb-moded.service.d/00-davinci-unbind-udc.conf` | отвязать configfs-гаджет от UDC до `ubports-usb-moded-configurator` |
| `usr/lib/udev/rules.d/70-android.rules` | права на device nodes, сгенерированы скриптом |
| `android/vendor/bin/time_daemon` | заглушка: Android-демон сбивает время, UT ведёт RTC сам |
| `android/vendor/etc/init/vndservicemanager.rc` | `vndservicemanager` через `/system/bin/servicemanager` (иначе vendor binder мёртв при `selinux=0`) |

## udev-правила

`usr/lib/udev/rules.d/70-android.rules` — генерируемый файл, править руками
нельзя:

```
./scripts/gen-udev-rules.py --out overlay/system/usr/lib/udev/rules.d/70-android.rules \
    system-ueventd.rc vendor-ueventd.rc
```

Исходники `system-ueventd.rc`/`vendor-ueventd.rc` снимаются с устройства
(`/android/system/etc/ueventd.rc`, `/android/vendor/ueventd.rc`). Группы
переводятся в Android AID-числа: rootfs несёт не все Android-имена групп, а
udev молча пропускает неизвестную группу. Числовой gid применяется всегда, и
именно он важен — сервисы в контейнере работают с AID-gid'ами.

Правила, у которых в пути есть `/` (`block/platform/.../by-name/frp`,
`msm_camera/*`), отбрасываются: udev матчит `KERNEL==` по sysname, а не по
пути. DRM/framebuffer-узлы, которые в ueventd заданы путём, добавлены в конце
файла по `SUBSYSTEM==`.

## Что ещё понадобится на bring-up

- `etc/NetworkManager/dispatcher.d/50-davinci-*` — энергосбережение rmnet,
  если модем будет отваливаться (у laurel такой скрипт есть).
- `usr/libexec/lxc-android-config/device-hacks` — только после того, как
  станет понятно, какие HAL'ы на davinci надо поднимать вручную.
- Правила для вспышки/подсветки (`71-davinci-torch.rules`), если понадобится
  доступ из userspace.
