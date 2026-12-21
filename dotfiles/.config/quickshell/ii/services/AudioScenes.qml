pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root
    readonly property var legacyScenes: [
        { id: "desktop", name: Translation.tr("Desktop"), icon: "speaker_group", pattern: /combined|speaker|analog/i },
        { id: "headphones", name: Translation.tr("Headphones"), icon: "headphones", pattern: /head|usb|dac/i },
        { id: "tv", name: Translation.tr("TV / HDMI"), icon: "tv", pattern: /hdmi|displayport|tv|sony/i }
    ]
    readonly property var savedScenes: Config.options.desktopExpansion?.audio?.scenes ?? []
    readonly property var scenes: legacyScenes.map(legacy => savedScenes.find(s => s.id === legacy.id) ?? legacy).concat(savedScenes.filter(s => !legacyScenes.some(l => l.id === s.id)))
    property string lastScene: ""
    property string lastError: ""
    property string pendingScene: ""
    property int requestSerial: 0
    property var pendingRequests: ({})
    readonly property var appRules: Config.options.desktopExpansion?.audio?.appRules ?? []
    function setRule(match, sink, volume, label) {
        if (!match) return;
        const rules = appRules.filter(r => JSON.stringify(r.match) !== JSON.stringify(match));
        if (sink) rules.push({match, sink, volume, label});
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.audio = Object.assign({}, top.audio ?? {}, {appRules: rules});
        Config.options.desktopExpansion = top;
    }
    function save(scene) {
        if (!scene.id || !scene.name || !scene.output) { lastError = Translation.tr("A scene requires a name and an output"); return false; }
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.audio = Object.assign({}, top.audio ?? {});
        top.audio.scenes = savedScenes.filter(s => s.id !== scene.id).concat([JSON.parse(JSON.stringify(scene))]);
        Config.options.desktopExpansion = top;
        lastError = ""; return true;
    }
    function remove(id) {
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.audio = Object.assign({}, top.audio ?? {});
        top.audio.scenes = savedScenes.filter(s => s.id !== id);
        Config.options.desktopExpansion = top;
    }
    function apply(sceneId) {
        const scene = scenes.find(s => s.id === sceneId);
        if (!scene) { lastError = Translation.tr("Scene not found"); return; }
        const requestId = `audio-scene-${++requestSerial}`;
        pendingRequests = Object.assign({}, pendingRequests, {[requestId]: sceneId});
        pendingScene = sceneId; lastError = "";
        AudioRouting.applyScene(scene, requestId);
    }
    Connections {
        target: AudioRouting
        function onCompleted(action, success, requestId) {
            if (action !== "scene" || !Object.prototype.hasOwnProperty.call(root.pendingRequests, requestId)) return;
            const sceneId = root.pendingRequests[requestId];
            const remaining = Object.assign({}, root.pendingRequests);
            delete remaining[requestId];
            root.pendingRequests = remaining;
            if (success) { root.lastScene = sceneId; root.lastError = ""; }
            else root.lastError = AudioRouting.lastError;
            const keys = Object.keys(remaining);
            root.pendingScene = keys.length ? remaining[keys[keys.length - 1]] : "";
        }
    }
}
