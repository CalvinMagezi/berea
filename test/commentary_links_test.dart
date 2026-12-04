import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/catena_writers_sheet.dart';
import 'package:berea/commentary_packs.dart';
import 'package:berea/commentary_sheet.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

String writePack(Directory dir, String id, List<List<Object>> rows) {
  final path = '${dir.path}/$id-source.sqlite';
  final db = sqlite3.open(path)..execute(commentaryPackSchema);
  db.execute("INSERT INTO meta VALUES ('format', ?), ('pack', ?)", [commentaryPackFormat, id]);
  for (final m in {for (final r in rows) r[0] as String}) {
    final spec = commentaryModuleById(m)!;
    db.execute('INSERT INTO modules VALUES (?, ?, ?, ?, ?, 0)', [
      m,
      spec.title,
      spec.author,
      spec.licence,
      spec.source,
    ]);
  }
  for (final r in rows) {
    db.execute(
      'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      r,
    );
  }
  db.dispose();
  return path;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('berea_links'));
  tearDown(() => dir.deleteSync(recursive: true));

  final opened = <Ref>[];
  final writersAsked = <String?>[];
  setUp(() {
    opened.clear();
    writersAsked.clear();
  });

  Widget panel(
    CommentaryLibrary library,
    Ref ref, {
    bool links = true,
    bool Function(Ref)? exists,
    bool writers = false,
    String? voice,
  }) => MaterialApp(
    home: Scaffold(
      body: CommentaryPanel(
        library: library,
        passage: ref,
        voice: voice,
        onOpenPassage: links ? opened.add : null,
        verseExists: exists,
        onWriters: writers ? writersAsked.add : null,
      ),
    ),
  );

  CommentaryLibrary open(List<List<Object>> rows) =>
      CommentaryLibrary()..open('core', writePack(dir, 'core', rows));

  /// Taps the characters of [printed] where a selectable text shows them, as a finger would.
  Future<void> tapText(WidgetTester tester, String printed) async {
    for (final state in tester.stateList<EditableTextState>(find.byType(EditableText))) {
      final at = state.textEditingValue.text.indexOf(printed);
      if (at < 0) continue;
      final boxes = state.renderEditable.getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: at + printed.length),
      );
      // Scrolls the line the characters are on into view, not just the top of a tall paragraph.
      state.renderEditable.showOnScreen(rect: boxes.first.toRect());
      await tester.pumpAndSettle();
      final point = state.renderEditable.localToGlobal(boxes.first.toRect().center);
      await tester.tapAt(point);
      await tester.pump();
      return;
    }
    fail('"$printed" is not on screen');
  }

  /// What a screen reader is told for each part of the text on screen.
  Set<String> spoken(WidgetTester tester) {
    final out = <String>{};
    void walk(SemanticsNode node) {
      out.add(node.label);
      node.visitChildren((child) {
        walk(child);
        return true;
      });
    }

    walk(tester.getSemantics(find.byType(EditableText).first));
    return out;
  }

  testWidgets('a reference in a comment opens the verse it names, and reads as printed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final library = open([
      ['JFB', 43, 3, 16, 16, 'God so loved (Ro 5:8; compare 1Jo 4:9,10) the world.'],
    ]);
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first));

    // The text is shown exactly as the commentary prints it.
    expect(
      find.textContaining(
        'God so loved (Ro 5:8; compare 1Jo 4:9,10) the world.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    await tapText(tester, 'Ro 5:8');
    await tapText(tester, '10');
    expect(opened.map((r) => r.label), ['Romans 5:8', '1 John 4:10']);
    // A screen reader hears where each one goes.
    expect(
      spoken(tester),
      containsAll(['Open Romans 5:8 in the Bible', 'Open 1 John 4:10 in the Bible']),
    );
    semantics.dispose();
    library.closeAll();
  });

  testWidgets('without a way to open a passage the text stays plain', (tester) async {
    final library = open([
      ['JFB', 43, 3, 16, 16, 'See Ro 5:8.'],
    ]);
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first, links: false));
    expect(find.text('See Ro 5:8.'), findsOneWidget);
    library.closeAll();
  });

  testWidgets('a reference to a passage the Bible does not have stays plain', (tester) async {
    final library = open([
      ['JFB', 43, 3, 16, 16, 'See Ro 5:8 and Ro 5:99.'],
    ]);
    await tester.pumpWidget(
      panel(
        library,
        RefParser.parse('John 3:16').first,
        exists: (r) => (r.verseEnd ?? r.verseStart!) <= 39,
      ),
    );
    await tapText(tester, 'Ro 5:8');
    await tapText(tester, 'Ro 5:99');
    expect(opened.map((r) => r.label), ['Romans 5:8']);
    library.closeAll();
  });

  testWidgets('the Treasury reads a list line in its own book, and prints that rule', (
    tester,
  ) async {
    final library = open([
      [
        'TSK',
        43,
        3,
        16,
        16,
        'gave.\n1:14,18; Ge 22:12; Ro 5:10; 8:32\nthat whosoever.\n15; Mt 9:13',
      ],
    ]);
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first));

    expect(find.textContaining('read in the book before it'), findsOneWidget);
    await tapText(tester, '1:14');
    await tapText(tester, '8:32');
    await tapText(tester, '15');
    expect(opened.map((r) => r.label), ['John 1:14', 'Romans 8:32', 'John 3:15']);
    library.closeAll();
  });

  testWidgets('a preview cut through a reference leaves it plain, and the full page links it', (
    tester,
  ) async {
    // The reference starts before the cut and runs past it: "Ro 5:8" cut to "Ro 5:" is no verse.
    final text = '${'word ' * 239}Ro 5:8 and the rest ${'more ' * 40}Gal 2:20.';
    expect(text.indexOf('Ro 5:8'), lessThan(commentaryPreviewChars));
    expect(text.indexOf('Ro 5:8') + 6, greaterThan(commentaryPreviewChars));
    final library = open([
      ['JFB', 43, 3, 16, 16, text],
    ]);
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first));
    await tester.ensureVisible(find.text('Read all'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ro 5', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Read all'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Ro 5:8');
    await tapText(tester, 'Gal 2:20');
    expect(opened.map((r) => r.label), ['Romans 5:8', 'Galatians 2:20']);
    library.closeAll();
  });

  testWidgets('Catena passages link too, and a writer chosen offers every passage of theirs', (
    tester,
  ) async {
    final library = open([
      [
        'Catena',
        40,
        5,
        3,
        3,
        'Ver. 3. Blessed.\nChrys., Hom. xv: He says so (Lu 6:20).\nAug.: The humble [Joh 1:29].',
      ],
    ]);
    await tester.pumpWidget(panel(library, RefParser.parse('Matthew 5:3').first, writers: true));
    await tapText(tester, 'Lu 6:20');
    await tapText(tester, 'Joh 1:29');
    expect(opened.map((r) => r.label), ['Luke 6:20', 'John 1:29']);

    await tester.tap(find.text('Where each writer is quoted'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Augustine · 1'));
    await tester.pump();
    await tester.tap(find.text('Every passage of Augustine'));
    expect(writersAsked, [null, 'augustine']);
    library.closeAll();
  });

  testWidgets('a Catena sheet can open on one writer', (tester) async {
    final library = open([
      ['Catena', 40, 5, 3, 3, 'Chrys.: One.\nAug.: Two.'],
    ]);
    await tester.pumpWidget(
      panel(library, RefParser.parse('Matthew 5:3').first, voice: 'augustine'),
    );
    expect(find.text('Two.'), findsOneWidget);
    expect(find.text('One.'), findsNothing);
    library.closeAll();
  });

  group('writers list', () {
    final writers = catenaWritersFrom([
      const CommentaryEntry('Catena', 40, 5, 3, 12, 'Chrys.: a.\nAug.: b.\nChrys.: c.'),
      const CommentaryEntry('Catena', 43, 1, 1, 1, 'Chrys.: d.'),
    ]);
    final read = <(Ref, String)>[];

    Widget sheet(Future<List<CatenaWriter>> future, {String? voice}) {
      read.clear();
      return MaterialApp(
        home: Scaffold(
          body: CatenaWritersPanel(
            writers: future,
            initialVoice: voice,
            onOpenPassage: opened.add,
            onReadCatena: (r, v) => read.add((r, v)),
          ),
        ),
      );
    }

    testWidgets('lists each writer with how many passages and sections, and the rule', (
      tester,
    ) async {
      await tester.pumpWidget(sheet(Future.value(writers)));
      await tester.pump();
      expect(find.text('Writers in the Catena Aurea'), findsOneWidget);
      expect(find.text('A.D. 398 · 3 passages in 2 sections'), findsOneWidget);
      expect(find.text('A.D. 396 · 1 passage in 1 section'), findsOneWidget);
      expect(find.textContaining('prints it under'), findsOneWidget);
    });

    testWidgets('a writer shows every section they are quoted in, each openable', (tester) async {
      await tester.pumpWidget(sheet(Future.value(writers)));
      await tester.pump();
      await tester.tap(find.text('John Chrysostom'));
      await tester.pump();
      expect(find.text('Matthew · 2 passages in 1 section'), findsOneWidget);
      expect(find.text('John · 1 passage in 1 section'), findsOneWidget);
      expect(find.text('2 passages'), findsOneWidget);

      await tester.tap(find.text('Matthew 5:3-12'));
      await tester.tap(find.byTooltip('Read John Chrysostom in the Catena on John 1:1'));
      expect(opened.map((r) => r.label), ['Matthew 5:3-12']);
      expect([for (final (r, v) in read) (r.label, v)], [('John 1:1', 'chrysostom')]);

      await tester.tap(find.byTooltip('Back to the writers'));
      await tester.pump();
      expect(find.text('Writers in the Catena Aurea'), findsOneWidget);
    });

    testWidgets('it can open on one writer, and says so when the Catena is not installed', (
      tester,
    ) async {
      await tester.pumpWidget(sheet(Future.value(writers), voice: 'augustine'));
      await tester.pump();
      expect(find.text('Matthew 5:3-12'), findsOneWidget);
      await tester.pumpWidget(sheet(Future.value(const [])));
      await tester.pump();
      expect(find.textContaining('not installed'), findsOneWidget);
    });
  });

  group('in the app', () {
    if (needsBibleText case final why?) {
      test('these tests read the Bible text', () {}, skip: why);
      return;
    }
    TestWidgetsFlutterBinding.ensureInitialized();
    ensureBereaDbAssets();

    Future<AppState> start(List<List<Object>> rows) async {
      final support = Directory.systemTemp.createTempSync('berea-links-app');
      addTearDown(() => support.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final state = await AppState.bootstrap(
        supportDir: support,
        prefs: await SharedPreferences.getInstance(),
      );
      verifyCommentaryPacks = false;
      addTearDown(() => verifyCommentaryPacks = true);
      await state.commentary.installFromFile(writePack(dir, 'core', rows));
      return state;
    }

    testWidgets('a reference closes the sheet and shows its verse in the Bible', (tester) async {
      final state = (await tester.runAsync(
        () => start([
          ['JFB', 43, 3, 16, 16, 'God so loved (Ro 5:8; Ro 5:99; Ps 119:105,106).'],
        ]),
      ))!;
      late BuildContext home;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              home = context;
              return const Scaffold(body: Text('Home'));
            },
          ),
        ),
      );
      final asked = state.openReaderRequest.value;
      showCommentary(home, state, RefParser.parse('John 3:16').first);
      await tester.pumpAndSettle();
      expect(find.byType(CommentaryPanel), findsOneWidget);

      // Romans 5:99 is not in the Bible, so it is plain; Psalm 119:106 is the second of a run.
      await tapText(tester, 'Ro 5:99');
      expect(find.byType(CommentaryPanel), findsOneWidget);
      await tapText(tester, '106');
      await tester.pumpAndSettle();

      expect(find.byType(CommentaryPanel), findsNothing);
      expect(state.readerBook, 19);
      expect(state.readerChapter, 119);
      expect(state.readerTargetVerse, 106);
      expect(state.openReaderRequest.value, asked + 1);
    });

    testWidgets('verseExists asks the Bible, and writers come from the installed Catena once', (
      tester,
    ) async {
      final state = (await tester.runAsync(
        () => start([
          ['Catena', 40, 5, 3, 3, 'Chrys.: a.\nAug.: b.'],
          ['Catena', 43, 1, 1, 1, 'Chrys.: c.'],
        ]),
      ))!;
      final romans = bookFor('Romans')!;
      expect(state.verseExists(Ref(romans, 5, 8)), isTrue);
      expect(state.verseExists(Ref(romans, 5, 8, 10)), isTrue);
      expect(state.verseExists(Ref(romans, 5, 99)), isFalse);
      expect(state.verseExists(Ref(romans, 99, 1)), isFalse);
      expect(state.verseExists(Ref(romans, 5)), isFalse);

      final writers = (await tester.runAsync(state.catenaWriters))!;
      expect(
        [for (final w in writers) (w.voice.name, w.passages)],
        [('John Chrysostom', 2), ('Augustine', 1)],
      );
      expect(identical(state.catenaWriters(), state.catenaWriters()), isTrue);
    });
  });
}
