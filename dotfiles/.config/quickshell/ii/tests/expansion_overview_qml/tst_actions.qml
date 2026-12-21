import QtQuick
import QtTest
import "../../services/WindowActionCommands.js" as Actions
TestCase {
 name: "OverviewActions"
 function test_safe_exact_dispatch() {
  compare(Actions.command("focus","0xab"), ['hyprctl','dispatch','hl.dsp.focus({ window = "address:0xab" })']);
  compare(Actions.command("workspace","0xab",3)[2], 'hl.dsp.window.move({ window = "address:0xab", workspace = 3 })');
  compare(Actions.command("monitor","0xab",'DP-1";evil()')[2], 'hl.dsp.window.move({ window = "address:0xab", monitor = "DP-1\\\";evil()" })');
  compare(Actions.command("float","0xab")[2], 'hl.dsp.window.float({ window = "address:0xab", action = "set" })');
  compare(Actions.command("tile","0xab")[2], 'hl.dsp.window.float({ window = "address:0xab", action = "unset" })');
  compare(Actions.command("fullscreen","0xab")[2], 'hl.dsp.window.fullscreen({ window = "address:0xab", mode = "fullscreen", action = "toggle" })');
  compare(Actions.command("close","0xab")[2], 'hl.dsp.window.close({ window = "address:0xab" })');
  compare(Actions.command("close",'0xab";evil()').length,0);
  compare(Actions.command("workspace","0xab",'3;evil()').length,0);
  compare(Actions.command("unknown","0xab").length,0);
 }
}
