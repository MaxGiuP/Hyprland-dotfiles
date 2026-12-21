import qs.modules.common.widgets
import qs.modules.common
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

GridLayout {
    id: root
    property string text: ""
    property string icon
    property real value: 0
    property real stepSize: 1
    property real from: 0
    property real to: 100
    property bool spinBoxReady: false
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    readonly property bool stacked: width < 320
    columns: root.stacked ? 1 : 2
    columnSpacing: 12
    rowSpacing: 3
    Layout.leftMargin: 4
    Layout.rightMargin: 4

    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 8
        OptionalMaterialSymbol {
            icon: root.icon
            iconSize: 19
            opacity: root.enabled ? 1 : 0.4
        }
        StyledText {
            id: labelWidget
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.text
            color: Appearance.colors.colOnLayer1
            opacity: root.enabled ? 1 : 0.4
            wrapMode: Text.Wrap
        }
    }

    Loader {
        id: spinBoxLoader
        Layout.fillWidth: root.stacked
        Layout.minimumWidth: 0

        sourceComponent: styledSpinBoxComponent

        onItemChanged: {
            root.spinBoxReady = false
            if (item) {
                Qt.callLater(() => {
                    if (spinBoxLoader.item)
                        root.spinBoxReady = true
                })
            }
        }
    }

    Binding {
        when: spinBoxLoader.item && root.spinBoxReady
        target: spinBoxLoader.item
        property: "value"
        value: root.value
    }

    Binding {
        when: spinBoxLoader.item
        target: spinBoxLoader.item
        property: "stepSize"
        value: root.stepSize
    }

    Binding {
        when: spinBoxLoader.item
        target: spinBoxLoader.item
        property: "from"
        value: root.from
    }

    Binding {
        when: spinBoxLoader.item
        target: spinBoxLoader.item
        property: "to"
        value: root.to
    }

    Connections {
        target: spinBoxLoader.item
        enabled: root.spinBoxReady

        function onValueChanged() {
            if (spinBoxLoader.item && root.value !== spinBoxLoader.item.value)
                root.value = spinBoxLoader.item.value
        }
    }

    Component {
        id: styledSpinBoxComponent

        StyledSpinBox {
            Accessible.name: root.text
            Layout.fillWidth: false
        }
    }
}
