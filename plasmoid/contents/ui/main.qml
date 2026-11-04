import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    property string mode: "auto"      // auto | manual | full
    property string level: "auto"     // auto | disengaged | 0-7
    property int rpm1: 0
    property int rpm2: 0
    property int cpuTemp: 0
    property string tempsText: ""
    property string errorText: ""

    // effective speed step 0-5: 0=off 1=~1800 2=~2400 3=~3800 4=~3900 5=full(~4800)
    readonly property int stepIndex: root.mode === "full" ? 5
        : (isNaN(parseInt(root.level)) ? 5 : Math.min(parseInt(root.level), 4))

    toolTipMainText: i18n("Fan Control")
    toolTipSubText: root.mode === "auto"
        ? i18n("Auto (EC) · %1 RPM · CPU %2°C\nMiddle-click: manual · Scroll: set speed", root.rpm1, root.cpuTemp)
        : root.mode === "full"
        ? i18n("Full speed · %1 RPM · CPU %2°C\nMiddle-click: auto · Scroll: adjust", root.rpm1, root.cpuTemp)
        : i18n("Manual · step %1 · %2 RPM · CPU %3°C\nMiddle-click: auto · Scroll: adjust", root.stepIndex, root.rpm1, root.cpuTemp)

    function refresh() {
        exec.connectSource("fanctl status")
    }

    function run(cmd) {
        exec.connectSource(cmd)
    }

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            exec.disconnectSource(sourceName)
            if (data["exit code"] !== 0) {
                root.errorText = (data["stderr"] || "").trim()
                return
            }
            root.errorText = ""
            var out = (data["stdout"] || "").trim()
            if (sourceName.indexOf("status") !== -1) {
                var p = out.split(/\s+/)
                if (p.length >= 5) {
                    root.mode = p[0]
                    root.level = p[1]
                    root.rpm1 = parseInt(p[2]) || 0
                    root.rpm2 = parseInt(p[3]) || 0
                    root.cpuTemp = parseInt(p[4]) || 0
                }
                if (root.expanded)
                    exec.connectSource("fanctl temps")
            } else if (sourceName.indexOf("temps") !== -1) {
                root.tempsText = out
            } else {
                refreshTimer.restart()
            }
        }
    }

    Timer {
        interval: Plasmoid.configuration.pollInterval
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Timer {
        id: refreshTimer
        interval: 350
        onTriggered: root.refresh()
    }

    compactRepresentation: MouseArea {
        id: compactMouse
        implicitWidth: row.implicitWidth + Kirigami.Units.smallSpacing * 4
        implicitHeight: Kirigami.Units.gridUnit * 2
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true

        onClicked: function(mouse) {
            if (mouse.button === Qt.MiddleButton)
                root.run("fanctl toggle")
            else
                root.expanded = !root.expanded
        }

        onWheel: function(wheel) {
            root.run(wheel.angleDelta.y > 0 ? "fanctl inc" : "fanctl dec")
            wheel.accepted = true
        }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: "sensors-fan-symbolic"
                fallback: "speedometer"
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                opacity: root.mode === "auto" ? 0.55 : 1.0
            }

            PlasmaComponents3.Label {
                text: Plasmoid.configuration.showRpm
                    ? root.rpm1
                    : (root.mode === "auto" ? i18n("A")
                        : root.mode === "full" ? i18n("F")
                        : root.stepIndex)
                font.bold: root.mode !== "auto"
            }
        }
    }

    fullRepresentation: Item {
        implicitWidth: Kirigami.Units.gridUnit * 20
        implicitHeight: col.implicitHeight + Kirigami.Units.largeSpacing * 2

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.Label {
                text: root.mode === "auto"
                    ? i18n("Mode: Auto (firmware)")
                    : root.mode === "full"
                    ? i18n("Mode: Full speed · %1 RPM", root.rpm1)
                    : i18n("Mode: Manual · step %1/5", root.stepIndex)
                font.bold: true
            }

            PlasmaComponents3.Label {
                text: i18n("Fan 1: %1 RPM    Fan 2: %2 RPM    CPU: %3°C",
                           root.rpm1, root.rpm2, root.cpuTemp)
            }

            RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents3.Button {
                    text: "−"
                    enabled: root.mode !== "auto"
                    onClicked: root.run("fanctl dec")
                }

                PlasmaComponents3.Slider {
                    id: levelSlider
                    Layout.fillWidth: true
                    from: 0
                    to: 5
                    stepSize: 1
                    snapMode: PlasmaComponents3.Slider.SnapAlways
                    enabled: root.mode !== "auto"
                    value: root.stepIndex
                    onMoved: root.run("fanctl set " + Math.round(value))
                }

                PlasmaComponents3.Button {
                    text: "+"
                    enabled: root.mode !== "auto"
                    onClicked: root.run("fanctl inc")
                }
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                text: i18n("0 = off · 5 = ~3900 RPM · slider end = full speed (~4800)")
                opacity: 0.6
                wrapMode: Text.Wrap
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: root.tempsText.length > 0
                text: root.tempsText
                font.family: "monospace"
                opacity: 0.75
                wrapMode: Text.Wrap
            }

            PlasmaComponents3.Button {
                Layout.fillWidth: true
                text: root.mode === "auto" ? i18n("Take manual control") : i18n("Back to auto")
                onClicked: root.run("fanctl toggle")
            }

            PlasmaComponents3.Label {
                Layout.fillWidth: true
                visible: root.errorText.length > 0
                text: root.errorText
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.Wrap
            }
        }
    }
}
