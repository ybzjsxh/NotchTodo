#!/usr/bin/env python3
"""Manage the shared macOS/iOS release version without editing the Xcode project."""
import argparse
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
CONFIG = ROOT / "Config/Version.xcconfig"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    show = sub.add_parser("show", help="Print the release version or build number")
    show.add_argument("--build", action="store_true")
    bump = sub.add_parser("bump", help="Increment version; also increment the shared build number")
    bump.add_argument("part", choices=["patch", "minor", "major", "build"])
    bump.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    text = CONFIG.read_text()
    version_match = re.search(r"^MARKETING_VERSION = (\d+)\.(\d+)\.(\d+)$", text, re.M)
    build_match = re.search(r"^CURRENT_PROJECT_VERSION = ([1-9]\d*)$", text, re.M)
    if not version_match or not build_match:
        parser.error("Invalid version configuration in Config/Version.xcconfig")
    parts = list(map(int, version_match.groups()))
    version = ".".join(map(str, parts))
    build = int(build_match[1])
    if args.command == "show":
        print(build if args.build else version)
        return
    if args.part != "build":
        index = ["major", "minor", "patch"].index(args.part)
        parts[index] += 1
        for lower in range(index + 1, 3):
            parts[lower] = 0
    next_version = ".".join(map(str, parts))
    next_build = build + 1
    print(f"{version} ({build}) → {next_version} ({next_build})")
    if args.dry_run:
        return
    text = re.sub(r"^MARKETING_VERSION = .+$", f"MARKETING_VERSION = {next_version}", text, flags=re.M)
    text = re.sub(r"^CURRENT_PROJECT_VERSION = .+$", f"CURRENT_PROJECT_VERSION = {next_build}", text, flags=re.M)
    temporary = CONFIG.with_suffix(".xcconfig.tmp")
    temporary.write_text(text)
    temporary.replace(CONFIG)
    print("Updated both app targets. Update CHANGELOG.md and CHANGELOG.zh-CN.md before committing and tagging the release.")


if __name__ == "__main__":
    main()
