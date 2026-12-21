import importlib.util
import pathlib
import subprocess
import sys
import unittest

BACKEND = pathlib.Path(__file__).parents[1] / 'scripts/desktop_expansion/system_tools.py'
def load():
    spec = importlib.util.spec_from_file_location('system_tools', BACKEND)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m

class Processes(unittest.TestCase):
    def test_search_real_sample_and_confirmed_pidfd_termination(self):
        self.assertTrue(BACKEND.exists(), 'process backend not implemented')
        m = load()
        with subprocess.Popen(['sleep', '60']) as child:
            try:
                rows = m.processes(query='sleep', sort='memory')['items']
                row = next(r for r in rows if r['pid'] == child.pid)
                self.assertGreaterEqual(row['cpu'], 0)
                self.assertEqual(row['cpuLabel'], 'Sampled CPU % (one core = 100%)')
                with self.assertRaises(m.ToolError): m.terminate(row, confirmed=False)
                with self.assertRaises(m.ToolError): m.terminate(dict(row, start=row['start'] + 1), confirmed=True)
                m.terminate(row, confirmed=True)
                self.assertEqual(child.wait(timeout=3), -15)
            finally:
                if child.poll() is None: child.kill(); child.wait()
    def test_force_only_owned_disposable_and_protect_shell_names(self):
        m = load()
        self.assertIn('bash', m.PROTECTED, 'Interactive session shells must be protected')
        with subprocess.Popen(['sleep', '60']) as child:
            try:
                row = m.read_process(child.pid)
                m.terminate(row, confirmed=True, force=True)
                self.assertEqual(child.wait(timeout=3), -9)
            finally:
                if child.poll() is None: child.kill(); child.wait()

    def test_protect_current_session(self):
        self.assertTrue(BACKEND.exists(), 'process backend not implemented')
        m = load()
        import os
        row = m.read_process(os.getpid())
        with self.assertRaises(m.ToolError): m.terminate(row, confirmed=True)

class VPN(unittest.TestCase):
    def test_parse_escaped_profiles_and_uuid_actions(self):
        m = load()
        self.assertTrue(hasattr(m, 'vpn_list'), 'VPN not implemented')
        calls = []
        active = True
        def runner(args, **kwargs):
            nonlocal active
            calls.append(args)
            if 'down' in args: active = False; return ''
            return '12345678-1234-1234-1234-123456789abc:Work\\: VPN:vpn:' + ('yes' if active else 'no') + '\n12345678-1234-1234-1234-123456789abd:WG:wireguard:no\nx:LAN:802-3-ethernet:yes\n'
        rows = m.vpn_list(runner=runner)['items']
        self.assertEqual([r['name'] for r in rows], ['Work: VPN', 'WG'])
        self.assertTrue(rows[0]['active'])
        m.vpn_action('disconnect', rows[0]['uuid'], runner=runner, confirmed=True)
        self.assertEqual(calls[-2], ['nmcli', '--wait', '20', 'connection', 'down', 'uuid', rows[0]['uuid']])
        self.assertEqual(calls[-1][-2:], ['connection', 'show'])
        with self.assertRaises(m.ToolError): m.vpn_action('connect', 'not-a-uuid', runner=runner, confirmed=True)
    def test_network_change_requires_confirmation(self):
        m = load()
        uuid = '12345678-1234-1234-1234-123456789abc'
        calls = []
        def runner(args):
            calls.append(args)
            return uuid + ':Work:vpn:yes\n'
        with self.assertRaisesRegex(m.ToolError, 'confirmation'):
            m.vpn_action('disconnect', uuid, runner=runner)
        self.assertEqual(calls, [])

    def test_vpn_command_success_requires_changed_readback(self):
        m = load()
        uuid = '12345678-1234-1234-1234-123456789abc'
        def unchanged(args):
            return uuid + ':Work:vpn:yes\n'
        with self.assertRaisesRegex(m.ToolError, 'verify'):
            m.vpn_action('disconnect', uuid, runner=unchanged, confirmed=True)

    def test_import_requires_new_inactive_profile_readback(self):
        m = load()
        import tempfile
        with tempfile.NamedTemporaryFile(suffix='.conf') as f:
            with self.assertRaisesRegex(m.ToolError, 'verify'):
                m.vpn_import('wireguard', f.name, runner=lambda args: '')

    def test_import_allowlist_and_timeout(self):
        m = load()
        self.assertTrue(hasattr(m, 'vpn_import'), 'VPN import not implemented')
        import tempfile
        calls = []
        imported = False
        def runner(args):
            nonlocal imported
            calls.append(args)
            if 'import' in args: imported = True; return ''
            return '12345678-1234-1234-1234-123456789abc:Imported:wireguard:no\n' if imported else ''
        with tempfile.NamedTemporaryFile(suffix='.conf') as f:
            result = m.vpn_import('wireguard', f.name, runner=runner)
            self.assertTrue(result['verified'])
            self.assertEqual(calls[1][-4:], ['type', 'wireguard', 'file', f.name])
            with self.assertRaises(m.ToolError): m.vpn_import('shell', f.name)
        with self.assertRaisesRegex(m.ToolError, 'timed out'):
            m.run([sys.executable, '-c', 'import time; time.sleep(5)'], timeout=0.05)
        with self.assertRaisesRegex(m.ToolError, 'unavailable'):
            m.run(['/nonexistent/desktop-tools'])

