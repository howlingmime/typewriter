# Typewriter

A stream-of-consciousness typewriter for macOS. The carriage only goes forward.

- **Backspace** doesn't erase anything. It x's out the last letter, and what you type next follows the struck text.
- **Arrow keys** move the carriage around the page the way a typewriter's carriage and platen do. Moved back over the text, a key prints over whatever is in that cell, and both letters stay visible. Backspace steps left and x's out that cell, space moves one cell without printing, and Return goes to the start of the next line. To return to the end of the text, go past it with → or ↓, or press End or Esc. Moving right past the end on the last line leaves a gap of spaces.
- **Select a passage and press ⌘X** to circle it in pencil. **Click** where it should go and press **⌘V**: a caret and an arrow are drawn to that spot. If you press ⌘V without clicking, it goes to the end. Esc drops the circle, and ⌘Z undoes circles and arrows.
- **Whiteout.** Select text and press **⇧⌘X** to paint correction fluid over it. Or pick **Tools → Whiteout Brush** (⌘2) and drag to brush it on freehand. ⌘[ and ⌘] change the brush size. The fluid is whiter than the toned paper and has a faint rim. It covers only what was already on the page, so you can move the carriage back with the arrows and type the correction on top of it.
- **Pencil.** Pick **Tools → Pencil** (⌘3) and drag to draw freehand marks such as ticks, notes and lines. ⌘1 or Esc returns to typing and selecting. ⌘Z undoes whiteout and pencil marks.
- **⌘S** saves a `.typescript` file. Autosave and Versions work too.
- **⌘E** saves the typescript as a PDF. You can choose whether to show page notes (the pencilled archive note) and the paper tone.
- **⇧⌘E** saves a clean text copy: struck and whited-out text removed, a letter typed over another treated as a replacement (an x typed over a letter deletes it), and moved passages put where the arrows point.
- **⌘I** opens the title page settings: title, draft number and page note. **⌥⌘N** shows or hides page notes on screen.

