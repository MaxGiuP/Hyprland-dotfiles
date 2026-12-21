#!/usr/bin/python -E
import argparse
import re
import os
from pathlib import Path
from typing import List

TITLE_REGEX = "#+!"
HIDE_COMMENT = "[hidden]"
COMMENT_BIND_PATTERN = "#/#"
LUA_BIND = re.compile(r"^\s*(bind|raw_bind|h\.bind)\s*\(")
LEGACY_BIND = re.compile(r"^\s*bind[a-z]*\s*=")


class KeyBinding(dict):
    def __init__(self, mods, key, dispatcher, params, comment) -> None:
        self["mods"] = mods
        self["key"] = key
        self["dispatcher"] = dispatcher
        self["params"] = params
        self["comment"] = comment


class Section(dict):
    def __init__(self, children, keybinds, name) -> None:
        self["children"] = children
        self["keybinds"] = keybinds
        self["name"] = name


def read_content(path: str) -> str:
    if (not os.access(os.path.expanduser(os.path.expandvars(path)), os.R_OK)):
        return ("error")
    with open(os.path.expanduser(os.path.expandvars(path)), "r") as file:
        return file.read()


def logical_comment_line(line: str) -> str:
    stripped = line.strip()
    if stripped.startswith("--"):
        return stripped[2:].lstrip()
    return line


def lua_long_bracket_end(text: str, index: int) -> str | None:
    if index >= len(text) or text[index] != "[":
        return None
    pos = index + 1
    while pos < len(text) and text[pos] == "=":
        pos += 1
    if pos < len(text) and text[pos] == "[":
        return "]" + text[index + 1:pos] + "]"
    return None


def find_lua_call_end(text: str, open_paren: int) -> int:
    depth = 0
    quote = None
    escape = False
    long_end = None
    i = open_paren
    while i < len(text):
        if long_end:
            if text.startswith(long_end, i):
                i += len(long_end)
                long_end = None
                continue
            i += 1
            continue
        ch = text[i]
        if quote:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == quote:
                quote = None
            i += 1
            continue
        candidate = lua_long_bracket_end(text, i)
        if candidate:
            long_end = candidate
            i += len(candidate) - 1
            continue
        if ch in ("'", '"'):
            quote = ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def split_lua_args(text: str) -> List[str]:
    args = []
    start = 0
    depth = 0
    quote = None
    escape = False
    long_end = None
    i = 0
    while i < len(text):
        if long_end:
            if text.startswith(long_end, i):
                i += len(long_end)
                long_end = None
                continue
            i += 1
            continue
        ch = text[i]
        if quote:
            if escape:
                escape = False
            elif ch == "\\":
                escape = True
            elif ch == quote:
                quote = None
            i += 1
            continue
        candidate = lua_long_bracket_end(text, i)
        if candidate:
            long_end = candidate
            i += len(candidate) - 1
            continue
        if ch in ("'", '"'):
            quote = ch
        elif ch in "({[":
            depth += 1
        elif ch in ")}]":
            depth -= 1
        elif ch == "," and depth == 0:
            args.append(text[start:i].strip())
            start = i + 1
        i += 1
    args.append(text[start:].strip())
    return args


def decode_lua_string(value: str) -> str:
    value = value.strip()
    long_match = re.match(r'^\[(=*)\[(.*)\]\1\]$', value)
    if long_match:
        return long_match.group(2)
    if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
        # Preserve UTF-8 text, including non-ASCII shortcut descriptions.
        return re.sub(r"""\\([\\"'])""", r"\1", value[1:-1])
    if value == "nil":
        return ""
    return value


def get_lua_option_description(options: str) -> str:
    match = re.search(r'description\s*=\s*(\[(=*)\[.*?\]\2\]|"([^"\\]|\\.)*"|\'([^\'\\]|\\.)*\')', options)
    if not match:
        return ""
    return decode_lua_string(match.group(1))


