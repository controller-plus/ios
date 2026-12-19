#!/usr/bin/env python3
"""Check the word catalogs and localized permission prompts. Standard library only.

Usage: python3 scripts/check_localization.py [repo-root]

Every non-English tag in Info.plist's CFBundleLocalizations (which must match L10n.tags in
Sources/Localization.swift when that file exists) needs Resources/Localization/cp-<tag>.json:
a flat JSON object with no duplicate keys, nonempty string values, the same keys as every
other catalog, and the same {0}, {1} placeholders, counted, as its English key. English is the
source text in code and has no catalog. Any Resources/<tag>.lproj/InfoPlist.strings must give
the camera, local network and motion prompts. Exits 1 and lists every problem on failure.
"""
import json
import plistlib
import re
import sys
from collections import Counter
from pathlib import Path

PROMPTS = ("NSCameraUsageDescription", "NSLocalNetworkUsageDescription", "NSMotionUsageDescription")
PLACEHOLDER = re.compile(r"\{(\d{1,2})\}")
STRINGS_ENTRY = re.compile(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')


def placeholders(text):
    return Counter(PLACEHOLDER.findall(text))


def read_text(path):
    data = path.read_bytes()
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16")
    return data.decode("utf-8-sig")


def load_catalog(path, problems):
    def pairs(items):
        seen = set()
        for key, _ in items:
            if key in seen:
                problems.append(f"{path.name}: duplicate key {key!r}")
            seen.add(key)
        return dict(items)

    try:
        table = json.loads(read_text(path), object_pairs_hook=pairs)
    except (ValueError, UnicodeDecodeError) as error:
        problems.append(f"{path.name}: not valid UTF-8 JSON ({error})")
        return None
    if not isinstance(table, dict):
        problems.append(f"{path.name}: not a JSON object")
        return None
    for key, value in table.items():
        if not isinstance(value, str) or not value.strip():
            problems.append(f"{path.name}: empty or non-string value for {key!r}")
        elif placeholders(value) != placeholders(key):
            problems.append(f"{path.name}: placeholders differ from the English for {key!r}")
    return table


def main():
    root = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]).resolve()
    problems = []
    with open(root / "Info.plist", "rb") as handle:
        declared = list(plistlib.load(handle).get("CFBundleLocalizations", []))
    if len(set(declared)) != len(declared):
        problems.append("Info.plist: CFBundleLocalizations repeats a tag")
    source = root / "Sources" / "Localization.swift"
    if source.exists():
        match = re.search(r"static let tags = \[(.*?)\]", source.read_text(), re.S)
        code_tags = set(re.findall(r'"([^"]+)"', match.group(1))) if match else set()
        if code_tags != set(declared):
            problems.append("L10n.tags and CFBundleLocalizations differ: "
                            + ", ".join(sorted(code_tags ^ set(declared))))
    expected = [tag for tag in declared if tag != "en"]

    folder = root / "Resources" / "Localization"
    present = {p.name[3:-5]: p for p in folder.glob("cp-*.json")}
    for tag in sorted(set(present) - set(expected)):
        problems.append(f"cp-{tag}.json: " + ("English uses the source text and needs no catalog"
                                              if tag == "en" else "tag is not declared in Info.plist"))
    catalogs = {}
    for tag in expected:
        if tag not in present:
            problems.append(f"cp-{tag}.json: missing")
            continue
        table = load_catalog(present[tag], problems)
        if table is not None:
            catalogs[tag] = table
    every_key = set().union(*catalogs.values()) if catalogs else set()
    for tag, table in catalogs.items():
        missing = sorted(every_key - set(table))
        if missing:
            problems.append(f"cp-{tag}.json: missing {len(missing)} key(s) other catalogs have, "
                            f"first {missing[0]!r}")

    for lproj in sorted((root / "Resources").glob("*.lproj")):
        strings = lproj / "InfoPlist.strings"
        if lproj.stem not in declared:
            problems.append(f"{lproj.name}: tag is not declared in Info.plist")
        if not strings.exists():
            problems.append(f"{lproj.name}: InfoPlist.strings missing")
            continue
        entries = dict(STRINGS_ENTRY.findall(read_text(strings)))
        for key in PROMPTS:
            if not entries.get(key, "").strip():
                problems.append(f"{lproj.name}/InfoPlist.strings: {key} missing or empty")

    for problem in problems:
        print(problem)
    print(f"{len(catalogs)}/{len(expected)} catalogs read, {len(every_key)} keys, "
          f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
