import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:berea/app_update.dart';
import 'package:berea/pinned_download.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sha = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

String _release(String tag, {String? digest = 'sha256:$_sha', String assetName = updateAssetName}) =>
    jsonEncode({
      'tag_name': tag,
      'assets': [
        {
          'name': assetName,
          'size': 60000000,
          'digest': ?digest,
          'browser_download_url': 'https://github.com/CalvinMagezi/berea/releases/download/$tag/$assetName',
        },
      ],
    });

void main() {
  group('versions', () {
    AppVersion v(String s) => AppVersion.tryParse(s)!;

    test('reads the forms Berea uses', () {
      expect(v('0.9.1').toString(), '0.9.1');
      expect(v('v0.9.1').toString(), '0.9.1');
      expect(v('0.8.0+8').toString(), '0.8.0');
      expect(v('0.9.0-rc1').pre, 'rc1');
      expect(AppVersion.tryParse('latest'), isNull);
      expect(AppVersion.tryParse('1.2'), isNull);
    });

    test('orders by number, not by text', () {
      expect(v('0.10.0').compareTo(v('0.9.9')), greaterThan(0));
      expect(v('1.0.0').compareTo(v('0.99.99')), greaterThan(0));
      expect(v('0.9.1').compareTo(v('0.9.1')), 0);
    });

    test('a release candidate comes before its release', () {
      expect(v('0.9.0-rc1').compareTo(v('0.9.0')), lessThan(0));
      expect(v('0.9.0-rc2').compareTo(v('0.9.0-rc10')), lessThan(0));
      expect(v('0.9.0-rc1').compareTo(v('0.8.9')), greaterThan(0));
    });
  });

  group('reading the release', () {
    test('finds the version, the file and its checksum', () {
      final r = parseLatestRelease(_release('v0.9.1'))!;
      expect(r.version.toString(), '0.9.1');
      expect(r.file.path, endsWith('/$updateAssetName'));
      expect(r.sha256, _sha);
      expect(r.installable, isTrue);
    });

    test('a release without a checksum is found but not installable', () {
      final r = parseLatestRelease(_release('v0.9.1', digest: null))!;
      expect(r.installable, isFalse);
    });

    test('a release without the Android file, or from another host, is nothing', () {
      expect(parseLatestRelease(_release('v0.9.1', assetName: 'other.zip')), isNull);
      final elsewhere = _release('v0.9.1').replaceAll('https://github.com', 'https://example.com');
      expect(parseLatestRelease(elsewhere), isNull);
    });

    test('rubbish is nothing, not a crash', () {
      expect(parseLatestRelease('not json'), isNull);
      expect(parseLatestRelease('[]'), isNull);
      expect(parseLatestRelease(_release('nightly')), isNull);
    });
  });

  group('the service', () {
    var asked = 0;
    var now = DateTime(2026, 11, 17, 9);

    Future<UpdateService> open({
      Map<String, Object> prefs = const {},
      String answer = '',
      int status = 200,
      String installed = '0.9.0',
      bool supported = true,
    }) async {
      SharedPreferences.setMockInitialValues({...prefs});
      asked = 0;
      return UpdateService(
        await SharedPreferences.getInstance(),
        supported: supported,
        currentVersion: () async => AppVersion.tryParse(installed),
        newClient: () => MockClient((request) async {
          asked++;
          expect(request.url.toString(), latestReleaseUrl);
          expect(request.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
          return http.Response(answer, status);
        }),
        now: () => now,
      );
    }

    test('a newer release is offered', () async {
      final s = await open(answer: _release('v0.9.1'));
      await s.checkWhenOpened();
      expect(s.available?.version.toString(), '0.9.1');
    });

    test('the same or an older release is not', () async {
      final s = await open(answer: _release('v0.9.0'));
      expect(await s.check(), contains('newest'));
      expect(s.available, isNull);
    });

    test('a full release is newer than the candidate you have', () async {
      final s = await open(answer: _release('v0.9.0'), installed: '0.9.0-rc1');
      await s.check();
      expect(s.available, isNotNull);
    });

    test('off: Berea opens and asks nothing', () async {
      final s = await open(prefs: {'updateCheckOn': false}, answer: _release('v0.9.1'));
      await s.checkWhenOpened();
      expect(asked, 0);
      expect(s.available, isNull);
    });

    test('not Android: nothing is ever asked', () async {
      final s = await open(supported: false, answer: _release('v0.9.1'));
      await s.checkWhenOpened();
      await s.check();
      expect(asked, 0);
    });

    test('at most once a day when opening, but Check now always asks', () async {
      final s = await open(answer: _release('v0.9.1'));
      await s.checkWhenOpened();
      await s.checkWhenOpened();
      expect(asked, 1);
      now = now.add(const Duration(hours: 25));
      await s.checkWhenOpened();
      expect(asked, 2);
      await s.check();
      expect(asked, 3);
    });

    test('Later puts the bar away for that version, and a newer one brings it back', () async {
      final s = await open(answer: _release('v0.9.1'));
      await s.check();
      await s.later();
      expect(s.available, isNull);
      final again = UpdateService(
        s.prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
        newClient: () => MockClient((_) async => http.Response(_release('v0.9.2'), 200)),
      );
      await again.check();
      expect(again.available?.version.toString(), '0.9.2');
    });

    test('a failed check says so and offers nothing', () async {
      final s = await open(answer: 'oops', status: 503);
      expect(await s.check(), contains('could not reach'));
      expect(s.available, isNull);
    });

    test('turning it off removes a bar already showing', () async {
      final s = await open(answer: _release('v0.9.1'));
      await s.check();
      await s.setCheckOnOpen(false);
      expect(s.available, isNull);
      expect(s.checkOnOpen, isFalse);
    });
  });

  group('updating', () {
    late Directory cache;
    late SharedPreferences prefs;

    setUp(() async {
      cache = Directory.systemTemp.createTempSync('berea-update-test');
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    tearDown(() => cache.deleteSync(recursive: true));

    final release = ReleaseInfo(
      version: AppVersion.tryParse('0.9.1')!,
      file: Uri.parse('https://github.com/CalvinMagezi/berea/releases/download/v0.9.1/$updateAssetName'),
      sha256: _sha,
      bytes: 100,
    );

    // A service that has already found [release]; the network, the installer and the clock
    // are the test's own.
    Future<UpdateService> ready({
      required UpdateFetch download,
      Future<bool> Function()? canInstall,
      Future<String?> Function(String)? install,
      List<Duration>? waits,
    }) async {
      prefs.setString('updateRelease', release.toJson());
      final s = UpdateService(
        prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
        cacheDir: () async => cache,
        download: download,
        canInstall: canInstall ?? () async => true,
        requestInstall: () async {},
        install: install ?? (_) async => 'started',
        pause: (d) async => waits?.add(d),
      );
      await s.restore();
      return s;
    }

    Future<void> writes(File part, [int bytes = 100]) async => part.writeAsBytes(List.filled(bytes, 7));
    final alwaysMatches = hashCheck;
    setUpAll(() => hashCheck = (_, _) async => true);
    tearDownAll(() => hashCheck = alwaysMatches);

    test('a release found yesterday is still offered after Berea was restarted', () async {
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {},
      );
      expect(s.available?.version.toString(), '0.9.1');
      expect(s.stage, UpdateStage.idle);
    });

    test('what an earlier try saved is counted, so the reader is shown only what is left', () async {
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {},
      );
      expect(await s.keptBytes(), 0);
      final dir = Directory('${cache.path}/updates')..createSync();
      await writes(File('${dir.path}/Berea-0.9.1.apk.part'), 40);
      expect(await s.keptBytes(), 40);
      await writes(File('${dir.path}/Berea-0.9.1.apk'), 100);
      expect(await s.keptBytes(), 100, reason: 'a finished file counts as all of it');
      // Another version's file is no use to this one.
      File('${dir.path}/Berea-0.9.1.apk').deleteSync();
      File('${dir.path}/Berea-0.9.1.apk.part').deleteSync();
      await writes(File('${dir.path}/Berea-0.9.0.apk.part'), 70);
      expect(await s.keptBytes(), 0);
    });

    test('a stored release the app has since caught up with is dropped', () async {
      prefs.setString('updateRelease', release.toJson());
      final s = UpdateService(
        prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.1'),
      );
      await s.restore();
      expect(s.available, isNull);
      expect(prefs.getString('updateRelease'), isNull);
    });

    test('downloads, then opens the installer with the checked file', () async {
      String? opened;
      final s = await ready(
        download:
            (url, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
              expect(url, release.file);
              expect(sha256, _sha);
              await writes(part);
            },
        install: (path) async => opened = path,
      );
      await s.update();
      expect(s.stage, UpdateStage.idle);
      expect(opened, endsWith('updates/Berea-0.9.1.apk'));
      expect(File(opened!).existsSync(), isTrue);
      expect(File('$opened.part').existsSync(), isFalse);
    });

    test('asks to allow installs before downloading, and downloads nothing until it is allowed', () async {
      var downloads = 0;
      var asked = 0;
      final s = UpdateService(
        prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
        cacheDir: () async => cache,
        canInstall: () async => false,
        requestInstall: () async => asked++,
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async =>
            downloads++,
      );
      prefs.setString('updateRelease', release.toJson());
      await s.restore();
      await s.update();
      expect(downloads, 0);
      expect(asked, 1);
      expect(s.stage, UpdateStage.failed);
      expect(s.failure, contains('Allow Berea to install apps'));
    });

    test('a connection that drops is retried, and each try continues the same part', () async {
      var tries = 0;
      final waits = <Duration>[];
      final s = await ready(
        waits: waits,
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          tries++;
          if (tries < 3) {
            await writes(part, tries * 10);
            throw const SocketException('Connection reset by peer');
          }
          await writes(part);
        },
      );
      await s.update();
      expect(tries, 3);
      expect(s.stage, UpdateStage.idle);
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
    });

    test(
      'a connection that never comes back fails with a message, not a crash, and Try again resumes',
      () async {
        var up = false;
        final s = await ready(
          download:
              (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
                if (!up) {
                  await writes(part, 40);
                  throw TimeoutException('no bytes');
                }
                expect(part.lengthSync(), 40, reason: 'the 40 bytes already saved are still there');
                await writes(part);
              },
        );
        await s.update();
        expect(s.stage, UpdateStage.failed);
        expect(s.failure, contains('connection kept dropping'));
        up = true;
        await s.update();
        expect(s.stage, UpdateStage.idle);
        expect(s.failure, isNull);
      },
    );

    test('a file that is gone is not retried', () async {
      var tries = 0;
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          tries++;
          throw const HttpException('The download failed (HTTP 404).');
        },
      );
      await s.update();
      expect(tries, 1);
      expect(s.stage, UpdateStage.failed);
    });

    test('a download that fails its checksum is fetched once more from the start, then refused', () async {
      var tries = 0;
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          tries++;
          throw const DownloadDamaged('The download does not match the published file.');
        },
      );
      await s.update();
      expect(tries, 2);
      expect(s.failure, contains('did not match'));
    });

    test('a full phone says so', () async {
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          throw const FileSystemException('write failed', '/x', OSError('No space left on device', 28));
        },
      );
      await s.update();
      expect(s.failure, contains('not enough free space'));
    });

    test('an installer that cannot open fails softly and keeps the download', () async {
      final s = await ready(
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) =>
            writes(part),
        install: (_) async => throw PlatformException(code: 'no_installer'),
      );
      await s.update();
      expect(s.stage, UpdateStage.failed);
      expect(s.failure, contains('no installer'));
      expect(File('${cache.path}/updates/Berea-0.9.1.apk').existsSync(), isTrue);
    });

    test('an installer the app lacks entirely fails softly too', () async {
      final s = await ready(
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) =>
            writes(part),
        install: (_) async => throw MissingPluginException(),
      );
      await s.update();
      expect(s.stage, UpdateStage.failed);
    });

    test('pausing keeps the part, and the next tap continues it', () async {
      final started = Completer<void>();
      late UpdateService s;
      s = await ready(
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          await writes(part, 30);
          started.complete();
          await stop;
          throw const DownloadStopped();
        },
      );
      final running = s.update();
      await started.future;
      s.stop();
      await running;
      expect(s.stage, UpdateStage.idle);
      expect(s.paused, isTrue);
      expect(File('${cache.path}/updates/Berea-0.9.1.apk.part').lengthSync(), 30);
    });

    test('a download from before Berea was closed is installed without fetching again', () async {
      Directory('${cache.path}/updates').createSync();
      File('${cache.path}/updates/Berea-0.9.1.apk').writeAsBytesSync([1, 2, 3]);
      var downloads = 0;
      String? opened;
      final s = await ready(
        download: (_, _, {required sha256, required maxBytes, required timeout, onProgress, stop}) async =>
            downloads++,
        install: (p) async => opened = p,
      );
      await s.update();
      expect(downloads, 0);
      expect(opened, isNotNull);
    });

    test('a download that was cut by Android closing Berea is reported, with Try again', () async {
      prefs.setString('updateRelease', release.toJson());
      prefs.setString('updateBusy', '0.9.1');
      final s = UpdateService(
        prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
      );
      await s.restore();
      expect(s.stage, UpdateStage.failed);
      expect(s.failure, contains('closed while it was updating'));
    });

    test('only an older version’s leftovers are cleared, never this version’s part', () async {
      final dir = Directory('${cache.path}/updates')..createSync();
      File('${dir.path}/Berea-0.9.0.apk').writeAsBytesSync([1]);
      File('${dir.path}/Berea-0.9.1.apk.part').writeAsBytesSync([1, 2]);
      File('${dir.path}/Berea-0.9.1.apk.part.json').writeAsStringSync('{}');
      final s = await ready(
        download: (_, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) async {
          expect(part.lengthSync(), 2);
          await writes(part);
        },
      );
      await s.update();
      expect(File('${dir.path}/Berea-0.9.0.apk').existsSync(), isFalse);
    });
  });

  group('a real connection that keeps breaking', () {
    test('three cut connections still end in one whole, checked file, each try resuming', () async {
      final body = List<int>.generate(300 * 1024, (i) => i % 251);
      final pin = hexOf((await Sha256().hash(body)).bytes);
      final ranges = <String?>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        ranges.add(req.headers.value('range'));
        final res = req.response;
        res.headers.set('etag', '"v1"');
        final range = req.headers.value('range');
        final from = range == null ? 0 : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
        if (range != null) {
          res.statusCode = HttpStatus.partialContent;
          res.headers.set('content-range', 'bytes $from-${body.length - 1}/${body.length}');
        }
        res.contentLength = body.length - from;
        res.bufferOutput = false;
        if (ranges.length <= 3) {
          // Send 80 KB, then drop the connection mid-body, as a weak mobile signal does.
          final socket = await res.detachSocket();
          socket.add(body.sublist(from, from + 80 * 1024));
          await socket.flush();
          socket.destroy();
          return;
        }
        res.add(body.sublist(from));
        await res.close();
      });
      final cache = Directory.systemTemp.createTempSync('berea-update-e2e');
      addTearDown(() async {
        await server.close(force: true);
        cache.deleteSync(recursive: true);
      });
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final release = ReleaseInfo(
        version: AppVersion.tryParse('0.9.1')!,
        file: Uri.parse('https://github.com/CalvinMagezi/berea/x.apk'),
        sha256: pin,
        bytes: body.length,
      );
      prefs.setString('updateRelease', release.toJson());
      String? opened;
      final s = UpdateService(
        prefs,
        supported: true,
        currentVersion: () async => AppVersion.tryParse('0.9.0'),
        cacheDir: () async => cache,
        canInstall: () async => true,
        // The release is on GitHub; the test's own server stands in for it.
        download: (url, part, {required sha256, required maxBytes, required timeout, onProgress, stop}) =>
            downloadPinnedResumable(
              Uri.parse('http://${server.address.host}:${server.port}/apk'),
              part,
              sha256: sha256,
              maxBytes: maxBytes,
              timeout: timeout,
              onProgress: onProgress,
              stop: stop,
            ),
        install: (path) async => opened = path,
        pause: (_) async {},
      );
      await s.restore();
      await s.update();
      expect(s.failure, isNull);
      expect(s.stage, UpdateStage.idle);
      expect(File(opened!).readAsBytesSync(), body);
      expect(ranges, [null, 'bytes=${80 * 1024}-', 'bytes=${160 * 1024}-', 'bytes=${240 * 1024}-']);
    });
  });
}
