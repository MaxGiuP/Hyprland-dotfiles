pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property bool panelActive: false
    property bool expanded: false
    readonly property var weather: Weather.data ?? ({})
    readonly property bool available: !!weather.temp && weather.temp !== "--"
    readonly property var forecast: (weather.hourly ?? []).slice(0, 3)

    // Reuses existing configured city/GPS and its polling. No independent requests.
    function conditions(code) {
        if (code === null || code === undefined)
            return {
            "label": Translation.tr("Unavailable"),
            "icon": "help_outline"
        };

        const n = Number(code);
        if (n === 0 || n === 113)
            return {
            "label": Translation.tr("Clear"),
            "icon": "clear_day"
        };

        if (n === 1 || n === 2 || n === 116)
            return {
            "label": Translation.tr("Partly cloudy"),
            "icon": "partly_cloudy_day"
        };

        if (n === 3 || n === 119 || n === 122)
            return {
            "label": Translation.tr("Overcast"),
            "icon": "cloud"
        };

        if (n === 45 || n === 48 || n === 143 || n === 248 || n === 260)
            return {
            "label": Translation.tr("Fog"),
            "icon": "foggy"
        };

        if ((n >= 71 && n <= 77) || n === 85 || n === 86 || [179, 182, 227, 230, 320, 323, 326, 329, 332, 335, 338, 350, 368, 371, 392, 395].includes(n))
            return {
            "label": Translation.tr("Snow / ice"),
            "icon": "weather_snowy"
        };

        if (n === 95 || n === 96 || n === 99 || [200, 386, 389].includes(n))
            return {
            "label": Translation.tr("Thunderstorms"),
            "icon": "thunderstorm"
        };

        if ((n >= 51 && n <= 67) || (n >= 80 && n <= 82) || [176, 185, 263, 266, 281, 284, 293, 296, 299, 302, 305, 308, 311, 314, 317, 353, 356, 359, 362, 365, 374, 377].includes(n))
            return {
            "label": Translation.tr("Rain"),
            "icon": "rainy"
        };

        return {
            "label": Translation.tr("Unknown conditions"),
            "icon": "help_outline"
        };
    }

    function illustration(code, night) {
        const icon = conditions(code).icon;
        if (icon === "clear_day") return night ? "night" : "sun";
        if (["rainy", "thunderstorm", "weather_snowy"].includes(icon)) return "rain";
        return "cloud";
    }

    color: Appearance.m3colors.darkmode ? Appearance.colors.colLayer2 : Qt.tint(Appearance.colors.colLayer0, "#c9ffffff")
    radius: Appearance.rounding.normal
    implicitHeight: content.implicitHeight + 20

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            spacing: root.width < 340 ? 4 : 8
            Image {
                objectName: "weatherIllustration"
                Layout.preferredWidth: root.width < 340 ? 45 : 66
                Layout.preferredHeight: 44
                source: "assets/weather-" + root.illustration(root.weather.wCode, root.weather.isDay === false || root.weather.isDay === 0) + ".svg"
                sourceSize: Qt.size(160, 124)
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                Accessible.name: root.conditions(root.weather.wCode).label
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 2
                SidebarSectionTitle {
                    text: root.weather.city || Weather.city || Translation.tr("Weather")
                    textFormat: Text.PlainText
                }
                SidebarDetail {
                    text: root.available ? root.conditions(root.weather.wCode).label : Translation.tr("Weather unavailable")
                    maximumLineCount: root.expanded ? 3 : 1
                    elide: Text.ElideRight
                }
            }
            StyledText {
                objectName: "weatherTemperature"
                text: root.weather.temp || "--"
                font.pixelSize: root.width < 340 ? 22 : 27
                font.weight: Font.Medium
                color: Appearance.m3colors.m3onSurface
            }
            SidebarActionButton {
                objectName: "weatherRefresh"
                actionStyle: "text"
                iconOnly: true
                iconName: "refresh"
                buttonText: Translation.tr("Refresh weather")
                enabled: root.panelActive
                onClicked: Weather.getData()
            }
            SidebarActionButton {
                objectName: "weatherSettings"
                actionStyle: "text"
                iconOnly: true
                iconName: "settings"
                buttonText: Translation.tr("Settings")
                onClicked: GlobalStates.openSettingsPage("services", 1)
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 3
            uniformCellWidths: true
            columnSpacing: 4
            visible: root.forecast.length > 0
            Repeater {
                model: root.forecast
                delegate: ColumnLayout {
                    id: slot
                    required property int index
                    required property var modelData
                    objectName: "weatherForecast_" + index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2
                    SidebarDetail {
                        text: slot.modelData.time || "--"
                        horizontalAlignment: Text.AlignHCenter
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 5
                        MaterialSymbol {
                            text: root.conditions(slot.modelData.wCode).icon
                            Accessible.name: root.conditions(slot.modelData.wCode).label
                            iconSize: 22
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: slot.modelData.temp || "--"
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: Appearance.m3colors.m3onSurface
                        }
                    }
                }
            }
        }

        GridLayout {
            id: weatherSkeleton
            Layout.fillWidth: true
            Layout.topMargin: 2
            Layout.bottomMargin: 2
            columns: 3
            uniformCellWidths: true
            columnSpacing: 8
            visible: root.forecast.length === 0 && !root.available && root.panelActive
            property real pulseOpacity: 0.68
            readonly property bool animating: visible && (root.Window.window?.visible === true) && !Appearance.reduceMotion
            SequentialAnimation on pulseOpacity {
                running: weatherSkeleton.animating
                loops: Animation.Infinite
                NumberAnimation { from: 0.4; to: 0.82; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.82; to: 0.4; duration: 900; easing.type: Easing.InOutSine }
            }
            Repeater {
                model: 3
                delegate: Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 10
                    color: Appearance.colors.colLayer1
                    opacity: weatherSkeleton.animating ? weatherSkeleton.pulseOpacity : 0.6
                }
            }
        }

        SidebarDetail {
            visible: root.forecast.length === 0 && (root.available || !root.panelActive)
            text: Translation.tr("Forecast unavailable")
            Layout.leftMargin: 4
        }

        SidebarActionButton {
            objectName: "weatherDetails"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            horizontalPadding: 6
            actionStyle: "row"
            buttonText: Translation.tr("Details") + " · " + (root.expanded ? Translation.tr("Collapse") : Translation.tr("Expand"))
            implicitHeight: Math.max(40, contentItem.implicitHeight + 4)
            onClicked: root.expanded = !root.expanded
            contentItem: RowLayout {
                SidebarDetail {
                    text: Translation.tr("Feels like %1 · Rain %2").arg(root.weather.tempFeelsLike || "--").arg(root.weather.precip || "--")
                }
                MaterialSymbol {
                    text: root.expanded ? "expand_less" : "expand_more"
                    iconSize: 20
                    color: Appearance.colors.colPrimary
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            visible: root.expanded
            spacing: 4
            SidebarDetail {
                text: Translation.tr("Wind %1 · Humidity %2").arg(root.weather.wind || "--").arg(root.weather.humidity || "--")
            }
            SidebarDetail {
                text: Translation.tr("Updated %1").arg(root.weather.lastRefresh || "--")
                font.pixelSize: 12
            }
        }
    }
}
