import QtQuick
import QtTest
import "../../modules/settings" as Settings
TestCase {
    id: test
    name: "SystemToolsPage"
    when: windowShown
    visible: true
    width: 1000; height: 900
    Component { id: pageComponent; Settings.SystemToolsConfig { width: 980; height: 850; panelActive: false } }
    function test_row_actions_require_confirmation() {
        const page = createTemporaryObject(pageComponent, test)
        page.controller.transportEnabled = false
        page.panelActive = true
        page.controller.acceptResponse(JSON.stringify({ok:true,data:{available:true,items:[{pid:123,start:456,command:"disposable",memory:1024,cpu:0,protected:false}]}}))
        wait(30)
        const end = findChild(page, "terminate_123")
        verify(end !== null, "Process row End button missing")
        mouseClick(end)
        tryVerify(function() { return page.confirmationOpen })
        compare(page.controller.pending.force, false)
        page.controller.cancelPending()
        tryVerify(function() { return !page.confirmationOpen })
        mouseClick(findChild(page,"force_123"))
        tryVerify(function() { return page.contextMenu.opened })
        mouseClick(findChild(page.contextMenu.contentItem, "menuForceKill"))
        tryVerify(function() { return page.confirmationOpen })
        compare(page.controller.pending.force, true)
        page.controller.cancelPending()
        tryVerify(function() { return !page.confirmationOpen })
        page.applySubTab(2)
        page.controller.acceptResponse(JSON.stringify({ok:true,data:{available:true,items:[{device:"/dev/test1",disk:"/dev/test",identity:"fixture",label:"USB",size:"1G",mounts:[],safe:true,diskMounted:false}]}}))
        wait(30)
        const mount = findChild(page, "mount_/dev/test1")
        verify(mount !== null)
        mouseClick(mount)
        compare(page.controller.pending.action, "mount")
        verify(page.controller.pending.confirmed)
        page.controller.cancelPending()
    }
    function test_long_process_confirmation_fits_small_display() {
        const page = createTemporaryObject(pageComponent, test)
        page.controller.transportEnabled = false
        page.panelActive = true
        page.controller.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        page.controller.askTerminate({pid:123,start:456,command:"very long command ".repeat(1500),protected:false},true)
        tryVerify(function() { return page.confirmationOpen })
        const dialog = findChild(page, "systemToolsConfirmation")
        verify(dialog !== null)
        verify(dialog.height <= page.height - 40, "Confirmation buttons must stay within the page")
        page.controller.cancelPending()
    }
    function test_page_tabs_search_and_confirmation() {
        const page = createTemporaryObject(pageComponent, test)
        verify(page !== null)
        page.controller.transportEnabled = false
        page.panelActive = true
        page.controller.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        page.applySubTab(1)
        compare(page.currentSubTab, 1)
        compare(page.controller.tab, 1)
        page.controller.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        page.applySubTab(2)
        compare(page.controller.tab, 2)
        page.controller.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        page.applySubTab(0)
        page.controller.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        page.controller.askTerminate({pid:123,start:456,command:"test",protected:false},true)
        tryVerify(function() { return page.confirmationOpen })
        page.controller.cancelPending()
        tryVerify(function() { return !page.confirmationOpen })
        page.visible = false
        verify(!page.controller.demanded)
    }
}
