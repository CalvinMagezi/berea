import 'dart:async';

import 'package:berea_harness/berea_harness.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'book_scope_bar.dart';
import 'commentary_sheet.dart';
import 'theme.dart';
import 'topic_screen.dart';

const _sheetHeight = 0.9;

/// Sentences, verses and topics listed before "Show all".
const _listed = 6;
const _choicesShown = 18;
const _topicsListed = 40;

/// How long the sheet waits after the last tapped word before it looks, so that picking several
/// words looks once.
const _pause = Duration(milliseconds: 450);

/// The verse with a way to ask about any of its words: tap words in the verse, or pick a name or a
/// title, or type words, and see what the installed commentaries, the Bible and the topic books
/// print about them. Words side by side are one phrase; words apart are looked for together. Every
/// line says the rule that found it and the work it is from. Berea writes no answer of its own.
///
/// [phrase] opens the sheet already asking about those words.
Future<void> showExplain(BuildContext context, AppState s, Ref verse, {String? phrase}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: _sheetHeight,
      child: ExplainPanel(state: s, verse: verse, phrase: phrase),
    ),
  );
}

class ExplainPanel extends StatefulWidget {
  final AppState state;
  final Ref verse;
  final String? phrase;
  const ExplainPanel({super.key, required this.state, required this.verse, this.phrase});

  @override
  State<ExplainPanel> createState() => _ExplainPanelState();
}

class _ExplainPanelState extends State<ExplainPanel> {
  final _typed = TextEditingController();
  final _scroll = ScrollController();
  Timer? _waitingForTaps;

  /// The verse as the sheet reads it, and the positions of its words that are picked.
  late final String _text = _s.db
      .passage(widget.verse, translation: _s.settings.translation)
      .map((v) => v.text)
      .join(' ')
      .trim();
  late final List<VerseWord> _words = verseWords(_text);
  var _picks = <int>{};
  late BookScope _scope = BookScope.book(widget.verse.book.id);
  String? _phrase;
  Explanation? _found;
  var _waiting = false;
  var _failed = false;
  var _request = 0;

  AppState get _s => widget.state;

  @override
  void initState() {
    super.initState();
    final first = widget.phrase;
    if (first != null && first.trim().isNotEmpty) {
      _typed.text = first.trim();
      _picks = picksOf(_words, first) ?? {};
      _ask(first);
    }
  }

  @override
  void dispose() {
    _waitingForTaps?.cancel();
    _typed.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _ask(String text) async {
    _waitingForTaps?.cancel();
    final phrase = text.trim();
    final request = ++_request;
    if (phrase.isEmpty) {
      setState(() {
        _phrase = null;
        _found = null;
        _waiting = false;
      });
      return;
    }
    setState(() {
      _phrase = phrase;
      _waiting = true;
      _failed = false;
    });
    try {
      final found = await _s.explain(
        phrase,
        widget.verse,
        translation: _s.settings.translation,
        scope: _scope,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _found = found;
        _waiting = false;
      });
    } on Object catch (e) {
      debugPrint('Explain failed: $e');
      if (!mounted || request != _request) return;
      setState(() {
        _failed = true;
        _waiting = false;
      });
    }
  }

  /// The words of the verse are the picks; the field shows them in the verse's order, with a gap
  /// mark between words that are not side by side, and a look starts once the taps pause.
  void _picked() {
    final text = pickedPhrases(_text, _words, _picks).join(' $explainGap ');
    _typed.text = text;
    _waitingForTaps?.cancel();
    if (text.isEmpty) {
      _ask('');
      setState(() {});
      return;
    }
    setState(() {});
    _waitingForTaps = Timer(_pause, () => _ask(text));
  }

  void _tapWord(int i) {
    _picks = {..._picks};
    if (!_picks.remove(i)) _picks.add(i);
    _picked();
  }

  /// A name or word under the verse is a tap on every place the verse says it.
  void _tapChoice(String choice) {
    final places = picksOf(_words, choice);
    if (places == null) {
      _typed.text = choice;
      _typedWords(choice);
      _ask(choice);
      return;
    }
    _picks = places.every(_picks.contains) ? _picks.difference(places) : {..._picks, ...places};
    _picked();
  }

  /// The field was typed in: its words are picks where the verse has them as written.
  void _typedWords(String text) {
    _waitingForTaps?.cancel();
    setState(() => _picks = picksOf(_words, text) ?? {});
  }

  void _clear() {
    _waitingForTaps?.cancel();
    _typed.clear();
    _picks = {};
    _ask('');
  }

