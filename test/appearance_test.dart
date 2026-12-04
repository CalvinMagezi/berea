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

  group('the Settings section', () {
    Future<void> show(
      WidgetTester tester, {
      required void Function(ThemeMode) onTheme,
      required void Function(double) onScale,
      ThemeMode mode = ThemeMode.system,
      double scale = 1.0,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Scaffold(
          body: AppearanceSection(
            themeMode: mode,
            textScale: scale,
            onThemeMode: onTheme,
            onTextScale: onScale,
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
      final slider = find.byType(Slider);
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

    testWidgets('it shows the saved size and a verse to judge it by', (tester) async {
      await show(tester, onTheme: (_) {}, onScale: (_) {}, scale: 1.3);
      expect(find.text('130%'), findsOneWidget);
      expect(find.textContaining('The Lord is my shepherd'), findsOneWidget);
    });
  });
}
