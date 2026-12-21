import QtQuick
import QtTest
import "../../services" as Services

TestCase {
    id: test
    name: "DesktopSystemTools"
    when: windowShown
    Component { id: toolsComponent; Services.DesktopSystemTools { transportEnabled: false } }
    property var tools
    SignalSpy { id: requests; signalName: "requested" }
    function init() { tools = createTemporaryObject(toolsComponent, test); requests.target = tools; requests.clear() }
    function test_demand_only_refresh() {
        tools.refresh()
        compare(requests.count, 0)
        tools.demanded = true
        compare(requests.count, 1)
        compare(requests.signalArguments[0][0].op, "processes")
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        tools.demanded = false
        tools.refresh()
        compare(requests.count, 1)
    }
    function test_confirmation_and_error_state() {
        tools.demanded = true
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        requests.clear()
        const row = {pid: 123, start: 456, command: "disposable", protected: false}
        tools.askTerminate(row, false)
        row.start = 999
        compare(requests.count, 0)
        verify(tools.pending !== null)
        tools.confirmPending()
        compare(requests.count, 1)
        compare(requests.signalArguments[0][0].identity.start, 456)
        verify(requests.signalArguments[0][0].confirmed)
        tools.acceptResponse('{"ok":false,"error":"Device busy","data":{"items":[]}}')
        compare(tools.error, "Device busy")
        verify(!tools.available)
        tools.askTerminate({protected: true}, true)
        verify(tools.pending === null)
    }
    function test_vpn_confirmation_and_provider_unavailable() {
        tools.tab = 1
        tools.demanded = true
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        requests.clear()
        const row = {uuid: "12345678-1234-1234-1234-123456789abc", name: "Work", active: true}
        tools.vpnAction(row)
        compare(requests.count, 0)
        compare(tools.pending.action, "disconnect")
        tools.confirmPending()
        compare(requests.count, 1)
        verify(requests.signalArguments[0][0].confirmed)
        tools.acceptResponse('{"ok":false,"error":"Authorization required"}')
        tryCompare(requests, "count", 2)
        compare(requests.signalArguments[1][0].op, "vpn")
        tools.acceptResponse('{"ok":false,"error":"nmcli unavailable"}')
        requests.clear()
        tools.vpnAction(row)
        tools.importVpn("wireguard", "/tmp/test.conf")
        compare(requests.count, 0)
        verify(tools.pending === null)
    }
    function test_tab_switch_during_failed_request_refreshes_new_provider() {
        tools.demanded = true
        tools.tab = 1
        tools.acceptResponse('{"ok":false,"error":"Process sampler unavailable"}')
        tryCompare(requests, "count", 2)
        compare(requests.signalArguments[1][0].op, "vpn")
    }
    function test_action_readback_preserves_feedback() {
        tools.demanded = true
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        requests.clear()
        tools.askTerminate({pid:123,start:456,command:"fixture",protected:false},false)
        tools.confirmPending()
        tools.acceptResponse('{"ok":true,"data":{"message":"Graceful termination signal sent"}}')
        tryCompare(requests, "count", 2)
        compare(requests.signalArguments[1][0].op, "processes")
        compare(tools.message, "Graceful termination signal sent")
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        verify(tools.available)
        compare(tools.message, "Graceful termination signal sent")
    }
    function test_malformed_json_response_is_unavailable() {
        tools.demanded = true
        tools.acceptResponse('{"ok":true,"data":{"available":true,"items":[]}}')
        tools.acceptResponse('null')
        verify(!tools.available)
        verify(tools.error.length > 0)
        compare(tools.items.length, 0)
    }
    function test_tabs_and_invalid_response() {
        tools.demanded = true
        tools.acceptResponse('invalid')
        verify(tools.error.length > 0)
        tools.tab = 1
        compare(requests.signalArguments[requests.count - 1][0].op, "vpn")
    }
}