class Drives(unittest.TestCase):
    def fixture(self, mounts=None):
        return {'blockdevices': [{'name': '/dev/test', 'type': 'disk', 'rm': True, 'tran': 'usb', 'serial': 'owned-fixture', 'maj:min': '8:99', 'children': [
            {'name': '/dev/test1', 'type': 'part', 'fstype': 'vfat', 'uuid': 'fixture', 'maj:min': '8:100', 'mountpoints': mounts or []}]}]}
    def test_safe_inventory_and_confirmed_commands(self):
        m = load()
        self.assertTrue(hasattr(m, 'drive_inventory'), 'Drives not implemented')
        calls = []
        import json
        mounted = False
        def runner(args):
            nonlocal mounted
            calls.append(args)
            if args[0] == 'lsblk': return json.dumps(self.fixture(['/run/media/user/USB'] if mounted else []))
            if 'mount' in args: mounted = True
            return '/org/freedesktop/UDisks2/block_devices/test1:\n'
        row = m.drive_inventory(runner)['items'][0]
        self.assertTrue(row['safe'])
        with self.assertRaises(m.ToolError): m.drive_action('mount', row, False, runner)
        m.drive_action('mount', row, True, runner)
        self.assertIn(['udisksctl', 'mount', '--block-device', '/dev/test1', '--no-user-interaction'], calls)
        self.assertEqual(calls[-2][0], 'lsblk')
        with self.assertRaises(m.ToolError): m.drive_action('mount', dict(row, identity='changed'), True, runner)
    def test_drive_command_success_requires_changed_readback(self):
        m = load()
        import json
        def runner(args):
            if args[0] == 'lsblk': return json.dumps(self.fixture())
            return '/org/freedesktop/UDisks2/block_devices/test1:\n'
        row = m.drive_inventory(runner)['items'][0]
        for action in ('mount', 'eject'):
            with self.assertRaisesRegex(m.ToolError, 'verify'):
                m.drive_action(action, row, True, runner)

    def test_eject_verifies_physical_parent_not_just_volume_disappearance(self):
        m = load()
        import json
        fixture = self.fixture()
        def runner(args):
            if args[0] == 'lsblk': return json.dumps(fixture)
            if 'power-off' in args: fixture['blockdevices'][0]['children'] = []
            return '/org/freedesktop/UDisks2/block_devices/test1:\n'
        row = m.drive_inventory(runner)['items'][0]
        with self.assertRaisesRegex(m.ToolError, 'verify'):
            m.drive_action('eject', row, True, runner)

    def test_protected_sibling_blocks_entire_parent(self):
        m = load()
        for fstype in ('crypto_LUKS', 'LVM2_member', 'linux_raid_member'):
            fixture = self.fixture()
            fixture['blockdevices'][0]['children'].append({'name': '/dev/test2', 'type': 'part', 'fstype': fstype, 'mountpoints': []})
            self.assertFalse(m.parse_drives(fixture)[0]['safe'], fstype)

    def test_root_swap_parent_and_busy_eject_protection(self):
        m = load()
        self.assertTrue(hasattr(m, 'parse_drives'), 'Drive protections not implemented')
        for mount in ['/', '/boot', '/home', '[SWAP]']:
            rows = m.parse_drives(self.fixture([mount]))
            self.assertFalse(rows[0]['safe'], mount)
        fixture = self.fixture(['/run/media/user/USB'])
        rows = m.parse_drives(fixture)
        self.assertTrue(rows[0]['safe'])
        import json
        def runner(args):
            if args[0] == 'lsblk': return json.dumps(fixture)
            return '/org/freedesktop/UDisks2/block_devices/test1:\n'
        with self.assertRaisesRegex(m.ToolError, 'Unmount'):
            m.drive_action('eject', rows[0], True, runner)
        fixture['blockdevices'][0]['children'].append({'name': '/dev/test2', 'type': 'part', 'fstype': 'swap'})
        self.assertFalse(m.parse_drives(fixture)[0]['safe'])

class Protocol(unittest.TestCase):
    def test_json_success_and_unknown_action_failure(self):
        import json
        p = subprocess.run([sys.executable, str(BACKEND), json.dumps({'op': 'processes', 'query': 'nothing-unlikely-fixture'})], capture_output=True, text=True)
        self.assertTrue(p.stdout.strip(), 'JSON protocol not implemented')
        r = json.loads(p.stdout)
        self.assertTrue(r['ok'])
        self.assertEqual(r['data']['items'], [])
        p = subprocess.run([sys.executable, str(BACKEND), '{"op":"shell"}'], capture_output=True, text=True)
        self.assertFalse(json.loads(p.stdout)['ok'])
        self.assertEqual(p.returncode, 1)

if __name__ == '__main__': unittest.main()
