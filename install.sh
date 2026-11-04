#!/usr/bin/env bash
# User-space install: fanctl CLI + plasmoid. The sudo bootstrap is separate (see README).
set -euo pipefail
cd "$(dirname "$0")"

APPLET_ID="io.github.aozerbe.thinkpadfan"

mkdir -p ~/.local/bin
ln -sf "$PWD/bin/fanctl.sh" ~/.local/bin/fanctl
echo "installed: ~/.local/bin/fanctl"

if kpackagetool6 -t Plasma/Applet -l | grep -q "$APPLET_ID"; then
    kpackagetool6 -t Plasma/Applet -u plasmoid/
    echo "updated plasmoid: $APPLET_ID"
else
    kpackagetool6 -t Plasma/Applet -i plasmoid/
    echo "installed plasmoid: $APPLET_ID"
fi

echo
echo "Next: right-click your panel -> Add Widgets -> search 'ThinkPad Fan Control' -> drag to panel."
echo "If the widget was already added, run: systemctl --user restart plasma-plasmashell"