def parse_mods(modstring: str, swap: bool = False) -> List[str]:
    if not modstring:
        return []
    modstring = modstring.replace("+", " ")
    display_names = {
        "SUPER": "Super",
        "CTRL": "Ctrl",
        "CONTROL": "Ctrl",
        "ALT": "Alt",
        "SHIFT": "Shift",
    }
    # Mirror keybinds.lua's local wrapper. raw_bind and user files bypass it.
    if swap and "Super" in modstring:
        has_alt = "Alt" in modstring or "ALT" in modstring
        has_ctrl = "Ctrl" in modstring or "CTRL" in modstring
        if has_alt != has_ctrl:
            display_names.update(ALT="Ctrl", CTRL="Alt")
    return [display_names.get(part.upper(), part) for part in modstring.split() if part]


def autogenerate_comment(dispatcher: str, params: str = "") -> str:
    match dispatcher:

        case "resizewindow":
            return "Resize window"

        case "movewindow":
            if(params == ""):
                return "Move window"
            else:
                return "Window: move in {} direction".format({
                    "l": "left",
                    "r": "right",
                    "u": "up",
                    "d": "down",
                }.get(params, "null"))

        case "pin":
            return "Window: pin (show on all workspaces)"

        case "splitratio":
            return "Window split ratio {}".format(params)

        case "togglefloating":
            return "Float/unfloat window"

        case "resizeactive":
            return "Resize window by {}".format(params)

        case "killactive":
            return "Close window"

        case "fullscreen":
            return "Toggle {}".format(
                {
                    "0": "fullscreen",
                    "1": "maximization",
                    "2": "fullscreen on Hyprland's side",
                }.get(params, "null")
            )

        case "fakefullscreen":
            return "Toggle fake fullscreen"

        case "workspace":
            if params == "+1":
                return "Workspace: focus right"
            elif params == "-1":
                return "Workspace: focus left"
            return "Focus workspace {}".format(params)

        case "movefocus":
            return "Window: move focus {}".format(
                {
                    "l": "left",
                    "r": "right",
                    "u": "up",
                    "d": "down",
                }.get(params, "null")
            )

        case "swapwindow":
            return "Window: swap in {} direction".format(
                {
                    "l": "left",
                    "r": "right",
                    "u": "up",
                    "d": "down",
                }.get(params, "null")
            )

        case "movetoworkspace":
            if params == "+1":
                return "Window: move to right workspace (non-silent)"
            elif params == "-1":
                return "Window: move to left workspace (non-silent)"
            return "Window: move to workspace {} (non-silent)".format(params)

        case "movetoworkspacesilent":
            if params == "+1":
                return "Window: move to right workspace"
            elif params == "-1":
                return "Window: move to left workspace"
            return "Window: move to workspace {}".format(params)

        case "togglespecialworkspace":
            return "Workspace: toggle special"

        case "exec":
            return "Execute: {}".format(params)

        case _:
            return ""

def get_keybind_at_line(line: str, swap: bool = False):
    if "=" not in line:
        return None
    _, keys = line.split("=", 1)
    keys, *comment = keys.split("#", 1)

    parts = [item.strip() for item in keys.split(",", 3)]
    if len(parts) < 3:
        return None
    mods, key, dispatcher, *params = parts
    params = "".join(params)

    # Remove empty spaces
    comment = list(map(str.strip, comment))
    # Add comment if it exists, else generate it
    if comment:
        comment = comment[0]
        if comment.startswith("[hidden]"):
            return None
    else:
        comment = autogenerate_comment(dispatcher, params)

    mods = parse_mods(mods, swap)

    return KeyBinding(mods, key, dispatcher, params, comment)


