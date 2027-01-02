"""Enforce BaseWars source conventions and surface Luacheck diagnostics in Actions."""

from pathlib import Path
import re
import subprocess
import sys

from lua_data import TOKEN


def check(path):
    errors = 0
    if str(path) != str(path).lower():
        print(f"::error file={path}::Game paths must be lowercase")
        errors += 1
    if path.suffix != ".lua":
        return errors
    source = path.read_text(encoding="utf-8")
    # Keep offsets intact, but skip calls in strings, comments and embedded HTML.
    code = TOKEN.sub(lambda m: " " * len(m[0]) if m[0].startswith(("--", '"', "'", "[[")) or m[2] is not None
                     else m[0], source)
    for text, pattern, message, level in (
        (source, r"^[ ]*\t", "Indent with spaces", "error"),
        (source, r"\b(?:TODO|FIXME)\b", "Unfinished work marker", "error"),
        (code, r"(?<![.:\w])print\s*\(", "Use BW.Log", "error"),
        (code, r"\bsurface\s*\.\s*DrawPoly\s*\(", "Avoid drawing UI polygons", "warning"),
    ):
        for match in re.finditer(pattern, text, re.MULTILINE):
            line = source.count("\n", 0, match.start()) + 1
            print(f"::{level} file={path},line={line}::{message}")
            errors += level == "error"
    return errors


def lint():
    result = subprocess.run(["luacheck", "gamemode", "entities"], stdout=subprocess.PIPE,
                            text=True, encoding="utf-8")
    if result.returncode not in (0, 1):
        raise SystemExit(result.stdout or "Luacheck failed")
    errors = 0
    for line in result.stdout.splitlines():
        match = re.fullmatch(r"(.+):(\d+):(\d+): \(([WE]\d+)\) (.*)", line)
        if not match:
            raise SystemExit(f"Unexpected Luacheck output: {line}")
        path, row, column, code, message = match.groups()
        level = "warning" if code in ("W211", "W213") else "error"
        print(f"::{level} file={path},line={row},col={column}::{code} {message}")
        errors += level == "error"
    return errors


if __name__ == "__main__":
    paths = subprocess.check_output(["git", "ls-files", "-z", "gamemode", "entities", "content"])
    errors = sum(check(Path(p)) for p in paths.decode().split("\0") if p)
    sys.exit(bool(errors + lint()))
