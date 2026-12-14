import QtQuick

QtObject {
    required property bool editorOpen
    required property bool suppressPinnedInput
    required property var clickableWidgets

    // Preserve pinned visuals and their saved settings. The editor owns its
    // full-screen region only while open, even over a fullscreen game.
    readonly property var pinnedTargets: !editorOpen && !suppressPinnedInput ? clickableWidgets : []
    readonly property bool acceptsKeyboard: editorOpen || pinnedTargets.length > 0
}
