"""Tests for Material You GTK4/media app and Qt palette theming."""
from __future__ import annotations

import json
import os
import re
import subprocess
from pathlib import Path

import pytest

COLORS_DIR = Path(__file__).resolve().parents[1]
APPLY_GTK = COLORS_DIR / "applygtk.sh"
APPLY_QT = COLORS_DIR / "apply_qt_kde.py"


LIGHT_PALETTE = {
    "background": "#f9f9ff",
    "surface": "#f9f9ff",
    "surface_bright": "#f9f9ff",
    "surface_dim": "#d9dae0",
    "surface_variant": "#e0e2ec",
    "surface_container_lowest": "#ffffff",
    "surface_container_low": "#f3f3fa",
    "surface_container": "#ededf4",
    "surface_container_high": "#e7e8ee",
    "surface_container_highest": "#e1e2e9",
    "on_background": "#191c20",
    "on_surface": "#191c20",
    "on_surface_variant": "#43474e",
    "primary": "#3e5f90",
    "on_primary": "#ffffff",
    "primary_container": "#d5e3ff",
    "on_primary_container": "#001c3b",
    "primary_fixed": "#d5e3ff",
    "primary_fixed_dim": "#a7c8ff",
    "on_primary_fixed": "#001c3b",
    "on_primary_fixed_variant": "#244777",
    "inverse_primary": "#a7c8ff",
    "inverse_surface": "#2e3035",
    "inverse_on_surface": "#f0f0f7",
    "secondary": "#555f71",
    "on_secondary": "#ffffff",
    "secondary_container": "#d9e3f8",
    "on_secondary_container": "#121c2b",
    "secondary_fixed": "#d9e3f8",
    "secondary_fixed_dim": "#bdc7dc",
    "on_secondary_fixed": "#121c2b",
    "on_secondary_fixed_variant": "#3d4758",
    "tertiary": "#6e5676",
    "on_tertiary": "#ffffff",
    "tertiary_container": "#f8d8fe",
    "on_tertiary_container": "#27132f",
    "tertiary_fixed": "#f8d8fe",
    "tertiary_fixed_dim": "#dbbde2",
    "on_tertiary_fixed": "#27132f",
    "on_tertiary_fixed_variant": "#553e5d",
    "outline": "#74777f",
    "outline_variant": "#c4c6cf",
    "error": "#ba1a1a",
    "on_error": "#ffffff",
    "error_container": "#ffdad6",
    "on_error_container": "#410002",
    "darkmode": False,
}

DARK_PALETTE = {
    "background": "#111318",
    "surface": "#111318",
    "surface_bright": "#37393e",
    "surface_dim": "#111318",
    "surface_variant": "#43474e",
    "surface_container_lowest": "#0c0e13",
    "surface_container_low": "#191c20",
    "surface_container": "#1d2024",
    "surface_container_high": "#282a2f",
    "surface_container_highest": "#33353a",
    "on_background": "#e2e2e9",
    "on_surface": "#e2e2e9",
    "on_surface_variant": "#c4c6cf",
    "primary": "#a7c8ff",
    "on_primary": "#06305f",
    "primary_container": "#244777",
    "on_primary_container": "#d5e3ff",
    "inverse_primary": "#3e5f90",
    "inverse_surface": "#e2e2e9",
    "inverse_on_surface": "#2e3035",
    "secondary": "#bdc7dc",
    "on_secondary": "#273141",
    "secondary_container": "#3d4758",
    "on_secondary_container": "#d9e3f8",
    "tertiary": "#dbbde2",
    "on_tertiary": "#3d2846",
    "tertiary_container": "#553e5d",
    "on_tertiary_container": "#f8d8fe",
    "outline": "#8d9199",
    "outline_variant": "#43474e",
    "error": "#ffb4ab",
    "on_error": "#690005",
    "error_container": "#93000a",
    "on_error_container": "#ffdad6",
    "darkmode": True,
}


