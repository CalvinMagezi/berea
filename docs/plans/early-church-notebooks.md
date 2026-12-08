# Early church and classic works in Berea: starter notebooks

Written 2026-12-08. The first slice is built (this branch); the rest is a plan.

## The problem and who has it

A reader who wants the early church today leaves Berea, finds a site, and pays for data to read a
long file. In Uganda that is the common case: entry-level Android phones, data that costs money,
and no commentary or Father to hand when a passage is hard. Berea already carries Bible text,
commentaries and topics offline. What it lacks is the writers the church has read for sixteen
hundred years, in a form that can be opened with no signal.

The value is in two places. For one reader, a prepared notebook turns "where do I start with
Aquinas" or "what did the Fathers say about the Lord's Prayer" into one tap, offline. For a
pastor or a small group leader without a library, it is a teaching resource they could not buy.
Scale for now is small (29 APK downloads in the audit), so the slice is sized to cost almost
nothing, not to guess at demand.

## What is built

- `tool/starter_notebooks.json` is the manifest: which division of which CCEL file, and why.
  `tool/build_starter_notebooks.py` reads CCEL's ThML files (each pinned by SHA-256), cuts the
  named divisions with `tool/ccel_extract.py`, and writes `assets/starter_notebooks.json`.
  `--check` rebuilds in memory and fails if the file differs, the way `build_prayers.dart --check`
  does.
- The app bundles that one file (213 KB, about 50 KB compressed in the APK). The Notes screen has
  a "Starter notebooks" row. A card opens a preview (what is in it, who chose it, each reading with
  its author and dates). "Add to my notebooks" makes an ordinary notebook: the Bible passages in
  the reader's translation, then each reading as a normal notebook reading. It can be searched,
  renamed, added to or deleted like any other. Adding twice opens the same notebook.
- Each reading opens with a header: author and dates, early church or medieval, the work and
  section, the translation, a note that the text is from CCEL and public domain, and the link to
  the full text (copyable). "Licences and sources" credits CCEL, as CCEL asked.

## The first seven notebooks

| Notebook | Era | Readings | Text |
|---|---|---|---|
| Faith, hope and charity: why three | Medieval (Aquinas) | 4 articles | Summa I-II, Q. 62, Arts. 1 to 4 |
| Faith | Medieval (Aquinas) | 6 | II-II Q. 1, 2, 4 |
| Hope | Medieval (Aquinas) | 7 | II-II Q. 17, 18, 20 |
| Charity | Medieval (Aquinas) | 7 | II-II Q. 23, 25 |
| The four cardinal virtues | Medieval (Aquinas) | 10 | I-II Q. 61; II-II Q. 47, 58, 123, 141 |
| Faith, hope and love | Early church (Augustine) | 6 chapters | Enchiridion 3, 7, 8, 114, 117, 121 |
| The Lord's Prayer | Early church (Tertullian, Cyprian) | 8 | On Prayer 1 to 9; On the Lord's Prayer 8 to 27 |

Aquinas is medieval and the app says so on the card, in the preview and on every reading. Articles
of the Summa are quoted whole (objections, "I answer that", replies). Editors' footnotes are left
out and the page markers too; nothing is reworded.

## Rules this follows

- Scripture first (`scripture-first.md`): the app writes nothing for the reader. The only
  maintainer-written words are each notebook's title and one-line description, and "Chosen by
  Berea's maintainer" names the selector. A named person (Calvin) should read those strings.
- Every reading carries author, work, translation, source and link. A reading from an early
  church writer says "early church", from Aquinas says "medieval".
- Selection is a choice, so the manifest records each choice and the preview says who made it.

## Size, for readers on costly data

| What | Raw | Compressed | Cost to the reader |
|---|---|---|---|
| These 7 notebooks (bundled) | 213 KB | about 50 KB | Inside the APK; no extra download |
| 10 more notebooks of this kind | about 300 KB | about 70 KB | Same |
| "Cited in the Fathers" pointer index (spike) | 0.33 MB | | Optional pack |
| Pointers plus 500-character excerpts (spike) | 13.8 MB | 3.5 to 5 MB | Optional pack, on request only |
| Whole anchor paragraphs (spike) | 48 MB | 12 to 16 MB | Optional pack |

The APK is about 58 MB today, so bundled notebooks are under a tenth of a percent of it. Anything
past about 1 MB should be an optional download behind the data guard, pinned by tag and SHA-256
like the commentary packs. `tool/test_starter_notebooks.py` and the Dart tests hold the file under
600 KB.

## What is not built, and the order I would build it

1. More notebooks, by hand, each a manifest entry and a CCEL pin. Candidates, each to be checked
   against the CCEL file before it is added: Augustine on the Sermon on the Mount (Lord's Prayer
   and Beatitudes), Cyril of Jerusalem's lectures on the Creed, the Didache, Athanasius on the
   Incarnation, and Aquinas on prayer (II-II Q. 83) and humility (II-II Q. 161).
2. "Fathers on this verse": the spike's pointer index, shown in the reader as "cited in" (82% of
   pointers come from editors' footnotes, so the label must not say "explains"). New Testament
   first (98.6% of verses have a pointer). This needs a pack builder from the spike's
   `measure_structure.py`, a pinned pack on a data release, and the data guard. It does not need
   anything from this slice except `ccel_extract.py`.
3. A link from a notebook reading to the verses it quotes (Aquinas's scriptural references use
   Vulgate numbering for the Psalms, so this needs the spike's Psalm numeral repair).

## Open points for Calvin

- **Licence wording.** CCEL says the texts are mostly public domain and that quoting and
  translating is fine; selling its files, formatting or derivatives is not. Berea earns nothing, so
  the credit says so. If Berea is ever sold or monetised, revisit this before shipping the file.
- **The Summa translation.** CCEL's file is the Fathers of the English Dominican Province in the
  Benziger edition of 1947, marked Public Domain by CCEL. The translation itself dates from the
  1910s and 1920s, but the 1947 edition's own status was not checked in the US. Ask CCEL or leave
  it, as you decided.
- **Reading the strings.** The notebook titles and descriptions in `tool/starter_notebooks.json`
  and the few interface strings in `lib/starter_notebook_screen.dart` should be read by a named
  person, per the plan.
