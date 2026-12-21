import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.sidebarLeft
import qs.modules.ii.sidebarRight.pomodoro
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.services

// Small shell utilities exposed as real windows. They share the same services
// as their sidebar versions, so an active timer remains identical everywhere.
Scope {
    id: root

    function showWindow(window) {
        window.visible = true;
        window.raise();
        window.requestActivate();
    }

    function showCalculator() {
        calculatorWindow.prepareContent();
        root.showWindow(calculatorWindow);
        Qt.callLater(() => calculatorLoader.item?.focusContent());
    }

    function showTimers() {
        root.showWindow(timersWindow);
        Qt.callLater(() => timersLoader.item?.focusContent());
    }

    function showDashboard(tab = 0) {
        dashboardWindow.pendingTab = Math.max(0, Math.min(4, Number(tab) || 0));
        root.showWindow(dashboardWindow);
        Qt.callLater(() => {
            if (dashboardLoader.item)
                dashboardLoader.item.currentTab = dashboardWindow.pendingTab;
        });
    }

    component UtilityWindow: ApplicationWindow {
        visible: false
        color: Appearance.colors.colLayer0
        flags: Qt.Dialog | Qt.WindowTitleHint | Qt.WindowCloseButtonHint | Qt.WindowMinimizeButtonHint

        onClosing: event => {
            event.accepted = false;
            visible = false;
        }

        Shortcut {
            sequence: "Escape"
            context: Qt.WindowShortcut
            onActivated: parent.visible = false
        }
    }

    UtilityWindow {
        id: calculatorWindow
        title: Translation.tr("Quickshell Calculator")
        width: 520
        height: 760
        minimumWidth: 440
        minimumHeight: 620
        property bool contentReady: false
        property var calculatorState: null

        function prepareContent() {
            calculatorReleaseTimer.stop();
            calculatorWindow.contentReady = true;
        }

        function saveContentState() {
            const content = calculatorLoader.item;
            if (!content)
                return;
            calculatorWindow.calculatorState = content.calculatorItem.snapshot();
        }

        onVisibleChanged: {
            if (visible)
                calculatorWindow.prepareContent();
            else if (calculatorWindow.contentReady)
                calculatorReleaseTimer.restart();
        }

        Timer {
            id: calculatorReleaseTimer
            interval: 5000
            repeat: false
            onTriggered: {
                if (calculatorWindow.visible)
                    return;
                calculatorWindow.saveContentState();
                calculatorWindow.contentReady = false;
            }
        }

        Loader {
            id: calculatorLoader
            anchors.fill: parent
            active: calculatorWindow.contentReady
            onLoaded: {
                item.calculatorItem.restore(calculatorWindow.calculatorState);
                if (calculatorWindow.visible)
                    item.focusContent();
            }

            sourceComponent: Rectangle {
                anchors.fill: parent
                color: Appearance.colors.colLayer0
                property alias calculatorItem: calculator

                function focusContent() {
                    calculator.forceActiveFocus();
                }

                Calculator {
                    id: calculator
                    anchors.fill: parent
                }
            }
        }
    }

    UtilityWindow {
        id: dashboardWindow
        title: Translation.tr("Quickshell System Dashboard")
        width: 980
        height: 760
        minimumWidth: 760
        minimumHeight: 580
        property int pendingTab: 0

        Loader {
            id: dashboardLoader
            anchors.fill: parent
            anchors.margins: 12
            active: dashboardWindow.visible
            onLoaded: item.currentTab = dashboardWindow.pendingTab

            sourceComponent: SystemDashboard {}
        }
    }

    UtilityWindow {
        id: timersWindow
        title: Translation.tr("Quickshell Timers")
        width: 620
        height: 560
        minimumWidth: 500
        minimumHeight: 440

        Loader {
            id: timersLoader
            anchors.fill: parent
            active: timersWindow.visible

            sourceComponent: Rectangle {
                anchors.fill: parent
                anchors.margins: 10
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer1

                function focusContent() {
                    timers.forceActiveFocus();
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true

                        MaterialSymbol {
                            text: "timer"
                            iconSize: Appearance.font.pixelSize.huge
                            color: Appearance.colors.colPrimary
                        }

                        StyledText {
                            text: Translation.tr("Timers")
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer1
                        }

                        Item { Layout.fillWidth: true }

                        StyledText {
                            text: Translation.tr("Space: start/pause   R: reset   L: lap")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }

                    PomodoroWidget {
                        id: timers
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        focus: true
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "systemApps"

        function calculator(): void { root.showCalculator(); }
        function timers(): void { root.showTimers(); }
        function dashboard(): void { root.showDashboard(0); }
        function modes(): void { root.showDashboard(1); }
        function workspaces(): void { root.showDashboard(2); }
        function privacy(): void { root.showDashboard(3); }
        function widgets(): void { root.showDashboard(4); }
        function closeCalculator(): void { calculatorWindow.visible = false; }
        function closeTimers(): void { timersWindow.visible = false; }
        function closeDashboard(): void { dashboardWindow.visible = false; }
    }
}
