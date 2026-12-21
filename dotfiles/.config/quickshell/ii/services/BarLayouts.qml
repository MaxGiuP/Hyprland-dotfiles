pragma Singleton
import QtQuick
import Quickshell
import qs.modules.common
import "../scripts/desktop_expansion/bar_layout.js" as Layouts
Singleton {
    id: root
    property string error: ""
    readonly property var preferences: Config.options.desktopExpansion?.barLayouts ?? ({})
    function effective(screenName) { return Layouts.effective(Config.options.desktopExpansion, screenName); }
    function starter() { return Layouts.starter(); }
    function move(layout, id, lane, index) { return Layouts.move(layout,id,lane,index); }
    function remove(layout, id) { return Layouts.remove(layout,id); }
    readonly property var availableModules: Layouts.modules
    function save(screenName, layout) {
        try {
            Config.options.desktopExpansion = Layouts.setLayout(Config.options.desktopExpansion,screenName,layout);
            error = ""; return true;
        } catch(e) { error = String(e); return false; }
    }
    function reset(screenName) { return save(screenName,null); }
}
