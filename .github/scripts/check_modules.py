"""Validate both dependency graphs using the loader's actual folder declarations."""

import re
from graphlib import CycleError, TopologicalSorter
from pathlib import Path

from lua_data import Data, config_table


def dependencies(source):
    data = Data(source)
    if not data.seek("local", "MODULE", "=", "MODULE"):
        raise ValueError("Missing local MODULE binding")
    for field in ("Name", "Author"):
        value = data.value() if data.seek("MODULE", ".", field, "=") else None
        if not isinstance(value, str) or not value.strip():
            raise ValueError(f"Missing or invalid MODULE.{field}")
    if not data.seek("MODULE", ".", "Dependencies", "="):
        return {"sv": [], "cl": []}

    def array():
        items = data.table()
        if list(items) != list(range(1, len(items) + 1)) or any(
            not isinstance(key, str) or not re.fullmatch(r"[a-z0-9_-]+", key) for key in items.values()
        ):
            raise ValueError("Dependencies must be an array of module IDs")
        return list(items.values())

    # Shared modules can declare different dependencies in each realm.
    for condition, realm, other in (("SERVER", "sv", "cl"), ("CLIENT", "cl", "sv")):
        if data.accept(condition):
            data.take("and")
            first = array()
            data.take("or")
            return {realm: first, other: array()}
    return dict.fromkeys(("sv", "cl"), array())


def check():
    folders = config_table("Loader")["Folders"]
    root = Path("gamemode")
    registered = set()
    graphs = {"sv": {}, "cl": {}}
    for folder in folders.values():
        directory = root / folder["path"]
        if not directory.is_relative_to(root) or ".." in directory.parts or not directory.is_dir():
            raise ValueError(f"Invalid loader folder {directory}")
        if directory in registered:
            raise ValueError(f"Duplicate loader folder {directory}")
        registered.add(directory)
        for name in folder.get("first", {}).values():
            if not (directory / name).is_file():
                raise ValueError(f"Missing prioritized file {directory / name}")
        for path in sorted(directory.glob("*.lua")):
            match = re.fullmatch(r"(sh|cl|sv)_([a-z0-9_-]+)\.lua", path.name)
            if not match:
                raise ValueError(f"Invalid realm prefix or filename in {path}")
            if not folder.get("modules"):
                continue
            prefix, name = match.groups()
            try:
                deps = dependencies(path.read_text(encoding="utf-8"))
            except ValueError as exc:
                raise ValueError(f"{path} - {exc}") from exc
            for realm, graph in graphs.items():
                if prefix in ("sh", realm):
                    if name in graph:
                        raise ValueError(f"Duplicate {realm} module {name} in {path}")
                    graph[name] = deps[realm]

    for path in root.glob("*/**/*.lua"):
        if path.parent not in registered:
            raise ValueError(f"Unregistered loader folder {path.parent}")
    for realm, graph in graphs.items():
        for name, deps in graph.items():
            missing = set(deps).difference(graph)
            if missing:
                raise ValueError(f"{realm} module {name} has missing dependencies {sorted(missing)}")
        try:
            TopologicalSorter(graph).prepare()
        except CycleError as exc:
            raise ValueError(f"{realm} cycle " + " -> ".join(exc.args[1])) from exc
        print(f"Checked {len(graph)} modules in {realm}")


if __name__ == "__main__":
    try:
        check()
    except (ValueError, KeyError) as error:
        raise SystemExit(str(error))
