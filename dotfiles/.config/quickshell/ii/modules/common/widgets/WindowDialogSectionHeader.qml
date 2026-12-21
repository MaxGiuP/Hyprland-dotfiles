import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

StyledText {
    text: Translation.tr("Section")
    font {
        family: Appearance.font.family.title
        pixelSize: Appearance.font.pixelSize.large
        variableAxes: Appearance.disableVariableFonts ? ({}) : Appearance.font.variableAxes.title
    }
}
