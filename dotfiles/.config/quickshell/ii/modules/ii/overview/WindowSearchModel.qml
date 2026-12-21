import QtQuick
import "WindowSearch.js" as Search
QtObject {
    property var windows: []
    property string query: ""
    property int selectedIndex: 0
    readonly property var results: Search.rank(windows, query)
    readonly property var selectedWindow: results[selectedIndex] || null
    onQueryChanged: selectedIndex = 0
    onResultsChanged: selectedIndex = Math.max(0, Math.min(selectedIndex, results.length - 1))
    function selectNext(delta) { if (results.length) selectedIndex = (selectedIndex + delta + results.length) % results.length; }
    function reset() { query = ""; selectedIndex = 0; }
}
