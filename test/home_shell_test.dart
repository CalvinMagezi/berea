import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/home_shell.dart';
import 'package:berea/notebooks_screen.dart';
import 'package:berea/notes_screen.dart';
import 'package:berea/plans_screen.dart';
import 'package:berea/prayer_screen.dart';
import 'package:berea/reader_screen.dart';
import 'package:berea/search_place_button.dart';
import 'package:berea/search_screen.dart';
import 'package:berea/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bible.dart';

// Wide enough for the reader's chapter bar in the test font, which is wider than real type.
const _phone = Size(600, 900);
const _mac = Size(1280, 800);
const _shortPhoneHeight = 560.0;

/// Over the shell's breakpoint, so the sidebar shows, but leaves the places too little room for
/// two panes.
const _narrowMac = Size(900, 800);
const _places = ['Bible', 'Plans', 'Search', 'Prayer', 'Notes'];

void main() {
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  late Directory dir;
  late AppState state;
  var setUpCalls = 0;
  final launch = Stopwatch();

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('berea-shell-test');
    SharedPreferences.setMockInitialValues({});
    launch.start();
    state = await AppState.bootstrap(
      supportDir: dir,
      prefs: await SharedPreferences.getInstance(),
      onFirstSetup: () => setUpCalls++,
    );
    launch.stop();
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Future<void> pumpShell(WidgetTester tester, Size size, {TargetPlatform? platform}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light).copyWith(platform: platform),
        home: HomeShell(state: state),
      ),
    );
  }

  test('bootstrap opens the Bible and reports how long it took', () {
    // A fresh folder copies the bundled Bible, which is when the setup screen says so.
    expect(setUpCalls, 1);
    // ignore: avoid_print
    print('Bootstrap to Bible ready: ${launch.elapsedMilliseconds} ms (first launch, with copy)');
  });

  testWidgets('the Bible is on screen in the first frame', (tester) async {
    await pumpShell(tester, _phone);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byType(SearchScreen), findsNothing, reason: 'Search waits offstage');
  });

  testWidgets('the phone bar has five places, Bible first and Search raised in the middle', (
    tester,
  ) async {
    await pumpShell(tester, _phone);
    final xs = [for (final p in _places) tester.getCenter(find.text(p).last).dx];
    expect(xs, [...xs]..sort());
    expect(xs.first, lessThan(_phone.width / 5), reason: 'Bible is the first place');
    final search = tester.getRect(find.byType(SearchPlaceButton));
    final plans = tester.getRect(find.text('Plans').last);
    expect(search.top, lessThan(plans.top - searchButtonSize / 2), reason: 'Search is raised');
    expect((search.center.dx - _phone.width / 2).abs(), lessThan(1));
    expect(find.text('Practice'), findsNothing, reason: 'there is no Practice place');

    await tester.tap(find.byType(SearchPlaceButton));
    await tester.pump();
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(find.byType(ReaderScreen), findsNothing);

    await tester.tap(find.text('Bible').last);
    await tester.pump();
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.byType(SearchScreen), findsNothing);
  });

  testWidgets('the Search button on the bar opens Search with the keyboard up', (tester) async {
    await pumpShell(tester, _phone);
    expect(find.byTooltip('Search'), findsNothing, reason: 'the reader has no search icon');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
  });

  testWidgets('a verse chosen in Search opens in the Bible, and Search keeps the query', (
    tester,
  ) async {
    await pumpShell(tester, _phone);
    await tester.tap(find.byType(SearchPlaceButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Romans 8');
    await tester.pump(const Duration(milliseconds: 400));
    // The search is still running behind the tap; its progress bar never settles.
    await tester.tap(find.text('Go to Romans 8'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(state.readerBook, 45, reason: 'Romans');
    expect(state.readerChapter, 8);

    await tester.tap(find.byType(SearchPlaceButton));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Romans 8');
  });

  testWidgets('the bar hides under the keyboard', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await pumpShell(tester, _phone);
    expect(find.byType(SearchPlaceButton), findsNothing);
  });

  testWidgets('the Mac sidebar keeps the order, takes Cmd 1 to 5 and Cmd F', (
    tester,
  ) async {
    await pumpShell(tester, _mac);
    await tester.pump();
    final ys = [for (final p in _places) tester.getCenter(find.text(p).first).dy];
    expect(ys, [...ys]..sort());
    expect(tester.getSize(find.text('NOTEBOOKS')).width, greaterThan(0));

    final modifier = Platform.isMacOS ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control;
    Future<void> chord(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    await chord(LogicalKeyboardKey.digit3);
    expect(find.byType(SearchScreen), findsOneWidget, reason: 'Search is the third place');
    // Leaving Search must leave the shortcuts working: focus goes back to the shell, not the route.
    await chord(LogicalKeyboardKey.digit2);
    expect(find.byType(PlansScreen), findsOneWidget);
    await chord(LogicalKeyboardKey.digit1);
    expect(find.byType(ReaderScreen), findsOneWidget);
    await chord(LogicalKeyboardKey.keyF);
    expect(find.byType(SearchScreen), findsOneWidget, reason: 'F opens Search from anywhere');
    await chord(LogicalKeyboardKey.digit1);
    expect(find.byType(ReaderScreen), findsOneWidget);
  });

  testWidgets('Settings opens from the sidebar, from Cmd comma, and from each place', (
    tester,
  ) async {
    await pumpShell(tester, _mac);
    await tester.pump();
    final dialog = find.text('Cancel');
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final modifier = Platform.isMacOS ? LogicalKeyboardKey.meta : LogicalKeyboardKey.control;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    for (final place in ['Plans', 'Prayer', 'Notes']) {
      await tester.tap(find.text(place).first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Settings'), findsWidgets, reason: place);
      expect(find.byTooltip('Search the Bible'), findsNothing, reason: '$place has no search icon; the bar has Search');
    }
  });

  testWidgets('on a phone the Bible and Search bars have Settings, as the other places do', (
    tester,
  ) async {
    await pumpShell(tester, _phone);
    Finder settingsIn(Type place) =>
        find.descendant(of: find.byType(place), matching: find.byTooltip('Settings'));
    expect(settingsIn(ReaderScreen), findsOneWidget);
    await tester.tap(find.text('Search').first);
    await tester.pumpAndSettle();
    expect(settingsIn(SearchScreen), findsOneWidget);
    await tester.tap(settingsIn(SearchScreen));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget, reason: 'Settings opened');
  });

  testWidgets('with a sidebar the Bible and Search bars leave Settings to it', (tester) async {
    await pumpShell(tester, _mac);
    expect(
      find.descendant(of: find.byType(ReaderScreen), matching: find.byTooltip('Settings')),
      findsNothing,
    );
    expect(
      find.descendant(of: find.byType(SearchScreen), matching: find.byTooltip('Settings')),
      findsNothing,
    );
  });

  testWidgets('the sidebar reads its caption as a word, with a row sized for the pointer', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpShell(tester, _mac, platform: TargetPlatform.macOS);
    await tester.pump();
    expect(find.bySemanticsLabel('Notebooks'), findsOneWidget);
    expect(find.bySemanticsLabel('NOTEBOOKS'), findsNothing);
    final row = find.ancestor(of: find.text('Plans'), matching: find.byType(SizedBox)).first;
    expect(tester.getSize(row).height, 40, reason: 'a pointer row on a computer');
    semantics.dispose();

    await pumpShell(tester, _mac, platform: TargetPlatform.android);
    await tester.pumpAndSettle();
    final touch = find.ancestor(of: find.text('Plans'), matching: find.byType(SizedBox)).first;
    expect(tester.getSize(touch).height, 48, reason: 'a full touch target on a tablet');
  });

  testWidgets('a notebook is listed under Notes in the sidebar and opens beside it', (
    tester,
  ) async {
    final id = state.notebooks.createNotebook('Sunday sermons');
    await pumpShell(tester, _mac);
    await tester.tap(find.text('Sunday sermons'));
    await tester.pumpAndSettle();
    expect(find.byType(NotebookScreen), findsOneWidget);
    expect(find.text('NOTEBOOKS'), findsOneWidget);
    state.notebooks.deleteNotebook(id);
  });

  testWidgets('the sidebar lights the open notebook in place of Notes', (tester) async {
    final id = state.notebooks.createNotebook('Sunday sermons');
    await pumpShell(tester, _mac);
    bool lit(String label) => tester
        .widget<Semantics>(
          find
              .ancestor(
                of: find.text(label).first,
                matching: find.byWidgetPredicate(
                  (w) => w is Semantics && w.properties.selected != null,
                ),
              )
              .first,
        )
        .properties
        .selected!;

    await tester.tap(find.text('Sunday sermons'));
    await tester.pumpAndSettle();
    expect(lit('Sunday sermons'), isTrue);
    expect(lit('Notes'), isFalse);

    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    expect(lit('Notes'), isTrue);
    // Notes beside the sidebar is wide enough for its list and detail.
    expect(find.byType(ListAndDetail), findsOneWidget);
    expect(lit('Sunday sermons'), isFalse);

    // Only while Notes is in front.
    await tester.tap(find.text('Sunday sermons').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bible'));
    await tester.pumpAndSettle();
    expect(lit('Sunday sermons'), isFalse);
    state.notebooks.deleteNotebook(id);
  });

  testWidgets('Notes and Prayer show two panes only when their own room allows', (tester) async {
    final id = state.notebooks.createNotebook('Sunday sermons');
    final prayer = state.prayers.add(title: 'Courage');
    addTearDown(() {
      state.notebooks.deleteNotebook(id);
      state.prayers.delete(prayer);
    });
    for (final (size, wide) in [(_narrowMac, false), (_mac, true)]) {
      await pumpShell(tester, size);
      expect(find.text('NOTEBOOKS'), findsOneWidget);
      await tester.tap(find.text('Notes'));
      await tester.pumpAndSettle();
      expect(find.byType(ListAndDetail), wide ? findsOneWidget : findsNothing);
      await tester.tap(find.text('Sunday sermons').first);
      await tester.pumpAndSettle();
      expect(find.byType(ListAndDetail), wide ? findsOneWidget : findsNothing);
      await tester.tap(find.text('Prayer'));
      await tester.pumpAndSettle();
      expect(find.text('Prayer'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the Notes place shows the notebooks row and Recent under the bar', (tester) async {
    final id = state.notebooks.createNotebook('Romans with the youth');
    await pumpShell(tester, _phone);
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.byType(NotesScreen), findsOneWidget);
    expect(find.text('RECENT'), findsOneWidget);
    await tester.tap(find.text('Romans with the youth'));
    await tester.pumpAndSettle();
    expect(find.byType(NotebookScreen), findsOneWidget);
    // The bar stays under a notebook.
    expect(find.byType(SearchPlaceButton), findsOneWidget);
    state.notebooks.deleteNotebook(id);
  });

  testWidgets('the Prayer place is the prayer list', (tester) async {
    await pumpShell(tester, _phone);
    await tester.tap(find.text('Prayer'));
    await tester.pumpAndSettle();
    expect(find.byType(PrayerScreen), findsOneWidget);
  });

  testWidgets('today\'s card in full scrolls on a short phone instead of overflowing', (
    tester,
  ) async {
    state.todayCardFull = true;
    await pumpShell(tester, Size(_phone.width, _shortPhoneHeight));
    expect(tester.takeException(), isNull, reason: 'no overflow');
    final verses = tester.getRect(find.byType(ListView).first);
    expect(verses.height, greaterThan(_shortPhoneHeight / 5), reason: 'the chapter keeps room');
  });

  testWidgets('today\'s card on the Bible opens the Plans place', (tester) async {
    state.todayCardFull = true;
    await pumpShell(tester, _phone);
    expect(find.byType(PlansScreen), findsNothing);
    await tester.tap(find.text('Start a reading plan'));
    await tester.pumpAndSettle();
    expect(find.byType(PlansScreen), findsOneWidget);
  });

  testWidgets('reading stays quiet: the chapter footer has Previous and Next, no Ask', (
    tester,
  ) async {
    await pumpShell(tester, _phone);
    expect(find.text('Previous'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Ask'), findsNothing);
  });
}
