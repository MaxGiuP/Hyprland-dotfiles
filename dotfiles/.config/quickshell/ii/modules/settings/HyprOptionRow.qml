import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// One schema-driven Hyprland option. The page owns state and persistence.
RowLayout {
    id: row
    required property var page
    required property var spec
    readonly property var current: page.optionValue(spec.key)
    readonly property bool overridden: page.isOverridden(spec.key)
    property bool syncing: false
    Layout.fillWidth: true
    spacing: 6

    function sync() {
        syncing = true
        if (spec.type === "bool")
            boolControl.checked = current === true
        else if (spec.type === "int" && intLoader.item)
            intLoader.item.value = Number(current ?? spec.min)
        else if (spec.type === "float" && floatLoader.item)
            floatLoader.item.value = Number(current ?? spec.min)
        syncing = false
    }

    Connections {
        target: row.page
        function onValuesRefreshed() { row.sync() }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: content.implicitHeight

        ColumnLayout {
            id: content
            anchors { left: parent.left; right: parent.right }
            spacing: 4

            ConfigSwitch {
                id: boolControl
                visible: row.spec.type === "bool"
                Layout.fillWidth: true
                buttonIcon: row.spec.icon ?? ""
                text: Translation.tr(row.spec.label)
                checked: row.current === true
                onCheckedChanged: if (!row.syncing && row.spec.type === "bool") row.page.queueOption(row.spec.key, checked)
            }

            Loader {
                id: intLoader
                Layout.fillWidth: true
                active: row.spec.type === "int"
                visible: active
                sourceComponent: ConfigSpinBox {
                    icon: row.spec.icon ?? ""
                    text: Translation.tr(row.spec.label)
                    from: row.spec.min
                    to: row.spec.max
                    stepSize: row.spec.step ?? 1
                    value: Number(row.current ?? row.spec.min)
                    onValueChanged: if (!row.syncing && spinBoxReady) row.page.queueOption(row.spec.key, Math.round(value))
                }
            }

            Loader {
                id: floatLoader
                Layout.fillWidth: true
                active: row.spec.type === "float"
                visible: active
                sourceComponent: ConfigSlider {
                    buttonIcon: row.spec.icon ?? ""
                    text: Translation.tr(row.spec.label)
                    textWidth: 220
                    from: row.spec.min
                    to: row.spec.max
                    stepSize: row.spec.step ?? 0.01
                    usePercentTooltip: false
                    tooltipDecimals: row.spec.percent ? 0 : (row.spec.decimals ?? 2)
                    value: Number(row.current ?? row.spec.min)
                    onValueChanged: if (!row.syncing) row.page.queueOption(row.spec.key, Math.round(value * 10000) / 10000)
                }
            }

            ColumnLayout {
                visible: row.spec.type === "choice"
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    spacing: 8
                    Layout.leftMargin: 4
                    MaterialSymbol { text: row.spec.icon ?? "tune"; iconSize: 19; color: Appearance.colors.colOnLayer1 }
                    StyledText { text: Translation.tr(row.spec.label); color: Appearance.colors.colOnLayer1 }
                }
                ConfigSelectionArray {
                    Layout.leftMargin: 4
                    currentValue: row.current
                    options: (row.spec.choices ?? []).map(c => ({ displayName: Translation.tr(c.label), value: c.value }))
                    onSelected: value => row.page.queueOption(row.spec.key, value)
                }
            }

            HyprLayoutsEditor {
                visible: row.spec.type === "layouts"
                Layout.fillWidth: true
                page: row.page
                value: String(row.current ?? "")
                onEdited: next => row.page.queueOption(row.spec.key, next)
            }

            HyprXkbOptionsEditor {
                visible: row.spec.type === "xkbOptions"
                Layout.fillWidth: true
                value: String(row.current ?? "")
                onEdited: next => row.page.queueOption(row.spec.key, next)
            }
        }
    }

    RippleButtonWithIcon {
        Layout.alignment: Qt.AlignTop
        mainText: ""
        materialIcon: "restart_alt"
        opacity: row.overridden ? 1 : 0
        enabled: row.overridden
        Accessible.name: Translation.tr("Reset to default")
        onClicked: row.page.resetOption(row.spec.key)
        StyledToolTip { text: Translation.tr("Reset to the desktop default") }
    }
}
