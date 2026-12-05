// What a brief may say about a chapter, read from the BSB and the packs.
import 'dart:io';
import 'dart:math';

import 'package:berea_harness/berea_harness.dart';

import 'checks.dart';
import 'ear.dart';

const bsb = 'BSB';
const _narrowSpan = 2;
const _wordChoices = 2;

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

/// An excerpt that may be read out: [verse] to [end] is what its entry comments on.
typedef Comment = ({
  int verse,
  int end,
  String module,
  String work,
  String author,
  String paragraph,
  String exact,
  List<Fix> fixes,
  double score,
});

/// A candidate left out, and why.
typedef Skip = ({String what, String why});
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

  /// Word runs of the whole BSB and KJV, which commentators quote from any book.
  late final Set<String> quoted = {
    for (final (translation, n) in [(bsb, scriptureGram), ('KJV', kjvGram)])
      for (final r in db.db.select('SELECT text FROM verses WHERE translation = ?', [translation]))
        ...grams(r['text'] as String, n),
  };

  String _kjvWords(Ref chapter, int from, int to) => [
    for (final v in db.verses(Ref(chapter.book, chapter.chapter, from, to), translation: 'KJV'))
      ...wordsOf(v.text).map((w) => w.toLowerCase()),
  ].join(' ');

  /// [excerpt] with the listed typos of this module patched, and which were.
  (String, List<Fix>) _patched(String excerpt, String module) {
    var out = excerpt;
    final used = <Fix>[];
    for (final f in typoFixes) {
      if (f.module != module || !out.contains(f.before)) continue;
      out = out.replaceAll(f.before, f.after);
      used.add(f);
    }
    return (out, used);
  }

  /// Fails when a listed typo is no longer in its pack, so the list cannot go stale unseen.
  void checkFixes() {
    for (final f in typoFixes) {
      final ref = RefParser.parse(f.ref).single;
      final found = commentary
          .forRange(ref.book.id, ref.chapter, ref.verseStart!, ref.verseStart!)
          .any((e) => e.module == f.module && e.text.contains(f.before));
      if (!found) throw StateError('Typo not found in ${f.pack} at ${f.ref}: ${f.before}');
    }
  }

  /// Every readable excerpt of a chapter, and every entry that gave none. An entry over several
  /// verses counts only for an author with nothing on one or two verses.
  (List<Comment>, List<Skip>, Map<String, int>) comments(Ref chapter, int last) {
    final titles = {for (final m in commentary.modules()) m.id: m.title};
    final found = <Comment>[];
    final skipped = <Skip>[];
    final refused = <String, int>{};
    for (final e in commentary.forRange(chapter.book.id, chapter.chapter, 1, last)) {
      final author = authors[e.module];
      if (author == null || e.verseStart < 1) continue;
      final end = e.verseEnd > last ? last : e.verseEnd;
      final paragraphs = commentaryParagraphs(e.text);
      final (excerpt, why) = bestExcerpt(paragraphs, _kjvWords(chapter, e.verseStart, end), quoted);
      for (final MapEntry(:key, :value) in why.entries) {
        refused[key] = (refused[key] ?? 0) + value;
      }
      final where = '${e.module} on verses ${e.verseStart} to $end';
      if (excerpt == null) {
        final top = why.entries.toList()..sort((a, b) => b.value - a.value);
        skipped.add((
          what: where,
          why:
              'under $excerptFloor clean words in a row'
              '${top.isEmpty ? '' : ' (sentences refused: ${top.map((x) => '${x.value} ${x.key}').join(', ')})'}',
        ));
        continue;
      }
      final (text, fixes) = _patched(excerpt.text, e.module);
      found.add((
        verse: e.verseStart,
        end: end,
        module: e.module,
        work: titles[e.module] ?? e.module,
        author: author,
        paragraph: paragraphs.firstWhere(
          (p) => p.contains(excerpt.text.split(' ').take(4).join(' ')),
          orElse: () => excerpt.text,
        ),
        exact: text,
        fixes: fixes,
        score: excerpt.score,
      ));
    }
    final narrow = {
      for (final c in found)
        if (c.end - c.verse <= _narrowSpan) c.author,
    };
    final usable = <Comment>[];
    for (final c in found) {
      if (c.end - c.verse <= _narrowSpan || !narrow.contains(c.author)) {
        usable.add(c);
      } else {
        skipped.add((
          what: '${c.module} on verses ${c.verse} to ${c.end}',
          why: 'spans ${c.end - c.verse + 1} verses and ${c.author} has narrower excerpts',
        ));
      }
    }
    return (usable, skipped, refused);
  }

  /// Content words of the chapter ranked as the study packet ranks them, nouns first, keeping
  /// those whose BSB gloss is one plain word.
  (List<Word>, List<Skip>) words(Ref chapter) {
    final counts = <String, int>{};
    final first = <String, Ref>{};
    for (final v in db.verses(chapter, translation: bsb)) {
      final ref = one(chapter, v.verse);
      for (final code in db.words(ref).map(studyCode).nonNulls) {
        counts[code] = (counts[code] ?? 0) + 1;
        first.putIfAbsent(code, () => ref);
      }
    }
    final total = db.verseCount(translation: bsb);
    final ranked = <(int, double, String, LexEntry)>[];
    for (final MapEntry(key: code, value: n) in counts.entries) {
      final entry = db.lexicon(code);
      if (entry == null || n < 2 || entry.pos.startsWith('N:')) continue;
      final pos = partOfSpeech(entry.pos);
      if (!pos.startsWith('noun') && pos != 'verb') continue;
      final idf = log(total / max(1, db.wordVerseCount(code)));
      ranked.add((pos == 'verb' ? 1 : 0, n * idf * idf, code, entry));
    }
    ranked.sort(
      (a, b) =>
          a.$1 != b.$1 ? a.$1 - b.$1 : (a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3)),
    );
    final out = <Word>[];
    final skipped = <Skip>[];
    for (final (_, _, code, entry) in ranked) {
      if (out.length == _wordChoices) break;
      final raw = _bsbGloss(first[code]!, code);
      final (gloss, why) = raw == null ? (null, 'no BSB gloss') : spotlightGloss(raw);
      if (gloss == null) {
        skipped.add((what: '${entry.translit} (${raw ?? entry.gloss})', why: why));
        continue;
      }
      out.add((
        translit: entry.translit,
        shown: entry.lemma,
        language: languageOf(code),
        gloss: gloss,
        count: counts[code]!,
        first: first[code]!,
      ));
    }
    return (out, skipped);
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

  /// Topics that cite a verse of the chapter by number and name something its text names, the
  /// most cited first. Topics repeating a spotlighted word, or a person or place, are left out.
  (List<TopicHit>, List<Skip>) topics(Ref chapter, int last, List<Word> spotlit) {
    final text = [for (final v in db.verses(chapter, translation: bsb)) ...wordsOf(v.text)];
    final named = {
      for (final w in text)
        if (w[0] != w[0].toLowerCase()) w.toLowerCase(),
    };
    final plain = {
      for (final w in text)
        if (w[0] == w[0].toLowerCase() && w.length > 3) w,
    };
    final first = <String, TopicHit>{};
    final count = <String, int>{};
    for (var v = 1; v <= last; v++) {
      for (final c in db.topicsCiting(chapter.book.id, chapter.chapter, v)) {
        if (c.wholeChapter) continue;
        final work = _topicWorks[c.topic.work.toLowerCase()] ?? c.topic.work;
        final id = '$work/${c.topic.name}';
        count[id] = (count[id] ?? 0) + 1;
        first.putIfAbsent(id, () => (verse: v, work: work, topic: c.topic.name));
      }
    }
    final ids = count.keys.toList()
      ..sort((a, b) => count[a] != count[b] ? count[b]! - count[a]! : a.compareTo(b));
    final out = <TopicHit>[];
    final skipped = <Skip>[];
    for (final id in ids) {
      final hit = first[id]!;
      final head = hit.topic.split(RegExp(r'[ ,]')).first;
      final why = named.contains(head.toLowerCase())
          ? 'a person or place of the chapter'
          : spotlit.any((w) => sameThing(head, w.gloss))
          ? 'repeats a spotlighted word'
          : !plain.any((w) => sameThing(head, w))
          ? 'names nothing in the chapter text'
          : null;
      if (why == null) {
        out.add(hit);
      } else {
        skipped.add((what: hit.topic, why: why));
      }
    }
    return (out, skipped);
  }
}
