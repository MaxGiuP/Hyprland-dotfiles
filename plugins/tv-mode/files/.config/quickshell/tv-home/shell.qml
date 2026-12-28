//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

ApplicationWindow {
    id: root
    readonly property bool testing: Quickshell.env("TV_HOME_TEST") === "1"
    property var state: ({ active: false, home: true, selected: 0, apps: [] })
    property string connectionError: "Connecting to TV Home…"
    property date now: new Date()
    readonly property var apps: state.apps || []
    readonly property int selected: state.selected || 0
    readonly property var current: apps[selected] || ({ name: "Welcome home", description: "Your entertainment, in one place.", category: "TV HOME", symbol: "◎", color: "#85ddc9" })
    readonly property string socketPath: Quickshell.env("XDG_RUNTIME_DIR") + (testing ? "/tv-home-test/" : "/tv-home/") + "control.sock"

    title: testing ? "TV Home Test" : "TV Home"
    width: 1280
    height: 720
    minimumWidth: 800
    minimumHeight: 450
    visible: state.active === true && watch.connected
    color: "#101918"
    onClosing: event => { event.accepted = false; request("stop"); }

    function request(method, extra) {
        if (!control.connected) { connectionError = "Reconnecting to TV Home…"; return; }
        const message = Object.assign({ method: method }, extra || {});
        control.write(JSON.stringify(message) + "\n");
        control.flush();
    }
    function receive(data) {
        try {
            const reply = JSON.parse(data);
            if (reply.state) state = reply.state;
            connectionError = reply.ok ? "" : (reply.error || "Please try again.");
        } catch (e) { connectionError = "Could not read TV Home status."; }
    }
    function choose(index) { if (selected !== index) request("select", { index: index }); }

    Socket {
        id: watch
        path: root.socketPath
        parser: SplitParser { onRead: data => root.receive(data) }
        onConnectedChanged: {
            if (connected) { write('{"method":"watch"}\n'); flush(); }
            else root.connectionError = "Reconnecting to TV Home…";
        }
    }
    Socket {
        id: control
        path: root.socketPath
        parser: SplitParser { onRead: data => root.receive(data) }
    }
    Timer {
        interval: 1000; repeat: true; running: true; triggeredOnStart: true
        onTriggered: {
            if (!watch.connected) watch.connected = true;
            if (!control.connected) control.connected = true;
        }
    }
    Timer { interval: 1000; repeat: true; running: root.visible; onTriggered: root.now = new Date() }

    IpcHandler {
        target: "tvHome"
        function info(): string { return JSON.stringify({ selected: root.selected, visible: root.visible, connected: watch.connected }); }
        function screenshot(path: string): void {
            if (root.testing) scene.grabToImage(result => result.saveToFile(path));
        }
    }

    Item {
        id: scene
        width: 1920; height: 1080
        anchors.centerIn: parent
        scale: Math.min(root.width / width, root.height / height)
        focus: true
        Keys.onPressed: event => {
            let key = "";
            if (event.key === Qt.Key_Left) key = "left";
            if (event.key === Qt.Key_Right) key = "right";
            if (event.key === Qt.Key_Up) key = "up";
            if (event.key === Qt.Key_Down) key = "down";
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) key = "enter";
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) key = "back";
            if (event.key === Qt.Key_Home) { root.request("home"); event.accepted = true; return; }
            if (key) { root.request("key", { key: key }); event.accepted = true; }
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#1b302e" }
                GradientStop { position: 0.62; color: "#101b1c" }
                GradientStop { position: 1; color: "#0b1215" }
            }
        }
        Rectangle {
            x: 1120; y: -350; width: 1050; height: 1050; radius: 525
            color: root.current.color; opacity: 0.035
            Behavior on color { ColorAnimation { duration: 300 } }
        }
        Rectangle { x: 1310; y: -180; width: 720; height: 720; radius: 360; color: "transparent"; border.width: 1; border.color: "#20ffffff" }
        Rectangle { x: 1400; y: -90; width: 540; height: 540; radius: 270; color: "transparent"; border.width: 1; border.color: "#10ffffff" }

        Row {
            x: 120; y: 77; spacing: 14
            Rectangle {
                width: 42; height: 32; radius: 8; color: "transparent"; border.width: 2; border.color: "#a4e6d6"
                Text { anchors.centerIn: parent; text: "•"; font.pixelSize: 28; color: "#a4e6d6" }
            }
            Text { text: "TV HOME"; color: "#eff6ef"; font.pixelSize: 23; font.weight: Font.DemiBold; font.letterSpacing: 4 }
        }
        Row {
            x: 970; y: 65; spacing: 16
            HomeButton { text: "Resume"; visible: !!root.state.currentApp; onClicked: root.request("resume") }
            HomeButton { text: "Phone remote"; onClicked: root.request("remote") }
            HomeButton { text: "Desktop"; onClicked: root.request("stop") }
        }
        Column {
            anchors.right: parent.right; anchors.rightMargin: 120; y: 64; spacing: 5
            Text { anchors.right: parent.right; text: Qt.formatDateTime(root.now, "hh:mm"); font.pixelSize: 33; color: "#f2f5ed" }
            Text { anchors.right: parent.right; text: Qt.formatDateTime(root.now, "ddd, d MMM"); font.pixelSize: 17; color: "#9fafad" }
        }

        Rectangle {
            x: 120; y: 223; width: categoryText.width + 30; height: 34; radius: 17; color: "#193f3a"
            Text { id: categoryText; anchors.centerIn: parent; text: root.current.category.toUpperCase(); font.pixelSize: 15; font.letterSpacing: 2; font.weight: Font.DemiBold; color: "#a4e6d6" }
        }
        Text {
            x: 115; y: 273; width: 1040
            text: root.current.name; font.pixelSize: 100; font.weight: Font.DemiBold; font.letterSpacing: -3
            color: "#f4f5ee"; elide: Text.ElideRight
        }
        Text {
            x: 120; y: 407; width: 1040
            text: root.current.description; font.pixelSize: 29; color: "#b4c4c0"; elide: Text.ElideRight
        }
        Row {
            x: 120; y: 472; spacing: 12
            Rectangle {
                width: 28; height: 24; radius: 5; color: "#30423e"
                Text { anchors.centerIn: parent; text: "↵"; color: "#ecf4ed"; font.pixelSize: 20 }
            }
            Text {
                text: root.state.busy ? "Opening your app…" : root.current.running ? "Press OK to return to app" : "Press OK to open"
                color: "#96b1a7"; font.pixelSize: 19
            }
        }
        Rectangle {
            x: 1320; y: 230; width: 300; height: 270; radius: 58; rotation: -9
            color: root.current.color; opacity: 0.075
            Behavior on color { ColorAnimation { duration: 300 } }
        }
        Rectangle {
            x: 1370; y: 218; width: 280; height: 255; radius: 48; rotation: 8
            color: "#243835"; border.width: 1; border.color: "#28ffffff"
            Text {
                anchors.centerIn: parent; text: root.current.symbol; color: root.current.color
                font.pixelSize: 142; font.weight: Font.Bold; rotation: -8
                Behavior on color { ColorAnimation { duration: 220 } }
            }
        }

        Text { x: 120; y: 567; text: "Your apps"; color: "#f0f4ed"; font.pixelSize: 25; font.weight: Font.DemiBold }
        Text { anchors.right: parent.right; anchors.rightMargin: 120; y: 573; text: "WATCH  /  PLAY  /  EXPLORE"; color: "#809b94"; font.pixelSize: 15; font.letterSpacing: 2 }
        Repeater {
            model: root.apps
            delegate: Rectangle {
                id: tile
                required property var modelData
                required property int index
                readonly property bool selected: root.selected === index
                x: 120 + (index % 4) * 424
                y: 625 + (Math.floor(index / 4) % 2) * 155
                visible: Math.floor(index / 8) === Math.floor(root.selected / 8)
                width: 400; height: 132; radius: 18
                color: selected ? "#e4efdf" : "#202f30"
                border.width: selected ? 3 : 1
                border.color: selected ? "#acdcc0" : "#344344"
                scale: selected ? 1.025 : 1
                opacity: modelData.available ? 1 : 0.5
                Behavior on color { ColorAnimation { duration: 160 } }
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.name
                Accessible.description: modelData.description
                Accessible.onPressAction: root.request("launch", { app: modelData.id })
                Rectangle {
                    x: 22; y: 27; width: 76; height: 76; radius: 19
                    color: tile.selected ? "#182b28" : "#172122"
                    Text { anchors.centerIn: parent; text: tile.modelData.symbol; color: tile.modelData.color; font.pixelSize: 45; font.weight: Font.Bold }
                }
                Text {
                    x: 119; y: 35; width: 257; text: tile.modelData.name
                    font.pixelSize: 27; font.weight: Font.DemiBold; color: tile.selected ? "#172821" : "#eff3ec"
                    elide: Text.ElideRight
                }
                Text {
                    x: 119; y: 77; text: !tile.modelData.available ? "Not installed" : tile.modelData.running ? "●  Running" : tile.modelData.category
                    font.pixelSize: 18; color: tile.selected ? "#4e6b5a" : "#93aaa3"
                }
                MouseArea {
                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onPositionChanged: if (containsMouse) root.choose(tile.index)
                    onClicked: { scene.forceActiveFocus(); root.request("launch", { app: tile.modelData.id }); }
                }
            }
        }

        Rectangle { x: 120; y: 965; width: 1672; height: 1; color: "#293b38" }
        Row {
            x: 120; y: 995; spacing: 12
            Rectangle { width: 8; height: 8; radius: 4; y: 8; color: watch.connected ? "#9bd5ab" : "#e6bc79" }
            Text {
                text: root.connectionError || root.state.notice || "Use your phone, controller or keyboard. Make yourself comfortable."
                font.pixelSize: 18; color: "#a7bbb3"; width: 1400; elide: Text.ElideRight
            }
        }
    }
}
