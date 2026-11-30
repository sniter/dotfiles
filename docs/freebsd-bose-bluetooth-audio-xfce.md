# Bose Bluetooth A2DP on FreeBSD --- clean-install runbook

Baseline: ThinkPad, Intel AX200 Bluetooth, FreeBSD 15.1-RELEASE-p7
amd64, XFCE, PipeWire 1.6.9, WirePlumber 0.5.17, SPA OSS NG 0.9.12_1.
This runbook reconstructs the successful configuration from the original
troubleshooting session. The complete sequence has not yet been tested
on a fresh installation.

## 1. Prepare the system

Install FreeBSD with the source distribution (`/usr/src`) if
kernel-module work is anticipated. Ensure networking, a working XFCE
session and an ordinary user with administrative access. Commands below
assume a POSIX shell (`sh`) and configured `sudo`; if sudo is
unavailable, install it as root and configure it with `visudo`, or
perform administrative commands from a root shell.

``` sh
freebsd-version -kru
pkg search -x '^(pipewire|wireplumber|pipewire-spa-oss-ng)'
sudo pkg install pipewire wireplumber pipewire-spa-oss-ng pulseaudio
sudo pkg install ffmpeg git xfce4-pulseaudio-plugin
```

  -----------------------------------------------------------------------
  Package                             Purpose
  ----------------------------------- -----------------------------------
  pipewire                            Audio server, pw-play, pw-cli,
                                      pw-top, pipewire-pulse

  wireplumber                         Session and routing manager, wpctl

  pipewire-spa-oss-ng                 FreeBSD OSS backend

  pulseaudio                          pactl and pacat diagnostic clients;
                                      do not run its server in the final
                                      configuration

  ffmpeg                              Generate and convert test audio

  git                                 Optional source and patch
                                      management

  xfce4-pulseaudio-plugin             XFCE volume panel
  -----------------------------------------------------------------------

If XFCE is not installed, `pkg install xfce` is a starting point;
display server, graphics drivers, login and D-Bus configuration are
outside this audio runbook. The original test used an already working
desktop.

On the tested FreeBSD 15.1 system, virtual_oss, Bluetooth utilities
(hccontrol, hcsecd, sdpd, sdpcontrol, l2control, l2ping, hcidump), CUSE,
cc, make, daemon and fetch were base-system components. Verify
availability on a different release. Do not install the older SPA OSS
backend alongside OSS NG without checking conflicts.

## 2. Bluetooth discovery and pairing

``` sh
usbconfig
kldstat
sudo kldload ng_ubt
sudo service bluetooth start ubt0
sudo hccontrol -n ubt0hci inquiry
sudo hccontrol -n ubt0hci read_bd_addr
```

Load/start only if not already loaded/started. The tested adapter was
ubt0; substitute your actual adapter. FreeBSD devd normally starts
Bluetooth on attachment. Put Bose in pairing mode. Record its remote
address and the controller's local address separately.

Add an entry to `/etc/bluetooth/hosts` (replace the example address with
the actual headset address):

``` text
c8:7b:23:50:3a:f4 bose
```

``` sh
sudo sysrc hcsecd_enable=YES sdpd_enable=YES
sudo service hcsecd start
sudo service sdpd start
sudo l2ping -a bose -c 3
sudo sdpcontrol -a bose search 0x110b
```

