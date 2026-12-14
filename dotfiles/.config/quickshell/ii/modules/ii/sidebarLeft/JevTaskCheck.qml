import QtQuick
import "../../../scripts/desktop_expansion/jev/text.js" as JevText
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Rectangle {
    id: root
    objectName: "jevTaskCheck"
    property string draftText: ""
    readonly property bool matchingResult: Jev.submittedText === draftText && !!Jev.result.nextAction
    visible: Jev.enabled && draftText.trim().length > 0
    implicitHeight: visible ? content.implicitHeight + 20 : 0
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer2
    onVisibleChanged: if (visible) Jev.probe()
    function actionLabel(value) {
        return ({do: Translation.tr("Ready to work on"), schedule: Translation.tr("Schedule for later"), clarify: Translation.tr("Clarify first"), delegate: Translation.tr("Ask or delegate")})[value] ?? value;
    }
    function urgencyLabel(value) {
        return ({routine: Translation.tr("Routine"), soon: Translation.tr("Due soon"), urgent: Translation.tr("Urgent"), unspecified: Translation.tr("Urgency not specified")})[value] ?? value;
    }
    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 10
        spacing: 6
        RowLayout {
            Layout.fillWidth: true
            MaterialSymbol { text: "psychology"; iconSize: 20; color: Appearance.colors.colPrimary }
            StyledText { objectName: "jevTitle"; text: Translation.tr("Jev · task check"); Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap; color: Appearance.colors.colOnLayer1 }
            SidebarActionButton {
                objectName: "jevCheckDraft"
                Layout.maximumWidth: Math.max(70, root.width * 0.45)
                implicitHeight: 40
                buttonText: Jev.busy ? Translation.tr("Checking…") : Translation.tr("Check")
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colBackgroundToggled: Appearance.colors.colPrimary
                colRipple: Appearance.colors.colPrimaryActive
                actionStyle: "filled"; iconName: "psychology"
                enabled: Jev.configured && !Jev.busy && root.draftText.trim().length > 0 && JevText.characterCount(root.draftText) <= 2000
                onClicked: Jev.check(root.draftText)
            }
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colOnLayer2
            text: Jev.configured ? Translation.tr("Check sends only this draft to TypeSafe. Suggestions never change your tasks.") : Translation.tr("Jev needs a local key and the Rust helper. See Settings → Sidebar widgets.")
        }
        StyledText {
            objectName: "jevTaskResult"
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.colors.colOnLayer1
            visible: root.matchingResult && !Jev.busy
            text: visible ? root.actionLabel(Jev.result.nextAction) + " · " + root.urgencyLabel(Jev.result.urgency) + "\n" + Translation.tr("%1% confidence").arg(Math.round(Jev.result.confidence * 100)) + (Jev.result.confidence < 0.7 ? Translation.tr(" · uncertain; review the draft") : Translation.tr(" · suggestion only")) : ""
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Appearance.colors.colPrimary
            visible: Jev.error.length > 0 && Jev.submittedText === root.draftText
            text: Translation.tr(Jev.error)
        }
    }
}
