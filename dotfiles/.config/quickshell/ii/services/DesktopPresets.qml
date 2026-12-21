pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import "../scripts/desktop_expansion/bar_layout_presets.js" as Transactions
Singleton {
    id: root
    property string error: ""
    property string status: ""
    property var names: []
    property var safePaths: []
    property bool busy: process.running
    readonly property var state: Config.options.desktopExpansion?.presets ?? ({})
    readonly property bool previewActive: state.active === true
    readonly property bool canRestore: !!state.prior
    property string storePath: FileUtils.trimFileProtocol(Directories.state) + "/desktop-expansion/presets"
    property string wallpaperFolder: FileUtils.trimFileProtocol(Directories.pictures) + "/Wallpapers"
    property string scriptPath: FileUtils.trimFileProtocol(Directories.scriptPath) + "/desktop_expansion/presets.py"
    property string pendingAction: ""
    signal operationFinished(string action, bool success)
    function load() { if (!safePaths.length) run("schema"); else run("list"); }
    function run(action, argument, destination) {
        if (busy) { error = "Another preset operation is running"; return false; }
        error=""; pendingAction=action;
        process.command = ["python3",scriptPath,"--store",storePath,action,argument ?? "",destination ?? ""];
        process.running=true; return true;
    }
    function readSetting(path) {
        // Legacy installations have no expansion namespace at all.
        if (path === "desktopExpansion.barLayouts") return Config.options.desktopExpansion?.barLayouts ?? {};
        let obj=Config.options;
        for (const key of path.split(".")) { if(obj === undefined || obj === null) return undefined; obj=obj[key]; }
        return obj;
    }
    function capture(paths) {
        let result={};
        for (const path of paths) {
            const value=readSetting(path);
            if(value !== undefined) result[path]=JSON.parse(JSON.stringify(value));
        }
        return result;
    }
    function save(name, includeWallpaper) {
        if (!safePaths.length) { error="Preset schema has not loaded"; return; }
        let settings=capture(safePaths);
        if(includeWallpaper && settings["background.wallpaperPath"]) {
            settings["background.wallpaperPath"]=String(settings["background.wallpaperPath"]).split("/").pop();
        } else delete settings["background.wallpaperPath"];
        run("save",JSON.stringify({version:1,name:name,settings:settings}));
    }
    function exportPreset(name,path) { run("export",name,path); }
    function importPreset(path) { run("import",path); }
    function preview(name) { run("preview",name,wallpaperFolder); }
    function writeState(value) {
        let top=JSON.parse(JSON.stringify(Config.options.desktopExpansion || {}));
        if(value) top.presets=value; else delete top.presets;
        Config.options.desktopExpansion=top;
    }
    function applyPatch(patch) {
        // Only validated backend output or our own prior snapshot reaches here.
        const before=capture(Object.keys(patch));
        try {
            for(const path of Object.keys(patch)) {
                if(path === "desktopExpansion.barLayouts") {
                    let top=JSON.parse(JSON.stringify(Config.options.desktopExpansion || {}));
                    top.barLayouts=patch[path]; Config.options.desktopExpansion=top;
                } else Config.setNestedValue(path,patch[path]);
            }
        } catch(e) {
            for(const path of Object.keys(before)) {
                if(path === "desktopExpansion.barLayouts") {
                    let top=JSON.parse(JSON.stringify(Config.options.desktopExpansion || {}));
                    top.barLayouts=before[path]; Config.options.desktopExpansion=top;
                } else Config.setNestedValue(path,before[path]);
            }
            throw e;
        }
    }
    function applyPreview(result) {
        let incoming=JSON.parse(JSON.stringify(result.preset.settings));
        if(result.wallpaperPath) incoming["background.wallpaperPath"]=result.wallpaperPath;
        const txn=Transactions.preview(capture(Object.keys(incoming)),incoming,state,result.preset.name);
        applyPatch(txn.patch); writeState(txn.state);
        status="Previewing " + result.preset.name + ". Keep or restore the previous desktop.";
    }
    function keep() {
        try { writeState(Transactions.keep(state)); status="Preset kept. Undo remains available."; error=""; }
        catch(e) { error=String(e); }
    }
    function restore() {
        try {
            const patch=Transactions.restore(state);
            // Stored snapshots never gain permission to alter commands or secrets.
            if(Object.keys(patch).some(key => safePaths.indexOf(key)<0)) throw Error("Unsafe prior snapshot");
            applyPatch(patch); writeState(null); status="Previous desktop restored."; error="";
        } catch(e) { error=String(e); }
    }
    Process {
        id: process
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (exitCode,exitStatus) => {
            const action=root.pendingAction;
            let success=false;
            try {
                const reply=JSON.parse(output.text);
                if(!reply.ok) throw Error(reply.error);
                if(action === "schema") root.safePaths=reply.result;
                else if(action === "list") root.names=reply.result;
                else if(action === "preview") root.applyPreview(reply.result);
                else root.status=action === "export" ? "Exported to " + reply.result.path : "Preset saved locally.";
                success=true;
            } catch(e) { root.error=String(e) + (errors.text ? "\n"+errors.text : ""); }
            // Process.running remains true inside onExited. Publish completion only
            // after Quickshell has released the process so handlers can chain work.
            Qt.callLater(() => {
                root.operationFinished(action,success);
                if(success && !root.busy && ["schema","save","import"].indexOf(action)>=0) root.run("list");
            });
        }
    }
}
