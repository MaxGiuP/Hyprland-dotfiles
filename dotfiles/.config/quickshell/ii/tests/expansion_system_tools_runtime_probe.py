#!/usr/bin/env python3
"""Read-only host probes and isolated real Quickshell UI (no live shell config)."""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    spec = importlib.util.spec_from_file_location('system_tools_probe', ROOT / 'scripts/desktop_expansion/system_tools.py')
    assert spec is not None and spec.loader is not None
    backend = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(backend)
    report = {}
    for op in ('processes', 'vpn', 'drives'):
        result = backend.dispatch({'op': op})
        assert result['available'] is True
        report[op] = {'available': True, 'count': len(result['items'])}
        if op == 'processes':
            rows = result['items']
            assert all(rows[i]['cpu'] >= rows[i + 1]['cpu'] for i in range(len(rows) - 1))
            assert all(r['protected'] for r in rows if r['uid'] != os.getuid() or r['name'] in backend.PROTECTED)
            report[op]['protected_count'] = sum(r['protected'] for r in rows)
            report[op]['cpu_sorted'] = True
    print('READ_ONLY_HOST_PROBES ' + json.dumps(report), flush=True)
    # Copy only the component under review. The service directory's production
    # qmldir eagerly imports unrelated desktop controllers, so never copy it.
    with tempfile.TemporaryDirectory(prefix='system-tools-isolated-') as tmp:
        tree = Path(tmp)
        for rel in ('services/DesktopSystemTools.qml', 'modules/settings/SystemToolsConfig.qml',
                    'scripts/desktop_expansion/system_tools.py', 'expansion_system_tools_smoke.qml'):
            target = tree / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(ROOT / rel, target)
        shutil.copytree(ROOT / 'tests/expansion_system_tools_qml/imports/qs/modules/common', tree / 'modules/common')
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_CONTROLS_STYLE='Material')
        env.pop('WAYLAND_DISPLAY', None)
        result = subprocess.run(['quickshell', '-p', str(tree / 'expansion_system_tools_smoke.qml'), '--no-color'],
                                capture_output=True, text=True, timeout=20, env=env)
        logs = result.stdout + result.stderr
        print(logs, end='')
        assert result.returncode == 0, 'Real Quickshell component load failed'
        assert 'SYSTEM_TOOLS_SMOKE_FAILED' not in logs and 'SYSTEM_TOOLS_SMOKE_TIMEOUT' not in logs
        assert all('SYSTEM_TOOLS_SMOKE ' + str(i) + ' ' in logs for i in range(3)), 'Missing backend-backed UI tab'
        assert 'ERROR:' not in logs and 'WARN:' not in logs, 'Unexpected QML runtime diagnostic'
        for tab in ('processes', 'vpn', 'drives'):
            image = Path('/tmp/expansion-system-tools-' + tab + '.png')
            assert image.is_file() and image.stat().st_size > 0, 'Missing tab screenshot'
    print('SYSTEM_TOOLS_ISOLATED_RUNTIME_PASS', flush=True)


if __name__ == '__main__':
    main()
