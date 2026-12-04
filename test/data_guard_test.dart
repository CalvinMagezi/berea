import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:berea/commentary_packs.dart';
import 'package:berea/data_guard.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _wifi = [ConnectivityResult.wifi];
const _mobile = [ConnectivityResult.mobile];

void main() {
  late StreamController<List<ConnectivityResult>> changes;
  late List<ConnectivityResult> now;

  var metered = false;

  Future<DataGuard> guardOn({
    List<ConnectivityResult> connection = _mobile,
    Map<String, Object> prefs = const {},
    bool? guarding = true,
  }) async {
    metered = false;
    SharedPreferences.setMockInitialValues(prefs);
    now = connection;
    changes = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(changes.close);
    return DataGuard(
      await SharedPreferences.getInstance(),
      check: () async => now,
      changes: () => changes.stream,
      metered: () async => metered,
      guarding: guarding,
    );
  }

  group('how a connection is sorted', () {
    test('Wi-Fi and a cable cost nothing; mobile is a bundle; the rest cannot be told', () {
      expect(linkOf(const [ConnectivityResult.wifi]), Link.wifi);
      expect(linkOf(const [ConnectivityResult.ethernet]), Link.wifi);
      expect(linkOf(const [ConnectivityResult.mobile]), Link.mobile);
      expect(linkOf(const [ConnectivityResult.vpn, ConnectivityResult.mobile]), Link.mobile);
      expect(linkOf(const [ConnectivityResult.vpn, ConnectivityResult.wifi]), Link.wifi);
      expect(linkOf(const [ConnectivityResult.vpn]), Link.unknown);
      expect(linkOf(const [ConnectivityResult.bluetooth]), Link.unknown);
      expect(linkOf(const [ConnectivityResult.none]), Link.offline);
      expect(linkOf(const []), Link.offline);
    });

    test('sizes are said in whole megabytes, and under one megabyte as such', () {
      expect(megabytes(19984091), '19 MB');
      expect(megabytes(3841717), '4 MB');
      expect(megabytes(600 * 1024), 'under 1 MB');
    });
  });

  group('the guard', () {
    test('a computer is never asked, whatever it reports', () async {
      final guard = await guardOn(connection: _mobile, guarding: false);
      expect(await guard.link(), Link.wifi);
    });

    test('a connection that cannot be read is asked about, not trusted', () async {
      SharedPreferences.setMockInitialValues({});
      final guard = DataGuard(
        await SharedPreferences.getInstance(),
        check: () async => throw StateError('no plugin'),
        guarding: true,
      );
      expect(await guard.link(), Link.unknown);
    });

    test('Wi-Fi that Android calls metered is a hotspot, not free Wi-Fi', () async {
      final guard = await guardOn(connection: _wifi);
      expect(await guard.link(), Link.wifi);
      metered = true;
      expect(await guard.link(), Link.meteredWifi);
    });

    test('metered says nothing about mobile data, and a phone that cannot say counts as free', () async {
      final guard = await guardOn();
      metered = true;
      expect(await guard.link(), Link.mobile);

      SharedPreferences.setMockInitialValues({});
      final unreadable = DataGuard(
        await SharedPreferences.getInstance(),
        check: () async => _wifi,
        metered: () async => throw PlatformException(code: 'x'),
        guarding: true,
      );
      expect(await unreadable.link(), Link.wifi);
      final unknown = DataGuard(
        await SharedPreferences.getInstance(),
        check: () async => _wifi,
        metered: () async => null,
        guarding: true,
      );
      expect(await unknown.link(), Link.wifi);
    });

    test('Wi-Fi only is remembered', () async {
      final guard = await guardOn();
      expect(guard.wifiOnly, isFalse);
      await guard.setWifiOnly(true);
      expect(guard.wifiOnly, isTrue);
      expect((await SharedPreferences.getInstance()).getBool('downloadWifiOnly'), isTrue);
    });

    test('a waiting download starts once, when Wi-Fi comes, and not for mobile data', () async {
      final guard = await guardOn();
      var started = 0;
      guard.waitForWifi('commentary:core', () async => started++);
      guard.waitForWifi('commentary:core', () async => started++);
      expect(guard.isWaiting('commentary:core'), isTrue);

      changes.add(_mobile);
      await pumpEventQueue();
      expect(started, 0);
      expect(guard.isWaiting('commentary:core'), isTrue);

      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 1, reason: 'asking twice for the same pack keeps one wait');
      expect(guard.isWaiting('commentary:core'), isFalse);

      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 1, reason: 'a download that has started does not start again');
    });

    test('a wait does not start on metered Wi-Fi, and starts when the Wi-Fi is free', () async {
      final guard = await guardOn();
      var started = 0;
      guard.waitForWifi('update:0.9.1', () async => started++);

      metered = true;
      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 0, reason: 'a friend\'s hotspot is not Wi-Fi');
      expect(guard.isWaiting('update:0.9.1'), isTrue);

      metered = false;
      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 1);
      expect(guard.isWaiting('update:0.9.1'), isFalse);
    });

    test('cancelling a wait means it never starts', () async {
      final guard = await guardOn();
      var started = 0;
      guard.waitForWifi('topics', () async => started++);
      guard.cancelWaiting('topics');
      expect(guard.isWaiting('topics'), isFalse);
      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 0);
    });

    test('a waiting download that fails does not stop the others', () async {
      final guard = await guardOn();
      var started = 0;
      guard.waitForWifi('a', () async => throw StateError('broke'));
      guard.waitForWifi('b', () async => started++);
      changes.add(_wifi);
      await pumpEventQueue();
      expect(started, 1);
    });
  });

  group('asking before a download', () {
    var ran = 0;
    final said = <String>[];

    DownloadRequest request({String? alreadyHere}) => DownloadRequest(
      key: 'commentary:core',
      name: 'Core commentaries',
      size: '19 MB',
      alreadyHere: alreadyHere,
      run: () async => ran++,
      say: said.add,
    );

    Future<BuildContext> pumpHost(WidgetTester tester) async {
      ran = 0;
      said.clear();
      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              host = context;
              return const Scaffold();
            },
          ),
        ),
      );
      return host;
    }

    testWidgets('on Wi-Fi it starts at once, with no question', (tester) async {
      final guard = await guardOn(connection: _wifi);
      final host = await pumpHost(tester);
      await tester.runAsync(() => startDownload(host, guard, request()));
      expect(ran, 1);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('on mobile data it shows the size, and cancelling spends nothing', (tester) async {
      final guard = await guardOn();
      final host = await pumpHost(tester);
      final asking = startDownload(host, guard, request());
      await tester.pumpAndSettle();

      expect(find.text('Use mobile data?'), findsOneWidget);
      expect(find.textContaining('Core commentaries is 19 MB'), findsOneWidget);
      expect(find.textContaining('would come out of your mobile data'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await asking;
      expect(ran, 0);
      expect(guard.isWaiting('commentary:core'), isFalse);
    });

    testWidgets('on metered Wi-Fi it asks too, and says why', (tester) async {
      final guard = await guardOn(connection: _wifi);
      metered = true;
      final host = await pumpHost(tester);
      final asking = startDownload(host, guard, request());
      await tester.pumpAndSettle();

      expect(find.text('Is this Wi-Fi free?'), findsOneWidget);
      expect(find.textContaining('another phone sharing its mobile data'), findsOneWidget);
      expect(find.textContaining('Core commentaries is 19 MB'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await asking;
      expect(ran, 0);
    });

    testWidgets('on mobile data, Download now starts it', (tester) async {
      final guard = await guardOn();
      final host = await pumpHost(tester);
      final asking = startDownload(host, guard, request());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download now'));
      await asking;
      expect(ran, 1);
    });

    testWidgets('what an earlier try left is said, so resuming is seen to save data', (
      tester,
    ) async {
      final guard = await guardOn();
      final host = await pumpHost(tester);
      final asking = startDownload(
        host,
        guard,
        request(alreadyHere: '12 MB of 19 MB is already on this phone from an earlier try.'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('12 MB of 19 MB is already on this phone'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await asking;
    });

    testWidgets('Wait for Wi-Fi starts it only when Wi-Fi comes', (tester) async {
      final guard = await guardOn();
      final host = await pumpHost(tester);
      final asking = startDownload(host, guard, request());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wait for Wi-Fi'));
      await asking;

      expect(ran, 0);
      expect(guard.isWaiting('commentary:core'), isTrue);
      expect(said.single, contains('Waiting for Wi-Fi'));
      expect(said.single, contains('19 MB'));

      changes.add(_wifi);
      await tester.runAsync(pumpEventQueue);
      expect(ran, 1);
    });

    testWidgets('with Wi-Fi only on, mobile data waits without a question', (tester) async {
      final guard = await guardOn(prefs: {'downloadWifiOnly': true});
      final host = await pumpHost(tester);
      await startDownload(host, guard, request());
      expect(find.byType(AlertDialog), findsNothing);
      expect(ran, 0);
      expect(guard.isWaiting('commentary:core'), isTrue);
    });

    testWidgets('with Wi-Fi only on, Wi-Fi still downloads at once', (tester) async {
      final guard = await guardOn(connection: _wifi, prefs: {'downloadWifiOnly': true});
      final host = await pumpHost(tester);
      await tester.runAsync(() => startDownload(host, guard, request()));
      expect(ran, 1);
    });

    testWidgets('a connection Berea cannot sort is asked about in its own words', (tester) async {
      final guard = await guardOn(connection: const [ConnectivityResult.vpn]);
      final host = await pumpHost(tester);
      final asking = startDownload(host, guard, request());
      await tester.pumpAndSettle();
      expect(find.text('Is this Wi-Fi?'), findsOneWidget);
      expect(find.textContaining('cannot tell whether this connection is Wi-Fi'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await asking;
      expect(ran, 0);
    });

    testWidgets('with no connection it says so and starts nothing', (tester) async {
      final guard = await guardOn(connection: const [ConnectivityResult.none]);
      final host = await pumpHost(tester);
      await startDownload(host, guard, request());
      expect(ran, 0);
      expect(said.single, contains('No connection'));
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('a stopped download keeps what it fetched', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('berea-guard-test'));
    tearDown(() => dir.deleteSync(recursive: true));

    final core = commentaryPackSpecs.firstWhere((s) => s.id == 'core');

    test('the part of a pack survives a restart, and the request says what is left', () {
      final part = File('${dir.path}/${core.fileName}.gz.part')
        ..writeAsBytesSync(List.filled(8 * 1024 * 1024, 1));
      File('${part.path}.json').writeAsStringSync(
        jsonEncode({
          'url': '$commentaryReleaseUrl/${core.fileName}.gz',
          'etag': null,
          'lastModified': null,
          'total': commentaryPins['core']!.bytes,
        }),
      );
      File('${dir.path}/incoming-0.sqlite.part').writeAsBytesSync([1, 2, 3]);

      final shelf = CommentaryShelf(dir, () {});

      expect(part.existsSync(), isTrue);
      expect(File('${dir.path}/incoming-0.sqlite.part').existsSync(), isFalse);
      expect(shelf.partialBytes(core), 8 * 1024 * 1024);

      final request = commentaryRequest(shelf, core, say: (_) {});
      expect(request.size, '11 MB');
      expect(request.alreadyHere, '8 MB of 19 MB is already on this phone from an earlier try.');
    });

    test('with nothing fetched the request says the whole size, and deleting clears a part', () {
      final shelf = CommentaryShelf(dir, () {});
      final fresh = commentaryRequest(shelf, core, say: (_) {});
      expect(fresh.size, '19 MB');
      expect(fresh.alreadyHere, isNull);

      final part = File('${dir.path}/${core.fileName}.gz.part')..writeAsBytesSync([1, 2, 3]);
      File('${part.path}.json').writeAsStringSync(
        jsonEncode({'url': 'x', 'etag': null, 'lastModified': null, 'total': 10}),
      );
      shelf.delete(core);
      expect(part.existsSync(), isFalse);
      expect(File('${part.path}.json').existsSync(), isFalse);
    });
  });
}
