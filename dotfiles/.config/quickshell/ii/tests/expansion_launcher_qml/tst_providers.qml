import QtQuick
import QtTest
import "../../services/LauncherProviders.js" as Providers
TestCase {
 name: "LauncherProviders"
 function test_specific_setting_route() {
  const pages = [{id:"connectivity"},{id:"accessibility"}];
  const entries = [{label:"Reduce motion",page:1,subTab:1,sectionId:"motion",icon:"motion_photos_off"},{label:"Bluetooth devices",page:0,subTab:1,sectionId:"devices",icon:"bluetooth"}];
  const hits = Providers.settings(entries,pages,"rdmtn"); compare(hits.length,1); compare(hits[0].pageId,"accessibility"); compare(hits[0].subTab,1); compare(hits[0].sectionId,"motion");
  compare(Providers.settings(entries,pages,"zz").length,0);
 }
 function test_window_provider() {
  const hits=Providers.windows([{address:"0x1",title:"Editor",class:"code"}],"cdr"); compare(hits.length,1); compare(hits[0].address,"0x1");
 }

 function test_cross_provider_ranking() {
  const apps=Array.from({length:20},(_,i)=>"app"+i);
  const top=Providers.blend(apps, 10, ["window"], ["setting"], ["action"], ["file"]).slice(0,15);
  compare(top[0],"app0");
  for (const hit of ["window","setting","action","file"]) verify(top.includes(hit));
  compare(new Set(top).size,top.length);
 }
 function test_math_input() {
  compare(Providers.expression("brave", "="), "");
  compare(Providers.expression("= -f test", "="), "");
  compare(Providers.expression("=2 cm to mm", "="), "2 cm to mm");
  compare(Providers.expression("sin(30)", "="), "sin(30)");
  compare(Providers.expression("13+7", "="), "13+7");
  compare(Providers.expression("=foo; other", "="), "");
  compare(Providers.expression("=$(command)", "="), "");
 }
 function test_compositor_command() {
  compare(Providers.focusCommand("0x1b3A")[2], 'hl.dsp.focus({ window = "address:0x1b3A" })');
  compare(Providers.focusCommand("0x12; extra").length, 0);
  compare(Providers.focusCommand("").length, 0);
 }
 function test_file_prefixes() {
  const prefixes = ["$",">","/",";",":","?","="];
  compare(Providers.fileQuery("report", prefixes, ""), "report");
  compare(Providers.fileQuery("file: ab", prefixes, ""), "ab");
  compare(Providers.fileQuery("ab", prefixes, ""), "");
  compare(Providers.fileQuery("124+1", prefixes, "124+1"), "");
  for (const prefix of prefixes.concat(["setting:","window:"]))
   compare(Providers.fileQuery(prefix + "report", prefixes, ""), "");
 }
}
