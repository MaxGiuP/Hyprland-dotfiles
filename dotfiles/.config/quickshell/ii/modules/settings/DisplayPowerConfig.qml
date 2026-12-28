import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material as MaterialStyle
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    forceWidth: true
    baseWidth: 760
    property int currentSubTab: 0
    readonly property var tabs: [
        { name: Translation.tr("Displays"), icon: "desktop_windows" },
        { name: Translation.tr("Colour & night light"), icon: "routine" },
        { name: Translation.tr("Power"), icon: "battery_android_full" }
    ]

    function applySubTab(subTab, sectionId = "") {
        root.currentSubTab = Math.max(0, Math.min(subTab, root.tabs.length - 1))
        root.contentY = 0
    }

    readonly property var profileDisplays: Audio.displayIdentity(HyprlandData.monitors)
    readonly property var currentProfile: Audio.displayProfiles.find(p =>
        JSON.stringify(p.displays) === JSON.stringify(root.profileDisplays))
    property bool includeAudio: false
    function liveRule(mon) {
        return {output: mon.name, position: mon.x + "x" + mon.y, scale: mon.scale,
            transform: mon.transform, mode: mon.width + "x" + mon.height + "@" + Number(mon.refreshRate).toFixed(2)};
    }
    function updateProfile(remove) {
        const profiles = Audio.displayProfiles.filter(p =>
            JSON.stringify(p.displays) !== JSON.stringify(root.profileDisplays));
        if (!remove) profiles.push({displays: root.profileDisplays, rules: HyprlandData.monitors.map(m => root.liveRule(m)),
            output: root.includeAudio ? Audio.sink?.name || "" : ""});
        Config.options.desktopExpansion = Object.assign({}, Config.options.desktopExpansion ?? {}, {displayProfiles: profiles});
    }
    function refreshChoices(mon) {
        const prefix = mon.width + "x" + mon.height + "@";
        const current = Number(mon.refreshRate).toFixed(2);
        const rates = [current];
        for (const mode of mon.availableModes ?? []) {
            if (!mode.startsWith(prefix)) continue;
            const frequency = Number.parseFloat(mode.slice(prefix.length));
            if (frequency > 0 && !rates.includes(frequency.toFixed(2))) rates.push(frequency.toFixed(2));
        }
        return rates.map(value => ({value, text: value + " Hz"}));
    }
    property var monitorDrafts: ({})
    property string monitorApplyMessage: ""
    property bool monitorApplyFailed: false
    property bool monitorApplyPending: false
    property int monitorPreviewSeconds: 0
    property string monitorPreviewOutcome: ""
    property bool monitorPreviewResponded: false
    property var monitorPreviewOutputs: []
    property real layoutPadding: 20
    readonly property var orientationOptions: [
        { text: Translation.tr("Normal"), value: 0 },
        { text: Translation.tr("90°"), value: 1 },
        { text: Translation.tr("180°"), value: 2 },
        { text: Translation.tr("270°"), value: 3 },
        { text: Translation.tr("Flipped"), value: 4 },
        { text: Translation.tr("Flipped 90°"), value: 5 },
        { text: Translation.tr("Flipped 180°"), value: 6 },
        { text: Translation.tr("Flipped 270°"), value: 7 }
    ]
    readonly property real layoutMinX: {
        const monitors = HyprlandData.monitors;
        if (!monitors || monitors.length === 0)
            return 0;
        return Math.min(...monitors.map(mon => root.monitorDraft(mon).x));
    }
    readonly property real layoutMinY: {
        const monitors = HyprlandData.monitors;
        if (!monitors || monitors.length === 0)
            return 0;
        return Math.min(...monitors.map(mon => root.monitorDraft(mon).y));
    }
    readonly property real layoutMaxX: {
        const monitors = HyprlandData.monitors;
        if (!monitors || monitors.length === 0)
            return 1;
        return Math.max(...monitors.map(mon => root.monitorDraft(mon).x + root.draftWidth(mon)));
    }
    readonly property real layoutMaxY: {
        const monitors = HyprlandData.monitors;
        if (!monitors || monitors.length === 0)
            return 1;
        return Math.max(...monitors.map(mon => root.monitorDraft(mon).y + root.draftHeight(mon)));
    }
    readonly property real layoutSpanWidth: Math.max(1, layoutMaxX - layoutMinX)
    readonly property real layoutSpanHeight: Math.max(1, layoutMaxY - layoutMinY)

    function syncMonitorDrafts(reset = false) {
        const nextDrafts = {};
        for (const mon of HyprlandData.monitors) {
            const existing = root.monitorDrafts[mon.name];
            const matchesCurrent = existing && existing.x === mon.x && existing.y === mon.y
                && existing.scale === mon.scale && existing.transform === mon.transform;
            nextDrafts[mon.name] = !reset && existing?.dirty && !matchesCurrent ? existing : {
                x: mon.x,
                y: mon.y,
                scale: mon.scale,
                transform: mon.transform,
                dirty: false
            };
        }
        root.monitorDrafts = nextDrafts;
    }

    function monitorDraft(mon) {
        return root.monitorDrafts[mon.name] ?? {
            x: mon.x,
            y: mon.y,
            scale: mon.scale,
            transform: mon.transform
        };
    }

    function draftWidth(mon) {
        const draft = root.monitorDraft(mon);
        return ((draft.transform % 2 === 1) ? mon.height : mon.width) / draft.scale;
    }

    function draftHeight(mon) {
        const draft = root.monitorDraft(mon);
        return ((draft.transform % 2 === 1) ? mon.width : mon.height) / draft.scale;
    }

    function snapMonitorPosition(mon, x, y, distance) {
        const width = root.draftWidth(mon);
        const height = root.draftHeight(mon);
        let snappedX = Math.round(x / 10) * 10;
        let snappedY = Math.round(y / 10) * 10;
        let nearestX = distance;
        let nearestY = distance;

        for (const other of HyprlandData.monitors) {
            if (other.name === mon.name)
                continue;
            const draft = root.monitorDraft(other);
            const right = draft.x + root.draftWidth(other);
            const bottom = draft.y + root.draftHeight(other);

            // Only align edges of nearby displays. Use logical dimensions so
            // scaled and rotated monitors meet at the same desktop coordinate.
            if (y <= bottom + distance && y + height >= draft.y - distance) {
                for (const edge of [draft.x - width, right, draft.x, right - width]) {
                    const delta = Math.abs(x - edge);
                    if (delta <= nearestX) {
                        snappedX = edge;
                        nearestX = delta;
                    }
                }
            }
            if (x <= right + distance && x + width >= draft.x - distance) {
                for (const edge of [draft.y - height, bottom, draft.y, bottom - height]) {
                    const delta = Math.abs(y - edge);
                    if (delta <= nearestY) {
                        snappedY = edge;
                        nearestY = delta;
                    }
                }
            }
        }
        return { x: Math.round(snappedX), y: Math.round(snappedY) };
    }

    function attachMonitorPosition(mon, x, y) {
        const width = Math.round(root.draftWidth(mon));
        const height = Math.round(root.draftHeight(mon));
        const neighbours = HyprlandData.monitors.filter(other => other.name !== mon.name).map(other => {
            const draft = root.monitorDraft(other);
            return {
                x: draft.x,
                y: draft.y,
                right: draft.x + Math.round(root.draftWidth(other)),
                bottom: draft.y + Math.round(root.draftHeight(other))
            };
        });
        let position = { x: x, y: y };
        let nearest = Infinity;

        // A drop always joins another display, regardless of the magnetic snap
        // distance. Keep the offset along the shared edge where possible; for
        // diagonal drops align the ends so the screens share more than a corner.
        for (const other of neighbours) {
            const alongX = x + width <= other.x ? other.x : x >= other.right ? other.right - width : x;
            const alongY = y + height <= other.y ? other.y : y >= other.bottom ? other.bottom - height : y;
            const candidates = [
                { x: other.x - width, y: alongY },
                { x: other.right, y: alongY },
                { x: alongX, y: other.y - height },
                { x: alongX, y: other.bottom }
            ];
            for (const candidate of candidates) {
                if (neighbours.some(rect => candidate.x < rect.right && candidate.x + width > rect.x
                    && candidate.y < rect.bottom && candidate.y + height > rect.y))
                    continue;
                const distance = (candidate.x - x) ** 2 + (candidate.y - y) ** 2;
                if (distance < nearest) {
                    nearest = distance;
                    position = candidate;
                }
            }
        }
        return position;
    }

    function updateMonitorPosition(mon, x, y, snapDistance = 0) {
        const snapped = root.snapMonitorPosition(mon, x, y, snapDistance);
        const position = root.attachMonitorPosition(mon, snapped.x, snapped.y);
        root.monitorDrafts = Object.assign({}, root.monitorDrafts, {
            [mon.name]: Object.assign({}, root.monitorDraft(mon), {
                x: position.x,
                y: position.y,
                dirty: true
            })
        });
        root.monitorApplyMessage = "";
    }

    function monitorSettings(mon) {
        const draft = root.monitorDraft(mon);
        const refresh = draft.refresh ?? Number(mon.refreshRate || 60).toFixed(2);
        const scale = Number(draft.scale || mon.scale || 1);
        return {
            output: mon.name,
            mode: `${mon.width}x${mon.height}@${refresh}`,
            position: `${Math.round(draft.x)}x${Math.round(draft.y)}`,
            scale: scale,
            transform: draft.transform
        };
    }

    function monitorScaleOptions(mon) {
        const current = root.monitorDraft(mon).scale;
        const scales = [1, 1.2, 1.25, 1.5, 1.6, 1.75, 1.8, 2, 2.5, 3, 4].filter(scale =>
            Number.isInteger(mon.width / scale) && Number.isInteger(mon.height / scale));
        if (!scales.includes(current))
            scales.push(current);
        return scales.sort((a, b) => a - b).map(scale => ({ text: `${Math.round(scale * 100)}%`, value: scale }));
    }

    function previewMonitorSetting(mon, key, value) {
        const draft = root.monitorDraft(mon);
        if (root.monitorApplyPending || draft[key] === value)
            return;
        root.monitorDrafts = Object.assign({}, root.monitorDrafts, {
            [mon.name]: Object.assign({}, draft, { [key]: value, dirty: true })
        });
        root.applyMonitorLayout(mon);
    }

    function applyMonitorLayout(mon) {
        root.applyMonitorLayouts([mon]);
    }

    function applyAllMonitorLayouts() {
        root.applyMonitorLayouts(HyprlandData.monitors);
    }

    function applyMonitorLayouts(monitors) {
        if (root.monitorApplyPending || monitors.length === 0)
            return;
        root.monitorApplyPending = true;
        root.monitorApplyFailed = false;
        root.monitorApplyMessage = Translation.tr("Preparing display preview…");
        root.monitorPreviewSeconds = 0;
        root.monitorPreviewOutcome = "";
        root.monitorPreviewResponded = false;
        root.monitorPreviewOutputs = monitors.map(mon => mon.name);
        monitorApplyProc.command = [
            "systemd-run", "--user", "--quiet", "--wait", "--pipe", "--collect", "--service-type=exec",
            `--setenv=XDG_RUNTIME_DIR=${Quickshell.env("XDG_RUNTIME_DIR")}`,
            `--setenv=HYPRLAND_INSTANCE_SIGNATURE=${Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")}`,
            `--setenv=XDG_CONFIG_HOME=${Quickshell.env("XDG_CONFIG_HOME")}`,
            "python3", `${Directories.scriptPath}/hyprland/monitor-layout.py`.replace(/file:\/\//, ""),
            "--preview", JSON.stringify(monitors.map(mon => root.monitorSettings(mon)))
        ];
        monitorApplyProc.running = true;
    }

    function respondToMonitorPreview(keep) {
        if (!monitorApplyProc.running || root.monitorPreviewSeconds <= 0 || root.monitorPreviewResponded)
            return;
        root.monitorPreviewResponded = true;
        monitorApplyProc.write(keep ? "keep\n" : "revert\n");
    }

    function finishMonitorPreview(success, error = "") {
        root.monitorApplyPending = false;
        root.monitorPreviewSeconds = 0;
        root.monitorApplyFailed = !success;
        if (success) {
            const drafts = Object.assign({}, root.monitorDrafts);
            for (const name of root.monitorPreviewOutputs)
                delete drafts[name];
            root.monitorDrafts = drafts;
            root.monitorApplyMessage = root.monitorPreviewOutcome === "kept"
                ? Translation.tr("Display settings saved")
                : Translation.tr("Previous display settings restored");
        } else {
            root.monitorApplyMessage = Translation.tr("Could not preview or save display settings")
                + (error ? `: ${error}` : "");
        }
        monitorRefreshTimer.restart();
    }

    Process {
        id: monitorApplyProc
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("preview ")) {
                    root.monitorPreviewSeconds = Number(line.slice(8));
                    root.monitorApplyMessage = "";
                } else if (line === "kept" || line === "reverted") {
                    root.monitorPreviewOutcome = line;
                }
            }
        }
        stderr: StdioCollector { id: monitorApplyErrors }
        onExited: (exitCode, exitStatus) => {
            root.finishMonitorPreview(exitCode === 0 && exitStatus === 0 && root.monitorPreviewOutcome !== "",
                monitorApplyErrors.text.trim());
        }
        onRunningChanged: {
            if (!running && root.monitorApplyPending)
                Qt.callLater(() => {
                    if (!monitorApplyProc.running && root.monitorApplyPending)
                        root.finishMonitorPreview(false);
                });
        }
    }

    Dialog {
        id: monitorConfirmDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.max(0, Math.min(420, (parent?.width ?? 436) - 16))
        visible: root.visible && root.monitorPreviewSeconds > 0 && !root.monitorPreviewResponded
        title: Translation.tr("Keep these display changes?")
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        MaterialStyle.Material.theme: Appearance.m3colors.darkmode ? MaterialStyle.Material.Dark : MaterialStyle.Material.Light
        MaterialStyle.Material.accent: Appearance.colors.colPrimary
        MaterialStyle.Material.background: Appearance.m3colors.m3surfaceContainerHigh
        palette.window: Appearance.m3colors.m3surfaceContainerHigh
        palette.windowText: Appearance.m3colors.m3onSurface
        palette.text: Appearance.m3colors.m3onSurface
        palette.button: Appearance.m3colors.m3surfaceContainerHighest
        palette.buttonText: Appearance.m3colors.m3onSurface
        onRejected: root.respondToMonitorPreview(false)
        background: Rectangle {
            radius: Appearance.rounding.normal ?? 16
            color: Appearance.m3colors.m3surfaceContainerHigh
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant
        }

        contentItem: StyledText {
            text: Translation.tr("Restoring previous settings in %1 s.").replace("%1", root.monitorPreviewSeconds)
            color: Appearance.colors.colOnLayer1
            wrapMode: Text.Wrap
        }
        footer: RowLayout {
            spacing: 8
            Item { Layout.fillWidth: true }
            RippleButton {
                implicitHeight: 36
                implicitWidth: revertText.implicitWidth + 24
                buttonRadius: 18
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                onClicked: root.respondToMonitorPreview(false)
                contentItem: StyledText {
                    id: revertText
                    text: Translation.tr("Revert")
                    color: Appearance.colors.colOnLayer2
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
            RippleButton {
                implicitHeight: 36
                implicitWidth: keepText.implicitWidth + 24
                buttonRadius: 18
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                onClicked: root.respondToMonitorPreview(true)
                contentItem: StyledText {
                    id: keepText
                    text: Translation.tr("Keep changes")
                    color: Appearance.colors.colOnPrimary
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }
    }

    Timer {
        id: monitorRefreshTimer
        interval: 250
        onTriggered: HyprlandData.updateMonitors()
    }

    Component.onCompleted: syncMonitorDrafts(true)

    Connections {
        target: HyprlandData
        function onMonitorsChanged() {
            root.syncMonitorDrafts();
        }
    }

    SecondaryTabBar {
        Layout.fillWidth: true
        currentIndex: root.currentSubTab
        onCurrentIndexChanged: {
            root.currentSubTab = currentIndex
            root.contentY = 0
        }

        Repeater {
            model: root.tabs
            delegate: SecondaryTabButton {
                required property var modelData
                buttonIcon: modelData.icon
                buttonText: modelData.name
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 0
        icon: "brightness_6"
        title: Translation.tr("Display")

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Appearance.colors.colSubtext
            text: root.currentProfile
                ? Translation.tr("Automatic profile saved for these displays") + (root.currentProfile.output ? "  ·  " + root.currentProfile.output : "")
                : Translation.tr("Save the live layout and refresh rates to restore them when these displays reconnect.")
        }
        ConfigRow {
            uniform: true
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: root.includeAudio ? "check_circle" : "radio_button_unchecked"
                mainText: Translation.tr("Include current audio output")
                enabled: !!Audio.sink?.name
                onClicked: root.includeAudio = !root.includeAudio
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "save"
                mainText: Translation.tr("Save automatic profile")
                enabled: !root.monitorApplyPending && root.profileDisplays.length > 0
                    && root.profileDisplays.every(d => !!(d[1] || d[2] || d[3]))
                onClicked: root.updateProfile(false)
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                visible: !!root.currentProfile
                materialIcon: "delete"
                mainText: Translation.tr("Remove profile")
                enabled: !root.monitorApplyPending
                onClicked: root.updateProfile(true)
            }
        }

        Rectangle {
            id: layoutCanvas
            Layout.fillWidth: true
            Layout.preferredHeight: 380
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer1
            clip: true

            property real usableWidth: width - root.layoutPadding * 2
            property real usableHeight: height - root.layoutPadding * 2
            property real scaleFactor: Math.min(
                usableWidth / root.layoutSpanWidth,
                usableHeight / root.layoutSpanHeight
            )

            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Appearance.colors.colLayer1 }
                    GradientStop { position: 1.0; color: Appearance.colors.colLayer2 }
                }
            }

            Repeater {
                model: HyprlandData.monitors

                delegate: Rectangle {
                    id: monitorCard
                    required property var modelData
                    property bool dragging: false

                    width: Math.max(90, root.draftWidth(modelData) * layoutCanvas.scaleFactor)
                    height: Math.max(70, root.draftHeight(modelData) * layoutCanvas.scaleFactor)
                    radius: Appearance.rounding.normal
                    color: modelData.focused ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
                    border.width: 2
                    border.color: modelData.focused ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant

                    Binding {
                        target: monitorCard
                        property: "x"
                        when: !monitorCard.dragging
                        restoreMode: Binding.RestoreNone
                        value: root.layoutPadding + (root.monitorDraft(modelData).x - root.layoutMinX) * layoutCanvas.scaleFactor
                    }

                    Binding {
                        target: monitorCard
                        property: "y"
                        when: !monitorCard.dragging
                        restoreMode: Binding.RestoreNone
                        value: root.layoutPadding + (root.monitorDraft(modelData).y - root.layoutMinY) * layoutCanvas.scaleFactor
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 4

                        StyledText {
                            Layout.fillWidth: true
                            color: modelData.focused ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
                            text: modelData.name
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            color: modelData.focused ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
                            font.pixelSize: Appearance.font.pixelSize.small
                            text: `${Math.round(root.draftWidth(modelData))}x${Math.round(root.draftHeight(modelData))}`
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: dragArea
                        anchors.fill: parent
                        enabled: !root.monitorApplyPending
                        preventStealing: true
                        drag.target: monitorCard
                        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property real grabX: 0
                        property real grabY: 0

                        onPressed: mouse => {
                            grabX = mouse.x;
                            grabY = mouse.y;
                            monitorCard.dragging = true;
                        }
                        onCanceled: monitorCard.dragging = false
                        onPositionChanged: mouse => {
                            if (!drag.active)
                                return;
                            const pointer = mapToItem(layoutCanvas, mouse.x, mouse.y);
                            const position = root.snapMonitorPosition(
                                modelData,
                                (pointer.x - grabX - root.layoutPadding) / layoutCanvas.scaleFactor + root.layoutMinX,
                                (pointer.y - grabY - root.layoutPadding) / layoutCanvas.scaleFactor + root.layoutMinY,
                                12 / layoutCanvas.scaleFactor
                            );
                            monitorCard.x = root.layoutPadding + (position.x - root.layoutMinX) * layoutCanvas.scaleFactor;
                            monitorCard.y = root.layoutPadding + (position.y - root.layoutMinY) * layoutCanvas.scaleFactor;
                        }
                        onReleased: {
                            if (drag.active) {
                                root.updateMonitorPosition(
                                    modelData,
                                    ((monitorCard.x - root.layoutPadding) / layoutCanvas.scaleFactor) + root.layoutMinX,
                                    ((monitorCard.y - root.layoutPadding) / layoutCanvas.scaleFactor) + root.layoutMinY,
                                    12 / layoutCanvas.scaleFactor
                                );
                            }
                            // Commit the drop before restoring the position bindings.
                            monitorCard.dragging = false;
                        }
                    }
                }
            }
        }

        ConfigRow {
            uniform: true

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "preview"
                mainText: Translation.tr("Preview all displays")
                enabled: !root.monitorApplyPending && HyprlandData.monitors.length > 0
                onClicked: root.applyAllMonitorLayouts()
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "restart_alt"
                mainText: Translation.tr("Reset from current state")
                enabled: !root.monitorApplyPending
                onClicked: {
                    root.monitorApplyMessage = "";
                    root.syncMonitorDrafts(true);
                    HyprlandData.updateMonitors();
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.monitorApplyMessage.length > 0
            text: root.monitorApplyMessage
            color: root.monitorApplyFailed ? Appearance.colors.colError : Appearance.colors.colSubtext
            wrapMode: Text.Wrap
        }

        StyledText {
            Layout.fillWidth: true
            visible: Brightness.monitors.length === 0
            color: Appearance.colors.colSubtext
            text: Translation.tr("No display brightness controls available")
            wrapMode: Text.Wrap
        }

        Repeater {
            model: Brightness.monitors

            delegate: ColumnLayout {
                id: brightnessRow
                required property var modelData
                readonly property string displayName: modelData.screen?.name || Translation.tr("Display")
                readonly property bool hasScreen: !!modelData.screen
                readonly property bool controlAvailable: hasScreen && modelData.ready
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    Layout.leftMargin: 8
                    color: Appearance.colors.colOnSecondaryContainer
                    text: brightnessRow.displayName
                }

                StyledText {
                    id: brightnessStatus
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                    text: {
                        if (!brightnessRow.hasScreen)
                            return Translation.tr("Brightness control unavailable");
                        if (!brightnessRow.controlAvailable)
                            return Translation.tr("Checking brightness control…");
                        if (brightnessRow.modelData.usesSoftwareDimming)
                            return Translation.tr("Software dimming");
                        return brightnessRow.modelData.isDdc
                            ? Translation.tr("DDC/CI hardware brightness")
                            : Translation.tr("System backlight");
                    }
                }

                StyledSlider {
                    from: 0
                    to: 1
                    value: modelData.brightness ?? 0
                    visible: brightnessRow.controlAvailable
                    enabled: brightnessRow.controlAvailable
                    Accessible.name: Translation.tr("Brightness for %1").replace("%1", brightnessRow.displayName)
                    Accessible.description: brightnessStatus.text
                    configuration: StyledSlider.Configuration.M
                    usePercentTooltip: false
                    tooltipContent: `${Math.round((value ?? 0) * 100)}%`
                    onMoved: modelData.setBrightness(value)
                }
            }
        }

        Repeater {
            model: HyprlandData.monitors

            delegate: ColumnLayout {
                id: displayOptions
                required property var modelData
                readonly property var scales: root.monitorScaleOptions(modelData)
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    Layout.leftMargin: 8
                    color: Appearance.colors.colOnSecondaryContainer
                    text: `${modelData.name} • ${modelData.width}x${modelData.height} @ ${Math.round(modelData.refreshRate)}Hz`
                }

                StyledText {
                    Layout.leftMargin: 8
                    color: Appearance.colors.colSubtext
                    text: `${Translation.tr("Position")}: ${root.monitorDraft(modelData).x}, ${root.monitorDraft(modelData).y} • ${Translation.tr("Scale")}: ${root.monitorDraft(modelData).scale} • ${Translation.tr("Transform")}: ${root.monitorDraft(modelData).transform}`
                }

                StyledComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "speed"
                    Accessible.name: Translation.tr("Refresh rate")
                    enabled: !root.monitorApplyPending && model.length > 1
                    textRole: "text"
                    model: root.refreshChoices(modelData)
                    currentIndex: 0
                    onActivated: index => root.previewMonitorSetting(modelData, "refresh", model[index].value)
                }

                ConfigRow {
                    uniform: true

                    StyledComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "screen_rotation"
                        Accessible.name: Translation.tr("Display rotation")
                        enabled: !root.monitorApplyPending
                        textRole: "text"
                        model: root.orientationOptions
                        currentIndex: Math.max(0, root.orientationOptions.findIndex(option => option.value === root.monitorDraft(modelData).transform))
                        onActivated: index => root.previewMonitorSetting(modelData, "transform", root.orientationOptions[index].value)
                    }

                    StyledComboBox {
                        Layout.fillWidth: true
                        buttonIcon: "zoom_in"
                        Accessible.name: Translation.tr("Display scale")
                        enabled: !root.monitorApplyPending
                        textRole: "text"
                        model: displayOptions.scales
                        currentIndex: displayOptions.scales.findIndex(option => option.value === root.monitorDraft(modelData).scale)
                        onActivated: index => root.previewMonitorSetting(modelData, "scale", displayOptions.scales[index].value)
                    }

                    RippleButtonWithIcon {
                        Layout.fillWidth: true
                        materialIcon: "preview"
                        mainText: Translation.tr("Preview this display")
                        enabled: !root.monitorApplyPending
                        onClicked: root.applyMonitorLayout(modelData)
                    }
                }
            }
        }

        ConfigRow {
            uniform: true
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "brightness_low"
                mainText: Translation.tr("Dim")
                onClicked: Brightness.decreaseBrightness()
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "brightness_high"
                mainText: Translation.tr("Brighten")
                onClicked: Brightness.increaseBrightness()
            }
            RippleButtonWithIcon {
                Layout.fillWidth: true
                materialIcon: "developer_board"
                mainText: Translation.tr("Reload Hyprland")
                onClicked: Quickshell.execDetached(["hyprctl", "reload"])
            }
        }
    }

    ContentSection {
        visible: root.currentSubTab === 1
        icon: "routine"
        title: Translation.tr("Color & Night Light")

        ConfigRow {
            uniform: true
            ConfigSwitch {
                buttonIcon: Hyprsunset.active ? "bedtime" : "routine"
                text: Translation.tr("Night light")
                checked: Hyprsunset.active
                onClicked: Hyprsunset.toggle()
            }
            ConfigSwitch {
                buttonIcon: "schedule"
                text: Translation.tr("Automatic schedule")
                checked: Config.options.light.night.automatic
                onCheckedChanged: Config.options.light.night.automatic = checked
            }
        }

        ConfigSpinBox {
            icon: "thermostat"
            text: Translation.tr("Color temperature")
            value: Config.options.light.night.colorTemperature
            from: 1000
            to: 10000
            stepSize: 100
            onValueChanged: Config.options.light.night.colorTemperature = value
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            readonly property var timeSlots: {
                const slots = []
                for (let h = 0; h < 24; h++) {
                    const hh = h < 10 ? "0" + h : "" + h
                    slots.push(hh + ":00")
                    slots.push(hh + ":30")
                }
                const cur = (Config.options.light.night.from ?? "").trim()
                if (cur.length && slots.indexOf(cur) < 0)
                    slots.unshift(cur)
                return slots
            }
            MaterialSymbol { text: "bedtime"; iconSize: 19; color: Appearance.colors.colOnLayer1 }
            StyledText { Layout.fillWidth: true; text: Translation.tr("Night light start time"); color: Appearance.colors.colOnLayer1 }
            StyledComboBox {
                Layout.preferredWidth: 120
                model: parent.timeSlots
                currentIndex: Math.max(0, parent.timeSlots.indexOf((Config.options.light.night.from ?? "").trim()))
                onActivated: index => Config.options.light.night.from = parent.timeSlots[index]
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            readonly property var timeSlots: {
                const slots = []
                for (let h = 0; h < 24; h++) {
                    const hh = h < 10 ? "0" + h : "" + h
                    slots.push(hh + ":00")
                    slots.push(hh + ":30")
                }
                const cur = (Config.options.light.night.to ?? "").trim()
                if (cur.length && slots.indexOf(cur) < 0)
                    slots.unshift(cur)
                return slots
            }
            MaterialSymbol { text: "wb_sunny"; iconSize: 19; color: Appearance.colors.colOnLayer1 }
            StyledText { Layout.fillWidth: true; text: Translation.tr("Night light end time"); color: Appearance.colors.colOnLayer1 }
            StyledComboBox {
                Layout.preferredWidth: 120
                model: parent.timeSlots
                currentIndex: Math.max(0, parent.timeSlots.indexOf((Config.options.light.night.to ?? "").trim()))
                onActivated: index => Config.options.light.night.to = parent.timeSlots[index]
            }
        }

        ConfigSwitch {
            buttonIcon: "flare"
            text: Translation.tr("Anti-flashbang")
            checked: Config.options.light.antiFlashbang.enable
            onCheckedChanged: Config.options.light.antiFlashbang.enable = checked
        }
    }

    ContentSection {
        visible: root.currentSubTab === 2
        icon: "battery_android_full"
        title: Translation.tr("Power")

        ContentSubsection {
            title: Translation.tr("Power mode")

            ConfigSelectionArray {
                currentValue: PowerProfiles.profile
                onSelected: newValue => PowerProfiles.profile = newValue
                options: [
                    { displayName: Translation.tr("Power saver"), icon: "energy_savings_leaf", value: PowerProfile.PowerSaver },
                    { displayName: Translation.tr("Balanced"), icon: "balance", value: PowerProfile.Balanced },
                    { displayName: Translation.tr("Performance"), icon: "speed", value: PowerProfile.Performance }
                ].filter(option => option.value !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile)
            }

            StyledText {
                visible: PowerProfiles.degradationReason !== PerformanceDegradationReason.None
                Layout.fillWidth: true
                color: Appearance.colors.colError
                text: Translation.tr("Performance is currently limited by the system.")
                wrapMode: Text.Wrap
            }
        }

        ContentSubsection {
            title: Translation.tr("Inactivity, lock & sleep")

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Idle.inhibit ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                text: Idle.inhibit
                    ? Translation.tr("Coffee mode is on: automatic locking is paused and the system stays awake while unlocked.")
                    : (Config.options.lock.autoLock
                        ? (Config.options.lock.sleepWhenLocked
                            ? Translation.tr("Locks after %1 min of inactivity, then sleeps after %2 min locked. Use \"Don't sleep\" on the lock screen to keep it awake while locked.")
                                .arg(IdleLockConfig.lockTimeoutMinutes())
                                .arg(IdleLockConfig.sleepAfterLockedMinutes())
                            : Translation.tr("Locks after %1 min of inactivity. Automatic sleep while locked is off.")
                                .arg(IdleLockConfig.lockTimeoutMinutes()))
                        : (Config.options.lock.sleepWhenLocked
                            ? Translation.tr("Automatic lock is off. Manual locks still sleep after %1 min locked.")
                                .arg(IdleLockConfig.sleepAfterLockedMinutes())
                            : Translation.tr("Automatic lock and automatic sleep while locked are both off.")))
            }

            ConfigSwitch {
                buttonIcon: "coffee"
                text: Translation.tr("Keep awake (coffee mode — stop automatic locking)")
                checked: Idle.inhibit
                onClicked: Idle.toggleInhibit()
            }

            ConfigSwitch {
                buttonIcon: "lock_clock"
                text: Translation.tr("Lock automatically after inactivity")
                checked: Config.options.lock.autoLock
                onClicked: IdleLockConfig.setAutoLockEnabled(!Config.options.lock.autoLock)
            }

            ConfigSpinBox {
                icon: "timer"
                text: Translation.tr("Lock after inactivity (min)")
                enabled: Config.options.lock.autoLock && !Idle.inhibit
                value: IdleLockConfig.lockTimeoutMinutes()
                from: 1
                to: 240
                stepSize: 1
                onValueChanged: IdleLockConfig.setLockTimeout(value)
            }

            ConfigSwitch {
                buttonIcon: "bedtime"
                text: Translation.tr("Go to sleep after being locked")
                checked: Config.options.lock.sleepWhenLocked
                onClicked: IdleLockConfig.setSleepWhenLockedEnabled(!Config.options.lock.sleepWhenLocked)
            }

            ConfigSpinBox {
                icon: "bedtime"
                text: Translation.tr("Sleep after being locked (min)")
                enabled: Config.options.lock.sleepWhenLocked
                value: IdleLockConfig.sleepAfterLockedMinutes()
                from: 1
                to: 240
                stepSize: 5
                onValueChanged: IdleLockConfig.setSleepAfterLockedTimeout(value)
            }

            ConfigSwitch {
                buttonIcon: "desktop_access_disabled"
                text: Translation.tr("Turn off displays while locked")
                checked: Config.options.lock.displayOffWhenLocked
                onClicked: IdleLockConfig.setDisplayOffWhenLockedEnabled(!Config.options.lock.displayOffWhenLocked)
            }

            ConfigSpinBox {
                icon: "monitor"
                text: Translation.tr("Turn off displays after locked (min)")
                enabled: Config.options.lock.displayOffWhenLocked
                value: IdleLockConfig.displayOffLockedMinutes()
                from: 1
                to: 60
                stepSize: 1
                onValueChanged: IdleLockConfig.setDisplayOffLockedTimeout(value)
            }
        }

        StyledText {
            Layout.leftMargin: 8
            color: Appearance.colors.colOnSecondaryContainer
            text: Battery.available
                ? Translation.tr("%1% • %2").arg(Math.round(Battery.percentage * 100)).arg(Battery.isCharging ? Translation.tr("Charging") : Translation.tr("On battery"))
                : Translation.tr("No battery detected")
        }

        StyledText {
            Layout.leftMargin: 8
            color: Appearance.colors.colSubtext
            visible: Battery.available
            text: Battery.health > 0
                ? Translation.tr("Health: %1%").arg(Math.round(Battery.health))
                : ""
        }

        ConfigRow {
            uniform: true
            ConfigSpinBox {
                icon: "warning"
                text: Translation.tr("Low battery")
                value: Config.options.battery.low
                from: 0
                to: 100
                stepSize: 1
                onValueChanged: Config.options.battery.low = value
            }
            ConfigSpinBox {
                icon: "dangerous"
                text: Translation.tr("Critical battery")
                value: Config.options.battery.critical
                from: 0
                to: 100
                stepSize: 1
                onValueChanged: Config.options.battery.critical = value
            }
        }

        ConfigRow {
            uniform: true
            ConfigSpinBox {
                icon: "pause"
                text: Translation.tr("Suspend at")
                value: Config.options.battery.suspend
                from: 0
                to: 100
                stepSize: 1
                onValueChanged: Config.options.battery.suspend = value
            }
            ConfigSpinBox {
                icon: "charger"
                text: Translation.tr("Full battery")
                value: Config.options.battery.full
                from: 0
                to: 101
                stepSize: 1
                onValueChanged: Config.options.battery.full = value
            }
        }

        ConfigSwitch {
            buttonIcon: "bedtime"
            text: Translation.tr("Automatic suspend on low battery")
            checked: Config.options.battery.automaticSuspend
            onCheckedChanged: Config.options.battery.automaticSuspend = checked
        }
    }

}
