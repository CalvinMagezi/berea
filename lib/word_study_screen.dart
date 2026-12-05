import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import 'app_state.dart';
import 'extras_hint.dart' show lexiconHint;
import 'keep_sheet.dart';
import 'settings_sheet.dart';
import 'study_store.dart' show keptWordKind;
import 'theme.dart';

/// Verses of a word's use loaded at a time; "Show more" loads the next page.
const wordUsesPage = 30;

/// Other words glossed with the pressed English word, at most.
const glossedWordsShown = 6;

/// How many of the BSB's phrases for a word show before "and n more".
const _renderingsShown = 24;

/// Opens a word study on [ref] for the [english] word the reader pressed (its [occurrence] in the
/// verse by stem and its [wordIndex] among the verse's words, from 0), or on the original word at
/// [pos]. Tapping a verse opens it in the reader.
Future<void> showWordStudy(
  BuildContext context,
  AppState s,
  Ref ref, {
  String? english,
  int occurrence = 0,
  int? wordIndex,
  int? pos,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (ctx) => _screen(
        ctx,
        s,
        ref: ref,
        english: english,
        occurrence: occurrence,
        wordIndex: wordIndex,
        pos: pos,
      ),
    ),
  );
}

/// Opens the study of the word with base Strong's number [code], as Search finds it, with no
/// verse to start from. With [english], the study also lists the other words glossed with it.
///
/// With [book], the verses listed are that book's, as if the reader had tapped its chip.
Future<void> showWordStudyOf(
  BuildContext context,
  AppState s,
  String code, {
  String? english,
  Book? book,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (ctx) => _screen(ctx, s, code: code, english: english, book: book),
    ),
  );
}

WordStudyScreen _screen(
  BuildContext ctx,
  AppState s, {
  Ref? ref,
  String? code,
  String? english,
  int occurrence = 0,
  int? wordIndex,
  int? pos,
  Book? book,
}) {
  return WordStudyScreen(
    db: s.db,
    ref: ref,
    code: code,
    book: book,
    english: english,
    occurrence: occurrence,
    wordIndex: wordIndex,
    pos: pos,
    translation: s.settings.translation,
    onGetLexicon: () => showSettingsSheet(ctx, s, show: SettingsPart.lexicon),
    onOpen: (verse) {
      Navigator.of(ctx).popUntil((r) => r.isFirst);
      s.openInReader(verse);
    },
    onKeep: ({required title, required body, required subtitle, verse}) => showKeepSheet(
      ctx,
      s,
      title: title,
      body: body,
      subtitle: subtitle,
      verse: verse,
      kind: keptWordKind,
    ),
  );
}

/// Files a word in a notebook: Save word.
typedef KeepWord = void Function({
  required String title,
  required String body,
  required String subtitle,
  Ref? verse,
});

/// The word under [global] in the verse laid out by the text widget at [textContext], whose first
/// [prefixLength] characters (the verse number) come before [text]. Null when the press is not on
/// a word of [text], as on the verse number or a parallel translation.
({String word, int index, int occurrence})? pressedWord(
  BuildContext textContext,
  Offset global,
  String text,
  int prefixLength,
) {
  final paragraph = _paragraphIn(textContext.findRenderObject());
  if (paragraph == null || !paragraph.hasSize) return null;
  final local = paragraph.globalToLocal(global);
  if (!(Offset.zero & paragraph.size).contains(local)) return null;
  final offset = paragraph.getPositionForOffset(local).offset - prefixLength;
  final hit = wordAt(text, offset);
  return hit == null ? null : (word: hit.word, index: hit.index, occurrence: hit.occurrence);
}

/// The boxes, in global coordinates, that characters [start] to [end] of the verse text occupy in
/// the laid-out verse at [textContext], whose first [prefixLength] characters (the verse number)
/// come before the text. Empty until the text has been laid out.
List<Rect> verseBoxes(BuildContext textContext, int start, int end, int prefixLength) {
  final paragraph = _paragraphIn(textContext.findRenderObject());
  if (paragraph == null || !paragraph.hasSize) return const [];
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: prefixLength + start, extentOffset: prefixLength + end),
  );
  return [for (final b in boxes) b.toRect().shift(paragraph.localToGlobal(Offset.zero))];
}

