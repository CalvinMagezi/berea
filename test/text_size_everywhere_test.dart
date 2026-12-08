import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/appearance.dart';
import 'package:berea/home_shell.dart';
import 'package:berea/interlinear_sheet.dart';
import 'package:berea/theme.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bible.dart';

/// A small Android phone, which is what many readers hold.
const _phone = Size(360, 640);
const _places = ['Bible', 'Plans', 'Search', 'Prayer', 'Notes'];
const _largest = 1.75;

/// An app bar's title is the one text Material itself holds back (to 134%), so a long title cannot
/// push the bar's buttons off a phone.
const _appBarTitleCap = 1.34;

void main() {
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  late Directory dir;
  late AppState state;

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('berea-text-size-test');
    SharedPreferences.setMockInitialValues({'tipT14Done': true});
    state = await AppState.bootstrap(supportDir: dir, prefs: await SharedPreferences.getInstance());
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  /// The shell the way main.dart builds it: the reader's step laid over the device's own.
  Future<void> pumpShell(WidgetTester tester, {required double step, double device = 1.0}) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = device;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        builder: (context, child) => LineSpacingScope(
          spacing: defaultLineSpacing,
          child: withAppTextScale(context, step, child!),
        ),
        home: HomeShell(state: state),
      ),
    );
    await _settle(tester);
  }

  Future<void> openPlace(WidgetTester tester, String place) async {
    await tester.tap(find.text(place).last);
    await _settle(tester);
  }

  /// Every word on the page, as the scale it is drawn at: the icons, which are drawn from a font
  /// and are not words, are left out.
  Map<String, double> scalesOnPage(WidgetTester tester) {
    final scales = <String, double>{};
    for (final e in find.byType(RichText).evaluate()) {
      final w = e.widget as RichText;
      final text = w.text.toPlainText();
      if (text.trim().isEmpty || text.runes.every(_isIconGlyph)) continue;
      scales[text] = w.textScaler.scale(100) / 100;
    }
    return scales;
  }

  testWidgets('every place draws its text at the size the reader chose', (tester) async {
    await pumpShell(tester, step: _largest);
    for (final place in _places) {
      await openPlace(tester, place);
      final small = {
        for (final e in scalesOnPage(tester).entries)
          if (e.value < _appBarTitleCap - 0.01) e.key: e.value,
      };
      expect(small, isEmpty, reason: '$place has text that does not follow the text size');
    }
  });

  testWidgets('no place overflows at the largest size on a small phone', (tester) async {
    await pumpShell(tester, step: _largest);
    for (final place in _places) {
      await openPlace(tester, place);
      expect(tester.takeException(), isNull, reason: '$place overflows at ${textScaleLabel(_largest)}');
    }
  });

  testWidgets('nor when the phone already enlarges its text', (tester) async {
    await pumpShell(tester, step: _largest, device: 1.3);
    for (final place in _places) {
      await openPlace(tester, place);
      expect(tester.takeException(), isNull, reason: '$place overflows with large device text');
    }
  });

  testWidgets('the place bar grows with the text instead of clipping its labels', (tester) async {
    await pumpShell(tester, step: defaultTextScale);
    final smallLabel = tester.getSize(find.text('Notes').last).height;
    await pumpShell(tester, step: _largest);
    expect(tester.getSize(find.text('Notes').last).height, greaterThan(smallLabel));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Hebrew and Greek sheet scrolls rather than overflowing at the largest size', (
    tester,
  ) async {
    await pumpShell(tester, step: _largest, device: 1.3);
    final ref = RefParser.parse('John 3:16').single;
    showInterlinear(tester.element(find.byType(HomeShell)), state, ref);
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });
}

/// A few frames, without waiting for the animations that never end (a progress ring, a caret).
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

bool _isIconGlyph(int rune) => (rune >= 0xE000 && rune <= 0xF8FF) || rune >= 0xF0000;
