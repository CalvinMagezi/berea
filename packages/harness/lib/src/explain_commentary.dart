import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import 'bible_db.dart';
import 'book_scope.dart';
import 'books.dart';
import 'commentary.dart';
import 'explain.dart';
import 'explain_card.dart';
import 'ref_parser.dart';
import 'search_text.dart';
import 'topic_web.dart';
import 'topics.dart';

/// "Explain" for a phrase of a verse: the sentences the installed commentaries print that hold the
/// phrase, the verses before this one that have it, and the topics of Nave and Torrey that cite
/// the verse. Every item is found by an exact rule and says which; nothing here is written by
/// Berea, and nothing is scored by a guess.

/// The mark between stretches of words that are not side by side, as Explain writes them in its
/// field: "high priest … Paul".
const explainGap = '…';

/// The words a reader asked about, read the way Search reads them: whole words in any case.
///
/// One stretch of words is a phrase, matched as whole, consecutive words in order. Stretches
/// separated by [explainGap] are looked for together: a sentence or verse counts when it has every
/// stretch, each as written, wherever each stands. Berea never reads a gap as "any of".
class ExplainQuery {
  final String text;

  /// The stretches as the reader wrote them, without the gap marks: "high priest", "Paul".
  final List<String> phrases;

  /// The words of each stretch, lower case.
  final List<List<String>> groups;

  /// Every word of every stretch, lower case.
  final List<String> tokens;

  /// The words that carry the phrase: [tokens] without function words ("the", "of").
  final List<String> content;

  final List<RegExp> _exact;
  final RegExp? _forms;

  ExplainQuery._(
    this.text,
    this.phrases,
    this.groups,
    this.tokens,
    this.content,
    this._exact,
    this._forms,
  );

  factory ExplainQuery(String text) {
    var phrases = <String>[];
    var groups = <List<String>>[];
    final seen = <String>{};
    for (final part in text.split(explainGap)) {
      final words = searchTokens(part);
      if (words.isEmpty || !seen.add(words.join(' '))) continue;
      phrases.add(part.trim());
      groups.add(words);
    }
    if (groups.length > 1) {
      // A stretch of only function words ("the") would be in every sentence; it adds nothing.
      final keep = [
        for (var i = 0; i < groups.length; i++)
          if (groups[i].any((t) => !searchStopWords.contains(t))) i,
      ];
      if (keep.isEmpty) keep.add(0);
      phrases = [for (final i in keep) phrases[i]];
      groups = [for (final i in keep) groups[i]];
    }
    final tokens = [for (final g in groups) ...g];
    final content = [
      for (final t in tokens)
        if (!searchStopWords.contains(t)) t,
    ];
    return ExplainQuery._(text.trim(), phrases, groups, tokens, content, [
      for (final g in groups) phrasePattern(g),
    ], content.isEmpty ? null : _formsPattern(content));
  }

  /// True when the words are in more than one stretch, to be found together.
  bool get together => groups.length > 1;

  /// The phrase in the older English of the King James Bible and the commentaries, from the short
  /// fixed list in [olderEnglish]: "thy only son" and "thine only son" for "your only son".
  late final List<String> olderForms = isTooCommon ? const [] : olderFormsOf(groups);

  /// [olderForms] as queries of their own.
  late final List<ExplainQuery> olderQueries = [for (final f in olderForms) ExplainQuery(f)];

  /// The stretches in quotation marks, for a heading: “Paul”, or “high priest” and “Paul”.
  String get quoted {
    final q = [for (final p in phrases) '\u201c$p\u201d'];
    if (q.length < 2) return q.isEmpty ? '\u201c$text\u201d' : q.first;
    return '${q.take(q.length - 1).join(', ')} and ${q.last}';
  }

  /// True for no words at all, or one function word, which every comment has.
  bool get isTooCommon =>
      tokens.isEmpty || (tokens.length == 1 && searchStopWords.contains(tokens.first));

  /// The words as the index reads them: each stretch as one exact phrase, all of them required.
  String get match => groups.map((g) => '"${g.join(' ')}"').join(' ');

