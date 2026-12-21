import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
ContentSection {
        icon: "tune"
        title: Translation.tr("Shell appearance quick controls")

        ContentSubsection {
            title: Translation.tr("Desktop effects")
            ConfigSelectionArray {
                currentValue: Config.options.appearance.effects.preset
                onSelected: newValue => Config.options.appearance.effects.preset = newValue
                options: [
                    { displayName: Translation.tr("Balanced"), icon: "balance", value: "balanced" },
                    { displayName: Translation.tr("Full glass"), icon: "blur_on", value: "fullGlass" }
                ]
            }
            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: Appearance.m3colors.m3onSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
                text: Translation.tr("Balanced uses lighter blur. Full glass restores richer blur. Both keep animations; Reduce motion remains a separate accessibility preference.")
            }
            StyledText {
                Layout.fillWidth: true
                visible: DesktopEffects.lastError.length > 0
                text: DesktopEffects.lastError
                color: Appearance.m3colors.m3error
                wrapMode: Text.WordWrap
            }
        }

        ConfigRow {
uniform: true

ContentSubsection {
    title: Translation.tr("Bar position")

    ConfigSelectionArray {
        currentValue: (Config.options.bar.bottom ? 1 : 0) | (Config.options.bar.vertical ? 2 : 0)
        onSelected: newValue => {
            Config.options.bar.bottom = (newValue & 1) !== 0
            Config.options.bar.vertical = (newValue & 2) !== 0
        }
        options: [
            { displayName: Translation.tr("Top"), icon: "arrow_upward", value: 0 },
            { displayName: Translation.tr("Left"), icon: "arrow_back", value: 2 },
            { displayName: Translation.tr("Bottom"), icon: "arrow_downward", value: 1 },
            { displayName: Translation.tr("Right"), icon: "arrow_forward", value: 3 }
        ]
    }
}

ContentSubsection {
    title: Translation.tr("Bar style")

    ConfigSelectionArray {
        currentValue: Config.options.bar.cornerStyle
        onSelected: newValue => {
            Config.options.bar.cornerStyle = newValue
        }
        options: [
            { displayName: Translation.tr("Hug"), icon: "line_curve", value: 0 },
            { displayName: Translation.tr("Float"), icon: "page_header", value: 1 },
            { displayName: Translation.tr("Rect"), icon: "toolbar", value: 2 }
        ]
    }
}
        }

        ConfigRow {
uniform: true

ContentSubsection {
    title: Translation.tr("Screen round corner")

    ConfigSelectionArray {
        currentValue: Config.options.appearance.fakeScreenRounding
        onSelected: newValue => {
            Config.options.appearance.fakeScreenRounding = newValue
        }
        options: [
            { displayName: Translation.tr("No"), icon: "close", value: 0 },
            { displayName: Translation.tr("Yes"), icon: "check", value: 1 },
            { displayName: Translation.tr("When not fullscreen"), icon: "fullscreen_exit", value: 2 }
        ]
    }
}

ContentSubsection {
    title: Translation.tr("Bar transparency")

    ConfigSelectionArray {
        currentValue: Config.options.bar.backgroundOpacity
        onSelected: newValue => {
            Config.options.bar.backgroundOpacity = newValue
        }
        options: [
            { displayName: Translation.tr("Off"), icon: "rectangle", value: 0 },
            { displayName: Translation.tr("Half"), icon: "opacity", value: 1 },
            { displayName: Translation.tr("Full"), icon: "gradient", value: 2 }
        ]
    }
}
        }
}