def _luminance(hex_color: str) -> float:
    hx = hex_color.lstrip("#")
    ch = [int(hx[i : i + 2], 16) / 255.0 for i in (0, 2, 4)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in ch]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def _make_env(tmp_path: Path, palette: dict) -> dict[str, str]:
    cfg = tmp_path / "config"
    state = tmp_path / "state"
    gen = state / "quickshell" / "user" / "generated"
    gen.mkdir(parents=True)
    (gen / "colors.json").write_text(json.dumps(palette, indent=2))
    (cfg / "qt6ct").mkdir(parents=True)
    (cfg / "qt6ct" / "qt6ct.conf").write_text("[Appearance]\nstyle=kvantum\n")
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    for tool in ("gsettings", "systemctl", "pkill"):
        p = fake_bin / tool
        p.write_text("#!/bin/sh\nexit 0\n")
        p.chmod(0o755)
    env = dict(os.environ)
    env.update(
        HOME=str(tmp_path / "home"),
        XDG_CONFIG_HOME=str(cfg),
        XDG_STATE_HOME=str(state),
        XDG_DATA_HOME=str(tmp_path / "data"),
        PATH=f"{fake_bin}:{env['PATH']}",
    )
    (tmp_path / "home").mkdir()
    return env


@pytest.mark.parametrize("name,palette", [("light", LIGHT_PALETTE), ("dark", DARK_PALETTE)])
def test_applygtk_generates_valid_gtk4_css(tmp_path: Path, name: str, palette: dict) -> None:
    env = _make_env(tmp_path, palette)
    res = subprocess.run(["bash", str(APPLY_GTK)], env=env, capture_output=True, text=True, check=True)
    assert res.returncode == 0
    gtk4_css = tmp_path / "config" / "gtk-4.0" / "gtk.css"
    assert gtk4_css.exists(), f"missing gtk.css for {name}"
    text = gtk4_css.read_text()

    # Validate with GTK4 CssProvider (0 parsing errors).
    check = subprocess.run(
        [
            "python3",
            "-c",
            (
                "import sys, gi; gi.require_version('Gtk', '4.0'); "
                "from gi.repository import Gtk; "
                "errs=[]; p=Gtk.CssProvider(); "
                "p.connect('parsing-error', lambda prov, sec, err: errs.append((sec.get_start_location().lines+1, err.message))); "
                "p.load_from_path(sys.argv[1]); "
                "print('\\n'.join(f'line {l}: {m}' for l,m in errs)); "
                "sys.exit(1 if errs else 0)"
            ),
            str(gtk4_css),
        ],
        capture_output=True,
        text=True,
    )
    assert check.returncode == 0, f"GTK4 CSS parse errors ({name}):\n{check.stdout}\n{check.stderr}"

    # No bare label { color: ... } or image { color: ... } clobbering pills/HUD.
    assert not re.search(r"(?m)^label\s*\{", text)
    assert not re.search(r"(?m)^image\s*\{", text)

    # Showtime HUD & media rules present.
    assert "#video-page popover > contents" in text
    assert "scale.overlaid trough > highlight" in text
    assert "button.overlaid" in text

    # Celluloid unified media viewer rules present.
    assert "celluloid-video-area" in text
    assert ".control-box.osd.undocked" in text

    # applygtk.sh must unset GTK_THEME rather than setting empty string GTK_THEME=.
    applygtk_src = APPLY_GTK.read_text()
    assert "unset-environment GTK_THEME" in applygtk_src
    assert "set-environment GTK_THEME=" not in applygtk_src

    # Dark media query must always carry dark surfaces even in light desktop mode.
    m = re.search(r"@media \(prefers-color-scheme: dark\)\s*\{(.+?)\n\}", text, flags=re.DOTALL)
    assert m, "missing prefers-color-scheme: dark block"
    dark_block = m.group(1)
    bg_match = re.search(r"--window-bg-color:\s*(#[0-9a-fA-F]{6})", dark_block)
    assert bg_match, "missing --window-bg-color inside dark media block"
    assert _luminance(bg_match.group(1)) < 0.15, f"dark media window bg is too bright: {bg_match.group(1)}"


