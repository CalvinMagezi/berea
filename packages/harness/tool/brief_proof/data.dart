// What a brief may say about a chapter, read from the BSB, the packs and the study packet.
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';

import 'checks.dart';

const bsb = 'BSB';
const commentaryCap = 90;
const _maxEntrySpan = 2;
const _headingOnlyWords = 6;

/// Shorter excerpts were bare lemmas and "see on" notes with nothing to listen to.
const _minComment = 25;

/// Module ids a brief may quote, and how the hosts name the author.
const authors = {
  'Barnes': 'Albert Barnes',
  'Clarke': 'Adam Clarke',
  'JFB': 'Jamieson, Fausset and Brown',
  'MHC': 'Matthew Henry',
  'MHCC': 'Matthew Henry',
};
const _topicWorks = {'nave': "Nave's Topical Bible", 'torrey': "Torrey's Topical Textbook"};
const _packs = ['core', 'mhc', 'clarke', 'barnes'];

typedef Comment = ({
  int verse,
  String module,
  String work,
  String author,
  String paragraph,
  String exact,
});
typedef Word = ({
  String translit,
  String shown,
  String language,
  String gloss,
  int count,
  Ref first,
});
typedef Cross = ({int verse, Ref to});
typedef TopicHit = ({int verse, String work, String topic});

class Library {
  final BibleDb db;
  final CommentaryLibrary commentary;
  Library(this.db, this.commentary);

  static Library open(String data) {
    final db = BibleDb.open('$data/berea.sqlite');
    if (!db.attachTopics('$data/packs/topics.sqlite')) throw StateError('No topics pack.');
    final library = CommentaryLibrary();
    for (final p in _packs) {
      final path = '$data/packs/commentary-$p.sqlite';
      if (!File(path).existsSync() || !library.open(p, path)) throw StateError('No pack at $path.');
    }
    return Library(db, library);
  }

  String verseText(Ref ref) => db.verses(ref, translation: bsb).single.text;

  Ref one(Ref r, int verse) => Ref(r.book, r.chapter, verse, verse);

  int crossCount(Ref r, int verse) =>
      db.db.select(
            'SELECT COUNT(*) AS n FROM xrefs WHERE from_book = ? AND from_chapter = ? AND from_verse = ?',
            [r.book.id, r.chapter, verse],
          ).first['n']
          as int;

  /// The paragraph the commentary sheet anchors on for [verse], cut at a sentence boundary near
  /// [commentaryCap] words; null when the comment is on a wider passage or has no usable sentence.
  Comment? _comment(CommentaryEntry e, int verse, Map<String, String> titles) {
    final author = authors[e.module];
    if (author == null || e.verseEnd - e.verseStart > _maxEntrySpan) return null;
    final paragraphs = commentaryParagraphs(e.text);
    var at = paragraphNamingVerse(e.text, e.chapter, verse)?.index ?? 0;
    while (at < paragraphs.length && wordsOf(paragraphs[at]).length < _headingOnlyWords) {
      at++;
    }
    if (at >= paragraphs.length) return null;
    final kept = <String>[];
    var words = 0;
    for (final s in paragraphs[at].trim().split(sentenceBreak)) {
      final n = wordsOf(s).length;
      if (words + n > commentaryCap) break;
      words += n;
      kept.add(s);
    }
    if (words < _minComment || !RegExp(r'[.?!]["”\x27)]?$').hasMatch(kept.last.trim())) return null;
    return (
      verse: verse,
      module: e.module,
      work: titles[e.module] ?? e.module,
      author: author,
      paragraph: paragraphs[at].trim(),
      exact: kept.join(' ').trim(),
    );
  }

  /// For each verse, the comments that can be read out, from every allowed author.
  Map<int, List<Comment>> comments(Ref chapter, int last) {
    final titles = {for (final m in commentary.modules()) m.id: m.title};
    return {
      for (var v = 1; v <= last; v++)
        v: [
          for (final e in commentary.forRange(chapter.book.id, chapter.chapter, v, v))
            if (_comment(e, v, titles) case final c?) c,
        ],
    };
  }

  /// The study packet's key words with the English the BSB tables give each at its first use.
  List<Word> words(Ref chapter) {
    final packet = buildStudyPacket(db, [chapter], commentary: commentary);
    return [
      for (final k in packet.keyWords)
        if (_bsbGloss(k.firstUse, k.entry.key) case final gloss?)
          (
            translit: k.entry.translit,
            shown: k.entry.lemma,
            language: languageOf(k.entry.key),
            gloss: gloss,
            count: k.count,
            first: k.firstUse,
          ),
    ];
  }

  String? _bsbGloss(Ref ref, String code) {
    final placed = db.bsbWords(ref);
    final text = verseText(ref);
    final spans = verseWordPattern.allMatches(text).toList();
    if (placed == null || placed.length != spans.length) return null;
    final i = placed.indexWhere((w) => w.code == strongsBase(code));
    if (i < 0) return null;
    return text.substring(spans[placed[i].rowStart].start, spans[placed[i].rowEnd - 1].end);
  }

  /// The most voted cross reference of [verse] that leaves the chapter and is one BSB verse.
  Cross? cross(Ref chapter, int verse) {
    for (final x in db.xrefs(one(chapter, verse))) {
      if (x.to.book.id == chapter.book.id && x.to.chapter == chapter.chapter) continue;
      final to = Ref(x.to.book, x.to.chapter, x.to.verseStart, x.to.verseStart);
      if (to.verseStart == null || db.verses(to, translation: bsb).length != 1) continue;
      return (verse: verse, to: to);
    }
    return null;
  }

  /// Topics that cite a verse of the chapter by number, the most cited in the chapter first.
  /// Topics named for a person or place the chapter itself names are left out.
  List<TopicHit> topics(Ref chapter, int last) {
    final named = {
      for (final v in db.verses(chapter, translation: bsb))
        for (final w in wordsOf(v.text))
          if (w[0] != w[0].toLowerCase()) w.toLowerCase(),
    };
    final first = <String, TopicHit>{};
    final count = <String, int>{};
    for (var v = 1; v <= last; v++) {
      for (final c in db.topicsCiting(chapter.book.id, chapter.chapter, v)) {
        if (c.wholeChapter || named.contains(c.topic.name.split(',').first.toLowerCase())) continue;
        final work = _topicWorks[c.topic.work.toLowerCase()] ?? c.topic.work;
        final id = '$work/${c.topic.name}';
        count[id] = (count[id] ?? 0) + 1;
        first.putIfAbsent(id, () => (verse: v, work: work, topic: c.topic.name));
      }
    }
    final ids = count.keys.toList()
      ..sort((a, b) => count[a] != count[b] ? count[b]! - count[a]! : a.compareTo(b));
    return [for (final id in ids) first[id]!];
  }
}
