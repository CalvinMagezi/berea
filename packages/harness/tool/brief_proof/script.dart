// Level 0: moves filled from data, with no model. A turn is one speaker; its segments say where
// each word came from.
import 'dart:convert';
import 'dart:math';

import 'package:berea_harness/berea_harness.dart';
import 'package:crypto/crypto.dart';

import 'checks.dart';
import 'data.dart';
import 'moves.dart';

const targetWords = 690;
const _startComments = 3;
const _crosses = 2;
const _recallMin = 10;
const _recallMax = 40;

/// Seconds of quiet after a turn.
const turnPause = 0.35;
const versePause = 0.7;
const movePause = 1.0;
const sectionPause = 1.8;
const recallPause = 3.0;
const pauseTable = {
  'between turns': turnPause,
  'after a verse is read': versePause,
  'between moves': movePause,
  'before a new BSB section': sectionPause,
  'before a recall answer': recallPause,
};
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

/// A verse that stops on a comma or inside a quotation, given a falling stop for the voice only.
String falling(String speech) {
  final core = speech.replaceFirst(RegExp(r'[“”"‘’\x27 ]+$'), '');
  if (RegExp(r'[.?!]$').hasMatch(core)) return speech;
  return '${core.replaceFirst(RegExp(r'[,;:\-–— ]+$'), '')}.';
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
      // The first half of a recall stays open, since the answer follows it.
      speech: half == '1' ? spoken(text) : falling(spoken(text)),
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
  final List<int> sectionStarts;

  /// What was left out and why, for the report and the review file.
  final skipped = <String, List<Skip>>{};
  final refused = <String, int>{};
  final chosen = <Comment>[];
  int candidates = 0;
  List<Comment> _found = const [];
  final _used = <String, int>{};
  Brief._(this.lib, this.chapter, this.last, this.headings, this.sectionStarts)
    : fill = Filler(lib);

  factory Brief(Library lib, Ref chapter) {
    final verses = lib.db.verses(chapter, translation: bsb);
    final headings = [
      for (final h in lib.db.headings(chapter.book, chapter.chapter, translation: bsb))
        if (const {'s1', 's2'}.contains(h.kind)) h,
    ];
    return Brief._(
      lib,
      chapter,
      verses.last.verse,
      [for (final h in headings) h.text],
      [for (final h in headings) h.verse],
    );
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
      'shape': switch (headings.length) {
        1 => 'one section, headed ${headings.first}',
        2 => '2 sections, headed ${_list(headings)}',
        final n => '$n sections, the first headed ${headings.first}',
      },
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
    final ranged = c.end > c.verse;
    final slots = {
      'verse': '${c.verse}',
      'end': '${c.end}',
      'ref': label(c.verse),
      'author': c.author,
    };
    final seg = Segment(
      'commentary',
      c.exact,
      info: {
        'work': c.work,
        'author': c.author,
        'module': c.module,
        'paragraph': c.paragraph,
        'ref': ranged ? '${label(c.verse)}-${c.end}' : label(c.verse),
        if (c.fixes.isNotEmpty)
          'fixed': c.fixes.map((f) => 'pack reads "${f.before}", spoken "${f.after}"').join('; '),
      },
    );
    final variant = ranged
        ? _variant('range', rangeCommentMoves)
        : _variant('comment', commentatorMoves);
    final turns = fill.turns(variant, slots, commentary: seg);
    turns.add(Turn(asker, fill.line(_variant('aside', interjections), slots, null)));
    return Move(
      'comment-${c.verse}',
      'comment',
      c.verse,
      '${c.author} on verse ${c.verse}',
      '${slots.values.join(' ')} ${c.exact}',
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
      'shape': headings.length > 2
          ? '${headings.first} and, at the end, ${headings.last}'
          : _list(headings),
      'words': words.isEmpty ? 'none this time' : _list([for (final w in words) w.translit]),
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

  int _votes(Comment c) => lib.db.xrefs(lib.one(chapter, c.verse)).fold(0, (n, x) => n + x.votes);

  bool _overlaps(Comment a, Comment b) => a.verse <= b.end + 1 && b.verse <= a.end + 1;

  /// Excerpts in the order to take them: each time one from the author heard least, then the
  /// best score with a small lift for a verse many others point to. None next to one taken.
  List<Comment> _commentChoices() {
    final (found, out, why) = lib.comments(chapter, last);
    skipped['commentary entries'] = out;
    refused.addAll(why);
    candidates = found.length;
    _found = found;
    final rank = {for (final c in found) c: c.score + min(_votes(c), 200) / 10};
    final rest = [...found]
      ..sort((a, b) => rank[a] != rank[b] ? rank[b]!.compareTo(rank[a]!) : a.verse - b.verse);
    final taken = <Comment>[];
    while (rest.isNotEmpty) {
      int heard(Comment c) => taken.where((o) => o.author == c.author).length;
      final free = [
        for (final c in rest)
          if (!taken.any((t) => _overlaps(t, c))) c,
      ];
      if (free.isEmpty) break;
      final fewest = free.map(heard).reduce(min);
      final next = free.firstWhere((c) => heard(c) == fewest);
      taken.add(next);
      rest.remove(next);
    }
    return taken;
  }

  /// The BSB section a verse is in, counted from 0.
  int _section(int verse) => sectionStarts.where((s) => s <= verse).length - 1;

  void _pace(List<Move> moves) {
    for (var i = 0; i < moves.length; i++) {
      final turns = moves[i].turns;
      for (final t in turns) {
        if (t.pause == turnPause && t.segments.last.kind == 'verse') t.pause = versePause;
      }
      if (i + 1 == moves.length) continue;
      final next = moves[i + 1];
      final crosses = next.verse <= last && _section(next.verse) > _section(moves[i].verse);
      turns.last.pause = crosses && moves[i].kind != 'open' ? sectionPause : movePause;
    }
  }

  String _describe(Comment c) =>
      '${c.module} on verses ${c.verse} to ${c.end}, "${c.exact.split(' ').take(8).join(' ')}..."';

  String _whyUnused(Comment c) {
    for (final t in chosen) {
      if (_overlaps(t, c)) return 'on or next to the verses of a chosen ${t.module} note';
    }
    return 'the brief had reached about $targetWords words';
  }

  List<Move> level0() {
    final choices = _commentChoices();
    final (words, weak) = lib.words(chapter);
    skipped['words'] = weak;
    final (topics, offTopic) = lib.topics(chapter, last, words);
    skipped['topics'] = offTopic;
    final open = _open();
    final taken = choices.take(_startComments).toList();
    final middle = <Move>[
      for (final c in taken) commentMove(c),
      for (final w in words) _word(w),
      for (final x in taken.map((c) => lib.cross(chapter, c.verse)).nonNulls.take(_crosses))
        _cross(x),
      if (topics.isNotEmpty) _topic(topics.first),
    ];
    final close = _close(words);
    var total = [open, close, ...middle].fold(0, (n, m) => n + m.wordCount);
    for (final c in choices.skip(_startComments)) {
      final extra = commentMove(c);
      if (total + extra.wordCount > targetWords) break;
      middle.add(extra);
      taken.add(c);
      total += extra.wordCount;
    }
    chosen.addAll(taken..sort((a, b) => a.verse - b.verse));
    skipped['excerpts that pass the rules but are not used'] = [
      for (final c in _found)
        if (!taken.contains(c)) (what: _describe(c), why: _whyUnused(c)),
    ];
    // Stable by verse, so a move about a later verse never comes first.
    final order = [for (var i = 0; i < middle.length; i++) (i, middle[i])]
      ..sort((a, b) => a.$2.verse != b.$2.verse ? a.$2.verse - b.$2.verse : a.$1 - b.$1);
    final sorted = [for (final (_, m) in order) m];
    // Recall a verse the brief has read; failing that, one it commented on.
    final read = [
      for (final m in sorted)
        if (m.comment != null && m.comment!.end == m.comment!.verse) m.verse,
    ];
    final pool = read.isNotEmpty ? read : [for (final c in chosen) c.verse];
    if (pool.isEmpty) throw StateError('No readable commentary on $book ${chapter.chapter}.');
    final fit = pool.where((v) {
      final n = wordsOf(lib.verseText(lib.one(chapter, v))).length;
      return n >= _recallMin && n <= _recallMax;
    });
    final moves = [open, ...sorted, _recall(fit.isEmpty ? pool.first : fit.first), close];
    _pace(moves);
    return moves;
  }
}
