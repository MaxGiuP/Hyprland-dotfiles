import QtQuick
import QtTest
import "../../modules/ii/overview/WindowSearch.js" as Search
TestCase {
 name: "OverviewSearch"
 function test_fuzzy_title_class() {
  const windows = [{address:"0x1",title:"Firefox documentation",class:"firefox"},{address:"0x2",title:"Terminal",class:"kitty"}];
  compare(Search.rank(windows,"ffdoc")[0].address,"0x1");
  compare(Search.rank(windows,"kty")[0].address,"0x2");
  compare(Search.rank(windows,"zzzz").length,0);
  compare(Search.rank(windows,"").length,2);
 }
}
