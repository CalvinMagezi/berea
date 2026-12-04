import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pinned_download.dart';

/// Where the newest release is published. Berea asks this one address, sends nothing about the
/// reader, and only on Android, where it can install what it finds.
const latestReleaseUrl = 'https://api.github.com/repos/CalvinMagezi/berea/releases/latest';

/// The file every release carries under this one name.
const updateAssetName = 'berea-android-arm64.apk';

const _updateKeyOn = 'updateCheckOn';
const _updateKeyLast = 'updateCheckedAt';
const _updateKeyDismissed = 'updateDismissed';

/// The shortest wait between two checks made when Berea opens.
const updateCheckEvery = Duration(hours: 24);

/// Past this size a download is refused, so a wrong file can never fill the disk. The app is
/// about 60 MB.
const updateMaxBytes = 200 * 1024 * 1024;

const _updateKeyRelease = 'updateRelease';
const _updateKeyBusy = 'updateBusy';

const _checkTimeout = Duration(seconds: 10);

/// How long a download may go without a single byte before that try is given up and retried.
const _downloadTimeout = Duration(seconds: 45);

/// How many times one tap on Update tries the download. Each try continues from the bytes the
/// last one saved, so on a connection that keeps dropping the tries add up instead of starting over.
const updateAttempts = 5;
const _appChannel = MethodChannel('berea/app');

/// A version such as `0.9.1` or `0.9.0-rc1`. A release candidate comes before its release.
class AppVersion implements Comparable<AppVersion> {
  final int major;
  final int minor;
  final int patch;

  /// The text after the dash, or null for a full release.
  final String? pre;
  const AppVersion(this.major, this.minor, this.patch, [this.pre]);

  /// Reads `1.2.3`, `v1.2.3`, `1.2.3+4` and `1.2.3-rc1`; null for anything else.
  static AppVersion? tryParse(String text) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+.*)?$').firstMatch(text.trim());
    if (m == null) return null;
    return AppVersion(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), m[4]);
  }

  @override
  int compareTo(AppVersion o) {
    for (final (a, b) in [(major, o.major), (minor, o.minor), (patch, o.patch)]) {
      if (a != b) return a.compareTo(b);
    }
    if (pre == o.pre) return 0;
    if (pre == null) return 1;
    if (o.pre == null) return -1;
    return _comparePre(pre!, o.pre!);
  }

  /// `rc2` before `rc10`: numbers inside the label are compared as numbers.
  static int _comparePre(String a, String b) {
    final pa = RegExp(r'\d+|\D+').allMatches(a).map((m) => m[0]!).toList();
    final pb = RegExp(r'\d+|\D+').allMatches(b).map((m) => m[0]!).toList();
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final x = int.tryParse(pa[i]);
      final y = int.tryParse(pb[i]);
      final c = x != null && y != null ? x.compareTo(y) : pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return pa.length.compareTo(pb.length);
  }

  @override
  bool operator ==(Object other) => other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, pre);

  @override
  String toString() => '$major.$minor.$patch${pre == null ? '' : '-$pre'}';
}

/// The newest release, as far as Berea needs it.
class ReleaseInfo {
  final AppVersion version;
  final Uri apk;

  /// The SHA-256 GitHub published for the file. Without one the file is not downloaded: what
  /// arrives has to be exactly what was released.
  final String? sha256;
  final int? bytes;
  const ReleaseInfo({required this.version, required this.apk, this.sha256, this.bytes});

  bool get installable => sha256 != null;

  String toJson() =>
      jsonEncode({'version': version.toString(), 'apk': apk.toString(), 'sha256': sha256, 'bytes': bytes});

  /// Reads what [toJson] wrote; null for anything that is not a release Berea would have accepted.
  static ReleaseInfo? tryFromJson(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map<String, Object?>) return null;
      final version = AppVersion.tryParse('${j['version']}');
      final apk = Uri.tryParse('${j['apk']}');
      final sha = j['sha256'];
      if (version == null || apk == null || apk.scheme != 'https' || apk.host != 'github.com') return null;
      if (sha is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
      return ReleaseInfo(
        version: version,
        apk: apk,
        sha256: sha,
        bytes: j['bytes'] is int ? j['bytes'] as int : null,
      );
    } on Object {
      return null;
    }
  }
}

