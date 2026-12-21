"""Real Qt/Quickshell IPC; no user window dispatches."""
import pathlib, subprocess, time, os
ROOT = pathlib.Path(__file__).resolve().parents[1]
FIXTURE = ROOT / 'expansion_launcher_navigation_fixture.qml'
SCRIPT = ROOT / 'helpers/expansion_launcher_settings.sh'
def test_existing_settings_exact_ipc():
    env = dict(os.environ)
    process = subprocess.Popen(['qs','-p',str(FIXTURE)],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    try:
        for _ in range(100):
            ready=subprocess.run(['qs','ipc','-p',str(FIXTURE),'show'],env=env,capture_output=True,text=True)
            if ready.returncode==0 and 'settingsApp' in ready.stdout: break
            time.sleep(.05)
        else: raise AssertionError('fixture IPC did not become ready')
        result=subprocess.run(['bash',str(SCRIPT),str(FIXTURE),'accessibility','1','motion'],env=env,capture_output=True,text=True,timeout=5)
        assert result.returncode==0, result.stderr
        output=process.communicate(timeout=5)[0]
        assert 'EXPANSION_ROUTE ["accessibility",1,"motion"]' in output, output
    finally:
        if process.poll() is None: process.terminate(); process.wait(timeout=5)
