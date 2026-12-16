#!/usr/bin/env python3
"""Inlines the bundled fonts into web/typewriter.template.html -> typewriter.html."""
import base64, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
b64 = lambda n: base64.b64encode((root / "Resources" / n).read_bytes()).decode()
html = (root / "web" / "typewriter.template.html").read_text()
html = html.replace("__COURIER__", b64("CourierPrime-Regular.ttf")).replace("__REENIE__", b64("ReenieBeanie.ttf"))
(root / "typewriter.html").write_text(html)
print("wrote", root / "typewriter.html")
