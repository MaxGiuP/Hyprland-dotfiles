import QtQuick

// Input is gated by open. Keep the layer mapped only while pixels remain.
// AnimatedValue reverses in place and settles immediately on a policy change.
AnimatedValue {
    required property bool open
    property int enterDuration: 190
    property int exitDuration: 140
    readonly property real progress: value
    readonly property bool mapped: open || progress > 0
    enabled: true
    destination: 0

    // Changing destination starts the tween, so set its timing first.
    onOpenChanged: {
        duration = open ? enterDuration : exitDuration
        easing.type = open ? Easing.OutCubic : Easing.InOutQuad
        destination = open ? 1 : 0
    }
}
