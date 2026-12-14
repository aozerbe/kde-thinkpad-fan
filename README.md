# kde-thinkpad-fan

**KDE Plasma 6 panel widget + lightweight CLI for ThinkPad fan control.**

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform: Linux](https://img.shields.io/badge/platform-Linux-informational)
![KDE Plasma 6](https://img.shields.io/badge/KDE-Plasma%206-1d99f3)
![Deps: bash + sysfs](https://img.shields.io/badge/deps-bash%20%2B%20sysfs-success)

Sits in your panel like Plasma's native battery and volume applets: **middle-click toggles auto ↔ manual**, **scroll changes the speed step** (with precision touchpad/TrackPoint accumulation), and left-click opens a native Plasma 6 popup with live RPM/CPU telemetry gauges, one-click mode & step presets, slider control, and collapsible color-coded thermal sensors. The `fanctl` CLI provides the same controls from the terminal. No daemons — the widget calls a fast bash helper writing `/sys` `pwm1` via `thinkpad_acpi` → EC → fans.

## Highlights

- **Native Plasma 6 UI**: `PlasmaExtras.Representation` popup with `PlasmoidHeading`, semantic Breeze theme colors, bundled symbolic fan icon with optional RPM-proportional spin animation, and vertical-panel support.
- **Zero-friction controls**: Always-active Auto / Manual / Full mode buttons, interactive speed slider + one-click step pills, coalesced scroll-wheel stepping, and right-click context menu actions.
- **Flexible panel display**: Choose Mode/Step (`A`, `0–5`, `F`), Fan RPM, CPU Temp, RPM + Temp, or Icon-only in widget settings.
- **Hardware-adaptive**: Supports AMD (`k10temp`), Intel (`coretemp`), and ThinkPad EC sensors; customize speed tables in `~/.config/fanctl.conf` without editing repo files — the widget slider and step buttons adapt automatically.

## Verified hardware

ThinkPad **E15 Gen 3 (AMD)** — machine type **20YG**, Ryzen 7 5700U,
Arch Linux + Plasma 6.8.

Works on any ThinkPad where `thinkpad_acpi` exposes `pwm1`/`pwm1_enable`
(T/X/E/L/P series; check `cat /proc/acpi/ibm/fan`). Only the speed table
below is model-specific — see [Adapt to your ThinkPad](#adapt-to-your-thinkpad).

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

**2 — Widget + CLI (no root):**

```bash
./install.sh          # symlinks fanctl -> ~/.local/bin, installs/updates plasmoid, runs health check
./install.sh --check  # verify fan_control, pwm1 permissions, and Plasma tooling
```

Then: right-click panel → **Edit Mode** → **Add Widgets** →
**"ThinkPad Fan Control"** → drag next to the tray.

## Usage

| Widget action | Result |
|---|---|
| **Scroll** | next speed step (auto-enters manual; coalesces rapid scrolls) |
| **Middle-click** | toggle EC auto ↔ manual |
| **Left-click** | popup: RPM & CPU temp gauges, Auto/Manual/Full buttons, slider & step presets, collapsible sensors |
| **Right-click** | quick actions: Toggle, Auto (EC), Full Speed, Refresh, Configure |

Settings (right-click → Configure): panel label format (Step / RPM / Temp / RPM+Temp / Icon-only), fan icon spin animation, status/temperature colorization, mouse wheel toggle, poll interval, high-temperature warning threshold, sensor list default state, and custom `fanctl` path.

```text
fanctl status              "mode level rpm1 rpm2 cpuC"
fanctl json [--temps]      structured JSON telemetry (+ all sensors)
fanctl temps               all labeled temperature sensors (multi-drive safe)
fanctl steps               list configured speed steps
fanctl probe               measure real RPMs for EC levels 0-7 + disengaged
fanctl level|mode|step     current EC level / mode / step index
fanctl auto                hand control back to the EC
fanctl set <0-N|full|auto> set speed step
fanctl inc | dec           one real step up/down
fanctl toggle              auto <-> manual (keeps current speed)
```

## Adapt to your ThinkPad

Run the built-in probe (after install step 1) to measure your EC's real speeds:

```bash
fanctl probe
```

Then create `~/.config/fanctl.conf` with the levels that actually change RPM (append `full` only if `disengaged` gives a higher gear):

```bash
STEPS=(0 1 2 3 4 5 6 7 full)
STEP_HINTS=("Off" "~1600" "~2100" "~2600" "~3100" "~3600" "~4000" "~4400" "Full")
SAFE_OFF_TEMP=80
MAX_RPM=5000
```

The CLI, widget slider, step pills, and RPM gauge all adapt automatically on the next poll — no QML edits or reinstall needed.

## Testing

```bash
./tests/test_fanctl.sh
```

Runs unit tests for `fanctl` against a mocked sysfs tree (safe to run without touching real hardware).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `pwm1 not writable` | Run `./install.sh --check` — `fan_control` isn't `Y` or perms not applied |
| Works until every reboot (Arch) | Module loads inside initramfs — `sudo mkinitcpio -P` once |
| Writes work, RPM never changes | EC has fewer real speeds — run `fanctl probe` and configure `~/.config/fanctl.conf` |
| Fan won't go below some RPM | Firmware floor while warm — nothing software can do |
| Manual lost after suspend | EC resets to `auto` on resume — toggle/scroll to re-apply |
| `set 0` refused | >80 °C guard; `FANCTL_FORCE=1 fanctl set 0` overrides |

## Safety

The EC forces cooling near critical temps in every mode — you can make it
warmer than the firmware curve, not cook it. `fanctl set 0` is refused
above 80 °C (`SAFE_OFF_TEMP`, overridable via `FANCTL_FORCE=1`); step 0 is
for cool/idle use.

## Uninstall

```bash
./install.sh --uninstall
sudo rm /etc/modprobe.d/thinkpad_acpi.conf /etc/udev/rules.d/99-thinkpad-fan.rules \
        /etc/tmpfiles.d/thinkpad-fan.conf
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi   # or reboot
```

## License

[MIT](LICENSE) — do whatever you want with it.
