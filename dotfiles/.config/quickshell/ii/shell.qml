//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1

import "modules/common"
import "services"
import "panelFamilies"

import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.ii.systemApps

ShellRoot {
    id: root

    // The running shell owns performance holds and the pre-profile snapshot.
    // A standalone Settings process may come and go without resetting either.
    Binding {
        target: DesktopModes
        property: "gameModeActive"
        value: SmartGameMode.active
    }
    IpcHandler {
        target: "desktopMode"
        readonly property string state: JSON.stringify({
            mode: DesktopModes.currentMode, gaming: SmartGameMode.active
        })
        function apply(mode: string): void {
            if (mode === "stopGaming") {
                if (SmartGameMode.active) SmartGameMode.toggle()
            } else DesktopModes.apply(mode)
        }
    }

    // Stuff for every panel family
    ReloadPopup {}
    SoftwareDimmingOverlay {}
    SystemApps {}

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme()
        DesktopEffects.load()
        SmartGameMode.load()
        Hyprsunset.load()
        IdleLockConfig.load()
        FirstRunExperience.load()
        ConflictKiller.load()
        PeripheralSettings.load()
        Cliphist.refresh()
        Wallpapers.load()
        Updates.load()
        PipewireEqualizer.load()
        ScreenRecall.load()
        UsageTracker.load()
    }


    // Panel families
    property list<string> families: ["ii", "waffle"]
    function cyclePanelFamily() {
        const currentIndex = families.indexOf(Config.options.panelFamily)
        const nextIndex = (currentIndex + 1) % families.length
        Config.options.panelFamily = families[nextIndex]
    }

    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        property bool extraCondition: true
        active: Config.ready && Config.options.panelFamily === identifier && extraCondition
    }
    
    PanelFamilyLoader {
        identifier: "ii"
        component: IllogicalImpulseFamily {}
    }

    PanelFamilyLoader {
        identifier: "waffle"
        component: WaffleFamily {}
    }


    // Shortcuts
    IpcHandler {
        target: "panelFamily"

        function cycle(): void {
            root.cyclePanelFamily()
        }
    }

    IpcHandler {
        target: "health"

        function ping(): string { return "ok"; }
    }

    GlobalShortcut {
        name: "panelFamilyCycle"
        description: "Cycles panel family"

        onPressed: root.cyclePanelFamily()
    }
}
