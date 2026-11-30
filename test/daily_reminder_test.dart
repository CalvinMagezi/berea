import 'dart:async';
import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/daily_practices.dart';
import 'package:berea/daily_reminder.dart';
import 'package:berea/reminder_settings.dart';
import 'package:berea/theme.dart';
import 'package:berea/today_card.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bible.dart';

class FakePlatform implements ReminderPlatform {
  var granted = true;
  var slowAllowed = false;
  final release = Completer<void>();
  var failToSchedule = false;
  var enabled = true;
  var asked = 0;
  var opened = 0;
  var canOpen = true;
  List<ReminderMessage> scheduled = [];

  @override
  bool get canOpenSystemSettings => canOpen;

  @override
  Future<void> openSystemSettings() async => opened++;

  @override
  Future<bool> allowed() async {
    if (slowAllowed) await release.future;
    return enabled;
  }

  @override
  Future<bool> requestPermission() async {
    asked++;
    enabled = granted;
    return granted;
  }

  @override
  Future<void> replaceAll(List<ReminderMessage> messages) async {
    if (failToSchedule) throw StateError('no such time zone');
    scheduled = messages;
  }
}

Ref _verse(DateTime day) => Ref(bookById(23), 41, 1 + day.day % 10);

// A name no verse of the day contains; 'Sam' is inside 'Samuel'.
const _readerName = 'Wanjiru';

/// A reading plan started today: a notification needs a reading to show.
Map<String, Object> _running() => {
  'activePlan': 'nt-90',
  'activePlanStart': DateTime.now().toIso8601String(),
};

