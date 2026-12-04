import 'package:berea/book_words_screen.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqlite3/sqlite3.dart';

/// Romans with the article (a function word), law three times, sin twice and one word used once;
/// John with sin once.
BibleDb bookBible() {
  final raw = sqlite3.openInMemory()
    ..execute('''
      CREATE TABLE words(book INTEGER, chapter INTEGER, verse INTEGER, pos INTEGER, original TEXT,
        translit TEXT, gloss TEXT, strongs TEXT, morph TEXT, PRIMARY KEY(book, chapter, verse, pos));
      CREATE TABLE lexicon(key TEXT, base TEXT, lemma TEXT, translit TEXT, pos TEXT, gloss TEXT,
        definition TEXT);
    ''');
  var pos = 0;
  void word(int book, int chapter, int verse, String strongs) {
    pos++;
    raw.execute("INSERT INTO words VALUES (?, ?, ?, ?, 'x', 'x', 'g', ?, 'm')", [
      book,
      chapter,
      verse,
      pos,
      strongs,
    ]);
  }

  for (var v = 1; v <= 5; v++) {
    word(45, 1, v, 'G3588');
  }
  word(45, 3, 20, 'G3551');
  word(45, 3, 20, 'G3551');
  word(45, 3, 21, 'G3551');
  word(45, 3, 9, 'G0266');
  word(45, 5, 12, 'G0266');
  word(45, 11, 17, 'G1461');
  word(43, 8, 34, 'G0266');
  for (final l in [
    ['G3588', 'G3588', 'ὁ', 'ho', 'G:T', 'the', 'the'],
    ['G3551', 'G3551', 'νόμος', 'nomos', 'G:N-M', 'law', 'law'],
    ['G0266', 'G0266', 'ἁμαρτία', 'hamartia', 'G:N-F', 'sin', 'sin'],
    ['G1461', 'G1461', 'ἐγκεντρίζω', 'egkentrizō', 'G:V', 'to ingraft', 'graft'],
  ]) {
    raw.execute('INSERT INTO lexicon VALUES (?, ?, ?, ?, ?, ?, ?)', l);
  }
  return BibleDb(raw)..buildWordIndex();
}

void main() {
  final opened = <String>[];
  setUp(opened.clear);

  Future<void> open(WidgetTester tester, BibleDb db, Book book) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: BookWordsScreen(db: db, book: book, onOpenWord: (w) => opened.add(w.code)),
      ),
    );
  }

  testWidgets(
    'a book lists the words it uses most, each with its count here and in the Testament',
    (tester) async {
      await open(tester, bookBible(), bookById(45));
      expect(find.text('Words in Romans'), findsOneWidget);
      expect(
        find.textContaining(
          "Articles, conjunctions, prepositions, pronouns and particles are left out",
        ),
        findsOneWidget,
      );
      expect(find.text('νόμος   nomos'), findsOneWidget);
      expect(
        find.text('G3551 · used 3 times in 2 verses of Romans · only in Romans'),
        findsOneWidget,
      );
      expect(
        find.text('G0266 · used 2 times in 2 verses of Romans · 3 in the New Testament'),
        findsOneWidget,
      );
      expect(find.text('ὁ   ho'), findsNothing, reason: 'the article is a function word');
      expect(find.text('ἐγκεντρίζω   egkentrizō'), findsNothing, reason: 'used once, not repeated');
      expect(find.text('Show more'), findsNothing);
    },
  );

  testWidgets('the words only the book uses are one chip away, and a word opens its study', (
    tester,
  ) async {
    await open(tester, bookBible(), bookById(45));
    expect(find.text('Only in Romans 2'), findsOneWidget);
    await tester.tap(find.text('Only in Romans 2'));
    await tester.pump();
    expect(find.text('ἐγκεντρίζω   egkentrizō'), findsOneWidget);
    expect(find.text('G1461 · used 1 time in 1 verse of Romans · only in Romans'), findsOneWidget);
    expect(find.text('ἁμαρτία   hamartia'), findsNothing, reason: 'John uses it too');
    await tester.tap(find.text('ἐγκεντρίζω   egkentrizō'));
    expect(opened, ['G1461']);
  });

  testWidgets('a book with no words says so, and a book with none of its own says that', (
    tester,
  ) async {
    final db = bookBible();
    await open(tester, db, bookById(66));
    expect(find.text('This database has no Hebrew or Greek words for Revelation.'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    await open(tester, db, bookById(43));
    expect(find.text('No word is used 2 times in John.'), findsOneWidget);
    await tester.tap(find.text('Only in John 0'));
    await tester.pump();
    expect(find.text('No word is found only in John.'), findsOneWidget);
  });

  testWidgets('a long list shows a page and Show more adds the next', (tester) async {
    final raw = sqlite3.openInMemory()
      ..execute('''
        CREATE TABLE words(book INTEGER, chapter INTEGER, verse INTEGER, pos INTEGER, original TEXT,
          translit TEXT, gloss TEXT, strongs TEXT, morph TEXT, PRIMARY KEY(book, chapter, verse, pos));
        CREATE TABLE lexicon(key TEXT, base TEXT, lemma TEXT, translit TEXT, pos TEXT, gloss TEXT,
          definition TEXT);
      ''');
    for (var i = 1; i <= 50; i++) {
      final code = 'G${i.toString().padLeft(4, '0')}';
      for (var k = 0; k < 2; k++) {
        raw.execute("INSERT INTO words VALUES (45, 1, ?, ?, 'x', 'x', 'g', ?, 'm')", [
          i,
          k + 1,
          code,
        ]);
      }
      raw.execute("INSERT INTO lexicon VALUES (?, ?, 'w', 'w$i', 'G:N-M', 'g$i', 'd')", [
        code,
        code,
      ]);
    }
    await open(tester, BibleDb(raw), bookById(45));
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Show more'), 300, scrollable: page);
    expect(find.text('g40'), findsOneWidget);
    expect(find.text('g41'), findsNothing);
    await tester.tap(find.text('Show more'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('g50'), 300, scrollable: page, maxScrolls: 100);
    expect(find.text('Show more'), findsNothing);
  });
}
