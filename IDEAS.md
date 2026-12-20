# Ideas

Possible directions for the typewriter, roughly grouped. Each one should keep the
core rule: nothing is ever erased; every change leaves a mark.

Status: **[built]** is in the Mac app (off by default; the defaults keep the original
look), **[partly]** is partly done, and anything unmarked isn't built yet. The HTML
version keeps all the new settings in the files it opens and saves, and draws red
ribbon and the second editor's notes, but not the other options.

## The machine

- [built] **Ribbon wear.** The ribbon fades over a long session and darkens when it's
  changed (File → Change Ribbon). Letters near the end of a page are paler than
  at the top. Old typescripts keep the ribbon they were typed with.
  → Typescript → Ribbon → Ribbon Wears Down; Tools → Change Ribbon. Typescript →
  Ribbon also starts it Old (pale, threadbare) or New (black, inky).
- [built] **Red half of the ribbon.** A key toggles the bichrome ribbon to red, for
  headings, totals, or a line typed in anger (see "Ribbon", 10 Dec).
  → Tools → Red Ribbon (⌘R); `==text==` in Markdown.
- [partly] **Machine personalities.** Different machines to type on, each with quirks
  that stay with it: a dropped "e", a raised "t", a sticky shift that capitalises
  half a letter, a misaligned "o" that punches through. Courier, Pica or Elite
  type, 10 or 12 pitch.
  → Typescript → Typewriter (Standard Manual, Portable, Office Electric, Heavy Office)
  and Typescript → Condition (Worn / Quirky). No 10/12 pitch choice yet.
- [built] **Key pressure.** Type faster and the letters print harder and darker. A
  hesitant key prints faint. The ink would record how the writing went.
  → Typescript → Key Pressure Shows.
- [built] **The bell.** A soft ding five characters before the right margin, then the
  carriage return sound and a little scroll. Sounds off by default.
  → View → Typewriter Sounds.
- **Margin release and half-spacing.** Hold a key to type into the margin, or
  roll the platen half a line for footnote marks and squeezed-in corrections.