  void _setScope(BookScope scope) {
    if (scope == _scope) return;
    setState(() => _scope = scope);
    if (_phrase != null) _ask(_phrase!);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    final phrase = _phrase == null ? null : ExplainQuery(_phrase!);
    final text = _text;
    final choices = explainChoices(text, isName: _s.db.isName).take(_choicesShown).toList();
    final found = _found;
    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(
          widget.verse.label,
          style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 22),
        ),
        Text(
          'Explain · from the commentaries, the Bible and the topic books on this device',
          style: muted.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 12),
        if (text.isNotEmpty)
          _PickableVerse(
            text: text,
            words: _words,
            picks: _picks,
            marks: phrase?.exactMarks(text) ?? const [],
            style: scriptureStyle(context),
            onTap: _tapWord,
          ),
        const SizedBox(height: 12),
        Text(
          'Tap words in the verse, or the names and words below. Tap again to take one off.',
          style: muted,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 0,
          children: [
            for (final c in choices)
              FilterChip(
                label: Text(c),
                selected: _choiceOn(c),
                showCheckmark: false,
                onSelected: (_) => _tapChoice(c),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _typed,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Words to look for',
            border: const OutlineInputBorder(),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_typed.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear the words',
                    icon: const Icon(Icons.close),
                    onPressed: _clear,
                  ),
                IconButton(
                  tooltip: 'Look for these words',
                  icon: const Icon(Icons.search),
                  onPressed: () => _ask(_typed.text),
                ),
              ],
            ),
          ),
          onChanged: _typedWords,
          onSubmitted: _ask,
        ),
        if (phrase != null && phrase.together)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${phrase.quoted} are not side by side, so Berea looks for sentences and verses that '
              'have all of them, each as written.',
              style: muted,
            ),
          ),
        const SizedBox(height: 8),
        if (phrase == null)
          Text(
            'Berea looks for the exact words in the sentences of your commentaries and in the Bible. '
            'Each line shows its source and the rule that found it. Berea writes no answer of its own.',
            style: muted,
          )
        else if (phrase.isTooCommon)
          Text(
            'That is one of the plainest words, in nearly every verse and comment. Add a name or '
            'another word to it.',
            style: muted,
          )
        else ...[
          if (_waiting) const LinearProgressIndicator(),
          if (_failed) Text('Looking for these words did not finish. Try again.', style: muted),
          if (found != null) ..._results(context, phrase, found),
        ],
      ],
    );
  }

  /// True when the verse's places for [choice] are all picked.
  bool _choiceOn(String choice) {
    final places = picksOf(_words, choice);
    return places != null && places.every(_picks.contains);
  }

  List<Widget> _results(BuildContext context, ExplainQuery phrase, Explanation found) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    final verse = widget.verse;
    final quoted = phrase.quoted;
    final c = found.commentary;
    final first = verse.verseStart ?? 1;
    final last = verse.verseEnd ?? first;
    final nearLabel = Ref(
      verse.book,
      verse.chapter,
      first > explainNearbyVerses ? first - explainNearbyVerses : 1,
      last + explainNearbyVerses,
    ).label;
    final library = _s.commentary.library;
    final hereExact = [
      for (final x in c.here)
        if (x.exact) x,
    ];
    final nearExact = [
      for (final x in c.nearby)
        if (x.exact) x,
    ];
    final wordsOnly = [
      for (final x in [...c.here, ...c.nearby])
        if (!x.exact) x,
    ];
    final entries = found.bible.entries;
    final bible = found.bible;
    final inScope = _scope.label;
    final counted = [
      if (hereExact.length + nearExact.length > 0)
        '${countOf(hereExact.length + nearExact.length, 'sentence')} on and beside this verse',
      if (c.elsewhere.isNotEmpty)
        '${countOf(c.elsewhere.length, 'sentence')} elsewhere in $inScope',
      if (bible.earlier.isNotEmpty) countOf(bible.earlier.length, 'earlier verse'),
      if (bible.topics.isNotEmpty) countOf(bible.topics.length, 'topic'),
      if (entries.isNotEmpty) countOf(entries.length, 'filed line'),
    ];
    return [
      const SizedBox(height: 4),
      _AnswerCard(state: _s, verse: verse, phrase: phrase, card: found.card),
      const SizedBox(height: 8),
      // Everything the sheet listed before the card, in the same order, under one fold.
      _Fold(
        title: 'All the lists for $quoted',
        rule: counted.isEmpty
            ? 'Nothing else was found for these words.'
            : 'For $quoted: ${counted.join(' · ')}. Each list says the rule that found it.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entries.length > found.card.topics.length)
              ..._filedUnder(context, _s, quoted, entries),
            if (library.isEmpty)
              Text(
                'No commentaries are installed. They are optional: open Settings and download them '
                'under Commentaries.',
                style: muted,
              )
            else ...[
              _Heading(
                title: 'In the commentaries on ${verse.label}',
                rule: 'Sentences with $quoted as written, from the comments on this verse.',
              ),
              if (hereExact.isEmpty)
                _None('No sentence of the installed commentaries on ${verse.label} has $quoted.')
              else
                _Sentences(state: _s, sentences: hereExact, phrase: phrase),
              if (nearExact.isNotEmpty) ...[
                _Heading(
                  title: 'On the verses beside it',
                  rule: 'Sentences with $quoted as written, from the comments on $nearLabel.',
                ),
                _Sentences(state: _s, sentences: nearExact, phrase: phrase),
              ],
              if (wordsOnly.isNotEmpty)
                _Fold(
                  title: 'Has the words, not the exact phrase · ${wordsOnly.length}',
                  rule:
                      'Sentences from the comments on ${verse.label} and the verses beside it that have '
                      'every word of $quoted, or a form of it, in another order or place.',
                  child: _Sentences(state: _s, sentences: wordsOnly, phrase: phrase),
                ),
              _ElsewhereHeading(scope: inScope, quoted: quoted),
              BookScopeBar(
                scope: _scope,
                onChanged: _setScope,
                counts: bible.byBook,
                noun: 'verse',
              ),
              if (bible.byBook.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    'The bars count verses of the ${bible.translation ?? _s.settings.translation} '
                    '${phrase.together ? 'that have all the words of' : 'that have'} $quoted.',
                    style: muted.copyWith(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 8),
              if (c.elsewhere.isEmpty)
                _None('No other comment on $inScope has $quoted.')
              else
                _ByChapter(state: _s, sentences: c.elsewhere, phrase: phrase),
              if (c.capped)
                Text(
                  'This phrase is in very many comments, so these are from the ones nearest this verse.',
                  style: muted.copyWith(fontSize: 12),
                ),
            ],
            const SizedBox(height: 8),
            _Heading(
              title: 'Earlier in $inScope',
              rule:
                  'Verses of the ${bible.translation ?? _s.settings.translation} before this one with '
                  '$quoted as written.',
            ),
            if (bible.earlier.isEmpty)
              _None('No earlier verse in $inScope has $quoted.')
            else
              _EarlierVerses(state: _s, verses: bible.earlier, phrase: phrase),
            const SizedBox(height: 8),
            if (_s.db.hasTopics) ...[
              _Heading(
                title: 'Topics that cite ${verse.label} · ${bible.topics.length}',
                rule:
                    "From Nave's Topical Bible and Torrey's New Topical Textbook, each in the author's "
                    'own words. Topics with a word of $quoted in their name come first.',
              ),
              if (bible.topics.isEmpty)
                _None('No topic of Nave or Torrey cites ${verse.label}.')
              else
                for (final t in bible.topics.take(_topicsListed))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(t.topic.name),
                    subtitle: Text(
                      [
                        BibleDb.topicWorkName(t.topic.work),
                        if (t.namesPhrase) 'Name has a word of your phrase',
                        if (t.labels.isNotEmpty) t.labels.first,
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => TopicScreen(state: _s, topic: t.topic),
                      ),
                    ),
                  ),
              if (bible.topics.length > _topicsListed)
                Text(
                  'The first $_topicsListed of ${bible.topics.length} are listed.',
                  style: muted,
                ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          icon: const Icon(Icons.arrow_upward),
          label: const Text('Change the words'),
          onPressed: () => _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        ),
      ),
    ];
  }
}

