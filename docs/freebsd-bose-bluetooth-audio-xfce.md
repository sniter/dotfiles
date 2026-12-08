# FreeBSD Bose A2DP — step-by-step installation from scratch

**Target:** FreeBSD 15.1-RELEASE-p7 amd64, ThinkPad Intel AX200, XFCE, Bose A2DP. Start with a bootable FreeBSD installation, network access and a working XFCE desktop. Desktop installation and graphics drivers are outside this guide. Select the source distribution during OS installation if a kernel fix is needed.

**Evidence:** A second installation verified fresh legacy pairing, direct OSS playback, rebuilt CUSE module, service stop/start, PipeWire playback, PulseAudio protocol compatibility, active-stream switching in both directions, and successful startup after reboot (reported by the user). The home directory retained configuration files; their creation commands were validated on the first installation, not recreated on the second. Commands grouped in blocks must be executed individually.

## 0. Conventions and architecture

Run commands as the desktop user unless prefixed with `sudo`. If sudo is missing, use `su -` to install `sudo` and configure access with `visudo`. Use `sh` for the commands below, even if your interactive shell is zsh. Run one command at a time; stop at any unexpected result. Do not copy the example Bluetooth addresses blindly.

Audio path: applications → PipeWire (native or pipewire-pulse) → OSS NG adapter → /dev/dsp.bose → virtual_oss → Bluetooth A2DP. WirePlumber manages routing. The local SDP helper advertises A2DP Source. The autoswitch script selects Bose or the built-in speakers.

## 1. Install and inventory packages


```sh
freebsd-version -kru
uname -m
sudo pkg update
sudo pkg install pipewire wireplumber pipewire-spa-oss-ng
sudo pkg install ffmpeg
sudo pkg install virtual_oss_bluetooth iwmbt-firmware
# Required backend: /usr/local/lib/virtual_oss/voss_bt.so
command -v pactl
command -v pipewire-pulse
command -v wpctl
```
Core packages: pipewire (server and native clients), wireplumber (policy and wpctl), pipewire-spa-oss-ng (FreeBSD OSS backend). ffmpeg is for the direct OSS test; git is optional for source management. Install the XFCE panel plugin later. Do not install the older OSS backend alongside NG.

**PulseAudio decision:** the tested autoswitch uses pactl, not the PulseAudio server. If pactl is missing, inspect package availability and install the client-providing package (on the tested system this was `pulseaudio`). This is necessary for the exact tested script, not for PipeWire itself. A wpctl-only rewrite has not been validated. Do not start the PulseAudio daemon.

```sh
pkg info pipewire wireplumber pipewire-spa-oss-ng
pkg info -l pipewire-spa-oss-ng
command -v virtual_oss hccontrol hcsecd sdpd sdpcontrol l2control l2ping cc make
# Optional diagnostic: pkg search hcidump
# Only if pactl is missing:
sudo pkg install pulseaudio
command -v pactl
pkg which "$(command -v pactl)"
```
Expected: all required executables resolve. The Bluetooth tools, virtual_oss and compiler were base-system components on 15.1. OSS NG supplies libspa_freebsd_oss.so and PipeWire/WirePlumber OSS configuration. Check actual package file lists rather than assuming a different release has the same layout.

## 2. Initialize Bluetooth and perform fresh pairing

```sh
hccontrol read_node_list
sudo hccontrol -n ubt0hci read_bd_addr
```
Expected HCI node: `ubt0hci`. Local controller address on this machine: `c0:3c:59:52:5b:24`. If missing, inspect `usbconfig`, `kldstat` and `dmesg`; devd normally initializes the USB adapter. Manual initialization is hardware-dependent and was not needed on the second installation.

Physically put Bose in discoverable/pairing mode (consult the headset controls; exact model is not established). Run:

```sh
sudo hccontrol -n ubt0hci inquiry
```
Expected: remote BD_ADDR, Page Scan Rep Mode, Page Scan Period Mode, Page Scan Mode, Class, Clock offset, and `Inquiry complete. Status: No error [00]`. An empty inquiry is not successful discovery. The tested remote address is `c8:7b:23:50:3a:f4`.

