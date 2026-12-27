#!/usr/bin/env python3
"""Check the word catalogs and localized permission prompts. Standard library only.

Usage: python3 scripts/check_localization.py [repo-root]

Every non-English tag in Info.plist's CFBundleLocalizations (which must match L10n.tags in
Sources/Localization.swift when that file exists) needs Resources/Localization/cp-<tag>.json:
a flat JSON object with no duplicate keys, nonempty string values, the same keys as every
other catalog, and the same {0}, {1} placeholders, counted, as its English key. English is the
source text in code and has no catalog. Every literal tr("...") in Sources must be a catalog key,
and so must every literal title:, help: and footer: of a menu, which the display translates itself,
so no word reaches a reader in English by mistake. No value may put a vowel sign on an independent
vowel (Marathi U+0905 U+0945 for U+0972): Android and Chrome draw a dotted circle there. Any
Resources/<tag>.lproj/InfoPlist.strings must give the camera, local network and motion prompts.
Exits 1 and lists every problem on failure.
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


# An independent vowel letter never takes a vowel sign: Unicode gives the one letter instead (Marathi writes U+0972,
# not U+0905 U+0945), and HarfBuzz, which Android and Chrome draw text with, puts a dotted circle in that gap.
INDIC_BLOCKS = range(0x0900, 0x0D80, 0x80)


def vowel_sign_on_vowel(text):
    """The first independent vowel directly followed by a vowel sign, as code points, or None. (With a joiner between
    them, as in U+0905 U+200D U+0945, the pair draws as one letter everywhere.)"""
    for i, ch in enumerate(text[:-1]):
        block = ord(ch) & ~0x7F
        if block not in INDIC_BLOCKS:
            continue
        o = ord(ch) - block
        if not (0x04 <= o <= 0x14 or o in (0x60, 0x61) or (block == 0x0900 and 0x72 <= o <= 0x77)):
            continue
        j = i + 1
        s = ord(text[j]) - block
        if 0 <= s < 0x80 and ((0x3A <= s <= 0x4C and s not in (0x3C, 0x3D)) or s in (0x55, 0x56, 0x57, 0x62, 0x63)
                              or (block == 0x0900 and s in (0x4E, 0x4F))):
            return " ".join(f"U+{ord(c):04X}" for c in text[i:j + 1])
    return None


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
        elif seq := vowel_sign_on_vowel(value):
            problems.append(f"{path.name}: {key!r} puts a vowel sign on an independent vowel ({seq}); "
                            "write the one letter (Marathi: U+0972), or Android draws a dotted circle there")
    return table


TR_LITERAL = re.compile(r'(?<![A-Za-z0-9_.])tr\(\s*"((?:[^"\\\n]|\\.)*)"\s*[,)]')
# A menu's own words: LCDRow(title: "...", help: "...") and LCDMenu(title: "...", footer: "...").
MENU_LITERAL = re.compile(r'\b(?:title|help|footer)\s*:\s*"((?:[^"\\\n]|\\.)*)"')
NAMES = {"PRO"}  # the same in every language


def swift_text(raw):
    """A Swift string literal's text with its escapes read; None when it interpolates a value."""
    if "\\(" in raw:
        return None
    out, i = [], 0
    while i < len(raw):
        c = raw[i]
        if c == "\\" and i + 1 < len(raw):
            n = raw[i + 1]
            if n == "u" and raw[i + 2:i + 3] == "{":
                end = raw.index("}", i)
                out.append(chr(int(raw[i + 3:end], 16)))
                i = end + 1
                continue
            out.append({"n": "\n", "t": "\t", "r": "\r", "0": "\0"}.get(n, n))
            i += 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def untranslated(sources, keys):
    """Literal tr("...") texts and menu words in the Swift sources that no catalog has: {text: [file:line]}."""
    found = {}
    for path in sorted(sources.rglob("*.swift")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith(("//", "*", "/*")):
                continue
            for match in [*TR_LITERAL.finditer(line), *MENU_LITERAL.finditer(line)]:
                text = swift_text(match.group(1))
                if text and text not in keys and text not in NAMES and re.search("[A-Za-z]{2}", text):
                    found.setdefault(text, []).append(f"{path.relative_to(sources.parent)}:{number}")
    return found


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

    if catalogs and (root / "Sources").is_dir():
        for text, places in untranslated(root / "Sources", every_key).items():
            problems.append(f"{places[0]}: tr({text!r}) has no catalog entry")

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
