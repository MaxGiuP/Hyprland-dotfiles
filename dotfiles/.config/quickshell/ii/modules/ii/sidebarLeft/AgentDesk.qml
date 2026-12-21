import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

FocusScope {
    id: root
    required property var scopeRoot
    focus: true

    property string selectedProvider: "hermes"
    readonly property var selectedInfo: discovery.providers.find(p => p.id === selectedProvider) ?? ({})
    readonly property var sessions: discovery.sessions.map(agent => {
        const window = agent.kind === "child" ? null : HyprlandData.windowList.find(w => (agent.ancestors ?? [agent.pid]).indexOf(Number(w.pid)) !== -1);
        return Object.assign({}, agent, {address: window?.address ?? "", workspace: window?.workspace ?? {}});
    })
    readonly property int workingCount: sessions.filter(s => s.status === "working").length
    readonly property int waitingCount: sessions.filter(s => s.status === "waiting").length
    AgentDeskDiscovery { id: discovery; active: root.visible && (root.scopeRoot?.visible ?? false) }
    function isWorking(session) { return session.status === "working"; }
    function cleanTitle(session) { return Translation.tr(session.provider) + (session.kind === "child" ? " · " + Translation.tr("Delegated child") : " · PID " + session.pid); }
    function statusText(session) {
        if (session.status === "working") return Translation.tr("Working");
        if (session.status === "waiting") return Translation.tr("Waiting");
        if (session.status === "recent") return Translation.tr("Recent activity · unconfirmed");
        return Translation.tr("Running · activity unknown");
    }
    function focusActiveItem() {
        if (sessionList.count > 0)
            sessionList.currentIndex = 0;
        else
            newSessionButton.forceActiveFocus();
    }

    function focusSession(session) {
        const address = `${session?.address ?? ""}`;
        if (!/^0x[0-9a-f]+$/i.test(address))
            return;
        Quickshell.execDetached([
            "hyprctl", "dispatch",
            `hl.dsp.focus({ window = "address:${address}" })`
        ]);
        if (!(scopeRoot?.pin ?? false))
            GlobalStates.closeSidebarLeft();
    }

    function launchAgent(resume) {
        if (!selectedInfo.installed || (resume && !selectedInfo.resume)) return;
        discovery.launch(selectedProvider, resume);
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                implicitWidth: 44
                implicitHeight: 44
                radius: Appearance.rounding.small
                color: Appearance.colors.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "robot_2"
                    iconSize: 25
                    color: Appearance.colors.colOnPrimaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    text: Translation.tr("Agent desk")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    text: Translation.tr("Local agents and delegated work")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StatusCard {
                Layout.fillWidth: true
                icon: "progress_activity"
                label: Translation.tr("Working")
                value: root.workingCount
                accent: Appearance.colors.colPrimary
            }
            StatusCard {
                Layout.fillWidth: true
                icon: "task_alt"
                label: Translation.tr("Waiting")
                value: root.waitingCount
                accent: Appearance.colors.colSecondary
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Sessions")
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.DemiBold
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                text: `${root.sessions.length}`
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }

        ListView {
            id: sessionList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            model: ScriptModel { values: root.sessions }

            delegate: RippleButton {
                id: sessionButton
                objectName: "agentSession_" + modelData.id
                opacity: 1
                required property var modelData
                width: ListView.view.width
                implicitHeight: 92
                buttonRadius: Appearance.rounding.small
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.focusSession(modelData)
                enabled: /^0x[0-9a-f]+$/i.test(modelData.address)

                contentItem: RowLayout {
                    spacing: 10

                    Rectangle {
                        implicitWidth: 38
                        implicitHeight: 38
                        radius: Appearance.rounding.full
                        color: ColorUtils.transparentize(
                            root.isWorking(sessionButton.modelData)
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colSecondary,
                            0.82
                        )

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.isWorking(sessionButton.modelData)
                                ? "progress_activity"
                                : "terminal"
                            iconSize: 20
                            color: root.isWorking(sessionButton.modelData)
                                ? Appearance.colors.colPrimary
                                : Appearance.colors.colSecondary
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            text: root.cleanTitle(sessionButton.modelData)
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                            color: Appearance.colors.colOnLayer2
                        }

                        ColumnLayout {
                            spacing: 2
                            MaterialSymbol {
                                text: "space_dashboard"
                                iconSize: 14
                                color: Appearance.m3colors.m3onSurfaceVariant
                            }
                            StyledText {
                                text: sessionButton.modelData.address ? Translation.tr("Workspace %1").arg(sessionButton.modelData?.workspace?.id ?? "–") : Translation.tr("Background · no window")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.m3colors.m3onSurfaceVariant
                            }
                            Rectangle {
                                implicitWidth: 4
                                implicitHeight: 4
                                radius: 2
                                color: Appearance.m3colors.m3onSurfaceVariant
                            }
                            StyledText {
                                text: root.statusText(sessionButton.modelData)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Medium
                                color: root.isWorking(sessionButton.modelData)
                                    ? Appearance.colors.colPrimary
                                    : Appearance.colors.colSecondary
                            }
                        }
                    }

                    MaterialSymbol {
                        text: "arrow_outward"
                        iconSize: 17
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
            }

            add: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 }
            }

            displaced: Transition {
                NumberAnimation { properties: "x,y"; duration: 180; easing.type: Easing.OutCubic }
            }
        }

        ColumnLayout {
            visible: root.sessions.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.alignment: Qt.AlignCenter
            spacing: 8

            MaterialSymbol {
                Layout.alignment: Qt.AlignHCenter
                text: "smart_toy"
                iconSize: 46
                color: Appearance.m3colors.m3onSurfaceVariant
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Translation.tr("No agents detected")
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colOnLayer1
            }
            StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: 250
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Translation.tr("Recognized agents appear automatically. Custom agents can register.")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.m3colors.m3onSurfaceVariant
            }
        }

        StyledText { Layout.fillWidth: true; visible: discovery.error.length > 0; text: Translation.tr(discovery.error); wrapMode: Text.Wrap; color: Appearance.colors.colOnLayer1 }
        Flow {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: discovery.providers
                delegate: RippleButton {
                    required property var modelData
                    implicitWidth: 84; implicitHeight: 32
                    colBackground: root.selectedProvider === modelData.id ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                    onClicked: root.selectedProvider = modelData.id
                    contentItem: StyledText { text: Translation.tr(modelData.id); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: root.selectedProvider === modelData.id ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2 }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            RippleButton {
                id: newSessionButton
                objectName: "agentNewSession"
                opacity: 1
                Layout.fillWidth: true
                buttonText: Translation.tr("New session")
                implicitHeight: 40
                colBackground: Appearance.colors.colLayer2
                contentItem: RowLayout {
                    spacing: 8
                    MaterialSymbol { text: "add"; iconSize: 20; color: Appearance.m3colors.m3onSurfaceVariant }
                    StyledText { text: Translation.tr("New session"); color: Appearance.m3colors.m3onSurface; Layout.fillWidth: true }
                }
                enabled: root.selectedInfo.installed === true
                onClicked: root.launchAgent(false)
            }
            RippleButton {
                objectName: "agentResumeSession"
                opacity: 1
                Layout.fillWidth: true
                buttonText: Translation.tr("Resume")
                implicitHeight: 40
                colBackground: Appearance.colors.colLayer2
                contentItem: RowLayout {
                    spacing: 8
                    MaterialSymbol { text: "history"; iconSize: 20; color: Appearance.m3colors.m3onSurfaceVariant }
                    StyledText { text: Translation.tr("Resume"); color: Appearance.m3colors.m3onSurface; Layout.fillWidth: true }
                }
                enabled: root.selectedInfo.installed === true && root.selectedInfo.resume === true
                onClicked: root.launchAgent(true)
            }
        }
    }

    component StatusCard: Rectangle {
        required property string icon
        required property string label
        required property int value
        required property color accent
        implicitHeight: 62
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer2

        RowLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            MaterialSymbol {
                text: parent.parent.icon
                iconSize: 20
                color: parent.parent.accent
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    text: `${parent.parent.parent.value}`
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                }
                StyledText {
                    text: parent.parent.parent.label
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.m3colors.m3onSurfaceVariant
                }
            }
        }
    }
}