/// "Filed under these words": the lines of Nave and Torrey the phrase is found at, each with its
/// source and the rule that chose it. Several that fit are offered as a choice.
List<Widget> _filedUnder(
  BuildContext context,
  AppState state,
  String quoted,
  List<ExplainEntry> entries,
) {
  final several = entries.any((e) => e.ambiguous);
  return [
    _Heading(
      title: 'Filed under $quoted · ${entries.length}',
      rule: several
          ? "More than one line of Nave and Torrey fits these words, and nothing here can tell which "
                'is meant. Each shows the rule that chose it.'
          : "A line of Nave's Topical Bible or Torrey's New Topical Textbook, with the rule that chose it.",
    ),
    for (final e in entries)
      ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        isThreeLine: true,
        title: Text(e.title),
        subtitle: Text(
          '${e.source} · ${e.rule}'
          '${e.target == null ? '' : '\nPoints to ${topicRefLabel(e.target!)}'} · tap to open the topic',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          final topic = topicById(state.db, e.topicId);
          if (topic != null) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TopicScreen(state: state, topic: topic),
              ),
            );
          }
        },
      ),
  ];
}

/// "Where this fits": the verse's section, chapter and book, and the books the Treasury and the
/// cross references tie it to. Each line is read from one source and says nothing of what the verse
/// is for.
class _Fits extends StatelessWidget {
  final AppState state;
  final Ref verse;
  final WhereItFits fits;
  const _Fits({required this.state, required this.verse, required this.fits});

