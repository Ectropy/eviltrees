"""Release tools: copy the version into the plugin, and build the zip to upload to mod.io.

npm runs these for you (see package.json):
  npm version 0.2.0    run the tests, set the version everywhere, commit, tag v0.2.0, build the zip
  npm run package      build a zip of the code as it is now, with no new version

Or run them directly:
  python3 scripts/release.py check          # every check the zip gets, without building it
  python3 scripts/release.py sync-version   # package.json's version -> plugin/plugin.json and plugin/main.lua
  python3 scripts/release.py package        # plugin/ -> dist/evil-trees-<version>.zip

npm version runs "check" before it changes anything, because the zip is built after npm has
already committed and tagged: a problem found only then would leave a tag that can't ship.

The zip is a production build. The debug section, the capture log and console logging are
turned off in the zipped copy (RELEASE_SWITCHES below); plugin/ itself is left as it is.

A zip is a release when HEAD is tagged v<version> and plugin/ has no uncommitted changes.
Anything else is a test build, and its name says so: evil-trees-020-dev-1a2b3c4.zip.
"""

import argparse
import json
import re
import subprocess
import sys
import zipfile
from pathlib import Path

from beta_client import ScriptError

REPO = Path(__file__).resolve().parent.parent
PLUGIN = REPO / "plugin"
DIST = REPO / "dist"
ZIP_PREFIX = "evil-trees"

# mod.io's upload form "only accepts numbers and full stops" for the version.
VERSION_FORMAT = re.compile(r"\d+(\.\d+)*")

# Each pattern below has two groups: the text before the value, and the value.
# main.lua:     local VERSION = "0.1.0"
MAIN_VERSION = re.compile(r'^(local VERSION = ")([^"]*)(?=")', re.MULTILINE)
# plugin.json:  "version": "0.1.0",
MANIFEST_VERSION = re.compile(r'^(\s*"version"\s*:\s*")([^"]*)(?=")', re.MULTILINE)

# Debug switches the zip turns off: (file in plugin/, the switch's line). Each must be found
# exactly once, so a renamed switch stops the build instead of shipping switched on.
RELEASE_SWITCHES = [
    ("main.lua", re.compile(r"^(local SHOW_DEBUG = )(true|false)\b", re.MULTILINE)),
    ("main.lua", re.compile(r"^(devlog\.enabled = )(true|false)\b", re.MULTILINE)),
    ("core/capturelog.lua", re.compile(r"^(capturelog\.enabled = )(true|false)\b", re.MULTILINE)),
]

PRETTYUI_HUB_ID = 6398181

# Files the zip may hold. Anything else stops the build, so nothing is shipped by accident.
ALLOWED_SUFFIXES = {".lua", ".json"}
# Files an operating system leaves in folders; left out without stopping the build.
JUNK = {".DS_Store", "Thumbs.db", "desktop.ini"}


def read(path: Path) -> str:
    # newline="": keep the file's own line endings.
    with open(path, encoding="utf-8", newline="") as file:
        return file.read()


def write(path: Path, text: str) -> None:
    with open(path, "w", encoding="utf-8", newline="") as file:
        file.write(text)


def find_once(pattern: re.Pattern, text: str, where: str) -> re.Match:
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise ScriptError(f"{where}: expected 1 line like {pattern.pattern!r}, found {len(matches)}")
    return matches[0]


def set_value(pattern: re.Pattern, text: str, value: str, where: str) -> str:
    """Replace the value (the pattern's second group) on the one line that matches."""
    match = find_once(pattern, text, where)
    return text[: match.start(2)] + value + text[match.end(2) :]


def package_version() -> str:
    version = json.loads(read(REPO / "package.json"))["version"]
    if not VERSION_FORMAT.fullmatch(version):
        raise ScriptError(f'version "{version}": mod.io only accepts numbers and full stops, like 0.2.0')
    return version


def sync_version() -> None:
    try:
        version = package_version()
    except ScriptError as error:
        # npm writes package.json before it runs this, so say how to undo that.
        raise ScriptError(f"{error}\nUndo npm's change with:  git checkout package.json package-lock.json")
    for name, pattern in (("plugin.json", MANIFEST_VERSION), ("main.lua", MAIN_VERSION)):
        path = PLUGIN / name
        text = read(path)
        new_text = set_value(pattern, text, version, f"plugin/{name}")
        if new_text != text:
            write(path, new_text)
            print(f"plugin/{name}: version {version}")


def check_versions(manifest: dict, main_text: str) -> str:
    """package.json, plugin.json and main.lua must all have the same version."""
    version = package_version()
    found = {
        "plugin/plugin.json": manifest.get("version"),
        "plugin/main.lua": find_once(MAIN_VERSION, main_text, "plugin/main.lua").group(2),
    }
    for where, value in found.items():
        if value != version:
            raise ScriptError(
                f'{where} has version "{value}" but package.json has "{version}". '
                "Copy it across with:  python3 scripts/release.py sync-version"
            )
    return version