  /// The words of the phrase in [text] when they stand together exactly as asked, as character
  /// ranges; empty when they do not. With several stretches, every one of them must be there.
  List<(int, int)> exactMarks(String text) {
    final out = <(int, int)>[];
    for (final p in _exact) {
      final found = [for (final m in p.allMatches(text)) (m.start, m.end)];
      if (found.isEmpty) return const [];
      out.addAll(found);
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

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

  /// The older wording of the phrase this sentence has instead ("thine only son" for "your only
  /// son"), or null when it has the phrase as asked.
  final String? older;
  const ExplainSentence(
    this.module,
    this.comment,
    this.text,
    this.marks, {
    required this.exact,
    this.older,
  });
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

/// The same for the answer card, which shows one sentence of each work and shows it whole.
const explainCardSentenceChars = 700;

final _printedAnnotation = RegExp(r'^\((?:[a-z]|\+\+|[A-Za-z]{1,2})\)\s');
final _abbreviations = {
  'vs',
  'ver',
  'vv',
  'ch',
  'chap',
  'cf',
  'viz',
  'ibid',
  'etc',
  'st',
  'mt',
  'dr',
  'mr',
  'mrs', //
  'gr',
  'heb',
  'lat',
  'eng',
  'lit',
  'sc',
  'comp',
  'sec',
  'no',
  'p',
  'pp',
  'vol',
  'ed',
  'tr', //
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
(String, List<(int, int)>) _fit(
  String sentence,
  List<(int, int)> marks, [
  int limit = explainSentenceChars,
]) {
  if (sentence.length <= limit) return (sentence, marks);
  final first = marks.isEmpty ? 0 : marks.first.$1;
  var from = max(0, first - limit ~/ 3);
  var to = min(sentence.length, from + limit);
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

/// [sentence] cut to at most [limit] characters around its first mark; see [explainSentenceChars].
(String, List<(int, int)>) fitSentence(String sentence, List<(int, int)> marks, int limit) =>
    _fit(sentence, marks, limit);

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
  final older = phrase.olderQueries;
  final byModule = <String, List<ExplainSentence>>{};
  for (final e in entries) {
    final ref = Ref(bookById(e.book), e.chapter, e.verseStart, e.verseEnd);
    for (final sentence in commentarySentences(e.text)) {
      var marks = phrase.exactMarks(sentence);
      var exact = marks.isNotEmpty;
      String? olderUsed;
      if (!exact) {
        for (final o in older) {
          marks = o.exactMarks(sentence);
          if (marks.isEmpty) continue;
          exact = true;
          olderUsed = o.text;
          break;
        }
      }
      if (!exact) {
        if (!partial || !phrase.hasAllForms(sentence)) continue;
        marks = phrase.formMarks(sentence);
      }
      if (!seen.add('${e.module}\u0000$sentence')) continue;
      final (shown, shownMarks) = _fit(sentence, marks);
      byModule
          .putIfAbsent(e.module, () => [])
          .add(ExplainSentence(e.module, ref, shown, shownMarks, exact: exact, older: olderUsed));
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
  var capped = found.capped;
  final candidates = [...found.entries];
  for (final o in phrase.olderQueries) {
    final more = library.nearestMatching(o.match, near: verse, scope: scope);
    capped = capped || more.capped;
    candidates.addAll(more.entries);
  }
  final elsewhere = _sentencesOf(
    candidates.where((e) => !_covers(e, verse.book.id, verse.chapter, first, last)),
    phrase,
    seen,
    partial: false,
  );
  return CommentaryExplanation(here, nearby, elsewhere, capped: capped);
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
  // A pack that carries the verse index answers from it; an older pack is read line by line.
  final cited = bible.hasTopicWeb
      ? [for (final c in bible.topicsCiting(book, chapter, verse)) (c.topic, c.labels)]
      : _scanTopicsCiting(bible, book, chapter, verse);
  final out = [
    for (final (topic, labels) in cited)
      VerseTopic(
        topic,
        labels,
        namesPhrase: searchTokens(
          topic.name,
        ).any((t) => words.any((w) => t == w || (w.length > 3 && t.startsWith(w)))),
      ),
  ];
  out.sort((a, b) {
    if (a.namesPhrase != b.namesPhrase) return a.namesPhrase ? -1 : 1;
    final byName = a.topic.name.toLowerCase().compareTo(b.topic.name.toLowerCase());
    return byName != 0 ? byName : a.topic.work.compareTo(b.topic.work);
  });
  return out;
}

/// The topics that cite the verse, read from the lines of every topic that cites the book.
List<(TopicMatch, List<String>)> _scanTopicsCiting(
  BibleDb bible,
  int book,
  int chapter,
  int verse,
) {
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
      ).any((p) => p.book == book && topicRefCovers(p, chapter, verse));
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
    return [for (final e in byTopic.values) (e.topic, e.labels)];
  } on SqliteException {
    return const [];
  }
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
    phrase.together ? phrase.tokens.join(' ') : phrase.text,
    translation: translation,
    perGroup: explainEarlierLimit,
    scope: scope,
  );
  // Several stretches are in a verse that has all the words, in any order; the verses Search lists
  // for that are kept only when each stretch stands there as written.
  final exact = found.groups.where(
    (g) => g.label == 'Exact words' || (phrase.together && g.label == 'All your words'),
  );
  bool before(Verse v) => v.book.id != verse.book.id
      ? v.book.id < verse.book.id
      : v.chapter != verse.chapter
      ? v.chapter < verse.chapter
      : v.verse < first;
  final earlier = [
    for (final g in exact)
      for (final v in g.verses)
        if (before(v) && (!phrase.together || phrase.exactMarks(v.text).isNotEmpty)) v,
  ];
  if (phrase.together) {
    earlier.sort(
      (a, b) => a.book.id != b.book.id
          ? a.book.id.compareTo(b.book.id)
          : a.chapter != b.chapter
          ? a.chapter.compareTo(b.chapter)
          : a.verse.compareTo(b.verse),
    );
  }
  return VerseExplanation(
    earlier,
    found.byBook,
    found.countedIn,
    topicsCitingVerse(bible, verse.book.id, verse.chapter, first, phrase),
    _filedUnder(bible, phrase, verse, first),
  );
}

/// The lines of Nave and Torrey filed under each stretch of [phrase], read at the verse; a line two
/// stretches both reach is listed once.
List<ExplainEntry> _filedUnder(BibleDb bible, ExplainQuery phrase, Ref verse, int first) {
  final seen = <(int, int)>{};
  return [
    for (final p in phrase.together ? phrase.phrases : [phrase.text])
      for (final e in explainPhrase(
        bible,
        p,
        book: verse.book.id,
        chapter: verse.chapter,
        verse: first,
      ))
        if (seen.add((e.topicId, e.firstLine))) e,
  ];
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

/// One word of a verse, where it stands in the verse's text.
class VerseWord {
  final String text;
  final int start;
  final int end;
  const VerseWord(this.text, this.start, this.end);

  /// The word as Explain compares it: lower case, a curly apostrophe made straight.
  String get key => text.toLowerCase().replaceAll('\u2019', "'");
}

final _verseWord = RegExp(r"[\p{L}\p{M}][\p{L}\p{M}'\u2019]*", unicode: true);

/// The words of [text] in order, each with its place in it.
List<VerseWord> verseWords(String text) => [
  for (final m in _verseWord.allMatches(text)) VerseWord(m[0]!, m.start, m.end),
];

/// The words at the positions [picked] of [words], as the stretches Explain looks for: words side
/// by side in the verse make one phrase, and a full stop, question mark or exclamation mark
/// between two ends it. A stretch said twice is kept once. The result is in the verse's order,
/// whatever order the words were picked in.
List<String> pickedPhrases(String text, List<VerseWord> words, Set<int> picked) {
  final out = <String>[];
  final seen = <String>{};
  var run = <VerseWord>[];
  void close() {
    if (run.isEmpty) return;
    final phrase = run.map((w) => w.text).join(' ');
    if (seen.add(run.map((w) => w.key).join(' '))) out.add(phrase);
    run = [];
  }

  for (var i = 0; i < words.length; i++) {
    if (!picked.contains(i)) {
      close();
      continue;
    }
    if (run.isNotEmpty && RegExp(r'[.!?]').hasMatch(text.substring(run.last.end, words[i].start))) {
      close();
    }
    run.add(words[i]);
  }
  close();
  return out;
}

/// The positions in [words] of the stretches of [phrase], every place each one stands; null when
/// some stretch is not in the verse as written, so the field holds words that are not picks.
Set<int>? picksOf(List<VerseWord> words, String phrase) {
  final picks = <int>{};
  final parts = [
    for (final part in phrase.split(explainGap))
      if (searchTokens(part).isNotEmpty) searchTokens(part),
  ];
  if (parts.isEmpty) return null;
  // A word with an apostrophe is two tokens ("priest's"), so each token knows its word.
  final tokens = <(String, int)>[
    for (var i = 0; i < words.length; i++)
      for (final t in searchTokens(words[i].text)) (t, i),
  ];
  for (final part in parts) {
    var found = false;
    for (var i = 0; i + part.length <= tokens.length; i++) {
      var same = true;
      for (var j = 0; j < part.length && same; j++) {
        same = tokens[i + j].$1 == part[j];
      }
      if (!same) continue;
      found = true;
      for (var j = 0; j < part.length; j++) {
        picks.add(tokens[i + j].$2);
      }
    }
    if (!found) return null;
  }
  return picks;
}

/// Everything Explain finds for a phrase on a verse.
class Explanation {
  final CommentaryExplanation commentary;
  final VerseExplanation bible;

  /// The answer card; empty when nothing was read for it.
  final ExplainCard card;
  const Explanation(this.commentary, this.bible, [this.card = ExplainCard.empty]);
}
