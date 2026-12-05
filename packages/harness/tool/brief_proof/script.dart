// Level 0: moves filled from data, with no model. A turn is one speaker; its segments say where
// each word came from.
import 'dart:convert';

import 'package:berea_harness/berea_harness.dart';
import 'package:crypto/crypto.dart';

import 'checks.dart';
import 'data.dart';
import 'moves.dart';

const targetWords = 690;
const _startComments = 3;
const _wordsSpot = 2;
const _crosses = 2;
const _recallMin = 10;
const _recallMax = 40;
const turnPause = 0.4;
const movePause = 1.1;
const recallPause = 3.0;
const _numberedBooks = {'1': 'First', '2': 'Second', '3': 'Third'};

class Segment {
  /// authored, verse, commentary, model or rewrite.
  final String kind;
  final String text;
  final String speech;
  final Map<String, String> info;
  Segment(this.kind, this.text, {String? speech, this.info = const {}})
    : speech = speech ?? spoken(text);
  Map<String, Object> toJson() => {'kind': kind, 'text': text, 'speech': speech, ...info};
}

class Turn {
  final String host;
  final List<Segment> segments;
  double pause;

  /// The lexicon entry a word turn talks about, for the transcript.
  String? word;
  Turn(this.host, this.segments, {this.pause = turnPause});
  Map<String, Object> toJson(String move) => {
    'host': host,
    'move': move,
    'pause': pause,
    if (word != null) 'word': word!,
    'segments': [for (final s in segments) s.toJson()],
  };
}

class Move {
  final String id;
  final String kind;
  final int verse;

  /// One line a model can choose by.
  final String about;

  /// All the data the move holds: what a joining sentence may draw on.
  final String bundle;
  final List<Turn> turns;
  final Comment? comment;
  Move(this.id, this.kind, this.verse, this.about, this.bundle, this.turns, {this.comment});

  int get wordCount => [
    for (final t in turns)
      for (final s in t.segments) wordsOf(s.text).length,
  ].fold(0, (a, b) => a + b);
}

/// The same choice for the same reference every run.
int pick(String seed, int n) =>
    sha256.convert(utf8.encode(seed)).bytes.take(4).fold(0, (a, b) => a * 256 + b) % n;

