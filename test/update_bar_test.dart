import 'dart:async';
import 'dart:io';

import 'package:berea/app_update.dart';
import 'package:berea/data_guard.dart';
import 'package:berea/pinned_download.dart';
import 'package:berea/update_bar.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
const _mb = 1024 * 1024;

void main() {
  late Directory cache;
  late SharedPreferences prefs;
  late StreamController<List<ConnectivityResult>> changes;
  late List<ConnectivityResult> connection;
  late bool metered;
  var downloads = 0;
  final installed = <String>[];

  final release = ReleaseInfo(
    version: AppVersion.tryParse('0.9.1')!,
    file: Uri.parse('https://github.com/CalvinMagezi/berea/releases/download/v0.9.1/$updateAssetName'),
    sha256: _sha,
    bytes: 58 * _mb,
  );

  setUpAll(() => hashCheck = (_, _) async => true);

  Future<(UpdateService, DataGuard)> open({
    List<ConnectivityResult> on = const [ConnectivityResult.mobile],
    Map<String, Object> extra = const {},
  }) async {
    cache = Directory.systemTemp.createTempSync('berea-bar-test');
    addTearDown(() => cache.deleteSync(recursive: true));
    SharedPreferences.setMockInitialValues({'updateRelease': release.toJson(), ...extra});
    prefs = await SharedPreferences.getInstance();
    connection = on;
    metered = false;
    downloads = 0;
    installed.clear();
    changes = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(changes.close);
    final updates = UpdateService(
      prefs,
      supported: true,
      currentVersion: () async => AppVersion.tryParse('0.9.0'),
      cacheDir: () async => cache,
      canInstall: () async => true,
      install: (path) async {
        installed.add(path);
        return 'started';
      },
      download: (url, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
        downloads++;
        await part.writeAsBytes(const [1]);
      },
    );
    await updates.restore();
    final guard = DataGuard(
      prefs,
      check: () async => connection,
      changes: () => changes.stream,
      metered: () async => metered,
      guarding: true,
    );
    addTearDown(guard.dispose);
    return (updates, guard);
  }

  /// Waits, in real time, until the update has handed the file to the installer and ended, or has
  /// failed. The download writes and renames real files, which take as long as the disk takes, so
  /// a fixed number of event-queue turns can run out first; waiting for the outcome cannot.
  Future<void> finished(UpdateService updates) async {
    final done = Completer<void>();
    void check() {
      final ended = updates.stage == UpdateStage.idle || updates.stage == UpdateStage.failed;
      if (ended && (installed.isNotEmpty || updates.stage == UpdateStage.failed) && !done.isCompleted) {
        done.complete();
      }
    }

    updates.addListener(check);
    try {
      check();
      await done.future.timeout(const Duration(seconds: 30));
    } finally {
      updates.removeListener(check);
    }
  }

  Future<void> show(WidgetTester tester, UpdateService updates, DataGuard guard) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: const SizedBox(),
        bottomNavigationBar: UpdateBar(updates: updates, guard: guard),
      ),
    ),
  );

  testWidgets('the bar says how big the update is before anything is downloaded', (tester) async {
    final (updates, guard) = await tester.runAsync(open) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    expect(find.text('Berea 0.9.1 is available · 58 MB'), findsOneWidget);
    expect(downloads, 0);
  });

  testWidgets('on mobile data, Update asks first with the size, and Cancel spends nothing', (tester) async {
    final (updates, guard) = await tester.runAsync(open) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(find.text('Use mobile data?'), findsOneWidget);
    expect(find.textContaining('Berea 0.9.1 is 58 MB'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads, 0);
    expect(updates.stage, UpdateStage.idle);
  });

  testWidgets('on metered Wi-Fi, such as a friend\'s hotspot, it asks as well', (tester) async {
    final (updates, guard) = await tester.runAsync(
      () => open(on: const [ConnectivityResult.wifi]),
    ) as (UpdateService, DataGuard);
    metered = true;
    await show(tester, updates, guard);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Is this Wi-Fi free?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads, 0);
  });

  testWidgets('on free Wi-Fi it starts at once, with no question', (tester) async {
    final (updates, guard) = await tester.runAsync(
      () => open(on: const [ConnectivityResult.wifi]),
    ) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    await tester.runAsync(() async {
      await tester.tap(find.text('Update'));
      await finished(updates);
    });
    expect(updates.stage, UpdateStage.idle);
    expect(find.byType(AlertDialog), findsNothing);
    expect(downloads, 1);
    expect(installed, hasLength(1));
  });

  testWidgets('what an earlier try saved is said, and only the rest is counted', (tester) async {
    final (updates, guard) = await tester.runAsync(open) as (UpdateService, DataGuard);
    await tester.runAsync(() async {
      final dir = Directory('${cache.path}/updates')..createSync();
      await File('${dir.path}/Berea-0.9.1.apk.part').writeAsBytes(List.filled(40 * _mb, 7));
    });
    await show(tester, updates, guard);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Berea 0.9.1 is 18 MB'), findsOneWidget);
    expect(find.textContaining('40 MB of it is already on this phone'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('Wait for Wi-Fi shows in the bar, and Cancel there means it never starts', (tester) async {
    final (updates, guard) = await tester.runAsync(open) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Waiting for Wi-Fi to download Berea 0.9.1 (58 MB)'), findsOneWidget);
    expect(find.text('Update'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(guard.isWaiting(updateDownloadKey(release)), isFalse);
    expect(find.text('Berea 0.9.1 is available · 58 MB'), findsOneWidget);
    changes.add(const [ConnectivityResult.wifi]);
    await tester.runAsync(pumpEventQueue);
    expect(downloads, 0);
  });

  testWidgets('Later also ends a wait, so a hidden bar never starts a download', (tester) async {
    final (updates, guard) = await tester.runAsync(open) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wait for Wi-Fi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    expect(guard.isWaiting(updateDownloadKey(release)), isFalse);
    changes.add(const [ConnectivityResult.wifi]);
    await tester.runAsync(pumpEventQueue);
    expect(downloads, 0);
  });

  testWidgets('with Wi-Fi only on, mobile data waits without a question', (tester) async {
    final (updates, guard) = await tester.runAsync(
      () => open(extra: {'downloadWifiOnly': true}),
    ) as (UpdateService, DataGuard);
    await show(tester, updates, guard);
    await tester.runAsync(() async {
      await tester.tap(find.text('Update'));
      await pumpEventQueue(times: 20);
    });
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(guard.isWaiting(updateDownloadKey(release)), isTrue);
    expect(downloads, 0);
  });
}