/// The characters of [text] that make up its [index]th word, as [pressedWord] counts them.
(int, int) wordRange(String text, int index) {
  final m = verseWordPattern.allMatches(text).elementAt(index);
  return (m.start, m.end);
}

RenderParagraph? _paragraphIn(RenderObject? o) {
  if (o == null || o is RenderParagraph) return o as RenderParagraph?;
  RenderParagraph? found;
  o.visitChildren((c) => found ??= _paragraphIn(c));
  return found;
}

/// One original-language word: what it means, how often and where it is used, how it is
/// glossed, which other words stand behind the same English, and every verse that uses it.
class WordStudyScreen extends StatefulWidget {
  final BibleDb db;

  /// The verse the study started from; null for a study opened from a Strong's number.
  final Ref? ref;

  /// The base Strong's number to study, for a study that starts from the word itself.
  final String? code;

  /// The book whose verses the study lists to begin with, for a study opened from a book's words;
  /// null lists every use. Ignored when the word is not used in that book.
  final Book? book;
  final String? english;
  final int occurrence;

  /// The pressed word's place among the verse's words ([verseWordPattern]), which the BSB
  /// translation tables map to its original word exactly.
  final int? wordIndex;
  final int? pos;
  final String translation;
  final void Function(Ref verse) onOpen;

  /// Opens Settings at the full Greek lexicon; null where Settings cannot be reached.
  /// Opens Settings where the optional lexicon packs are; the screen refreshes when it closes, so
  /// a pack installed there shows at once.
  final Future<void> Function()? onGetLexicon;

  /// Null hides Save word.
  final KeepWord? onKeep;

  const WordStudyScreen({
    super.key,
    required this.db,
    required this.onOpen,
    this.ref,
    this.code,
    this.book,
    this.onGetLexicon,
    this.english,
    this.occurrence = 0,
    this.wordIndex,
    this.pos,
    this.translation = defaultTranslation,
    this.onKeep,
  }) : assert(ref != null || code != null, 'a study starts from a verse or from a word');

  @override
  State<WordStudyScreen> createState() => _WordStudyScreenState();
}

class _WordStudyScreenState extends State<WordStudyScreen> {
  /// The verse the study started from. Only the paths that begin at a verse read it.
  Ref get _ref => widget.ref!;

  late final List<WordTag> _verseWords = widget.ref == null
      ? const []
      : widget.db.words(widget.ref!);
  late final List<GlossedWord> _glossed = widget.english == null
      ? const []
      : widget.db.wordsGlossed(widget.english!, k: glossedWordsShown + 1);

  /// The word in this verse being studied; null for a word reached from another word's study.
  WordTag? _tag;

  /// The base Strong's number studied; null until the reader picks a word.
  String? _code;
  LexEntry? _entry;

  /// Every entry under the number, when the study was opened by the number alone and STEPBible
  /// keeps more than one; no entry is the study's own until the reader picks one.
  List<LexEntry> _entries = const [];

  /// The English phrases the BSB's own tables give this word, with how many times each is printed.
  List<({String english, int count})> _renderings = const [];
  ({int uses, int verses}) _count = (uses: 0, verses: 0);
  List<(Book, int)> _books = const [];

  /// The text a Greek word's lists are taken from; null for Hebrew, whose lists use every row.
  String? get _listedText => _code != null && _code!.startsWith('G') ? widget.db.mainTextFor(_code!) : null;

  /// The counts in each printed text that has the word; empty when the database names none.
  List<({String text, int uses, int verses, int books})> _texts = const [];
  List<(String, int)> _glosses = const [];
  Book? _book;
  final _uses = <WordUse>[];
  var _more = false;