```sh
sudo hccontrol -n ubt0hci remote_name_request c8:7b:23:50:3a:f4
cat /etc/bluetooth/hosts
```
Expected remote name on this headset: `Peldbikses`. If no alias exists, append once (adapt the address):

```sh
printf '\nc8:7b:23:50:3a:f4\tbose\n' | sudo tee -a /etc/bluetooth/hosts
cat /etc/bluetooth/hosts
sudo l2ping -a bose -c 3
sudo service hcsecd status
sudo service hcsecd onestart
sudo sdpcontrol -a bose search 0x110b
```
Start hcsecd only if not running. Expect three echo replies and remote Audio Sink 0x110b, AVDTP PSM 25, version 1.3. Neither proves pairing. The short alias also avoids a device-name-length error in virtual_oss.

Inspect `/etc/bluetooth/hcsecd.conf`; preserve its default entry and add the following device block exactly once. If a Bose entry already exists, edit it instead.

```sh
sudo tee -a /etc/bluetooth/hcsecd.conf >/dev/null <<'EOF'

device {
    bdaddr c8:7b:23:50:3a:f4;
    name "Bose";
    key nokey;
    pin "0000";
}
EOF
```
The explicit entry is essential: hcsecd's Link_Key_Notification handler requires an exact configured address to retain the key. The tested Bose uses legacy PIN 0000; this is not a universal Bluetooth PIN. `pin nopin` failed with negative PIN replies. Do not copy or publish actual link keys.

```sh
sudo service hcsecd onerestart
sudo hccontrol -n ubt0hci write_authentication_enable 1
```
Put Bose in pairing mode again. If stale pairing state prevents pairing, clear the headset pairing list using its own controls (this removes other saved pairings). Run a fresh inquiry:

```sh
sudo hccontrol -n ubt0hci inquiry
```
Use the actual scan parameters and clock offset from that inquiry. Example from the successful test (offset is NOT a constant):

```sh
sudo hccontrol -n ubt0hci create_connection bose 0xcc18 1 0 0x796d 1
```
Expected: BD_ADDR bose, Connection handle 256 (may vary), Encryption mode Disabled [0]. This is not a claim of encrypted transport. Confirm key generation:

```sh
sudo grep -i hcsecd /var/log/debug.log | tail -n 25
```
Expected sequence: Link_Key_Request, matching Bose key does not exist, negative key reply, PIN_Code_Request, matching Bose PIN exists, Sending PIN_Code_Reply, Link_Key_Notification, Updating link key for entry Bose.

```sh
sudo service hcsecd onerestart
sudo grep -i 'Restored link key' /var/log/debug.log | tail -n 5
sudo hccontrol -n ubt0hci write_authentication_enable 0
```
Expected: restored link key for Bose. hcsecd writes keys on shutdown/reload; an absent file while running is not proof of failure. Controller stored keys are not the same as host keys. Do not print `/var/db/hcsecd.keys`. If authentication fails, inspect `/var/log/debug.log` (check `/etc/syslog.conf` for debug routing). `hccontrol authentication_requested` is not supported on this installation. Do not proceed to A2DP until pairing succeeds.

```sh
sudo service sdpd status
sudo service sdpd onestart
sudo sdpcontrol -l search 0x110d
```
Start only if not running. On the fresh installation the local query returned no record. Continue with the helper in the next section.

## 3. Build and install the local SDP helper

Bose previously ignored AVDTP DISCOVER until the local SDP Source was registered. The helper holds the registration alive. Save the source persistently, not in /tmp.

```sh
sudo mkdir -p /usr/local/src/a2dp_source
cd /usr/local/src/a2dp_source
sudo mkdir -p /usr/local/etc/rc.d
```

