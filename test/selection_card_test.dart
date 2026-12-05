import 'package:berea/selection_bar.dart';
import 'package:berea/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The selection bar needs no Bible, so these run wherever the tests run.
void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    required bool wide,
    bool teachWordPress = false,
    Size size = const Size(360, 800),
  }) async {
    final opened = <String>[];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: bereaTheme(Brightness.light),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SelectionBar(
              label: 'John 3:16',
              count: 1,
              wide: wide,
              teachWordPress: teachWordPress,
              onHighlight: () {},
              onNote: () {},
              onPray: () {},
              onWords: () => opened.add('Words'),
              onCommentary: () => opened.add('Commentary'),
              onExplain: () => opened.add('Explain'),
              onThisVerse: () {},
              onStudyPage: () {},
              onCopy: () {},
              onShare: (_) {},
              onClear: () {},
            ),
          ),
        ),
      ),
    );
    return opened;
  }

  Finder label(String text) => find.widgetWithText(FilledButton, text);

  testWidgets(
    'a phone card puts Words, Commentary and Explain in reach, not under More',
    (tester) async {
      final opened = await pump(tester, wide: false);
      for (final name in ['Words', 'Commentary', 'Explain']) {
        final size = tester.getSize(label(name));
        expect(size.height >= 48, isTrue, reason: '$name is a 48 px target');
      }
      await tester.tap(label('Words'));
      await tester.tap(label('Commentary'));
      await tester.tap(label('Explain'));
      expect(opened, ['Words', 'Commentary', 'Explain']);

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      for (final m in ['This verse', 'Study page', 'Copy', 'Share']) {
        expect(find.text(m), findsOneWidget, reason: m);
      }
      expect(
        find.text('Words'),
        findsOneWidget,
        reason: 'only the button, not a menu row',
      );
      expect(find.text('Commentary'), findsOneWidget);
      expect(find.text('Explain'), findsOneWidget);
    },
  );

  testWidgets('the phone card fits the narrowest phones without overflow', (
    tester,
  ) async {
    await pump(
      tester,
      wide: false,
      teachWordPress: true,
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card teaches press and hold until the reader has done it', (
    tester,
  ) async {
    await pump(tester, wide: false, teachWordPress: true);
    expect(find.text(wordPressHint), findsOneWidget);
    await pump(tester, wide: false);
    expect(find.text(wordPressHint), findsNothing);
  });

  testWidgets('a wide toolbar keeps Words and Commentary as toolbar actions', (
    tester,
  ) async {
    await pump(tester, wide: true, size: const Size(1280, 800));
    expect(find.byType(FilledButton), findsNothing);
    expect(find.bySemanticsLabel('Words'), findsOneWidget);
    expect(find.bySemanticsLabel('Commentary'), findsOneWidget);
    expect(find.bySemanticsLabel('Explain'), findsOneWidget);
    expect(find.text(wordPressHint), findsNothing);
  });
}
