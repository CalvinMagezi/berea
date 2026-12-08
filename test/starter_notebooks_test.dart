import 'dart:convert';
import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/notebook_store.dart';
import 'package:berea/notebooks_screen.dart';
import 'package:berea/notes_screen.dart';
import 'package:berea/starter_notebook_screen.dart';
import 'package:berea/starter_notebooks.dart';
import 'package:berea/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bible.dart';

/// The notebooks exactly as they ship, read from the file `tool/build_starter_notebooks.py` wrote.
List<StarterNotebook> shipped() =>
    parseStarterNotebooks(File('assets/starter_notebooks.json').readAsStringSync());

void main() {
  group('the shipped file', () {
    test('every reading names its author, work, translation and a CCEL link', () {
      final notebooks = shipped();
      expect(notebooks, isNotEmpty);
      for (final n in notebooks) {
        expect(n.readings, isNotEmpty, reason: n.id);
        for (final r in n.readings) {
          final where = '${n.id}: ${r.title}';
          expect(r.author, isNotEmpty, reason: where);
          expect(r.years, isNotEmpty, reason: where);
          expect(r.work, isNotEmpty, reason: where);
          expect(r.section, isNotEmpty, reason: where);
          expect(r.translation, isNotEmpty, reason: where);
          expect(r.source, contains('ccel.org'), reason: where);
          expect(Uri.parse(r.url).host, 'ccel.org', reason: where);
          expect(r.text.trim(), isNotEmpty, reason: where);
          expect(eraNote(r.era), isNotEmpty, reason: '$where has era "${r.era}"');
        }
      }
    });

    test('notebook ids and titles are unique, and a medieval notebook says it is medieval', () {
      final notebooks = shipped();
      expect({for (final n in notebooks) n.id}, hasLength(notebooks.length));
      expect({for (final n in notebooks) n.title}, hasLength(notebooks.length));
      for (final n in notebooks.where((n) => n.readings.any((r) => r.era == 'medieval'))) {
        expect(n.about, contains('medieval'), reason: n.id);
        expect(n.eraLabel, contains('Medieval'), reason: n.id);
      }
    });

    test('it covers the three theological virtues, the four cardinal ones and the Fathers', () {
      final ids = {for (final n in shipped()) n.id};
      expect(
        ids,
        containsAll([
          'aquinas-faith',
          'aquinas-hope',
          'aquinas-charity',
          'aquinas-cardinal-virtues',
          'augustine-faith-hope-love',
          'early-church-lords-prayer',
        ]),
      );
      for (final id in ['augustine-faith-hope-love', 'early-church-lords-prayer']) {
        final n = shipped().firstWhere((n) => n.id == id);
        expect(n.readings.map((r) => r.era).toSet(), {'early church'}, reason: id);
        expect(n.eraLabel, 'Early church');
      }
    });

    test('it stays small enough for a phone on costly data', () {
      // The APK compresses it; this is the uncompressed size, and a new notebook that pushes it
      // past the budget is a decision, not a side effect.
      expect(File('assets/starter_notebooks.json').lengthSync(), lessThan(600 * 1000));
    });

    test('a reading keeps its paragraphs and its own punctuation', () {
      final faith = shipped().firstWhere((n) => n.id == 'aquinas-faith');
      final definition = faith.readings.firstWhere(
        (r) => r.section.startsWith('II-II, Q. 4, Art. 1'),
      );
      expect(definition.text, contains('Objection 1: It would seem'));
      expect(definition.text, contains('I answer that,'));
      expect(definition.text, contains('\n\n'));
      expect(definition.url, 'https://ccel.org/ccel/aquinas/summa.SS_Q4_A1.html');
    });
  });

  test('an origin round-trips and a stranger is not mistaken for one', () {
    const o = StarterOrigin(
      notebookId: 'aquinas-hope',
      author: 'Thomas Aquinas',
      years: '1225 to 1274',
      era: 'medieval',
      section: 'II-II, Q. 17, Art. 1',
      translation: 'Dominican Fathers',
      url: 'https://ccel.org/ccel/aquinas/summa.SS_Q17_A1.html',
    );
    final back = StarterOrigin.parse(o.encoded)!;
    expect(back.notebookId, 'aquinas-hope');
    expect(back.shortLabel, 'Thomas Aquinas · Medieval');
    expect(back.url, o.url);
    expect(StarterOrigin.parse('Romans 8:18-39|BSB'), isNull);
    expect(StarterOrigin.parse('core|Matthew Henry|Public domain'), isNull);
    expect(StarterOrigin.parse('starter:x|too|few'), isNull);
  });

  group('where a reading sits in its work', () {
    test('a Summa article splits into part, locator and the question, word for word', () {
      final p = readingPlace(
        'Summa Theologiae, I-II, Q. 62, Art. 1: Whether there are any theological virtues?',
        'I-II, Q. 62, Art. 1: Whether there are any theological virtues?',
      );
      expect(p.work, 'Summa Theologiae');
      expect(p.part, 'I-II, Q. 62');
      expect(p.locator, 'Art. 1');
      expect(p.heading, 'Whether there are any theological virtues?');
    });

    test('a bracketed word after the article stays with the locator', () {
      final p = readingPlace(
        'Summa Theologiae, II-II, Q. 47, Art. 1 (prudence): Whether prudence is in the cognitive part?',
        'II-II, Q. 47, Art. 1 (prudence): Whether prudence is in the cognitive part?',
      );
      expect(p.part, 'II-II, Q. 47');
      expect(p.locator, 'Art. 1 (prudence)');
      expect(p.heading, startsWith('Whether prudence'));
    });

    test('a colon inside the question does not move the split', () {
      final p = readingPlace(
        "Summa Theologiae, II-II, Q. 4, Art. 1: Whether this is a fitting definition of faith: 'Faith is the substance'?",
        "II-II, Q. 4, Art. 1: Whether this is a fitting definition of faith: 'Faith is the substance'?",
      );
      expect(p.locator, 'Art. 1');
      expect(p.heading, startsWith('Whether this is a fitting definition of faith:'));
    });

    test('chapters have a locator and the bracketed petition as heading, and no part', () {
      final p = readingPlace(
        "On the Lord's Prayer, chapters 25 to 27 (Lead us not into temptation, and the close)",
        'chapters 25 to 27 (Lead us not into temptation, and the close)',
      );
      expect(p.work, "On the Lord's Prayer");
      expect(p.part, '');
      expect(p.locator, 'chapters 25 to 27');
      expect(p.heading, 'Lead us not into temptation, and the close');
    });

    test('a bare chapter is just a locator', () {
      final p = readingPlace('Enchiridion on Faith, Hope and Love, chapter 8', 'chapter 8');
      expect(p.work, 'Enchiridion on Faith, Hope and Love');
      expect(p.locator, 'chapter 8');
      expect(p.heading, '');
    });

    test('every shipped reading splits, and no word is lost or added', () {
      for (final n in shipped()) {
        for (final r in n.readings) {
          final p = readingPlace(r.title, r.section);
          expect(p.work, r.work, reason: r.title);
          final rebuilt = [if (p.part.isNotEmpty) p.part, p.locator, p.heading].join(' ');
          // Every word of the part, locator and heading comes from the section, in order.
          final words = rebuilt.split(RegExp(r'[\s,:()]+')).where((w) => w.isNotEmpty).toList();
          final source = r.section.split(RegExp(r'[\s,:()]+')).where((w) => w.isNotEmpty).toList();
          expect(words, source, reason: r.title);
        }
      }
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
    dir = Directory.systemTemp.createTempSync('berea-starter');
    SharedPreferences.setMockInitialValues({});
    s = await AppState.bootstrap(supportDir: dir, prefs: await SharedPreferences.getInstance());
  });
  tearDownAll(() => dir.deleteSync(recursive: true));
  setUp(() {
    for (final n in s.notebooks.notebooks()) {
      s.notebooks.deleteNotebook(n.id);
    }
    starterNotebooksLoader = () async => shipped();
  });

  test(
    'adding one makes a notebook of Bible passages, then the readings, each with its source',
    () async {
      final starter = shipped().firstWhere((n) => n.id == 'early-church-lords-prayer');
      final id = await addStarterNotebook(s, starter);
      expect(s.notebooks.notebook(id)!.title, starter.title);
      final sources = s.notebooks.sources(id);
      expect(sources.first.kind, SourceKind.passage);
      expect(sources.first.title, startsWith('Matthew 6:9-13'));
      final readings = sources.where((r) => StarterOrigin.parse(r.origin) != null).toList();
      expect(readings, hasLength(starter.readings.length));
      final first = StarterOrigin.parse(readings.first.origin)!;
      expect(first.author, 'Tertullian');
      expect(first.url, startsWith('https://ccel.org/ccel/schaff/anf03'));
      // What is stored is what CCEL prints: the first paragraph of the reading is findable.
      final stored = s.notebooks.sourceText(readings.first.id);
      expect(stored, contains('The Spirit of God, and the Word of God'));
    },
  );

  test('adding it again, or after a rename, opens the same notebook', () async {
    final starter = shipped().firstWhere((n) => n.id == 'aquinas-hope');
    final id = await addStarterNotebook(s, starter);
    s.notebooks.renameNotebook(id, 'My hope notebook');
    expect(await addStarterNotebook(s, starter), id);
    expect(s.notebooks.notebooks(), hasLength(1));
    s.notebooks.deleteNotebook(id);
    expect(starterNotebookMade(s, starter), isNull);
    expect(await addStarterNotebook(s, starter), isNot(id));
  });

  const phone = Size(600, 1000);
  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: bereaTheme(Brightness.light), home: home));
  }

  Future<void> pumpScaled(WidgetTester tester, Widget home, double scale) async {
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
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Notes offers one Starter notebooks row, and it opens the catalogue', (tester) async {
    await pump(tester, NotesScreen(state: s));
    await tester.pumpAndSettle();
    expect(find.text('Starter notebooks'), findsOneWidget);
    expect(find.text('${shipped().length} to add'), findsOneWidget);
    expect(
      find.text('Hope (Aquinas)'),
      findsNothing,
      reason: 'the catalogue lists them, not Notes',
    );

    await tester.tap(find.text('Starter notebooks'));
    await tester.pumpAndSettle();
    expect(find.byType(StarterCatalogueScreen), findsOneWidget);
    // An author's name, dates and era come once, over all of that author's notebooks.
    expect(find.text('Thomas Aquinas'), findsOneWidget);
    expect(find.textContaining('not one of the early Fathers'), findsOneWidget);
    expect(find.text('Hope (Aquinas)'), findsOneWidget);
    expect(find.text('Add'), findsNWidgets(shipped().length));
    expect(find.textContaining('Chosen by Berea'), findsOneWidget);
  });

  testWidgets('a row opens what is in the notebook, without adding it', (tester) async {
    await pump(tester, NotesScreen(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starter notebooks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hope (Aquinas)'));
    await tester.pumpAndSettle();
    expect(find.byType(StarterNotebookScreen), findsOneWidget);
    expect(find.textContaining('not one of the early Fathers'), findsOneWidget);
    expect(find.textContaining('Chosen by Berea'), findsOneWidget);
    expect(find.text('Add to my notebooks'), findsOneWidget);
    expect(find.textContaining('Whether hope is a virtue?'), findsOneWidget);
    expect(s.notebooks.notebooks(), isEmpty, reason: 'looking adds nothing');
  });

  testWidgets('an added starter shows once, as a notebook tagged Starter', (tester) async {
    final hope = shipped().firstWhere((n) => n.id == 'aquinas-hope');
    await tester.runAsync(() async {
      await addStarterNotebook(s, hope);
      for (var i = 0; i < 200 && s.notebooks.pending.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await pump(tester, NotesScreen(state: s));
    await tester.pumpAndSettle();
    expect(find.text('Hope (Aquinas)'), findsOneWidget, reason: 'in Notebooks, not twice');
    expect(find.text('Starter'), findsOneWidget);
    expect(find.text('${shipped().length - 1} to add'), findsOneWidget);
    expect(find.textContaining('7 readings'), findsOneWidget);

    await tester.tap(find.text('Starter notebooks'));
    await tester.pumpAndSettle();
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Add'), findsNWidgets(shipped().length - 1));
  });

  testWidgets('Add on a row adds the notebook and the row says Added', (tester) async {
    await pump(tester, StarterCatalogueScreen(state: s, starters: shipped()));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Add').first);
      for (var i = 0; i < 100 && s.notebooks.notebooks().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      for (var i = 0; i < 200 && s.notebooks.pending.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(s.notebooks.notebooks(), hasLength(1));
    expect(find.text('Added'), findsOneWidget);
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

  testWidgets('a starter notebook is an outline: author and work once, then each article', (
    tester,
  ) async {
    final nb = await addAndWait('aquinas-theological-virtues');
    await pump(tester, NotebookScreen(state: s, notebookId: nb));
    await tester.pumpAndSettle();
    expect(find.text('Faith, hope and charity: why three (Aquinas)'), findsOneWidget);
    expect(find.text('SCRIPTURE · 1'), findsOneWidget);
    expect(find.text('1 Corinthians 13:13'), findsOneWidget);
    expect(find.text('YOUR NOTES · 0'), findsOneWidget);
    expect(find.text('READINGS · 4'), findsOneWidget);
    // The author, the work and the part are said once; the articles differ only in their own words.
    expect(find.text('Thomas Aquinas'), findsOneWidget);
    expect(find.text('Summa Theologiae · Medieval'), findsOneWidget);
    expect(find.text('I-II, Q. 62'), findsOneWidget);
    for (final n in [1, 2, 3, 4]) {
      expect(find.textContaining('Art. $n'), findsOneWidget);
    }
    expect(find.textContaining('Whether there are any theological virtues?'), findsOneWidget);
    expect(find.textContaining('Summa Theologiae, I-II'), findsNothing);
    expect(find.textContaining('READING ·'), findsNothing);
    expect(find.textContaining('Thomas Aquinas · Medieval'), findsNothing);

    // The era, dates and source are one tap away, not on every row.
    expect(find.textContaining('not one of the early Fathers'), findsNothing);
    await tester.tap(find.byTooltip('About Thomas Aquinas and this text'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1225 to 1274'), findsOneWidget);
    expect(find.textContaining('not one of the early Fathers'), findsOneWidget);
    expect(find.textContaining('ccel.org'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // A row opens the reading.
    await tester.tap(find.textContaining('Whether there are any theological virtues?'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceScreen), findsOneWidget);
  });

  testWidgets('a notebook of two writers has a heading for each, and a part folds', (tester) async {
    final lp = await addAndWait('early-church-lords-prayer');
    await pump(tester, NotebookScreen(state: s, notebookId: lp));
    await tester.pumpAndSettle();
    expect(find.text('SCRIPTURE · 2'), findsOneWidget);
    expect(find.text('Tertullian'), findsOneWidget);
    expect(find.text('Cyprian of Carthage'), findsOneWidget);
    expect(find.text('chapters 1 to 9'), findsOneWidget);
    expect(find.textContaining('chapters 8 to 11'), findsOneWidget);
    expect(find.textContaining('Our Father'), findsOneWidget);

    // A work with parts folds each part; the cardinal virtues has ten articles in six parts.
    final cv = await addAndWait('aquinas-cardinal-virtues');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, NotebookScreen(state: s, notebookId: cv));
    await tester.pumpAndSettle();
    expect(find.text('I-II, Q. 61'), findsOneWidget);
    expect(find.textContaining('Art. 2'), findsOneWidget);
    await tester.tap(find.text('I-II, Q. 61'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Whether there are four cardinal virtues?'), findsNothing);
    expect(find.text('I-II, Q. 61'), findsOneWidget, reason: 'the part stays to open again');
    await tester.tap(find.text('I-II, Q. 61'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Whether there are four cardinal virtues?'), findsOneWidget);
  });

  for (final scale in [1.0, 1.75]) {
    testWidgets('a notebook outline lays out at 360 wide, text ${scale * 100}%', (tester) async {
      for (final id in ['aquinas-cardinal-virtues', 'early-church-lords-prayer']) {
        final nb = await addAndWait(id);
        await pumpScaled(tester, NotebookScreen(state: s, notebookId: nb), scale);
        expect(tester.takeException(), isNull, reason: id);
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: id);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  for (final scale in [1.0, 1.75]) {
    testWidgets('Notes and the catalogue lay out at 360 wide, text ${scale * 100}%', (
      tester,
    ) async {
      final hope = shipped().firstWhere((n) => n.id == 'aquinas-hope');
      await tester.runAsync(() async {
        await addStarterNotebook(s, hope);
        for (var i = 0; i < 200 && s.notebooks.pending.isNotEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await pumpScaled(tester, NotesScreen(state: s), scale);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await pumpScaled(tester, StarterCatalogueScreen(state: s, starters: shipped()), scale);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('adding opens the new notebook, and its reading starts with who wrote it', (
    tester,
  ) async {
    await pump(tester, NotesScreen(state: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starter notebooks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hope (Aquinas)'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Add to my notebooks'));
      // Reading happens on background isolates.
      for (var i = 0; i < 100 && s.notebooks.notebooks().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      for (var i = 0; i < 200 && s.notebooks.pending.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(find.byType(NotebookScreen), findsOneWidget);
    final notebook = s.notebooks.notebooks().single;
    final reading = s.notebooks
        .sources(notebook.id)
        .firstWhere((r) => StarterOrigin.parse(r.origin) != null);

    // A new app, so the pages opened above are gone.
    await tester.pumpWidget(const SizedBox());
    await pump(tester, SourceScreen(store: s.notebooks, source: reading));
    await tester.pumpAndSettle();
    expect(find.textContaining('Thomas Aquinas · Medieval', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Source details'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('starter-source')), findsOneWidget);
    expect(find.textContaining('Thomas Aquinas, 1225 to 1274'), findsOneWidget);
    expect(find.textContaining('not one of the early Fathers'), findsOneWidget);
    expect(find.textContaining('ccel.org'), findsWidgets);
    expect(
      find.textContaining('https://ccel.org/ccel/aquinas/summa.SS_Q17_A1.html'),
      findsOneWidget,
    );
  });

  test('the file is plain JSON a person can read', () {
    final raw = File('assets/starter_notebooks.json').readAsStringSync();
    expect(jsonDecode(raw), isA<Map<String, Object?>>());
    expect(raw, contains('Christian Classics Ethereal Library'));
  });
}
