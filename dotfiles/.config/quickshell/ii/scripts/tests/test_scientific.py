"""Run the production calculator engine in the same JS runtime as Qt Quick."""
import json
from pathlib import Path
import unittest

from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine


SOURCE = Path(__file__).resolve().parents[2] / "modules/ii/sidebarLeft/calculator/Scientific.js"


class CalculatorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QCoreApplication.instance() or QCoreApplication([])
        cls.engine = QJSEngine()
        result = cls.engine.evaluate(SOURCE.read_text(), str(SOURCE))
        if result.isError():
            raise AssertionError(result.toString())

    def run_keys(self, keys, scientific=True):
        expression = '''(function() {
            var state = create(%s), events = [];
            for (var key of %s) {
                var event = press(state, key);
                if (event) events.push(event);
                state = JSON.parse(JSON.stringify(state));
            }
            return JSON.stringify([view(state), events]);
        })()''' % (json.dumps(scientific), json.dumps(keys))
        result = self.engine.evaluate(expression)
        self.assertFalse(result.isError(), result.toString())
        state, self.events = json.loads(result.toString())
        return state

    def check(self, keys, expected, scientific=True):
        state = self.run_keys(keys, scientific)
        self.assertFalse(state["error"], (keys, state))
        self.assertEqual(state["result"], expected, keys)

    def test_order_and_parentheses(self):
        self.check(list("2+3*4="), "14")
        self.check(list("2+3*4="), "20", False)
        self.check(list("2*(3+4)="), "14")
        self.check(list("(2+3)(4-1)="), "15")
        self.check(list("5*(3+(2*2)="), "35")
        self.check(list("6+*3="), "18")
        self.check(list("2*(3+4)") + ["square", "="], "98")

    def test_repeat_and_fresh_input(self):
        self.check(list("3+2==="), "9")
        self.assertEqual([rec["out"] for rec in self.events], ["5", "7", "9"])
        self.assertTrue(all(rec["expr"] for rec in self.events))
        self.check(list("3+2=9"), "9")
        self.check(list("4+2=*3="), "18")
        self.check(list("4+="), "8")
        self.check(["2", "square", "5"], "5")
        self.check(["5", "+", "3", "ce", "2", "="], "7")
        self.check(["5", "+", "3", "bs", "7", "="], "12")
        self.check(["0", "sign", "5"], "-5")

    def test_percent(self):
        for expression, answer in [("200+10%=", "220"), ("200-10%=", "180"),
                                   ("200*10%=", "20"), ("200/10%=", "2000")]:
            self.check(list(expression), answer, False)
        self.check(list("10%"), "0.1")

    def test_scientific(self):
        for sequence, answer in [
            ("2 pow 1 0 =", "1024"), ("2 7 root 3 =", "3"), ("8 logbase 2 =", "3"),
            ("1 0 0 log", "2"), ("e ln", "1"), ("1 0 mod 3 =", "1"),
            ("5 fact", "120"), ("0 fact", "1"), ("8 sign cbrt", "-2"),
            ("2 exp10", "100"), ("4 exp2", "16"), ("0 expe", "1"),
            ("2 inv", "0.5"), ("3 sign abs", "3"), ("1 . 5 dms", "1.3"),
            ("1 . 3 degrees", "1.5"), ("2 . 2 floor", "2"), ("1 . 1 ceil", "2"),
            ("3 . 7 round", "4"), ("4 sqrt", "2"), ("2 cube", "8"),
            ("3 0 sin square", "0.25"), ("4 + 2 square =", "8"),
        ]:
            self.check(sequence.split(), answer)

    def test_angle_modes_and_inverses(self):
        self.check(["0", "acot"], "90")
        self.check(["1", "sign", "acot"], "135")
        self.check(["3", "0", "sin"], "0.5")
        self.check(["9", "0", "cos"], "0")
        self.check(["1", "asin"], "90")
        self.check(["angle", "angle", "1", "0", "0", "sin"], "1")
        self.check(["angle", "pi", "sin"], "0")
        self.check(["angle", "angle", "angle", "4", "5", "tan"], "1")
        for op in ("sin", "cos", "tan", "sec", "csc", "cot", "sinh", "cosh",
                   "tanh", "sech", "csch", "coth"):
            state = self.run_keys(["1", op, "a" + op])
            self.assertFalse(state["error"], op)
            self.assertAlmostEqual(float(state["result"]), 1, places=9, msg=op)
        self.assertTrue(0 <= float(self.run_keys(["rand"])["result"]) < 1)

    def test_edit_and_notation(self):
        self.check(list("0.1+0.2="), "0.3")
        self.check([".", "5", ".", "0", "bs"], "0.5")
        self.check(["1", "exp", "sign", "3", "="], "0.001")
        self.check(["1", ".", "5", "exp", "2", "="], "150")
        self.check(["2", "sign", "exp", "2", "="], "-200")
        self.check(["5", "exp", "bs", "1", "="], "51")
        value = self.run_keys(["1", "0", "0", "fe"])
        self.assertTrue(value["fe"])
        self.assertIn("e", value["result"].lower())
        self.assertEqual(float(value["result"]), 100)
        self.assertFalse(self.run_keys(["1", "0", "0", "fe", "fe"])["fe"])
        self.assertIn("+", self.run_keys(["2", "+", "3"])["expression"])

    def test_decimal_edges(self):
        self.check(list("0.1+0.2-0.3="), "0")
        self.check(list("0.1*3-0.3="), "0")
        self.check(["0", ".", "3", "mod", "0", ".", "1", "="], "0")
        self.check(["fe", "1", "exp", "sign"], "1e-0")
        self.check(["paste:200+10%"], "220", False)
        self.check(["paste:200+10%"], "200.1")
        self.assertEqual(self.run_keys(["paste:1.7976931348623157e308"])["result"],
                         "1.7976931348623157e+308")

    def test_memory(self):
        self.check(["4", "ms", "clear", "mr", "*", "3", "="], "12")
        self.check(["5", "ms", "4", "m+", "2", "m-", "mr"], "7")
        self.check(["2", "ms", "3", "+", "mr", "="], "5")
        self.assertTrue(self.run_keys(["8", "ms", "clear"])["memory"])
        self.assertFalse(self.run_keys(["8", "ms", "mc"])["memory"])

    def test_errors_and_recovery(self):
        for keys in [list("1/0="), ["4", "sign", "sqrt"], ["9", "0", "tan"],
                     ["0", "ln"], ["1", "7", "1", "fact"], ["2", "asin"],
                     ["1", "mod", "0", "="], ["1", "exp", "9", "9", "9", "="]]:
            state = self.run_keys(keys)
            self.assertTrue(state["error"], (keys, state))
            self.assertFalse(self.events)
            self.check(keys + ["clear", "7"], "7")
            self.check(keys + ["2"], "2")

    def test_paste(self):
        self.check(["2", "*", "paste:3+4", "="], "14")
        self.assertEqual(self.events[-1]["expr"], "2 × (3+4)")
        self.check(["paste:-12.5", "+", "2", "="], "-10.5")
        self.check(["paste:2 + 3 × 4", "="], "14")
        self.check(["paste:sin(30)+sqrt(9)", "="], "3.5")
        self.check(["paste:1.2e-3"], "0.0012")
        self.check(["1", "+", "paste:3", "="], "4")
        for text in ["Math.random()", "alert(3)", "1;2", "(1", "1+", "10" * 9999]:
            self.assertTrue(self.run_keys(["paste:" + text])["error"], text[:40])


if __name__ == "__main__":
    unittest.main()
