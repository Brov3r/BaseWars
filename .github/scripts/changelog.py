"""Group Conventional Commit subjects in the same order as Avrix release notes."""

import argparse
from collections import defaultdict
from pathlib import Path
import re
import subprocess

from package import filename

TITLES = {
    "feat": "🚀 What's New",
    "balance": "⚖️ Balance Changes",
    "fix": "🐛 Bug Fixes",
    "perf": "⚡ Performance",
    "lang": "🌐 Localization",
    "refactor": "♻️ Refactoring",
    "test": "✅ Tests",
    "ci": "🤖 CI",
    "docs": "📝 Documentation",
    "build": "📦 Build",
    "chore": "🔧 Chores",
    "other": "📦 Other Changes",
}
SUBJECT = re.compile(r"([a-zA-Z]+)(?:\(([^)]+)\))?!?:\s+(.+)")


def notes(subjects, repository, tag, previous):
    groups = defaultdict(list)
    for subject in subjects:
        subject = subject.strip()
        if not subject or subject.lower().startswith(("merge ", "bump ")):
            continue
        category, scope, text = "other", None, subject
        if match := SUBJECT.fullmatch(subject):
            category, scope, text = match.groups()
            category = category.lower()
        if category == "chore" and scope == "deps":
            continue
        text = text.removesuffix(".")
        prefix = f"**{scope}:** " if scope else ""
        key = category if category in TITLES else "other"
        groups[key].append(f"- {prefix}{text[:1].upper()}{text[1:]}")

    sections = [f"## {title}\n\n" + "\n".join(groups[key]) for key, title in TITLES.items() if groups[key]]
    if not sections:
        sections.append("## 🔧 Maintenance\n\n- Internal maintenance and dependency updates.")
    if previous:
        sections.append(f"---\n\n**Full Changelog**: https://github.com/{repository}/compare/{previous}...{tag}")
    return "\n\n".join(sections) + "\n"


def generate(tag, repository):
    filename(tag)
    ref = f"refs/tags/{tag}"
    # Exclude this release even on a rerun. The first release covers all reachable subjects.
    result = subprocess.check_output(
        ["git", "describe", "--tags", "--abbrev=0", "--always", "--match=v[0-9]*", f"--exclude={tag}", ref],
        encoding="utf-8",
    ).strip()
    previous = result if result.startswith("v") else None
    if previous:
        filename(previous)
    revisions = f"refs/tags/{previous}..{ref}" if previous else ref
    subjects = subprocess.check_output(
        ["git", "log", "--no-merges", "--format=%s", revisions, "--"], encoding="utf-8"
    )
    return notes(subjects.splitlines(), repository, tag, previous)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("repository")
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.write_text(generate(args.tag, args.repository), encoding="utf-8")
