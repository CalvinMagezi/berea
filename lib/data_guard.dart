import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the phone is connected through, as far as a download's cost goes.
enum Link {
  /// Wi-Fi or a cable: a download costs no mobile data.
  wifi,

  /// A mobile data bundle.
  mobile,

  /// Wi-Fi that Android itself marks as metered: most often a hotspot shared from another phone's
  /// data bundle, or a network the reader marked as metered. It looks like Wi-Fi to the plugin
  /// and costs like mobile data.
  meteredWifi,

  /// A connection Berea cannot sort into either, such as a VPN or Bluetooth.
  unknown,

  /// No connection at all.
  offline,
}

/// Sorts what the system reports into a [Link]. Wi-Fi wins over mobile when both are listed.
Link linkOf(List<ConnectivityResult> results) {
  bool has(ConnectivityResult r) => results.contains(r);
  if (has(ConnectivityResult.wifi) || has(ConnectivityResult.ethernet)) return Link.wifi;
  if (has(ConnectivityResult.mobile)) return Link.mobile;
  final connected = results.where((r) => r != ConnectivityResult.none);
  return connected.isEmpty ? Link.offline : Link.unknown;
}

const _appChannel = MethodChannel('berea/app');

/// Whether Android treats the connection in use as one that costs by the byte. This is what
/// catches a phone on another phone's hotspot, which the connection type alone calls Wi-Fi.
/// Null when it cannot be read: off Android there is no such method, and nothing here guesses.
Future<bool?> networkIsMetered() async {
  try {
    return await _appChannel.invokeMethod<bool>('isMetered');
  } on Object {
    return null;
  }
}

/// Megabytes in plain words, for the size a reader is asked to spend.
String megabytes(int bytes) =>
    bytes < _bytesPerMb ? 'under 1 MB' : '${(bytes / _bytesPerMb).round()} MB';

const _bytesPerMb = 1024 * 1024;

/// Sizes of the optional packs the app downloads one by one, as Settings words them.
const lexiconSize = 'about 9 MB';
const topicsSize = 'about 4 MB';
const middleLiddellSize = 'under 1 MB';

const _wifiOnlyKey = 'downloadWifiOnly';

/// Keeps a download from spending a reader's mobile data without their say. On a phone it asks
/// first, showing the size, on mobile data; with Wi-Fi only on it waits for Wi-Fi instead. It
/// measures nothing and sends nothing: it reads only whether the phone is on Wi-Fi and, on
/// Android, whether Android calls that connection metered. iPhone has no such read here yet, so
/// a phone on another phone's hotspot counts as Wi-Fi there.
///
/// A computer is never asked: only Android and iOS have a data bundle to spare.
class DataGuard extends ChangeNotifier {
  final SharedPreferences _prefs;
  final Future<List<ConnectivityResult>> Function() _check;
  final Stream<List<ConnectivityResult>> Function() _changes;
  final Future<bool?> Function() _metered;
  final bool _guarding;

  /// Downloads that wait for Wi-Fi, by key, started when the phone joins one while Berea is open.
  final _waiting = <String, Future<void> Function()>{};
  StreamSubscription<List<ConnectivityResult>>? _watch;

  /// [check], [changes] and [metered] let a test choose the connection; [guarding] turns the
  /// guard on off a phone.
  DataGuard(
    this._prefs, {
    Future<List<ConnectivityResult>> Function()? check,
    Stream<List<ConnectivityResult>> Function()? changes,
    Future<bool?> Function()? metered,
    bool? guarding,
  }) : _check = check ?? (() => Connectivity().checkConnectivity()),
       _changes = changes ?? (() => Connectivity().onConnectivityChanged),
       _metered = metered ?? networkIsMetered,
       _guarding = guarding ?? (Platform.isAndroid || Platform.isIOS);

  /// Whether a download on mobile data waits for Wi-Fi without asking.
  bool get wifiOnly => _prefs.getBool(_wifiOnlyKey) ?? false;

  Future<void> setWifiOnly(bool on) async {
    await _prefs.setBool(_wifiOnlyKey, on);
    notifyListeners();
  }

  /// How the phone is connected now. A phone whose connection cannot be read counts as unknown,
  /// and so is asked about; a computer is always Wi-Fi.
  Future<Link> link() async {
    if (!_guarding) return Link.wifi;
    try {
      final link = linkOf(await _check());
      return link == Link.wifi && await _isMetered() ? Link.meteredWifi : link;
    } on Object catch (e) {
      debugPrint('The connection could not be read: $e');
      return Link.unknown;
    }
  }

  /// Whether Android marks the connection as metered. Anything it cannot say counts as not
  /// metered, so a phone that cannot be read keeps the plain Wi-Fi it reported.
  Future<bool> _isMetered() async {
    try {
      return await _metered() ?? false;
    } on Object catch (e) {
      debugPrint('Whether the connection is metered could not be read: $e');
      return false;
    }
  }

  bool isWaiting(String key) => _waiting.containsKey(key);

