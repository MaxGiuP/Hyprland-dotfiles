import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ToolTip {
    id: root
    property bool extraVisibleCondition: true
    property bool alternativeVisibleCondition: false

    // Layout-owned help (for example ConfigSpinBox) needs real hover tracking;
    // a missing Control.hovered property must not make its tooltip always visible.
    readonly property bool ownerHovered: parent?.hovered ?? parent?.containsMouse ?? (ownerHover?.hovered ?? false)
    readonly property bool internalVisibleCondition: (extraVisibleCondition && ownerHovered) || alternativeVisibleCondition

    HoverHandler {
        id: ownerHover
        parent: root.parent
        enabled: root.parent?.hovered === undefined && root.parent?.containsMouse === undefined
    }
    verticalPadding: 5
    horizontalPadding: 10
    background: null
    font {
        family: Appearance.font.family.main
        variableAxes: Appearance.disableVariableFonts ? ({}) : Appearance.font.variableAxes.main
        pixelSize: Appearance?.font.pixelSize.smaller ?? 14
        hintingPreference: Font.PreferNoHinting // Prevent shaky text
    }

    delay: 0
    visible: internalVisibleCondition
    
    contentItem: StyledToolTipContent {
        id: contentItem
        font: root.font
        text: root.text
        shown: root.internalVisibleCondition
        horizontalPadding: root.horizontalPadding
        verticalPadding: root.verticalPadding
    }
}
