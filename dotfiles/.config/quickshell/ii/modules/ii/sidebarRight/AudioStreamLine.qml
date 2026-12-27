import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root
    objectName: "audioStreamLine"

    property bool isInput: false
    property bool monitoringEnabled: GlobalStates.sidebarRightOpen && root.visible
    readonly property bool muted: root.isInput ? Audio.micMuted : Audio.muted
    readonly property bool streamActive: root.monitoringEnabled && !root.muted
    property list<real> visualizerPoints: []
    property real maxVisualizerValue: 1000
    property int smoothing: 2
    property real peakLevel: 0
    readonly property bool hasSignal: !root.muted && root.peakLevel > 0.015
    property color activeColor: Appearance.colors.colPrimary
    property color idleColor: ColorUtils.transparentize(Appearance.colors.colOnLayer2, 0.72)
    property var cavaCommand: [
        "cava",
        "-p",
        `${FileUtils.trimFileProtocol(Directories.scriptPath)}/cava/${root.isInput ? "raw_input_config.txt" : "raw_output_config.txt"}`
    ]

    implicitHeight: 10
    implicitWidth: 80

    function parseCavaLine(data) {
        const raw = `${data ?? ""}`.trim();
        if (!raw) {
            root.peakLevel = 0;
            return [];
        }
        const parts = raw.split(";");
        const parsed = [];
        let peak = 0;
        const denom = root.maxVisualizerValue > 0 ? root.maxVisualizerValue : 1000;
        for (let i = 0; i < parts.length; ++i) {
            const token = parts[i].trim();
            if (token.length === 0)
                continue;
            const value = Number(token);
            if (!Number.isFinite(value))
                continue;
            const clamped = Math.max(0, Math.min(denom, value));
            parsed.push(clamped);
            const norm = clamped / denom;
            if (norm > peak)
                peak = norm;
        }
        root.peakLevel = peak;
        return parsed;
    }

    Process {
        id: cavaProc
        running: root.streamActive
        command: root.cavaCommand
        onRunningChanged: {
            if (!cavaProc.running) {
                root.peakLevel = 0;
                root.visualizerPoints = [];
            }
        }
        stdout: SplitParser {
            onRead: data => {
                root.visualizerPoints = root.parseCavaLine(data);
            }
        }
    }

    Canvas {
        id: waveCanvas
        objectName: "audioStreamCanvas"
        anchors.fill: parent

        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        Connections {
            target: root
            function onVisualizerPointsChanged() { waveCanvas.requestPaint(); }
            function onHasSignalChanged() { waveCanvas.requestPaint(); }
            function onActiveColorChanged() { waveCanvas.requestPaint(); }
            function onIdleColorChanged() { waveCanvas.requestPaint(); }
        }

        Connections {
            target: Audio
            function onMutedChanged() {
                if (!root.isInput)
                    waveCanvas.requestPaint();
            }
            function onMicMutedChanged() {
                if (root.isInput)
                    waveCanvas.requestPaint();
            }
        }

        onPaint: {
            const w = Number(width);
            const h = Number(height);
            if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0)
                return;

            const ctx = getContext("2d");
            if (!ctx)
                return;

            ctx.clearRect(0, 0, w, h);

            const padY = 1.5;
            const baselineY = h - padY;
            const usableH = Math.max(2, h - padY * 2);

            const pts = root.visualizerPoints;
            const n = pts ? pts.length : 0;

            if (root.muted || !root.hasSignal || n < 2) {
                ctx.beginPath();
                ctx.moveTo(0, baselineY);
                ctx.lineTo(w, baselineY);
                ctx.strokeStyle = root.idleColor;
                ctx.lineWidth = 1.25;
                ctx.lineCap = "round";
                ctx.stroke();
                return;
            }

            const maxVal = root.maxVisualizerValue > 0 ? root.maxVisualizerValue : 1000;
            const smoothWindow = Math.max(0, root.smoothing);
            const coords = [];

            for (let i = 0; i < n; ++i) {
                let sum = 0;
                let count = 0;
                for (let j = -smoothWindow; j <= smoothWindow; ++j) {
                    const idx = Math.max(0, Math.min(n - 1, i + j));
                    sum += pts[idx];
                    count++;
                }
                const norm = Math.max(0, Math.min(1, (sum / count) / maxVal));
                const x = (i * w) / (n - 1);
                const y = baselineY - norm * usableH;
                coords.push({ x: x, y: y });
            }

            const fillGrad = ctx.createLinearGradient(0, padY, 0, baselineY);
            fillGrad.addColorStop(0, Qt.rgba(root.activeColor.r, root.activeColor.g, root.activeColor.b, 0.25));
            fillGrad.addColorStop(1, Qt.rgba(root.activeColor.r, root.activeColor.g, root.activeColor.b, 0.0));

            ctx.beginPath();
            ctx.moveTo(0, baselineY);
            ctx.lineTo(coords[0].x, coords[0].y);
            for (let i = 1; i < coords.length - 1; ++i) {
                const midX = (coords[i].x + coords[i + 1].x) * 0.5;
                const midY = (coords[i].y + coords[i + 1].y) * 0.5;
                ctx.quadraticCurveTo(coords[i].x, coords[i].y, midX, midY);
            }
            const last = coords[coords.length - 1];
            ctx.lineTo(last.x, last.y);
            ctx.lineTo(w, baselineY);
            ctx.closePath();
            ctx.fillStyle = fillGrad;
            ctx.fill();

            ctx.beginPath();
            ctx.moveTo(coords[0].x, coords[0].y);
            for (let i = 1; i < coords.length - 1; ++i) {
                const midX = (coords[i].x + coords[i + 1].x) * 0.5;
                const midY = (coords[i].y + coords[i + 1].y) * 0.5;
                ctx.quadraticCurveTo(coords[i].x, coords[i].y, midX, midY);
            }
            ctx.lineTo(last.x, last.y);
            ctx.strokeStyle = root.activeColor;
            ctx.lineWidth = 1.6;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.stroke();
        }
    }
}
