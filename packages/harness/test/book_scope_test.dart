import 'package:berea_harness/berea_harness.dart';
import 'package:berea_harness/src/search_text.dart' show searchStopWords, searchTokens;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/bible.dart';

void main() {
  group('BookScope', () {
    test('names the whole Bible, a testament, a book and a run of books', () {
      expect(const BookScope.whole().label, 'Whole Bible');
      expect(const BookScope.oldTestament().label, 'Old Testament');
      expect(const BookScope.newTestament().label, 'New Testament');
      expect(const BookScope.book(45).label, 'Romans');
      expect(const BookScope(40, 43).label, 'Matthew to John');
      expect(const BookScope.book(45).singleBook?.name, 'Romans');
      expect(const BookScope.whole().singleBook, isNull);
    });

    test('holds the books it names and no others, at the testament edges', () {
      const ot = BookScope.oldTestament();
      const nt = BookScope.newTestament();
      expect([ot.contains(1), ot.contains(39), ot.contains(40)], [true, true, false]);
      expect([nt.contains(39), nt.contains(40), nt.contains(66)], [false, true, true]);
      expect(const BookScope.whole().contains(1) && const BookScope.whole().contains(66), isTrue);
      expect(const BookScope.book(45), const BookScope.book(45));
      expect(const BookScope.book(45), isNot(const BookScope.book(46)));
    });

    test('a SQL condition names its books as numbers, and is empty for the whole Bible', () {
      expect(const BookScope.whole().sqlAnd('v.book'), '');
      expect(const BookScope.book(45).sqlAnd('v.book'), ' AND v.book BETWEEN 45 AND 45');
      expect(const BookScope.newTestament().sqlAnd('e.book'), ' AND e.book BETWEEN 40 AND 66');
    });
  });

  group('a search narrowed to books', () {
    if (needsBibleText case final why?) {
      test('these tests open the built Bible', () {}, skip: why);
      return;
    }
    late BibleDb db;
    setUpAll(() => db = BibleDb(sqlite3.open(bibleDbFile().path, mode: OpenMode.readOnly)));

    const everything = 100000;
    const sample = [
      'grace',
      'love',
      'faith',
      'Jesus',
      'covenant',
      'Zion',
      'shepherd',
      'holy',
      'sin',
      'prayer',
    ];

    /// 200 words spread evenly over the translation's own vocabulary, so rare and common are in it.
    late final List<String> vocabulary = () {
      final all = <String>{
        for (final r in db.db.select("SELECT text FROM verses WHERE translation = 'BSB'"))
          for (final t in searchTokens(r['text'] as String))
            if (t.length >= 4 && !searchStopWords.contains(t)) t,
      }.toList()..sort();
      final step = all.length ~/ 200;
      return [for (var i = 0; i < all.length; i += step) all[i]].take(200).toList();
    }();

    Iterable<Verse> listed(List<SearchGroup> groups) =>
        groups.where((g) => !g.label.startsWith('Section headings')).expand((g) => g.verses);

    test('the strip counts equal the verses listed, book by book, for 200 words', () {
      for (final word in vocabulary) {
        final result = db.searchResult(word, perGroup: everything);
        final byBook = <int, int>{};
        for (final v in listed(result.groups)) {
          byBook[v.book.id] = (byBook[v.book.id] ?? 0) + 1;
        }
        expect(result.byBook, byBook, reason: word);
        expect(result.countedIn, 'BSB', reason: word);
      }
    });

    test(
      'the exact-word counts equal a scan of every verse, in the whole Bible and in a testament',
      () {
        final every = [
          for (final r in db.db.select("SELECT book, text FROM verses WHERE translation = 'BSB'"))
            (r['book'] as int, r['text'] as String),
        ];
        for (final word in vocabulary) {
          final pattern = phrasePattern([word.toLowerCase()]);
          final byBook = <int, int>{};
          for (final (book, text) in every) {
            if (pattern.hasMatch(text)) byBook[book] = (byBook[book] ?? 0) + 1;
          }
          final all = byBook.values.fold(0, (a, b) => a + b);
          final nt = [
            for (final e in byBook.entries)
              if (e.key > 39) e.value,
          ].fold(0, (a, b) => a + b);
          expect(db.exactCounts(word), {'BSB': all}, reason: word);
          expect(db.exactCounts(word, scope: const BookScope.newTestament()), {
            'BSB': nt,
          }, reason: word);
          final exact = db
              .searchVerses(word, perGroup: everything)
              .firstWhere((g) => g.label == 'Exact words');
          expect(exact.total, all, reason: word);
        }
      },
    );

    test(
      'a scope lists the same verses the whole search lists in those books, in the same order',
      () {
        for (final word in sample) {
          final whole = db.searchVerses(word, perGroup: everything);
          for (final scope in [
            const BookScope.oldTestament(),
            const BookScope.newTestament(),
            const BookScope.book(45),
            const BookScope.book(19),
          ]) {
            final narrowed = db.searchVerses(word, perGroup: everything, scope: scope);
            for (final g in narrowed) {
              final all = whole.firstWhere((w) => w.label == g.label);
              final kept = [
                for (final v in all.verses)
                  if (scope.contains(v.book.id)) v.label,
              ];
              expect(
                g.verses.map((v) => v.label),
                kept,
                reason: '$word ${g.label} in ${scope.label}',
              );
              expect(g.total, kept.length);
              expect(g.ids, hasLength(kept.length));
            }
            // A group with nothing in the books is left out, not listed empty.
            for (final w in whole) {
              final has = w.verses.any((v) => scope.contains(v.book.id));
              expect(
                narrowed.any((g) => g.label == w.label),
                has,
                reason: '$word ${w.label} ${scope.label}',
              );
            }
          }
        }
      },
    );

    test('the strip still counts the whole Bible when a scope narrows the list', () {
      final whole = db.searchResult('grace');
      final romans = db.searchResult('grace', scope: const BookScope.book(45));
      expect(romans.byBook, whole.byBook);
      expect(romans.groups.first.verses.every((v) => v.book.id == 45), isTrue);
      expect(romans.groups.first.total, whole.byBook[45]! - _otherFormsIn(db, 'grace', 45));
    });

    test(
      'a scope that holds none of the words says it found them elsewhere, and spells nothing',
      () {
        // Philemon never names Zion; the Psalms do.
        final result = db.searchResult('Zion', scope: const BookScope.book(57));
        expect(result.groups.where((g) => g.label == 'Exact words'), isEmpty);
        expect(result.matchedAnywhere, isTrue);
        expect(result.found, isTrue);
        expect(result.spelling, isNull);
        expect(result.byBook[19], greaterThan(0));
      },
    );

    test('a word in no verse is still not found, with or without a scope', () {
      final result = db.searchResult('zzzqqq', scope: const BookScope.book(45));
      expect(result.found, isFalse);
      expect(result.groups, isEmpty);
    });

    test('a group names every verse it has, and the next page is read from those names', () {
      final group = db.searchVerses('God').firstWhere((g) => g.label == 'Exact words');
      expect(group.total, greaterThan(1000));
      expect(group.verses, hasLength(100));
      expect(group.ids, hasLength(group.total));
      final next = db.versesByIds(group.ids.skip(100).take(100));
      expect(next, hasLength(100));
      final everyone = db.versesByIds(group.ids);
      expect(everyone, hasLength(group.total));
      expect(everyone.take(100).map((v) => v.label), group.verses.map((v) => v.label));
      expect(everyone.skip(100).take(100).map((v) => v.label), next.map((v) => v.label));
      final keys = [for (final v in everyone) (v.book.id * 1000 + v.chapter) * 1000 + v.verse];
      expect(keys, orderedEquals([...keys]..sort()));
    });
  });

  group('a database with a translation that is not stored in Bible order', () {
    late BibleDb db;
    setUp(() {
      final raw = sqlite3.openInMemory();
      createBibleSchema(raw);
      Verse v(int b, int c, int n, String t) => Verse(bookById(b), c, n, t);
      final rows = [
        v(1, 1, 1, 'In the beginning God created the heaven and the earth.'),
        v(1, 1, 3, 'And God said, Let there be light.'),
        v(43, 3, 16, 'For God so loved the world.'),
        v(45, 8, 28, 'All things work together for good to them that love God.'),
        v(66, 22, 21, 'The grace of our Lord Jesus Christ be with you all.'),
      ];
      VerseRow row(Verse x) => (book: x.book, chapter: x.chapter, verse: x.verse, text: x.text);
      loadVerseRows(raw, 'ORD', rows.map(row));
      // The second translation is stored out of order, so it is searched through the verse table.
      loadVerseRows(
        raw,
        'MIX',
        rows.reversed.map((x) => row(Verse(x.book, x.chapter, x.verse, 'MIX ${x.text}'))),
      );
      rebuildVersesFts(raw);
      db = BibleDb(raw)..recordBibleOrder();
    });

    test('both are counted by book and narrowed the same way', () {
      for (final t in ['ORD', 'MIX']) {
        final result = db.searchResult(
          'God',
          translation: t,
          scope: const BookScope.newTestament(),
        );
        expect(result.byBook, {1: 2, 43: 1, 45: 1}, reason: t);
        expect(result.countedIn, t);
        expect(result.groups.first.verses.map((v) => v.label), [
          'John 3:16',
          'Romans 8:28',
        ], reason: t);
        expect(result.groups.first.total, 2);
        expect(result.groups.first.translation, t);
      }
    });

    test('each translation is counted, within a scope', () {
      expect(db.exactCounts('God'), {'MIX': 4, 'ORD': 4});
      expect(db.exactCounts('God', scope: const BookScope.oldTestament()), {'MIX': 2, 'ORD': 2});
      expect(db.exactCounts('God', scope: const BookScope.book(45)), {'MIX': 1, 'ORD': 1});
      expect(db.exactCounts('the'), isEmpty);
      expect(db.exactCounts('zzzqqq'), {'MIX': 0, 'ORD': 0});
    });

    test('a translation that has the words only outside the scope is not swapped for another', () {
      final result = db.searchResult(
        'grace',
        translation: 'ORD',
        scope: const BookScope.oldTestament(),
      );
      expect(result.groups, isEmpty);
      expect(result.matchedAnywhere, isTrue);
      expect(result.byBook, {66: 1});
    });
  });
}

/// Verses of [book] the search lists as other forms of the word, not the exact word.
int _otherFormsIn(BibleDb db, String word, int book) {
  final groups = db.searchVerses(word, perGroup: 100000, scope: BookScope.book(book));
  return groups
      .where((g) => g.label != 'Exact words' && !g.label.startsWith('Section headings'))
      .fold(0, (n, g) => n + g.total);
}