  /// True when the BSB tables say the translators supplied the pressed word.
  var _supplied = false;

  /// What the pressed English word leads to; null when the study opened from an original word.
  PressedWord? _press;

  @override
  void initState() {
    super.initState();
    WordTag? start;
    final english = widget.english;
    if (widget.code != null) {
      _study(widget.code!);
      final book = widget.book;
      if (book != null && _books.any((b) => b.$1.id == book.id)) {
        _book = book;
        _uses.clear();
        _loadUses();
      }
      return;
    }
    if (widget.pos != null) {
      start = _verseWords.where((w) => w.pos == widget.pos).firstOrNull;
    } else if (english != null) {
      final press = _press = pressedStudy(
        widget.db,
        _ref,
        english: english,
        translation: widget.translation,
        tags: _verseWords,
        occurrence: widget.occurrence,
        wordIndex: widget.wordIndex,
      );
      _supplied = press.kind == PressKind.supplied;
      // A guess by meaning is not shown as a fact: outside the BSB the study opens with the verse's
      // words and none chosen.
      start = press.kind == PressKind.byMeaning ? null : press.tag;
      // STEP numbers this verse's word differently; the word itself is still known.
      if (start == null && press.kind == PressKind.exact) _study(press.code!);
    }
    if (start != null) _studyTag(start);
  }

  void _studyTag(WordTag w) {
    final code = studyCode(w);
    if (code == null) return;
    final codes = w.strongs.split(' ').where((c) => c.isNotEmpty && !isParticleCode(c));
    _tag = w;
    _study(code, codes.isEmpty ? null : widget.db.lexicon(codes.first));
  }

  /// Loads everything about [code] once, so building the screen reads no SQL.
  void _study(String code, [LexEntry? entry, bool keepEntries = false]) {
    _code = code;
    if (!keepEntries) {
      final all = entry == null ? widget.db.lexiconEntries(code) : const <LexEntry>[];
      _entries = all.length > 1 ? all : const [];
    }
    _entry = entry ?? widget.db.lexicon(code);
    _renderings = widget.db.bsbRenderings(code);
    _count = widget.db.wordCount(code);
    _books = widget.db.wordBooks(code);
    _texts = widget.db.wordCountsByText(code);
    _glosses = widget.db.wordGlosses(code);
    _book = null;
    _uses.clear();
    _loadUses();
  }

  void _loadUses() {
    final page = widget.db.wordUses(
      _code!,
      translation: widget.translation,
      book: _book,
      limit: wordUsesPage + 1,
      offset: _uses.length,
    );
    _more = page.length > wordUsesPage;
    _uses.addAll(page.take(wordUsesPage));
  }

  void _pick(WordTag w) => setState(() {
    _studyTag(w);
  });

  void _switchTo(GlossedWord g) => setState(() {
    _tag = null;
    _study(g.code, g.entry);
  });

  void _filter(Book? b) => setState(() {
    _book = b;
    _uses.clear();
    _loadUses();
  });

  String get _verseLanguage => _ref.book.id < 40 ? 'Hebrew' : 'Greek';

