import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/commentary_packs.dart';
import 'package:berea/commentary_sheet.dart';
import 'package:berea/explain_sheet.dart';
import 'package:berea/theme.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

const _phone = Size(600, 5000);
const _wait = Duration(seconds: 3);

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

  final acts = bookFor('Acts')!;
  final verse = Ref(acts, 21, 8, 8);

  Future<AppState> open() async {
    final dir = Directory.systemTemp.createTempSync('berea-explain');
    dirs.add(dir);
    SharedPreferences.setMockInitialValues({'tipT14Done': true});
    return AppState.bootstrap(supportDir: dir, prefs: await SharedPreferences.getInstance());
  }

  /// A pack with the sentences the published Barnes, Clarke and JFB print at Acts 21:8, and
  /// Barnes and Clarke on Acts 6.
  Future<void> install(AppState state) async {
    final dir = Directory.systemTemp.createTempSync('berea-explain-pack');
    dirs.add(dir);
    final path = '${dir.path}/commentary-core.sqlite';
    final db = sqlite3.open(path)..execute(commentaryPackSchema);
    db
      ..execute("INSERT INTO meta VALUES ('format', '$commentaryPackFormat')")
      ..execute("INSERT INTO meta VALUES ('pack', 'core')")
      ..execute(
        "INSERT INTO modules VALUES ('JFB', 'Jamieson, Fausset and Brown', 'Robert Jamieson', 'Public domain', 'test', 0)",
      );
    for (final e in [
      [
        'JFB',
        44,
        21,
        8,
        10,
        'one of the seven--deacons, who had purchased a good degree (1Ti 3:13).',
      ],
      ['JFB', 44, 6, 3, 4, 'Seven were chosen to serve tables, Acts 6:5.'],
      ['JFB', 44, 6, 5, 5, 'These are the seven, and Philip is named among them.'],
    ]) {
      db.execute(
        'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) VALUES (?, ?, ?, ?, ?, ?)',
        e,
      );
    }
    db.execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')");
    db.dispose();
    await state.commentary.installFromFile(path);
  }

  Future<void> show(WidgetTester tester, AppState state, {String? phrase}) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Scaffold(
          body: ExplainPanel(state: state, verse: verse, phrase: phrase),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('before a phrase is picked, the verse offers its names and titles as choices', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state);
    expect(find.text('Acts 21:8'), findsOneWidget);
    for (final c in ['Caesarea', 'Philip', 'the Seven']) {
      expect(find.widgetWithText(ChoiceChip, c), findsOneWidget, reason: c);
    }
    expect(find.textContaining('writes no answer of its own'), findsOneWidget);
  });

  testWidgets('"the Seven" lists the commentary sentences with the work and the rule', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state);
    await tester.tap(find.widgetWithText(ChoiceChip, 'the Seven'));
    await settle(tester);
    expect(find.text('In the commentaries on Acts 21:8'), findsOneWidget);
    expect(
      find.textContaining('Sentences with “the Seven” as written'),
      findsWidgets,
      reason: 'each list says its rule',
    );
    expect(find.textContaining('one of the seven--deacons'), findsOneWidget);
    expect(
      find.textContaining('Robert Jamieson, A. R. Fausset and David Brown, 1871'),
      findsWidgets,
    );
    // The Acts 6 sentence is under Elsewhere in Acts, by chapter, and opens from its fold.
    expect(find.text('Elsewhere in Acts'), findsOneWidget);
    expect(find.textContaining('Acts 6 · 1 sentence'), findsOneWidget);
  });

  testWidgets('a sentence opens its comment, and a printed reference opens the Bible', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state, phrase: 'the Seven');
    final sentence = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains('seven--deacons'),
    );
    final rich = tester.widget<RichText>(sentence);
    final links = <TextSpan>[];
    rich.text.visitChildren((s) {
      if (s is TextSpan && s.recognizer != null) links.add(s);
      return true;
    });
    expect([for (final l in links) l.text], ['1Ti 3:13']);
    // The rest of the sentence opens the comment it is from.
    await tester.tapAt(tester.getTopLeft(sentence) + const Offset(2, 2));
    await settle(tester);
    expect(find.byType(CommentaryPanel), findsOneWidget);
    // The reference is its own target and takes the reader to the verse.
    (links.single.recognizer! as TapGestureRecognizer).onTap!();
    await settle(tester);
    expect((state.readerBook, state.readerChapter, state.readerTargetVerse), (54, 3, 13));
  });

  testWidgets('earlier verses with the exact words are listed, and a tap opens the Bible there', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state, phrase: 'Philip');
    expect(find.text('Earlier in Acts'), findsOneWidget);
    expect(find.text('Acts 1:13'), findsOneWidget);
    await tester.tap(find.text('Acts 1:13'));
    await settle(tester);
    expect((state.readerBook, state.readerChapter, state.readerTargetVerse), (acts.id, 1, 13));
  });

  testWidgets('no commentary installed and no topics pack are said in plain words', (tester) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state, phrase: 'Philip');
    expect(find.textContaining('No commentaries are installed.'), findsOneWidget);
    expect(
      find.textContaining("Nave's and Torrey's topics are an optional download"),
      findsOneWidget,
    );
  });

  testWidgets('a phrase with nothing to find says so for each place it looked', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state, phrase: 'zebra');
    expect(
      find.textContaining('No sentence of the installed commentaries on Acts 21:8 has'),
      findsOneWidget,
    );
    expect(find.textContaining('No other comment on Acts has'), findsOneWidget);
    expect(find.textContaining('No earlier verse in Acts has'), findsOneWidget);
  });

  testWidgets('a plain word is refused rather than searched', (tester) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state, phrase: 'the');
    expect(find.textContaining('one of the plainest words'), findsOneWidget);
  });

  testWidgets('the lines filed under the phrase come first, each with its source and rule', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    sqlite3.open(state.topicsPackPath)
      ..execute('CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT)')
      ..execute(
        'CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord))',
      )
      ..execute("INSERT INTO topics VALUES (1, 'Nave', 'Philip')")
      ..execute(
        "INSERT INTO topic_lines VALUES (1, 0, '1. The apostle', '40:10:3:3:10'), "
        "(1, 1, '3. One of the seven servants', '44:6:5:5:6;44:21:8:8:21')",
      )
      ..dispose();
    state.db.attachTopics(state.topicsPackPath);
    await show(tester, state, phrase: 'Philip');
    expect(find.text('Filed under \u201cPhilip\u201d · 1'), findsOneWidget);
    expect(find.textContaining('One of the seven servants'), findsWidgets);
    expect(find.textContaining("Nave's Topical Bible"), findsWidgets);
    expect(find.textContaining('tap to open the topic'), findsOneWidget);
  });

  testWidgets(
    'Nave and Torrey topics that cite the verse are listed, a name with the phrase first',
    (tester) async {
      final state = (await tester.runAsync(open))!;
      sqlite3.open(state.topicsPackPath)
        ..execute('CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT)')
        ..execute(
          'CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord))',
        )
        ..execute("INSERT INTO topics VALUES (1, 'Nave', 'Evangelists'), (2, 'Nave', 'Philip')")
        ..execute(
          "INSERT INTO topic_lines VALUES (1, 0, 'A ministry', '44:21:8:8:21'), (2, 0, 'Of Caesarea', '44:21:8:8:21')",
        )
        ..dispose();
      state.db.attachTopics(state.topicsPackPath);
      await show(tester, state, phrase: 'Philip');
      expect(find.text('Topics that cite Acts 21:8 · 2'), findsOneWidget);
      final names = [
        for (final t in tester.widgetList<ListTile>(find.byType(ListTile))) (t.title as Text).data,
      ];
      expect(names.skip(1), [
        'Philip',
        'Evangelists',
      ], reason: 'the first row is the line filed under the phrase');
    },
  );
}

/// Lets what a tap started finish: the search runs on another isolate, which real time advances.
Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.runAsync(() => Future<void>.delayed(_wait));
  await tester.pumpAndSettle();
}