  static String _books(List<(Book, int)> books) {
    final first = books.take(6).map((b) => '${b.$1.name} ${b.$2}').join(', ');
    return books.length > 6 ? '$first and ${books.length - 6} more books' : first;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    Widget row(String label, Widget child) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: muted.copyWith(fontWeight: FontWeight.w600)),
          ),
          Expanded(child: child),
        ],
      ),
    );
    final section = fits.section;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading(
          title: 'Where this fits',
          rule:
              "Read from the BSB's headings, the order of the books, the Treasury of Scripture "
              "Knowledge and OpenBible's cross references. Berea does not say what the verse is for.",
        ),
        if (fits.sectionTitle != null && section != null)
          row(
            'Section',
            InkWell(
              onTap: () => openPassageInBible(context, state, section),
              child: Text(
                '“${fits.sectionTitle}” · ${section.label}',
                style: TextStyle(color: scheme.primary, fontSize: 14),
              ),
            ),
          ),
        row(
          'Chapter',
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${fits.chapter.label} · chapter ${fits.chapter.chapter} of ${fits.chapters}  ',
                style: const TextStyle(fontSize: 14),
              ),
              if (fits.chapterCommentary)
                InkWell(
                  onTap: () => showChapterCommentary(
                    context,
                    state,
                    fits.chapter.book,
                    fits.chapter.chapter,
                  ),
                  child: Text(
                    'Commentary on ${fits.chapter.label}',
                    style: TextStyle(color: scheme.primary, fontSize: 14),
                  ),
                ),
            ],
          ),
        ),
        row(
          'Book',
          Text(
            '${verse.book.name} · book ${fits.bookNumber} of 66 · '
            '${fits.newTestament ? 'New' : 'Old'} Testament',
            style: const TextStyle(fontSize: 14),
          ),
        ),
        if (fits.treasuryRefs > 0 || fits.crossRefs > 0 || fits.topics != null)
          row(
            'Elsewhere',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fits.treasuryRefs > 0)
                  Text(
                    'The Treasury ties this verse to ${countOf(fits.treasuryRefs, 'passage')} in '
                    '${countOf(fits.treasuryBooks.length, 'book')}: ${_books(fits.treasuryBooks)}.',
                    style: const TextStyle(fontSize: 14),
                  ),
                if (fits.crossRefs > 0)
                  Text(
                    "OpenBible's cross references from it: ${countOf(fits.crossRefs, 'passage')} "
                    'in ${countOf(fits.crossBooks.length, 'book')}: ${_books(fits.crossBooks)}.',
                    style: const TextStyle(fontSize: 14),
                  ),
                if (fits.topics != null)
                  Text(
                    '${countOf(fits.topics!, 'topic')} of Nave and Torrey cite it.',
                    style: const TextStyle(fontSize: 14),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A line of Nave or Torrey with the stray marks its heading can carry ("OF OUR SOULS", ". Justification")
/// trimmed from its start; the words are the author's.
String _heading(String title) => title.replaceFirst(RegExp(r'^[\s.,;:\-]+'), '').trim();

/// The answer card: what Nave and Torrey file the words under, one sentence of each commentary
/// on the verse, the Treasury's own references under the words, and the writers of the Catena
/// Aurea on the verse. Every part is a quotation and says the rule that chose it.
class _AnswerCard extends StatelessWidget {
  final AppState state;
  final Ref verse;
  final ExplainQuery phrase;
  final ExplainCard card;
  const _AnswerCard({
    required this.state,
    required this.verse,
    required this.phrase,
    required this.card,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    final quoted = phrase.quoted;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$quoted at ${verse.label}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
            ),
            const SizedBox(height: 2),
            Text(
              'Each part is quoted from a work on this device and says the rule that chose it. '
              'Berea writes none of it.',
              style: muted.copyWith(fontSize: 12),
            ),
            if (card.fits case final fits?) _Fits(state: state, verse: verse, fits: fits),
            if (card.olderForms.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Also looked for: ${card.olderForms.join(', ')}. The commentaries and the Treasury '
                'print the older English of the King James Bible, so each of these is read as '
                '$quoted.',
                style: muted,
              ),
            ],
            ..._topicPart(context, quoted, muted),
            ..._commentaryPart(context, quoted, muted),
            ..._treasuryPart(context, quoted, muted),
            ..._catenaPart(context, quoted, muted),
          ],
        ),
      ),
    );
  }

  List<Widget> _topicPart(BuildContext context, String quoted, TextStyle muted) {
    final several = card.topics.any((t) => t.entry.ambiguous);
    return [
      _Heading(
        title: card.guessed
            ? 'Lines of Nave and Torrey that name this verse'
            : 'What Nave and Torrey call it',
        rule: !state.db.hasTopics
            ? 'Nave and Torrey are an optional download.'
            : card.guessed
            ? 'No line is filed under $quoted. These name ${verse.label} and cite the fewest '
                  'passages in all. That is the only reason they are here: Berea cannot tell which '
                  'of them, if any, is about your words.'
            : several
            ? 'More than one line of Nave and Torrey fits these words, and nothing here can tell '
                  'which is meant. Each shows the rule that chose it.'
            : "The line of Nave's Topical Bible or Torrey's New Topical Textbook filed under "
                  '$quoted, with the verses it cites.',
      ),
      if (!state.db.hasTopics)
        Text(
          "Nave's and Torrey's topics are an optional download in Settings. With them, the line "
          'filed under these words is shown here, with the topics that cite this verse.',
          style: muted,
        )
      else if (card.topics.isEmpty)
        _None('No line of Nave or Torrey is filed under $quoted.')
      else ...[
        for (final t in card.topics) _CardTopic(state: state, topic: t, phrase: phrase),
        if (card.topicsTotal > card.topics.length)
          Text(
            card.guessed
                ? '${card.topicsTotal - card.topics.length} more lines name this verse; the '
                      'topics list below has them.'
                : '${card.topicsTotal - card.topics.length} more filed lines are in the lists '
                      'below.',
            style: muted,
          ),
      ],
    ];
  }

  List<Widget> _commentaryPart(BuildContext context, String quoted, TextStyle muted) {
    if (!card.hasCommentaries) {
      return [
        _Heading(title: 'What the commentaries say on ${verse.label}', rule: ''),
        Text(
          'No commentaries are installed. They are optional: open Settings and download them '
          'under Commentaries.',
          style: muted,
        ),
      ];
    }
    final silent = [for (final m in card.silent) commentaryModuleById(m)?.title ?? m];
    return [
      _Heading(
        title: 'What the commentaries say on ${verse.label}',
        rule:
            'The first sentence of each commentary on this verse with $quoted, whole. A sentence '
            'with the capitals as you picked them comes first. A sentence that has only words '
            'the verse has, a list of references and a "Verses 1-5" lead are passed over.',
      ),
      if (card.sentences.isEmpty)
        _None('None of the commentaries installed has a sentence on ${verse.label} with $quoted.')
      else
        for (final x in card.sentences) _SentenceTile(state: state, sentence: x, phrase: phrase),
      if (card.sentences.isNotEmpty && silent.isNotEmpty)
        Text('No sentence with these words: ${silent.join('; ')}.', style: muted),
    ];
  }

  List<Widget> _treasuryPart(BuildContext context, String quoted, TextStyle muted) {
    if (!card.hasCommentaries) return const [];
    return [
      _Heading(
        title: 'Where else the Bible says it',
        rule:
            "The references the Treasury of Scripture Knowledge prints on this verse under the "
            'same words, or words that hold them or sit inside them. The Treasury is printed '
            'against the King James text.',
      ),
      if (!card.treasuryInstalled)
        Text(
          'The Treasury of Scripture Knowledge is in the core commentaries, an optional download '
          'in Settings.',
          style: muted,
        )
      else if (card.treasury.isEmpty)
        _None('The Treasury prints no list of references under $quoted on ${verse.label}.')
      else ...[
        for (final t in card.treasury) _CardTreasury(state: state, entry: t, phrase: phrase),
        if (card.treasuryMore > 0)
          Text(
            '${card.treasuryMore} more phrases of the Treasury fit; open the Treasury on '
            '${verse.label} to read them.',
            style: muted,
          ),
      ],
    ];
  }

  List<Widget> _catenaPart(BuildContext context, String quoted, TextStyle muted) {
    if (!card.catena) return const [];
    return [
      _Heading(
        title: 'The early church on ${verse.label}',
        rule:
            "The writers Aquinas gathers in the Catena Aurea on this verse. For each, the first "
            'sentence of theirs with $quoted; a writer with no such sentence is only named.',
      ),
      _CardWriters(state: state, writers: card.writers, phrase: phrase),
    ];
  }
}

