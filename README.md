# Typewriter

A stream-of-consciousness typewriter for macOS. The carriage only goes forward.

- **Backspace** doesn't erase anything. It x's out the last letter, and what you type next follows the struck text.
- **Arrow keys** move the carriage around the page the way a typewriter's carriage and platen do. Moved back over the text, a key prints over whatever is in that cell, and both letters stay visible. Backspace steps left and x's out that cell, space moves one cell without printing, and Return goes to the start of the next line. To return to the end of the text, go past it with → or ↓, or press End or Esc. Moving right past the end on the last line leaves a gap of spaces.
- **Select a passage and press ⌘X** to circle it in pencil. **Click** where it should go and press **⌘V**: a caret and an arrow are drawn to that spot. If you press ⌘V without clicking, it goes to the end. Esc drops the circle, and ⌘Z undoes circles and arrows.
- **⌘S** saves a `.typescript` file. Autosave and Versions work too.
- **⌘E** saves the typescript as a PDF. You can choose whether to show page notes (the pencilled archive note) and the paper tone.
- **⇧⌘E** saves a clean text copy: struck text removed, a letter typed over another treated as a replacement (an x typed over a letter deletes it), and moved passages put where the arrows point.
- **⌘I** opens the title page settings: title, draft number and page note. **⌥⌘N** shows or hides page notes on screen.

Build: `./build.sh` → `Typewriter.app`. `Typewriter.app/Contents/MacOS/Typewriter --sample out.pdf [--no-notes]` writes a demo PDF.

Fonts: Courier Prime and Reenie Beanie (SIL OFL), bundled.

## HTML version

`typewriter.html` is a single self-contained file (fonts embedded). Open it in any browser; add `?demo` to the URL for a sample page.
It reads and writes the same `.typescript` files as the Mac app. The current sheet autosaves in the browser.
To change it, edit `web/typewriter.template.html`, then run `python3 web/build.py` to regenerate `typewriter.html`.
"Save PDF…" uses jsPDF from cdnjs. If that can't load, "Print…" → Save as PDF still works.
