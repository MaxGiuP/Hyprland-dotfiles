import QtQuick
import QtTest
import "../../modules/ii/overlay" as Overlay

TestCase {
    name: "OverlayInput"

    Item { id: pin }
    Overlay.OverlayInput {
        id: input
        editorOpen: false
        suppressPinnedInput: false
        clickableWidgets: [pin]
    }

    function init() {
        input.editorOpen = false
        input.suppressPinnedInput = false
        input.clickableWidgets = [pin]
    }

    function test_fullscreenAndReturn() {
        compare(input.pinnedTargets[0], pin)
        verify(input.acceptsKeyboard)
        input.suppressPinnedInput = true
        compare(input.pinnedTargets.length, 0)
        verify(!input.acceptsKeyboard)
        input.suppressPinnedInput = false
        compare(input.pinnedTargets[0], pin)
        verify(input.acceptsKeyboard)
    }

    function test_closeEditorOverFullscreen() {
        input.suppressPinnedInput = true
        input.editorOpen = true
        verify(input.acceptsKeyboard)
        input.editorOpen = false
        verify(!input.acceptsKeyboard)
        compare(input.pinnedTargets.length, 0)
    }

    function test_pinChangesDuringFullscreen() {
        input.suppressPinnedInput = true
        input.clickableWidgets = []
        input.clickableWidgets = [pin]
        compare(input.pinnedTargets.length, 0)
        verify(!input.acceptsKeyboard)
        input.suppressPinnedInput = false
        compare(input.pinnedTargets[0], pin)
    }

    function test_nonInteractivePins() {
        input.clickableWidgets = []
        compare(input.pinnedTargets.length, 0)
        verify(!input.acceptsKeyboard)
        input.editorOpen = true
        verify(input.acceptsKeyboard)
    }
}