/// One line of Nave or Torrey with the verses it cites, each in the text of the Bible.
class _CardTopic extends StatelessWidget {
  final AppState state;
  final CardTopic topic;
  final ExplainQuery phrase;
  const _CardTopic({required this.state, required this.topic, required this.phrase});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = topic.entry;
    final off = topic.verses.where((v) => v.text != null && !v.hasWords).length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () {
              final found = topicById(state.db, e.topicId);
              if (found != null) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TopicScreen(state: state, topic: found),
                  ),
                );
              }
            },
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _heading(e.title),
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                      Text(
                        '${e.source} · ${e.rule} · tap to open the topic',
                        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          if (topic.verses.isNotEmpty)
            _VerseRows(
              state: state,
              verses: topic.verses,
              total: topic.total,
              phrase: phrase,
              noWords: 'The ${state.settings.translation} does not have these words here.',
            ),
          if (off > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Nave and Torrey file verses by theme and sometimes follow the King James wording, so '
                'a verse may not have the words in the ${state.settings.translation}.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

/// A phrase of the Treasury with the passages it lists, each in the text of the Bible.
class _CardTreasury extends StatelessWidget {
  final AppState state;
  final CardTreasury entry;
  final ExplainQuery phrase;
  const _CardTreasury({required this.state, required this.entry, required this.phrase});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final how = switch (entry.fit) {
      0 => 'the same words',
      1 => 'a phrase that holds your words',
      _ => 'words inside your phrase',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Under “${entry.phrase}”',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          Text(
            'Treasury of Scripture Knowledge · printed under $how',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          _VerseRows(
            state: state,
            verses: entry.verses,
            total: entry.total,
            phrase: phrase,
            marked: false,
          ),
        ],
      ),
    );
  }
}