  String get _language => languageOf(_code ?? '', morph: _tag?.morph ?? '');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final english = widget.english;
    return Scaffold(
      appBar: AppBar(title: const Text('Word study')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              if (widget.ref case final ref?) ...[
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: [?english, ref.label].join(', '),
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: ' · ${widget.translation}'),
                    ],
                  ),
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                ),
                const SizedBox(height: 12),
              ],
              if (_code == null) ...[
                Text(
                  english == null
                      ? 'Choose a word from ${_ref.label}.'
                      : _supplied
                      ? 'The translators supplied "$english" here so the English reads well; no '
                            '$_verseLanguage word stands behind it. Choose a word from the verse:'
                      : _unknown(english),
                  style: const TextStyle(height: 1.45),
                ),
                if (_verseWords.isNotEmpty) ..._verseRow(scheme),
                if (english != null && _glossed.isNotEmpty)
                  ..._otherWords(
                    scheme,
                    _sectionHeading(scheme),
                    english,
                    _glossed.take(glossedWordsShown).toList(),
                    'WORDS GLOSSED',
                  ),
              ] else ...[
                ..._header(scheme),
                ..._inThisVerse(scheme),
                ..._bsbRenderings(scheme),
                ..._scholarEntry(scheme),
                ..._body(scheme),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Why no word was opened, when the BSB tables put the pressed word on a word that is not it.
  String _unknown(String english) {
    if (_press?.kind == PressKind.byMeaning) {
      return 'Only the BSB says which $_verseLanguage word stands behind each of its words. '
          'Choose the word you pressed "$english" for from ${_ref.label}:';
    }
    final placed = _press?.bsb;
    final entry = placed == null || placed.code.isEmpty ? null : widget.db.lexicon(placed.code);
    if (entry == null) {
      return 'Berea could not tell which $_verseLanguage word is behind "$english" here. '
          'It may be a word the translators added. Choose one:';
    }
    return 'The BSB writes "$english" here, but the $_verseLanguage has no word for it. '
        'It stands on ${entry.lemma} ("${entry.gloss}"). Choose a word from the verse:';
  }

  /// The form of the word as this verse prints it, without accents; empty from another word's study.
  String get _hereForm => _tag == null ? '' : cleanOriginal(_tag!.original);

  /// The letter STEPBible adds to a number to tell its entries apart (G, H, I), or a dash for none.
  static String _entryLetter(String key) => RegExp(r'[A-Za-z]$').hasMatch(key) ? key.substring(key.length - 1) : '-';

  List<Widget> _header(ColorScheme scheme) {
    final e = _entry;
    final lemma = e?.lemma ?? _hereForm;
    final pos = e == null ? '' : partOfSpeech(e.pos);
    return [
      Text(
        lemma,
        style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 34, height: 1.2),
      ),
      Text(
        [
          if (e != null && e.translit.isNotEmpty) e.translit,
          _language,
          if (pos.isNotEmpty) pos,
          // Without an entry the number is all there is to say about the word.
          if (e == null) _code!,
        ].join(' · '),
        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
      ),
      if (_entries.length > 1) ...[
        const SizedBox(height: 12),
        Text(
          "STEPBible lists ${_entries.length} entries under $_code. The first is shown; choose another to see it:",
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final o in _entries)
              ChoiceChip(
                label: Text([_entryLetter(o.key), o.gloss].join(' · ')),
                selected: o.key == e?.key,
                onSelected: (_) => setState(() => _study(_code!, o, true)),
              ),
          ],
        ),
      ],
      const SizedBox(height: 16),
      if (e != null)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.onKeep != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save word'),
                onPressed: () => _keep(e, lemma),
              ),
          ],
        ),
    ];
  }

  TextStyle _sectionTitle(ColorScheme scheme) =>
      TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: scheme.onSurface);

  /// How the BSB publisher's translation tables render the word: every English phrase, most
  /// printed first, with its count. Only the BSB has such tables; another translation's study
  /// opens with nothing here.
  List<Widget> _bsbRenderings(ColorScheme scheme) {
    if (_renderings.isEmpty) return const [];
    final shown = _renderings.take(_renderingsShown).toList();
    final rest = _renderings.length - shown.length;
    return [
      const SizedBox(height: 24),
      Text('How the BSB translates it', style: _sectionTitle(scheme)),
      const SizedBox(height: 2),
      Text(
        "Every English phrase the BSB publisher's tables give for ${_code!}, with how many times each is printed.",
        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final r in shown)
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text('${r.english.isEmpty ? 'no English word of its own' : r.english} · ${r.count}'),
            ),
        ],
      ),
      if (rest > 0)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'and $rest more, printed less often',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ),
    ];
  }

  /// How this verse prints the word, and the verse's original words one tap from the right one.
  List<Widget> _inThisVerse(ColorScheme scheme) {
    final tag = _tag;
    final here = _hereForm;
    if (tag == null && _verseWords.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      Text('In this verse', style: _sectionTitle(scheme)),
      if (tag != null && here.isNotEmpty && here != (_entry?.lemma ?? here))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'In ${_ref.label}: $here (${tag.translit}), '
            '"${cleanGloss(tag.gloss, strongs: tag.strongs)}"',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
        ),
      if (_verseWords.isNotEmpty) ..._verseRow(scheme),
    ];
  }

  /// The lexicon's own entry as the scholars wrote it, one tap away and closed to begin with.
  List<Widget> _scholarEntry(ColorScheme scheme) {
    final greek = _code!.startsWith('G');
    // A Middle Liddell entry's definition lives in its own optional pack; with the pack it shows.
    final fromPack = _entry?.source == 'ML' && greek ? widget.db.middleLiddell(_entry!.key) : null;
    final definition = fromPack ?? _entry?.definition ?? '';
    final packed = fromPack != null;
    final full = greek ? widget.db.fullLexicon(_entry?.key ?? _code!) : null;
    final getPack = widget.onGetLexicon == null
        ? null
        : () async {
            await widget.onGetLexicon!();
            if (mounted) setState(() => _study(_code!, _entry, true));
          };
    final get = full == null && greek && !widget.db.hasFullLexicon ? getPack : null;
    final getMiddleLiddell = _entry?.source == 'ML' && greek && !widget.db.hasMiddleLiddell
        ? getPack
        : null;
    final named = _entry == null
        ? ''
        : greek
        ? definitionSourceLine(_entry!.source, definition.isNotEmpty, packInstalled: packed)
        : hebrewSourceLine(_entry!.source);
    final nameCut = _entry?.nameSummary ?? false;
    final gloss = _entry?.gloss ?? '';
    if (definition.isEmpty && full == null && get == null && named.isEmpty && gloss.isEmpty && !nameCut) {
      return const [];
    }
    return [
      const SizedBox(height: 8),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text("Scholar's lexicon entry", style: _sectionTitle(scheme)),
        subtitle: Text("Strong's $_code"),
        children: [
          if (gloss.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text("STEPBible lists it as: $gloss", style: const TextStyle(height: 1.4)),
            ),
          if (definition.isNotEmpty)
            SelectableText(definition, style: const TextStyle(height: 1.5)),
          if (nameCut)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                "STEPBible's summary sentence for this name is not shown.",
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12, height: 1.4),
              ),
            ),
          if (named.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                named,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12, height: 1.4),
              ),
            ),
          if (getMiddleLiddell != null) _MiddleLiddellHint(onGet: getMiddleLiddell),
          if (get != null) _LexiconHint(onGet: get),
          if (full != null)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Full LSJ entry'),
              children: [SelectableText(full, style: const TextStyle(height: 1.45))],
            ),
        ],
      ),
    ];
  }

  /// Files the word as a note titled with the word and its gloss; see [keptWordBody].
  void _keep(LexEntry e, String lemma) {
    final from = _tag == null ? null : _ref;
    widget.onKeep!(
      title: e.gloss.isEmpty ? lemma : '$lemma, ${e.gloss}',
      body: keptWordBody(
        code: _code!,
        meaning: e.definition.isEmpty ? e.gloss : e.definition,
        source: e.definition.isEmpty ? "STEPBible's gloss." : definitionSourceName(e.source),
        translit: e.translit,
        language: _language,
        from: from,
        translation: widget.translation,
      ),
      subtitle: [
        if (e.gloss.isNotEmpty) e.gloss,
        _code!,
        if (from != null) 'from ${from.label}, ${widget.translation}',
      ].join(' · '),
      verse: from,
    );
  }

  /// How often the word is used, each count naming the printed text it is taken from. Greek in
  /// two texts that agree says so once; texts that differ each get a line.
  List<String> get _usageLines {
    if (_count.uses == 0) return const ['Not found anywhere else in the tagged text.'];
    String count(({String text, int uses, int verses, int books}) t) =>
        '${_times(t.uses)} in ${_plural(t.verses, 'verse')} across ${_plural(t.books, 'book')}';
    if (_texts.isEmpty) {
      return ['You will find it ${count((text: '', uses: _count.uses, verses: _count.verses, books: _books.length))}.'];
    }
    if (_texts.length == 1) return ['You will find it ${count(_texts.single)} in ${_texts.single.text}.'];
    final a = _texts.first, b = _texts.last;
    if (a.uses == b.uses && a.verses == b.verses && a.books == b.books) {
      return ['You will find it ${count(a)}, the same in ${a.text} and in ${b.text}.'];
    }
    return [for (final t in _texts) 'In ${t.text}: ${count(t)}.'];
  }

  /// The original words of the verse, so a wrong guess is one tap from the right word.
  List<Widget> _verseRow(ColorScheme scheme) => [
    const SizedBox(height: 16),
    Text(
      'Words in ${_ref.label}',
      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
    ),
    const SizedBox(height: 6),
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: _ref.book.id < 40,
      child: Row(
        textDirection: _ref.book.id < 40 ? TextDirection.rtl : TextDirection.ltr,
        children: [
          for (final w in _verseWords)
            if (studyCode(w) != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  selected: identical(w, _tag),
                  showCheckmark: false,
                  onSelected: (_) => _pick(w),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(cleanOriginal(w.original), style: const TextStyle(fontSize: 17)),
                      Text(
                        cleanGloss(w.gloss, strongs: w.strongs),
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    ),
  ];

  TextStyle _sectionHeading(ColorScheme scheme) => TextStyle(
    fontSize: 12,
    letterSpacing: 0.8,
    fontWeight: FontWeight.w700,
    color: scheme.onSurfaceVariant,
  );

  List<Widget> _body(ColorScheme scheme) {
    final heading = _sectionHeading(scheme);
    final others = _glossed.where((g) => g.code != _code).take(glossedWordsShown).toList();
    final english = widget.english;
    return [
      const SizedBox(height: 24),
      Text('How it is used', style: _sectionTitle(scheme)),
      const SizedBox(height: 6),
      for (final line in _usageLines) Text(line),
      if (_glosses.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text("STEPBible's glosses", style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (g, n) in _glosses.take(8))
              Chip(label: Text('$g · $n'), visualDensity: VisualDensity.compact),
          ],
        ),
      ],
      if (_books.length > 1) ...[
        const SizedBox(height: 10),
        Text(
          _listedText == null
              ? 'By book (tap to show only that book)'
              : 'By book in $_listedText (tap to show only that book)',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (b, n) in _books)
              FilterChip(
                label: Text('${b.name} $n'),
                visualDensity: VisualDensity.compact,
                selected: _book?.id == b.id,
                onSelected: (on) => _filter(on ? b : null),
              ),
          ],
        ),
      ],
      if (english != null && others.isNotEmpty)
        ..._otherWords(scheme, heading, english, others, 'OTHER WORDS GLOSSED'),
      const SizedBox(height: 24),
      Text(
        _book == null
            ? (_listedText == null ? 'EVERY VERSE' : 'EVERY VERSE IN ${_listedText!.toUpperCase()}')
            : 'IN ${_book!.name.toUpperCase()}',
        style: heading,
      ),
      for (final u in _uses) _UseTile(use: u, onTap: () => widget.onOpen(u.ref)),
      if (_more)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(_loadUses), child: const Text('Show more')),
        ),
    ];
  }

  /// The original words English [english] also stands for, each one tap from its own study.
  List<Widget> _otherWords(
    ColorScheme scheme,
    TextStyle heading,
    String english,
    List<GlossedWord> others,
    String title,
  ) => [
    const SizedBox(height: 24),
    Text('$title "${english.toUpperCase()}"', style: heading),
    const SizedBox(height: 2),
    Text(
      'One English word can stand for several Hebrew and Greek words.',
      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
    ),
    for (final g in others)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          '${g.entry?.lemma ?? g.code}  ${g.entry?.translit ?? ''}',
          style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 17),
        ),
        subtitle: Text(
          '${languageOf(g.code)} · ${g.code} · "${g.entry?.gloss ?? ''}" · glossed '
          '"$english" ${_times(g.glossed)} of ${g.uses}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _switchTo(g),
      ),
  ];

  static String _times(int n) => n == 1 ? 'once' : (n == 2 ? 'twice' : '$n times');
  static String _plural(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
}


