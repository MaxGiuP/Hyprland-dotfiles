import QtQuick
import QtTest
import "../../modules/ii/overview" as Overview
TestCase {
 name: "OverviewSelection"
 Overview.WindowSearchModel { id: model; windows: [{address:"0x1",title:"Firefox",class:"firefox"},{address:"0x2",title:"Terminal",class:"kitty"}] }
 function test_navigation_reset() {
  model.query=""; model.selectNext(1); compare(model.selectedIndex,1);
  model.query="ff"; compare(model.selectedIndex,0); compare(model.selectedWindow.address,"0x1");
  model.query="zz"; compare(model.selectedWindow,null); model.reset(); compare(model.query,""); compare(model.selectedIndex,0);
 }
}