/// [text] as a voice should get it: references in words and no marks it cannot say.
String spoken(String text) {
  var s = text;
  for (final m in RefParser.matches(s).reversed.toList()) {
    s = s.replaceRange(m.start, m.end, _refWords(m.ref));
  }
  return s
      .replaceAll(RegExp(r'\b[Cc]omp\.'), 'Compare')
      .replaceAll(RegExp(r'\bLORD\b'), 'Lord')
      .replaceAll(RegExp(r'\bGOD\b'), 'God')
      .replaceAll(RegExp(r'--|—'), ', ')
      .replaceAll(RegExp(r'[Ͱ-Ͽἀ-῿֐-׿]+'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _refWords(Ref r) {
  final m = RegExp(r'^([123]) (.+)$').firstMatch(r.book.name);
  final book = m == null ? r.book.name : '${_numberedBooks[m[1]]} ${m[2]}';
  final head = book == 'Psalms' ? 'Psalm ${r.chapter}' : '$book chapter ${r.chapter}';
  final from = r.verseStart, to = r.verseEnd;
  if (from == null) return head;
  return to == null || to == from ? '$head, verse $from' : '$head, verses $from to $to';
}

/// A verse cut at the punctuation nearest its middle word; the two halves rejoin to the verse.
(String, String) halves(String verse) {
  final spaces = [for (final m in RegExp(' ').allMatches(verse)) m.start];
  final marked = [
    for (final i in spaces)
      if (RegExp(r'[,;:.?!”"]$').hasMatch(verse.substring(0, i))) i,
  ];
  final middle = verse.length ~/ 2;
  final cut = (marked.isEmpty ? spaces : marked).reduce(
    (a, b) => (a - middle).abs() <= (b - middle).abs() ? a : b,
  );
  return (verse.substring(0, cut), verse.substring(cut + 1));
}

final _token = RegExp(r'<<(?:V:([^>|]+)(?:\|([12]))?|C)>>');
final _slot = RegExp(r'\{(\w+)\}');

class Filler {
  final Library lib;
  Filler(this.lib);

  Segment verseSegment(String label, String? half) {
    final ref = RefParser.parse(label).single;
    final whole = lib.verseText(ref);
    final text = switch (half) {
      '1' => halves(whole).$1,
      '2' => halves(whole).$2,
      _ => whole,
    };
    return Segment(
      'verse',
      text,
      speech: spoken(text),
      info: {'ref': ref.label, if (half != null) 'half': half},
    );
  }

  /// [line] with its slots filled, split into authored text, verses and the commentary.
  List<Segment> line(String line, Map<String, String> slots, Segment? commentary) {
    final filled = line.replaceAllMapped(
      _slot,
      (m) => slots[m[1]] ?? (throw StateError('No ${m[1]}')),
    );
    final out = <Segment>[];
    var at = 0;
    void authored(int end) {
      final s = filled.substring(at, end).trim();
      if (s.isNotEmpty) out.add(Segment('authored', s));
    }

    for (final m in _token.allMatches(filled)) {
      authored(m.start);
      out.add(m[1] == null ? commentary! : verseSegment(m[1]!, m[2]));
      at = m.end;
    }
    authored(filled.length);
    return out;
  }

  List<Turn> turns(Variant v, Map<String, String> slots, {Segment? commentary}) => [
    for (final (host, text) in v) Turn(host, line(text, slots, commentary)),
  ];
}

String _list(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

/// The moves of one chapter and the order Level 0 plays them in.
class Brief {
  final Library lib;
  final Filler fill;
  final Ref chapter;
  final int last;
  final List<String> headings;
  final _used = <String, int>{};
  Brief._(this.lib, this.chapter, this.last, this.headings) : fill = Filler(lib);

  factory Brief(Library lib, Ref chapter) {
    final verses = lib.db.verses(chapter, translation: bsb);
    return Brief._(lib, chapter, verses.last.verse, [
      for (final h in lib.db.headings(chapter.book, chapter.chapter, translation: bsb))
        if (const {'s1', 's2'}.contains(h.kind)) h.text,
    ]);
  }

  String get book => chapter.book.name;
  String label(int verse) => '$book ${chapter.chapter}:$verse';

  /// Consecutive moves of a kind step through the variants, starting where the reference says.
  T _variant<T>(String kind, List<T> pool) {
    final n = _used[kind] = (_used[kind] ?? -1) + 1;
    return pool[(pick('${chapter.label}/$kind', pool.length) + n) % pool.length];
  }

  Move _open() {
    final slots = {
      'book': book,
      'chapter': '${chapter.chapter}',
      'first': '1',
      'last': '$last',
      'headings': headings.join('; '),
    };
    return Move(
      'open',
      'open',
      0,
      'opening',
      slots.values.join(' '),
      fill.turns(_variant('open', openMoves), slots),
    );
  }

  Move commentMove(Comment c) {
    final slots = {'verse': '${c.verse}', 'ref': label(c.verse), 'author': c.author};
    final seg = Segment(
      'commentary',
      c.exact,
      info: {
        'work': c.work,
        'author': c.author,
        'module': c.module,
        'paragraph': c.paragraph,
        'ref': label(c.verse),
      },
    );
    final turns = fill.turns(_variant('comment', commentatorMoves), slots, commentary: seg);
    final aside = _variant('aside', interjections);
    turns.add(Turn(asker, fill.line(aside, slots, null)));
    final verse = lib.verseText(lib.one(chapter, c.verse));
    return Move(
      'comment-${c.verse}',
      'comment',
      c.verse,
      '${c.author} on verse ${c.verse}',
      '${slots.values.join(' ')} $verse ${c.exact}',
      turns,
      comment: c,
    );
  }

  Move _word(Word w) {
    final slots = {
      'language': w.language,
      'translit': w.translit,
      'verse': '${w.first.verseStart}',
      'gloss': w.gloss,
      'times': w.count == 1 ? 'once' : '${w.count} times',
    };
    final turns = fill.turns(_variant('word', wordMoves), slots);
    turns.last.word =
        '${w.shown} (${w.translit}), ${w.language}. BSB: ${w.gloss}. ${slots['times']} in the '
        'passage, first at ${w.first.label}.';
    return Move(
      'word-${w.translit}',
      'word',
      w.first.verseStart!,
      'the ${w.language} word ${w.translit} (${w.gloss}) in verse ${w.first.verseStart}',
      '${slots.values.join(' ')} ${w.shown}',
      turns,
    );
  }

  Move _cross(Cross x) {
    final slots = {'verse': '${x.verse}', 'ref2': x.to.label};
    return Move(
      'cross-${x.verse}',
      'cross',
      x.verse,
      'a linked passage, ${x.to.label}, set beside verse ${x.verse}',
      '${slots.values.join(' ')} ${lib.verseText(x.to)}',
      fill.turns(_variant('cross', crossMoves), slots),
    );
  }

  Move _topic(TopicHit t) {
    final slots = {'verse': '${t.verse}', 'work': t.work, 'topic': t.topic};
    return Move(
      'topic',
      'topic',
      t.verse,
      'topic ${t.topic} (verse ${t.verse})',
      slots.values.join(' '),
      fill.turns(_variant('topic', topicMoves), slots),
    );
  }

  Move _recall(int verse) {
    final slots = {'verse': '$verse', 'ref': label(verse)};
    final turns = fill.turns(_variant('recall', recallMoves), slots);
    turns.first.pause = recallPause;
    return Move(
      'recall',
      'recall',
      verse,
      'recall of verse $verse',
      '$verse ${lib.verseText(lib.one(chapter, verse))}',
      turns,
    );
  }

  Move _close(List<Word> words) {
    var top = 1;
    for (var v = 2; v <= last; v++) {
      if (lib.crossCount(chapter, v) > lib.crossCount(chapter, top)) top = v;
    }
    if (lib.crossCount(chapter, top) == 0) throw StateError('No cross references to close on.');
    final slots = {
      'headings': headings.join('; '),
      'words': _list([for (final w in words) w.translit]),
      'verse': '$top',
    };
    return Move(
      'close',
      'close',
      last + 1,
      'closing',
      slots.values.join(' '),
      fill.turns(_variant('close', closeMoves), slots),
    );
  }

  /// Verses with a readable comment, the most cross-referenced first, no two adjacent.
  List<Comment> _commentChoices() {
    final all = lib.comments(chapter, last);
    final verses = [
      for (final v in all.keys)
        if (all[v]!.isNotEmpty) v,
    ];
    final votes = {
      for (final v in verses) v: lib.db.xrefs(lib.one(chapter, v)).fold(0, (n, x) => n + x.votes),
    };
    verses.sort((a, b) => votes[a] != votes[b] ? votes[b]! - votes[a]! : a - b);
    final chosen = <Comment>[];
    for (final v in verses) {
      if (chosen.any((c) => (c.verse - v).abs() <= 1)) continue;
      // The author heard least so far, then by the reference's hash, so the voices rotate.
      int heard(Comment c) => chosen.where((o) => o.author == c.author).length;
      final options = [...all[v]!]
        ..sort(
          (a, b) => heard(a) != heard(b)
              ? heard(a) - heard(b)
              : pick('${label(v)}/${a.module}', 1000) - pick('${label(v)}/${b.module}', 1000),
        );
      chosen.add(options.first);
    }
    return chosen;
  }

  List<Move> level0() {
    final choices = _commentChoices();
    final words = lib.words(chapter).take(_wordsSpot).toList();
    final crossFrom = choices.map((c) => c.verse).toList();
    final topics = lib.topics(chapter, last);
    final open = _open();
    final middle = <Move>[
      for (final c in choices.take(_startComments)) commentMove(c),
      for (final w in words) _word(w),
      for (final x in crossFrom.map((v) => lib.cross(chapter, v)).nonNulls.take(_crosses))
        _cross(x),
      if (topics.isNotEmpty) _topic(topics.first),
    ];
    final close = _close(words);
    var total = [open, close, ...middle].fold(0, (n, m) => n + m.wordCount);
    for (final c in choices.skip(_startComments)) {
      final extra = commentMove(c);
      if (total + extra.wordCount ~/ 2 > targetWords) break;
      middle.add(extra);
      total += extra.wordCount;
    }
    // Stable by verse, so a move about a later verse never comes first.
    final order = [for (var i = 0; i < middle.length; i++) (i, middle[i])]
      ..sort((a, b) => a.$2.verse != b.$2.verse ? a.$2.verse - b.$2.verse : a.$1 - b.$1);
    final sorted = [for (final (_, m) in order) m];
    final heard = [
      for (final m in sorted)
        if (m.comment != null) m.verse,
    ];
    if (heard.isEmpty) throw StateError('No readable commentary on $book ${chapter.chapter}.');
    final fit = heard.where((v) {
      final n = wordsOf(lib.verseText(lib.one(chapter, v))).length;
      return n >= _recallMin && n <= _recallMax;
    });
    final moves = [open, ...sorted, _recall(fit.isEmpty ? heard.first : fit.first), close];
    for (final m in moves) {
      if (m.turns.last.pause == turnPause) m.turns.last.pause = movePause;
    }
    return moves;
  }
}
