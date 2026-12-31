#!/usr/bin/env python3
"""Adds the Turkish letters Silkscreen lacks (Ğ ğ İ ı Ş ş) and the signs of two keys (✕ ○) to
both bundled weights.

They are built on the font's own 125-unit grid from its own parts: Ş and ş carry the cedilla
exactly as Ç and ç do, Ğ and ğ a two-row breve with the shape and place of the font's two-row
accents (as on Š), and İ a dot of the stem's width in the row where the font puts the dots of Ö
and Ï. Silkscreen draws small letters as capitals and its i has no dot, so ı reuses that i, and a
dotted i (stylistic set 1, also `locl` for Turkish, Azerbaijani and Crimean Tatar) is there for
the app to turn on only when its language writes the capital of i as İ. English text never
gets it.

The cross and the circle are what the A and B keys show when the player chose shapes. They are one
row taller than the letters on both sides, so that a sentence shows a key and not an X or an O.

Run on the fonts from https://github.com/googlefonts/silkscreen (OFL 1.1, no Reserved Font
Name). Running it again changes nothing. Needs fontTools.
    python3 scripts/extend_silkscreen.py Resources/Silkscreen-Regular.ttf Resources/Silkscreen-Bold.ttf
"""
import copy
import sys

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables import otTables as ot

NOTE = "Turkish letters added in 2026 for Controller+"
LETTERS = {0x011E: "Gbreve", 0x011F: "gbreve", 0x0130: "Idotaccent", 0x0131: "dotlessi", 0x015E: "Scedilla", 0x015F: "scedilla"}
DOTTED_I = "i.loclTRK"


def contours(glyf, name):
    """The glyph's outlines as lists of on-curve points (Silkscreen has no curves)."""
    g = glyf[name]
    coords, ends, flags = g.getCoordinates(glyf)
    assert all(f & 1 for f in flags), name + " has off-curve points"
    out, start = [], 0
    for end in ends:
        out.append([tuple(coords[i]) for i in range(start, end + 1)])
        start = end + 1
    return out


def drawn(glyf, shapes):
    pen = TTGlyphPen(glyf)
    for points in shapes:
        pen.moveTo(points[0])
        for p in points[1:]:
            pen.lineTo(p)
        pen.closePath()
    return pen.glyph()


def composite(glyf, model, names, offsets=None):
    """A composite built like `model` (Ç or Í): same component flags and offsets, other parts."""
    g = copy.deepcopy(glyf[model])
    g.components = g.components[:len(names)]
    for component, name in zip(g.components, names):
        component.glyphName = name
    for component, (x, y) in zip(g.components, offsets or []):
        component.x, component.y = x, y
    if hasattr(g, "program"):
        del g.program
    return g


SIGNS = {
    0x2715: ("keycross", ["X.....X", ".X...X.", "..X.X..", "...X...", "..X.X..", ".X...X.", "X.....X"]),
    0x25CB: ("keycircle", ["..XXX..", ".X...X.", "X.....X", "X.....X", "X.....X", ".X...X.", "..XXX.."]),
}


def signs(path):
    font = TTFont(path)
    if all(c in font.getBestCmap() for c in SIGNS):
        print(path, "already has the key signs")
        return
    glyf, hmtx, unit = font["glyf"], font["hmtx"], 125
    order = list(font.getGlyphOrder()) + [name for name, _ in SIGNS.values()]
    font.setGlyphOrder(order)
    glyf.glyphOrder = order
    for name, rows in SIGNS.values():
        squares = []
        for r, row in enumerate(rows):
            top = 750 - r * unit
            start = None
            for x, mark in enumerate(row + "."):
                if mark == "X" and start is None:
                    start = x
                elif mark != "X" and start is not None:
                    left, right = (start + 1) * unit, (x + 1) * unit
                    squares.append([(left, top - unit), (left, top), (right, top), (right, top - unit)])
                    start = None
        glyf.glyphs[name] = drawn(glyf, squares)
        glyf.glyphs[name].recalcBounds(glyf)
        hmtx.metrics[name] = ((len(rows[0]) + 2) * unit, glyf.glyphs[name].xMin)
    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update({code: name for code, (name, _) in SIGNS.items()})
    font.save(path)
    print(path, "now has", " ".join(chr(c) for c in SIGNS))


