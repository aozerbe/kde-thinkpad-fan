import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    property alias cfg_pollInterval: pollSpin.value
    property alias cfg_showRpm: rpmCheck.checked

    QQC2.SpinBox {
        id: pollSpin
        Kirigami.FormData.label: i18n("Poll interval (ms):")
        from: 500
        to: 10000
        stepSize: 500
    }

    QQC2.CheckBox {
        id: rpmCheck
        Kirigami.FormData.label: i18n("Panel label:")
        text: i18n("Show RPM instead of fan level")
    }
}