Create `/usr/local/src/a2dp_source/a2dp_source.c` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
sudo tee /usr/local/src/a2dp_source/a2dp_source.c >/dev/null <<'EOF'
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
    printf("Press Ctrl+C to unregister\n");
    fflush(stdout);
    for (;;) pause();
}
EOF
```

```sh
sudo cc -Wall -Wextra -O2 /usr/local/src/a2dp_source/a2dp_source.c -o /usr/local/src/a2dp_source/a2dp_source -lsdp -lbluetooth
sudo /usr/local/src/a2dp_source/a2dp_source
```
In another terminal:

```sh
sudo sdpcontrol -l search 0x110d
```
Gate: local Audio Source 0x110a, A2DP profile 0x110d, PSM 25. Check headers with `ls -l /usr/include/bluetooth.h /usr/include/sdp.h` before compiling. Keep the helper alive for the direct OSS test, or replace it with the permanent service below. Never run both simultaneously. The second installation tested the foreground helper first and installed the service after the CUSE rebuild. Stop foreground helper with Ctrl+C before starting the permanent service.

```sh
sudo install -o root -g wheel -m 0755 /usr/local/src/a2dp_source/a2dp_source /usr/local/sbin/a2dp_source
```

Create `/usr/local/etc/rc.d/a2dp_source` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
sudo tee /usr/local/etc/rc.d/a2dp_source >/dev/null <<'EOF'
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
EOF
```

```sh
sudo chmod 755 /usr/local/etc/rc.d/a2dp_source
sh -n /usr/local/etc/rc.d/a2dp_source
# Permissions are now set; continue with service configuration.
sudo sysrc hcsecd_enable=YES
sudo sysrc sdpd_enable=YES
sudo sysrc a2dp_source_enable=YES
sudo service a2dp_source start
sudo sdpcontrol -l search 0x110d
sudo service a2dp_source status
```
Gate: service running and local SDP record present. Restart helper if sdpd restarts; it does not reconnect automatically.

## 4. Direct OSS playback (before PipeWire)


```sh
sudo kldload cuse
sudo /usr/sbin/virtual_oss -C 2 -c 2 -r 48000 -b 16 -s 40ms \
    -R /dev/null -P /dev/bluetooth/bose -d dsp.bose
```
Skip kldload if already loaded. Keep virtual_oss in the foreground. In a second terminal lower headset volume and run:

```sh
ls -l /dev/dsp.bose
cat /dev/sndstat
fetch -o /tmp/test.mp3 https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3
ffmpeg -hide_banner -re -i /tmp/test.mp3 -vn -af volume=0.3 \
    -ar 48000 -ac 2 -c:a pcm_s16le -f oss /dev/dsp.bose
```
Gate: audible clean music, not merely an existing device node. Six frequency/mode mismatch warnings were nonfatal in the original session. If no sound, verify local and remote SDP, pairing and L2CAP; use `sudo hcidump -i ubt0hci -t -x` if necessary (captures may contain secrets). Do not use loud white noise. Stop playback then Ctrl+C virtual_oss. Verify `pgrep -laf virtual_oss` and `ls -l /dev/dsp.bose` show no remaining instance/device. If hung in D/W, reboot and continue with the CUSE fix in step 5.

## 5. CUSE reference-count fix and module rebuild

PR 296291, stable/15 commit `a46b8546b1c8cafc529024aa87ce82ceb7bf84cb`. The first installation required patching; the second already had the fixed source but still had the old binary module. **Fixed source does not imply a fixed installed module.** Stop playback before proceeding. Reboot after installation; do not unload a stuck CUSE module.

```sh
freebsd-version -kru
grep -E '^(REVISION|BRANCH)=' /usr/src/sys/conf/newvers.sh
fetch -o /tmp/cuse-refcount.patch 'https://cgit.FreeBSD.org/src/patch/?id=a46b8546b1c8cafc529024aa87ce82ceb7bf84cb'
cat /tmp/cuse-refcount.patch
patch --dry-run -d /usr/src -p1 < /tmp/cuse-refcount.patch
```
All three version lines were 15.1-RELEASE-p7. The exact newvers.sh output was not retained. Verify matching kernel sources and build configuration before rebuilding. If dry-run says `Reversed (or previously applied) patch detected! Assume -R?`, cancel with Ctrl+C; never reverse the fix.

