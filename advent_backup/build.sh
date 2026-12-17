#!/bin/zsh
# Typesets the advent poems: md/*.md → typescript/*.typescript and pdf/*.pdf,
# plus Advent.pdf (contents sheet and all twenty-four, in order).
set -e
cd "$(dirname "$0")"
TW=../Typewriter.app/Contents/MacOS/Typewriter
[[ -x $TW ]] || TW=../.build/release/Typewriter
mkdir -p typescript pdf

# The contents sheet, typed from the poems' titles.
python3 - <<'PY'
import glob, re
rows = []
for f in sorted(glob.glob("md/[0-9][0-9]-*.md")):
    if f.startswith("md/00-"): continue
    t = re.search(r"^title:\s*(.+)$", open(f).read(), re.M).group(1).strip()
    d = int(f[3:5])
    rows.append(f"{t} " + "." * (44 - len(t)) + f" {d:>2} December")
open("md/00-contents.md", "w").write(
    "---\ntitle: Advent\ndate: 2026-12-24 23:58\ndraft: 1\nnote: Box 12 · Folder 1 · contents\n---\n\n"
    + rows[0].replace(" ", "{{twenty-four poems, one a day}} ", 1) + "\n" + "\n".join(rows[1:]) + "\n")
PY

list=()
for md in md/*.md; do
  name=${md:t:r}
  $TW --import $md typescript/$name.typescript pdf/$name.pdf
  list+=(typescript/$name.typescript)
done
$TW --collect Advent.pdf $list --title "Advent"
echo "Typeset ${#list} typescripts → advent/pdf, advent/typescript, advent/Advent.pdf"
