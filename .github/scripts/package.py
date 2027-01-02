"""Build the installation ZIP and validate the identical payload used by GMad."""

import argparse
import hashlib
from pathlib import Path
import re
import stat
import subprocess
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = "basewars/"
CONFIG = "gamemode/sh_config.lua"
REQUIRED = {
    "basewars.txt", "icon24.png", "logo.png", CONFIG, "gamemode/init.lua",
    "gamemode/cl_init.lua", "gamemode/shared.lua", "gamemode/sh_loader.lua",
    "gamemode/sh_log.lua", "gamemode/sh_localization.lua",
    "content/resource/fonts/inter.ttf", "content/resource/localization/en/basewars.properties",
}
# Exact entry points exclude editor declarations. Only runtime file types are shipped.
RUNTIME = re.compile(
    r"gamemode/(?:[a-z0-9_-]+/)+(?:cl|sh|sv)_[a-z0-9_-]+\.lua"
    r"|entities/(?:entities|effects|weapons)/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.lua"
    r"|content/resource/localization/[a-z]{2}(?:-[a-z]{2})?/basewars\.properties"
    r"|content/resource/fonts/[a-z0-9_-]+\.ttf"
    r"|content/materials/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.(?:vmt|vtf|png|jpe?g)"
    r"|content/models/(?:[a-z0-9_-]+/)*[a-z0-9_-]+(?:\.dx\d+)?\.(?:mdl|phy|ani|vvd|vtx)"
    r"|content/sound/(?:[a-z0-9_-]+/)*[a-z0-9_-]+\.(?:wav|mp3|ogg)"
)
DEBUG = re.compile(rb"(?m)^(    Debug[ \t]*=[ \t]*)(true|false)(?=[ \t]*,)")
VERSION = re.compile(rb'(?m)^GM\.Version[ \t]*=[ \t]*"([^"]+)"[ \t]*\r?$')
SECRET = re.compile(
    rb"-----BEGIN [A-Z ]*PRIVATE KEY-----|github_pat_[A-Za-z0-9_]{40,}|gh[pousr]_[a-zA-Z0-9]{36}"
    rb"|discord(?:app)?\.com/api/webhooks/\d+/[\w-]+"
    rb"""|(?i:\b(?:api_?key|secret|password|access_?token)\s*=\s*["'][^"' \r\n]{8,}["'])"""
)


def filename(tag):
    if not re.fullmatch(r"v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)", tag, re.ASCII):
        raise ValueError("Expected a release tag in vMAJOR.MINOR.PATCH form")
    return f"BaseWars-{tag[1:]}.zip"


def allowed(path):
    return path in REQUIRED or RUNTIME.fullmatch(path)


def read_release(directory, tag):
    name = filename(tag)
    archive = directory / name
    checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
    if (directory / "SHA256SUMS.txt").read_text(encoding="ascii").strip() != f"{checksum}  {name}":
        raise ValueError(f"SHA-256 mismatch for {name}")

    files = {}
    with ZipFile(archive) as source:
        for entry in source.infolist():
            path = entry.filename.removeprefix(ROOT)
            if (not entry.filename.startswith(ROOT) or not allowed(path) or path in files
                    or stat.S_ISLNK(entry.external_attr >> 16)):
                raise ValueError(f"Unexpected or duplicate entry {entry.filename!r}")
            data = source.read(entry)
            if not data or SECRET.search(data):
                raise ValueError(f"Empty file or possible secret in {path}")
            files[path] = data
    missing = REQUIRED - files.keys()
    if missing:
        raise ValueError(f"Missing game files {sorted(missing)}")
    if VERSION.findall(files["gamemode/shared.lua"]) != [tag[1:].encode()]:
        raise ValueError(f"GM.Version does not match {tag}")
    if [m[1] for m in DEBUG.findall(files[CONFIG])] != [b"false"]:
        raise ValueError("Release requires Debug = false")
    print(f"Verified {name} ({len(files)} files, SHA-256 {checksum})")
    return files


def build(directory, tag):
    name = filename(tag)
    files = {}
    tracked = subprocess.check_output(["git", "ls-files", "-z"]).decode().split("\0")
    for path in sorted(filter(allowed, tracked)):
        source = Path(path)
        if source.is_symlink() or not source.is_file():
            raise ValueError(f"Expected a regular game file at {path}")
        data = source.read_bytes()
        if path == CONFIG:
            # Preserve the developer's local watcher and all other config bytes.
            data = DEBUG.sub(rb"\g<1>false", data)
        files[path] = data
    directory.mkdir(parents=True, exist_ok=True)
    archive = directory / name
    with ZipFile(archive, "w") as output:
        for path, data in files.items():
            entry = ZipInfo(ROOT + path)
            entry.create_system = 3
            entry.external_attr = (stat.S_IFREG | 0o644) << 16
            output.writestr(entry, data, compress_type=ZIP_DEFLATED)
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    (directory / "SHA256SUMS.txt").write_text(f"{digest}  {name}\n", encoding="ascii")
    if read_release(directory, tag) != files:
        raise ValueError("ZIP differs from the selected game files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    build(args.directory, args.tag)