/// The release in [body], GitHub's answer for `releases/latest`; null when it has no version Berea
/// reads or no Android file.
ReleaseInfo? parseLatestRelease(String body) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (json is! Map<String, Object?>) return null;
  final version = AppVersion.tryParse('${json['tag_name']}');
  if (version == null) return null;
  final assets = json['assets'];
  if (assets is! List) return null;
  for (final a in assets) {
    if (a is! Map<String, Object?> || a['name'] != updateAssetName) continue;
    final url = Uri.tryParse('${a['browser_download_url']}');
    if (url == null || url.scheme != 'https' || url.host != 'github.com') return null;
    final digest = '${a['digest']}';
    final sha = digest.startsWith('sha256:') ? digest.substring(7).toLowerCase() : null;
    return ReleaseInfo(
      version: version,
      apk: url,
      sha256: sha != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null,
      bytes: a['size'] is int ? a['size'] as int : null,
    );
  }
  return null;
}

enum UpdateStage { idle, downloading, installing, failed }

/// Fetches [url] into [part], continuing what an earlier try saved, and leaves it there once it
/// matches [sha256]. Tests replace it; [downloadPinnedResumable] is the real one.
typedef UpdateFetch = Future<void> Function(
  Uri url,
  File part, {
  required String sha256,
  required int maxBytes,
  required Duration timeout,
  ByteProgress? onProgress,
  Future<void>? stop,
});

/// Looks for a newer Berea, downloads it when asked, and hands it to the system installer. All
/// of it is on Android only; elsewhere nothing is ever requested.
///
/// Nothing in here ends the app. Whatever goes wrong, [stage] becomes [UpdateStage.failed] with a
/// [failure] in plain words, and Update tries again, continuing from the bytes already saved.
class UpdateService extends ChangeNotifier {
  final SharedPreferences prefs;
  final bool supported;
  final Future<AppVersion?> Function() currentVersion;
  final http.Client Function() newClient;
  final DateTime Function() now;
  final Future<Directory> Function() cacheDir;
  final Future<String?> Function(String path) install;
  final Future<bool> Function() canInstall;
  final Future<void> Function() requestInstall;
  final UpdateFetch download;
  final Future<void> Function(Duration) pause;

  UpdateService(
    this.prefs, {
    bool? supported,
    Future<AppVersion?> Function()? currentVersion,
    http.Client Function()? newClient,
    DateTime Function()? now,
    Future<Directory> Function()? cacheDir,
    Future<String?> Function(String path)? install,
    Future<bool> Function()? canInstall,
    Future<void> Function()? requestInstall,
    UpdateFetch? download,
    Future<void> Function(Duration)? pause,
  }) : supported = supported ?? (!kIsWeb && Platform.isAndroid),
       currentVersion = currentVersion ?? _installedVersion,
       newClient = newClient ?? http.Client.new,
       now = now ?? DateTime.now,
       cacheDir = cacheDir ?? getTemporaryDirectory,
       install = install ?? _installApk,
       canInstall = canInstall ?? _canInstallApks,
       requestInstall = requestInstall ?? _requestInstallPermission,
       download = download ?? downloadPinnedResumable,
       pause = pause ?? Future<void>.delayed;

  /// Whether Berea looks when it opens. On until the reader turns it off.
  bool get checkOnOpen => prefs.getBool(_updateKeyOn) ?? true;

  Future<void> setCheckOnOpen(bool on) async {
    await prefs.setBool(_updateKeyOn, on);
    if (!on) _available = null;
    notifyListeners();
  }

  ReleaseInfo? _available;

  /// A newer release the reader has not put off, if one was found.
  ReleaseInfo? get available {
    final a = _available;
    if (a == null || prefs.getString(_updateKeyDismissed) == a.version.toString()) return null;
    return a;
  }

  var _stage = UpdateStage.idle;
  UpdateStage get stage => _stage;

  /// Bytes received and the size, while downloading.
  (int, int?) progress = (0, null);

  /// What went wrong, in words the reader can use, while [stage] is failed.
  String? failure;

  /// A line about a try that went wrong and will be repeated, while [stage] is downloading.
  String? note;

  /// Whether the reader stopped a download that is kept, so Update continues it.
  bool paused = false;

  Completer<void>? _stop;
  final _tick = Stopwatch();

  void _set(UpdateStage s) {
    _stage = s;
    notifyListeners();
  }

  /// Picks the release found on an earlier day back up. Android may end Berea at any moment, and
  /// it does so when the reader allows installing apps, so the bar must not wait for the next
  /// day's look to come back.
  Future<void> restore() async {
    if (!supported || !checkOnOpen || _available != null) return;
    final text = prefs.getString(_updateKeyRelease);
    if (text == null) return;
    final release = ReleaseInfo.tryFromJson(text);
    final mine = await currentVersion();
    if (release == null || mine == null || release.version.compareTo(mine) <= 0) {
      await prefs.remove(_updateKeyRelease);
      await prefs.remove(_updateKeyBusy);
      return;
    }
    _available = release;
    if (prefs.getString(_updateKeyBusy) == release.version.toString()) {
      failure = 'Berea closed while it was updating. What was downloaded is kept, so Try again continues from there.';
      _stage = UpdateStage.failed;
    }
    await prefs.remove(_updateKeyBusy);
    notifyListeners();
  }

