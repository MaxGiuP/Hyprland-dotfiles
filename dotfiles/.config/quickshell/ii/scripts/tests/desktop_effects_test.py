"""Regression tests for desktop effect presets; no compositor required."""
import importlib.util
from pathlib import Path
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "hyprland" / "desktop_effects.py"


class DesktopEffectsTests(unittest.TestCase):
    def load_module(self):
        self.assertTrue(SCRIPT.exists(), "Desktop effects controller has not been implemented")
        spec = importlib.util.spec_from_file_location("desktop_effects", SCRIPT)
        assert spec is not None and spec.loader is not None
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_balanced_and_full_glass_keep_motion(self):
        module = self.load_module()
        for preset, expected in [("balanced", (7, 3)), ("fullGlass", (13, 5))]:
            commands = module.build_commands(preset, False, "#a1b2c3")
            self.assertIn(f"hl.config({{decoration = {{blur = {{size = {expected[0]}, passes = {expected[1]}}}}}}})", commands)
            self.assertIn('require("hyprland.game_mode").set_desktop_motion(true)', commands)
            self.assertIn('hl.config({general = {col = {active_border = "rgba(a1b2c3dd)"}}})', commands)

    def test_commands_execute_with_lua_configuration_parser(self):
        import subprocess
        commands = self.load_module().build_commands("balanced", False, "#a1b2c3")
        result = subprocess.run(["lua", "-"], input="""hl = {config = function(value) assert(type(value) == 'table') end}
package.preload["hyprland.game_mode"] = function()
    return {set_desktop_motion = function(enabled) assert(enabled == true) end}
end
""" + "\n".join(commands), text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_reduce_motion_is_explicit_not_a_preset_side_effect(self):
        commands = self.load_module().build_commands("balanced", True, "#a1b2c3")
        self.assertIn('require("hyprland.game_mode").set_desktop_motion(false)', commands)

    def test_invalid_preset_and_colour_cannot_inject_commands(self):
        commands = self.load_module().build_commands("unknown; exec bad", False, "#fff; exec bad")
        self.assertIn("hl.config({decoration = {blur = {size = 7, passes = 3}}})", commands)
        self.assertIn('hl.config({general = {col = {active_border = "rgba(89b4fadd)"}}})', commands)
        self.assertFalse(any("exec bad" in command for command in commands))

    def test_secondary_accent_builds_gradient_border(self):
        module = self.load_module()
        commands = module.build_commands("balanced", False, "#c3c6d6", "#c1c6dd")
        self.assertIn('hl.config({general = {col = {active_border = {colors = {"rgba(c3c6d6ee)", "rgba(c1c6dd99)"}, angle = 45}}}})', commands)
        bad = module.build_commands("balanced", False, "#c3c6d6", "#bad; exec oops")
        self.assertIn('hl.config({general = {col = {active_border = "rgba(c3c6d6dd)"}}})', bad)
        self.assertFalse(any("exec oops" in command for command in bad))


if __name__ == "__main__":
    unittest.main()
