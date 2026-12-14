import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: configPage

    property alias cfg_pollInterval: pollSpin.value
    property string cfg_panelDisplay: "step"
    property alias cfg_animateIcon: animateCheck.checked
    property alias cfg_colorizeStatus: colorizeCheck.checked
    property alias cfg_enableWheel: wheelCheck.checked
    property alias cfg_warnTemp: warnTempSpin.value
    property alias cfg_showSensorsExpanded: sensorsExpandedCheck.checked
    property alias cfg_fanctlPath: fanctlPathField.text

    readonly property var displayOptions: [
        { "value": "step", "text": i18n("Mode / Step (A, 0–5, F)") },
        { "value": "rpm", "text": i18n("Fan RPM (e.g. 2400)") },
        { "value": "temp", "text": i18n("CPU Temperature (e.g. 45°)") },
        { "value": "rpm_temp", "text": i18n("RPM & CPU Temp (e.g. 2400 · 45°)") },
        { "value": "icon", "text": i18n("Icon only") }
    ]

    function syncDisplayCombo() {
        for (let i = 0; i < displayOptions.length; i++) {
            if (displayOptions[i].value === cfg_panelDisplay) {
                displayCombo.currentIndex = i
                return
            }
        }
        displayCombo.currentIndex = 0
    }

    onCfg_panelDisplayChanged: syncDisplayCombo()
    Component.onCompleted: syncDisplayCombo()

    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Panel Appearance")
        }

        QQC2.ComboBox {
            id: displayCombo
            Kirigami.FormData.label: i18n("Panel label:")
            model: configPage.displayOptions
            textRole: "text"
            onActivated: function(index) {
                if (index >= 0 && index < configPage.displayOptions.length) {
                    configPage.cfg_panelDisplay = configPage.displayOptions[index].value
                }
            }
        }

        QQC2.CheckBox {
            id: animateCheck
            Kirigami.FormData.label: i18n("Fan icon:")
            text: i18n("Spin icon proportionally to fan RPM")
        }

        QQC2.CheckBox {
            id: colorizeCheck
            text: i18n("Colorize icon and badge by mode and temperature")
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Behavior & Alerts")
        }

        QQC2.CheckBox {
            id: wheelCheck
            Kirigami.FormData.label: i18n("Mouse wheel:")
            text: i18n("Scroll over panel icon to change fan speed")
        }

        QQC2.CheckBox {
            id: sensorsExpandedCheck
            Kirigami.FormData.label: i18n("Popup:")
            text: i18n("Expand thermal sensors list by default")
        }

        QQC2.SpinBox {
            id: pollSpin
            Kirigami.FormData.label: i18n("Poll interval:")
            from: 500
            to: 10000
            stepSize: 500
            textFromValue: function(value) { return i18n("%1 ms", value) }
            valueFromText: function(text) { return parseInt(text) || 2000 }
        }

        QQC2.SpinBox {
            id: warnTempSpin
            Kirigami.FormData.label: i18n("High temp warning:")
            from: 55
            to: 100
            stepSize: 5
            textFromValue: function(value) { return i18n("%1 °C", value) }
            valueFromText: function(text) { return parseInt(text) || 80 }
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Advanced")
        }

        QQC2.TextField {
            id: fanctlPathField
            Kirigami.FormData.label: i18n("fanctl executable:")
            placeholderText: i18n("Auto-detect (~/.local/bin/fanctl or PATH)")
            Layout.fillWidth: true
        }
    }
}
