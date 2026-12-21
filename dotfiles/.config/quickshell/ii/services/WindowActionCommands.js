.pragma library
function quote(value) {
    return '"' + String(value).replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n").replace(/\r/g, "\\r").replace(/[\x00-\x1f\x7f]/g, function(c) {return "\\" + ("00" + c.charCodeAt(0)).slice(-3);}) + '"';
}
function command(action, address, destination) {
    if (!/^0x[0-9a-f]+$/i.test(String(address))) return [];
    var fields = 'window = ' + quote('address:' + address), dsp;
    if (action === "focus") dsp = "focus";
    else if (action === "close") dsp = "window.close";
    else if (action === "workspace") {
        if (!/^[1-9][0-9]*$/.test(String(destination))) return [];
        dsp = "window.move"; fields += ', workspace = ' + Number(destination);
    } else if (action === "monitor") {
        if (!String(destination || "").length) return [];
        dsp = "window.move"; fields += ', monitor = ' + quote(destination);
    } else if (action === "float" || action === "tile") {
        dsp = "window.float"; fields += ', action = ' + quote(action === "float" ? "set" : "unset");
    } else if (action === "fullscreen") {
        dsp = "window.fullscreen"; fields += ', mode = "fullscreen", action = "toggle"';
    } else return [];
    return ["hyprctl", "dispatch", 'hl.dsp.' + dsp + '({ ' + fields + ' })'];
}
