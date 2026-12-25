"""Freeze the two Material Symbols styles before Flutter subsets release fonts."""

import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont


def build(source, destination, fill, points):
    font = TTFont(source, recalcTimestamp=False)
    options = subset.Options()
    options.layout_features = []  # Icons use code points, never ligatures.
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=points)
    subsetter.subset(font)

    # The Android renderer can drop individual glyphs after the variable font
    # is subset. Resolve the variations once, using the app's normal weight.
    axes = {a.axisTag: a.defaultValue for a in font["fvar"].axes}
    axes.update(FILL=fill, wght=420)
    instantiateVariableFont(font, axes, inplace=True)
    family = destination.stem
    for name in font["name"].names:
        if name.nameID in {1, 3, 4, 6, 16}:
            name.string = family.encode(name.getEncoding())
    font.save(destination)
    with TTFont(destination) as output:
        cmap = output.getBestCmap()
        if "fvar" in output or "gvar" in output or set(cmap) != points:
            raise ValueError(f"Unexpected font tables or code points in {family}")
        for point, glyph in cmap.items():
            if not output["glyf"][glyph].numberOfContours:
                raise ValueError(f"Empty {family} icon U+{point:04X}")


if __name__ == "__main__":
    source, destination, fill, *codes = sys.argv[1:]
    build(source, Path(destination), int(fill), {int(cp, 16) for cp in codes})