```sh
sed -n '1535,1580p' /usr/src/sys/fs/cuse/cuse.c
```
Check both error paths in cuse_client_open() contain the added `cuse_client_free(pcc)` calls. If missing and the patch applies cleanly, use `sudo patch -b -d /usr/src -p1 < /tmp/cuse-refcount.patch` and inspect the diff. This was needed only on the first installation.

```sh
ls -l /boot/kernel/cuse.ko*
sha256 /boot/kernel/cuse.ko
```
On the tested build, original SHA256: `da229ec182ed34a486a0bcd2c8885b8d2349e42cfe4274afefab67d4aae823e4`. Do not assume hashes apply to other builds. If backup does not exist, create it:

```sh
sudo cp -p /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
```
Then build:

```sh
sudo make -C /usr/src/sys/modules/cuse
file /boot/kernel/cuse.ko /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko
sha256 /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko
```
Expected rebuilt hash on both tested installations: `14c19879c7a24b0c77e3b048bd14f7053330bcfae432316875f7d9a4deecfd5b`. Both modules were ELF64 amd64 FreeBSD relocatable objects. Never overwrite an existing recovery backup blindly.

```sh
sudo install -S -o root -g wheel -m 0555 /usr/obj/usr/src/amd64.amd64/sys/modules/cuse/cuse.ko /boot/kernel/cuse.ko
sha256 /boot/kernel/cuse.ko /boot/kernel/cuse.ko.orig
sudo shutdown -r now
```
After reboot:

```sh
kldstat -v | grep -i cuse
sudo kldload cuse
kldstat -v | grep -i cuse
```
Load only if absent. Expected `/boot/kernel/cuse.ko`. Check hcsecd, sdpd and a2dp_source services; start any enabled service not running. Confirm restored key and local SDP record. Rollback (not tested): restore the matching original module and reboot. Reassess after kernel updates; never transplant a module across incompatible kernels.

## 6. Install the supervised virtual_oss service

Create `/usr/local/etc/rc.d/virtual_oss_bose` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
sudo tee /usr/local/etc/rc.d/virtual_oss_bose >/dev/null <<'EOF'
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
EOF
```

```sh
sudo chmod 0755 /usr/local/etc/rc.d/virtual_oss_bose
sh -n /usr/local/etc/rc.d/virtual_oss_bose
sudo service virtual_oss_bose onestart
sudo service virtual_oss_bose onestatus
pgrep -laf virtual_oss
ls -l /dev/dsp.bose
```
Gate: supervisor and child running, device present. Stop playback and perform the following verified sequence:

```sh
l2control -a c0:3c:59:52:5b:24 Read_Channel_List
sudo service virtual_oss_bose onestop
pgrep -laf virtual_oss
ls -l /dev/dsp.bose
sudo sysrc virtual_oss_bose_enable=YES
sudo service virtual_oss_bose start
```
Expect two OPEN PSM 25 channels before stop, no processes and No such file or directory after stop. `Waiting for PIDS` alone is not a hang. Enable only after these checks pass. Supervisor restarts failed children after five seconds. Do not add virtual_oss -B. The base virtual_oss service is not used.

## 7. Start native PipeWire

As desktop user in XFCE, check `echo "$XDG_RUNTIME_DIR"` and `ls -ld "$XDG_RUNTIME_DIR"`. Expected private directory owned by you, mode 0700; original path /tmp/xdg-runtime-1001. If unset, resolve session runtime setup first. Do not start PipeWire as root. Stop existing audio server instances before manual testing.

```sh
mkdir -p ~/.config/pipewire/pipewire.conf.d
```

Create `~/.config/pipewire/pipewire.conf.d/90-bose.conf` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
cat > ~/.config/pipewire/pipewire.conf.d/90-bose.conf <<'EOF'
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
EOF
```

```sh
pipewire
```
Keep it in a foreground terminal. In another terminal:

```sh
pgrep -laf "pipewire|wireplumber"
wpctl status
pw-play --target=bose --volume=0.1 /tmp/test.mp3
```
Gate: WirePlumber starts automatically in tested package configuration; Bose, pcm0.play and pcm1.play nodes present; native playback audible. If WirePlumber is absent, inspect package configuration and logs before proceeding. Do not create a duplicate manual adapter when the drop-in is active. RTKit/BlueZ warnings were nonfatal in the original OSS setup.

## 8. Enable PulseAudio protocol compatibility, not its server

```sh
mkdir -p ~/.config/pulse ~/.config/autostart
```
If the PulseAudio package is installed, edit ~/.config/pulse/client.conf, preserving existing settings, to include `autospawn = no`. For a new empty file:

```sh
printf 'autospawn = no\n' > ~/.config/pulse/client.conf
```

Create `~/.config/autostart/pulseaudio.desktop` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
cat > ~/.config/autostart/pulseaudio.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Disable PulseAudio
Hidden=true
EOF
```
If an original PulseAudio server is running, run `pulseaudio --kill`. Verify `pgrep -x pulseaudio` returns no PID. Start the compatibility server in another terminal:

```sh
pipewire-pulse
```

```sh
pactl info
pactl list short sinks
pactl set-default-sink bose
```
Gate: Server Name is PulseAudio (on PipeWire ...), sinks bose, pcm0.play, pcm1.play. Test browser audio and switch to pcm0.play using pactl. SUSPENDED is normal when idle. Do not run both servers.

## 9. Install automatic switching

```sh
l2control -a c0:3c:59:52:5b:24 Read_Channel_List
```
Use your LOCAL address. Compare headset on/off: two OPEN PSM 25 channels for bose indicated connected. Confirm the output format matches the script. Adapt LOCAL_BT and LOCAL_SINK before installation.

Create `/usr/local/bin/bose-autoswitch` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
sudo tee /usr/local/bin/bose-autoswitch >/dev/null <<'EOF'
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
                printf '%s: %s -> %s\n' \
                    "$(date '+%H:%M:%S')" "$state" "$sink"
                previous="$state"
            fi
        fi
    fi
    sleep "$INTERVAL"
done
EOF
```

```sh
sudo chmod 0755 /usr/local/bin/bose-autoswitch
sh -n /usr/local/bin/bose-autoswitch
/usr/local/bin/bose-autoswitch
```
Gate: logs CONNECTED -> bose and DISCONNECTED -> pcm0.play; active stream follows. In another terminal run `pw-play --volume=0.1 /tmp/test.mp3` without an explicit target; turn Bose off, wait for speaker playback, then turn it on again. Both directions were confirmed on the second installation. This heuristic has no debounce or server-restart recovery without a state change. Stop the foreground script before autostart testing.

## 10. Configure XFCE autostart

```sh
mkdir -p ~/.local/bin ~/.config/autostart
```

Create `~/.local/bin/audio-session-start` with the following command. The heredoc is quoted deliberately to preserve shell variables.

```sh
cat > ~/.local/bin/audio-session-start <<'EOF'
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
EOF
```

```sh
chmod +x ~/.local/bin/audio-session-start
sh -n ~/.local/bin/audio-session-start
```
Generate desktop entry with your actual absolute home path (the following heredoc deliberately expands HOME):

```sh
cat > ~/.config/autostart/audio-session.desktop <<EOF
[Desktop Entry]
Type=Application
Name=PipeWire Bluetooth Audio
Comment=Start PipeWire and Bose audio switching
Exec=$HOME/.local/bin/audio-session-start
Terminal=false
StartupNotify=false
EOF
```
Stop manually started user processes before testing startup, or reboot. The tested script waits up to 30 seconds for dsp.bose, starts PipeWire, pipewire-pulse and autoswitch. It checks process existence rather than readiness, has no locking or logout cleanup, and aborts all audio startup if dsp.bose is absent. Cold boot with headphones off remains a required test.

```sh
sudo shutdown -r now
```
After login:

```sh
sudo service a2dp_source status
sudo service virtual_oss_bose status
pgrep -laf "pipewire|wireplumber|bose-autoswitch"
wpctl status
pactl info
pactl list short sinks
```
Gate: all services and user processes running, no standalone PulseAudio daemon, correct outputs and automatic switching.

## 11. Keyboard shortcuts and XFCE panel

In XFCE Settings > Keyboard > Application Shortcuts, add these commands individually and press the appropriate media key:

```sh
wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+
wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
wpctl get-volume @DEFAULT_AUDIO_SINK@
```
First three commands correspond to Volume Up, Volume Down and Mute. Last command is a diagnostic. Test on both outputs. Install panel plugin only now:

```sh
sudo pkg install -n xfce4-pulseaudio-plugin
sudo pkg install xfce4-pulseaudio-plugin
```
Inspect dry-run dependencies for PulseAudio. Right-click panel > Panel > Add New Items > PulseAudio Plugin. Disable duplicate multimedia-key handling if both plugin and shortcuts respond. Commands were tested in terminal; physical bindings and plugin require verification.

## 12. File inventory

| Path | Owner / mode / purpose |
|---|---|
| /etc/bluetooth/hosts | root; remote alias |
| /etc/bluetooth/hcsecd.conf | root; explicit Bose authentication configuration |
| /var/db/hcsecd.keys | private pairing state; do not publish |
| /etc/rc.conf | root; hcsecd, sdpd, a2dp_source, virtual_oss_bose enabled |
| /usr/local/src/a2dp_source/a2dp_source.c | root; helper source |
| /usr/local/sbin/a2dp_source | root:wheel 0755 |
| /usr/local/etc/rc.d/a2dp_source | root 0755 |
| /usr/local/etc/rc.d/virtual_oss_bose | root 0755 |
| /usr/local/bin/bose-autoswitch | root:wheel 0755 |
| ~/.config/pipewire/pipewire.conf.d/90-bose.conf | user; explicit OSS adapter |
| ~/.config/pulse/client.conf | user; disable server autospawn if installed |
| ~/.config/autostart/pulseaudio.desktop | user; mask vendor autostart |
| ~/.local/bin/audio-session-start | user; executable |
| ~/.config/autostart/audio-session.desktop | user; absolute Exec path |
| /boot/kernel/cuse.ko and .orig | conditional kernel fix and backup |

## 13. Acceptance and troubleshooting

- [x] Fresh legacy PIN pairing and key restoration verified; encryption not established.
- [x] Direct OSS playback works; idle stop/start leaves no stuck processes.
- [x] Native PipeWire playback and PulseAudio compatibility verified; browser playback verified on first installation.
- [x] Headset on/off switches active streams both directions.
- [x] Reboot and XFCE autostart reported working.
- [ ] Separate cold boot with headset off and logout/login tests.
- [ ] Volume and mute keys work once per press; panel shows correct output.

Use `pw-top`, `pactl list short sink-inputs`, `grep virtual_oss_bose /var/log/messages`, `cat /dev/sndstat`, and the SDP/L2CAP commands above to isolate failures. Original experiments: 44.1/48 kHz, 4/10/20/40 ms buffers; 48 kHz / 40 ms selected. Native PulseAudio module-oss produced occasional interruptions; PipeWire resolved observed glitches. Do not use process-wide rtprio on PulseAudio: it froze XFCE. Save the sources, scripts, configuration and patch outside the machine before reinstalling. Never reuse kernel modules across incompatible versions.

**Remaining gaps:** second-install stop with active playback, explicit supervisor child-failure test, cold boot with Bose off, logout/login, and physical media-key/panel tests were not separately confirmed. Final reboot success was reported without individual process logs. The home directory was retained, so this is not proof that every file-creation command was rerun on an empty home. The exact tested autoswitch requires pactl; a wpctl-only alternative is not validated. The sequence groups permanent SDP setup before the direct test for convenience; the second installation used the foreground helper until after rebuilding CUSE. No claim is made that this reordered sequence was executed verbatim.
