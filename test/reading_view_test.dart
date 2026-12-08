import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/notebook_store.dart';
import 'package:berea/notebooks_screen.dart';
import 'package:berea/notes_screen.dart';
import 'package:berea/reading_view.dart';
import 'package:berea/starter_notebooks.dart';
import 'package:berea/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bible.dart';

List<StarterNotebook> shipped() =>
    parseStarterNotebooks(File('assets/starter_notebooks.json').readAsStringSync());

void main() {
  group('an article of the Summa, split by its own headings', () {
    final summa = [
      for (final n in shipped())
        for (final r in n.readings)
          if (r.work == 'Summa Theologiae') r,
    ];

    test('every shipped article splits, keeping every paragraph in order', () {
      expect(summa, isNotEmpty);
      for (final r in summa) {
        final blocks = parseArticle(r.text);
        expect(blocks, isNotNull, reason: r.title);
        expect(blocks!.map((b) => b.text).join('\n\n'), r.text, reason: r.title);
        expect(blocks.first.part, ArticlePart.objections, reason: r.title);
        final parts = blocks.map((b) => b.part.index).toList();
        expect(parts, [...parts]..sort(), reason: '${r.title} keeps the source order');
        expect(blocks.where((b) => b.part == ArticlePart.answer), isNotEmpty, reason: r.title);
      }
    });

    test('a label is the source\'s own opening words and nothing else', () {
      final blocks = parseArticle(summa.first.text)!;
      final labels = [
        for (final b in blocks)
          if (b.labelLength > 0) b.text.substring(0, b.labelLength),
      ];
      expect(labels, [
        'Objection 1:',
        'Objection 2:',
        'Objection 3:',
        'On the contrary,',
        'I answer that,',
        'Reply to Objection 1:',
        'Reply to Objection 2:',
        'Reply to Objection 3:',
      ]);
    });

    test('a paragraph with no heading belongs to the part before it', () {
      final blocks = parseArticle('Objection 1: A.\n\nMore of it.\n\nI answer that, B.')!;
      expect(blocks.map((b) => b.part), [
        ArticlePart.objections,
        ArticlePart.objections,
        ArticlePart.answer,
      ]);
      expect(blocks[1].labelLength, 0);
    });

    test('a text with none of the headings is not an article', () {
      expect(parseArticle('8. Before all things.\n\n9. But what matters.'), isNull);
    });
  });

  group('a work that numbers its paragraphs', () {
    test('the number is the source\'s own and is cut from the front', () {
      final lp = shipped().firstWhere((n) => n.id == 'early-church-lords-prayer');
      final r = lp.readings.firstWhere((r) => r.section.startsWith('chapters 8 to 11'));
      final blocks = parseNumbered(r.text);
      expect([for (final b in blocks) b.number], ['8', '9', '10', '11']);
      expect(blocks.first.text, startsWith('Before all things'));
    });

    test('a chapter heading is marked, and plain text has no numbers', () {
      final aug = shipped().firstWhere((n) => n.id == 'augustine-faith-hope-love');
      final r = aug.readings.firstWhere((r) => r.section == 'chapter 8');
      final blocks = parseNumbered(r.text);
      expect(blocks.first.heading, isTrue);
      expect(blocks.first.text, startsWith('Chapter 8.'));
      expect(blocks.skip(1).every((b) => b.number == null && !b.heading), isTrue);
    });
  });

  if (needsBibleText case final why?) {
    test('these tests open the Bible text', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  late Directory dir;
  late AppState s;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('berea-reading');
    SharedPreferences.setMockInitialValues({});
    s = await AppState.bootstrap(supportDir: dir, prefs: await SharedPreferences.getInstance());
  });
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() {
    for (final n in s.notebooks.notebooks()) {
      s.notebooks.deleteNotebook(n.id);
    }
  });

  Future<int> addAndWait(String id) async {
    final starter = shipped().firstWhere((n) => n.id == id);
    late int nb;
    await TestWidgetsFlutterBinding.instance.runAsync(() async {
      nb = await addStarterNotebook(s, starter);
      for (var i = 0; i < 300 && s.notebooks.pending.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    return nb;
  }

  NotebookSource reading(int notebook, String sectionStart) => s.notebooks
      .sources(notebook)
      .firstWhere((r) => StarterOrigin.parse(r.origin)?.section.startsWith(sectionStart) ?? false);

  Future<void> open(WidgetTester tester, NotebookSource r, {double scale = 1}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: SourceScreen(store: s.notebooks, source: r),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder text(String t) => find.textContaining(t, findRichText: true);

  testWidgets('a Summa article opens with the answer, and the objections and replies folded', (
    tester,
  ) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await open(tester, reading(nb, 'I-II, Q. 62, Art. 1'));
    expect(text('Summa Theologiae · I-II, Q. 62'), findsOneWidget);
    expect(text('Whether there are any theological virtues?'), findsOneWidget);
    expect(text('Thomas Aquinas · Medieval'), findsOneWidget);
    expect(text('On the contrary,'), findsWidgets);
    expect(text('I answer that,'), findsWidgets);
    expect(text('Objection 1:'), findsNothing);
    expect(text('Reply to Objection 1:'), findsNothing);
    expect(find.text('Sections'), findsOneWidget);
    expect(text('Objections  3'), findsOneWidget, reason: 'the folded heading carries its count');

    await tester.tap(text('Objections  3'));
    await tester.pumpAndSettle();
    expect(text('Objection 1:'), findsOneWidget);
    expect(text('Objection 3:'), findsOneWidget);
    await tester.tap(text('Objections  3'));
    await tester.pumpAndSettle();
    expect(text('Objection 1:'), findsNothing);
  });

  testWidgets('the sections list opens a folded part and takes the reader to it', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await open(tester, reading(nb, 'I-II, Q. 62, Art. 1'));
    await tester.tap(find.text('Sections'));
    await tester.pumpAndSettle();
    expect(find.text('On the contrary'), findsOneWidget);
    expect(find.text('I answer that'), findsOneWidget);
    await tester.tap(find.text('Replies'));
    await tester.pumpAndSettle();
    expect(text('Reply to Objection 1:'), findsOneWidget);
    expect(text('Reply to Objection 3:'), findsOneWidget);
  });

  testWidgets('source details are one tap away, with the link to copy', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await open(tester, reading(nb, 'I-II, Q. 62, Art. 1'));
    expect(find.byKey(const ValueKey('starter-source')), findsNothing);
    expect(text('1225 to 1274'), findsNothing);
    await tester.tap(find.text('Source details'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('starter-source')), findsOneWidget);
    expect(text('Thomas Aquinas, 1225 to 1274'), findsOneWidget);
    expect(text('not one of the early Fathers'), findsOneWidget);
    expect(text('Fathers of the English Dominican Province'), findsOneWidget);
    expect(text('https://ccel.org/ccel/aquinas/summa.FS_Q62_A1.html'), findsOneWidget);
    expect(find.text('Copy link to the full text'), findsOneWidget);
    // The credit stays at the foot of the page whether or not the details are open.
    expect(text('Christian Classics Ethereal Library'), findsWidgets);
  });

  testWidgets('the next reading in the notebook is a tap away', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await open(tester, reading(nb, 'I-II, Q. 62, Art. 1'));
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Next reading'), findsOneWidget);
    expect(text('Art. 2'), findsOneWidget);
    await tester.tap(find.text('Next reading'));
    await tester.pumpAndSettle();
    expect(
      text('Whether the theological virtues are distinct from the intellectual and moral virtues?'),
      findsOneWidget,
    );
  });

  testWidgets('the last reading has no next link', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await open(tester, reading(nb, 'I-II, Q. 62, Art. 4'));
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text('Next reading'), findsNothing);
  });

  testWidgets('a Father opens as numbered paragraphs with a list to jump by', (tester) async {
    final nb = await addAndWait('early-church-lords-prayer');
    await open(tester, reading(nb, 'chapters 8 to 11'));
    expect(text("On the Lord's Prayer"), findsWidgets);
    expect(text('chapters 8 to 11  Our Father'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Paragraphs'), findsOneWidget);
    await tester.tap(find.text('Paragraphs'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, '11'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, '11'));
    await tester.pumpAndSettle();
    expect(find.text('11'), findsOneWidget);
  });

  testWidgets('a short reading with few paragraphs has no jump list', (tester) async {
    final nb = await addAndWait('augustine-faith-hope-love');
    await open(tester, reading(nb, 'chapter 3'));
    expect(find.text('Paragraphs'), findsNothing);
    expect(find.text('Sections'), findsNothing);
    expect(text('Enchiridion on Faith, Hope and Love'), findsWidgets);
  });

  testWidgets('a section cited by an answer still opens the section view', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    final r = reading(nb, 'I-II, Q. 62, Art. 1');
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: SourceScreen(store: s.notebooks, source: r, focusOrdinal: 0),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('starter-source')), findsOneWidget);
    expect(find.text('Sections'), findsNothing);
  });

  Future<void> readToEnd(WidgetTester tester) async {
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -6000));
    await tester.pumpAndSettle();
  }

  testWidgets('reading to the end ticks it in the outline and counts it in its part', (
    tester,
  ) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    final r = reading(nb, 'I-II, Q. 62, Art. 1');
    expect(s.notebooks.progress!.finished(r), isFalse);
    await open(tester, r);
    await readToEnd(tester);
    expect(s.notebooks.progress!.finished(r), isTrue);

    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: NotebookScreen(state: s, notebookId: nb),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 of 4 read'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('Notes offers Continue reading for an unfinished reading, then not', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    final r = reading(nb, 'I-II, Q. 62, Art. 2');
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> notes() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: bereaTheme(Brightness.light),
          home: NotesScreen(state: s),
        ),
      );
      await tester.pumpAndSettle();
    }

    await notes();
    expect(find.text('CONTINUE READING'), findsNothing);

    await open(tester, r);
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(s.notebooks.progress!.finished(r), isFalse);
    await notes();
    expect(find.text('CONTINUE READING'), findsOneWidget);
    expect(text('Art. 2'), findsOneWidget);
    expect(text('Thomas Aquinas · Summa Theologiae · I-II, Q. 62'), findsOneWidget);
    await tester.tap(text('Art. 2'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceScreen), findsOneWidget);

    await readToEnd(tester);
    expect(s.notebooks.progress!.finished(r), isTrue);
    await notes();
    expect(find.text('CONTINUE READING'), findsNothing);
    expect(text('1 of 4 read'), findsOneWidget, reason: 'the notebook row counts it');
  });

  testWidgets('a reading opened again resumes where the reader got to', (tester) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    final r = reading(nb, 'I-II, Q. 62, Art. 3');
    await open(tester, r);
    await tester.tap(text('Objections  3'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    final first = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(first, greaterThan(100));
    await tester.pumpWidget(const SizedBox());
    await open(tester, r);
    final again = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(again, greaterThan(0), reason: 'it opens part way down, not at the top');
  });

  for (final scale in [1.0, 1.75]) {
    testWidgets('readings lay out at 360 wide, text ${scale * 100}%', (tester) async {
      final summa = await addAndWait('aquinas-faith');
      final fathers = await addAndWait('early-church-lords-prayer');
      for (final r in [
        reading(summa, 'II-II, Q. 4, Art. 1'),
        reading(fathers, 'chapters 8 to 11'),
        reading(fathers, 'chapters 25 to 27'),
      ]) {
        await open(tester, r, scale: scale);
        expect(tester.takeException(), isNull, reason: r.title);
        if (find.text('Sections').evaluate().isNotEmpty) {
          await tester.ensureVisible(text('Objections  '));
          await tester.pumpAndSettle();
          await tester.tap(text('Objections  '));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Sections'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: r.title);
          await tester.tap(find.text('Replies'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: r.title);
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -4000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: r.title);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}