  /// Looks once when Berea opens, if the reader allows it and a day has passed.
  Future<void> checkWhenOpened() async {
    if (!supported || !checkOnOpen) return;
    await restore();
    final last = prefs.getInt(_updateKeyLast);
    if (last != null && now().millisecondsSinceEpoch - last < updateCheckEvery.inMilliseconds) {
      return;
    }
    await check();
  }

  /// Looks now. Returns a sentence saying what was found, for the Settings button.
  Future<String> check() async {
    if (!supported) return 'Updates from inside Berea are for Android.';
    final client = newClient();
    try {
      final r = await client
          .get(Uri.parse(latestReleaseUrl), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(_checkTimeout);
      if (r.statusCode != 200) return 'Berea could not reach the release page just now.';
      await prefs.setInt(_updateKeyLast, now().millisecondsSinceEpoch);
      final release = parseLatestRelease(r.body);
      final mine = await currentVersion();
      if (release == null || mine == null) return 'Berea could not read the release page.';
      if (release.version.compareTo(mine) <= 0) {
        _available = null;
        await prefs.remove(_updateKeyRelease);
        notifyListeners();
        return 'Berea $mine is the newest version.';
      }
      _available = release;
      if (release.installable) await prefs.setString(_updateKeyRelease, release.toJson());
      notifyListeners();
      return release.installable
          ? 'Berea ${release.version} is ready to download.'
          : 'Berea ${release.version} is out, but this release has no checksum, so it is not installed from here.';
    } on Object catch (e) {
      debugPrint('The update check failed: $e');
      return 'Berea could not reach the release page just now.';
    } finally {
      client.close();
    }
  }

  /// How much of the available update is already on the phone from an earlier try: its partial
  /// file, or the whole file once it arrived. Nothing is read from the network, so a reader can
  /// be told what a download still costs before it starts.
  Future<int> keptBytes() async {
    final release = _available;
    if (release == null) return 0;
    try {
      final file = '${(await cacheDir()).path}/updates/Berea-${release.version}.apk';
      for (final path in [file, '$file.part']) {
        final f = File(path);
        if (f.existsSync()) return f.lengthSync();
      }
    } on Object catch (e) {
      debugPrint('Could not read how much of the update is kept: $e');
    }
    return 0;
  }

  /// Puts the bar away until a newer release than this one comes out.
  Future<void> later() async {
    final a = _available;
    if (a != null) await prefs.setString(_updateKeyDismissed, a.version.toString());
    notifyListeners();
  }

  /// Stops a download in progress and keeps what arrived; Update continues it.
  void stop() {
    final s = _stop;
    if (s != null && !s.isCompleted) s.complete();
  }

  /// Checks that Android lets Berea install, downloads the update, and opens the system
  /// installer. The system asks the reader to confirm and only installs a file signed with the
  /// same key as the app it replaces.
  ///
  /// The download keeps what has arrived, tries again by itself when the connection drops, and
  /// continues from there on the next tap, so a slow or broken connection costs time and not data.
  Future<void> update() async {
    final release = _available;
    if (release == null || !release.installable) return;
    if (_stage == UpdateStage.downloading || _stage == UpdateStage.installing) return;
    failure = null;
    note = null;
    paused = false;
    progress = (0, release.bytes);
    _stop = Completer<void>();
    _tick
      ..reset()
      ..start();
    _set(UpdateStage.downloading);
    // If Android ends the app before this is done, the next launch says so.
    await prefs.setString(_updateKeyBusy, release.version.toString());
    try {
      // Before the download, not after it: allowing installs sends the reader to a system screen,
      // and Android may restart Berea when they come back.
      if (!await canInstall()) {
        await requestInstall();
        failure = 'Allow Berea to install apps in the screen that opened, then tap Update again.';
        _set(UpdateStage.failed);
        return;
      }
      final file = await _fetch(release);
      note = null;
      _set(UpdateStage.installing);
      final outcome = await install(file.path);
      if (outcome == 'needsPermission') {
        failure = 'Allow Berea to install apps in the screen that opened, then tap Update again.';
        _set(UpdateStage.failed);
        return;
      }
      _set(UpdateStage.idle);
    } on DownloadStopped {
      note = null;
      paused = true;
      _set(UpdateStage.idle);
    } on Object catch (e) {
      debugPrint('The update failed: $e');
      note = null;
      failure = explainUpdateFailure(e);
      if (e is PlatformException && e.code == 'bad_file') await _forget();
      _set(UpdateStage.failed);
    } finally {
      _stop = null;
      await prefs.remove(_updateKeyBusy);
    }
  }

  Future<File> _fetch(ReleaseInfo release) async {
    final dir = Directory('${(await cacheDir()).path}/updates');
    await dir.create(recursive: true);
    final file = File('${dir.path}/Berea-${release.version}.apk');
    final part = File('${file.path}.part');
    // What other versions left behind is no use; this version's own file and part are kept.
    for (final old in dir.listSync()) {
      if (old is File && !old.path.startsWith(file.path)) old.deleteSync();
    }
    if (file.existsSync()) {
      // A download that finished before Berea was closed.
      if (await hashCheck(file, release.sha256!)) return file;
      file.deleteSync();
    }
    var damaged = false;
    for (var attempt = 1; ; attempt++) {
      try {
        await download(
          release.apk,
          part,
          sha256: release.sha256!,
          maxBytes: updateMaxBytes,
          timeout: _downloadTimeout,
          onProgress: (received, total) {
            progress = (received, total ?? release.bytes);
            // A few times a second is plenty for a bar; a rebuild for every chunk is not.
            if (_tick.elapsedMilliseconds >= 250) {
              _tick.reset();
              notifyListeners();
            }
          },
          stop: _stop?.future,
        );
        await part.rename(file.path);
        discardPart(part);
        return file;
      } on DownloadStopped {
        rethrow;
      } on DownloadDamaged {
        // The part did not hash right and has been removed, so one more try starts clean.
        if (damaged) rethrow;
        damaged = true;
      } on Object catch (e) {
        if (!isTransientDownloadError(e) || attempt >= updateAttempts) rethrow;
        note = 'Connection lost. Trying again (${attempt + 1} of $updateAttempts)';
        notifyListeners();
        await pause(Duration(seconds: 2 << (attempt - 1)));
        if (_stop?.isCompleted ?? false) throw const DownloadStopped();
        note = null;
      }
    }
  }

  Future<void> _forget() async {
    try {
      final dir = Directory('${(await cacheDir()).path}/updates');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } on Object catch (e) {
      debugPrint('Could not clear the update folder: $e');
    }
  }
}

/// Whether a download that ended with [e] is worth trying again: the connection dropped or the
/// server was busy, as opposed to the file being gone or the phone being full.
bool isTransientDownloadError(Object e) {
  if (e is TimeoutException || e is SocketException || e is http.ClientException) return true;
  if (e is TlsException) return true;
  if (e is HttpException) {
    final m = RegExp(r'HTTP (\d{3})').firstMatch(e.message);
    final code = m == null ? null : int.parse(m[1]!);
    return code == null || code >= 500 || code == 408 || code == 429;
  }
  return false;
}

/// What to tell the reader about a failed update, in words they can act on. The kind of error is
/// added in brackets so a report of it says what happened.
String explainUpdateFailure(Object e) {
  final kind = e is PlatformException ? e.code : e.runtimeType.toString();
  final String what;
  if (e is DownloadDamaged || e is FormatException) {
    what = 'The download did not match the published file, so it was not installed. Try again.';
  } else if (e is PlatformException && e.code == 'no_installer') {
    what = 'This phone has no installer Berea can open. Download the update from the Berea release page instead.';
  } else if (e is PlatformException && e.code == 'bad_file') {
    what = 'The downloaded file could not be opened. Try again and it will be fetched fresh.';
  } else if (e is PlatformException || e is MissingPluginException) {
    what = 'Android would not open the installer. Try again.';
  } else if (e is FileSystemException && (e.osError?.errorCode == 28)) {
    what = 'There is not enough free space on the phone for the update. Free some space and try again.';
  } else if (e is FileSystemException) {
    what = 'Berea could not save the update on the phone. Try again.';
  } else if (isTransientDownloadError(e)) {
    what = 'The connection kept dropping. What arrived is kept, so Try again continues from there.';
  } else {
    what = 'The update did not finish. Try again.';
  }
  return '$what ($kind)';
}

Future<AppVersion?> _installedVersion() async =>
    AppVersion.tryParse((await PackageInfo.fromPlatform()).version);

Future<bool> _canInstallApks() async => await _appChannel.invokeMethod<bool>('canInstallApks') ?? false;

/// Opens the system screen where the reader allows Berea to install apps.
Future<void> _requestInstallPermission() => _appChannel.invokeMethod<void>('requestInstallPermission');

/// Hands [path] to Android's installer. Returns `needsPermission` when the reader first has to
/// allow Berea to install apps, which opens the screen for it.
Future<String?> _installApk(String path) => _appChannel.invokeMethod<String>('installApk', {'path': path});
