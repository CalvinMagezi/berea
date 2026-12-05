import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import 'bible_db.dart';
import 'book_scope.dart';
import 'books.dart';
import 'commentary.dart';
import 'explain.dart';
import 'ref_parser.dart';
import 'search_text.dart';
import 'topics.dart';

/// "Explain" for a phrase of a verse: the sentences the installed commentaries print that hold the
/// phrase, the verses before this one that have it, and the topics of Nave and Torrey that cite
/// the verse. Every item is found by an exact rule and says which; nothing here is written by
/// Berea, and nothing is scored by a guess.

/// The words a reader asked about, read the way Search reads them: whole words in any case.
class ExplainQuery {
  final String text;

  /// Every word of [text], lower case.
  final List<String> tokens;

  /// The words that carry the phrase: [tokens] without function words ("the", "of").
  final List<String> content;

  /// The phrase as whole, consecutive words; null when [text] has no word.
  final RegExp? exact;
  final RegExp? _forms;

  ExplainQuery._(this.text, this.tokens, this.content, this.exact, this._forms);

  factory ExplainQuery(String text) {
    final tokens = searchTokens(text);
    final content = [
      for (final t in tokens)
        if (!searchStopWords.contains(t)) t,
    ];
    return ExplainQuery._(
      text.trim(),
      tokens,
      content,
      tokens.isEmpty ? null : phrasePattern(tokens),
      content.isEmpty ? null : _formsPattern(content),
    );
  }

  /// True for no words at all, or one function word, which every comment has.
  bool get isTooCommon => tokens.isEmpty || searchIsTooCommon(text);

  /// The words as the index reads them, as one exact phrase.
  String get match => '"${tokens.join(' ')}"';

  /// The words of the phrase in [text] when they stand together exactly as asked, as character
  /// ranges; empty when they do not.
  List<(int, int)> exactMarks(String text) => [
    for (final m in exact?.allMatches(text) ?? const <RegExpMatch>[]) (m.start, m.end),
  ];

  /// True when [text] has every content word, or a form of it, wherever each stands.
  bool hasAllForms(String text) {
    if (_forms == null) return false;
    final found = {for (final m in _forms.allMatches(text)) _stemOf(m[0]!)};
    return content.every((w) => found.any((f) => f.startsWith(_stem(w))));
  }

  /// The content words of [text], or forms of them, as character ranges.
  List<(int, int)> formMarks(String text) => [
    for (final m in _forms?.allMatches(text) ?? const <RegExpMatch>[]) (m.start, m.end),
  ];

  static const _minStem = 3;

  static String _stem(String word) {
    for (final tail in const ['ness', 'ing', 'ies', 'ed', 'es', 'ly', 's', 'y', 'e']) {
      if (word.endsWith(tail) && word.length - tail.length >= _minStem) {
        return word.substring(0, word.length - tail.length);
      }
    }
    return word;
  }

  static String _stemOf(String found) => found.toLowerCase();

  static RegExp _formsPattern(List<String> words) {
    final stems = {for (final w in words) _stem(w)}.map(RegExp.escape).join('|');
    return RegExp(
      '(?<![\\p{L}\\p{M}\\p{N}])(?:$stems)[\\p{L}\\p{M}\\p{N}]*',
      unicode: true,
      caseSensitive: false,
    );
  }
}

/// One sentence of a commentary that holds the phrase, with where it stands.
class ExplainSentence {
  final String module;

  /// The comment it is from: its book, chapter and the verses the comment covers.
  final Ref comment;
  final String text;

  /// Character ranges of [text] that are the phrase, or its words.
  final List<(int, int)> marks;

  /// True when the sentence has the phrase as asked, whole words in order; false when it has only
  /// the phrase's content words, or forms of them.
  final bool exact;
  const ExplainSentence(this.module, this.comment, this.text, this.marks, {required this.exact});
}

/// The sentences found, by how near the comment is to the verse.
class CommentaryExplanation {
  /// From the comments on the verse itself.
  final List<ExplainSentence> here;

