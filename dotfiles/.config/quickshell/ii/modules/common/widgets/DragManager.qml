import qs.modules.common
import qs.services
import QtQuick

/**
 * A convenience MouseArea for handling drag events.
 */
MouseArea {
    id: root
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton

    property bool interactive: true
    property bool automaticallyReset: true
    property real dragThreshold: Qt.styleHints.startDragDistance
    readonly property bool wasDragged: _wasDragged
    readonly property real dragDiffX: _dragDiffX
    readonly property real dragDiffY: _dragDiffY
    property real startX: 0
    property real startY: 0
    property real regionTopLeftX: Math.min(startX, startX + _dragDiffX)
    property real regionTopLeftY: Math.min(startY, startY + _dragDiffY)
    property real regionWidth: Math.abs(_dragDiffX)
    property real regionHeight: Math.abs(_dragDiffY)

    signal dragPressed(diffX: real, diffY: real)
    signal dragReleased(diffX: real, diffY: real)
    
    property bool dragging: false
    property bool _wasDragged: false
    property real _dragDiffX: 0
    property real _dragDiffY: 0

    function resetDrag() {
        _dragDiffX = 0
        _dragDiffY = 0
    }

    onPressed: (mouse) => {
        if (!root.interactive) {
            if (mouse.button === Qt.LeftButton) {
                mouse.accepted = false;
            }
            return;
        }
        if (mouse.button === Qt.LeftButton) {
            startX = mouse.x
            startY = mouse.y
            _wasDragged = false
            _dragDiffX = 0
            _dragDiffY = 0
        }
    }
    onReleased: (mouse) => {
        if (!root.interactive || mouse.button !== Qt.LeftButton) {
            return;
        }
        dragging = false
        root.dragReleased(_dragDiffX, _dragDiffY);
        if (root.automaticallyReset) {
            root.resetDrag();
        }
    }
    onPositionChanged: (mouse) => {
        if (!root.interactive) {
            return;
        }
        if (root.pressed && (mouse.buttons & Qt.LeftButton)) {
            const dx = mouse.x - startX
            const dy = mouse.y - startY
            const dist = Math.hypot(dx, dy)
            if (!root._wasDragged) {
                if (root.dragThreshold > 0 ? dist < root.dragThreshold : dist === 0) {
                    return;
                }
                root._wasDragged = true
            }
            root._dragDiffX = dx
            root._dragDiffY = dy
            root.dragPressed(_dragDiffX, _dragDiffY);
            root.dragging = true;
        }
    }
    onCanceled: () => {
        if (!root.interactive) {
            return;
        }
        root._wasDragged = true;
        dragging = false;
        root.resetDrag();
    }
}
