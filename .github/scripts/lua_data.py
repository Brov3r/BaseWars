"""Read the literal tables used by the loader and localization without executing game code."""

import re
from pathlib import Path

CONFIG = Path("gamemode/sh_config.lua")
TOKEN = re.compile(
    r"""--\[(=*)\[.*?\]\1\]|--[^\n]*|\[(=*)\[.*?\]\2\]|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\w+|\S""",
    re.DOTALL,
)


def tokens(source):
    return [m[0] for m in TOKEN.finditer(source) if not m[0].startswith("--")]


class Data:
    def __init__(self, source):
        self.items = tokens(source) + [None, None]
        self.index = 0

    def seek(self, *prefix):
        for i, item in enumerate(self.items):
            if item == prefix[0] and self.items[i:i + len(prefix)] == list(prefix):
                self.index = i + len(prefix)
                return True
        return False

    def accept(self, token):
        if self.items[self.index] != token:
            return False
        self.index += 1
        return True

    def take(self, expected=None):
        value = self.items[self.index]
        if value is None or (expected and value != expected):
            raise ValueError(f"Expected {expected or 'a value'}, found {value!r}")
        self.index += 1
        return value

    def value(self):
        if self.items[self.index] == "{":
            return self.table()
        token = self.take()
        if token.startswith(("'", '"')):
            return token[1:-1]
        if token.isdecimal():
            return int(token)
        if token in ("true", "false", "localized"):
            return token != "false"
        raise ValueError(f"Unsupported Lua data expression {token!r}")

    def table(self):
        self.take("{")
        result = {}
        index = 1
        while not self.accept("}"):
            if self.accept("["):
                key = self.value()
                self.take("]")
                self.take("=")
            elif self.items[self.index + 1] == "=":
                key = self.take()
                self.take("=")
            else:
                key = index
                index += 1
            if key in result:
                raise ValueError(f"Duplicate Lua key {key!r}")
            result[key] = self.value()
            if self.items[self.index] != "}" and not (self.accept(",") or self.accept(";")):
                raise ValueError(f"Expected a table separator after {key!r}")
        return result


def config_table(name):
    data = Data(CONFIG.read_text(encoding="utf-8"))
    if not data.seek(name, "=", "{"):
        raise ValueError(f"Missing {name} table in {CONFIG}")
    data.index -= 1
    return data.table()
