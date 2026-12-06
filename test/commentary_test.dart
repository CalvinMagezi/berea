import 'dart:io';

import 'package:berea/commentary_packs.dart';
import 'package:berea/commentary_sheet.dart';
import 'package:berea/keep_sheet.dart';
import 'package:berea/notebook_store.dart';
import 'package:berea/study_store.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Writes a pack declaring [id] with [rows] of (module, book, chapter, start, end, text).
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
  // The packs built here are not the ones Berea published, so their hashes cannot match.
  setUp(() {
    verifyCommentaryPacks = false;
    dir = Directory.systemTemp.createTempSync('berea_commentary');
  });
  tearDown(() => verifyCommentaryPacks = true);
  tearDown(() => dir.deleteSync(recursive: true));

  // The panel fills the test surface, as it fills the sheet in the app, so its list scrolls
  // exactly as it would on a short screen.
  Widget panel(CommentaryLibrary library, Ref ref) => MaterialApp(
    home: Scaffold(
      body: CommentaryPanel(library: library, passage: ref),
    ),
  );

  testWidgets('the panel lists each commentary on the verse with its attribution', (tester) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['MHCC', 43, 3, 14, 18, 'Verses 14-18 The love of God.'],
          ['TSK', 43, 3, 16, 16, 'loved. Ro 5:8'],
          ['JFB', 43, 3, 17, 17, 'Not shown for verse 16.'],
          ['MHCC', 43, 0, 0, 0, 'John wrote last of the four.'],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first));

    expect(find.text("Matthew Henry's Concise Commentary"), findsOneWidget);
    expect(find.text('Matthew Henry, 1706-1721 · Public domain'), findsOneWidget);
    expect(find.text('John 3:14-18'), findsOneWidget);
    expect(find.text('Verses 14-18 The love of God.'), findsOneWidget);
    expect(find.text('The Treasury of Scripture Knowledge'), findsOneWidget);
    expect(find.text('Not shown for verse 16.'), findsNothing);
    expect(find.text('Introductions'), findsOneWidget);
    expect(find.text('John wrote last of the four.'), findsNothing);
    library.closeAll();
  });

  testWidgets('a long comment shows a preview and opens in full', (tester) async {
    final long = List.filled(400, 'word').join(' ');
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['JFB', 1, 1, 1, 1, long],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('Genesis 1:1').first));
    expect(find.text(long), findsNothing);
    // The preview is taller than the space left on a short screen; the list scrolls to the button.
    await tester.ensureVisible(find.text('Read all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read all'));
    await tester.pumpAndSettle();
    expect(find.text(long), findsOneWidget);
    library.closeAll();
  });

  // A comment on Genesis 1:1-5 with a paragraph for each verse, as Clarke prints them.
  const clarke = [
    'Preface to the chapter.',
    'Verse 1',
    'The first verse.',
    'Verse 2',
    'The second verse.',
    'Verse 3',
    'The third verse, at the paragraph that names it.',
    'Verse 4',
    'The fourth verse.',
  ];

  testWidgets(
    'a comment opens at the paragraph that names the verse, with what is before it a tap away',
    (tester) async {
      final library = CommentaryLibrary()
        ..open(
          'clarke',
          writePack(dir, 'clarke', [
            ['Clarke', 1, 1, 1, 5, clarke.join('\n')],
          ]),
        );
      await tester.pumpWidget(panel(library, RefParser.parse('Genesis 1:3').first));

      expect(find.text('Paragraph 6 of 9 names verse 3'), findsOneWidget);
      expect(find.text('Verse 3'), findsOneWidget);
      expect(find.text('The third verse, at the paragraph that names it.'), findsOneWidget);
      expect(find.text('The fourth verse.'), findsOneWidget, reason: 'what follows is still there');
      expect(find.text('The first verse.'), findsNothing);
      expect(find.text('Preface to the chapter.'), findsNothing);

      await tester.tap(find.text('Show the 5 paragraphs before it'));
      await tester.pump();
      expect(find.text('Preface to the chapter.'), findsOneWidget);
      expect(find.text('The first verse.'), findsOneWidget);
      await tester.tap(find.text('Hide what comes before it'));
      await tester.pump();
      expect(find.text('The first verse.'), findsNothing);
      library.closeAll();
    },
  );

  testWidgets(
    'a comment that starts at the verse, or never names it, shows whole with no position',
    (tester) async {
      final library = CommentaryLibrary()
        ..open(
          'clarke',
          writePack(dir, 'clarke', [
            ['Clarke', 1, 1, 3, 5, clarke.join('\n')],
            ['MHCC', 1, 1, 1, 5, 'About the whole chapter.\nA second paragraph.'],
          ]),
        );
      await tester.pumpWidget(panel(library, RefParser.parse('Genesis 1:3').first));
      expect(find.textContaining('names verse'), findsNothing);
      expect(find.textContaining('before it'), findsNothing);
      expect(find.text(clarke.join('\n')), findsOneWidget);
      expect(find.text('About the whole chapter.\nA second paragraph.'), findsOneWidget);
      library.closeAll();
    },
  );

  testWidgets('a whole chapter has no verse to open at', (tester) async {
    final library = CommentaryLibrary()
      ..open(
        'clarke',
        writePack(dir, 'clarke', [
          ['Clarke', 1, 1, 1, 5, clarke.join('\n')],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('Genesis 1').first));
    expect(find.textContaining('names verse'), findsNothing);
    expect(find.text(clarke.join('\n')), findsOneWidget);
    library.closeAll();
  });

  testWidgets('Read all on an anchored comment opens at the paragraph, the earlier ones above it', (
    tester,
  ) async {
    final filler = List.filled(160, 'word').join(' ');
    final lines = [
      for (var i = 0; i < 8; i++) 'Earlier paragraph $i. $filler',
      'Verse 3',
      'The paragraph that names it.',
      for (var i = 0; i < 6; i++) 'Later paragraph $i. $filler',
    ];
    final library = CommentaryLibrary()
      ..open(
        'clarke',
        writePack(dir, 'clarke', [
          ['Clarke', 1, 1, 1, 5, lines.join('\n')],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('Genesis 1:3').first));
    await tester.ensureVisible(find.text('Read all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read all'));
    await tester.pumpAndSettle();

    expect(find.text('Paragraph 9 of 16 names verse 3'), findsOneWidget);
    final top = tester.getTopLeft(find.text('Verse 3'));
    expect(top.dy, lessThan(200), reason: 'the paragraph is at the top, not the comment start');
    // The earlier paragraphs are above, a scroll away, and the last one is at the foot.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.textContaining('Earlier paragraph 7.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Later paragraph 5.'),
      400,
      scrollable: find
          .descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable))
          .first,
    );
    expect(find.textContaining('Later paragraph 5.'), findsOneWidget);
    library.closeAll();
  });

  // Matthew 5:3 as the Catena Aurea prints it, cut down.
  const catena = [
    'Ver. 3. Blessed are the poor in spirit.',
    'Chrys., Hom. in Matt., Hom. xv: He says the poor in spirit.',
    'Aug.: The humble are meant.',
    'Chrys.: And again he says more.',
    'Gloss.: The Gloss adds a line.',
  ];

  testWidgets('the Catena is split by the writer quoted, each under their own name', (
    tester,
  ) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['Catena', 40, 5, 3, 3, catena.join('\n')],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('Matthew 5:3').first));

    expect(find.text('Ver. 3. Blessed are the poor in spirit.'), findsOneWidget);
    expect(find.text('John Chrysostom · A.D. 398'), findsNWidgets(2));
    expect(find.text('Chrys., Hom. in Matt., Hom. xv'), findsOneWidget);
    expect(find.text('He says the poor in spirit.'), findsOneWidget);
    expect(find.text('Augustine · A.D. 396'), findsOneWidget);
    expect(find.text('The humble are meant.'), findsOneWidget);
    expect(find.text('The Gloss adds a line.'), findsOneWidget);
    expect(find.textContaining("Catena's own list of authors"), findsOneWidget);
    // The writers, in the order they appear, with how many passages each has.
    expect(find.widgetWithText(ChoiceChip, 'John Chrysostom · 2'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Augustine · 1'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Glossa · 1'), findsOneWidget);
    library.closeAll();
  });

  testWidgets('choosing a writer shows only their passages, and All brings the rest back', (
    tester,
  ) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['Catena', 40, 5, 3, 3, catena.join('\n')],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('Matthew 5:3').first));

    await tester.tap(find.widgetWithText(ChoiceChip, 'Augustine · 1'));
    await tester.pump();
    expect(find.text('The humble are meant.'), findsOneWidget);
    expect(find.text('He says the poor in spirit.'), findsNothing);
    expect(find.text('Ver. 3. Blessed are the poor in spirit.'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Augustine · 1'));
    await tester.pump();
    expect(find.text('He says the poor in spirit.'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Glossa · 1'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pump();
    expect(find.text('The humble are meant.'), findsOneWidget);
    expect(find.text('The Gloss adds a line.'), findsOneWidget);
    library.closeAll();
  });

  testWidgets(
    'a Catena comment with one writer has no chooser, and Pseudo-Chrysostom is kept apart',
    (tester) async {
      final library = CommentaryLibrary()
        ..open(
          'core',
          writePack(dir, 'core', [
            ['Catena', 40, 5, 3, 3, 'Pseudo-Chrys., Hom. i: Not Chrysostom, the Catena says.'],
          ]),
        );
      await tester.pumpWidget(panel(library, RefParser.parse('Matthew 5:3').first));
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Pseudo-Chrysostom'), findsOneWidget);
      expect(find.text('John Chrysostom'), findsNothing);
      library.closeAll();
    },
  );

  testWidgets(
    'Keep files one writer\'s passage under that writer\'s name, with the label as printed',
    (tester) async {
      final library = CommentaryLibrary()
        ..open(
          'core',
          writePack(dir, 'core', [
            ['Catena', 40, 5, 3, 3, catena.join('\n')],
          ]),
        );
      String? title;
      String? body;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentaryPanel(
              library: library,
              passage: RefParser.parse('Matthew 5:3').first,
              onKeep: (t, b, verse) {
                title = t;
                body = b;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Keep in a notebook').at(1));
      await tester.pump();
      final spec = commentaryModuleById('Catena')!;
      expect(title, '${spec.title}, Augustine, on Matthew 5:3');
      expect(body, 'Aug.:\nThe humble are meant.\n\n${spec.author} · ${spec.licence}');
      library.closeAll();
    },
  );

  testWidgets('a verse in a longer comment shows it whole, labelled with its range and verses', (
    tester,
  ) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['MHCC', 44, 23, 1, 5, 'Verses 1-5\nSee here the character of an honest man.'],
        ]),
      );
    await tester.pumpWidget(panel(library, Ref(bookFor('Acts')!, 23, 2, 2)));
    expect(find.text('Acts 23:1-5'), findsOneWidget);
    expect(find.textContaining('honest man'), findsOneWidget);
    expect(
      find.text('One comment on verses 1-5. Where it is on verse 2 is not marked in the text.'),
      findsOneWidget,
    );
    library.closeAll();
  });

  testWidgets('a work with a comment on the verse itself folds its longer comment away', (
    tester,
  ) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['JFB', 44, 23, 1, 5, 'A long section on the hearing.'],
          ['JFB', 44, 23, 2, 2, 'Ananias the high priest.'],
          ['MHCC', 44, 23, 1, 5, 'Henry on the hearing.'],
        ]),
      );
    await tester.pumpWidget(panel(library, Ref(bookFor('Acts')!, 23, 2, 2)));
    expect(find.text('Ananias the high priest.'), findsOneWidget);
    expect(find.text('A long section on the hearing.'), findsNothing);
    // Another work's only comment is still shown, whole.
    expect(find.text('Henry on the hearing.'), findsOneWidget);
    await tester.tap(find.text('Also in a comment on Acts 23:1-5'));
    await tester.pumpAndSettle();
    expect(find.text('A long section on the hearing.'), findsOneWidget);
    library.closeAll();
  });

  testWidgets('verses that hold the whole comment show it with no note', (tester) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['JFB', 44, 23, 1, 5, 'A long section on the hearing.'],
          ['JFB', 44, 23, 2, 2, 'Ananias the high priest.'],
          ['JFB', 44, 23, 6, 6, 'Not on these verses.'],
        ]),
      );
    await tester.pumpWidget(panel(library, Ref(bookFor('Acts')!, 23, 1, 5)));
    expect(find.text('A long section on the hearing.'), findsOneWidget);
    expect(find.text('Ananias the high priest.'), findsOneWidget);
    expect(find.textContaining('Not on these verses'), findsNothing);
    expect(find.textContaining('is not marked in the text'), findsNothing);
    expect(find.textContaining('Also in a comment on'), findsNothing);
    library.closeAll();
  });

  testWidgets('a verse with only introductions says so and still offers them', (tester) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['MHCC', 43, 0, 0, 0, 'John wrote last of the four.'],
        ]),
      );
    await tester.pumpWidget(panel(library, RefParser.parse('John 3:16').first));

    expect(find.textContaining('nothing on this passage'), findsOneWidget);
    expect(find.text('Introductions'), findsOneWidget);
    library.closeAll();
  });

  testWidgets('with nothing installed the panel says where to get commentaries', (tester) async {
    await tester.pumpWidget(panel(CommentaryLibrary(), RefParser.parse('John 3:16').first));
    expect(find.textContaining('No commentaries are installed'), findsOneWidget);
  });

  test('a gzipped pack from a file installs under its own id and can be deleted', () async {
    final shelf = CommentaryShelf(Directory('${dir.path}/shelf'), () {});
    final source = writePack(dir, 'wesley', [
      ['Wesley', 40, 5, 3, 3, 'Happy are the poor in spirit.'],
    ]);
    final gz = File('$source.gz')..writeAsBytesSync(gzip.encode(File(source).readAsBytesSync()));

    expect(await shelf.installFromFile(gz.path), 'John Wesley');
    expect(shelf.isInstalled('wesley'), isTrue);
    expect(shelf.library.forRange(40, 5, 3, 3).single.text, 'Happy are the poor in spirit.');

    final spec = commentaryPackSpecs.firstWhere((s) => s.id == 'wesley');
    shelf.delete(spec);
    expect(shelf.isInstalled('wesley'), isFalse);
    expect(File('${dir.path}/shelf/${spec.fileName}').existsSync(), isFalse);
  });

  test('a file that is not a pack is refused and leaves the installed pack alone', () async {
    final shelf = CommentaryShelf(Directory('${dir.path}/shelf'), () {});
    await shelf.installFromFile(
      writePack(dir, 'barnes', [
        ['Barnes', 40, 1, 1, 1, 'Kept.'],
      ]),
    );
    final junk = File('${dir.path}/junk.sqlite')..writeAsStringSync('not a database');
    final stranger = writePack(dir, 'not-in-catalog', [
      ['Barnes', 40, 1, 1, 1, 'Strange.'],
    ]);

    await expectLater(shelf.installFromFile(junk.path), throwsFormatException);
    await expectLater(shelf.installFromFile(stranger), throwsFormatException);
    expect(shelf.library.forRange(40, 1, 1, 1).single.text, 'Kept.');
    expect(Directory('${dir.path}/shelf').listSync().map((f) => f.uri.pathSegments.last), [
      'commentary-barnes.sqlite',
    ]);
  });

  test('a pack that unpacks past the size cap is refused and leaves nothing behind', () async {
    const cap = 1024;
    final shelf = CommentaryShelf(Directory('${dir.path}/capped'), () {}, maxPackBytes: cap);
    final source = writePack(dir, 'wesley', [
      ['Wesley', 40, 5, 3, 3, 'Happy are the poor in spirit.'],
    ]);
    final gz = File('$source.gz')..writeAsBytesSync(gzip.encode(File(source).readAsBytesSync()));
    expect(gz.lengthSync(), lessThan(File(source).lengthSync()));

    await expectLater(shelf.installFromFile(gz.path), throwsFormatException);
    expect(shelf.isInstalled('wesley'), isFalse);
    expect(Directory('${dir.path}/capped').listSync(), isEmpty);
  });

  test('every catalog pack has a published pin', () {
    for (final spec in commentaryPackSpecs) {
      expect(commentaryPins[spec.id]?.sha256, matches(RegExp(r'^[0-9a-f]{64}$')), reason: spec.id);
    }
  });

  testWidgets('Keep in a notebook files a comment with its attribution', (tester) async {
    final library = CommentaryLibrary()
      ..open(
        'core',
        writePack(dir, 'core', [
          ['MHCC', 43, 3, 14, 18, 'Verses 14-18 The love of God.'],
        ]),
      );
    final study = StudyStore(sqlite3.openInMemory());
    final notebooks = NotebookStore(study.db);
    final nav = GlobalKey<NavigatorState>();
    int? kept;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: Scaffold(
          body: CommentaryPanel(
            library: library,
            passage: RefParser.parse('John 3:16').first,
            onKeep: (title, body, verse) async {
              kept = await showModalBottomSheet<int>(
                context: nav.currentContext!,
                isScrollControlled: true,
                builder: (_) => KeepSheet(
                  study: study,
                  notebooks: notebooks,
                  title: title,
                  body: body,
                  verse: verse,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Keep in a notebook'));
    await tester.pumpAndSettle();
    // With no notebooks yet, the comment goes to the notes on verses notebook, made for it.
    expect(find.text(notesOnVersesTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Keep'));
    await tester.pumpAndSettle();

    final note = study.note(kept!)!;
    final spec = commentaryModuleById('MHCC')!;
    expect(note.title, '${spec.title} on John 3:14-18');
    expect(note.text, 'Verses 14-18 The love of God.\n\n${spec.author} · ${spec.licence}');
    expect(note.verse!.label, 'John 3:14-18');
    expect(notebooks.notebook(note.notebookId!)!.title, notesOnVersesTitle);
    expect(isKeptWord(note), isFalse);
  });

  test(
    'a pack that is not the one Berea published is refused when it is checked against the pin',
    () async {
      verifyCommentaryPacks = true;
      final shelf = CommentaryShelf(Directory('${dir.path}/shelf'), () {});
      final source = writePack(dir, 'wesley', [
        ['Wesley', 40, 5, 3, 3, 'Happy are the poor in spirit.'],
      ]);
      await expectLater(shelf.installFromFile(source), throwsFormatException);
      expect(shelf.isInstalled('wesley'), isFalse);
    },
  );
}