def test_apply_qt_kde_light_mode_qtct_roles(tmp_path: Path) -> None:
    env = _make_env(tmp_path, LIGHT_PALETTE)
    subprocess.run(["python3", str(APPLY_QT)], env=env, check=True)
    conf = tmp_path / "config" / "qt6ct" / "colors" / "material-you.conf"
    assert conf.exists()
    active_line = next(line for line in conf.read_text().splitlines() if line.startswith("active_colors="))
    roles = [r.strip().lower() for r in active_line.split("=", 1)[1].split(",")]
    assert len(roles) == 21
    # Role 4 = Dark, Role 11 = Shadow — neither should be pure white.
    assert roles[4] != "#ffffffff", f"Qt Dark role should not be white: {roles[4]}"
    assert roles[11] != "#ffffffff", f"Qt Shadow role should not be white: {roles[11]}"


def test_apply_qt_kde_updates_gwenviewrc(tmp_path: Path) -> None:
    env = _make_env(tmp_path, LIGHT_PALETTE)
    subprocess.run(["python3", str(APPLY_QT)], env=env, check=True)
    gwenviewrc = tmp_path / "config" / "gwenviewrc"
    assert gwenviewrc.exists()
    text = gwenviewrc.read_text()
    assert "[UiSettings]" in text
    assert "ColorScheme=MaterialYouDynamic" in text
    assert "[GeneralView]" in text
    assert "ListVideos=true" in text
    assert "AutoplayVideos=true" in text


def test_patched_materialyou_gresource_has_zero_parse_errors(tmp_path: Path) -> None:
    whitesur_gres = Path("/usr/share/themes/WhiteSur-Dark/gtk-4.0/gtk.gresource")
    if not whitesur_gres.is_file():
        pytest.skip("WhiteSur-Dark GTK4 gresource not installed")

    env = _make_env(tmp_path, LIGHT_PALETTE)
    subprocess.run(["bash", str(APPLY_GTK)], env=env, check=True)

    patched_gres = tmp_path / "home" / ".themes" / "MaterialYou" / "gtk-4.0" / "gtk.gresource"
    assert patched_gres.is_file(), "missing patched MaterialYou gtk.gresource"

    check_script = (
        "import sys, gi\n"
        "gi.require_version('Gtk', '4.0')\n"
        "gi.require_version('Gio', '2.0')\n"
        "from gi.repository import Gio, Gtk\n"
        "gres_path, css_dir = sys.argv[1], sys.argv[2]\n"
        "res = Gio.Resource.load(gres_path)\n"
        "Gio.resources_register(res)\n"
        "errs = []\n"
        "for name in ('gtk.css', 'gtk-dark.css'):\n"
        "    path = f'{css_dir}/{name}'\n"
        "    p = Gtk.CssProvider()\n"
        "    p.connect('parsing-error', lambda prov, sec, err, cp=path: errs.append((cp, sec.get_start_location().lines+1, err.message)))\n"
        "    p.load_from_path(path)\n"
        "print('\\n'.join(f'{p}:{l}: {m}' for p, l, m in errs))\n"
        "sys.exit(1 if errs else 0)\n"
    )
    # Patched GResource CSS must have zero parse errors.
    check = subprocess.run(
        ["python3", "-c", check_script, str(patched_gres), str(patched_gres.parent)],
        capture_output=True,
        text=True,
    )
    assert check.returncode == 0, f"Patched GResource CSS errors:\n{check.stdout}\n{check.stderr}"
    assert "Theme parser error" not in check.stderr, check.stderr