- [built] **Carbon copy.** Each typescript also has a carbon: blurrier, bluish-grey,
  with whiteout marks missing (whiteout doesn't reach the carbon) and the x-outs
  showing through. It exports as its own PDF.
  → An option when saving a PDF (`--carbon`).
- [partly] **Paper feed.** The page can go in slightly crooked, so every line slopes a
  little. Re-inserting a page to add a line (the carriage moved to another page
  by hand) never lines up exactly.
  → Typescript → Sheet Went in Crooked. Re-inserting a sheet out of line isn't built.

## Correction and editing

- [built] **Correction tape and lift-off ribbon.** Alternatives to whiteout: lift-off
  leaves a ghost impression, and tape leaves a faintly visible rectangle.
  → Typescript → Corrections.
- [partly] **Correction paper strip.** It covers a word with a hairline edge and a
  slightly different white, like a pasted-on slip.
  → Correction tape stands in for it.
- **Paste-ups.** Cut a paragraph and tape it in elsewhere: a strip of paper with
  its own slightly different tone and a shadow edge, held by a strip of yellowed
  Sellotape. This is the physical version of the circle-and-arrow move.
- **Interleaved insertion sheets.** A long insertion goes on its own half-sheet
  (page "3a") with a pencilled "insert A" caret on the main page.
- [partly] **Proof marks.** A richer pencil vocabulary: stet with dots under a struck
  word, ¶ for a new paragraph, # for a space, transpose loops between two
  words, delete squiggles, capitals triple-underlined.
  → They can be written as pencil notes (`{{stet}}`, `{{¶}}`), but aren't drawn as marks.
- [built] **Second editor.** Notes in a second hand and a different pencil (blue or red
  crayon, or ink), so "author" and "editor" marks can be told apart and shown
  or hidden separately in the PDF.
  → Pencil Note → Second editor; `{{@note}}`; can be hidden when saving a PDF.
- [built] **Clean copy as draft N+1.** "Retype" produces the next draft: a fresh
  typescript of the clean text, with the draft number bumped and the old draft
  kept. The drafts of a piece can then be paged through as an archive folder.
  → Typescript → Retype as Next Draft.
- **Diff between drafts.** Show what changed from draft 2 to draft 3 as an
  editor's comparison: lines pencilled in the margin where they differ.

## Handwriting

- **Learn the user's hand.** Draw a dozen letters with the mouse or trackpad,
  and the notes use those shapes (with the per-letter variation on top), so the
  pencil notes are actually yours.
- **Pressure from the trackpad.** Force Touch pressure sets the pencil weight
  of freehand marks and notes.
- [built] **Ink pen as well as pencil.** A fountain pen with pooling at stroke ends, a
  ballpoint with skips, and a felt tip. Each has its own colour and smudge.
  → Typescript → Pen: fountain, ballpoint, felt tip.
- [built] **Smudging.** Graphite near the left edge smears slightly toward the right,
  as a right-handed writer's palm would drag it.
  → Typescript → Smudged Graphite.
- **Doodles.** A small library of margin doodles (stars, boxes, a tree, a cat)
  drawn by the same varying hand, for the advent poems and beyond.

## The paper

- [partly] **Paper stock.** Onionskin (thin, translucent, with the next page's typing
  faintly visible through), bond, foolscap, yellow legal and index cards.
  → Typescript → Paper: onionskin (with show-through), yellow legal. No foolscap or index cards.
- [built] **Ageing.** A slider from fresh to fifty years old: foxing spots, edge
  browning, a rusted paperclip mark, a coffee ring, a fold line through the
  middle.
  → Typescript → Age.
- [partly] **Archive dressing.** A folder cover sheet, a stamped accession number, a
  box/folder label typed on a sticker, and a ruler and colour bar in the scan
  margin, as if the PDF came from a library digitisation.
  → Archive stamp when saving a PDF (`--stamp`). No folder cover sheet.
- [built] **Scan look.** Export as if photocopied or scanned: a slight skew, grey
  speckle, a dark edge where the lid didn't close and lower resolution.
  → An option when saving a PDF (`--scan`).

## Writing modes

- [partly] **Advent and other calendars.** A built-in way to make a dated sequence: one
  sheet per day, opened in order, with the day's page locked until its date. The
  advent project, generalised.
  → `advent/build.sh` builds a dated set; nothing in the app locks days.
- [partly] **Morning pages.** Three pages a day with no backspace at all (x-out only),
  and the date and time pencilled automatically. Past days are filed into a box.
  → Timed Sitting covers the time limit; no page target yet.
- [built] **Timed sittings.** A visible kitchen timer. When it rings the page is pulled
  out of the machine and filed, unfinished or not.
  → Tools → Timed Sitting… (⌥⌘T).
- [partly] **Letters.** A letter template with the date top-right, an address block and
  a signature space for the user's hand. Envelopes typed to match.
  → File → New Letter types the date. No envelopes or signature yet.
- **Shared sheet.** Two people at one typewriter, taking turns line by line,
  each with their own ribbon colour and pencil.

## Import and export

- [built] **Markdown round trip.** Export a typescript back to the marked-up Markdown,
  so a typed-and-corrected session can be edited as text and re-imported.
  → File → Save as Marked-up Markdown… (`--md`). Brushed whiteout and freehand pencil are left out.
- [built] **Random editorial pass.** "Mark up for me": take a clean poem and generate
  plausible corrections (synonyms whited out, a transposed word, a circled
  line, a margin query), so imported text gets a history it never had.
  → A checkbox when importing Markdown; `markup: auto`; `--markup`.
- [partly] **Collections with tables of contents** generated from titles (already in
  `advent/build.sh`), plus running heads and a typed colophon.
  → `--collect` and `advent/build.sh`; no running heads or colophon.
- [built] **Print-ready booklet.** Impose pages for a folded A5 booklet or zine.
  → An option when saving a PDF (`--booklet`).
- [built] **Image export per page** (PNG at 300 dpi) for sharing a single sheet.
  → File → Save Pages as PNG… (`--png`).
- [built] **Plain-text twin.** Alongside the PDF, a `.txt` that keeps the struck
  material in `[[brackets]]`, for readers who want the history in text.
  → File → Save History as Text… (`--history`).

## Comparing versions

- **Version shelf.** A built-in version of the `advent-v1 … v4` folders: freeze
  a collection's current state with a label, and flip between frozen versions
  of a page with ← / →, or see two side by side.
- **Onion-skin comparison.** Overlay two versions of a page at 50%, to see how
  the hand or the corrections changed between iterations.

## Small things

- [built] A word count that counts struck words separately ("212 words, 31 struck").
- A tally of corrections per page in the footer: whiteouts, x-outs, notes.
- [built] A pencilled page number in the corner as well as the typed folio, slightly
  different each page.
- Holding ⌥ while typing types the letter twice, lightly offset, as with a
  heavy-handed key.
- [partly] A typed "-30-" or "###" at the end of a finished piece, offered when the
  document is closed.
