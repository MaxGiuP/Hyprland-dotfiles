pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root

    readonly property var scenes: [
        { id: "desktop", name: "Desktop", icon: "speaker_group", pattern: /combined|speaker|analog/i },
        { id: "headphones", name: "Headphones", icon: "headphones", pattern: /head|usb|dac/i },
        { id: "tv", name: "TV / HDMI", icon: "tv", pattern: /hdmi|displayport|tv|sony/i }
    ]
    property string lastScene: ""
    property string lastError: ""

    readonly property var appRules: Config.options.desktopExpansion?.audio?.appRules ?? []
    function setRule(match, sink, volume, label) {
        if (!match) return;
        const rules = appRules.filter(r => JSON.stringify(r.match) !== JSON.stringify(match));
        if (sink) rules.push({match, sink, volume, label});
        const top = Object.assign({}, Config.options.desktopExpansion ?? {});
        top.audio = Object.assign({}, top.audio ?? {}, {appRules: rules});
        Config.options.desktopExpansion = top;
    }

    function apply(sceneId) {
        const scene = scenes.find(candidate => candidate.id === sceneId);
        if (!scene) return;
        const device = Audio.selectableOutputDevices.find(candidate => {
            const label = `${candidate?.name ?? ""} ${candidate?.description ?? ""} ${candidate?.nickname ?? ""}`;
            return scene.pattern.test(label);
        });
        if (!device) {
            lastError = `No ${scene.name} output is currently available`;
            return;
        }
        lastError = "";
        lastScene = sceneId;
        Audio.setDefaultSink(device);
    }
}