/// Passages with their text: the first few, a tap on a label opens the Bible there, and a button
/// shows the rest of those read.
class _VerseRows extends StatefulWidget {
  final AppState state;
  final List<CardVerse> verses;
  final int total;
  final ExplainQuery phrase;
  final bool marked;

  /// Said under a passage whose text lacks the phrase; null says nothing.
  final String? noWords;
  const _VerseRows({
    required this.state,
    required this.verses,
    required this.total,
    required this.phrase,
    this.marked = true,
    this.noWords,
  });

  @override
  State<_VerseRows> createState() => _VerseRowsState();
}

const _cardVersesFirst = 3;

class _VerseRowsState extends State<_VerseRows> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _all ? widget.verses : widget.verses.take(_cardVersesFirst).toList();
    final unread = widget.total - widget.verses.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final v in shown)
          InkWell(
            onTap: () => openPassageInBible(context, widget.state, v.ref),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.label,
                    style: TextStyle(fontWeight: FontWeight.w600, color: scheme.primary),
                  ),
                  if (v.text != null)
                    _Marked(
                      text: v.text!,
                      marks: widget.marked ? widget.phrase.exactMarks(v.text!) : const [],
                      style: scriptureStyle(context).copyWith(fontSize: 15),
                    ),
                  if (widget.noWords != null && v.text != null && !v.hasWords)
                    Text(
                      widget.noWords!,
                      style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                    ),
                ],
              ),
            ),
          ),
        if (!_all && widget.verses.length > _cardVersesFirst)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${widget.verses.length} passages'),
          ),
        if (_all && unread > 0)
          Text(
            '$unread more passages are in the list; open the topic or the commentary to read them.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
      ],
    );
  }
}

/// The writers of the Catena Aurea on the verse: those with a sentence that has the phrase first,
/// the others named.
class _CardWriters extends StatefulWidget {
  final AppState state;
  final List<CardWriter> writers;
  final ExplainQuery phrase;
  const _CardWriters({required this.state, required this.writers, required this.phrase});

  @override
  State<_CardWriters> createState() => _CardWritersState();
}

const _writersFirst = 3;

class _CardWritersState extends State<_CardWriters> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final said = [
      for (final w in widget.writers)
        if (w.sentence != null) w,
    ];
    final named = [
      for (final w in widget.writers)
        if (w.sentence == null) w,
    ];
    final shown = _all ? said : said.take(_writersFirst).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final w in shown)
          InkWell(
            onTap: () => showCommentary(
              context,
              widget.state,
              w.sentence!.comment,
              onlyModule: catenaModuleId,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Marked(
                    text: w.sentence!.text,
                    marks: w.sentence!.marks,
                    style: readingStyle(context),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${w.voice.name}${w.voice.date == null ? '' : ', ${w.voice.date}'} · '
                    'in the Catena Aurea on ${w.sentence!.comment.label} · tap to open it',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        if (!_all && said.length > _writersFirst)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${said.length} writers with these words'),
          ),
        if (said.isEmpty)
          const _None(
            'No writer of the Catena Aurea on this verse has a sentence with these words.',
          ),
        if (named.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Also quoted on this verse: ${named.map((w) => w.voice.name).join(', ')}.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String title;
  final String rule;
  const _Heading({required this.title, required this.rule});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          Text(rule, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
        ],
      ),
    );
  }
}

