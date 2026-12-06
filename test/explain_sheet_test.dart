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

  /// Opens the fold that holds the lists Explain showed before it had a card.
  Future<void> openLists(WidgetTester tester) async {
    final fold = find.textContaining('All the lists for');
    await tester.ensureVisible(fold);
    await tester.tap(fold);
    await tester.pumpAndSettle();
  }

  /// The verse's own text, the Text.rich that holds each word as a tap.
  Finder verseText() =>
      find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith('Leaving'));

  /// A tap on [word] of the verse, as the person's finger would land on it.
  Future<void> tapWord(WidgetTester tester, String word, {int nth = 0}) async {
    TapGestureRecognizer? found;
    var seen = 0;
    tester.widget<RichText>(verseText()).text.visitChildren((s) {
      if (s is TextSpan && s.text == word && s.recognizer is TapGestureRecognizer) {
        if (seen++ == nth) found = s.recognizer! as TapGestureRecognizer;
      }
      return true;
    });
    expect(found, isNotNull, reason: word);
    found!.onTap!();
    await tester.pump();
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  /// The words the verse shows marked.
  List<String> markedWords(WidgetTester tester) {
    final out = <String>[];
    tester.widget<RichText>(verseText()).text.visitChildren((s) {
      if (s is TextSpan && s.recognizer != null && s.style?.backgroundColor != null) {
        out.add(s.text!);
      }
      return true;
    });
    return out;
  }

  testWidgets(
    'tapping several words builds the phrase in verse order, and a tap again takes one off',
    (tester) async {
      final state = (await tester.runAsync(open))!;
      await show(tester, state);
      await tapWord(tester, 'Philip');
      await tapWord(tester, 'evangelist');
      expect(fieldText(tester), 'Philip … evangelist', reason: 'apart, with the gap marked');
      // The third "the" is the one before "evangelist", so the three stand side by side.
      await tapWord(tester, 'the', nth: 2);
      expect(markedWords(tester), ['Philip', 'the', 'evangelist']);
      expect(fieldText(tester), 'Philip the evangelist');
      await tapWord(tester, 'Philip');
      expect(fieldText(tester), 'the evangelist');
      expect(markedWords(tester), ['the', 'evangelist']);
      await tapWord(tester, 'the', nth: 2);
      await tapWord(tester, 'evangelist');
      expect(fieldText(tester), '');
      expect(markedWords(tester), isEmpty);
    },
  );

  testWidgets('words apart are looked for together, and the sheet says so', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state);
    await tapWord(tester, 'Philip');
    await tapWord(tester, 'Seven');
    await settle(tester);
    await openLists(tester);
    expect(
      find.textContaining('are not side by side, so Berea looks for sentences and verses'),
      findsOneWidget,
    );
    expect(find.textContaining('Sentences with \u201cPhilip\u201d and'), findsWidgets);
    expect(find.text('Elsewhere in Acts'), findsOneWidget);
    expect(find.textContaining('Acts 6 · 1 sentence'), findsOneWidget);
  });

  testWidgets('one look for several taps, once they pause', (tester) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state);
    await tapWord(tester, 'Philip');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(LinearProgressIndicator), findsNothing, reason: 'still waiting for taps');
    await tapWord(tester, 'Caesarea');
    await settle(tester);
    await openLists(tester);
    expect(find.text('Earlier in Acts'), findsOneWidget);
    expect(fieldText(tester), 'Caesarea … Philip');
  });

  testWidgets('a name under the verse is a tap on the same words, and toggles', (tester) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state);
    await tester.tap(find.widgetWithText(FilterChip, 'Philip'));
    await tester.pump();
    expect(markedWords(tester), ['Philip']);
    await tester.tap(find.widgetWithText(FilterChip, 'the Seven'));
    await tester.pump();
    expect(markedWords(tester), ['Philip', 'the', 'Seven']);
    expect(fieldText(tester), 'Philip … the Seven');
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Philip')).selected, isTrue);
    await tester.tap(find.widgetWithText(FilterChip, 'Philip'));
    await tester.pump();
    expect(fieldText(tester), 'the Seven');
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Philip')).selected, isFalse);
    await settle(tester);
  });

  testWidgets('typing words that stand in the verse marks them, and clearing empties both', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state);
    await tester.enterText(find.byType(TextField), 'the evangelist');
    await tester.pump();
    expect(markedWords(tester), ['the', 'evangelist']);
    await tester.enterText(find.byType(TextField), 'zebra');
    await tester.pump();
    expect(markedWords(tester), isEmpty);
    await tester.enterText(find.byType(TextField), 'Philip');
    await tester.pump();
    await tester.tap(find.byTooltip('Clear the words'));
    await tester.pump();
    expect(fieldText(tester), '');
    expect(markedWords(tester), isEmpty);
    expect(find.textContaining('writes no answer of its own'), findsOneWidget);
  });

  testWidgets('results begin with where they are, and a button goes back to the words', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state, phrase: 'the Seven');
    expect(find.textContaining('\u201cthe Seven\u201d: '), findsOneWidget);
    expect(find.textContaining('sentence on and beside this verse'), findsOneWidget);
    await tester.ensureVisible(find.text('Change the words'));
    await tester.tap(find.text('Change the words'));
    await tester.pumpAndSettle();
    expect(find.text('Acts 21:8'), findsOneWidget);
  });

  testWidgets('before a phrase is picked, the verse offers its names and titles as choices', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await show(tester, state);
    expect(find.text('Acts 21:8'), findsOneWidget);
    for (final c in ['Caesarea', 'Philip', 'the Seven']) {
      expect(find.widgetWithText(FilterChip, c), findsOneWidget, reason: c);
    }
    expect(find.textContaining('writes no answer of its own'), findsOneWidget);
  });

  testWidgets('"the Seven" lists the commentary sentences with the work and the rule', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state);
    await tester.tap(find.widgetWithText(FilterChip, 'the Seven'));
    await settle(tester);
    await openLists(tester);
    expect(find.text('In the commentaries on Acts 21:8'), findsOneWidget);
    expect(
      find.textContaining('Sentences with “the Seven” as written'),
      findsWidgets,
      reason: 'each list says its rule',
    );
    expect(
      find.textContaining('one of the seven--deacons'),
      findsNWidgets(2),
      reason: 'once on the card, once in the list',
    );
    expect(
      find.textContaining('Robert Jamieson, A. R. Fausset and David Brown, 1871'),
      findsWidgets,
    );
    // The Acts 6 sentence is under Elsewhere in Acts, by chapter, and opens from its fold.
    expect(find.text('Elsewhere in Acts'), findsOneWidget);
    expect(find.textContaining('Acts 6 · 1 sentence'), findsOneWidget);
  });

  testWidgets('the answer card comes first, and the old lists are folded under it', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state, phrase: 'the Seven');
    expect(find.text('\u201cthe Seven\u201d at Acts 21:8'), findsOneWidget);
    expect(find.text('What Nave and Torrey call it'), findsOneWidget);
    expect(find.text('What the commentaries say on Acts 21:8'), findsOneWidget);
    expect(find.textContaining('one of the seven--deacons'), findsOneWidget);
    expect(find.textContaining('Berea writes none of it.'), findsOneWidget);
    expect(find.textContaining('Also looked for'), findsNothing, reason: 'no older wording here');
    // Where the verse fits: the chapter and the book, each read from one source.
    expect(find.text('Where this fits'), findsOneWidget);
    expect(find.textContaining('Acts 21 · chapter 21 of 28'), findsOneWidget);
    expect(find.textContaining('Acts · book 44 of 66 · New Testament'), findsOneWidget);
    // The first sentence on the verse, with the work and where it stands.
    expect(find.textContaining('On Acts 21:8-10 · tap to open it'), findsOneWidget);
    // The lists that were the sheet before the card are one tap away, closed.
    expect(find.text('In the commentaries on Acts 21:8'), findsNothing);
    expect(find.text('Elsewhere in Acts'), findsNothing);
    final card = tester.getTopLeft(find.text('What the commentaries say on Acts 21:8')).dy;
    final fold = tester.getTopLeft(find.textContaining('All the lists for')).dy;
    expect(card, lessThan(fold));
    await openLists(tester);
    expect(find.text('In the commentaries on Acts 21:8'), findsOneWidget);
  });

  testWidgets('older English is looked for and said, so a gap in wording is not read as none', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => install(state));
    await show(tester, state, phrase: 'your servant');
    expect(find.textContaining('Also looked for: thy servant, thine servant.'), findsOneWidget);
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
    await openLists(tester);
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
      find.textContaining('None of the commentaries installed has a sentence on Acts 21:8'),
      findsOneWidget,
      reason: 'the card says so too',
    );
    await openLists(tester);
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
    expect(find.text('What Nave and Torrey call it'), findsOneWidget);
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
      await openLists(tester);
      expect(find.text('Topics that cite Acts 21:8 · 2'), findsOneWidget);
      final names = [
        for (final t in tester.widgetList<ListTile>(find.byType(ListTile))) (t.title as Text).data,
      ];
      expect(names.skip(1), ['Philip', 'Evangelists'], reason: 'the first tile is the fold');
    },
  );
}

/// Lets what a tap started finish: the search runs on another isolate, which real time advances.
Future<void> settle(WidgetTester tester) async {
  // Taps wait a moment for more taps before they look.
  await tester.pump(const Duration(seconds: 1));
  await tester.runAsync(() => Future<void>.delayed(_wait));
  await tester.pumpAndSettle();
}