def get_lua_keybind(line: str, swap: bool = False):
    stripped = line.strip()
    match = LUA_BIND.match(stripped)
    if not match:
        return None
    open_paren = stripped.find("(")
    close_paren = find_lua_call_end(stripped, open_paren)
    if close_paren < 0:
        return None
    call = stripped[open_paren + 1:close_paren]
    trailing = stripped[close_paren + 1:].strip()
    comment = ""
    if trailing.startswith("--"):
        comment = trailing[2:].strip()
    if comment.startswith(HIDE_COMMENT):
        return None

    args = split_lua_args(call)
    # Loop variables such as "key" are implementation details. Their
    # shortcuts are documented with grouped #/# rows next to the loops.
    if len(args) < 3 or not all(arg.startswith(("[", "'", '"')) for arg in args[:2]):
        return None
    while len(args) < 5:
        args.append("")
    mods = decode_lua_string(args[0])
    key = decode_lua_string(args[1])
    dispatcher = decode_lua_string(args[2])
    params = decode_lua_string(args[3])
    options = args[4]

    if not comment:
        comment = get_lua_option_description(options)
    if not comment:
        comment = autogenerate_comment(dispatcher, params)

    if not comment or comment.startswith(HIDE_COMMENT):
        return None
    return KeyBinding(parse_mods(mods, swap and match[1] == "bind"), key, dispatcher, params, comment)

def without_disabled_blocks(content: str) -> str:
    """Ignore line-leading Lua block comments while preserving shortcut annotations."""
    lines = []
    end = None
    for line in content.splitlines():
        while True:
            stripped = line.lstrip()
            if end is None and stripped.startswith("--["):
                end = lua_long_bracket_end(stripped, 2)
            if end is None:
                lines.append(line)
                break
            _, closing, line = line.partition(end)
            if not closing:
                break
            end = None
    return "\n".join(lines)


def parse_keys(path: str):
    content = read_content(path)
    if not content or content == "error":
        return "error"
    if str(path).endswith(".lua"):
        content = without_disabled_blocks(content)
    swap = bool(re.search(r"(?m)^\s*local\s+function\s+bind\s*\(", content)
                and re.search(r"(?m)^\s*if has_super and has_alt ~= has_ctrl then", content))
    result = Section([], [], "")
    stack = [(0, result)]
    for line in content.splitlines():
        logical = logical_comment_line(line)
        heading = re.match(TITLE_REGEX, logical)
        if heading:
            depth = heading.end() - 1
            while stack[-1][0] >= depth:
                stack.pop()
            section = Section([], [], logical[heading.end():].strip())
            stack[-1][1]["children"].append(section)
            stack.append((depth, section))
            continue
        if logical.startswith(COMMENT_BIND_PATTERN):
            binding = get_keybind_at_line(logical, swap)
        elif LUA_BIND.match(line):
            binding = get_lua_keybind(line, swap)
        elif LEGACY_BIND.match(line):
            binding = get_keybind_at_line(line)
        else:
            continue
        if binding:
            stack[-1][1]["keybinds"].append(binding)
    return result


def active_keys(path: Path):
    # Never evaluate Lua or spawn commands from shortcuts. The optional
    # legacy file is installed even when its dofile line is commented out.
    root = parse_keys(str(path))
    if root == "error":
        return Section([], [], "")
    entrypoint = without_disabled_blocks(read_content(str(path.parent.parent / "hyprland.lua")))
    if re.search(r"""(?m)^\s*dofile\s*\([^\n]*keybinds\.user\.lua["']\s*\)""", entrypoint):
        user = parse_keys(str(path.with_name("keybinds.user.lua")))
        if user != "error":
            root["children"].extend(user["children"])
    return root


if __name__ == "__main__":
    import json

    parser = argparse.ArgumentParser(description="Hyprland keybind reader")
    parser.add_argument("--path", default="$HOME/.config/hypr/hyprland/keybinds.lua")
    parser.add_argument("--active", action="store_true",
                        help="Include optional user shortcuts only when loaded by hyprland.lua")
    args = parser.parse_args()
    path = Path(os.path.expandvars(args.path)).expanduser()
    print(json.dumps(active_keys(path) if args.active else parse_keys(str(path))))
