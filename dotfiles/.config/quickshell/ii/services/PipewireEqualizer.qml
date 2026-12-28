pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root

    readonly property var bandLabels: ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    readonly property var builtInPresets: ([
        { id: "flat", name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
        { id: "bass_boost", name: "Bass Boost", gains: [5.5, 4.5, 3.0, 1.0, 0.0, 0.0, 0.5, 1.0, 1.5, 1.5] },
        { id: "vocal_lecture", name: "Vocal / Lecture", gains: [-2.5, -1.5, 0.0, 1.5, 3.0, 4.0, 3.5, 2.0, 0.5, -0.5] },
        { id: "clarity_detail", name: "Clarity", gains: [1.0, 0.5, 0.0, -0.5, 0.5, 1.5, 3.0, 4.0, 3.5, 2.5] },
        { id: "gaming", name: "Gaming", gains: [3.5, 2.5, 0.5, -1.0, 0.5, 2.0, 3.5, 4.0, 2.5, 1.0] },
        { id: "late_night", name: "Late Night", gains: [-4.0, -3.0, -1.0, 1.0, 2.0, 2.5, 1.5, 0.0, -1.5, -2.5] }
    ])

    readonly property var eqPrefs: Config.options?.desktopExpansion?.audio?.eq ?? ({})
    readonly property bool enabled: eqPrefs.enabled === true
    readonly property string activePresetId: String(eqPrefs.preset ?? "flat")
    readonly property string lastHardwareSink: String(eqPrefs.lastHardwareSink ?? "")
    readonly property var customPresets: eqPrefs.customPresets ?? ({})
    readonly property var gains: {
        const raw = eqPrefs.gains;
        if (raw && typeof raw.length === "number" && raw.length === 10) {
            const out = [];
            for (let i = 0; i < 10; ++i) {
                const v = Number(raw[i]);
                out.push(Number.isFinite(v) ? Math.max(-12, Math.min(12, Math.round(v * 10) / 10)) : 0);
            }
            return out;
        }
        return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    }
    readonly property var presets: {
        const list = builtInPresets.slice();
        const custom = customPresets;
        if (custom && typeof custom === "object") {
            const keys = Object.keys(custom).sort();
            for (let i = 0; i < keys.length; ++i) {
                const k = keys[i];
                const g = custom[k];
                if (g && typeof g.length === "number" && g.length === 10) {
                    list.push({ id: "custom:" + k, name: k, gains: Array.prototype.slice.call(g, 0, 10), custom: true });
                }
            }
        }
        return list;
    }
    readonly property string activePresetLabel: {
        if (activePresetId === "custom") return "Custom";
        const match = presets.find(p => p.id === activePresetId);
        return match ? match.name : "Custom";
    }
    readonly property real preampDb: {
        let peak = 0;
        for (let i = 0; i < gains.length; ++i) {
            if (gains[i] > peak) peak = gains[i];
        }
        return peak > 0 ? Math.round(-peak * 0.65 * 10) / 10 : 0;
    }

    readonly property string scriptPath: Qt.resolvedUrl("../scripts/desktop_expansion/pipewire_eq.py").toString().replace(/^file:\/\//, "")
    property bool available: true
    property bool active: false
    property bool busy: false
    property string lastError: ""
    property string pendingAction: ""
    property var pendingRequest: null
    property var hardwareSinks: []

    function cloneObj(value) {
        return value && typeof value === "object" && !Array.isArray(value)
            ? JSON.parse(JSON.stringify(value)) : ({});
    }

    function updatePrefs(changes) {
        const expansion = cloneObj(Config.options.desktopExpansion);
        const audio = cloneObj(expansion.audio);
        const eq = cloneObj(audio.eq);
        for (const key in changes) eq[key] = changes[key];
        audio.eq = eq;
        expansion.audio = audio;
        Config.options.desktopExpansion = expansion;
    }

    function runBackend(request) {
        if (worker.running) {
            pendingRequest = request;
            return;
        }
        busy = true;
        lastError = "";
        pendingAction = request.action ?? "";
        worker.command = ["python3", scriptPath, JSON.stringify(request)];
        worker.running = true;
    }

    function load() {
        // Zero idle overhead: do not spawn the filter-chain unless the user explicitly enabled it.
        if (enabled) {
            runBackend({ action: "enable", gains: gains, targetSink: lastHardwareSink });
        }
    }

    function refresh() {
        runBackend({ action: "status" });
    }

    function setEnabled(on) {
        const next = !!on;
        updatePrefs({ enabled: next });
        if (next) {
            runBackend({ action: "enable", gains: gains, targetSink: lastHardwareSink });
        } else {
            debounceTimer.stop();
            runBackend({ action: "disable", targetSink: lastHardwareSink });
        }
    }

    function applyPreset(presetId) {
        const match = presets.find(p => p.id === presetId);
        if (!match) return false;
        const copy = match.gains.slice();
        updatePrefs({ preset: match.id, gains: copy });
        if (enabled) {
            debounceTimer.stop();
            runBackend({ action: "set_bands", gains: copy, targetSink: lastHardwareSink });
        }
        return true;
    }

    function setBandGain(index, value) {
        if (index < 0 || index >= 10) return;
        const clamped = Math.max(-12, Math.min(12, Math.round(Number(value) * 10) / 10));
        const next = gains.slice();
        next[index] = clamped;
        updatePrefs({ preset: "custom", gains: next });
        if (enabled) debounceTimer.restart();
    }

    function resetFlat() {
        applyPreset("flat");
    }

    function saveCustomPreset(name) {
        const clean = String(name ?? "").trim();
        if (!clean || clean.length > 40) return false;
        const custom = cloneObj(customPresets);
        custom[clean] = gains.slice();
        updatePrefs({ customPresets: custom, preset: "custom:" + clean });
        return true;
    }

    function removeCustomPreset(name) {
        const custom = cloneObj(customPresets);
        if (!Object.prototype.hasOwnProperty.call(custom, name)) return false;
        delete custom[name];
        const nextId = activePresetId === "custom:" + name ? "custom" : activePresetId;
        updatePrefs({ customPresets: custom, preset: nextId });
        return true;
    }

    Timer {
        id: debounceTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (root.enabled)
                root.runBackend({ action: "set_bands", gains: root.gains, targetSink: root.lastHardwareSink });
        }
    }

    Process {
        id: worker
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const payload = JSON.parse(text);
                    if (!payload.ok) {
                        root.lastError = payload.error || "Equalizer operation failed";
                        return;
                    }
                    const data = payload.data || {};
                    if (typeof data.available === "boolean") root.available = data.available;
                    if (typeof data.active === "boolean") root.active = data.active;
                    if (Array.isArray(data.hardwareSinks)) root.hardwareSinks = data.hardwareSinks;
                    if (data.targetSink && data.targetSink !== root.lastHardwareSink) {
                        root.updatePrefs({ lastHardwareSink: String(data.targetSink) });
                    }
                } catch (e) {
                    root.lastError = "Unable to parse equalizer status";
                }
            }
        }
        onExited: code => {
            root.busy = false;
            if (code !== 0 && !root.lastError)
                root.lastError = "Equalizer helper exited with code " + code;
            if (root.pendingRequest) {
                const next = root.pendingRequest;
                root.pendingRequest = null;
                Qt.callLater(() => root.runBackend(next));
            }
        }
    }

    IpcHandler {
        target: "pipewireEq"
        function status(): string {
            return JSON.stringify({
                enabled: root.enabled,
                active: root.active,
                available: root.available,
                preset: root.activePresetId,
                presetLabel: root.activePresetLabel,
                gains: root.gains
            });
        }
        function toggle(): void { root.setEnabled(!root.enabled); }
        function preset(name: string): void { root.applyPreset(name); }
        function reset(): void { root.resetFlat(); }
    }
}
