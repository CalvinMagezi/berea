import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/commentary_packs.dart';
import 'package:berea/data_guard.dart';
import 'package:berea/first_run_card.dart';
import 'package:berea/theme.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

/// A pack declaring [id] with one John 1:1 comment.
String _pack(Directory dir, String id) {
  final path = '${dir.path}/$id-source.sqlite';
  final db = sqlite3.open(path)..execute(commentaryPackSchema);
  db.execute("INSERT INTO meta VALUES ('format', ?), ('pack', ?)", [commentaryPackFormat, id]);
  final m = commentaryModuleById('MHCC')!;
  db.execute('INSERT INTO modules VALUES (?, ?, ?, ?, ?, 0)', [
    m.id,
    m.title,
    m.author,
    m.licence,
    m.source,
  ]);
  db.execute(
    'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) '
    "VALUES ('MHCC', 43, 1, 1, 1, 'The Word was God.')",
  );
  db.dispose();
  return path;
}

void main() {
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();

  late Directory dir;
  setUp(() {
    verifyCommentaryPacks = false;
    dir = Directory.systemTemp.createTempSync('berea-first-steps');
  });
  tearDown(() {
    verifyCommentaryPacks = true;
    dir.deleteSync(recursive: true);
  });

  /// A state whose guard reads [connection], so no test touches the network.
  Future<AppState> open(
    Map<String, Object> prefs, {
    ConnectivityResult connection = ConnectivityResult.wifi,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    return AppState.bootstrap(
      supportDir: dir,
      prefs: p,
      dataGuard: DataGuard(
        p,
        check: () async => [connection],
        changes: () => const Stream.empty(),
        guarding: true,
      ),
    );
  }

  /// [open] on real time: the Bible is copied and read with real file reads, which a test's fake
  /// clock would never complete.
  Future<AppState> openIn(
    WidgetTester tester,
    Map<String, Object> prefs, {
    ConnectivityResult connection = ConnectivityResult.wifi,
  }) async => (await tester.runAsync(() => open(prefs, connection: connection)))!;

  Future<void> pump(WidgetTester tester, AppState s) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Scaffold(body: SingleChildScrollView(child: FirstStepsCard(state: s))),
      ),
    );
  }

  test('a new install gets the first steps; a reader who updated does not', () async {
    final fresh = await open({});
    expect(fresh.firstStepsOn, isTrue);
    expect(fresh.wordStudyTried, isFalse);

    final updated = await open({'readerBook': 43, 'readerChapter': 3});
    expect(updated.firstStepsOn, isFalse);

    // Opening again does not bring back what the reader hid.
    await fresh.setFirstSteps(false);
    final again = await open({'firstStepsOn': false, 'readerBook': 43});
    expect(again.firstStepsOn, isFalse);
  });

  testWidgets('the card offers its steps, and costs no data until the reader asks', (
    tester,
  ) async {
    final s = await openIn(tester, {});
    await pump(tester, s);

    expect(find.text('First steps'), findsOneWidget);
    expect(find.text('See the Hebrew or Greek behind a word'), findsOneWidget);
    expect(find.text('Try it on John 1:1'), findsOneWidget);
    expect(find.text('Read what others wrote on a verse'), findsOneWidget);
    expect(find.text('Download Core commentaries'), findsOneWidget);
    expect(find.textContaining('19 MB'), findsOneWidget);
    expect(s.commentary.progress, isEmpty);
  });

  testWidgets('the word step opens the verse and is ticked off', (tester) async {
    final s = await openIn(tester, {});
    await pump(tester, s);

    await tester.tap(find.text('Try it on John 1:1'));
    await tester.pumpAndSettle();

    expect(s.wordStudyTried, isTrue);
    expect(find.text('Greek'), findsWidgets, reason: 'the sheet for John 1:1 is open');
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('the commentary step on mobile data shows the size and spends none on Cancel', (
    tester,
  ) async {
    final s = await openIn(tester, {}, connection: ConnectivityResult.mobile);
    await pump(tester, s);

    await tester.tap(find.text('Download Core commentaries'));
    await tester.pumpAndSettle();
    expect(find.text('Use mobile data?'), findsOneWidget);
    expect(find.textContaining('Core commentaries is 19 MB'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.commentary.progress, isEmpty);
    expect(find.text('Download Core commentaries'), findsOneWidget);
  });

  testWidgets('waiting for Wi-Fi shows on the card and can be cancelled', (tester) async {
    final s = await openIn(tester, {'downloadWifiOnly': true}, connection: ConnectivityResult.mobile);
    await pump(tester, s);

    await tester.tap(find.text('Download Core commentaries'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Waiting for Wi-Fi. Cancel'), findsOneWidget);
    expect(find.textContaining('will download when this phone is on Wi-Fi'), findsOneWidget);

    await tester.tap(find.text('Waiting for Wi-Fi. Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Download Core commentaries'), findsOneWidget);
  });

  testWidgets('with a commentary installed the step is done and opens the verse', (tester) async {
    final s = await openIn(tester, {});
    await tester.runAsync(() => s.commentary.installFromFile(_pack(dir, 'core')));
    await pump(tester, s);

    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.text('Download Core commentaries'), findsNothing);
    await tester.tap(find.text('Open commentary on John 1:1'));
    await tester.pumpAndSettle();
    expect(find.text('The Word was God.'), findsOneWidget);
    s.commentary.library.closeAll();
  });

  testWidgets('hiding the card removes it, and Settings can bring it back', (tester) async {
    final s = await openIn(tester, {});
    await pump(tester, s);

    await tester.tap(find.byTooltip('Hide first steps'));
    await tester.pumpAndSettle();
    expect(find.text('First steps'), findsNothing);
    expect(s.firstStepsOn, isFalse);

    await s.setFirstSteps(true);
    await tester.pumpAndSettle();
    expect(find.text('First steps'), findsOneWidget);
  });

  testWidgets('the topics step shows its size, asks on mobile data, and spends none on Cancel', (
    tester,
  ) async {
    final s = await openIn(tester, {}, connection: ConnectivityResult.mobile);
    await pump(tester, s);

    expect(find.text('See which topics cite a verse'), findsOneWidget);
    expect(find.textContaining('Downloaded once, $topicsSize'), findsOneWidget);
    await tester.tap(find.text('Download the topics'));
    await tester.pumpAndSettle();
    expect(find.text('Use mobile data?'), findsOneWidget);
    expect(find.textContaining("Nave's and Torrey's topics is $topicsSize"), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(s.topicsInstalling, isFalse);
    expect(s.db.hasTopics, isFalse);
    expect(find.text('Download the topics'), findsOneWidget);
  });

  testWidgets('the topics step waits for Wi-Fi when the reader asked it to, and can be cancelled', (
    tester,
  ) async {
    final s = await openIn(tester, {'downloadWifiOnly': true}, connection: ConnectivityResult.mobile);
    await pump(tester, s);

    await tester.tap(find.text('Download the topics'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(s.dataGuard.isWaiting('topics'), isTrue);
    expect(find.text('Waiting for Wi-Fi. Cancel'), findsOneWidget);

    await tester.tap(find.text('Waiting for Wi-Fi. Cancel'));
    await tester.pumpAndSettle();
    expect(s.dataGuard.isWaiting('topics'), isFalse);
    expect(find.text('Download the topics'), findsOneWidget);
  });

  testWidgets('with the topics installed the step is done and says what to search', (tester) async {
    final s = await openIn(tester, {});
    sqlite3.open(s.topicsPackPath)
      ..execute('CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT)')
      ..execute(
        'CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord))',
      )
      ..execute(
        'CREATE TABLE topic_chapters(book INTEGER, chapter INTEGER, topics BLOB, PRIMARY KEY(book, chapter)) WITHOUT ROWID',
      )
      ..execute('CREATE TABLE topic_related(topic_id INTEGER PRIMARY KEY, related BLOB)')
      ..dispose();
    s.db.attachTopics(s.topicsPackPath);
    await pump(tester, s);

    expect(find.text('Download the topics'), findsNothing);
    expect(find.textContaining('Search a verse, such as John 1:1'), findsOneWidget);
    expect(find.text('Open Search'), findsOneWidget);
  });
}