/// One verse that uses the word, with the English words that render it marked.
class _UseTile extends StatelessWidget {
  final WordUse use;
  final VoidCallback onTap;
  const _UseTile({required this.use, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = use.text;
    final marks = text == null
        ? const <(int, int)>[]
        : ({for (final w in use.words) ...glossRanges(text, w.gloss, strongs: w.strongs)}.toList()
            ..sort((a, b) => a.$1.compareTo(b.$1)));
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in marks) {
      if (start < at) continue;
      spans
        ..add(TextSpan(text: text!.substring(at, start)))
        ..add(
          TextSpan(
            text: text.substring(start, end),
            style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary),
          ),
        );
      at = end;
    }
    final here = use.words.map((w) => cleanOriginal(w.original)).toSet().join(', ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${use.ref.label} · $here',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                fontFamilyFallback: scriptureFontFallback,
              ),
            ),
            const SizedBox(height: 2),
            text == null
                ? Text(
                    'Not at this reference in this translation.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                : Text.rich(
                    TextSpan(
                      style: scriptureStyle(context),
                      children: [
                        ...spans,
                        TextSpan(text: text.substring(at)),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

/// Says that this entry's definition is an optional download of its own, with a way to it.
class _MiddleLiddellHint extends StatelessWidget {
  final VoidCallback onGet;
  const _MiddleLiddellHint({required this.onGet});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: TextButton(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: onGet,
      child: const Text("Download Middle Liddell's definitions in Settings"),
    ),
  );
}

/// Says what the complete Greek lexicon would add here, with a way to it.
class _LexiconHint extends StatelessWidget {
  final VoidCallback onGet;
  const _LexiconHint({required this.onGet});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(lexiconHint, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: onGet,
          child: const Text('Download in Settings'),
        ),
      ],
    ),
  );
}

