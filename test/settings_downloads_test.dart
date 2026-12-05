import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/data_guard.dart';
import 'package:berea/settings_sheet.dart';
import 'package:berea/theme.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

void main() {
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('berea-settings-downloads'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AppState> open(WidgetTester tester, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    return (await tester.runAsync(() async {
      final p = await SharedPreferences.getInstance();
      return AppState.bootstrap(
        supportDir: dir,
        prefs: p,
        dataGuard: DataGuard(
          p,
          check: () async => const [ConnectivityResult.mobile],
          changes: () => const Stream.empty(),
          guarding: true,
        ),
      );
    }))!;
  }

  Future<void> openSettings(WidgetTester tester, AppState s, {TargetPlatform? platform}) async {
    tester.view.physicalSize = const Size(700, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light).copyWith(platform: platform),
        home: Builder(
          builder: (context) => Scaffold(body: SettingsButton(state: s)),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
  }

  testWidgets('on a phone Settings has the Wi-Fi only switch, and it is kept', (tester) async {
    final s = await open(tester, {});
    await openSettings(tester, s, platform: TargetPlatform.android);

    final tile = find.widgetWithText(SwitchListTile, 'Download only on Wi-Fi');
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).last);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(s.dataGuard.wifiOnly, isTrue);
    expect(s.prefs.getBool('downloadWifiOnly'), isTrue);
  });

  testWidgets('a computer has no Wi-Fi switch, since it has no bundle to spare', (tester) async {
    final s = await open(tester, {});
    await openSettings(tester, s, platform: TargetPlatform.macOS);
    expect(find.text('Download only on Wi-Fi'), findsNothing);
  });

  testWidgets('the lexicon, topics and definitions say their size on the button', (tester) async {
    final s = await open(tester, {});
    await openSettings(tester, s, platform: TargetPlatform.android);
    for (final label in [
      'Download, $lexiconSize',
      'Download, $topicsSize',
      'Download, $middleLiddellSize',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('topics from before the verse index offer an update', (
    tester,
  ) async {
    final s = await open(tester, {});
    final pack = sqlite3.open(s.topicsPackPath)
      ..execute('CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT)')
      ..execute(
        'CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord))',
      );
    s.db.attachTopics(s.topicsPackPath);
    await openSettings(tester, s, platform: TargetPlatform.android);
    final update = find.text('Update, $topicsSize');
    await tester.scrollUntilVisible(update, 200, scrollable: find.byType(Scrollable).last);
    expect(update, findsOneWidget);
    expect(find.text('Download, $topicsSize'), findsNothing);
    expect(find.textContaining('Installed, from before topics could be found by verse'), findsOneWidget);
    pack.dispose();
  });

  testWidgets('a lexicon download on mobile data asks first, and waiting shows on its button', (
    tester,
  ) async {
    final s = await open(tester, {});
    await openSettings(tester, s, platform: TargetPlatform.android);
    final button = find.text('Download, $lexiconSize');
    await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).last);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Use mobile data?'), findsOneWidget);
    expect(find.textContaining('The full Greek lexicon is about 9 MB'), findsOneWidget);

    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for Wi-Fi. Cancel'), findsOneWidget);
    expect(s.db.hasFullLexicon, isFalse);

    await tester.tap(find.text('Waiting for Wi-Fi. Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Download, $lexiconSize'), findsOneWidget);
    expect(s.dataGuard.isWaiting('lexicon'), isFalse);
  });

  testWidgets('first steps can be brought back from Settings once hidden', (tester) async {
    final s = await open(tester, {'readerBook': 43});
    expect(s.firstStepsOn, isFalse);
    await openSettings(tester, s);

    final button = find.text('Show first steps in the Bible');
    await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(s.firstStepsOn, isTrue);
    expect(find.text('First steps are back above the chapter.'), findsOneWidget);
  });
}