Expected remote service: Audio Sink (0x110b), AVDTP PSM 25. Pairing is a
remaining reproducibility gap: the original headset already had a stored
link key in `/var/db/hcsecd.keys`; the exact fresh pairing procedure was
not recorded. Consult `man hcsecd`, `man hcsecd.conf` and the FreeBSD
Handbook Bluetooth chapter
(https://docs.freebsd.org/en/books/handbook/advanced-networking/#network-bluetooth).
Configure authentication as appropriate for the headset and verify
successful encrypted connection. Do not copy or publish old link keys or
assume a fixed PIN. Discovery alone does not establish pairing.

## 3. Advertise the local A2DP Source

The headset answered SDP but ignored AVDTP DISCOVER until a local A2DP
Source record was registered. The following helper was tested. It keeps
its SDP session open so the record remains registered.

Save as `a2dp_source.c` in a persistent working directory:

``` c
#include <sys/types.h>
#include <bluetooth.h>
#include <sdp.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

int main(void) {
    void *ss;
    uint32_t handle;
    bdaddr_t addr = {0};
    sdp_audio_source_profile_t profile = {
        .psm = 0x0019, .protover = 0x0103, .features = 0
    };
    ss = sdp_open_local(NULL);
    if (ss == NULL) {
        fprintf(stderr, "Cannot open SDP session\n");
        return 1;
    }
    if (sdp_error(ss) != 0) {
        fprintf(stderr, "SDP open: %s\n", strerror(sdp_error(ss)));
        sdp_close(ss);
        return 1;
    }
    if (sdp_register_service(ss, SDP_SERVICE_CLASS_AUDIO_SOURCE,
        &addr, (const uint8_t *)&profile, sizeof(profile), &handle) != 0) {
        fprintf(stderr, "SDP register: %s\n", strerror(sdp_error(ss)));
        sdp_close(ss);
        return 1;
    }
    printf("A2DP Source registered: 0x%08x\n", handle);
    fflush(stdout);
    for (;;) pause();
}
```

``` sh
cc -Wall -Wextra -O2 a2dp_source.c -o a2dp_source -lsdp -lbluetooth
sudo ./a2dp_source
```

In another terminal:

``` sh
sudo sdpcontrol -l search 0x110d
```

Expect local Audio Source (0x110a), A2DP profile (0x110d), PSM 25. Stop
the foreground helper with Ctrl+C before starting its permanent service.

``` sh
sudo install -o root -g wheel -m 0755 a2dp_source /usr/local/sbin/a2dp_source
```

Create `/usr/local/etc/rc.d/a2dp_source` as root:

``` sh
#!/bin/sh
# PROVIDE: a2dp_source
# REQUIRE: sdpd hcsecd
# KEYWORD: shutdown
. /etc/rc.subr
name="a2dp_source"
rcvar="a2dp_source_enable"
load_rc_config "$name"
: ${a2dp_source_enable:="NO"}
pidfile="/var/run/${name}.pid"
command="/usr/sbin/daemon"
procname="/usr/local/sbin/a2dp_source"
command_args="-p ${pidfile} ${procname}"
run_rc_command "$1"
```

``` sh
sudo chmod 755 /usr/local/etc/rc.d/a2dp_source
sudo sysrc a2dp_source_enable=YES
sudo service a2dp_source start
sudo sdpcontrol -l search 0x110d
```

Limitation: if sdpd restarts, restart the helper too; it does not
automatically re-register.

## 4. Test virtual_oss directly

``` sh
sudo kldload cuse
sudo virtual_oss -C 2 -c 2 -r 48000 -b 16 -s 40ms \
    -R /dev/null -P /dev/bluetooth/bose -d dsp.bose
```

If CUSE is already loaded, skip kldload. Keep virtual_oss running in a
separate terminal. Some `No frequency and mode match` messages were
observed even with working audio; verify actual playback before treating
them as fatal.

``` sh
ls -l /dev/dsp.bose
cat /dev/sndstat
fetch -o /tmp/test.mp3 https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3
ffmpeg -hide_banner -re -i /tmp/test.mp3 -vn -af volume=0.1 \
    -ar 48000 -ac 2 -c:a pcm_s16le -f oss /dev/dsp.bose
```

Alternatively use a local music file. Lower headset volume first. Never
test with full-amplitude random noise. Direct OSS playback was clean in
the original session. Stop playback before stopping virtual_oss.

## 5. CUSE fix --- conditional, not a routine installation step

The original 15.1-RELEASE-p7 kernel had a CUSE reference leak:
virtual_oss could hang in uninterruptible exit (`D`, wait channel `W`)
even after SIGKILL. A reboot was required. The fix is FreeBSD PR 296291,
stable/15 commit `a46b8546b1c8cafc529024aa87ce82ceb7bf84cb`.

On a new image first inspect the source and release status. If the fix
is already present, skip this entire section. Do not deliberately
reproduce a kernel hang.

``` sh
freebsd-version -kru
grep -E '^(REVISION|BRANCH)=' /usr/src/sys/conf/newvers.sh
fetch -o /tmp/cuse-refcount.patch \
 'https://cgit.freebsd.org/src/patch/?id=a46b8546b1c8cafc529024aa87ce82ceb7bf84cb'
cat /tmp/cuse-refcount.patch
patch --dry-run -d /usr/src -p1 < /tmp/cuse-refcount.patch
```

Inspect `/usr/src/sys/fs/cuse/cuse.c`, especially `cuse_client_open()`.
The fix calls `cuse_client_free(pcc)` on two error paths. A failed dry
run is not permission to force the patch. Ensure sources and build
configuration match the running kernel; the following was tested with
the stock amd64 kernel and separate CUSE module only.

``` sh
sudo cp -p /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
sudo patch -b -d /usr/src -p1 < /tmp/cuse-refcount.patch
sudo make -C /usr/src/sys/modules/cuse
file /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko
sudo install -S -o root -g wheel -m 0555 \
 /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko /boot/kernel/cuse.ko
sha256 /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
sudo shutdown -r now
```

Do not overwrite an existing known-good backup. The object path may
differ; verify it before installing. Keep a recovery boot option and
backup. After reboot, load CUSE if needed. If rollback is necessary,
restore the original module for the same kernel version and reboot.
Updates may replace the patched module; never restore an old module into
an incompatible kernel.

References: https://bugs.freebsd.org/bugzilla/show_bug.cgi?id=296291 and
https://cgit.freebsd.org/src/commit/?id=a46b8546b1c8cafc529024aa87ce82ceb7bf84cb

## 6. Permanent virtual_oss service

Stop any foreground virtual_oss instance first. Create
`/usr/local/etc/rc.d/virtual_oss_bose` as root:

``` sh
#!/bin/sh
# PROVIDE: virtual_oss_bose
# REQUIRE: a2dp_source
# KEYWORD: shutdown
. /etc/rc.subr
name="virtual_oss_bose"
rcvar="virtual_oss_bose_enable"
load_rc_config "$name"
: ${virtual_oss_bose_enable:="NO"}
: ${virtual_oss_bose_restart_delay:="5"}
pidfile="/var/run/${name}.pid"
child_pidfile="/var/run/${name}_child.pid"
command="/usr/sbin/daemon"
procname="/usr/sbin/daemon"
command_args="-R ${virtual_oss_bose_restart_delay} \
    -P ${pidfile} -p ${child_pidfile} \
    -S -T ${name} -f \
    /usr/sbin/virtual_oss \
    -C 2 -c 2 -r 48000 -b 16 -s 40ms \
    -R /dev/null -P /dev/bluetooth/bose -d dsp.bose"
required_modules="cuse"
run_rc_command "$1"
```

``` sh
sudo chmod 755 /usr/local/etc/rc.d/virtual_oss_bose
sudo sysrc virtual_oss_bose_enable=YES
sudo service virtual_oss_bose start
sudo service virtual_oss_bose status
pgrep -laf virtual_oss
```

The supervisor restarts a failed child after five seconds. Test
stop/start with playback stopped first. After the CUSE fix, stopping
during playback was also tested successfully. A device node alone does
not prove a Bluetooth connection.

## 7. Configure PipeWire

Run the following as your desktop user. Check `echo "$XDG_RUNTIME_DIR"`;
it must point to a usable private runtime directory. The original XFCE
session provided it automatically.

``` sh
mkdir -p ~/.config/pipewire/pipewire.conf.d
```

Create `~/.config/pipewire/pipewire.conf.d/90-bose.conf`:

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

Start `pipewire` in a foreground terminal. WirePlumber started
automatically in the tested package configuration. Check `wpctl status`.
Expect Bose, Realtek and HDMI sinks. The OSS monitor did not
automatically discover dsp.bose, hence the explicit adapter.

``` sh
pw-play --target=bose --volume=0.1 /tmp/test.mp3
```

Use the node name rather than a changing numeric ID. `pw-top` can
display graph errors and rates. Native PipeWire playback was clean in
testing.

## 8. PulseAudio compatibility

Preserve any existing client configuration before editing. Add
`autospawn = no` to `~/.config/pulse/client.conf` (create the directory
if needed). Disable the original server's XDG startup:

``` sh
mkdir -p ~/.config/pulse ~/.config/autostart
```

Create `~/.config/autostart/pulseaudio.desktop`:

``` ini
[Desktop Entry]
Type=Application
Name=Disable PulseAudio
Hidden=true
```

If an original PulseAudio server is running, stop it with
`pulseaudio --kill`. Verify `pgrep -x pulseaudio` is empty. Start
`pipewire-pulse` in another foreground terminal.

``` sh
pactl info
pactl list short sinks
pactl set-default-sink bose
```

Expected server name: `PulseAudio (on PipeWire 1.6.9)` (version may
differ). Expected sink names: `bose`, `pcm0.play`, `pcm1.play`. Test
browser playback. SUSPENDED is normal for idle sinks.

## 9. Automatic output switching

Use the LOCAL controller address from `hccontrol read_bd_addr`, not the
headset address. The tested controller address is shown below; replace
it if necessary.

``` sh
l2control -a c0:3c:59:52:5b:24 Read_Channel_List
```

Two OPEN channels with PSM 25 for bose indicated an active A2DP
connection in this setup. Verify output with headphones on and off.

Save the following as `bose-autoswitch`:

``` sh
#!/bin/sh
LOCAL_BT="c0:3c:59:52:5b:24"
BT_HOST="bose"
BT_SINK="bose"
LOCAL_SINK="pcm0.play"
INTERVAL=2
previous=""
while :; do
    if channels=$(l2control -a "$LOCAL_BT" Read_Channel_List); then
        state=$(printf '%s\n' "$channels" | awk -v host="$BT_HOST" '
            $1 == host && $(NF-3) == 25 && $NF == "OPEN" {n++}
            END {print (n >= 2 ? "CONNECTED" : "DISCONNECTED")}
        ')
        if [ "$state" != "$previous" ]; then
            case "$state" in
                CONNECTED) sink="$BT_SINK" ;;
                DISCONNECTED) sink="$LOCAL_SINK" ;;
            esac
            if pactl set-default-sink "$sink"; then
                printf '%s: %s -> %s\n' "$(date '+%H:%M:%S')" "$state" "$sink"
                previous="$state"
            fi
        fi
    fi
    sleep "$INTERVAL"
done
```

``` sh
sh -n bose-autoswitch
sudo install -o root -g wheel -m 0755 bose-autoswitch /usr/local/bin/bose-autoswitch
/usr/local/bin/bose-autoswitch
```

Test with music playing and toggle headset power. Existing browser
streams followed the default sink in the tested WirePlumber
configuration. This heuristic has no debounce and does not restore
routing after a server restart unless the connection state changes;
other applications may pin their own output.

## 10. XFCE session startup

Create `~/.local/bin/audio-session-start` with the original tested
script:

``` sh
#!/bin/sh
i=0
while [ ! -c /dev/dsp.bose ] && [ "$i" -lt 30 ]; do
    sleep 1
    i=$((i + 1))
done
[ -c /dev/dsp.bose ] || exit 1

if ! pgrep -u "$(id -u)" -x pipewire >/dev/null; then
    pipewire &
fi
i=0
while ! pgrep -u "$(id -u)" -x pipewire >/dev/null && [ "$i" -lt 15 ]; do
    sleep 1
    i=$((i + 1))
done
if ! pgrep -u "$(id -u)" -x pipewire-pulse >/dev/null; then
    pipewire-pulse &
fi
if ! pgrep -u "$(id -u)" -f '/usr/local/bin/bose-autoswitch' >/dev/null; then
    /usr/local/bin/bose-autoswitch &
fi
```

Create the parent directory first (`mkdir -p ~/.local/bin`), then:

``` sh
chmod +x ~/.local/bin/audio-session-start
sh -n ~/.local/bin/audio-session-start
```

Create `~/.config/autostart/audio-session.desktop`:

``` ini
[Desktop Entry]
Type=Application
Name=PipeWire Bluetooth Audio
Comment=Start PipeWire and Bose audio switching
Exec=/home/ilya/.local/bin/audio-session-start
Terminal=false
StartupNotify=false
```

Replace the absolute home path with yours. The original reboot
succeeded. Known limitations: the script aborts all audio startup if
dsp.bose is absent after 30 seconds; process existence is not a
readiness check; no explicit logout cleanup or locking is implemented.
Test cold boot with headphones off. Do not assume this script is a
general-purpose session supervisor.

## 11. Keyboard shortcuts and panel

XFCE Settings \> Keyboard \> Application Shortcuts. Add each command and
press the corresponding physical media key (XF86AudioRaiseVolume,
XF86AudioLowerVolume, XF86AudioMute where recognized).

  Action        Command
  ------------- ----------------------------------------------------
  Volume up     `wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+`
  Volume down   `wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-`
  Mute toggle   `wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle`

`wpctl get-volume @DEFAULT_AUDIO_SINK@` displays current volume. The
commands were tested in the terminal. The 100% cap prevents
amplification beyond unity on volume-up. Physical Fn combinations vary
by model.

Install `xfce4-pulseaudio-plugin` if not installed. Right-click panel \>
Panel \> Add New Items \> PulseAudio Plugin. It uses pipewire-pulse. If
the plugin handles media keys itself, disable its shortcut handling or
remove duplicate XFCE shortcuts to avoid double adjustments. Final
keyboard bindings and plugin behavior should be checked on the new
installation.

## 12. Experiments and troubleshooting

-   Bluetooth: `sudo hcidump -i ubt0hci -t -x` shows SDP, L2CAP and
    AVDTP traffic. Captures can contain link keys; redact before
    sharing.
-   SDP: remote sink search `sudo sdpcontrol -a bose search 0x110b`;
    local source search `sudo sdpcontrol -l search 0x110d`.
-   OSS: `cat /dev/sndstat`, `ls -l /dev/dsp.bose`,
    `pgrep -laf virtual_oss`.
-   PipeWire: `wpctl status`, `pw-top`, `pactl info`,
    `pactl list short sinks`, `pactl list short sink-inputs`.
-   Logs: `grep virtual_oss_bose /var/log/messages`.
-   Original experiments compared 44.1/48 kHz and 4/10/20/40 ms
    virtual_oss buffers. The final choice was 48 kHz / 40 ms. Direct OSS
    was clean; native PulseAudio module-oss introduced occasional
    interruptions even with larger buffers. PipeWire was the successful
    replacement.
-   Do not apply process-wide realtime priority with `rtprio` to
    PulseAudio: this caused an XFCE freeze during testing.
-   If experimenting with the original PulseAudio server, stop
    pipewire-pulse first; never run both on the same socket. Restore the
    final configuration afterwards.

## 13. Fresh-install acceptance checklist

-   [ ] Packages installed; versions recorded.
-   [ ] Headset paired from scratch and encrypted connection verified.
-   [ ] Local SDP Source and remote SDP Sink verified.
-   [ ] Direct OSS playback works.
-   [ ] CUSE fix already present or safely applied if required.
-   [ ] RC services start and stop correctly.
-   [ ] PipeWire detects all three outputs.
-   [ ] Native and browser playback work without interruptions.
-   [ ] Headset power cycle reconnects and switches active streams.
-   [ ] Cold boot with headset on and off works.
-   [ ] XFCE media keys and panel volume control work without
    duplication.
-   [ ] Logout/login and reboot tested.

## 14. Backup before reinstalling

Keep this runbook, helper C source, the two RC scripts, autoswitch
script, `/etc/bluetooth/hosts`, relevant `/etc/rc.conf` settings,
PipeWire drop-in, PulseAudio client configuration, XDG desktop entries
and session script. Save the CUSE patch separately if needed. Do not
reuse kernel binaries across versions or publish Bluetooth link keys.

The previous installation successfully rebooted into working audio. This
expanded runbook includes the previously missing package list and full
custom scripts, but fresh pairing, clean-install package dependencies
and the entire sequence on a new image remain to be verified.
