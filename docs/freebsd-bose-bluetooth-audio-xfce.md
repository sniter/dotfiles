# Bluetooth-наушники Bose на FreeBSD: virtual_oss, PipeWire и XFCE

> Практическая инструкция по настройке Bluetooth A2DP-наушников Bose на
> ThinkPad под FreeBSD.
>
> **Проверенная конфигурация:** FreeBSD 15.1-RELEASE-p7 (amd64),
> PipeWire 1.6.9, XFCE, Bluetooth-устройство Bose.
>
> Инструкция собрана по фактически выполненным шагам и проверкам. Имена
> Bluetooth-служб, конфигурация `virtual_oss_bose` и способ подключения
> A2DP зависят от конкретной системы; ниже не приводятся непроверенные
> универсальные значения для них.

## 1. Итоговая схема

Звуковой тракт для Bose:

``` text
Приложения (Brave, pw-play и др.)
             |
       PipeWire / PulseAudio API
       WirePlumber, pipewire-pulse
             |
       sink: bose
             |
       /dev/dsp.bose
             |
       virtual_oss
             |
       Bluetooth A2DP
             |
       Bose headphones
```

Встроенный звук остаётся доступен как `pcm0.play`, HDMI --- как
`pcm1.play`. Скрипт `bose-autoswitch` переключает выход между `bose` и
`pcm0.play` в зависимости от состояния наушников.

## 2. Предпосылки и проверка Bluetooth A2DP

Перед настройкой должны быть установлены и настроены Bluetooth-стек
FreeBSD, сопряжение с наушниками и A2DP Source. В этой конфигурации
SDP-поиск Bose показал сервис `Audio Source (0x110a)` и профиль
`Advanced Audio Distribution (0x110d)`.

Проверить A2DP SDP-запись можно командой:

``` sh
sudo sdpcontrol -l search 0x110d
```

В успешном результате присутствует
`Advanced Audio Distribution (0x110d)`. Для рассматривавшегося
устройства L2CAP PSM был `25`.

Проверить открытые L2CAP-каналы:

``` sh
sudo l2control -a <BD_ADDR_НАУШНИКОВ> Read_Channel_List
```

В тесте Bose были открыты два канала с PSM `25`. Адрес
Bluetooth-устройства нужно подставить свой; не копируйте адрес из чужой
системы.

## 3. Исправление зависания CUSE

### 3.1. Симптом

При остановке `virtual_oss_bose` процесс `virtual_oss` иногда зависал в
состоянии `D`. Служба оставалась в ожидании PID, `SIGTERM`/`SIGKILL` не
помогали, а выгрузка `cuse.ko` могла зависать. В `/var/log/messages`
также наблюдались сообщения `backend_bt: Could not open SDP` и ошибки
согласования частоты/режима; сами по себе эти сообщения не объясняли
зависание при закрытии.

Проверенная версия системы:

``` text
15.1-RELEASE-p7
```

CUSE был загружен как модуль:

``` sh
kldstat -v | grep -i cuse
```

Исходный файл находился в:

``` text
/usr/src/sys/fs/cuse/cuse.c
```

### 3.2. Причина и исправление

Для этой проблемы был применён upstream-патч FreeBSD:

-   Commit: `a46b8546b1c8cafc529024aa87ce82ceb7bf84cb`
-   PR: [FreeBSD PR
    296291](https://bugs.freebsd.org/bugzilla/show_bug.cgi?id=296291)
-   Patch: [cgit
    patch](https://cgit.freebsd.org/src/patch/?id=a46b8546b1c8cafc529024aa87ce82ceb7bf84cb)

Патч исправляет утечку ссылки на CUSE server и объекта `cuse_client` в
`cuse_client_open()`. В двух ошибочных ветках после добавления клиента в
список `pcs->hcli` не выполнялась очистка. В результате ссылка на сервер
оставалась удержанной; при завершении серверный поток мог бесконечно
ждать уменьшения `pcs->refs` в `pause("W", hz)`.

Суть исправления --- вызвать `cuse_client_free(pcc)` перед обоими
ошибочными возвратами:

``` c
if (error != 0) {
        cuse_client_free(pcc);
        return (error);
}

if ((error = devfs_set_cdevpriv(pcc, &cuse_client_free)) != 0) {
        cuse_client_free(pcc);
        return (error);
}
```

В исходнике также добавлен комментарий, поясняющий, что очистка
освобождает клиент и уменьшает ссылку на сервер.

**Важно:** это исправление относится к конкретной ошибке CUSE. Не
следует считать, что оно устраняет любые возможные зависания Bluetooth
или `virtual_oss`.

### 3.3. Сборка модуля

После применения патча модуль был успешно собран:

``` sh
sudo make -C /usr/src/sys/modules/cuse
```

Файл сборки:

``` text
/usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko
```

Перед заменой штатного модуля нужно сохранить оригинал. В этой системе
резервная копия называлась `/boot/kernel/cuse.ko.orig`.

Пример установки собранного модуля с сохранением оригинала (проверьте
пути и наличие резервной копии перед выполнением):

``` sh
sudo cp -p /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
sudo install -m 555 \
  /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko \
  /boot/kernel/cuse.ko
```

В рассматриваемой системе контрольные суммы штатного и собранного
модулей различались, после установки `/boot/kernel/cuse.ko` совпал по
SHA256 с собранным модулем. Модуль был загружен после перезагрузки;
`kldstat` показал `cuse.ko`.

Проверки:

``` sh
sha256 /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
kldstat -v | grep -i cuse
```

Не пытайтесь заменить или выгрузить используемый CUSE-модуль на
работающей системе без понимания зависимостей. При обновлении
FreeBSD/ядра проверьте, не был ли модуль заменён штатной версией.
Храните патч и резервную копию отдельно.

## 4. Служба virtual_oss для Bose

Служба в этой системе называется `virtual_oss_bose`. Её запуск и
проверка:

``` sh
sudo service virtual_oss_bose onestart
sudo service virtual_oss_bose status
pgrep -laf virtual_oss
```

Фактически использовавшаяся команда `virtual_oss`:

``` text
/usr/sbin/virtual_oss -C 2 -c 2 -r 48000 -b 16 -s 40ms \
  -R /dev/null -P /dev/bluetooth/bose -d dsp.bose
```

После успешной проверки включили автозапуск:

``` sh
sudo sysrc virtual_oss_bose_enable=YES
```

Обычный запуск после включения автозагрузки:

``` sh
sudo service virtual_oss_bose start
sudo service virtual_oss_bose status
```

Устройство создаётся как `/dev/dsp.bose`. Проверить его наличие:

``` sh
ls -l /dev/dsp.bose
```

При штатной остановке служба удаляет устройство:

``` sh
sudo service virtual_oss_bose onestop
pgrep -laf virtual_oss
ls -l /dev/dsp.bose
```

После остановки ожидается отсутствие процесса `virtual_oss` и устройства
`/dev/dsp.bose`.

### 4.1. Важная проверка остановки

В ходе настройки была отдельно проверена остановка службы во время
активного воспроизведения через Bose:

``` sh
pw-play --target=bose --volume=0.1 /tmp/test.mp3
```

В другом терминале:

``` sh
sudo service virtual_oss_bose onestop
```

В проверенном запуске служба завершилась примерно за пять секунд,
`pgrep -laf virtual_oss` не показал процессов, а `/dev/dsp.bose` исчез.
Это подтверждает успешность данного тестового сценария, но не является
гарантией от всех возможных ошибок.

## 5. Постоянный аудиоузел Bose в PipeWire

В системе используется PipeWire 1.6.9. Каталог конфигурации был создан
так:

``` sh
mkdir -p ~/.config/pipewire/pipewire.conf.d
```

Файл `~/.config/pipewire/pipewire.conf.d/90-bose.conf`:

``` ini
context.objects = [
    {
        factory = adapter
        args = {
            factory.name = freebsd-oss.sink
            api.freebsd-oss.dsp-path = /dev/dsp.bose
            node.name = bose
            node.description = "Bose Bluetooth A2DP"
            media.class = Audio/Sink
            object.linger = true
        }
    }
]
```

Эта конфигурация создаёт в PipeWire выход `bose`, использующий
`/dev/dsp.bose`.

После запуска PipeWire проверка:

``` sh
wpctl status
pactl list short sinks
```

В проверенной системе в списке выходов появились:

``` text
bose
pcm0.play
pcm1.play
```

Числовые ID PipeWire могут меняться после перезапуска. В скриптах и
командах предпочтительнее использовать имя `bose` или
`@DEFAULT_AUDIO_SINK@`, а не запоминать ID вроде `32` или `50`.

Проверить воспроизведение:

``` sh
pw-play --target=bose --volume=0.1 /tmp/test.mp3
```

Файл `/tmp/test.mp3` в тесте был заранее подготовлен. Если его нет,
используйте собственный аудиофайл.

## 6. PipeWire и совместимость PulseAudio

Пользовательская аудиосессия использует:

-   `pipewire`
-   `wireplumber`
-   `pipewire-pulse`

Проверить процессы:

``` sh
pgrep -laf 'pipewire|wireplumber|pipewire-pulse'
```

Проверить PulseAudio-совместимый интерфейс PipeWire:

``` sh
pactl info
```

Успешный результат в этой системе содержал:

``` text
Server Name: PulseAudio (on PipeWire 1.6.9)
```

Список выходов:

``` sh
pactl list short sinks
```

В проверенной конфигурации вывод выглядел примерно так:

``` text
32  bose       PipeWire  s32le 2ch 48000Hz  SUSPENDED
50  pcm0.play  PipeWire  s32le 2ch 48000Hz  SUSPENDED
52  pcm1.play  PipeWire  s32le 2ch 48000Hz  SUSPENDED
```

ID и состояние меняются. `SUSPENDED` при отсутствии активного потока ---
нормальное состояние.

### 6.1. Отключение XDG-автозапуска PulseAudio

В системе обнаружен файл:

``` text
/usr/local/etc/xdg/autostart/pulseaudio.desktop
```

Он запускает `start-pulseaudio-x11`. Вместо удаления системного файла
было создано пользовательское переопределение:

`~/.config/autostart/pulseaudio.desktop`:

``` ini
[Desktop Entry]
Type=Application
Name=Disable PulseAudio
Hidden=true
```

Это отключает соответствующую системную запись XDG Autostart для данного
пользователя, не изменяя файл пакета.

## 7. Автоматическое переключение Bose ↔ встроенный звук

В системе уже имелся скрипт:

``` text
/usr/local/bin/bose-autoswitch
```

Он переключает текущий выход на `bose` при подключении Bose и на
`pcm0.play` при отключении. Скрипт был запущен и проверен в реальной
сессии.

Проверить его наличие и процесс:

``` sh
ls -l /usr/local/bin/bose-autoswitch
pgrep -laf bose-autoswitch
```

Запуск вручную:

``` sh
/usr/local/bin/bose-autoswitch
```

В проверенной конфигурации при подключении наушников звук переключился
на Bose, а при отключении возвращался на встроенный звук. Содержимое
самого скрипта в ходе этой инструкции не менялось; если переносите
настройку на другую машину, проверьте и адаптируйте его отдельно.

## 8. Автозапуск аудиосессии в XFCE

Для пользовательских файлов использовались:

``` text
~/.local/bin/
~/.config/autostart/
```

Создать каталог скриптов:

``` sh
mkdir -p ~/.local/bin
```

Файл `~/.local/bin/audio-session-start`:

``` sh
#!/bin/sh

# Wait for virtual_oss Bose device
i=0
while [ ! -c /dev/dsp.bose ] && [ "$i" -lt 30 ]; do
    sleep 1
    i=$((i + 1))
done

[ -c /dev/dsp.bose ] || exit 1

# Start PipeWire if not running
if ! pgrep -u "$(id -u)" -x pipewire >/dev/null; then
    pipewire &
fi

# Wait for PipeWire
i=0
while ! pgrep -u "$(id -u)" -x pipewire >/dev/null && [ "$i" -lt 15 ]; do
    sleep 1
    i=$((i + 1))
done

# Start pipewire-pulse if not running
if ! pgrep -u "$(id -u)" -x pipewire-pulse >/dev/null; then
    pipewire-pulse &
fi

# Start Bose autoswitch if not running
if ! pgrep -u "$(id -u)" -f '/usr/local/bin/bose-autoswitch' >/dev/null; then
    /usr/local/bin/bose-autoswitch &
fi
```

Сделать исполняемым и проверить синтаксис:

``` sh
chmod +x ~/.local/bin/audio-session-start
sh -n ~/.local/bin/audio-session-start
```

Проверка `sh -n` завершилась без ошибок.

В этой проверенной конфигурации WirePlumber автоматически запускался
вместе с PipeWire, поэтому отдельный запуск `wireplumber` в скрипт не
добавлялся. После переноса на другую систему это поведение нужно
проверить.

Создать запись XFCE XDG Autostart ---
`~/.config/autostart/audio-session.desktop`:

``` ini
[Desktop Entry]
Type=Application
Name=PipeWire Bluetooth Audio
Comment=Start PipeWire and Bose audio switching
Exec=/home/ilya/.local/bin/audio-session-start
Terminal=false
StartupNotify=false
```

**Замените `/home/ilya` на свой домашний каталог**, если имя
пользователя или путь отличаются.

Скрипт ждёт появления `/dev/dsp.bose` до 30 секунд, затем запускает
PipeWire, `pipewire-pulse` и `bose-autoswitch`, если они ещё не
запущены. После настройки была выполнена перезагрузка, и автоматический
запуск всей аудиосессии в XFCE успешно проверен.

Проверка после входа в XFCE:

``` sh
pgrep -laf 'pipewire|wireplumber|pipewire-pulse|bose-autoswitch'
sudo service virtual_oss_bose status
wpctl status
pactl info
```

## 9. Управление громкостью: клавиши и Mute

Громкостью управляет `wpctl` из PipeWire. Использование
`@DEFAULT_AUDIO_SINK@` позволяет менять громкость текущего устройства
вывода, поэтому команды подходят и для Bose, и для встроенных динамиков
после переключения.

Проверить текущую громкость:

``` sh
wpctl get-volume @DEFAULT_AUDIO_SINK@
```

Увеличить на 5% с ограничением максимума 100%:

``` sh
wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+
```

Уменьшить на 5%:

``` sh
wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
```

Переключить Mute:

``` sh
wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
```

### 9.1. Привязка клавиш в XFCE

Открой:

**Settings → Keyboard → Application Shortcuts**

Добавь команды и назначь на аппаратные клавиши ThinkPad:

  Действие      Команда
  ------------- ----------------------------------------------------
  Volume Up     `wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+`
  Volume Down   `wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-`
  Mute          `wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle`

При добавлении команды XFCE попросит нажать соответствующую клавишу.
Физические сочетания Fn зависят от модели ThinkPad и настроек
BIOS/клавиатуры; назначайте фактически распознаваемые системой клавиши,
не полагаясь на универсальную нумерацию F-клавиш.

Команды `wpctl` были проверены в терминале. После назначения нужно
отдельно проверить аппаратные клавиши, Mute и переключение между Bose и
Realtek.

## 10. Апплет громкости XFCE

Для отображения уровня громкости и управления устройствами через панель
XFCE используется плагин:

``` sh
sudo pkg install xfce4-pulseaudio-plugin
```

Добавление:

1.  Нажать правой кнопкой на панели XFCE.
2.  Выбрать **Panel → Add New Items**.
3.  Найти **PulseAudio Plugin**.
4.  Нажать **Add**.

Плагин использует PulseAudio API; в этой конфигурации API предоставляет
`pipewire-pulse`. После добавления проверьте отображение громкости, Mute
и выбор устройства Bose/Realtek.

## 11. Итоговая проверка

После перезагрузки и входа в XFCE:

-   [ ] `virtual_oss_bose` работает.
-   [ ] Существует `/dev/dsp.bose`.
-   [ ] Запущены PipeWire и WirePlumber.
-   [ ] Запущен `pipewire-pulse`.
-   [ ] `pactl info` показывает PulseAudio on PipeWire.
-   [ ] В `pactl list short sinks` присутствуют `bose`, `pcm0.play` и
    `pcm1.play`.
-   [ ] Запущен `bose-autoswitch`.
-   [ ] При подключении Bose звук переключается на наушники.
-   [ ] При отключении Bose звук возвращается на встроенные динамики.
-   [ ] Volume Up и Volume Down изменяют громкость текущего выхода.
-   [ ] Mute выключает и восстанавливает звук.
-   [ ] Апплет XFCE показывает уровень и управляет громкостью.

## 12. Файлы конфигурации, которые стоит сохранить

``` text
/usr/src/sys/fs/cuse/cuse.c
/boot/kernel/cuse.ko.orig
~/.config/pipewire/pipewire.conf.d/90-bose.conf
~/.config/autostart/pulseaudio.desktop
~/.config/autostart/audio-session.desktop
~/.local/bin/audio-session-start
/usr/local/bin/bose-autoswitch
```

Также сохраните сам патч CUSE и сведения о commit/PR. Не включайте
собранный `cuse.ko` в обычные пользовательские dotfiles без учёта версии
ядра: модуль должен соответствовать конкретной версии и сборке FreeBSD.

------------------------------------------------------------------------

## Примечания по воспроизводимости

1.  Успешная проверка выполнена на FreeBSD 15.1-RELEASE-p7 amd64 с
    PipeWire 1.6.9 и XFCE.
2.  Названия служб, Bluetooth-адрес, параметры `virtual_oss`, пути и
    скрипт `bose-autoswitch` могут отличаться на другой машине.
3.  В ходе работы проверены запуск, воспроизведение, автоматическое
    создание PipeWire sink и остановка `virtual_oss_bose` при активном
    аудиопотоке.
4.  Автоматический запуск после перезагрузки был проверен в XFCE.
5.  Перед обновлением FreeBSD проверьте состояние CUSE-модуля:
    обновление ядра или базовой системы может заменить локально
    собранный модуль.
