import QtQuick
import Quickshell
import qs.modules.common

// Papirus app artwork, independent of tinting; fall back to the system theme
// for absolute desktop-entry icons and apps not shipped by Papirus.
Item {
    id: root
    property string iconName: ""
    implicitWidth: 36
    implicitHeight: 36
    Image {
        id: papirus
        anchors.fill: parent
        source: root.iconName && !root.iconName.startsWith("/")
            ? "file:///usr/share/icons/" + (Appearance.m3colors.darkmode ? "Papirus-Dark" : "Papirus")
                + "/48x48/apps/" + root.iconName + ".svg" : ""
        sourceSize.width: 48
        sourceSize.height: 48
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready
    }
    Image {
        anchors.fill: parent
        visible: papirus.status !== Image.Ready
        source: visible ? Quickshell.iconPath(root.iconName, "application-x-executable") : ""
        sourceSize.width: 48
        sourceSize.height: 48
        fillMode: Image.PreserveAspectFit
    }
}