  /// From comments on the verses just before and after it, in the same chapter.
  final List<ExplainSentence> nearby;

  /// From other comments in the books asked for, nearest first, exact phrase only.
  final List<ExplainSentence> elsewhere;

  /// True when [elsewhere] was read from only the nearest of a very common phrase's comments.
  final bool capped;
  const CommentaryExplanation(this.here, this.nearby, this.elsewhere, {this.capped = false});

  static const empty = CommentaryExplanation([], [], []);

  bool get isEmpty => here.isEmpty && nearby.isEmpty && elsewhere.isEmpty;
}

/// How many verses either side of the selected ones count as "nearby".
const explainNearbyVerses = 3;

/// The longest sentence shown whole; a longer one is cut around the phrase.
const explainSentenceChars = 420;

final _printedAnnotation = RegExp(r'^\((?:[a-z]|\+\+|[A-Za-z]{1,2})\)\s');
final _abbreviations = {
  'vs', 'ver', 'vv', 'ch', 'chap', 'cf', 'viz', 'ibid', 'etc', 'st', 'mt', 'dr', 'mr', 'mrs', //
  'gr', 'heb', 'lat', 'eng', 'lit', 'sc', 'comp', 'sec', 'no', 'p', 'pp', 'vol', 'ed', 'tr', //
  'ie', 'eg', 'i.e', 'e.g',
};
final _sentenceEnd = RegExp(
  '([.!?][”’"\')\\]]*)(?:\\s+|(?=\\p{Lu}\\p{Ll}))(?=[“‘"\'(\\[]?(?:\\d{1,3}\\s+)?\\p{Lu})',
  unicode: true,
);

/// The sentences of a comment, one line at a time. A line that is only a marginal list of
/// references and words ("(b) "Philip" Acts 8:26") is not a sentence and is left out. A full stop
/// after an initial or a short form ("A. R.", "St.", "Gr.") does not end one.
List<String> commentarySentences(String text) {
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isEmpty || _printedAnnotation.hasMatch(line)) continue;
    var from = 0;
    for (final m in _sentenceEnd.allMatches(line)) {
      final before = line.substring(from, m.start + 1);
      if (_endsInAbbreviation(before)) continue;
      out.add(line.substring(from, m.end).trim());
      from = m.end;
    }
    final rest = line.substring(from).trim();
    if (rest.isNotEmpty) out.add(rest);
  }
  return out;
}

bool _endsInAbbreviation(String before) {
  if (!before.endsWith('.')) return false;
  final word = RegExp(r'([\p{L}.]+)\.$', unicode: true).firstMatch(before)?[1];
  if (word == null) return false;
  if (word.length == 1 && word.toUpperCase() == word) return true;
  return _abbreviations.contains(word.toLowerCase());
}

/// [sentence] cut to at most [explainSentenceChars] around its first mark, at spaces, with an
/// ellipsis where it was cut; the marks follow the cut.
(String, List<(int, int)>) _fit(String sentence, List<(int, int)> marks) {
  if (sentence.length <= explainSentenceChars) return (sentence, marks);
  final first = marks.isEmpty ? 0 : marks.first.$1;
  var from = max(0, first - explainSentenceChars ~/ 3);
  var to = min(sentence.length, from + explainSentenceChars);
  if (from > 0) {
    final space = sentence.indexOf(' ', from);
    if (space >= 0 && space < first) from = space + 1;
  }
  if (to < sentence.length) {
    final space = sentence.lastIndexOf(' ', to);
    if (space > first) to = space;
  }
  final lead = from > 0 ? '…' : '';
  final tail = to < sentence.length ? '…' : '';
  final shift = lead.length - from;
  return (
    '$lead${sentence.substring(from, to)}$tail',
    [
      for (final (a, b) in marks)
        if (a >= from && b <= to) (a + shift, b + shift),
    ],
  );
}

int _order(String module) {
  final i = commentaryModules.indexWhere((m) => m.id == module);
  return i < 0 ? commentaryModules.length : i;
}

