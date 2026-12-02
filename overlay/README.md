# overlay

Файлы отсюда попадают в `system/opt/halium-overlay/` device-тарбола и на
устройстве bind-mount'ятся поверх `/`. Пути внутри — как от корня:

```
overlay/system/etc/deviceinfo/devices/davinci.yaml
  -> /opt/halium-overlay/etc/deviceinfo/devices/davinci.yaml
```

Цель bind-mount'а должна существовать в rootfs, иначе файл молча
проигнорируется.

## Что уже лежит

| Файл | Зачем |
|---|---|
| `etc/deviceinfo/devices/davinci.yaml` | имя устройства, GridUnit 21, ofono binder, fscrypt |
| `etc/gbinder.conf` | libgbinder API level 30 |
| `etc/fscrypt.conf` | параметры fscrypt (совпадают с rootfs UT) |
| `etc/ofono/binder.d/qti.conf` | два слота, `IRadio 1.4` (проверено на устройстве) |
| `etc/ofono/ril_subscription.conf` | `ril_0`/`ril_1` → `slot1`/`slot2` |
| `etc/ubuntu-touch-session.d/android.conf` | `GRID_UNIT_PX=21`, DPR 2.5 |

## Что ещё понадобится на bring-up

- `lib/udev/rules.d/70-davinci.rules` — сгенерировать из
  `ueventd.qcom.rc` нашего sm6150-common (в старом Halium-порте правила
  устаревшие: группы `graphics`/`input` вместо `android_graphics`/`android_input`).
- `etc/init/repowerd.override` — `REPOWERD_BACKLIGHT_BACKEND=sysfs`
  (Android lights HAL работает неправильно).
- `etc/init/mount-android.conf` и `vendor/bin/vndservicemanager` — если
  понадобится bind-mount vndservicemanager, как у gauguin.
- `usr/libexec/lxc-android-config/device-hacks` — только после того, как
  станет понятно, какие HAL'ы на davinci надо поднимать вручную.
