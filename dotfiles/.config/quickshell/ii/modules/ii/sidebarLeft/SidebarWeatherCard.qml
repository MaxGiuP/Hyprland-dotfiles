import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root

    property bool panelActive: false
    readonly property var weather: Weather.data ?? ({
    })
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
    color: Appearance.colors.colLayer2
    radius: Appearance.rounding.normal
    implicitHeight: content.implicitHeight + 24

    ColumnLayout {
        id: content

        spacing: 6

        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }

        RowLayout {
            Layout.fillWidth: true

            Image {
                objectName: "weatherIllustration"
                Layout.preferredWidth: 80
                Layout.preferredHeight: 62
                source: "assets/weather-" + root.illustration(root.weather.wCode, root.weather.isDay === false || root.weather.isDay === 0) + ".svg"
                sourceSize: Qt.size(160, 124)
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                Accessible.name: root.conditions(root.weather.wCode).label
            }

            StyledText {
                Layout.fillWidth: true
                text: root.weather.city || Weather.city || Translation.tr("Weather")
                elide: Text.ElideRight
                color: Appearance.m3colors.m3onSurface
                font.bold: true
            }

            SidebarActionButton {



                implicitHeight: 40



                actionStyle: "text"; iconName: "settings"; objectName: "weatherSettings"
                buttonText: Translation.tr("Settings")
                onClicked: GlobalStates.openSettingsPage("services", 1)
            }

        }

        RowLayout {
            StyledText {
                objectName: "weatherTemperature"
                text: root.weather.temp || "--"
                font.pixelSize: 28
                color: Appearance.m3colors.m3onSurface
            }

            StyledText {
                text: root.available ? root.conditions(root.weather.wCode).label : Translation.tr("Weather unavailable")
                color: Appearance.m3colors.m3onSurfaceVariant
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }

        }

        StyledText {
            text: Translation.tr("Feels like %1 · Rain %2").arg(root.weather.tempFeelsLike || "--").arg(root.weather.precip || "--")
            color: Appearance.m3colors.m3onSurfaceVariant
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }

        StyledText {
            text: Translation.tr("Wind %1 · Humidity %2").arg(root.weather.wind || "--").arg(root.weather.humidity || "--")
            color: Appearance.m3colors.m3onSurfaceVariant
            Layout.fillWidth: true
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true

            Repeater {
                model: root.forecast

                delegate: ColumnLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: modelData.time || "--"
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.conditions(modelData.wCode).icon
                        iconSize: 20
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: modelData.temp || "--"
                        color: Appearance.m3colors.m3onSurface
                    }

                }

            }

        }

        StyledText {
            visible: root.forecast.length === 0
            text: Translation.tr("Forecast unavailable")
            color: Appearance.m3colors.m3onSurfaceVariant
        }

        StyledText {
            text: Translation.tr("Updated %1 · existing weather service").arg(root.weather.lastRefresh || "--")
            color: Appearance.m3colors.m3onSurfaceVariant
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: 11
        }

        SidebarActionButton {



            implicitHeight: 40



            actionStyle: "text"; iconName: "refresh"; buttonText: Translation.tr("Refresh weather")
            enabled: root.panelActive
            onClicked: Weather.getData()
        }

    }

}
