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
