"""Verify fixed-width calculations with the same JS engine used by Qt Quick."""
import json
from pathlib import Path
import random
import unittest

from PySide6.QtCore import QCoreApplication
from PySide6.QtQml import QJSEngine

APP = QCoreApplication.instance() or QCoreApplication([])
SOURCE = Path(__file__).resolve().parents[2] / "modules/ii/sidebarLeft/calculator/Programmer.js"


class Programmer(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.engine = QJSEngine()
        result = cls.engine.evaluate(SOURCE.read_text() + """
            function runKeys(keys) {
                let s = create(), record = null;
                for (const key of keys) record = press(s, key);
                const output = view(JSON.parse(JSON.stringify(s)));
                output.record = record;
                return JSON.stringify(output);
            }
        """)
        if result.isError():
            raise ValueError(result.toString())

    def calc(self, *keys):
        result = self.engine.evaluate("runKeys(" + json.dumps(keys) + ")")
        self.assertFalse(result.isError(), result.toString())
        return json.loads(result.toString())

    def test_implicit_multiplication(self):
        self.assertEqual(self.calc(*"2(3+4)=")["result"], "14")
        self.assertEqual(self.calc(*"(2+3)(4-1)=")["result"], "15")
        self.assertEqual(self.calc(*"2+(3*4)=")["result"], "14")

    def test_qword(self):
        v = self.calc(*"9223372036854775807", "+", "1", "=")
        self.assertEqual(v["result"], "-9223372036854775808")
        self.assertEqual(v["hex"], "8000000000000000")
        self.assertEqual(v["bin"], "1" + "0" * 63)
        self.assertEqual(v["oct"], "1000000000000000000000")
        self.assertEqual(v["record"]["out"], v["result"])
        self.assertIn("+", v["record"]["expr"])
        self.assertEqual(self.calc("bit:63", "bit:0")["hex"], "8000000000000001")
        self.assertEqual(self.calc("base:16", *("F" * 16))["dec"], "-1")

    def test_input_and_switches(self):
        self.assertEqual(self.calc("base:2", "1", "A", "9", "1")["result"], "11")
        self.assertEqual(self.calc("base:8", "1", "8", "7")["result"], "17")
        self.assertEqual(self.calc("base:16", "F", "C", "bs", "A")["result"], "FA")
        self.assertEqual(self.calc("width:8", *"127", "7")["result"], "127")
        self.assertEqual(self.calc("width:8", "base:16", "F", "F", "width:16")["result"], "FFFF")
        self.assertEqual(self.calc("width:8", "bit:8", "bit:-1")["result"], "0")
        self.assertEqual(self.calc("1", "5", "+", "base:16", "A", "=", "base:10")["result"], "25")
        self.assertEqual(self.calc("base:16", "F", "F", "width:8", "base:10")["result"], "-1")
        self.assertEqual(self.calc("width:8", "bit:7", "shr", "1", "=")["hex"], "C0")
        self.assertEqual(self.calc("width:8", "bit:7", "ushr", "1", "=")["hex"], "40")

    def test_repeat_parentheses_and_recovery(self):
        self.assertEqual(self.calc(*"2+3*4=")["result"], "14")
        self.assertEqual(self.calc(*"(2+3)*4=")["result"], "20")
        self.assertEqual(self.calc(*"((2+3)*4)=")["result"], "20")
        self.assertEqual(self.calc(*"5+", "sign", "2", "=")["result"], "3")
        self.assertEqual(self.calc(*"2+3==")["result"], "8")
        self.assertEqual(self.calc(*"2+*3=")["result"], "6")
        self.assertEqual(self.calc(*"2+3", "ce", "4", "=")["result"], "6")
        self.assertEqual(self.calc(*"1/0=")["error"], "Cannot divide by zero")
        self.assertEqual(self.calc(*"1/0=5+2=")["result"], "7")
        self.assertEqual(self.calc("1", "0", "sign", "mod", "3", "=")["dec"], "-1")
        self.assertEqual(self.calc("width:8", "base:16", "8", "0", "/", "F", "F", "=")["dec"], "-128")

    def test_memory_paste_and_carry(self):
        self.assertEqual(self.calc("paste:0xFF", "ms", "clear", "mr", "m+", "mr")["result"], "510")
        self.assertFalse(self.calc("ms", "mc")["memory"])
        self.assertEqual(self.calc("base:16", "paste:ABCD 1234")["result"], "ABCD1234")
        self.assertEqual(self.calc("width:8", "paste:-128")["result"], "-128")
        self.assertEqual(self.calc("width:8", "sign", *"128")["result"], "-128")
        self.assertEqual(self.calc("width:8", "1", "sign", "2", "bs")["result"], "-1")
        self.assertEqual(self.calc("base:16", "paste:0B")["result"], "B")
        self.assertEqual(self.calc("base:16", "paste:0BAD")["result"], "BAD")
        self.assertTrue(self.calc("paste:1;evil()")["error"])
        self.assertTrue(self.calc("width:8", "paste:300")["error"])
        v = self.calc("width:8", "bit:7", "rcl")
        self.assertEqual((v["carry"], v["result"]), (1, "0"))
        self.assertEqual(self.calc("width:8", "bit:7", "rcl", "rcr")["result"], "-128")
        self.assertEqual(self.calc("width:8", "bit:7", "rol")["result"], "1")
        self.assertEqual(self.calc("width:8", "1", "ror")["result"], "-128")
        self.assertEqual(self.calc("width:8", "not")["result"], "-1")

    def test_fixed_width_against_python(self):
        rng = random.Random(84102)
        for width in (8, 16, 32, 64):
            mask = (1 << width) - 1
            for _ in range(20):
                x, y = rng.getrandbits(width), rng.getrandbits(width) or 1
                a = x if x < (1 << (width - 1)) else x - (1 << width)
                b = y if y < (1 << (width - 1)) else y - (1 << width)
                q = abs(a) // abs(b) * (-1 if (a < 0) != (b < 0) else 1)
                keys = ("width:" + str(width), "base:16", "paste:" + format(x, "X"))
                for op, value in {"+": x+y, "-": x-y, "*": x*y, "/": q, "mod": a-q*b,
                                  "and": x&y, "or": x|y, "xor": x^y,
                                  "nand": ~(x&y), "nor": ~(x|y)}.items():
                    v = self.calc(*keys, op, "paste:" + format(y, "X"), "=")
                    self.assertFalse(v["error"])
                    self.assertEqual(v["hex"], format(value & mask, "X"), (width, a, op, b))
                shift = rng.randrange(width)
                for op, value in {"shl": x<<shift, "shr": a>>shift, "ushr": x>>shift}.items():
                    v = self.calc(*keys, op, "paste:" + format(shift, "X"), "=")
                    self.assertEqual(v["hex"], format(value & mask, "X"))


if __name__ == "__main__":
    unittest.main()
