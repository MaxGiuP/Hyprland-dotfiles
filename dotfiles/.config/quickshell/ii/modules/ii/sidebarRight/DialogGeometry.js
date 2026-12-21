// Coordinates are local to the selector; bounds are local to its sidebar.
function popupGeometry(anchorY, anchorHeight, desiredHeight, containerHeight) {
    const height = Math.max(0, Math.min(desiredHeight, 300, containerHeight - 16));
    const below = anchorY + anchorHeight + 4;
    const above = anchorY - height - 4;
    const preferred = below + height <= containerHeight - 8 ? below : above;
    const top = Math.max(8, Math.min(preferred, containerHeight - height - 8));
    return { y: top - anchorY, height: height };
}
