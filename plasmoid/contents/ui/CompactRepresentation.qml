import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid

MouseArea {
    id: compactRoot

    required property var controller

    readonly property bool isVertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property string displayMode: Plasmoid.configuration.panelDisplay || "step"
    readonly property bool showLabel: displayMode !== "icon"
    readonly property bool colorize: Plasmoid.configuration.colorizeStatus
    readonly property bool animateIcon: Plasmoid.configuration.animateIcon

    // Bucketed rotation duration so minor RPM sensor jitter never restarts the animation
    readonly property int spinDuration: {
        const rpm = controller.rpm1
        if (rpm <= 0) {
            return 0
        }
        if (rpm < 2000) {
            return 1400
        }
        if (rpm < 3200) {
            return 950
        }
        if (rpm < 4200) {
            return 650
        }
        return 420
    }

    readonly property string labelText: {
        if (!controller.loaded && controller.errorText.length > 0) {
            return "!"
        }
        switch (displayMode) {
        case "rpm":
            return controller.rpm1 > 0 ? String(controller.rpm1) : i18n("Off")
        case "temp":
            return controller.cpuTemp + "°"
        case "rpm_temp":
            return (controller.rpm1 > 0 ? String(controller.rpm1) : "0") + " · " + controller.cpuTemp + "°"
        case "step":
        default:
            if (controller.mode === "auto") {
                return i18n("A")
            }
            if (controller.mode === "full") {
                return i18n("F")
            }
            return String(controller.stepIndex)
        }
    }

    readonly property color iconTint: {
        if (!colorize) {
            return Kirigami.Theme.textColor
        }
        return controller.modeAccentColor()
    }

    property int wheelAccumulator: 0

    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    hoverEnabled: true

    Layout.minimumWidth: isVertical
        ? Kirigami.Units.iconSizes.smallMedium
        : contentGrid.implicitWidth + Kirigami.Units.smallSpacing * 2
    Layout.preferredWidth: Layout.minimumWidth
    Layout.minimumHeight: isVertical
        ? contentGrid.implicitHeight + Kirigami.Units.smallSpacing * 2
        : Kirigami.Units.iconSizes.smallMedium
    Layout.preferredHeight: Layout.minimumHeight

    Accessible.role: Accessible.Button
    Accessible.name: i18n("ThinkPad Fan Control")
    Accessible.description: controller.toolTipSubText

    onClicked: function(mouse) {
        if (mouse.button === Qt.MiddleButton) {
            controller.requestToggle()
        } else {
            controller.expanded = !controller.expanded
        }
    }

    onWheel: function(wheel) {
        if (!Plasmoid.configuration.enableWheel || !controller.writable) {
            return
        }
        const delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x
        wheelAccumulator += delta
        wheelResetTimer.restart()

        if (Math.abs(wheelAccumulator) >= 120) {
            const steps = wheelAccumulator > 0 ? 1 : -1
            wheelAccumulator = 0
            controller.requestDelta(steps)
        }
        wheel.accepted = true
    }

    Timer {
        id: wheelResetTimer
        interval: 400
        repeat: false
        onTriggered: compactRoot.wheelAccumulator = 0
    }

    GridLayout {
        id: contentGrid
        anchors.centerIn: parent
        columns: compactRoot.isVertical ? 1 : 2
        rowSpacing: Kirigami.Units.smallSpacing / 2
        columnSpacing: Kirigami.Units.smallSpacing

        Item {
            id: iconContainer
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: compactRoot.isVertical
                ? Math.min(compactRoot.width - Kirigami.Units.smallSpacing, Kirigami.Units.iconSizes.medium)
                : Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Layout.preferredWidth

            Kirigami.Icon {
                id: fanIcon
                anchors.fill: parent
                source: controller.fanIconUrl
                isMask: true
                color: compactRoot.iconTint
                opacity: (controller.mode === "auto" && controller.rpm1 === 0 && !controller.isHot && controller.errorText.length === 0)
                    ? 0.62
                    : 1.0
                transformOrigin: Item.Center

                Behavior on opacity {
                    NumberAnimation { duration: Kirigami.Units.shortDuration }
                }

                Behavior on color {
                    ColorAnimation { duration: Kirigami.Units.shortDuration }
                }

                RotationAnimation {
                    id: spinAnim
                    target: fanIcon
                    property: "rotation"
                    from: 0
                    to: 360
                    duration: Math.max(420, compactRoot.spinDuration)
                    loops: Animation.Infinite
                    running: compactRoot.animateIcon
                        && compactRoot.visible
                        && compactRoot.spinDuration > 0
                }
            }

            // Small status dot when displaying icon-only in non-auto/alert states
            Rectangle {
                visible: !compactRoot.showLabel
                    && (controller.mode !== "auto" || controller.isHot || !controller.writable || controller.errorText.length > 0)
                width: Math.max(5, Math.round(iconContainer.width * 0.3))
                height: width
                radius: width / 2
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                color: compactRoot.iconTint
                border.width: 1
                border.color: Kirigami.Theme.backgroundColor
            }
        }

        PlasmaComponents3.Label {
            id: statusLabel
            visible: compactRoot.showLabel
            Layout.alignment: Qt.AlignCenter
            text: compactRoot.labelText
            font.bold: controller.mode !== "auto" || controller.isHot
            font.pointSize: compactRoot.isVertical
                ? Kirigami.Theme.smallFont.pointSize
                : Kirigami.Theme.defaultFont.pointSize
            color: (compactRoot.colorize && (controller.isHot || controller.errorText.length > 0 || !controller.writable))
                ? Kirigami.Theme.negativeTextColor
                : (compactRoot.colorize && controller.mode === "full")
                ? Kirigami.Theme.neutralTextColor
                : Kirigami.Theme.textColor
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