- **Pencil notes.** Pick **Tools → Pencil Note** (⌘4) and click to write a note at that spot. Click an existing note to scratch it out, and click again to restore it. Inside a note, `~~word~~` scratches that word out, as in `~~maybe~~ yes`. Handwriting is drawn letter by letter, and no two letters are alike. Each letter's outline is reshaped with its own lean, width, height, wobble and flare. Each also gets its own size, tilt, pencil pressure and weight, and sits on a baseline that wanders. Some letters are gone over twice. Scratch-outs come as a line or two, a zigzag or a coil.
- **Import Markdown** (File → Import Markdown…, ⇧⌘O) types a `.md` file onto the page and draws its hand corrections. The front matter sets `title`, `date`, `draft` and `note`. In the body:

  | markup | on the page |
  |---|---|
  | `{first\|final}` | `final` typed over `first` (leftover letters x'd out) |
  | `{first/final}` | `first` whited out, `final` typed on the fluid. A longer `final` runs past the edge of the patch; a shorter one sometimes carries the next word onto the patch too |
  | `{first~final}` | `first` backspaced over (x'd), `final` typed after it |
  | `~~words~~` | typed and x'd out |
  | `__words__` | underlined in pencil |
  | `{{note}}` / `{{>note}}` / `{{<note}}` | pencil note above the last word / in the right margin / in the left margin (`~~words~~` inside a note are scratched out) |
  | `[[1:passage]]` … `^1` | passage circled, arrow drawn to the `^1` spot |

  With `|`, a replacement longer than the word it replaces can't fit in its cells, so it is x'd out and retyped instead.
  From the command line: `Typewriter --import in.md out.typescript [out.pdf] [--clean]`, and `Typewriter --collect out.pdf a.typescript b.typescript … [--title T]` puts several typescripts into one PDF.

`advent/` holds twenty-four poems for 1 to 24 December. `md/` has the marked-up sources, `typescript/` and `pdf/` have the typed results, and `Advent.pdf` is the whole set with a contents sheet. `advent/build.sh` rebuilds everything. Frozen versions to compare against: `advent-v1/` has plain handwriting, `advent-v2/` has per-letter size, tilt and pressure plus scratch-outs, `advent-v3/` gives each poem its own hand, and in `advent-v4/` some whiteouts carry on into the next word. The live `advent/` reshapes every letter.

## Options

Everything here is off by default, so a typescript looks exactly as before unless you choose otherwise. Per-typescript settings are saved in the file:

- **Typescript menu:**
  - Typewriter, each with its own typeface and imprint:
    - Standard Manual (the default).
    - Portable: thin Courier, type bars that bounce, keys that land unevenly so one side of a letter prints fainter.
    - Office Electric: a sans, Letter Gothic–like face, crisp, dead even and black.
    - Heavy Office: condensed slab type, ink spread, double strikes and the odd filled-in "e" or "o".
  - Condition: Clean, Worn, or Quirky (dropped "e", raised "t", heavy "o", light "a").
  - Ribbon: Old (pale and threadbare, the fabric weave showing in the letters), Standard, or New (black and inky, counters filling in now and then). Ribbon Wears Down is in the same submenu, with Tools → Change Ribbon for a fresh one.
  - Key Pressure Shows: quick keys print darker, hesitant keys print faint.
  - Sheet Went in Crooked.
  - Paper: Bond, Onionskin (the next sheet shows through), or Yellow Legal.
  - Age: from New to Fifty Years in a Box, adding foxing, browned edges, a coffee ring, fold lines and a rusted paperclip.
  - Corrections: Fluid, Tape, or Lift-off Ribbon (leaves ghosts of the lifted letters).
  - Pen: Pencil, Fountain Pen, Ballpoint, or Felt Tip.
  - Smudged Graphite.
  - Pencilled Page Numbers.
  - Retype as Next Draft: the clean copy typed fresh as draft N+1, in a new window.
  - Type End Mark (-30-).
- **Tools menu:**
  - Red Ribbon (⌘R).
  - Timed Sitting… (⌥⌘T): when the timer rings the sheet comes out of the machine.
  - Pencil Note has a "Second editor" checkbox: blue pencil, in another hand.
- **View menu:**
  - Detailed Tally: counts struck words, whiteouts and notes.
  - Typewriter Sounds: the margin bell and the carriage return.
- **File menu:**
  - New Letter (⇧⌘N).
  - Save History as Text… keeps everything struck, whited out or typed over in [[brackets]].
  - Save as Marked-up Markdown…: Import Markdown reads it back.
  - Save Pages as PNG… writes each page at 300 dpi.
  - Import Markdown can also add an editorial pass: typos caught, a word typed twice, a smudge retyped, underlines and queries.
- **Save Typescript as PDF:**
  - The second editor's marks can be shown or hidden.
  - Carbon copy: blurred blue-grey type, with no whiteout and no pencil.
  - As scanned: skew, speckle, colour bar and ruler.
  - Archive stamp on the first page.
  - Booklet: two pages to a sheet, ordered for folding.

Markdown front matter can set the same options: `typewriter` (portable, electric, office), `machine`, `ribbon` (old or new, plus wear, e.g. `ribbon: new, wear`), `pressure`, `crooked`, `paper`, `age`, `correction`, `pen`, `smudge`, `page-numbers` and `markup: auto`. In the body, `==red==` types on the red half of the ribbon, and `{{@note}}` is a note by the second editor.

On the command line, `--import` and `--collect` also take `--carbon`, `--scan`, `--stamp`, `--booklet`, `--no-editor`, `--markup`, `--md out.md`, `--png dir` and `--history`.

Build: `./build.sh` → `Typewriter.app`. `Typewriter.app/Contents/MacOS/Typewriter --sample out.pdf [--no-notes]` writes a demo PDF.

Fonts: Courier Prime and Reenie Beanie (SIL OFL), bundled.

## HTML version

`typewriter.html` is a single self-contained file (fonts embedded). Open it in any browser; add `?demo` to the URL for a sample page.
It reads and writes the same `.typescript` files as the Mac app. The current sheet autosaves in the browser.
To change it, edit `web/typewriter.template.html`, then run `python3 web/build.py` to regenerate `typewriter.html`.
Whiteout and pencil are on the toolbar (Type / Whiteout / Pencil, brush width, "White out selection" or ⇧⌘X).
"Save PDF…" uses jsPDF from cdnjs. If that can't load, "Print…" → Save as PDF still works.