/// The sentences of [entries] that hold the phrase. With [partial], a sentence that has every
/// content word of the phrase, in any order or form, is kept too, after the exact ones of its
/// work. [seen] keeps a sentence a work prints twice, as in comments that overlap, once.
List<ExplainSentence> _sentencesOf(
  Iterable<CommentaryEntry> entries,
  ExplainQuery phrase,
  Set<String> seen, {
  required bool partial,
}) {
  final byModule = <String, List<ExplainSentence>>{};
  for (final e in entries) {
    final ref = Ref(bookById(e.book), e.chapter, e.verseStart, e.verseEnd);
    for (final sentence in commentarySentences(e.text)) {
      var marks = phrase.exactMarks(sentence);
      final exact = marks.isNotEmpty;
      if (!exact) {
        if (!partial || !phrase.hasAllForms(sentence)) continue;
        marks = phrase.formMarks(sentence);
      }
      if (!seen.add('${e.module}\u0000$sentence')) continue;
      final (shown, shownMarks) = _fit(sentence, marks);
      byModule
          .putIfAbsent(e.module, () => [])
          .add(ExplainSentence(e.module, ref, shown, shownMarks, exact: exact));
    }
  }
  final modules = byModule.keys.toList()..sort((a, b) => _order(a).compareTo(_order(b)));
  return [
    for (final m in modules) ...[
      ...byModule[m]!.where((s) => s.exact),
      ...byModule[m]!.where((s) => !s.exact),
    ],
  ];
}

/// The commentary sentences that hold [phrase], for the passage [verse] of the Bible: those in the
/// comments on the verse, then those in the comments on the [explainNearbyVerses] verses either
/// side of it, then the exact phrase in other comments of the books in [scope], nearest first.
CommentaryExplanation explainInCommentary(
  CommentaryLibrary library,
  ExplainQuery phrase,
  Ref verse, {
  BookScope scope = const BookScope.whole(),
}) {
  if (library.isEmpty || phrase.isTooCommon) return CommentaryExplanation.empty;
  final first = verse.verseStart ?? 1;
  final last = verse.verseEnd ?? first;
  final seen = <String>{};
  final onVerse = library.forRange(verse.book.id, verse.chapter, first, last);
  final here = _sentencesOf(onVerse, phrase, seen, partial: true);
  final around = library
      .forRange(
        verse.book.id,
        verse.chapter,
        max(1, first - explainNearbyVerses),
        last + explainNearbyVerses,
      )
      .where((e) => !onVerse.any((o) => identical(o, e) || _same(o, e)));
  final nearby = _sentencesOf(around, phrase, seen, partial: true);
  final found = library.nearestMatching(phrase.match, near: verse, scope: scope);
  final elsewhere = _sentencesOf(
    found.entries.where((e) => !_covers(e, verse.book.id, verse.chapter, first, last)),
    phrase,
    seen,
    partial: false,
  );
  return CommentaryExplanation(here, nearby, elsewhere, capped: found.capped);
}

bool _same(CommentaryEntry a, CommentaryEntry b) =>
    a.module == b.module &&
    a.book == b.book &&
    a.chapter == b.chapter &&
    a.verseStart == b.verseStart &&
    a.verseEnd == b.verseEnd;

/// Whether comment [e] is one of those on, or beside, the verses [first] to [last].
bool _covers(CommentaryEntry e, int book, int chapter, int first, int last) =>
    e.book == book &&
    e.chapter == chapter &&
    e.verseStart <= last + explainNearbyVerses &&
    e.verseEnd >= first - explainNearbyVerses;

/// The topics of Nave and Torrey that cite a verse, with the author's own words for the lines
/// that cite it.
class VerseTopic {
  final TopicMatch topic;
  final List<String> labels;

  /// True when the topic names a word of the phrase.
  final bool namesPhrase;
  const VerseTopic(this.topic, this.labels, {this.namesPhrase = false});
}

/// What the Bible database and the topics pack add to an explanation of a phrase.
class VerseExplanation {
  /// Verses before the selected ones, within the scope, that have the phrase's exact words, in
  /// Bible order, read from [translation].
  final List<Verse> earlier;

