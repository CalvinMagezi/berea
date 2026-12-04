import 'package:berea/app_state.dart';
import 'package:berea/appearance.dart';
import 'package:berea/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('saved choices', () {
    test('a reader who never chose sees what Berea always showed', () async {
      SharedPreferences.setMockInitialValues({});
      final s = Settings.load(await SharedPreferences.getInstance());
      expect(s.themeMode, ThemeMode.system);
      expect(s.textScale, 1.0);
    });

    test('theme and text size survive a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await const Settings(themeMode: ThemeMode.dark, textScale: 1.5).save(prefs);
      final back = Settings.load(prefs);
      expect(back.themeMode, ThemeMode.dark);
      expect(back.textScale, 1.5);
    });

    test('line spacing survives a restart, and an unpicked value falls back to the nearest step', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(Settings.load(prefs).lineSpacing, 1.0, reason: 'nobody\'s page changes until they choose');
      await const Settings(lineSpacing: 1.3).save(prefs);
      expect(Settings.load(prefs).lineSpacing, 1.3);
      expect(nearestLineSpacing(null), 1.0);
      expect(nearestLineSpacing(double.infinity), 1.0);
      expect(nearestLineSpacing(0.1), 0.9);
      expect(nearestLineSpacing(5), 1.3);
      expect(nearestLineSpacing(1.1), 1.15);
    });

    test('a value nobody could have picked falls back to the nearest step or the default', () {
      expect(nearestTextScale(null), 1.0);
      expect(nearestTextScale(double.nan), 1.0);
      expect(nearestTextScale(0.2), 1.0);
      expect(nearestTextScale(9), 1.75);
      expect(nearestTextScale(1.3), 1.3);
      expect(themeModeFromName('sepia'), ThemeMode.system);
      expect(themeModeFromName(null), ThemeMode.system);
      expect(themeModeFromName('light'), ThemeMode.light);
    });
  });

  group('text size', () {
    Future<double> scaledSixteen(
      WidgetTester tester, {
      required double device,
      required double app,
    }) async {
      late double out;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(device)),
          child: Builder(
            builder: (context) => withAppTextScale(
              context,
              app,
              Builder(
                builder: (inner) {
                  out = MediaQuery.textScalerOf(inner).scale(16);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      return out;
    }

    testWidgets('the default step leaves the device setting alone', (tester) async {
      expect(await scaledSixteen(tester, device: 1.2, app: 1.0), closeTo(19.2, 0.001));
    });

    testWidgets('a step multiplies the device setting rather than replacing it', (tester) async {
      expect(await scaledSixteen(tester, device: 1.0, app: 1.5), closeTo(24, 0.001));
      expect(await scaledSixteen(tester, device: 1.2, app: 1.5), closeTo(28.8, 0.001));
    });
  });

  group('line spacing', () {
    double heightOf(WidgetTester tester) => tester.widget<RichText>(
      find.descendant(of: find.byKey(const Key('probe')), matching: find.byType(RichText)),
    ).text.style!.height!;

    Future<void> pump(WidgetTester tester, {double? spacing}) async {
      Widget probe() => Builder(
        builder: (context) => Text('verse', key: const Key('probe'), style: scriptureStyle(context)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: bereaTheme(Brightness.light),
          home: spacing == null ? probe() : LineSpacingScope(spacing: spacing, child: probe()),
        ),
      );
    }

    testWidgets('Scripture keeps its 1.5 until the reader chooses', (tester) async {
      await pump(tester);
      expect(heightOf(tester), closeTo(1.5, 0.001));
      await pump(tester, spacing: 1.0);
      expect(heightOf(tester), closeTo(1.5, 0.001));
    });

    testWidgets('a step multiplies the line height and reaches the text at once', (tester) async {
      await pump(tester, spacing: 1.3);
      expect(heightOf(tester), closeTo(1.95, 0.001));
      await pump(tester, spacing: 0.9);
      expect(heightOf(tester), closeTo(1.35, 0.001));
    });
  });

  group('the Settings section', () {
    Future<void> show(
      WidgetTester tester, {
      required void Function(ThemeMode) onTheme,
      required void Function(double) onScale,
      void Function(double)? onSpacing,
      ThemeMode mode = ThemeMode.system,
      double scale = 1.0,
      double spacing = 1.0,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Scaffold(
          body: AppearanceSection(
            themeMode: mode,
            textScale: scale,
            lineSpacing: spacing,
            onThemeMode: onTheme,
            onTextScale: onScale,
            onLineSpacing: onSpacing ?? (_) {},
          ),
        ),
      ),
    );

    testWidgets('choosing Dark reports Dark', (tester) async {
      ThemeMode? chosen;
      await show(tester, onTheme: (m) => chosen = m, onScale: (_) {});
      await tester.tap(find.text('Dark'));
      expect(chosen, ThemeMode.dark);
    });

    testWidgets('the slider steps through the sizes and says each one in words', (tester) async {
      final semantics = tester.ensureSemantics();
      double? chosen;
      await show(tester, onTheme: (_) {}, onScale: (s) => chosen = s);
      expect(find.text('100%'), findsOneWidget);
      final slider = find.byType(Slider).first;
      expect(find.semantics.byValue('Text size 100%'), findsOneWidget);
      semantics.dispose();

      // Right end of the track is the largest step; the left is the smallest.
      final box = tester.getRect(slider);
      await tester.tapAt(Offset(box.right - 4, box.center.dy));
      expect(chosen, textScaleSteps.last);

      await show(tester, onTheme: (_) {}, onScale: (s) => chosen = s, scale: 1.5);
      await tester.tapAt(Offset(box.left + 4, box.center.dy));
      expect(chosen, textScaleSteps.first);
    });

    testWidgets('the line spacing slider steps through its words', (tester) async {
      double? chosen;
      await show(tester, onTheme: (_) {}, onScale: (_) {}, onSpacing: (s) => chosen = s);
      expect(find.text('Standard'), findsOneWidget);
      final box = tester.getRect(find.byType(Slider).last);
      await tester.tapAt(Offset(box.right - 4, box.center.dy));
      expect(chosen, lineSpacingSteps.last);
      await tester.tapAt(Offset(box.left + 4, box.center.dy));
      expect(chosen, lineSpacingSteps.first);

      await show(tester, onTheme: (_) {}, onScale: (_) {}, spacing: 1.3);
      expect(find.text('Airy'), findsOneWidget);
      await show(tester, onTheme: (_) {}, onScale: (_) {}, spacing: 0.9);
      expect(find.text('Tight'), findsOneWidget);
    });

    testWidgets('it shows the saved size and a verse to judge it by', (tester) async {
      await show(tester, onTheme: (_) {}, onScale: (_) {}, scale: 1.3);
      expect(find.text('130%'), findsOneWidget);
      expect(find.textContaining('The Lord is my shepherd'), findsOneWidget);
    });
  });
}
