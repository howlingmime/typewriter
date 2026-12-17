#!/usr/bin/env python3
"""Inlines the bundled fonts into web/typewriter.template.html -> typewriter.html,
plus the hand font's letter outlines (so each pencilled letter can be reshaped)."""
import base64, json, pathlib
from fontTools.ttLib import TTFont
from fontTools.pens.basePen import BasePen

root = pathlib.Path(__file__).resolve().parent.parent
b64 = lambda n: base64.b64encode((root / "Resources" / n).read_bytes()).decode()

class Cmds(BasePen):
    """Outline commands at 100 units to the em, y up; quadratics made cubic."""
    def __init__(self, gs, k):
        super().__init__(gs); self.k = k; self.out = []
    def r(self, v): return round(v * self.k, 1)
    def _moveTo(self, p): self.out.append(["M", self.r(p[0]), self.r(p[1])])
    def _lineTo(self, p): self.out.append(["L", self.r(p[0]), self.r(p[1])])
    def _curveToOne(self, a, b, c): self.out.append(["C", *map(self.r, (*a, *b, *c))])
    def _qCurveToOne(self, q, p):
        p0 = self._getCurrentPoint()
        c1 = (p0[0] + 2 / 3 * (q[0] - p0[0]), p0[1] + 2 / 3 * (q[1] - p0[1]))
        c2 = (p[0] + 2 / 3 * (q[0] - p[0]), p[1] + 2 / 3 * (q[1] - p[1]))
        self._curveToOne(c1, c2, p)
    def _closePath(self): self.out.append(["Z"])

font = TTFont(root / "Resources" / "ReenieBeanie.ttf")
gs, cmap, k = font.getGlyphSet(), font.getBestCmap(), 100 / font["head"].unitsPerEm
chars = [chr(c) for c in range(32, 127)] + list("·àáâäçèéêëìíîïñòóôöùúûüßÀÁÄÉÖÜ‘’“”–—…")
glyphs = {}
for ch in chars:
    name = cmap.get(ord(ch))
    if not name: continue
    pen = Cmds(gs, k); gs[name].draw(pen)
    glyphs[ch] = {"adv": round(gs[name].width * k, 2), "d": pen.out}

html = (root / "web" / "typewriter.template.html").read_text()
html = (html.replace("__COURIER__", b64("CourierPrime-Regular.ttf")).replace("__REENIE__", b64("ReenieBeanie.ttf"))
            .replace("__HANDGLYPHS__", json.dumps(glyphs, separators=(",", ":"))))
(root / "typewriter.html").write_text(html)
print("wrote", root / "typewriter.html", f"({len(glyphs)} hand letters)")