def extend(path):
    font = TTFont(path)
    if "Gbreve" in font.getGlyphOrder():
        print(path, "already has the Turkish letters")
        return
    glyf, hmtx = font["glyf"], font["hmtx"]
    new = {}
    # The breve: the two-row accent of Š, lifted out of it (rows 750-1000, the font's accent rows).
    new["uni0306"] = drawn(glyf, [c for c in contours(glyf, "Scaron") if min(y for _, y in c) >= 750])
    # The dot: as wide as the stem of I, one row, where Ö and Ï have theirs (750-875).
    stem = glyf["I"]
    stem.recalcBounds(glyf)
    x0, x1 = stem.xMin, stem.xMax
    new["uni0307"] = drawn(glyf, [[(x0, 750), (x0, 875), (x1, 875), (x1, 750)]])
    cedilla_offset = [(c.x, c.y) for c in glyf["Ccedilla"].components]
    small_cedilla_offset = [(c.x, c.y) for c in glyf["ccedilla"].components]
    new["Scedilla"] = composite(glyf, "Ccedilla", ["S", "uni0327"], cedilla_offset)
    new["scedilla"] = composite(glyf, "ccedilla", ["s", "uni0327"], small_cedilla_offset)
    new["Gbreve"] = composite(glyf, "Iacute", ["G", "uni0306"], [(0, 0), (0, 0)])
    new["gbreve"] = composite(glyf, "Iacute", ["g", "uni0306"], [(0, 0), (0, 0)])
    new["Idotaccent"] = composite(glyf, "Iacute", ["I", "uni0307"], [(0, 0), (0, 0)])
    new["dotlessi"] = composite(glyf, "Iacute", ["i"], [(0, 0)])
    new[DOTTED_I] = composite(glyf, "Iacute", ["i", "uni0307"], [(0, 0), (0, 0)])
    width = {"uni0306": 0, "uni0307": 0, "Scedilla": "S", "scedilla": "s", "Gbreve": "G", "gbreve": "g",
             "Idotaccent": "I", "dotlessi": "i", DOTTED_I: "i"}

    order = list(font.getGlyphOrder()) + list(new)
    font.setGlyphOrder(order)
    glyf.glyphOrder = order
    for name, glyph in new.items():
        glyf.glyphs[name] = glyph
    for name, glyph in new.items():
        glyph.recalcBounds(glyf)
        advance = 0 if width[name] == 0 else hmtx[width[name]][0]
        hmtx.metrics[name] = (advance, getattr(glyph, "xMin", 0))

    for table in font["cmap"].tables:
        if table.isUnicode():
            table.cmap.update(LETTERS)
    classes = font["GDEF"].table.GlyphClassDef.classDefs
    for name in new:
        classes[name] = 3 if name.startswith("uni03") else 1

    add_dotted_i(font["GSUB"].table)

    os2 = font["OS/2"]
    os2.ulCodePageRange1 |= 1 << 4  # Windows 1254, Turkish
    for record in font["name"].names:
        text = record.toUnicode()
        if record.nameID == 0 and NOTE not in text:
            record.string = text + ". " + NOTE + "."
        elif record.nameID == 5 and NOTE not in text:
            record.string = text + "; " + NOTE
    font.save(path)
    print(path, "now has", " ".join(chr(c) for c in sorted(LETTERS)), "and", DOTTED_I)


def add_dotted_i(gsub):
    """i → dotted i under `ss01` everywhere and `locl` for Turkish, Azerbaijani and Crimean Tatar."""
    lookup = ot.Lookup()
    lookup.LookupType, lookup.LookupFlag = 1, 0
    single = ot.SingleSubst()
    single.mapping = {"i": DOTTED_I}
    lookup.SubTable, lookup.SubTableCount = [single], 1
    gsub.LookupList.Lookup.append(lookup)
    gsub.LookupList.LookupCount = len(gsub.LookupList.Lookup)
    index = len(gsub.LookupList.Lookup) - 1

    records = gsub.FeatureList.FeatureRecord
    old = [r.FeatureTag for r in records]
    for tag in ("locl", "ss01"):
        record = ot.FeatureRecord()
        record.FeatureTag = tag
        record.Feature = ot.Feature()
        record.Feature.FeatureParams = None
        record.Feature.LookupListIndex = [index]
        record.Feature.LookupCount = 1
        records.append(record)
    order = sorted(range(len(records)), key=lambda i: records[i].FeatureTag)
    moved = {before: after for after, before in enumerate(order)}
    gsub.FeatureList.FeatureRecord = [records[i] for i in order]
    gsub.FeatureList.FeatureCount = len(records)
    at = {r.FeatureTag: i for i, r in enumerate(gsub.FeatureList.FeatureRecord)}

    def langsys(features):
        ls = ot.LangSys()
        ls.LookupOrder = None
        ls.ReqFeatureIndex = 0xFFFF
        ls.FeatureIndex = sorted(features)
        ls.FeatureCount = len(ls.FeatureIndex)
        return ls

    default = None
    for script in gsub.ScriptList.ScriptRecord:
        for ls in [script.Script.DefaultLangSys] + [r.LangSys for r in script.Script.LangSysRecord]:
            if ls is None:
                continue
            ls.FeatureIndex = sorted(moved[i] for i in ls.FeatureIndex if i < len(old)) + [at["ss01"]]
            ls.FeatureIndex.sort()
            ls.FeatureCount = len(ls.FeatureIndex)
            if script.ScriptTag == "DFLT" and ls is script.Script.DefaultLangSys:
                default = ls.FeatureIndex
    if not any(r.ScriptTag == "latn" for r in gsub.ScriptList.ScriptRecord):
        latn = ot.ScriptRecord()
        latn.ScriptTag = "latn"
        latn.Script = ot.Script()
        latn.Script.DefaultLangSys = langsys(default)
        latn.Script.LangSysRecord = []
        for tag in ("AZE ", "CRT ", "TRK "):
            record = ot.LangSysRecord()
            record.LangSysTag = tag
            record.LangSys = langsys(default + [at["locl"]])
            latn.Script.LangSysRecord.append(record)
        latn.Script.LangSysCount = len(latn.Script.LangSysRecord)
        gsub.ScriptList.ScriptRecord.append(latn)
        gsub.ScriptList.ScriptRecord.sort(key=lambda r: r.ScriptTag)
        gsub.ScriptList.ScriptCount = len(gsub.ScriptList.ScriptRecord)


if __name__ == "__main__":
    for path in sys.argv[1:]:
        extend(path)
        signs(path)