/// Whose words a Greek entry's definition is, or why there is none: the lexicon says so under the
/// definition, and for an entry without one in its place.
String definitionSourceLine(String source, bool hasDefinition, {bool packInstalled = false}) =>
    switch (source) {
  'AS' => 'Abbott-Smith (1922), corrected and adapted by Tyndale House scholars (STEPBible).',
  'ML' when packInstalled =>
    'Middle Liddell (An Intermediate Greek-English Lexicon), Perseus Digital Library, through the '
        'STEPBible lexicon, under the Creative Commons Attribution-ShareAlike licence. Berea '
        'removed the markup.',
  'ML' =>
    "This entry's definition is Middle Liddell's, from Perseus, under a share-alike licence, and "
        'is not in this download; only its gloss is shown.',
  _ => hasDefinition ? '' : "STEPBible gives no source for this entry's definition; only its gloss is shown.",
};

/// Whose words a Hebrew entry's definition is, when the database says: the Strong's Hebrew
/// Dictionary the OpenScriptures project digitised. Nothing for the default Brown-Driver-Briggs
/// abridgement, whose source line waits on decision 9.
String hebrewSourceLine(String source) => source == 'OS'
    ? "Strong's Hebrew Dictionary (1890), as digitised by the OpenScriptures project (CC BY 4.0)."
    : '';

/// The work a definition is from, for a kept word's source line.
String definitionSourceName(String source) => switch (source) {
  'AS' => 'Abbott-Smith (1922), corrected and adapted by Tyndale House scholars (STEPBible).',
  'OS' => hebrewSourceLine(source),
  _ => 'The STEPBible lexicon.',
};
