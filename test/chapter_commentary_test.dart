import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/commentary_packs.dart';
import 'package:berea/commentary_sheet.dart';
import 'package:berea/reader_screen.dart';
import 'package:berea/theme.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

const _acts = 44, _matthew = 40;

/// (module, book, chapter, start, end, text) for the rows these tests read.
final _rows = <List<Object>>[
  ['MHCC', _acts, 23, 1, 5, 'Paul looked at the council and spoke.'],
  ['MHCC', _acts, 23, 6, 10, 'Paul knew the council was part Sadducees and part Pharisees.'],
  ['MHCC', _acts, 23, 0, 0, 'A chapter introduction by Henry.'],
  ['MHCC', _acts, 24, 1, 9, 'Tertullus accused Paul before Felix.'],
  ['JFB', _acts, 23, 1, 1, 'Earnestly beholding, JFB.'],
  ['JFB', _acts, 23, 2, 2, 'Ananias the high priest, JFB.'],
  ['JFB', _acts, 23, 3, 3, 'Smite thee, God shall, JFB.'],
  [
    'Catena',
    _matthew,
    5,
    3,
    3,
    'Blessed are the poor.\nChrys.: Poverty first.\nAug.: Then the meek.',
  ],
  ['Catena', _matthew, 5, 4, 4, 'Blessed are they that mourn.\nChrys.: Mourning next.'],
];