@pytest.mark.parametrize("name,palette", [("light", LIGHT_PALETTE), ("dark", DARK_PALETTE)])
def test_applygtk_popovers_and_main_windows_are_opaque(tmp_path: Path, name: str, palette: dict) -> None:
    env = _make_env(tmp_path, palette)
    subprocess.run(["bash", str(APPLY_GTK)], env=env, capture_output=True, text=True, check=True)
    gtk4_css = (tmp_path / "config" / "gtk-4.0" / "gtk.css").read_text()

    # popover > contents must paint opaque @popover_bg_color (never transparent).
    pop_match = re.search(
        r"popover\s*>\s*contents\s*,\s*popover\.menu\s*>\s*contents[^}]*\{([^}]*)\}",
        gtk4_css,
        flags=re.DOTALL,
    )
    assert pop_match, f"missing popover > contents rule ({name})"
    pop_body = pop_match.group(1)
    assert "@popover_bg_color" in pop_body, pop_body
    assert "background: transparent" not in pop_body, pop_body
    assert "background-color: transparent" not in pop_body, pop_body

    # Outer popover wrapper stays transparent so shadow/arrow margins have no square halo.
    outer_match = re.search(r"popover,\s*popover\.background,\s*popover:backdrop\s*\{([^}]*)\}", gtk4_css, flags=re.DOTALL)
    assert outer_match and "background-color: transparent" in outer_match.group(1)

    # window.main-window must be included in opaque window background styling.
    assert "window.main-window" in gtk4_css
    assert "window:not(.main-window)" not in gtk4_css

    # libadwaita dialog-host scrim container stays transparent while sheets are opaque.
    assert "dialog-host > dialog.background" in gtk4_css
    assert "dialog-host > dialog.background sheet" in gtk4_css
    assert "dialog-host > dialog.alert sheet" in gtk4_css

    # GTK3 popover/popup windows must also carry an explicit opaque surface rule.
    gtk3_colors = (tmp_path / "config" / "gtk-3.0" / "quickshell" / "colors.css").read_text()
    assert "window.popup.csd" in gtk3_colors
    assert "popover.background" in gtk3_colors


def test_apply_qt_kde_enforces_opaque_kvantum_flags(tmp_path: Path) -> None:
    env = _make_env(tmp_path, DARK_PALETTE)
    kv_dir = tmp_path / "config" / "Kvantum" / "MaterialAdw"
    kv_dir.mkdir(parents=True)
    kv_conf = kv_dir / "MaterialAdw.kvconfig"
    kv_conf.write_text(
        "[%General]\n"
        "translucent_windows=true\n"
        "blurring=true\n"
        "popup_blurring=true\n"
        "reduce_window_opacity=25\n"
        "reduce_menu_opacity=20\n\n"
        "[GeneralColors]\n"
        "window.color=#000000\n"
        "base.color=#000000\n"
        "alt.base.color=#000000\n"
        "button.color=#000000\n"
        "light.color=#000000\n"
        "mid.light.color=#000000\n"
        "dark.color=#000000\n"
        "mid.color=#000000\n"
        "highlight.color=#000000\n"
        "inactive.highlight.color=#000000\n"
        "text.color=#000000\n"
        "window.text.color=#000000\n"
        "button.text.color=#000000\n"
        "disabled.text.color=#000000\n"
        "tooltip.text.color=#000000\n"
        "highlight.text.color=#000000\n"
        "link.color=#000000\n"
        "link.visited.color=#000000\n"
        "progress.indicator.text.color=#000000\n\n"
        "[Hacks]\n"
        "transparent_dolphin_view=true\n"
        "transparent_pcmanfm_sidepane=true\n"
        "transparent_pcmanfm_view=true\n"
        "opaque_colors=false\n"
    )
    subprocess.run(["python3", str(APPLY_QT)], env=env, check=True)
    text = kv_conf.read_text()
    for expected in (
        "translucent_windows=false",
        "blurring=false",
        "popup_blurring=false",
        "reduce_window_opacity=0",
        "reduce_menu_opacity=0",
        "transparent_dolphin_view=false",
        "transparent_pcmanfm_sidepane=false",
        "transparent_pcmanfm_view=false",
        "opaque_colors=true",
    ):
        assert expected in text, f"missing {expected} in:\n{text}"