  /// Starts [run] when the phone is next on Wi-Fi and Berea is open. Asking again for the same
  /// [key] keeps the first.
  void waitForWifi(String key, Future<void> Function() run) {
    if (_waiting.containsKey(key)) return;
    _waiting[key] = run;
    _watch ??= _changes().listen(_changed);
    notifyListeners();
  }

  void cancelWaiting(String key) {
    if (_waiting.remove(key) == null) return;
    if (_waiting.isEmpty) _stopWatching();
    notifyListeners();
  }

  void _changed(List<ConnectivityResult> results) {
    if (linkOf(results) != Link.wifi) return;
    unawaited(_startIfFree());
  }

  /// Starts what waits, unless the Wi-Fi turns out to be metered: then it keeps waiting for the
  /// next change.
  Future<void> _startIfFree() async {
    if (await _isMetered() || _waiting.isEmpty) return;
    final due = _waiting.values.toList();
    _waiting.clear();
    _stopWatching();
    notifyListeners();
    for (final run in due) {
      unawaited(run().catchError((Object e) => debugPrint('A waiting download failed: $e')));
    }
  }

  void _stopWatching() {
    _watch?.cancel();
    _watch = null;
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }
}

/// A download the reader asked for, and what the guard needs to ask about it.
class DownloadRequest {
  /// Names this download while it waits, such as `commentary:core`.
  final String key;
  final String name;

  /// What will be fetched, in plain words: `19 MB`.
  final String size;

  /// What is already on the phone from an earlier try, if anything, so the reader sees what
  /// resuming saves.
  final String? alreadyHere;
  final Future<void> Function() run;

  /// Reports an outcome where the reader started the download from.
  final ValueChanged<String> say;
  const DownloadRequest({
    required this.key,
    required this.name,
    required this.size,
    required this.run,
    required this.say,
    this.alreadyHere,
  });
}

enum _Choice { now, wifi, cancel }

/// Starts [request] when the connection allows it. On Wi-Fi it starts at once. On mobile data it
/// shows the size and lets the reader download now, wait for Wi-Fi or cancel; with Wi-Fi only on
/// it waits for Wi-Fi without asking. With no connection it says so and starts nothing.
Future<void> startDownload(BuildContext context, DataGuard guard, DownloadRequest request) async {
  final link = await guard.link();
  switch (link) {
    case Link.offline:
      request.say('No connection right now. Connect to Wi-Fi or mobile data and try again.');
    case Link.wifi:
      await request.run();
    case Link.mobile || Link.meteredWifi || Link.unknown:
      if (guard.wifiOnly) return _wait(guard, request);
      if (!context.mounted) return;
      final choice = await showDialog<_Choice>(
        context: context,
        builder: (_) => _DataDialog(request: request, link: link),
      );
      switch (choice) {
        case _Choice.now:
          await request.run();
        case _Choice.wifi:
          _wait(guard, request);
        case _Choice.cancel || null:
          return;
      }
  }
}

void _wait(DataGuard guard, DownloadRequest request) {
  guard.waitForWifi(request.key, request.run);
  request.say(
    'Waiting for Wi-Fi. ${request.name} (${request.size}) will download when this phone is on '
    'Wi-Fi and Berea is open.',
  );
}

class _DataDialog extends StatelessWidget {
  final DownloadRequest request;
  final Link link;
  const _DataDialog({required this.request, required this.link});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (title, body) = switch (link) {
      Link.mobile => (
        'Use mobile data?',
        '${request.name} is ${request.size}. It would come out of your mobile data. '
            'On Wi-Fi it costs nothing extra.',
      ),
      Link.meteredWifi => (
        'Is this Wi-Fi free?',
        'Android marks this Wi-Fi as metered. Often that is another phone sharing its '
            'mobile data. ${request.name} is ${request.size}, and it could come out of that '
            "phone's bundle.",
      ),
      _ => (
        'Is this Wi-Fi?',
        'Berea cannot tell whether this connection is Wi-Fi or mobile data. '
            '${request.name} is ${request.size}.',
      ),
    };
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(body),
          if (request.alreadyHere case final here?) ...[const SizedBox(height: 8), Text(here)],
          const SizedBox(height: 12),
          Text(
            'Waiting for Wi-Fi works while Berea is open. Settings can make it the rule.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _Choice.cancel),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _Choice.wifi),
          child: const Text('Wait for Wi-Fi'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _Choice.now),
          child: const Text('Download now'),
        ),
      ],
    );
  }
}

/// The Settings switch that makes Wi-Fi the rule for downloads. Phones only.
class WifiOnlySetting extends StatelessWidget {
  final DataGuard guard;
  const WifiOnlySetting({super.key, required this.guard});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: guard,
    builder: (context, _) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Download only on Wi-Fi'),
      subtitle: const Text(
        'On mobile data Berea waits for Wi-Fi and does not ask. Commentaries, the lexicon and '
        'topics each show their size first.',
      ),
      value: guard.wifiOnly,
      onChanged: guard.setWifiOnly,
    ),
  );
}
