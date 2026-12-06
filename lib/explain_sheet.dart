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
      if (counted.isNotEmpty) Text('For $quoted: ${counted.join(' · ')}.', style: muted),
      if (entries.isNotEmpty) ..._filedUnder(context, _s, quoted, entries),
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
        BookScopeBar(scope: _scope, onChanged: _setScope, counts: bible.byBook, noun: 'verse'),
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
      if (!_s.db.hasTopics)
        Text(
          "Nave's and Torrey's topics are an optional download in Settings. With them, the topics "
          'that cite this verse are listed here.',
          style: muted,
        )
      else ...[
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
          Text('The first $_topicsListed of ${bible.topics.length} are listed.', style: muted),
      ],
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
