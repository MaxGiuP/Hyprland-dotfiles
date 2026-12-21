import QtQuick
import QtTest
import "../../services"
import qs.services
TestCase {
 name:"IndexedLauncherProvider";when:windowShown
 FileLauncherModel {id: model; prefixes:["!","=","$",">"]}
 function test_disabled_and_special_prefixes() {
  FileSearch.enabled=false;FileSearch.calls=[];model.query="report";wait(220);compare(FileSearch.calls.length,0);compare(model.results.length,0);
  FileSearch.enabled=true;
  for(let query of ["window:report","setting:report","!clipboard","=math","$command",">action"]) {model.query=query;wait(220);compare(model.searchText,"");}
  verify(FileSearch.calls.every(text=>text===""));
 }
 function test_async_latest_and_file_prefix() {
  FileSearch.enabled=true;FileSearch.calls=[];
  model.query="file: telescope";wait(240);compare(FileSearch.calls[FileSearch.calls.length-1],"telescope");
  FileSearch.results=[{path:"/tmp/telescope.md",title:"telescope.md",preview:"science",score:1}];compare(model.results.length,1);
  model.query="file: newer";compare(model.results.length,0);model.query="file: latest";wait(240);
  compare(FileSearch.calls[FileSearch.calls.length-1],"latest");verify(!FileSearch.calls.includes("newer"));
  model.query="";compare(model.results.length,0);
 }
}
