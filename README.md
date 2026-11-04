# kde-thinkpad-fan

**A KDE Plasma 6 panel widget + tiny CLI for ThinkPad fan speed control.**

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform: Linux](https://img.shields.io/badge/platform-Linux-informational)
![KDE Plasma 6](https://img.shields.io/badge/KDE-Plasma%206-1d99f3)
![Deps: bash + sysfs](https://img.shields.io/badge/deps-bash%20%2B%20sysfs-success)

Lives in your panel like the battery applet: shows the current fan state,
**middle-click toggles auto ↔ manual**, and **scrolling changes the speed
step**. A popup gives you RPM, temperatures, and a slider — and the same
`fanctl` command drives everything from the terminal.

No daemons, no polling services running as root, no third-party packages
beyond what KDE and the kernel already give you.

---

## Verified hardware

| | |
|---|---|
| **Model** | Lenovo ThinkPad **E15 Gen 3 (AMD)**, machine type **20YG** |
| **CPU** | AMD Ryzen 7 5700U (integrated Radeon graphics) |
| **OS** | Arch Linux, KDE Plasma 6.8 |
| **Driver** | `thinkpad_acpi` (in-kernel) |

**Will it work on other ThinkPads?** Almost certainly — anything where
`thinkpad_acpi` exposes `pwm1`/`pwm1_enable` under
`/sys/class/hwmon/…` (T, X, E, L, P series). What differs per model is the
**real speed table**: this EC maps its "levels" to only 6 distinct speeds.
See [Adapting to your ThinkPad](#adapting-to-your-thinkpad) to measure yours.

## The speed table (why this exists)

ThinkPad ECs advertise fan levels `0-7`, `auto`, and `disengaged`. On the
E15 Gen 3 the firmware aliases levels 4–7 to the same speed, so naive
"write a level" tools feel broken — every level lands at ~3900 RPM.
`fanctl` collapses control to the **6 speeds the EC actually has**:

| step | EC level          | measured speed |
|:----:|-------------------|---------------:|
| 0    | `0`               | off            |
| 1    | `1`               | ~1800 RPM      |
| 2    | `2`               | ~2400 RPM      |
| 3    | `3`               | ~3800 RPM      |
| 4    | `7`               | ~3900 RPM      |
| 5    | `disengaged`*     | ~4800 RPM      |

\* reachable without root via `pwm1_enable=0` — a genuinely higher gear
than level 7 that most tools never expose.

## How it works

```text
 Panel widget (Plasma 6, QML)
      │  runs shell commands (executable dataengine)
      ▼
 fanctl  (bash, ~/.local/bin)
      │  reads  /sys/class/hwmon/hwmon*/{name,fan*_input,temp*_input}
      │  writes /sys/class/hwmon/<thinkpad>/{pwm1,pwm1_enable}
      ▼
 thinkpad_acpi ──► Embedded Controller ──► fans
```

- `pwm1_enable`: `2` = EC auto · `1` = manual (level via `pwm1`) · `0` = disengaged/full
- Two one-time root bits: a **modprobe option** (`fan_control=1`, enables
  manual control) and a **udev rule** (`chmod 666` on the two pwm files so
  your user session can write them). After that, everything is user-space.

## Requirements

- A ThinkPad whose ACPI fan is driven by `thinkpad_acpi` (check:
  `ls /sys/class/hwmon/hwmon*/name | xargs grep -l thinkpad` — or just
  `cat /proc/acpi/ibm/fan`)
- KDE Plasma 6 + `kpackagetool6` (plasma-workspace / plasma-sdk tools)
- `bash` — that's it for the CLI

## Install

### 1 — Kernel + permission bootstrap (root, once)

```bash
sudo install -m644 setup/thinkpad_acpi.conf /etc/modprobe.d/thinkpad_acpi.conf
sudo install -m644 setup/99-thinkpad-fan.rules /etc/udev/rules.d/99-thinkpad-fan.rules
sudo install -m644 setup/thinkpad-fan-tmpfiles.conf /etc/tmpfiles.d/thinkpad-fan.conf
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=hwmon --action=add
```

> If `modprobe -r` says the module is in use, just reboot — the option
> applies on load.

**Arch users — initramfs caveat.** On Arch, `thinkpad_acpi` is included in
the initramfs and loads *before* your real root mounts, so `/etc/modprobe.d`
options don't apply until you rebuild it:

```bash
sudo mkinitcpio -P
```

Otherwise `fan_control` silently reverts to `N` on every reboot. The
tmpfiles dropin (`z` lines) covers the matching race where the hwmon
device appears during initramfs, before the udev rule can chmod it —
both fixes are needed for boot persistence. On other distros where the
module loads after real-root mount, the modprobe.d file alone suffices.

Verify:

```bash
cat /sys/module/thinkpad_acpi/parameters/fan_control   # -> Y
ls -l /sys/class/hwmon/hwmon*/pwm1                     # -> -rw-rw-rw-
fanctl status                                          # -> "auto auto 2900 2900 46"
```

### 2 — User-space install (no root)

```bash
./install.sh
```

This symlinks `fanctl` into `~/.local/bin` and installs the plasmoid with
`kpackagetool6`.

### 3 — Add it to your panel

Right-click the panel → **Enter Edit Mode** → **Add Widgets…** → search
**"ThinkPad Fan Control"** → drag it next to your system tray.

## Usage

### Panel widget

| Action | Result |
|---|---|
| **Scroll up / down** | next speed step up / down (enters manual mode automatically) |
| **Middle-click** | toggle EC auto ↔ manual |
| **Left-click** | popup: RPMs, CPU temp, all sensors, speed slider, auto button |
| Panel label | `A` = auto · `0-5` = manual step · `F` = full speed |

Widget settings (right-click → Configure): poll interval, and whether the
panel label shows the step or live RPM.

### `fanctl` CLI

```text
fanctl status            "mode level rpm1 rpm2 cpuC"  (machine-readable)
fanctl temps             all labeled temperature sensors
fanctl level|mode|step   current EC level / mode / step index
fanctl auto              hand control back to the EC
fanctl set <0-5|full|auto>
fanctl inc | dec         one real step up/down
fanctl toggle            auto <-> manual (keeps current speed)
```

## Adapting to your ThinkPad

1. After step 1 of the install, find your real table:

   ```bash
   h=/sys/class/hwmon/hwmon4   # the one whose "name" file says thinkpad
   for lvl in 0 1 2 3 4 5 6 7; do
       echo 1 | sudo tee $h/pwm1_enable
       echo $(( lvl * 255 / 7 )) | sudo tee $h/pwm1
       sleep 5
       echo "level $lvl -> $(cat $h/fan1_input) rpm"
   done
   ```

2. Edit `STEPS=(0 1 2 3 7 full)` in `bin/fanctl.sh` to match the levels
   that actually change RPM (append `full` only if `pwm1_enable=0` gives
   you a higher gear).
3. Re-run `./install.sh`. Done — the widget slider and scroll logic follow
   the array automatically.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `fanctl: pwm1 not writable` | `fan_control` isn't `Y` or perms weren't applied — redo install step 1, or reboot |
| Works until every reboot (Arch) | Module loads inside initramfs — run `sudo mkinitcpio -P` once (see install note) |
| Level writes "work" but RPM never changes | Your EC has fewer real speeds — measure your table (above) and edit `STEPS` |
| Fan won't go below some RPM | Firmware floor — the EC enforces a minimum while the system is warm; nothing software can do |
| Manual mode lost after suspend | The EC resets to `auto` on resume — middle-click or scroll to re-apply |
| `set 0` refused | CPU > 80 °C safety guard; `FANCTL_FORCE=1 fanctl set 0` overrides |

## Safety

- The EC still forces cooling near critical temperatures in every mode —
  you cannot cook the machine, only make it warmer than the firmware curve
  would.
- `fanctl set 0` is refused above 80 °C unless `FANCTL_FORCE=1`.
- Fans off (step 0) is meant for cool/idle use; the EC will still override
  at its emergency threshold on most models, but don't rely on that as
  your only protection.

## Uninstall

```bash
kpackagetool6 -t Plasma/Applet -r io.github.aozerbe.thinkpadfan
rm ~/.local/bin/fanctl
sudo rm /etc/modprobe.d/thinkpad_acpi.conf /etc/udev/rules.d/99-thinkpad-fan.rules \
        /etc/tmpfiles.d/thinkpad-fan.conf
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi   # or reboot
sudo udevadm control --reload
```

## License

[MIT](LICENSE) — do whatever you want with it.
