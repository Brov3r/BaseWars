"""Use the same lowercase keys, aliases and interpolation names as BaseWars."""

from collections import Counter
import os
from pathlib import Path
import re
import sys

from lua_data import config_table

ROOT = Path("content/resource/localization")
LOCALE = re.compile(r"[a-z]{2}(?:-[a-z]{2})?")
KEY = re.compile(r"basewars\.[A-Za-z0-9_.-]+")
PLACEHOLDER = re.compile(r"\{[A-Za-z_][A-Za-z0-9_]*\}")


def configured(table, prefix="basewars"):
    for name, value in table.items():
        key = f"{prefix}.{str(name).lower()}"
        if isinstance(value, dict):
            yield from configured(value, key)
        elif value is True:
            yield key
        elif isinstance(value, str) and value.startswith("#basewars."):
            yield value[1:]


def read(path):
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0]:
        raise ValueError("GMod requires an empty first line")
    phrases = {}
    for number, line in enumerate(lines, 1):
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        if not sep or not KEY.fullmatch(key):
            raise ValueError(f"Line {number} has an invalid key or separator")
        if key in phrases:
            raise ValueError(f"Duplicate {key} at line {number}")
        if re.search(r"\\(?![\\:=nrt]|u[0-9a-fA-F]{4})", value.replace("\\\\", "")):
            raise ValueError(f"Invalid escape in {key} at line {number}")
        value = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m[1], 16)), value)
        if not value.strip() or "\0" in value or re.search(r"[\ud800-\udfff]", value):
            raise ValueError(f"Empty or invalid value for {key} at line {number}")
        phrases[key] = Counter(PLACEHOLDER.findall(value))
    if not phrases:
        raise ValueError("Empty dictionary")
    return phrases


def check():
    required = set(configured(config_table("Text")))
    if not required:
        raise ValueError("No localization keys in BW.Config.Text")
    english = {}
    total_errors = 0
    report = ["## Localization", "", "| Language | Translated | Missing | Errors | Coverage |",
              "| --- | ---: | ---: | ---: | ---: |"]
    directories = {p.name for p in ROOT.iterdir() if p.is_dir()}
    for code in ["en", *sorted(directories - {"en"})]:
        path = ROOT / code / "basewars.properties"
        errors = 0
        phrases = {}
        try:
            if not LOCALE.fullmatch(code):
                raise ValueError("Invalid language directory")
            phrases = read(path)
        except (ValueError, OSError) as exc:
            print(f"::error file={path}::{exc}")
            errors += 1
        if code == "en":
            english = phrases
        missing = required - phrases.keys()
        extra = phrases.keys() - required
        if phrases and missing:
            level = "error" if code == "en" else "warning"
            print(f"::{level} file={path}::{len(missing)} missing keys including {', '.join(sorted(missing)[:8])}")
            errors += len(missing) if code == "en" else 0
        if extra:
            print(f"::warning file={path}::{len(extra)} unused keys including {', '.join(sorted(extra)[:8])}")
        for key in sorted(phrases.keys() & english.keys()):
            if phrases[key] != english[key]:
                print(f"::error file={path}::{key} expects {sorted(english[key].elements())}, "
                      f"found {sorted(phrases[key].elements())}")
                errors += 1
        total_errors += errors
        count = len(required) - len(missing)
        report.append(f"| {code} | {count} | {len(missing)} | {errors} | {count / len(required):.2%} |")

    summary = "\n".join(report) + "\n"
    print(summary)
    if os.getenv("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as output:
            output.write(summary)
    return total_errors


if __name__ == "__main__":
    sys.exit(bool(check()))