void main() {
  verifyCommentaryPacks = false;
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  final dirs = <Directory>[];
  tearDownAll(() {
    for (final d in dirs) {
      d.deleteSync(recursive: true);
    }
  });

  Directory temp(String name) {
    final d = Directory.systemTemp.createTempSync(name);
    dirs.add(d);
    return d;
  }

  Future<AppState> open({Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues({
      'tipT14Done': true,
      'readerBook': _acts,
      'readerChapter': 23,
      ...prefs,
    });
    return AppState.bootstrap(
      supportDir: temp('berea-chapter'),
      prefs: await SharedPreferences.getInstance(),
    );
  }

  /// A pack of the modules in [_rows].
  Future<void> install(AppState state) async {
    final path = '${temp('berea-chapter-pack').path}/commentary-core.sqlite';
    final db = sqlite3.open(path)..execute(commentaryPackSchema);
    db.execute("INSERT INTO meta VALUES ('format', ?), ('pack', 'core')", [commentaryPackFormat]);
    for (final id in {for (final r in _rows) r[0] as String}) {
      final m = commentaryModuleById(id)!;
      db.execute('INSERT INTO modules VALUES (?, ?, ?, ?, ?, 0)', [
        id,
        m.title,
        m.author,
        m.licence,
        m.source,
      ]);
    }
    for (final r in _rows) {
      db.execute(
        'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        r,
      );
    }
    db.dispose();
    await state.commentary.installFromFile(path);
  }

  Future<void> pumpChapter(WidgetTester tester, AppState state, Book book, int chapter) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showChapterCommentary(context, state, book, chapter),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('the library', () {
    late CommentaryLibrary library;
    setUp(() {
      final path = '${temp('berea-chapter-lib').path}/core.sqlite';
      final db = sqlite3.open(path)..execute(commentaryPackSchema);
      db.execute("INSERT INTO meta VALUES ('format', ?), ('pack', 'core')", [commentaryPackFormat]);
      for (final id in ['MHCC', 'JFB', 'Catena']) {
        db.execute("INSERT INTO modules VALUES (?, ?, 'a', 'l', 's', 0)", [id, id]);
      }
      for (final r in _rows) {
        db.execute(
          'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          r,
        );
      }
      db.dispose();
      library = CommentaryLibrary()..open('core', path);
    });
    tearDown(() => library.closeAll());

    test('counts each work\'s comments on a chapter, leaving introductions out', () {
      expect(library.chapterWorks(_acts, 23), [('MHCC', 2), ('JFB', 3)]);
      expect(library.chapterWorks(_acts, 24), [('MHCC', 1)]);
      expect(library.chapterWorks(_acts, 25), isEmpty);
    });

    test('lists one work\'s comments in verse order, a range once', () {
      final mhcc = library.forChapter(_acts, 23, 'MHCC');
      expect([for (final e in mhcc) (e.verseStart, e.verseEnd)], [(1, 5), (6, 10)]);
      expect([for (final e in library.forChapter(_acts, 23, 'JFB')) e.verseStart], [1, 2, 3]);
      expect(library.forChapter(_acts, 23, 'Wesley'), isEmpty);
    });
  });

  testWidgets('a chapter lists one work, each comment under its verses, with the author', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await pumpChapter(tester, state, bookById(_acts), 23);
    expect(find.text('Commentary on Acts 23'), findsOneWidget);
    // The first work in catalog order that speaks on the chapter, with its author.
    expect(find.text("Matthew Henry's Concise Commentary"), findsOneWidget);
    expect(find.text('Matthew Henry, 1706-1721 · Public domain'), findsOneWidget);
    expect(find.text('Acts 23:1-5'), findsOneWidget);
    expect(find.text('Acts 23:6-10'), findsOneWidget);
    expect(find.text('Paul looked at the council and spoke.'), findsOneWidget);
    expect(find.textContaining('Earnestly beholding'), findsNothing);
    // The introduction is folded away, and the comment of the next chapter is not here.
    expect(find.text('Introductions'), findsOneWidget);
    expect(find.textContaining('Tertullus'), findsNothing);
  });

  testWidgets('choosing another work lists that work and is remembered', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await pumpChapter(tester, state, bookById(_acts), 23);
    await tester.tap(find.byTooltip('Choose a commentary'));
    await tester.pumpAndSettle();
    expect(find.text('2 comments on the chapter'), findsOneWidget);
    expect(find.text('3 comments on the chapter'), findsOneWidget);
    await tester.tap(find.text('Commentary Critical and Explanatory on the Whole Bible'));
    await tester.pumpAndSettle();
    expect(find.text('Acts 23:2'), findsOneWidget);
    expect(find.textContaining('Ananias the high priest'), findsOneWidget);
    expect(find.textContaining('Paul looked at'), findsNothing);
    expect(state.prefs.getString(chapterCommentaryWorkKey), 'JFB');
  });

  testWidgets('a work read before is opened again, and a chapter it lacks falls back', (
    tester,
  ) async {
    final state = (await tester.runAsync(() => open(prefs: {chapterCommentaryWorkKey: 'JFB'})))!;
    await tester.runAsync(() => install(state));
    await pumpChapter(tester, state, bookById(_acts), 23);
    expect(find.textContaining('Earnestly beholding'), findsOneWidget);
    // Next chapter: JFB has nothing on Acts 24, so Henry's comes up, and it says whose it is.
    await tester.tap(find.text('Acts 24'));
    await tester.pumpAndSettle();
    expect(find.text('Commentary on Acts 24'), findsOneWidget);
    expect(find.text("Matthew Henry's Concise Commentary"), findsOneWidget);
    expect(find.textContaining('Tertullus'), findsOneWidget);
    expect(find.byTooltip('Choose a commentary'), findsNothing);
  });

  testWidgets('a verse heading opens the Bible at that verse', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await pumpChapter(tester, state, bookById(_acts), 23);
    await tester.tap(find.text('Acts 23:6-10'));
    await tester.pumpAndSettle();
    expect(state.readerBook, _acts);
    expect(state.readerChapter, 23);
    expect(state.readerTargetVerse, 6);
    expect(find.text('Commentary on Acts 23'), findsNothing);
  });

  testWidgets('the Catena lists a chapter by writer, and one writer can be chosen', (tester) async {
    final state = (await tester.runAsync(() => open(prefs: {chapterCommentaryWorkKey: 'Catena'})))!;
    await tester.runAsync(() => install(state));
    await pumpChapter(tester, state, bookById(_matthew), 5);
    expect(find.text('Matthew 5:3'), findsOneWidget);
    expect(find.text('Matthew 5:4'), findsOneWidget);
    expect(find.textContaining('Poverty first'), findsOneWidget);
    expect(find.textContaining('Mourning next'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Augustine · 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Then the meek'), findsOneWidget);
    expect(find.textContaining('Poverty first'), findsNothing);
    expect(find.text('Matthew 5:4'), findsNothing);
  });

  testWidgets('a long chapter builds only the comments in view', (tester) async {
    final state = (await tester.runAsync(open))!;
    final path = '${temp('berea-chapter-long').path}/commentary-core.sqlite';
    final db = sqlite3.open(path)..execute(commentaryPackSchema);
    db.execute("INSERT INTO meta VALUES ('format', ?), ('pack', 'core')", [commentaryPackFormat]);
    final m = commentaryModuleById('MHCC')!;
    db.execute('INSERT INTO modules VALUES (?, ?, ?, ?, ?, 0)', [
      m.id,
      m.title,
      m.author,
      m.licence,
      m.source,
    ]);
    for (var v = 1; v <= 100; v++) {
      db.execute(
        'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) '
        "VALUES ('MHCC', 19, 119, ?, ?, ?)",
        [v, v, 'Comment on verse $v. ${'More words. ' * 60}'],
      );
    }
    db.dispose();
    await tester.runAsync(() => state.commentary.installFromFile(path));
    await pumpChapter(tester, state, bookById(19), 119);
    expect(find.text('Psalms 119:1'), findsOneWidget);
    expect(find.text('Psalms 119:100'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -200000));
    await tester.pumpAndSettle();
    expect(find.text('Psalms 119:100'), findsOneWidget);
    expect(find.text('Psalms 119:1'), findsNothing);
  });

  testWidgets('with no commentary installed the page says so', (tester) async {
    final state = (await tester.runAsync(open))!;
    await pumpChapter(tester, state, bookById(_acts), 23);
    expect(find.textContaining('No commentaries are installed'), findsOneWidget);
  });

  group('in the reader', () {
    Future<void> pumpReader(WidgetTester tester, AppState state) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: bereaTheme(Brightness.light),
          home: ReaderScreen(state: state),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the option stands at the top and at the bottom of the chapter', (tester) async {
      final state = (await tester.runAsync(open))!;
      await tester.runAsync(() => install(state));
      await pumpReader(tester, state);
      expect(find.text('Commentary on Acts 23'), findsOneWidget);
      // The list builds lazily and estimates its length, so one long drag can stop short on the
      // full Bible's taller verses; keep going until the end is reached.
      await tester.drag(find.byType(ListView), const Offset(0, -100000));
      await tester.pumpAndSettle();
      for (var i = 0; i < 10 && find.text('Commentary on Acts 23').evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -100000));
        await tester.pumpAndSettle();
      }
      expect(find.text('Commentary on Acts 23'), findsOneWidget);
      await tester.tap(find.text('Commentary on Acts 23'));
      await tester.pumpAndSettle();
      expect(find.text('Acts 23:1-5'), findsOneWidget);
    });

    testWidgets('with no commentary installed the reader shows no option', (tester) async {
      final state = (await tester.runAsync(open))!;
      await pumpReader(tester, state);
      expect(find.text('Commentary on Acts 23'), findsNothing);
    });
  });
}