  /// Verses of the whole Bible that have the exact words, by book, before any scope: where the
  /// phrase is. Counted in [translation].
  final Map<int, int> byBook;
  final String? translation;

  /// The topics that cite the first selected verse, those that name a word of the phrase first.
  final List<VerseTopic> topics;

  /// The lines of Nave and Torrey filed under the phrase itself, read at the first selected verse
  /// by [explainPhrase]; empty when none is, or without the topics pack.
  final List<ExplainEntry> entries;
  const VerseExplanation(
    this.earlier,
    this.byBook,
    this.translation,
    this.topics, [
    this.entries = const [],
  ]);

  static const empty = VerseExplanation([], {}, null, []);
}

/// The most earlier verses read; a phrase that is in more is shown from the start of the scope.
const explainEarlierLimit = 400;

/// The topics that cite [book] [chapter]:[verse], read from the lines of Nave and Torrey in the
/// attached topics pack. A passage that runs from an earlier chapter counts. Those with a name that
/// holds a word of [phrase] come first, then the rest by name. Empty without the pack.
List<VerseTopic> topicsCitingVerse(
  BibleDb bible,
  int book,
  int chapter,
  int verse, [
  ExplainQuery? phrase,
]) {
  if (!bible.hasTopics) return const [];
  final words = phrase?.content.toSet() ?? const <String>{};
  try {
    final byTopic = <int, ({TopicMatch topic, List<String> labels})>{};
    for (final r in bible.db.select(
      'SELECT t.id AS id, t.work AS work, t.name AS name, l.label AS label, l.refs AS refs, '
      "(SELECT COUNT(*) FROM tp.topic_lines c WHERE c.topic_id = t.id AND c.refs != '') AS n "
      'FROM tp.topic_lines l JOIN tp.topics t ON t.id = l.topic_id '
      "WHERE (';' || l.refs) LIKE ?",
      ['%;$book:%'],
    )) {
      final cites = decodeTopicRefs(
        r['refs'] as String,
      ).any((p) => p.book == book && _covers2(p, chapter, verse));
      if (!cites) continue;
      final id = r['id'] as int;
      final entry = byTopic.putIfAbsent(
        id,
        () => (
          topic: TopicMatch(id, r['work'] as String, r['name'] as String, r['n'] as int),
          labels: <String>[],
        ),
      );
      final label = r['label'] as String;
      if (label.isNotEmpty && !entry.labels.contains(label)) entry.labels.add(label);
    }
    final out = [
      for (final e in byTopic.values)
        VerseTopic(
          e.topic,
          e.labels,
          namesPhrase: searchTokens(
            e.topic.name,
          ).any((t) => words.any((w) => t == w || (w.length > 3 && t.startsWith(w)))),
        ),
    ];
    out.sort((a, b) {
      if (a.namesPhrase != b.namesPhrase) return a.namesPhrase ? -1 : 1;
      final byName = a.topic.name.toLowerCase().compareTo(b.topic.name.toLowerCase());
      return byName != 0 ? byName : a.topic.work.compareTo(b.topic.work);
    });
    return out;
  } on SqliteException {
    return const [];
  }
}

/// Whether passage [r] covers [chapter]:[verse]; a whole chapter covers all of its verses.
bool _covers2(TopicRef r, int chapter, int verse) {
  final startVerse = r.verse == 0 ? 1 : r.verse;
  final endChapter = r.chapterEnd < r.chapter ? r.chapter : r.chapterEnd;
  const endOfChapter = 1 << 20;
  final endVerse = r.verseEnd == 0 ? endOfChapter : r.verseEnd;
  if (chapter < r.chapter || chapter > endChapter) return false;
  if (chapter == r.chapter && verse < startVerse) return false;
  if (chapter == endChapter && verse > endVerse) return false;
  return true;
}

