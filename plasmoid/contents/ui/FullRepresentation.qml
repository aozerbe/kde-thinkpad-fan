import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasmoid

PlasmaExtras.Representation {
    id: fullRoot

    required property var controller

    property bool sensorsExpanded: Plasmoid.configuration.showSensorsExpanded

    implicitWidth: Kirigami.Units.gridUnit * 22
    implicitHeight: Math.min(
        Kirigami.Units.gridUnit * 32,
        (headerItem.visible ? headerItem.implicitHeight : 0) + mainContent.implicitHeight + Kirigami.Units.largeSpacing * 2 + Kirigami.Units.smallSpacing
    )
    Layout.minimumWidth: Kirigami.Units.gridUnit * 21
    Layout.preferredWidth: implicitWidth
    Layout.maximumWidth: Kirigami.Units.gridUnit * 28
    Layout.minimumHeight: Kirigami.Units.gridUnit * 16
    Layout.preferredHeight: implicitHeight

    collapseMarginsHint: true

    readonly property real rpmRatio: Math.max(0, Math.min(1, controller.rpm1 / Math.max(1000, controller.maxRpm)))
    readonly property real tempRatio: Math.max(0, Math.min(1, (controller.cpuTemp - 20) / 80))

    readonly property string modeBadgeText: {
        if (!controller.writable) {
            return i18n("Read-Only")
        }
        if (controller.mode === "auto") {
            return i18n("Auto")
        }
        if (controller.mode === "full") {
            return i18n("Full")
        }
        return i18n("Step %1", controller.stepIndex)
    }

    readonly property string tempIconName: {
        if (controller.isHot || controller.isWarm) {
            return "temperature-warm-symbolic"
        }
        if (controller.cpuTemp <= 45) {
            return "temperature-cold-symbolic"
        }
        return "temperature-normal-symbolic"
    }

    readonly property string tempStatusLabel: {
        if (controller.isHot) {
            return i18n("Hot")
        }
        if (controller.isWarm) {
            return i18n("Warm")
        }
        if (controller.cpuTemp <= 45) {
            return i18n("Cool")
        }
        return i18n("Normal")
    }

    function shortStepLabel(stepObj) {
        if (stepObj.level === "full") {
            return i18n("Full")
        }
        if (stepObj.index === 0) {
            return i18n("Off")
        }
        return String(stepObj.index)
    }

    function formatChipName(chip, label) {
        if (chip === "k10temp") {
            return i18n("CPU (%1)", label)
        }
        if (chip === "coretemp") {
            return i18n("CPU · %1", label)
        }
        if (chip === "amdgpu") {
            return i18n("GPU (%1)", label)
        }
        if (chip === "thinkpad") {
            return i18n("ThinkPad · %1", label)
        }
        return chip + " · " + label
    }

    header: PlasmaExtras.PlasmoidHeading {
        id: headerItem
        visible: !(Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentDrawsPlasmoidHeading)

        contentItem: RowLayout {
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: controller.fanIconUrl
                isMask: true
                color: controller.modeAccentColor()
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
            }

            PlasmaExtras.Heading {
                level: 3
                text: Plasmoid.title
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            // Mode pill badge
            Rectangle {
                implicitWidth: badgeLabel.implicitWidth + Kirigami.Units.smallSpacing * 3
                implicitHeight: badgeLabel.implicitHeight + Kirigami.Units.smallSpacing
                radius: height / 2
                color: Qt.alpha(controller.modeAccentColor(), 0.15)
                border.width: 1
                border.color: Qt.alpha(controller.modeAccentColor(), 0.35)

                PlasmaComponents3.Label {
                    id: badgeLabel
                    anchors.centerIn: parent
                    text: fullRoot.modeBadgeText
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.bold: true
                    color: controller.modeAccentColor()
                }
            }

            PlasmaComponents3.ToolButton {
                icon.name: "view-refresh-symbolic"
                display: QQC2.AbstractButton.IconOnly
                text: i18n("Refresh")
                onClicked: controller.refresh(true)
                PlasmaComponents3.ToolTip.visible: hovered
                PlasmaComponents3.ToolTip.text: text
            }

            PlasmaComponents3.ToolButton {
                id: configureBtn
                property PlasmaCore.Action cfgAction: Plasmoid.internalAction("configure")
                visible: cfgAction !== null
                icon.name: "configure"
                display: QQC2.AbstractButton.IconOnly
                text: cfgAction ? cfgAction.text : i18n("Configure…")
                onClicked: if (cfgAction) cfgAction.trigger()
                PlasmaComponents3.ToolTip.visible: hovered
                PlasmaComponents3.ToolTip.text: text
            }
        }
    }

    contentItem: PlasmaComponents3.ScrollView {
        id: scrollView
        PlasmaComponents3.ScrollBar.horizontal.policy: PlasmaComponents3.ScrollBar.AlwaysOff
        contentWidth: availableWidth

        ColumnLayout {
            id: mainContent
            width: scrollView.availableWidth
            spacing: Kirigami.Units.smallSpacing * 1.5

            // Top spacer & horizontal padding container
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing * 1.5

                // Read-only warning banner
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    visible: controller.loaded && !controller.writable
                    type: Kirigami.MessageType.Warning
                    text: i18n("Fan control is read-only. Enable thinkpad_acpi fan_control=1 and apply the udev rule.")
                }

                // Error banner (e.g. >80°C safety guard or missing fanctl)
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    visible: controller.errorText.length > 0
                    type: Kirigami.MessageType.Error
                    text: controller.errorText
                    actions: [
                        Kirigami.Action {
                            icon.name: "dialog-close"
                            text: i18n("Dismiss")
                            onTriggered: controller.errorText = ""
                        }
                    ]
                }

                // Hero telemetry cards: Fan Speed + CPU Temperature
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing * 1.5

                    // Fan Speed card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: fanCardCol.implicitHeight + Kirigami.Units.smallSpacing * 3
                        radius: Kirigami.Units.cornerRadius
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.04)
                        border.width: 1
                        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.12)

                        ColumnLayout {
                            id: fanCardCol
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing * 1.5
                            spacing: Kirigami.Units.smallSpacing / 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing / 2

                                Kirigami.Icon {
                                    source: controller.fanIconUrl
                                    isMask: true
                                    color: Kirigami.Theme.disabledTextColor
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }

                                PlasmaComponents3.Label {
                                    text: i18n("Fan Speed")
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.7
                                    Layout.fillWidth: true
                                }
                            }

                            RowLayout {
                                spacing: Kirigami.Units.smallSpacing / 2
                                PlasmaComponents3.Label {
                                    text: controller.rpm1 > 0 ? String(controller.rpm1) : i18n("Off")
                                    font.pointSize: Math.round(Kirigami.Theme.defaultFont.pointSize * 1.5)
                                    font.bold: true
                                }
                                PlasmaComponents3.Label {
                                    visible: controller.rpm1 > 0
                                    text: i18n("RPM")
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.65
                                    Layout.alignment: Qt.AlignBaseline
                                }
                            }

                            PlasmaComponents3.Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                opacity: 0.65
                                text: {
                                    if (controller.hasFan2 && controller.rpm2 > 0 && controller.rpm2 !== controller.rpm1) {
                                        return i18n("Fan 2: %1 RPM", controller.rpm2)
                                    }
                                    if (controller.hasFan2 && controller.rpm2 > 0 && controller.rpm2 === controller.rpm1) {
                                        return i18n("Dual fan · synced")
                                    }
                                    return i18n("EC level: %1", controller.level)
                                }
                            }

                            // Speed gauge bar
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.topMargin: Kirigami.Units.smallSpacing / 2
                                height: 4
                                radius: 2
                                color: Qt.alpha(Kirigami.Theme.textColor, 0.12)

                                Rectangle {
                                    height: parent.height
                                    width: Math.round(parent.width * fullRoot.rpmRatio)
                                    radius: 2
                                    color: controller.mode === "full"
                                        ? Kirigami.Theme.neutralTextColor
                                        : Kirigami.Theme.highlightColor

                                    Behavior on width {
                                        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }

                    // CPU Temp card
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: tempCardCol.implicitHeight + Kirigami.Units.smallSpacing * 3
                        radius: Kirigami.Units.cornerRadius
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.04)
                        border.width: 1
                        border.color: controller.isHot
                            ? Qt.alpha(Kirigami.Theme.negativeTextColor, 0.45)
                            : Qt.alpha(Kirigami.Theme.textColor, 0.12)

                        ColumnLayout {
                            id: tempCardCol
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing * 1.5
                            spacing: Kirigami.Units.smallSpacing / 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing / 2

                                Kirigami.Icon {
                                    source: fullRoot.tempIconName
                                    isMask: true
                                    color: controller.tempColor(controller.cpuTemp)
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                }

                                PlasmaComponents3.Label {
                                    text: i18n("CPU Temp")
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.7
                                    Layout.fillWidth: true
                                }
                            }

                            RowLayout {
                                spacing: 2
                                PlasmaComponents3.Label {
                                    text: String(controller.cpuTemp)
                                    font.pointSize: Math.round(Kirigami.Theme.defaultFont.pointSize * 1.5)
                                    font.bold: true
                                    color: controller.tempColor(controller.cpuTemp)
                                }
                                PlasmaComponents3.Label {
                                    text: "°C"
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.7
                                    color: controller.tempColor(controller.cpuTemp)
                                    Layout.alignment: Qt.AlignBaseline
                                }
                            }

                            PlasmaComponents3.Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                opacity: 0.65
                                text: fullRoot.tempStatusLabel
                            }

                            // Thermal gauge bar
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.topMargin: Kirigami.Units.smallSpacing / 2
                                height: 4
                                radius: 2
                                color: Qt.alpha(Kirigami.Theme.textColor, 0.12)

                                Rectangle {
                                    height: parent.height
                                    width: Math.round(parent.width * fullRoot.tempRatio)
                                    radius: 2
                                    color: controller.tempColor(controller.cpuTemp)

                                    Behavior on width {
                                        NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }
                }

                // Mode selector (Auto / Manual / Full)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaComponents3.Button {
                        Layout.fillWidth: true
                        text: i18n("Auto")
                        icon.name: "emblem-default-symbolic"
                        checkable: true
                        checked: controller.mode === "auto"
                        enabled: controller.writable
                        onClicked: controller.requestAuto()
                    }

                    PlasmaComponents3.Button {
                        Layout.fillWidth: true
                        text: i18n("Manual")
                        icon.name: "configure-symbolic"
                        checkable: true
                        checked: controller.mode === "manual"
                        enabled: controller.writable
                        onClicked: controller.requestManual()
                    }

                    PlasmaComponents3.Button {
                        Layout.fillWidth: true
                        text: i18n("Full")
                        icon.name: "speedometer-symbolic"
                        checkable: true
                        checked: controller.mode === "full"
                        enabled: controller.writable
                        onClicked: controller.requestFull()
                    }
                }

                // Speed Step Slider & Quick Steps
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing / 2

                    RowLayout {
                        Layout.fillWidth: true

                        PlasmaComponents3.Label {
                            text: i18n("Speed Step")
                            font.bold: true
                        }

                        Item { Layout.fillWidth: true }

                        PlasmaComponents3.Label {
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            opacity: 0.75
                            text: {
                                const info = controller.stepInfo(controller.stepIndex)
                                if (controller.mode === "auto") {
                                    return i18n("EC Auto (≈ %1)", info.hint || i18n("Step %1", controller.stepIndex))
                                }
                                return info.hint
                                    ? i18n("Step %1/%2 · %3", controller.stepIndex, controller.maxStep, info.hint)
                                    : i18n("Step %1/%2", controller.stepIndex, controller.maxStep)
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaComponents3.ToolButton {
                            icon.name: "list-remove-symbolic"
                            display: QQC2.AbstractButton.IconOnly
                            text: i18n("Decrease fan speed")
                            enabled: controller.writable && (controller.mode === "auto" || controller.stepIndex > 0)
                            onClicked: controller.requestStep(controller.stepIndex - 1, true)
                            PlasmaComponents3.ToolTip.visible: hovered
                            PlasmaComponents3.ToolTip.text: text
                        }

                        PlasmaComponents3.Slider {
                            id: levelSlider
                            Layout.fillWidth: true
                            from: 0
                            to: controller.maxStep
                            stepSize: 1
                            snapMode: PlasmaComponents3.Slider.SnapAlways
                            enabled: controller.writable
                            value: controller.stepIndex
                            opacity: controller.mode === "auto" ? 0.75 : 1.0
                            onMoved: controller.requestStep(Math.round(value), false)
                        }

                        PlasmaComponents3.ToolButton {
                            icon.name: "list-add-symbolic"
                            display: QQC2.AbstractButton.IconOnly
                            text: i18n("Increase fan speed")
                            enabled: controller.writable && (controller.mode === "auto" || controller.stepIndex < controller.maxStep)
                            onClicked: controller.requestStep(controller.stepIndex + 1, true)
                            PlasmaComponents3.ToolTip.visible: hovered
                            PlasmaComponents3.ToolTip.text: text
                        }
                    }

                    // One-click step preset pills
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing / 2

                        Repeater {
                            model: controller.stepsModel

                            delegate: PlasmaComponents3.ToolButton {
                                id: stepBtn
                                required property var modelData

                                readonly property bool isActive: controller.mode !== "auto"
                                    && controller.stepIndex === modelData.index

                                Layout.fillWidth: true
                                implicitHeight: Kirigami.Units.gridUnit * 1.45
                                checkable: true
                                checked: isActive
                                enabled: controller.writable
                                text: fullRoot.shortStepLabel(modelData)
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.bold: isActive
                                onClicked: controller.requestStep(modelData.index, true)

                                PlasmaComponents3.ToolTip.visible: hovered
                                PlasmaComponents3.ToolTip.text: modelData.hint
                                    ? i18n("Step %1 (level %2) · %3", modelData.index, modelData.level, modelData.hint)
                                    : i18n("Step %1 (level %2)", modelData.index, modelData.level)
                            }
                        }
                    }
                }

                // Collapsible Thermal Sensors section
                Kirigami.Separator {
                    Layout.fillWidth: true
                    visible: controller.tempsModel.length > 0
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: controller.tempsModel.length > 0
                    spacing: Kirigami.Units.smallSpacing / 2

                    MouseArea {
                        Layout.fillWidth: true
                        implicitHeight: sensorHeaderRow.implicitHeight + Kirigami.Units.smallSpacing
                        cursorShape: Qt.PointingHandCursor
                        onClicked: fullRoot.sensorsExpanded = !fullRoot.sensorsExpanded

                        RowLayout {
                            id: sensorHeaderRow
                            anchors.fill: parent
                            spacing: Kirigami.Units.smallSpacing

                            Kirigami.Icon {
                                source: fullRoot.sensorsExpanded ? "arrow-down-symbolic" : "arrow-right-symbolic"
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                            }

                            PlasmaComponents3.Label {
                                text: i18n("Thermal Sensors")
                                font.bold: true
                                Layout.fillWidth: true
                            }

                            PlasmaComponents3.Label {
                                text: String(controller.tempsModel.length)
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                opacity: 0.6
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: fullRoot.sensorsExpanded
                        spacing: 3

                        Repeater {
                            model: controller.tempsModel

                            delegate: RowLayout {
                                id: sensorRow
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing

                                readonly property int tempVal: Number(modelData.temp) || 0
                                readonly property real barFill: Math.max(0.06, Math.min(1.0, (tempVal - 20) / 80))

                                PlasmaComponents3.Label {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: fullRoot.formatChipName(modelData.chip, modelData.label)
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.85
                                }

                                Rectangle {
                                    Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
                                    Layout.alignment: Qt.AlignVCenter
                                    height: 4
                                    radius: 2
                                    color: Qt.alpha(Kirigami.Theme.textColor, 0.1)

                                    Rectangle {
                                        height: parent.height
                                        width: Math.round(parent.width * sensorRow.barFill)
                                        radius: 2
                                        color: controller.tempColor(sensorRow.tempVal)
                                    }
                                }

                                PlasmaComponents3.Label {
                                    Layout.preferredWidth: Kirigami.Units.gridUnit * 2.3
                                    horizontalAlignment: Text.AlignRight
                                    text: sensorRow.tempVal + "°C"
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    font.bold: sensorRow.tempVal >= controller.warnTemp
                                    color: controller.tempColor(sensorRow.tempVal)
                                }
                            }
                        }
                    }
                }

                // Subtle panel interaction hint
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing / 2
                    horizontalAlignment: Text.AlignHCenter
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    opacity: 0.5
                    wrapMode: Text.Wrap
                    text: i18n("Panel: middle-click toggles Auto/Manual · scroll adjusts speed")
                }
            }
        }
    }
}
