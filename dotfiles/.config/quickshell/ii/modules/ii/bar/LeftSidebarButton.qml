import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root

    property bool showPing: false
    property string preferredScreen: ""

    property bool aiChatEnabled: (Config.options?.policies?.ai ?? 1) !== 0
    property bool translatorEnabled: Config.options?.sidebar?.translator?.enable ?? false
    visible: aiChatEnabled || translatorEnabled

    property real buttonPadding: 5
    implicitWidth: distroIcon.width + buttonPadding * 2
    implicitHeight: distroIcon.height + buttonPadding * 2
    buttonRadius: Appearance.rounding.full
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active
    colBackgroundToggled: Appearance.colors.colSecondaryContainer
    colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
    colRippleToggled: Appearance.colors.colSecondaryContainerActive
    toggled: GlobalStates.sidebarLeftOpen && GlobalStates.sidebarLeftScreen === preferredScreen

    onPressed: {
        GlobalStates.toggleSidebarLeft(preferredScreen);
    }
    altAction: () => QuickAgent.triggerVoiceCommand()

    Connections {
        target: QuickAgent
        function _refreshPing() {
            const active = QuickAgent.running || QuickAgent.voiceListening || QuickAgent.liveVoiceActive || QuickAgent.speaking;
            root.showPing = GlobalStates.sidebarLeftOpen ? active : (QuickAgent.unreadDone || active);
        }
        function onUnreadDoneChanged() { _refreshPing(); }
        function onRunningChanged() { _refreshPing(); }
        function onVoiceListeningChanged() { _refreshPing(); }
        function onLiveVoiceActiveChanged() { _refreshPing(); }
        function onSpeakingChanged() { _refreshPing(); }
    }

    Connections {
        target: GlobalStates
        function onSidebarLeftOpenChanged() {
            const active = QuickAgent.running || QuickAgent.voiceListening || QuickAgent.liveVoiceActive || QuickAgent.speaking;
            root.showPing = GlobalStates.sidebarLeftOpen ? active : (QuickAgent.unreadDone || active);
        }
    }

    CustomIcon {
        id: distroIcon
        anchors.centerIn: parent
        width: 19.5
        height: 19.5
        source: Config.options.bar.topLeftIcon == 'distro' ? SystemInfo.distroIcon : `${Config.options.bar.topLeftIcon}-symbolic`
        colorize: true
        color: Appearance.colors.colOnLayer0

        Rectangle {
            opacity: root.showPing ? 1 : 0
            visible: opacity > 0
            anchors {
                bottom: parent.bottom
                right: parent.right
                bottomMargin: -2
                rightMargin: -2
            }
            implicitWidth: 8
            implicitHeight: 8
            radius: Appearance.rounding.full
            color: Appearance.colors.colTertiary

            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }
}
