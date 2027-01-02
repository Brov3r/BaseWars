"""Prepare one published GitHub release for local Steam Workshop publication."""

import argparse
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile
from zipfile import BadZipFile

from package import ROOT, filename, read_release

REPOSITORY = "github.com/Brov3r/BaseWars"
WORKSHOP = Path(__file__).resolve().parents[2] / "workshop"
ITEM = WORKSHOP / "item-id.txt"


def download(directory, tag):
    archive = filename(tag)
    metadata = subprocess.check_output([
        "gh", "release", "view", tag, "--repo", REPOSITORY, "--json", "tagName,isDraft,body",
    ])
    release = json.loads(metadata)
    if release["isDraft"] or release["tagName"] != tag or not release["body"].strip():
        raise ValueError(f"Expected a published {tag} release with release notes")
    subprocess.run([
        "gh", "release", "download", tag, "--repo", REPOSITORY, "--dir", directory,
        "--pattern", archive, "--pattern", "SHA256SUMS.txt",
    ], check=True)
    return read_release(directory, tag), release["body"]


def change_notes(body):
    # GMPublish expects plain ASCII. Never silently discard non-English changes.
    text = re.sub(r"^##\s+[^\w\s]+\s*", "", body.replace("\r\n", "\n"), flags=re.M)
    text = text.replace("**", "").replace("\n---\n", "\n")
    text = text.translate(str.maketrans({"’": "'", "“": '"', "”": '"', "–": "-", "—": "-", "…": "..."}))
    text = re.sub(r"\n{3,}", "\n\n", text).strip()
    if not text or not text.isascii():
        raise ValueError("GMPublish needs ASCII change notes. Check the GitHub release body.")
    return text


def verify_gma(archive, expected, title):
    # GMad may normalize paths or skip a file. Compare the actual directory and
    # every stored byte, including nested NPC scripts and all translations.
    with archive.open("rb") as stream:
        def string():
            value = bytearray()
            while (byte := stream.read(1)) != b"\0":
                if not byte:
                    raise ValueError("Incomplete GMA string")
                value.extend(byte)
            return value.decode("utf-8")

        if stream.read(5) != b"GMAD\x03":
            raise ValueError("Unsupported GMA header")
        stream.read(16)  # SteamID and timestamp
        while string():  # Required content list
            pass
        if string() != title:
            raise ValueError("GMA title differs from addon.json")
        string()  # JSON description
        string()  # Author
        stream.read(4)  # Addon version
        entries = {}
        while struct.unpack("<I", stream.read(4))[0]:
            path = string()
            size, _ = struct.unpack("<QI", stream.read(12))
            if path in entries or path not in expected or size != len(expected[path]):
                raise ValueError(f"Unexpected GMA entry {path!r}")
            entries[path] = size
        if entries.keys() != expected.keys():
            raise ValueError(f"Missing GMA files {sorted(expected.keys() - entries.keys())}")
        for path, size in entries.items():
            if stream.read(size) != expected[path]:
                raise ValueError(f"GMA differs from release at {path}")


def prepare(directory, tools, files):
    stage = directory / "addon"
    stage.mkdir()
    shutil.copyfile(WORKSHOP / "addon.json", stage / "addon.json")
    expected = {"gamemodes/" + ROOT + path: data for path, data in files.items()}
    for name, data in expected.items():
        dest = stage / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
    archive = directory / "basewars.gma"
    result = subprocess.run([tools / "gmad.exe", "create", "-folder", stage, "-out", archive],
                            cwd=tools, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode or not archive.is_file():
        raise ValueError(result.stdout.decode(errors="replace"))
    title = json.loads((stage / "addon.json").read_text(encoding="utf-8"))["title"]
    verify_gma(archive, expected, title)
    print(f"Verified GMA against all {len(files)} release files")
    return archive, title


def target(args):
    saved = ITEM.read_text(encoding="ascii").strip() if ITEM.exists() else None
    if saved and (args.create or args.workshop_id and saved != args.workshop_id):
        raise ValueError(f"Workshop target already set to {saved}. Check {ITEM}.")
    item = saved or args.workshop_id
    if item is not None and not re.fullmatch(r"[1-9][0-9]{0,19}", item):
        raise ValueError("Invalid Workshop item ID")
    if not item and not (args.create or args.dry_run):
        raise ValueError("Supply -WorkshopId for an existing item or -Create for the first upload")
    return item


def main(args):
    item = target(args)
    tools = args.game_dir.resolve() / "bin"
    with tempfile.TemporaryDirectory(prefix="basewars-") as temp:
        directory = Path(temp)
        files, body = download(directory, args.tag)
        changes = change_notes(body)
        archive, title = prepare(directory, tools, files)
        command = [tools / "gmpublish.exe"]
        if args.create:
            icon = directory / "basewars.jpg"
            shutil.copyfile(WORKSHOP / "basewars.jpg", icon)
            command.extend(["create", "-addon", archive, "-icon", icon])
            print("First upload. Set the page description and visibility in Steam after creation.")
        elif item:
            command.extend(["update", "-addon", archive, "-id", item, "-changes", changes])
        mode = "CREATE" if args.create else f"UPDATE {item or '(no target selected)'}"
        print(f"\n{title} {args.tag} | {mode}\n\n{changes}\n")
        if args.dry_run:
            print("Dry run complete. No Steam upload requested.")
            return
        if input(f"Confirm {mode} for {args.tag} [y/N] ").strip().lower() != "y":
            print("Cancelled.")
            return
        subprocess.run(command, cwd=tools, check=True)
        if args.create:
            print("Pass the new Steam item ID with -WorkshopId on the first update.")
        elif not ITEM.exists():
            ITEM.write_text(item + "\n", encoding="ascii")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("--game-dir", type=Path, required=True)
    parser.add_argument("--dry-run", action="store_true")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--create", action="store_true")
    mode.add_argument("--workshop-id")
    try:
        main(parser.parse_args())
    except (OSError, ValueError, BadZipFile, struct.error, subprocess.CalledProcessError) as error:
        raise SystemExit(str(error))