class _ElsewhereHeading extends StatelessWidget {
  final String scope;
  final String quoted;
  const _ElsewhereHeading({required this.scope, required this.quoted});

  @override
  Widget build(BuildContext context) => _Heading(
    title: 'Elsewhere in $scope',
    rule: 'Sentences with $quoted as written, from other comments of the books chosen below.',
  );
}

class _None extends StatelessWidget {
  final String text;
  const _None(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
    ),
  );
}

/// A line that opens to show what is under it, with a rule beneath its title.
class _Fold extends StatelessWidget {
  final String title;
  final String rule;
  final Widget child;
  const _Fold({required this.title, required this.rule, required this.child});

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    childrenPadding: EdgeInsets.zero,
    shape: const Border(),
    collapsedShape: const Border(),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
    subtitle: Text(
      rule,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12),
    ),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [child],
  );
}

/// Sentences, the first few of them, with a button for the rest.
class _Sentences extends StatefulWidget {
  final AppState state;
  final List<ExplainSentence> sentences;
  final ExplainQuery phrase;
  const _Sentences({required this.state, required this.sentences, required this.phrase});

  @override
  State<_Sentences> createState() => _SentencesState();
}

class _SentencesState extends State<_Sentences> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final shown = _all ? widget.sentences : widget.sentences.take(_listed).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final x in shown)
          _SentenceTile(state: widget.state, sentence: x, phrase: widget.phrase),
        if (!_all && widget.sentences.length > _listed)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${widget.sentences.length} sentences'),
          ),
      ],
    );
  }
}

/// The sentences of other comments, a fold for each chapter they are on, in Bible order.
class _ByChapter extends StatelessWidget {
  final AppState state;
  final List<ExplainSentence> sentences;
  final ExplainQuery phrase;
  const _ByChapter({required this.state, required this.sentences, required this.phrase});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chapters = <(int, int), List<ExplainSentence>>{};
    for (final x in sentences) {
      chapters.putIfAbsent((x.comment.book.id, x.comment.chapter), () => []).add(x);
    }
    final order = chapters.keys.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final place in order)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: Text(
              '${Ref(bookById(place.$1), place.$2).label} · ${chapters[place]!.length} '
              '${chapters[place]!.length == 1 ? 'sentence' : 'sentences'}',
            ),
            subtitle: Text(
              {for (final x in chapters[place]!) commentaryModuleById(x.module)?.id ?? x.module}
                  .join(', '),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
            children: [
              for (final x in chapters[place]!)
                _SentenceTile(state: state, sentence: x, phrase: phrase),
            ],
          ),
      ],
    );
  }
}

/// One sentence, the phrase marked in it and each printed reference a link, with the work it is
/// from beneath it. A tap anywhere else on it opens that comment in the commentary sheet.
class _SentenceTile extends StatelessWidget {
  final AppState state;
  final ExplainSentence sentence;
  final ExplainQuery phrase;
  const _SentenceTile({required this.state, required this.sentence, required this.phrase});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final x = sentence;
    final module = commentaryModuleById(x.module);
    final links = commentaryLinks(
      x.text,
      module: x.module,
      book: x.comment.book,
      chapter: x.comment.chapter,
      exists: state.verseExists,
    );
    return InkWell(
      onTap: () => showCommentary(context, state, x.comment, onlyModule: x.module),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Marked(
              text: x.text,
              marks: x.marks,
              links: links,
              style: readingStyle(context),
              onLink: (r) => openPassageInBible(context, state, r),
            ),
            const SizedBox(height: 2),
            Text(
              '${module?.title ?? x.module} · ${module?.author ?? ''}\n'
              'On ${x.comment.label}${x.exact ? '' : ' · has the words, not the exact phrase'}'
              '${x.older == null ? '' : ' · printed as \u201c${x.older}\u201d'}'
              ' · tap to open it',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Earlier verses: the first few, each a tap from the Bible at that verse, with a button for the
/// rest.
class _EarlierVerses extends StatefulWidget {
  final AppState state;
  final List<Verse> verses;
  final ExplainQuery phrase;
  const _EarlierVerses({required this.state, required this.verses, required this.phrase});

  @override
  State<_EarlierVerses> createState() => _EarlierVersesState();
}

class _EarlierVersesState extends State<_EarlierVerses> {
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _all ? widget.verses : widget.verses.take(_listed).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${countOf(widget.verses.length, 'verse')}.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
        for (final v in shown)
          InkWell(
            onTap: () =>
                openPassageInBible(context, widget.state, Ref(v.book, v.chapter, v.verse, v.verse)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  _Marked(
                    text: v.text,
                    marks: widget.phrase.exactMarks(v.text),
                    style: scriptureStyle(context).copyWith(fontSize: 15),
                  ),
                ],
              ),
            ),
          ),
        if (!_all && widget.verses.length > _listed)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${widget.verses.length} verses'),
          ),
      ],
    );
  }
}

