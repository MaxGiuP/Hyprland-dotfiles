"""Load the real Personalisation page and both real sub-pages, never the shell.

Only external service boundaries are inert. Config, Appearance, widgets and all
page dependencies are production QML copied into private HOME/XDG directories.
"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

import pytest

ROOT = Path(__file__).resolve().parents[1]


def fixture(root, scenario, host="settings.qml"):
    def put(path, text):
        target = root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text)

    stubs = {
        "Directories": '''property string shellConfigPath: Quickshell.env("HOME") + "/prefs.json"
property string pictures: Quickshell.env("HOME")
property string videos: Quickshell.env("HOME")
property string cache: Quickshell.env("HOME")
property string shellConfig: Quickshell.env("HOME")''',
        "Translation": '''function tr(s) {return s} property string language: "en_US"
property var availableLanguages: []''',
        "DesktopEffects": 'property string lastError: ""',
        "Wallpapers": 'property var wallpapers: []; property string directory: ""; function refresh() {} function load() {}',
        "AppSearch": 'property var list: []; function guessIcon(id) {return "application-x-executable"}',
        "Idle": 'property bool inhibit: false; property bool lockSleepInhibit: false; function toggleInhibit() {} function toggleLockSleepInhibit() {}',
        "IdleLockConfig": '''function autoLockEnabled() {return true}
function setAutoLockEnabled(value) {}
function lockTimeoutMinutes() {return 10}
function setLockTimeout(value) {}
function sleepWhenLockedEnabled() {return true}
function setSleepWhenLockedEnabled(value) {}
function sleepAfterLockedMinutes() {return 15}
function setSleepAfterLockedTimeout(value) {}
function displayOffWhenLockedEnabled() {return true}
function setDisplayOffWhenLockedEnabled(value) {}
function displayOffLockedMinutes() {return 1}
function setDisplayOffLockedTimeout(value) {}
function suspendTimeoutMinutes() {return 25}
function setSuspendTimeout(value) {}''',
    }
    # Preserve the external theme service API and pure font parsing helpers,
    # without its FileViews, subprocess scanners, writes or system commands.
    theme = (ROOT / "services/DesktopThemeSettings.qml").read_text()
    props = re.findall(r'^    (?:readonly )?property (string|int|real|bool|var) (\w+): ([^\n]+)', theme, re.M)
    lines = []
    for kind, name, value in props:
        if name.endswith("Path") or name == "settingsApp":
            continue
        if kind == "var":
            value = "[]"
        elif name == "scanning":
            value = "true" if scenario == "scanning" else "false"
        lines.append(f'property {kind} {name}: {value}')
    lines += ['property int refreshCount: 0', 'function refreshAll() {refreshCount++}', 'function toOptionList(values) {return values.map(v => ({displayName:v,value:v}))}']
    for match in re.finditer(r'    function (parse\w+|build\w+|kdeWeightValue)\([^\n]+\) \{.*?^    \}', theme, re.M | re.S):
        lines.append(match.group(0))
    stubs["DesktopThemeSettings"] = "\n".join(lines)
    all_qml = {p.stem: p for base in ("modules/common", "modules/settings") for p in (ROOT / base).rglob("*.qml")}
    pending = ["PersonalisationConfig", "Config", "Appearance"]
    copied = set()
    while pending:
        name = pending.pop()
        if name in copied or name in stubs or name not in all_qml:
            continue
        copied.add(name)
        path = all_qml[name]
        text = path.read_text()
        target = root / path.relative_to(ROOT)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, target)
        refs = set(re.findall(r'\b([A-Z]\w*)\b', text))
        pending.extend(refs & all_qml.keys() - copied)
    for name, body in stubs.items():
        module = "modules/common" if name == "Directories" else "services"
        put(f"{module}/{name}.qml", 'pragma Singleton\nimport QtQuick\nimport Quickshell\nSingleton {\n' + body + '\n}')
    # JS imports remain byte-for-byte production dependencies.
    for base in ("modules/common", "modules/settings"):
        for path in (ROOT / base).rglob("*.js"):
            target = root / path.relative_to(ROOT)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
    shutil.copytree(ROOT / "scripts", root / "scripts")
    put("prefs.json", '{"dock":{"pinnedApps":[]},"launcher":{"pinnedApps":[]}}')
    if scenario == "section-error":
        (root / "modules/settings/DesktopThemeStyleHubSection.qml").unlink()
    # Replay the production host's registration imports, not an implicit local
    # directory import that can accidentally conceal lazy-loader type failures.
    host_source = (ROOT / host).read_text()
    registration = '\n'.join(re.findall(r'^import qs\.modules\.settings[^\n]*', host_source, re.M))
    driver = DRIVER.replace('import qs.services', 'import qs.services\n' + registration)
    put("shell.qml", driver.replace("SCENARIO", scenario))


DRIVER = r'''
import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.services
import qs.modules.common.widgets
ShellRoot {
    id: driver
    property int phase: 0
    property int ticks: 0
    property var interfacePage: null
    property var stylePage: null
    readonly property var page: pageLoader.item
    function walk(o, predicate) {
        if (predicate(o)) return o
        for (let c of o.children ?? []) {let v=walk(c,predicate);if(v)return v}
        return null
    }
    function loader(file) {return walk(page, o => o.source !== undefined && String(o.source).endsWith(file))}
    function check(v, m) {if (!v) throw Error(m)}
    Window {visible:true; width:1080; height:620
        Loader {id:pageLoader;anchors.fill:parent;active:Config.ready
            source: Quickshell.shellPath("modules/settings/PersonalisationConfig.qml")
        }
    }
    Timer {interval:100;running:true;repeat:true;onTriggered:{
        try {
            if (++driver.ticks > 25) throw Error("timeout phase="+driver.phase + " sectionsReady=" + (driver.loader("DesktopThemeConfig.qml")?.item?.sectionsReady))
            if (!Config.ready) return
            let iface=driver.loader("InterfaceConfig.qml"), style=driver.loader("DesktopThemeConfig.qml")
            if (driver.phase === 0) {
                driver.check(iface && iface.status === Loader.Ready && iface.item,"Interface actual Loader.Ready")
                driver.interfacePage=iface.item
                driver.check(iface.item.contentHeight > iface.item.height,"Interface scroll content")
                driver.check(style && !style.active,"Customisation initially lazy")
                page.applySubTab(1, "")
                driver.phase=1
            } else if (driver.phase === 1) {
                driver.check(style.status !== Loader.Error,"Customisation wrapper Loader.Error")
                if (!style.item) return
                let failed=driver.walk(style.item,o => o.status === Loader.Error)
                if ("SCENARIO" === "section-error") {
                    if (!failed) return
                    driver.check(style.item.failed,"child Loader.Error propagates through wrapper")
                    let errorPanel=driver.walk(page,o => o.objectName === "personalisationLoadError")
                    let loadingPanel=driver.walk(page,o => o.objectName === "personalisationLoading")
                    driver.check(errorPanel && errorPanel.visible,"child load failure visibly reported")
                    driver.check(loadingPanel && !loadingPanel.visible,"child load failure stops spinner")
                    let retry=driver.walk(page,o => o.objectName === "personalisationRetry")
                    let button=retry && driver.walk(retry,o => typeof o.click === "function")
                    driver.check(button,"real retry button")
                    button.click()
                    driver.phase=3
                    return
                }
                driver.check(!failed,"Customisation section Loader.Error")
                if (!style.item.ready) return
                driver.stylePage=style.item
                driver.check(style.item.sectionsReady,"all seven actual theme sections loaded")
                let state=page.diagnosticState()
                driver.check(state.subTab===1 && state.interfaceStatus===Loader.Ready && state.styleStatus===Loader.Ready && state.customisationReady && state.sectionsReady && !state.customisationFailed,"nonprivate diagnostics reflect actual loaders")
                let label=driver.walk(style.item,o => o.text === "Change cursor theme in GTK 3 or GTK 4 sections below")
                driver.check(label && String(label.color)===String(Appearance.m3colors.m3onSurfaceVariant),"explanatory label uses readable Material text token")
                let wallpaperLabel=driver.walk(style.item,o => o.text === "No wallpaper set")
                driver.check(wallpaperLabel && wallpaperLabel.parent.parent.color.a >= 0.6,"wallpaper text has sufficient worst-case white-image scrim")
                driver.check(style.item.contentHeight > style.item.height,"Customisation scroll content")
                driver.check(driver.walk(page,o => o.currentIndex === 1 && typeof o.setCurrentIndex === "function"),"nav selects Customisation")
                driver.walk(page,o => o.buttonText === "Interface & Apps").click()
                driver.phase=2
            } else if (driver.phase === 3) {
                if (!style.item || !style.item.failed) return
                driver.check(DesktopThemeSettings.refreshCount === 2,"retry recreates actual wrapper")
                console.log("SETTINGS_PERSONALISATION_PASS child Loader.Error surfaced + real retry")
                Qt.quit()
            } else {
                driver.check(iface.item===driver.interfacePage && style.item===driver.stylePage,"tab navigation retains real pages")
                driver.check(driver.walk(page,o => o.currentIndex === 0 && typeof o.setCurrentIndex === "function"),"nav returns to Interface")
                console.log("SETTINGS_PERSONALISATION_PASS real Interface + seven theme sections + cached tab navigation")
                Qt.quit()
            }
        } catch(e) {console.error("SETTINGS_PERSONALISATION_FAIL " + e);Qt.quit()}
    }}
}
'''


@pytest.mark.parametrize("scenario", ["normal", "scanning", "section-error"])
@pytest.mark.parametrize("host", ["settings.qml", "modules/ii/overlay/settingsMenu/SettingsMenu.qml"])
def test_real_personalisation_subpages_and_navigation(scenario, host):
    with tempfile.TemporaryDirectory(prefix="settings-personalisation-") as temp:
        root = Path(temp)
        fixture(root, scenario, host)
        env = {**os.environ, "HOME": str(root), "QT_QPA_PLATFORM": "offscreen", "QSG_RHI_BACKEND": "software",
               "QT_QUICK_CONTROLS_STYLE": "Material", "II_STANDALONE_APP": "1", "II_SETTINGS_APP": "1",
               "XDG_CONFIG_HOME": str(root / "config"), "XDG_STATE_HOME": str(root / "state"),
               "XDG_CACHE_HOME": str(root / "cache")}
        env.pop("WAYLAND_DISPLAY", None)
        try:
            result = subprocess.run(["qs", "-p", str(root), "--no-color"], env=env, text=True, capture_output=True, timeout=15)
        except subprocess.TimeoutExpired as exc:
            raise AssertionError((exc.stdout or b"").decode() + (exc.stderr or b"").decode()) from exc
        output = result.stdout + result.stderr
        assert "SETTINGS_PERSONALISATION_PASS" in output, output
        if scenario == "section-error":
            assert 'DesktopThemeStyleHubSection.qml' in output and 'File not found' in output, output
        for error in ("TypeError", "ReferenceError", "Binding loop", "Error:"):
            assert error not in output, output
        if scenario != "section-error":
            assert "WARN scene:" not in output, output