/// The verses before [verse] with the exact words of [phrase], within [scope], and where in the
/// Bible the exact words are; with the topics that cite [verse].
VerseExplanation explainInBible(
  BibleDb bible,
  ExplainQuery phrase,
  Ref verse, {
  String translation = defaultTranslation,
  BookScope scope = const BookScope.whole(),
}) {
  if (phrase.isTooCommon) return VerseExplanation.empty;
  final first = verse.verseStart ?? 1;
  final found = bible.searchResult(
    phrase.text,
    translation: translation,
    perGroup: explainEarlierLimit,
    scope: scope,
  );
  final exact = found.groups.where((g) => g.label == 'Exact words');
  bool before(Verse v) => v.book.id != verse.book.id
      ? v.book.id < verse.book.id
      : v.chapter != verse.chapter
      ? v.chapter < verse.chapter
      : v.verse < first;
  final earlier = [
    for (final g in exact)
      for (final v in g.verses)
        if (before(v)) v,
  ];
  return VerseExplanation(
    earlier,
    found.byBook,
    found.countedIn,
    topicsCitingVerse(bible, verse.book.id, verse.chapter, first, phrase),
    explainPhrase(bible, phrase.text, book: verse.book.id, chapter: verse.chapter, verse: first),
  );
}

/// The topic [id] of the attached pack, for opening it; null when it is not there.
TopicMatch? topicById(BibleDb bible, int id) {
  if (!bible.hasTopics) return null;
  try {
    final rows = bible.db.select(
      'SELECT t.id, t.work, t.name, (SELECT COUNT(*) FROM tp.topic_lines l WHERE l.topic_id = t.id '
      "AND l.refs != '') AS n FROM tp.topics t WHERE t.id = ?",
      [id],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return TopicMatch(r['id'] as int, r['work'] as String, r['name'] as String, r['n'] as int);
  } on SqliteException {
    return null;
  }
}

/// The capitalised names and titles of [text], and the other words of it, as phrases a reader can
/// ask about: "Philip", "the Seven". A capitalised word that opens a sentence is offered only
/// when the Bible's own lexicon has it as a name. Names come first, in the order they stand, then
/// the other words that carry the sense, each once.
List<String> explainChoices(String text, {bool Function(String word)? isName}) {
  final words = RegExp(r"[\p{L}\p{M}][\p{L}\p{M}'’]*", unicode: true).allMatches(text).toList();
  final names = <String>[];
  final others = <String>[];
  bool capital(String w) => RegExp(r'^\p{Lu}', unicode: true).hasMatch(w);
  var sentenceStart = true;
  for (var i = 0; i < words.length; i++) {
    final w = words[i][0]!;
    final gap = i == 0 ? '' : text.substring(words[i - 1].end, words[i].start);
    if (i > 0 && RegExp(r'[.!?:]').hasMatch(gap)) sentenceStart = true;
    final isTitleCase = capital(w);
    final opens = sentenceStart;
    sentenceStart = false;
    if (isTitleCase && (!opens || (isName?.call(w) ?? false))) {
      // A run of capitalised words stays together ("Holy Spirit"); a "the" before it comes along.
      var j = i;
      while (j + 1 < words.length &&
          capital(words[j + 1][0]!) &&
          RegExp(r'^\s+$').hasMatch(text.substring(words[j].end, words[j + 1].start))) {
        j++;
      }
      var from = i;
      if (i > 0 && words[i - 1][0]!.toLowerCase() == 'the' && !capital(words[i - 1][0]!)) {
        from = i - 1;
      }
      final phrase = text.substring(words[from].start, words[j].end);
      if (!names.contains(phrase)) names.add(phrase);
      i = j;
      continue;
    }
    final lower = w.toLowerCase().replaceAll('’', "'");
    if (searchStopWords.contains(lower) || lower.length < 3) continue;
    if (!others.contains(lower)) others.add(lower);
  }
  return [...names, ...others];
}

/// Everything Explain finds for a phrase on a verse.
class Explanation {
  final CommentaryExplanation commentary;
  final VerseExplanation bible;
  const Explanation(this.commentary, this.bible);
}