/// The verse with each word a tap: a picked word is marked, and so are the words of a typed phrase
/// that stand in the verse as written. Two picked words side by side read as one stretch.
class _PickableVerse extends StatefulWidget {
  final String text;
  final List<VerseWord> words;
  final Set<int> picks;
  final List<(int, int)> marks;
  final TextStyle style;
  final void Function(int) onTap;
  const _PickableVerse({
    required this.text,
    required this.words,
    required this.picks,
    required this.marks,
    required this.style,
    required this.onTap,
  });

  @override
  State<_PickableVerse> createState() => _PickableVerseState();
}

class _PickableVerseState extends State<_PickableVerse> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final scheme = Theme.of(context).colorScheme;
    final text = widget.text;
    final words = widget.words;
    final byPick = widget.picks.isNotEmpty;
    bool marked(int i) => byPick
        ? widget.picks.contains(i)
        : widget.marks.any((m) => m.$1 <= words[i].start && m.$2 >= words[i].end);
    bool joined(int i) =>
        marked(i) &&
        marked(i + 1) &&
        (byPick || widget.marks.any((m) => m.$1 <= words[i].start && m.$2 >= words[i + 1].end));
    TextStyle on(bool yes) => TextStyle(
      fontWeight: yes ? FontWeight.w700 : null,
      backgroundColor: yes ? scheme.primaryContainer : null,
    );
    final spans = <InlineSpan>[];
    var at = 0;
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if (w.start > at) {
        spans.add(TextSpan(text: text.substring(at, w.start), style: on(i > 0 && joined(i - 1))));
      }
      final recognizer = TapGestureRecognizer()..onTap = () => widget.onTap(i);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: w.text,
          recognizer: recognizer,
          semanticsLabel:
              '${w.text}, ${marked(i) ? 'picked, tap to take it off' : 'tap to pick it'}',
          mouseCursor: SystemMouseCursors.click,
          style: on(marked(i)),
        ),
      );
      at = w.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}

/// [text] with the character ranges in [marks] highlighted, and the ranges in [links] drawn as
/// links that call [onLink]. A range may be both.
class _Marked extends StatefulWidget {
  final String text;
  final List<(int, int)> marks;
  final List<ScriptureLink> links;
  final TextStyle style;
  final void Function(Ref)? onLink;
  const _Marked({
    required this.text,
    required this.marks,
    required this.style,
    this.links = const [],
    this.onLink,
  });

  @override
  State<_Marked> createState() => _MarkedState();
}

class _MarkedState extends State<_Marked> {
  final _recognizers = <TapGestureRecognizer>[];

  void _release() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _release();
    final scheme = Theme.of(context).colorScheme;
    final text = widget.text;
    final cuts = <int>{0, text.length};
    for (final (a, b) in widget.marks) {
      cuts
        ..add(a)
        ..add(b);
    }
    for (final l in widget.links) {
      cuts
        ..add(l.start)
        ..add(l.end);
    }
    final points = cuts.where((c) => c >= 0 && c <= text.length).toList()..sort();
    final spans = <InlineSpan>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final from = points[i], to = points[i + 1];
      final marked = widget.marks.any((m) => m.$1 <= from && m.$2 >= to);
      ScriptureLink? link;
      for (final l in widget.links) {
        if (l.start <= from && l.end >= to) link = l;
      }
      TapGestureRecognizer? recognizer;
      if (link != null && widget.onLink != null) {
        final target = link.ref;
        recognizer = TapGestureRecognizer()..onTap = () => widget.onLink!(target);
        _recognizers.add(recognizer);
      }
      spans.add(
        TextSpan(
          text: text.substring(from, to),
          recognizer: recognizer,
          semanticsLabel: link == null ? null : 'Open ${link.ref.label} in the Bible',
          mouseCursor: recognizer == null ? null : SystemMouseCursors.click,
          style: TextStyle(
            fontWeight: marked ? FontWeight.w700 : null,
            backgroundColor: marked ? scheme.primaryContainer : null,
            color: link != null ? scheme.primary : null,
            decoration: link != null ? TextDecoration.underline : null,
            decorationColor: link != null ? scheme.primary : null,
          ),
        ),
      );
    }
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}