def check_manifest(manifest: dict) -> None:
    name = manifest.get("name", "")
    if not (1 <= len(name) <= 50 and name.isascii()):
        raise ScriptError('plugin.json "name" must be 1 to 50 plain ASCII characters')
    if "@" not in manifest.get("contactEmailAddress", ""):
        raise ScriptError('plugin.json needs a "contactEmailAddress"')
    # A dev copy names PrettyUI's folder ("prettyui": "prettyui", see deploy_plugin.py);
    # the Hub needs the mod.io ID, as a number.
    if manifest.get("requiredDependencies", {}).get("prettyui") != PRETTYUI_HUB_ID:
        raise ScriptError(f'plugin.json must name PrettyUI by its Hub ID: "prettyui": {PRETTYUI_HUB_ID}')
    if manifest.get("requiredPermissions"):
        raise ScriptError("plugin.json has required permissions; Evil Trees needs none (chatAccess is optional)")


def collect_files() -> list[str]:
    """Every file in plugin/, as paths relative to it with "/" separators (as zips use)."""
    files = []
    for path in sorted(PLUGIN.rglob("*")):
        if path.is_dir():
            continue
        relative = path.relative_to(PLUGIN).as_posix()
        if path.name in JUNK:
            print(f"Left out plugin/{relative}")
            continue
        if path.suffix not in ALLOWED_SUFFIXES:
            raise ScriptError(
                f"plugin/{relative} is not a .lua or .json file. If it belongs in the zip, "
                "add its type to ALLOWED_SUFFIXES in scripts/release.py"
            )
        files.append(relative)
    return files


def read_ascii(relative: str) -> str:
    data = (PLUGIN / relative).read_bytes()
    if not data.isascii():
        line = data[: next(i for i, byte in enumerate(data) if byte > 127)].count(b"\n") + 1
        raise ScriptError(f"plugin/{relative}:{line} has a non-ASCII character (the code must be ASCII only)")
    return data.decode("ascii")


def git(*args: str) -> str:
    result = subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, check=True)
    return result.stdout.strip()


def build_label(version: str) -> tuple[str, str]:
    """Returns (the zip name's ending, a description): ("", "release") or ("-dev-1a2b3c4", ...)."""
    try:
        tags = git("tag", "--points-at", "HEAD").split()
        commit = git("rev-parse", "--short", "HEAD")
        changed = git("status", "--porcelain", "--", "plugin", "package.json") != ""
    except (OSError, subprocess.CalledProcessError):
        return "-dev", "test build (no git information)"
    if changed:
        return f"-dev-{commit}-changed", "test build (plugin/ has uncommitted changes)"
    if f"v{version}" not in tags:
        return f"-dev-{commit}", f"test build (HEAD is not tagged v{version})"
    return "", f"release v{version}"


def verify(zip_path: Path, files: list[str]) -> None:
    """Open the zip again and check what mod.io needs."""
    with zipfile.ZipFile(zip_path) as archive:
        if archive.testzip() is not None:
            raise ScriptError(f"{zip_path.name} is damaged")
        names = archive.namelist()
        if sorted(names) != sorted(files):
            raise ScriptError(f"{zip_path.name} doesn't hold the expected files")
        # mod.io: main.lua and plugin.json "must be in the top level of the zip file".
        for required in ("main.lua", "plugin.json"):
            if required not in names:
                raise ScriptError(f"{zip_path.name} has no {required} at its top level")
        for name in names:
            if "\\" in name:
                raise ScriptError(f"{zip_path.name} has a backslash in {name}")
        for relative, pattern in RELEASE_SWITCHES:
            text = archive.read(relative).decode("ascii")
            if find_once(pattern, text, f"zipped {relative}").group(2) != "false":
                raise ScriptError(f"zipped {relative} still has a debug switch on")


def prepare() -> tuple[str, list[str], dict[str, str]]:
    """Run every check, and return (version, the files, their contents with the debug switches off)."""
    manifest = json.loads(read_ascii("plugin.json"))
    version = check_versions(manifest, read_ascii("main.lua"))
    check_manifest(manifest)
    files = collect_files()
    contents = {relative: read_ascii(relative) for relative in files}
    for relative, pattern in RELEASE_SWITCHES:
        contents[relative] = set_value(pattern, contents[relative], "false", f"plugin/{relative}")
    return version, files, contents


def check() -> None:
    version, files, _contents = prepare()
    print(f"Release checks passed: version {version}, {len(files)} files")


def package() -> Path:
    version, files, contents = prepare()
    ending, description = build_label(version)
    # mod.io's advice: name version 1.0.0's file test-plugin-100.zip.
    zip_path = DIST / f"{ZIP_PREFIX}-{version.replace('.', '')}{ending}.zip"
    DIST.mkdir(exist_ok=True)
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for relative in files:
            archive.writestr(relative, contents[relative])
    verify(zip_path, files)

    size_kb = zip_path.stat().st_size / 1024
    print(f"Built {zip_path.relative_to(REPO).as_posix()} ({len(files)} files, {size_kb:.0f} KB): {description}")
    print("Turned off in the zip: debug section, capture log, console logging")
    if ending == "":
        print(f"Next: upload it on mod.io (version {version}; platforms Windows, Linux and Mac, not Source),")
        print("      then push the commit and tag:  git push --follow-tags")
    return zip_path


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("command", choices=["check", "sync-version", "package"])
    options = parser.parse_args()
    try:
        if options.command == "check":
            check()
        elif options.command == "sync-version":
            sync_version()
        else:
            package()
    except ScriptError as error:
        sys.exit(f"Error: {error}")


if __name__ == "__main__":
    main()
