# kde-thinkpad-fan

**KDE Plasma 6 panel widget + tiny CLI for ThinkPad fan control.**

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform: Linux](https://img.shields.io/badge/platform-Linux-informational)
![KDE Plasma 6](https://img.shields.io/badge/KDE-Plasma%206-1d99f3)
![Deps: bash + sysfs](https://img.shields.io/badge/deps-bash%20%2B%20sysfs-success)

Sits in your panel like the battery applet: **middle-click toggles auto ↔
manual**, **scroll changes the speed step**, left-click opens a popup with
RPM, temperatures and a slider. The `fanctl` CLI does the same from the
terminal. No daemons — the widget just calls a bash helper that writes
`/sys` `pwm1` via `thinkpad_acpi` → EC → fans.

## Verified hardware

ThinkPad **E15 Gen 3 (AMD)** — machine type **20YG**, Ryzen 7 5700U,
Arch Linux + Plasma 6.8.

Works on any ThinkPad where `thinkpad_acpi` exposes `pwm1`/`pwm1_enable`
(T/X/E/L/P series; check `cat /proc/acpi/ibm/fan`). Only the speed table
below is model-specific — see [Adapt](#adapt-to-your-thinkpad).

## The 6 real speeds (why this exists)

ECs advertise levels `0-7` + `disengaged`, but this firmware aliases 4–7
to one speed — so naive "write a level" tools feel broken. `fanctl`
exposes only the speeds the EC actually has:

| step | EC level      | speed       |
|:----:|---------------|------------:|
| 0    | `0`           | off         |
| 1    | `1`           | ~1800 RPM   |
| 2    | `2`           | ~2400 RPM   |
| 3    | `3`           | ~3800 RPM   |
| 4    | `7`           | ~3900 RPM   |
| 5    | `disengaged`* | ~4800 RPM   |

\* a real top gear beyond level 7, reachable without root via `pwm1_enable=0`.

`pwm1_enable`: `2` = EC auto · `1` = manual (`pwm1` = level×255/7) · `0` =
disengaged/full. One modprobe option (`fan_control=1`) unlocks writes; a
udev rule + tmpfiles dropin make the two files user-writable — everything
else runs unprivileged.

## Requirements

- ThinkPad driven by `thinkpad_acpi` (check: `cat /proc/acpi/ibm/fan`)
- KDE Plasma 6 + `kpackagetool6` · `bash`

## Install

**1 — Root bootstrap (once):**

```bash
sudo install -m644 setup/thinkpad_acpi.conf /etc/modprobe.d/thinkpad_acpi.conf
sudo install -m644 setup/99-thinkpad-fan.rules /etc/udev/rules.d/99-thinkpad-fan.rules
sudo install -m644 setup/thinkpad-fan-tmpfiles.conf /etc/tmpfiles.d/thinkpad-fan.conf
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=hwmon --action=add
```

> `modprobe -r` fails (in use)? Reboot — the option applies on load.

**Arch caveat:** `thinkpad_acpi` ships *inside* the initramfs and loads
before your real root mounts — `/etc/modprobe.d` options don't stick until
`sudo mkinitcpio -P` (once; the `modconf` hook then bakes the conf in).
The tmpfiles dropin covers the matching race where the hwmon device
appears before the udev rule can chmod it. Non-Arch distros where the
module loads post-mount: modprobe.d alone is enough.

**Verify:**

```bash
cat /sys/module/thinkpad_acpi/parameters/fan_control   # -> Y
ls -l /sys/class/hwmon/hwmon*/pwm1                     # -> -rw-rw-rw-
fanctl status                                          # -> "auto auto 2900 2900 46"
```

**2 — Widget + CLI (no root):**

```bash
./install.sh        # symlinks fanctl -> ~/.local/bin, installs plasmoid
```

Then: right-click panel → **Edit Mode** → **Add Widgets** →
**"ThinkPad Fan Control"** → drag next to the tray.

## Usage

| Widget action | Result |
|---|---|
| **Scroll** | next speed step (auto-enters manual) |
| **Middle-click** | toggle EC auto ↔ manual |
| **Left-click** | popup: RPMs, CPU temp, all sensors, slider, auto button |
| Label | `A` = auto · `0-5` = step · `F` = full |

Settings (right-click → Configure): poll interval, label shows step vs RPM.

```text
fanctl status            "mode level rpm1 rpm2 cpuC"
fanctl temps             all labeled temperature sensors
fanctl level|mode|step   current EC level / mode / step index
fanctl auto              hand control back to the EC
fanctl set <0-5|full|auto>
fanctl inc | dec         one real step up/down
fanctl toggle            auto <-> manual (keeps current speed)
```

## Adapt to your ThinkPad

Measure your real speed table (after install step 1):

```bash
h=/sys/class/hwmon/hwmon4   # the hwmon whose "name" file says thinkpad
for lvl in 0 1 2 3 4 5 6 7; do
    echo 1 | sudo tee $h/pwm1_enable
    echo $(( lvl * 255 / 7 )) | sudo tee $h/pwm1
    sleep 5; echo "level $lvl -> $(cat $h/fan1_input) rpm"
done
```

Edit `STEPS=(0 1 2 3 7 full)` in `bin/fanctl.sh` to the levels that
actually change RPM (append `full` only if `pwm1_enable=0` gives a higher
gear), re-run `./install.sh` — the slider/scroll follow automatically.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `pwm1 not writable` | `fan_control` isn't `Y` or perms not applied — redo install step 1 or reboot |
| Works until every reboot (Arch) | Module loads inside initramfs — `sudo mkinitcpio -P` once |
| Writes work, RPM never changes | EC has fewer real speeds — measure yours, edit `STEPS` |
| Fan won't go below some RPM | Firmware floor while warm — nothing software can do |
| Manual lost after suspend | EC resets to `auto` on resume — toggle/scroll to re-apply |
| `set 0` refused | >80 °C guard; `FANCTL_FORCE=1 fanctl set 0` overrides |

## Safety

The EC forces cooling near critical temps in every mode — you can make it
warmer than the firmware curve, not cook it. `fanctl set 0` is refused
above 80 °C (`FANCTL_FORCE=1` overrides); step 0 is for cool/idle use.

## Uninstall

```bash
kpackagetool6 -t Plasma/Applet -r io.github.aozerbe.thinkpadfan
rm ~/.local/bin/fanctl
sudo rm /etc/modprobe.d/thinkpad_acpi.conf /etc/udev/rules.d/99-thinkpad-fan.rules \
        /etc/tmpfiles.d/thinkpad-fan.conf
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi   # or reboot
```

## License

[MIT](LICENSE) — do whatever you want with it.