void main() {
  final verseText = {for (var v = 1; v <= 10; v++) 'Isaiah 41:$v': 'Verse text $v.'};

  List<ReminderMessage> build(DateTime now, ReminderSettings s, {bool plan = true}) =>
      buildReminders(
        now: now,
        settings: s,
        verseOn: (d) => plan ? _verse(d) : null,
        textOf: (v) => verseText[v.label] ?? '',
      );

  group('building the notifications', () {
    final morning = DateTime(2026, 10, 29, 5);

    test('off schedules nothing', () {
      expect(build(morning, const ReminderSettings()), isEmpty);
    });

    test('fourteen days from today at the chosen time, each with its own verse', () {
      final out = build(morning, const ReminderSettings(on: true));
      expect(out.length, reminderDaysAhead);
      expect(out.first.when, DateTime(2026, 10, 29, 6, 30));
      expect(out[1].when, DateTime(2026, 10, 30, 6, 30));
      expect(out.first.title, 'Isaiah 41:10');
      expect(out.first.body, 'Verse text 10.');
      expect(out[1].body, 'Verse text 1.');
      expect({for (final m in out) m.id}.length, reminderDaysAhead);
    });

    test('every day is built from its clock time, never from midnight plus minutes', () {
      final asked = <(int, int, int, int, int)>[];
      final out = buildReminders(
        now: morning,
        settings: const ReminderSettings(on: true),
        verseOn: _verse,
        textOf: (v) => '',
        clockTime: (y, m, d, h, min) {
          asked.add((y, m, d, h, min));
          return DateTime(y, m, d, h, min);
        },
      );
      expect(out.length, reminderDaysAhead);
      expect(asked.every((t) => t.$4 == 6 && t.$5 == 30), isTrue);
      expect(asked.first, (2026, 10, 29, 6, 30));
    });

    test('a time already past today starts tomorrow', () {
      final out = build(DateTime(2026, 10, 29, 9), const ReminderSettings(on: true));
      expect(out.first.when, DateTime(2026, 10, 30, 6, 30));
      expect(out.length, reminderDaysAhead);
    });

    test('the same day has the same id, so a new schedule replaces the old', () {
      final a = build(morning, const ReminderSettings(on: true));
      final b = build(DateTime(2026, 10, 29, 5, 30), const ReminderSettings(on: true));
      expect(b.first.id, a.first.id);
    });

    test('reference only keeps the words off the lock screen', () {
      final out = build(morning, const ReminderSettings(on: true, referenceOnly: true));
      expect(out.first.title, 'Verse of the day');
      expect(out.first.body, 'Isaiah 41:10');
    });

    test('with no plan there is no reading, so nothing is scheduled', () {
      expect(build(morning, const ReminderSettings(on: true), plan: false), isEmpty);
    });

    test('times read as a clock does', () {
      expect(reminderTimeLabel(390), '6:30');
      expect(reminderTimeLabel(480), '8:00');
      expect(reminderTimeLabel(5), '0:05');
    });
  });

  final why = needsBibleText;
  if (why != null) {
    test('the settings tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  final dirs = <Directory>[];
  tearDownAll(() {
    for (final d in dirs) {
      d.deleteSync(recursive: true);
    }
  });

  Future<AppState> open({Map<String, Object> prefs = const {}, FakePlatform? platform}) async {
    final dir = Directory.systemTemp.createTempSync('berea-reminder');
    dirs.add(dir);
    SharedPreferences.setMockInitialValues({...prefs});
    final s = await AppState.bootstrap(
      supportDir: dir,
      prefs: await SharedPreferences.getInstance(),
    );
    // The small Bible CI builds has no verse of the day list; give it one of 366 distinct verses.
    final has = s.db.db.select(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'daily_verses'",
    );
    if (has.isEmpty) {
      s.db.db.execute(
        'CREATE TABLE daily_verses(day INTEGER PRIMARY KEY, book INTEGER, chapter INTEGER, verse INTEGER)',
      );
      for (var day = 1; day <= 366; day++) {
        s.db.db.execute('INSERT INTO daily_verses VALUES(?, 43, ?, ?)', [
          day,
          1 + day ~/ 30,
          1 + day % 30,
        ]);
      }
    }
    s.reminderPlatform = platform;
    return s;
  }

  group('the daily practices share the schedule', () {
    test('turning one on schedules it alone, with its own ids', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      expect(await s.turnOnPracticeReminder(Practice.reflection, 21 * 60), isTrue);
      expect(s.practiceReminder(Practice.reflection).on, isTrue);
      expect(s.practiceReminder(Practice.reflection).minutes, 21 * 60);
      expect(s.practiceReminder(Practice.building).on, isFalse);
      expect(p.scheduled.length, reminderDaysAhead);
      expect(p.scheduled.every((m) => m.title == 'Daily reflection'), isTrue);
    });

    test('asking is refused: nothing is saved or scheduled', () async {
      final p = FakePlatform()..granted = false;
      final s = await open(platform: p);
      expect(await s.turnOnPracticeReminder(Practice.building, 420), isFalse);
      expect(s.practiceReminder(Practice.building).on, isFalse);
      expect(p.scheduled, isEmpty);
    });

    test('both practices and the reading are scheduled together, none replacing another', () async {
      final p = FakePlatform();
      final s = await open(platform: p, prefs: _running());
      await s.turnOnReminder(390, referenceOnly: false);
      await s.turnOnPracticeReminder(Practice.building, 420);
      await s.turnOnPracticeReminder(Practice.reflection, 21 * 60);
      expect(p.scheduled.length, reminderDaysAhead * 3);
      final ids = p.scheduled.map((m) => m.id);
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('turning one off leaves the others', () async {
      final p = FakePlatform();
      final s = await open(platform: p, prefs: _running());
      await s.turnOnReminder(390, referenceOnly: false);
      await s.turnOnPracticeReminder(Practice.reflection, 21 * 60);
      await s.turnOffPracticeReminder(Practice.reflection);
      expect(s.practiceReminder(Practice.reflection).on, isFalse);
      expect(p.scheduled.length, reminderDaysAhead);
      expect(p.scheduled.any((m) => m.title == 'Daily reflection'), isFalse);
    });

    test('turning off the reading leaves a practice', () async {
      final p = FakePlatform();
      final s = await open(platform: p, prefs: _running());
      await s.turnOnReminder(390, referenceOnly: false);
      await s.turnOnPracticeReminder(Practice.building, 420);
      await s.turnOffReminder();
      expect(p.scheduled.length, reminderDaysAhead);
      expect(p.scheduled.every((m) => m.title == 'Daily inner building'), isTrue);
    });

    test('turning off the last one clears everything', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnPracticeReminder(Practice.building, 420);
      await s.turnOffPracticeReminder(Practice.building);
      expect(p.scheduled, isEmpty);
    });

    test('opening Berea again keeps a practice going', () async {
      final p = FakePlatform();
      final s = await open(
        prefs: {'reflectionReminderOn': true, 'reflectionReminderMinutes': 1260},
        platform: p,
      );
      await s.syncReminder();
      expect(p.scheduled.length, reminderDaysAhead);
    });

    test('with nothing on, opening Berea does not touch the platform', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      p.scheduled = [ReminderMessage(1, DateTime(2030), 'x', 'y')];
      await s.syncReminder();
      expect(p.scheduled, hasLength(1));
    });
  });

  group('turning it on and off', () {
    test('asking is refused: nothing is saved or scheduled', () async {
      final p = FakePlatform()..granted = false;
      final s = await open(platform: p);
      expect(await s.turnOnReminder(390, referenceOnly: false), isFalse);
      expect(s.reminder.on, isFalse);
      expect(p.scheduled, isEmpty);
    });

    test('allowed: it is saved and the next days are scheduled', () async {
      final p = FakePlatform();
      final s = await open(platform: p, prefs: _running());
      expect(await s.turnOnReminder(420, referenceOnly: true), isTrue);
      expect(s.reminder.on, isTrue);
      expect(s.reminder.minutes, 420);
      expect(s.reminder.referenceOnly, isTrue);
      expect(p.scheduled.length, reminderDaysAhead);
      expect(p.scheduled.first.when.hour, 7);
    });

    test('turning it off drops everything scheduled', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnReminder(390, referenceOnly: false);
      await s.turnOffReminder();
      expect(s.reminder.on, isFalse);
      expect(p.scheduled, isEmpty);
    });

    test('opening Berea again keeps the schedule going', () async {
      final p = FakePlatform();
      final s = await open(
        prefs: {'reminderOn': true, 'reminderMinutes': 390, ..._running()},
        platform: p,
      );
      await s.syncReminder();
      expect(p.scheduled.length, reminderDaysAhead);
    });

    test('notifications turned off in the system drop the schedule', () async {
      final p = FakePlatform()..enabled = false;
      final s = await open(prefs: {'reminderOn': true}, platform: p);
      p.scheduled = [ReminderMessage(1, DateTime(2030), 'x', 'y')];
      await s.syncReminder();
      expect(p.scheduled, isEmpty);
    });

    test('without a platform nothing happens and nothing is saved', () async {
      final s = await open();
      expect(await s.turnOnReminder(390, referenceOnly: false), isFalse);
      await s.syncReminder();
      expect(s.reminder.on, isFalse);
    });

    test('a failure while scheduling leaves it off and says so', () async {
      final p = FakePlatform()..failToSchedule = true;
      final s = await open(platform: p);
      expect(await s.turnOnReminder(390, referenceOnly: false), isFalse);
      expect(s.reminder.on, isFalse);
      await s.syncReminder();
    });

    test('a failed change keeps the earlier time and the schedule that was on', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnReminder(390, referenceOnly: false);
      final before = p.scheduled;
      p.failToSchedule = true;
      expect(await s.turnOnReminder(420, referenceOnly: true), isFalse);
      expect(s.reminder.on, isTrue);
      expect(s.reminder.minutes, 390);
      expect(s.reminder.referenceOnly, isFalse);
      expect(p.scheduled, same(before));
    });

    test('Turn off that fails to cancel still reads off', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnReminder(390, referenceOnly: false);
      p.failToSchedule = true;
      await s.turnOffReminder();
      expect(s.reminder.on, isFalse);
    });

    test('a sync that began before Turn off cannot schedule again after it', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnReminder(390, referenceOnly: false);
      p.slowAllowed = true;
      final sync = s.syncReminder();
      final off = s.turnOffReminder();
      p.release.complete();
      await Future.wait([sync, off]);
      expect(s.reminder.on, isFalse);
      expect(p.scheduled, isEmpty);
    });

    test('a notification is the verse of the day, never a prayer', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      s.prayers.add(
        title: "$_readerName's surgery on Friday",
        forWhom: _readerName,
        note: 'sick and afraid',
      );
      await s.turnOnReminder(390, referenceOnly: false);
      expect(p.scheduled.length, reminderDaysAhead);
      expect(p.scheduled.first.title, matches(RegExp(r'^John \d+:\d+$')));
      expect(
        {for (final m in p.scheduled) m.title}.length,
        reminderDaysAhead,
        reason: 'a new verse daily',
      );
      for (final m in p.scheduled) {
        expect(m.body, isNot(contains('Pray')));
        expect(m.title + m.body, isNot(contains(_readerName)));
        expect(m.body, isNot(contains('surgery')));
      }
    });

    test('with no plan running, the verse of the day is still scheduled', () async {
      final p = FakePlatform();
      final s = await open(platform: p);
      await s.turnOnReminder(390, referenceOnly: false);
      expect(p.scheduled.length, reminderDaysAhead);
    });
  });

  group('when the system will not let Berea notify', () {
    test('a reminder that is on is known to be blocked, and unblocked once allowed', () async {
      final p = FakePlatform();
      final s = await open(prefs: {'reminderOn': true}, platform: p);
      await s.syncReminder();
      expect(s.remindersBlocked, isFalse);
      expect(p.scheduled.length, reminderDaysAhead);

      p.enabled = false;
      await s.syncReminder();
      expect(s.remindersBlocked, isTrue);
      expect(p.scheduled, isEmpty);

      p.enabled = true;
      await s.syncReminder();
      expect(s.remindersBlocked, isFalse);
      expect(p.scheduled.length, reminderDaysAhead);
    });

    test('a daily practice that is on is blocked the same way', () async {
      final p = FakePlatform()..enabled = false;
      final s = await open(
        prefs: {'reflectionReminderOn': true, 'reflectionReminderMinutes': 1260},
        platform: p,
      );
      await s.syncReminder();
      expect(s.remindersBlocked, isTrue);
    });

    test('with nothing on there is nothing to be blocked', () async {
      final p = FakePlatform()..enabled = false;
      final s = await open(platform: p);
      await s.syncReminder();
      expect(s.remindersBlocked, isFalse);
    });

    test('turning the last reminder off clears the notice', () async {
      final p = FakePlatform();
      final s = await open(prefs: {'reminderOn': true}, platform: p);
      p.enabled = false;
      await s.syncReminder();
      expect(s.remindersBlocked, isTrue);
      await s.turnOffReminder();
      expect(s.remindersBlocked, isFalse);
    });

    test('listeners hear when it changes, and only when it does', () async {
      final p = FakePlatform();
      final s = await open(prefs: {'reminderOn': true}, platform: p);
      var heard = 0;
      s.addListener(() => heard++);
      p.enabled = false;
      await s.syncReminder();
      await s.syncReminder();
      expect(heard, 1);
    });
  });

  group('the settings section', () {
    Future<void> pump(WidgetTester tester, AppState s, List<String> said) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: bereaTheme(Brightness.light),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: s,
              builder: (_, _) => ReminderSettingsSection(state: s, onMessage: said.add),
            ),
          ),
        ),
      );
    }

    testWidgets('hidden where notifications cannot be scheduled', (tester) async {
      final s = (await tester.runAsync(open))!;
      await pump(tester, s, []);
      expect(find.text('Daily prayer'), findsNothing);
    });

    testWidgets('the switch opens the sheet, and Turn on schedules', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pump(tester, s, []);
      expect(find.text('Daily prayer'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Your device will ask to allow notifications from Berea.'), findsOneWidget);
      await tester.tap(find.text('7:00'));
      await tester.tap(find.text('Reference only'));
      await tester.pump();
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(p.asked, 1);
      expect(s.reminder.on, isTrue);
      expect(s.reminder.minutes, 420);
      expect(find.text('At 7:00'), findsOneWidget);
      expect(find.text('The reference only on the lock screen'), findsOneWidget);
    });

    testWidgets('a refusal says how to allow notifications and changes nothing', (tester) async {
      final said = <String>[];
      final p = FakePlatform()..granted = false;
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pump(tester, s, said);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(said, [deniedMessage]);
      expect(s.reminder.on, isFalse);
    });

    testWidgets('Change moves the time', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(
        () => open(prefs: {'reminderOn': true, 'reminderMinutes': 390, ..._running()}, platform: p),
      ))!;
      await pump(tester, s, []);
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('8:00'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(s.reminder.minutes, 480);
      expect(p.scheduled.first.when.hour, 8);
    });

    testWidgets('a blocked reminder says so and Open settings goes to the system', (tester) async {
      final p = FakePlatform()..enabled = false;
      final s = (await tester.runAsync(() async {
        final s = await open(prefs: {'reminderOn': true}, platform: p);
        await s.syncReminder();
        return s;
      }))!;
      await pump(tester, s, []);
      expect(find.textContaining('switched off for Berea'), findsOneWidget);
      await tester.tap(find.text('Open settings'));
      expect(p.opened, 1);
    });

    testWidgets('the notice goes once notifications are allowed again', (tester) async {
      final p = FakePlatform()..enabled = false;
      final s = (await tester.runAsync(() async {
        final s = await open(prefs: {'reminderOn': true}, platform: p);
        await s.syncReminder();
        return s;
      }))!;
      await pump(tester, s, []);
      expect(find.textContaining('switched off for Berea'), findsOneWidget);
      p.enabled = true;
      await tester.runAsync(s.syncReminder);
      await tester.pump();
      expect(find.textContaining('switched off for Berea'), findsNothing);
    });

    testWidgets('with no page to open, the notice has no button', (tester) async {
      final p = FakePlatform()
        ..enabled = false
        ..canOpen = false;
      final s = (await tester.runAsync(() async {
        final s = await open(prefs: {'reminderOn': true}, platform: p);
        await s.syncReminder();
        return s;
      }))!;
      await pump(tester, s, []);
      expect(find.textContaining('switched off for Berea'), findsOneWidget);
      expect(find.text('Open settings'), findsNothing);
    });

    testWidgets('a working reminder shows no notice', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(() async {
        final s = await open(prefs: {'reminderOn': true}, platform: p);
        await s.syncReminder();
        return s;
      }))!;
      await pump(tester, s, []);
      expect(find.textContaining('switched off for Berea'), findsNothing);
    });

    testWidgets('the sheet and the section say only the verse, never a prayer', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pump(tester, s, []);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('The verse'), findsOneWidget);
      expect(find.text('Verse and prayer'), findsNothing);
      expect(find.textContaining('plan you started'), findsNothing);
    });
  });

  group('the daily verse notification offered on the verse card', () {
    Future<void> pumpCard(WidgetTester tester, AppState s) async {
      tester.view.physicalSize = const Size(420, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: bereaTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: TodayCard(state: s, full: true, onFull: (_) {}),
            ),
          ),
        ),
      );
    }

    // The sheet is a modal over the card, so its Turn on is the one inside the bottom sheet.
    Finder sheetButton(String label) =>
        find.descendant(of: find.byType(BottomSheet), matching: find.text(label));

    testWidgets('is offered where notifications can be scheduled and are off', (tester) async {
      final s = (await tester.runAsync(() => open(platform: FakePlatform())))!;
      await pumpCard(tester, s);
      expect(find.text('Get this verse each morning'), findsOneWidget);
    });

    testWidgets('is not offered where notifications cannot be scheduled', (tester) async {
      final s = (await tester.runAsync(open))!;
      await pumpCard(tester, s);
      expect(find.text('Get this verse each morning'), findsNothing);
    });

    testWidgets('is not offered once the reminder is on', (tester) async {
      final s = (await tester.runAsync(
        () => open(prefs: {'reminderOn': true}, platform: FakePlatform()),
      ))!;
      await pumpCard(tester, s);
      expect(find.text('Get this verse each morning'), findsNothing);
    });

    testWidgets('Turn on opens the time sheet, schedules, and the offer goes', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pumpCard(tester, s);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(find.text('Your device will ask to allow notifications from Berea.'), findsOneWidget);
      await tester.tap(sheetButton('Turn on'));
      await tester.pumpAndSettle();
      expect(p.asked, 1);
      expect(s.reminder.on, isTrue);
      expect(p.scheduled.length, reminderDaysAhead);
      expect(find.text('Get this verse each morning'), findsNothing);
    });

    testWidgets('a refusal says how to allow it and keeps the offer', (tester) async {
      final p = FakePlatform()..granted = false;
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pumpCard(tester, s);
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      await tester.tap(sheetButton('Turn on'));
      await tester.pumpAndSettle();
      expect(find.text(deniedMessage), findsOneWidget);
      expect(s.reminder.on, isFalse);
      expect(find.text('Get this verse each morning'), findsOneWidget);
    });

    testWidgets('Not now puts it away for good', (tester) async {
      final p = FakePlatform();
      final s = (await tester.runAsync(() => open(platform: p)))!;
      await pumpCard(tester, s);
      await tester.tap(find.text('Not now'));
      await tester.pump();
      expect(find.text('Get this verse each morning'), findsNothing);
      expect(p.asked, 0);
      expect(s.reminder.on, isFalse);
      expect(s.showReminderNudge, isFalse);
      // It is remembered: a fresh start with the same saved choices does not offer it again.
      final again = (await tester.runAsync(
        () => open(prefs: {'reminderNudgeDismissed': true}, platform: FakePlatform()),
      ))!;
      expect(again.showReminderNudge, isFalse);
    });
  });
}
