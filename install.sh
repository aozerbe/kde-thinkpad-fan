#!/usr/bin/env bash
# User-space install/check/uninstall for fanctl CLI + KDE Plasma 6 plasmoid.
# The sudo bootstrap for thinkpad_acpi + udev is separate (see README).
set -euo pipefail
cd "$(dirname "$0")"

APPLET_ID="io.github.aozerbe.thinkpadfan"
BIN_LINK="$HOME/.local/bin/fanctl"

check_env() {
    local ok=1
    echo "Checking ThinkPad fan control setup..."

    if [[ -r /sys/module/thinkpad_acpi/parameters/fan_control ]]; then
        local fc
        fc=$(</sys/module/thinkpad_acpi/parameters/fan_control)
        if [[ "$fc" == "Y" || "$fc" == "1" ]]; then
            echo "  [OK] thinkpad_acpi fan_control=$fc"
        else
            echo "  [WARN] thinkpad_acpi fan_control=$fc (expected Y — install setup/thinkpad_acpi.conf)"
            ok=0
        fi
    else
        echo "  [WARN] thinkpad_acpi module parameter not found"
        ok=0
    fi

    local h=""
    for cand in /sys/class/hwmon/hwmon*; do
        if [[ -f "$cand/name" && $(<"$cand/name") == "thinkpad" ]]; then
            h="$cand"
            break
        fi
    done

    if [[ -n "$h" ]]; then
        if [[ -w "$h/pwm1" && -w "$h/pwm1_enable" ]]; then
            echo "  [OK] $h/pwm1 and pwm1_enable are user-writable"
        else
            echo "  [WARN] $h/pwm1 or pwm1_enable not writable (install udev/tmpfiles rules from setup/)"
            ok=0
        fi
    else
        echo "  [WARN] thinkpad hwmon device not found"
        ok=0
    fi

    if command -v kpackagetool6 >/dev/null 2>&1; then
        echo "  [OK] kpackagetool6 available"
    else
        echo "  [FAIL] kpackagetool6 not found (install Plasma 6 kpackage tools)"
        ok=0
    fi

    if [[ -x "$BIN_LINK" ]]; then
        echo "  [OK] CLI linked at $BIN_LINK"
    else
        echo "  [INFO] CLI not yet linked at $BIN_LINK"
    fi

    if [[ "$ok" == 1 ]]; then
        echo "All checks passed."
    fi
}

uninstall_all() {
    if command -v kpackagetool6 >/dev/null 2>&1 && kpackagetool6 -t Plasma/Applet -l | grep -q "$APPLET_ID"; then
        kpackagetool6 -t Plasma/Applet -r "$APPLET_ID"
        echo "removed plasmoid: $APPLET_ID"
    else
        echo "plasmoid not installed: $APPLET_ID"
    fi
    if [[ -L "$BIN_LINK" || -f "$BIN_LINK" ]]; then
        rm -f "$BIN_LINK"
        echo "removed: $BIN_LINK"
    fi
}

install_all() {
    command -v kpackagetool6 >/dev/null 2>&1 || {
        echo "error: kpackagetool6 not found (KDE Plasma 6 required)" >&2
        exit 1
    }

    mkdir -p "$HOME/.local/bin"
    chmod +x "$PWD/bin/fanctl.sh"
    ln -sf "$PWD/bin/fanctl.sh" "$BIN_LINK"
    echo "installed: $BIN_LINK"

    if kpackagetool6 -t Plasma/Applet -l | grep -q "$APPLET_ID"; then
        kpackagetool6 -t Plasma/Applet -u plasmoid/
        echo "updated plasmoid: $APPLET_ID"
    else
        kpackagetool6 -t Plasma/Applet -i plasmoid/
        echo "installed plasmoid: $APPLET_ID"
    fi

    echo
    check_env
    echo
    echo "Next: right-click your panel -> Add Widgets -> search 'ThinkPad Fan Control' -> drag to panel."
    echo "If the widget was already added, restart Plasma to reload QML: systemctl --user restart plasma-plasmashell"
}

case "${1:-install}" in
    install)           install_all ;;
    --check|check)     check_env ;;
    --uninstall|uninstall) uninstall_all ;;
    -h|--help|help)
        echo "Usage: $0 [install | --check | --uninstall]"
        ;;
    *)
        echo "Unknown option: $1 (try: $0 --help)" >&2
        exit 1
        ;;
esac
