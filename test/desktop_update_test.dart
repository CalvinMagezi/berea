import 'dart:convert';
import 'dart:io';

import 'package:berea/app_update.dart';
import 'package:berea/data_guard.dart';
import 'package:berea/pinned_download.dart';
import 'package:berea/update_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

/// A GitHub release answer carrying [assets] by name.
String _release(String tag, List<String> assets, {String? digest = 'sha256:$_sha'}) => jsonEncode({
  'tag_name': tag,
  'html_url': 'https://github.com/CalvinMagezi/berea/releases/tag/$tag',
  'assets': [
    for (final name in assets)
      {
        'name': name,
        'size': 52000000,
        'digest': ?digest,
        'browser_download_url': 'https://github.com/CalvinMagezi/berea/releases/download/$tag/$name',
      },
  ],
});

void main() {
  group('which file each system is offered', () {
    final v = AppVersion.tryParse('0.9.1')!;

    test('names', () {
      expect(UpdatePlatform.android.assetFor(v), 'berea-android-arm64.apk');
      expect(UpdatePlatform.macos.assetFor(v), 'berea-0.9.1-macos.zip');
      expect(UpdatePlatform.windows.assetFor(v), 'berea-0.9.1-windows-x64.zip');
      expect(UpdatePlatform.linux.assetFor(v), 'berea-0.9.1-linux-x64.tar.gz');
    });

    test('a Mac is offered the build made for that version, with its checksum and page', () {
      final r = parseLatestRelease(
        _release('v0.9.1', ['berea-android-arm64.apk', 'berea-macos.zip', 'berea-0.9.1-macos.zip']),
        platform: UpdatePlatform.macos,
      )!;
      expect(r.fileName, 'berea-0.9.1-macos.zip');
      expect(r.sha256, _sha);
      expect(r.installable, isTrue);
      expect(r.page.toString(), 'https://github.com/CalvinMagezi/berea/releases/tag/v0.9.1');
    });

    test('the Mac zip carried forward from an older release is not an update', () {
      final body = _release('v0.9.1', ['berea-android-arm64.apk', 'berea-macos.zip']);
      expect(parseLatestRelease(body, platform: UpdatePlatform.macos), isNull);
      expect(latestVersionOf(body).toString(), '0.9.1');
      // Android still reads its own file from the same release.
      expect(parseLatestRelease(body), isNotNull);
    });

    test('Windows and Linux find their own files and nobody else\'s', () {
      final body = _release('v0.9.1', [
        'berea-0.9.1-windows-x64.zip',
        'berea-0.9.1-linux-x64.tar.gz',
        'berea-0.9.1-macos.zip',
      ]);
      expect(parseLatestRelease(body, platform: UpdatePlatform.windows)!.fileName, 'berea-0.9.1-windows-x64.zip');
      expect(parseLatestRelease(body, platform: UpdatePlatform.linux)!.fileName, 'berea-0.9.1-linux-x64.tar.gz');
      expect(parseLatestRelease(body), isNull, reason: 'Android has no file here');
    });

    test('a file from another host is nothing, and a page from another host is the releases page', () {
      final body = _release('v0.9.1', ['berea-0.9.1-macos.zip']);
      expect(
        parseLatestRelease(body.replaceAll('github.com/CalvinMagezi/berea/releases/download', 'example.com/x'),
            platform: UpdatePlatform.macos),
        isNull,
      );
      final r = parseLatestRelease(
        body.replaceAll('https://github.com/CalvinMagezi/berea/releases/tag', 'https://example.com/tag'),
        platform: UpdatePlatform.macos,
      )!;
      expect(r.page, releasesPage);
    });

    test('a release stored by 0.9.0 is still read', () {
      final old = jsonEncode({
        'version': '0.9.1',
        'apk': 'https://github.com/CalvinMagezi/berea/releases/download/v0.9.1/berea-android-arm64.apk',
        'sha256': _sha,
        'bytes': 10,
      });
      expect(ReleaseInfo.tryFromJson(old)!.fileName, 'berea-android-arm64.apk');
      final again = ReleaseInfo.tryFromJson(ReleaseInfo.tryFromJson(old)!.toJson())!;
      expect(again.sha256, _sha);
    });
  });

  group('checking from a computer', () {
    late SharedPreferences prefs;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    ReleaseInfo? available;

    Future<String> check(String body, {String installed = '0.9.0', UpdatePlatform? p}) async {
      final s = UpdateService(
        prefs,
        platform: p ?? UpdatePlatform.macos,
        currentVersion: () async => AppVersion.tryParse(installed),
        newClient: () => MockClient((_) async => http.Response(body, 200)),
      );
      final said = await s.check();
      available = s.available;
      return said;
    }

    test('a Mac with a build for the new version is offered it', () async {
      final said = await check(_release('v0.9.1', ['berea-0.9.1-macos.zip']));
      expect(said, 'Berea 0.9.1 is ready to download.');
      expect(available?.fileName, 'berea-0.9.1-macos.zip');
    });

    test('a newer release with no Mac build yet says so, and shows no bar', () async {
      final said = await check(_release('v0.9.1', ['berea-android-arm64.apk', 'berea-macos.zip']));
      expect(said, contains('Berea 0.9.1 is out, but it has no Mac download yet'));
      expect(available, isNull);
    });

    test('a release that is not newer says the Mac is up to date, not that a build is missing', () async {
      final said = await check(_release('v0.9.0', ['berea-android-arm64.apk']), installed: '0.9.0');
      expect(said, contains('newest'));
    });
  });

  group('downloading on a computer', () {
    late Directory cache;
    late Directory downloads;
    late SharedPreferences prefs;
    late ReleaseInfo release;
    final shown = <String>[];
    final pages = <Uri>[];
    var fetches = 0;

    setUp(() async {
      cache = Directory.systemTemp.createTempSync('berea-desk-cache');
      downloads = Directory.systemTemp.createTempSync('berea-desk-downloads');
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      shown.clear();
      pages.clear();
      fetches = 0;
      release = ReleaseInfo(
        version: AppVersion.tryParse('0.9.1')!,
        file: Uri.parse('https://github.com/CalvinMagezi/berea/releases/download/v0.9.1/berea-0.9.1-macos.zip'),
        page: Uri.parse('https://github.com/CalvinMagezi/berea/releases/tag/v0.9.1'),
        sha256: _sha,
        bytes: 100,
      );
    });
    tearDown(() {
      cache.deleteSync(recursive: true);
      if (downloads.existsSync()) downloads.deleteSync(recursive: true);
    });

    final realHash = hashCheck;
    setUpAll(() => hashCheck = (_, _) async => true);
    tearDownAll(() => hashCheck = realHash);

    Future<UpdateService> ready({
      UpdateFetch? download,
      UpdatePlatform platform = UpdatePlatform.macos,
      Future<void> Function(String)? reveal,
      bool noDownloads = false,
    }) async {
      prefs.setString('updateRelease', release.toJson());
      final s = UpdateService(
        prefs,
        platform: platform,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
        cacheDir: () async => cache,
        downloadsDir: () async => noDownloads ? null : downloads,
        download: download ??
            (url, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
              fetches++;
              expect(url, release.file);
              expect(sha256, _sha);
              await part.writeAsBytes(List.filled(100, 7));
            },
        reveal: reveal ?? (path) async => shown.add(path),
        openPage: (page) async => pages.add(page),
        // A computer never asks Android for anything.
        canInstall: () async => fail('a computer does not ask to install apps'),
        install: (_) async => fail('a computer does not install'),
      );
      await s.restore();
      return s;
    }

    test('the checked file is saved in Downloads under the release name and shown', () async {
      final s = await ready();
      await s.update();
      expect(s.stage, UpdateStage.ready);
      expect(s.failure, isNull);
      final saved = File('${downloads.path}/berea-0.9.1-macos.zip');
      expect(s.savedAs, saved.path);
      expect(saved.lengthSync(), 100);
      expect(shown, [saved.path]);
      expect(File('${downloads.path}/berea-0.9.1-macos.zip.part').existsSync(), isFalse);
      expect(File('${cache.path}/updates/Berea-0.9.1.zip').existsSync(), isFalse, reason: 'no second copy is kept');
    });

    test('tapping again shows the saved file and fetches nothing', () async {
      final s = await ready();
      await s.update();
      await s.update();
      expect(fetches, 1);
      expect(shown, hasLength(2));
      expect(await s.keptBytes(), 100, reason: 'a saved file counts as all of it');
    });

    test('a file in Downloads that does not match is replaced, not shown', () async {
      File('${downloads.path}/berea-0.9.1-macos.zip').writeAsBytesSync([1, 2, 3]);
      final s = await ready();
      var checked = 0;
      hashCheck = (file, _) async => ++checked > 1 || file.lengthSync() == 100;
      await s.update();
      expect(fetches, 1);
      expect(File('${downloads.path}/berea-0.9.1-macos.zip').lengthSync(), 100);
    });

    test('a file the system could not show is still saved, and the bar can name it', () async {
      final s = await ready(reveal: (_) async => throw const ProcessException('open', []));
      await s.update();
      expect(s.stage, UpdateStage.ready);
      expect(await s.show(), isFalse);
      expect(s.savedAs, endsWith('berea-0.9.1-macos.zip'));
    });

    test('with no Downloads folder the checked file is shown where it is', () async {
      final s = await ready(noDownloads: true);
      await s.update();
      expect(s.stage, UpdateStage.ready);
      expect(s.savedAs, '${cache.path}/updates/Berea-0.9.1.zip');
      expect(shown, [s.savedAs]);
    });

    test('a connection that drops is retried and the file still arrives whole', () async {
      var tries = 0;
      final s = await ready(
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          if (++tries < 3) {
            await part.writeAsBytes(List.filled(10 * tries, 7));
            throw const SocketException('Connection reset by peer');
          }
          await part.writeAsBytes(List.filled(100, 7));
        },
      );
      await s.update();
      expect(tries, 3);
      expect(s.stage, UpdateStage.ready);
    });

    test('a failed download says what happened and offers the release page', () async {
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async =>
            throw const DownloadDamaged('The download does not match.'),
      );
      await s.update();
      expect(s.stage, UpdateStage.failed);
      expect(s.failure, contains('did not match the published file, so it was not kept'));
      expect(await s.showReleasePage(), isTrue);
      expect(pages, [release.page]);
      expect(Directory(downloads.path).listSync(), isEmpty, reason: 'nothing unchecked reaches Downloads');
    });

    test('a full disk is told in plain words on a computer', () {
      final e = FileSystemException('write failed', '/x', const OSError('No space left', 28));
      expect(explainUpdateFailure(e, platform: UpdatePlatform.windows), contains('free space on the computer'));
      expect(explainUpdateFailure(e), contains('free space on the phone'));
      expect(
        explainUpdateFailure(FileSystemException('x', '/x', const OSError('disk full', 112)), platform: UpdatePlatform.windows),
        contains('free space'),
      );
    });

    testWidgets('the bar offers Download, then shows the file and the step left', (tester) async {
      final s = (await tester.runAsync(ready))!;
      final guard = DataGuard(prefs, guarding: false);
      addTearDown(guard.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: const SizedBox(), bottomNavigationBar: UpdateBar(updates: s, guard: guard)),
        ),
      );
      expect(find.text('Berea 0.9.1 is available · under 1 MB'), findsOneWidget);
      expect(find.text('Update'), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.text('Download'));
        await pumpEventQueue(times: 80);
      });
      await tester.pump();
      expect(find.textContaining('downloaded and checked (berea-0.9.1-macos.zip)'), findsOneWidget);
      expect(find.textContaining('drag Berea into Applications'), findsOneWidget);
      expect(find.textContaining('notes and settings are kept'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Show file'));
        await pumpEventQueue(times: 20);
      });
      expect(shown, hasLength(2));
      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(find.byType(UpdateBar), findsOneWidget);
      expect(s.available, isNull);
    });

    testWidgets('a failed download on a computer has Try again and Release page', (tester) async {
      final s = (await tester.runAsync(
        () => ready(
          platform: UpdatePlatform.linux,
          download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async =>
              throw const FileSystemException('no'),
        ),
      ))!;
      final guard = DataGuard(prefs, guarding: false);
      addTearDown(guard.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: const SizedBox(), bottomNavigationBar: UpdateBar(updates: s, guard: guard)),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Download'));
        await pumpEventQueue(times: 80);
      });
      await tester.pump();
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Release page'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Release page'));
        await pumpEventQueue(times: 20);
      });
      expect(pages, [release.page]);
    });
  });
}
