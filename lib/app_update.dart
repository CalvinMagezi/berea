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

/// Where the newest release is published. Berea asks this one address and sends nothing about
/// the reader. It asks on Android, Mac, Windows and Linux; iPhone updates through the App Store.
const latestReleaseUrl = 'https://api.github.com/repos/CalvinMagezi/berea/releases/latest';

/// Where every release is listed; the way out when a download cannot be made from inside Berea.
final releasesPage = Uri.parse('https://github.com/CalvinMagezi/berea/releases/latest');

/// The Android file every release carries under this one name.
const updateAssetName = 'berea-android-arm64.apk';

/// The app an update is for. Android installs what it downloads. A computer is only handed the
/// checked file, shown in its folder: Berea does not replace itself, because the Mac app is not
/// notarized and Windows has no signing here, so the reader finishes the install in the system's
/// own way and nothing is run that they did not open.
enum UpdatePlatform {
  android('Android', 'phone', 'apk'),
  macos('Mac', 'Mac', 'zip'),
  windows('Windows', 'computer', 'zip'),
  linux('Linux', 'computer', 'tar.gz');

  /// How the release's file for this system is named in the reader's words.
  final String label;

  /// What the device is called in a sentence such as "not enough free space on the …".
  final String device;
  final String extension;
  const UpdatePlatform(this.label, this.device, this.extension);

  bool get desktop => this != android;

  /// The file of a release for [v]. Android's name never changes, because CI builds and checks it
  /// with the release. A computer's file carries the version, so a release that has no build of
  /// its own for this system (the Mac zip is carried forward from an older release) offers
  /// nothing instead of an old build that would be offered again after it was installed.
  String assetFor(AppVersion v) => switch (this) {
    android => updateAssetName,
    macos => 'berea-$v-macos.zip',
    windows => 'berea-$v-windows-x64.zip',
    linux => 'berea-$v-linux-x64.tar.gz',
  };

  /// What to do with the file once it is in the Downloads folder.
  String get nextSteps => switch (this) {
    android => '',
    macos => 'Quit Berea, open the zip, and drag Berea into Applications to replace the old one.',
    windows => 'Close Berea, unzip it, and open berea.exe from the new folder.',
    linux => 'Close Berea, unpack it, and run berea from the new folder.',
  };

  /// The system Berea is running on, or null where it does not update itself (iPhone, the web).
  static UpdatePlatform? get current {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return android;
    if (Platform.isMacOS) return macos;
    if (Platform.isWindows) return windows;
    if (Platform.isLinux) return linux;
    return null;
  }
}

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

  /// The file for this system, such as the APK or the Mac zip.
  final Uri file;

  /// The release's own page, where the reader can get the file by hand when Berea cannot.
  final Uri page;

  /// The SHA-256 GitHub published for the file. Without one the file is not downloaded: what
  /// arrives has to be exactly what was released.
  final String? sha256;
  final int? bytes;
  ReleaseInfo({required this.version, required this.file, Uri? page, this.sha256, this.bytes})
    : page = page ?? releasesPage;

  bool get installable => sha256 != null;

  /// The file's name as the release has it, such as `berea-0.9.1-macos.zip`.
  String get fileName => file.pathSegments.last;

  String toJson() => jsonEncode({
    'version': version.toString(),
    'file': file.toString(),
    'page': page.toString(),
    'sha256': sha256,
    'bytes': bytes,
  });

  /// Reads what [toJson] wrote; null for anything that is not a release Berea would have accepted.
  /// A release stored by 0.9.0, which kept the Android file under `apk`, is read too.
  static ReleaseInfo? tryFromJson(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map<String, Object?>) return null;
      final version = AppVersion.tryParse('${j['version']}');
      final file = Uri.tryParse('${j['file'] ?? j['apk']}');
      final sha = j['sha256'];
      if (version == null || file == null || !_isGithub(file)) return null;
      if (sha is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) return null;
      final page = Uri.tryParse('${j['page']}');
      return ReleaseInfo(
        version: version,
        file: file,
        page: page != null && _isGithub(page) ? page : null,
        sha256: sha,
        bytes: j['bytes'] is int ? j['bytes'] as int : null,
      );
    } on Object {
      return null;
    }
  }
}

bool _isGithub(Uri u) => u.scheme == 'https' && u.host == 'github.com';

/// The version a release says it is, or null when [body] is not a release Berea reads. Used to say
/// "a newer Berea is out, but not for this system yet" when [parseLatestRelease] finds no file.
AppVersion? latestVersionOf(String body) {
  try {
    final json = jsonDecode(body);
    return json is Map<String, Object?> ? AppVersion.tryParse('${json['tag_name']}') : null;
  } on FormatException {
    return null;
  }
}

/// The release in [body], GitHub's answer for `releases/latest`, with the file for [platform]; null
/// when it has no version Berea reads or no file for that system.
ReleaseInfo? parseLatestRelease(String body, {UpdatePlatform platform = UpdatePlatform.android}) {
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
  final want = platform.assetFor(version);
  final page = Uri.tryParse('${json['html_url']}');
  for (final a in assets) {
    if (a is! Map<String, Object?> || a['name'] != want) continue;
    final url = Uri.tryParse('${a['browser_download_url']}');
    if (url == null || !_isGithub(url)) return null;
    final digest = '${a['digest']}';
    final sha = digest.startsWith('sha256:') ? digest.substring(7).toLowerCase() : null;
    return ReleaseInfo(
      version: version,
      file: url,
      page: page != null && _isGithub(page) ? page : null,
      sha256: sha != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ? sha : null,
      bytes: a['size'] is int ? a['size'] as int : null,
    );
  }
  return null;
}

/// Where an update is. [ready] is a computer's: the checked file is in the Downloads folder.
enum UpdateStage { idle, downloading, installing, ready, failed }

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

/// Looks for a newer Berea and downloads it when asked. On Android it hands the file to the system
/// installer. On a Mac, Windows or Linux it saves the checked file in the Downloads folder and shows
/// it there, and the reader finishes in the usual way. Elsewhere nothing is ever requested.
///
/// Nothing in here ends the app. Whatever goes wrong, [stage] becomes [UpdateStage.failed] with a
/// [failure] in plain words, and Update tries again, continuing from the bytes already saved.
class UpdateService extends ChangeNotifier {
  final SharedPreferences prefs;
  final bool supported;
  final UpdatePlatform platform;
  final Future<AppVersion?> Function() currentVersion;
  final http.Client Function() newClient;
  final DateTime Function() now;
  final Future<Directory> Function() cacheDir;
  final Future<String?> Function(String path) install;
  final Future<bool> Function() canInstall;
  final Future<void> Function() requestInstall;
  final UpdateFetch download;
  final Future<void> Function(Duration) pause;

  /// The Downloads folder, where a computer's update is saved; null when there is none.
  final Future<Directory?> Function() downloadsDir;

  /// Shows a saved file in the Finder, File Explorer or file manager.
  final Future<void> Function(String path) reveal;

  /// Opens a web page in the reader's browser.
  final Future<void> Function(Uri page) openPage;

  UpdateService(
    this.prefs, {
    bool? supported,
    UpdatePlatform? platform,
    Future<AppVersion?> Function()? currentVersion,
    http.Client Function()? newClient,
    DateTime Function()? now,
    Future<Directory> Function()? cacheDir,
    Future<String?> Function(String path)? install,
    Future<bool> Function()? canInstall,
    Future<void> Function()? requestInstall,
    UpdateFetch? download,
    Future<void> Function(Duration)? pause,
    Future<Directory?> Function()? downloadsDir,
    Future<void> Function(String path)? reveal,
    Future<void> Function(Uri page)? openPage,
  }) : supported = supported ?? UpdatePlatform.current != null,
       // A test that only says it is supported is Android, which is what these tests were first.
       platform = platform ?? (supported == null ? UpdatePlatform.current : null) ?? UpdatePlatform.android,
       currentVersion = currentVersion ?? _installedVersion,
       newClient = newClient ?? http.Client.new,
       now = now ?? DateTime.now,
       cacheDir = cacheDir ?? getTemporaryDirectory,
       install = install ?? _installApk,
       canInstall = canInstall ?? _canInstallApks,
       requestInstall = requestInstall ?? _requestInstallPermission,
       download = download ?? downloadPinnedResumable,
       pause = pause ?? Future<void>.delayed,
       downloadsDir = downloadsDir ?? _downloadsFolder,
       reveal = reveal ?? revealInFileManager,
       openPage = openPage ?? openInBrowser;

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

  /// Where a computer's update was saved, once [stage] is [UpdateStage.ready].
  String? savedAs;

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
    if (!supported) return 'Updates from inside Berea are for Android, Mac, Windows and Linux.';
    final client = newClient();
    try {
      final r = await client
          .get(Uri.parse(latestReleaseUrl), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(_checkTimeout);
      if (r.statusCode != 200) return 'Berea could not reach the release page just now.';
      await prefs.setInt(_updateKeyLast, now().millisecondsSinceEpoch);
      final release = parseLatestRelease(r.body, platform: platform);
      final mine = await currentVersion();
      if (release == null && mine != null) {
        // A release that has no file for this system, as the Mac zip is when only Android was
        // built for it. Say which case it is rather than offer an older build or call it unreadable.
        final out = latestVersionOf(r.body);
        if (out != null) {
          _available = null;
          await prefs.remove(_updateKeyRelease);
          notifyListeners();
          return out.compareTo(mine) > 0
              ? 'Berea $out is out, but it has no ${platform.label} download yet. Look again later.'
              : 'Berea $mine is the newest version.';
        }
      }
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
      final file = '${(await cacheDir()).path}/updates/${_cacheName(release)}';
      for (final path in [file, '$file.part']) {
        final f = File(path);
        if (f.existsSync()) return f.lengthSync();
      }
      // A computer's file already saved in Downloads is all of it.
      final saved = await _savedCopy(release);
      if (saved != null && saved.lengthSync() == release.bytes) return saved.lengthSync();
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

  /// Downloads the update and checks it against the published SHA-256. On Android it first
  /// checks that Android lets Berea install, then opens the system installer, which asks the
  /// reader to confirm and only installs a file signed with the same key as the app it replaces.
  /// On a computer the checked file is saved in the Downloads folder and shown there.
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
    savedAs = null;
    progress = (0, release.bytes);
    _stop = Completer<void>();
    _tick
      ..reset()
      ..start();
    _set(UpdateStage.downloading);
    // If Android ends the app before this is done, the next launch says so.
    await prefs.setString(_updateKeyBusy, release.version.toString());
    try {
      if (platform.desktop) {
        // The checked file may already be in Downloads from an earlier tap; then nothing is fetched.
        final saved = await _savedCopy(release, check: true) ?? await _save(await _fetch(release), release);
        note = null;
        savedAs = saved.path;
        _set(UpdateStage.ready);
        await show();
        return;
      }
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
      failure = explainUpdateFailure(e, platform: platform);
      if (e is PlatformException && e.code == 'bad_file') await _forget();
      _set(UpdateStage.failed);
    } finally {
      _stop = null;
      await prefs.remove(_updateKeyBusy);
    }
  }

  /// Shows the saved file in the system's file manager. False when it could not be shown, in which
  /// case the bar already names where the file is.
  Future<bool> show() async {
    final path = savedAs;
    if (path == null) return false;
    try {
      await reveal(path);
      return true;
    } on Object catch (e) {
      debugPrint('Could not show the update: $e');
      return false;
    }
  }

  /// Opens this release's page in the reader's browser, for when Berea cannot fetch the file itself.
  Future<bool> showReleasePage() async {
    try {
      await openPage(_available?.page ?? releasesPage);
      return true;
    } on Object catch (e) {
      debugPrint('Could not open the release page: $e');
      return false;
    }
  }

  /// The release's file as saved in Downloads, or null when it is not there. With [check] the file
  /// must also match the published SHA-256, so a half-copied or changed file is never shown as an
  /// update; [keptBytes] only needs to know it is there.
  Future<File?> _savedCopy(ReleaseInfo release, {bool check = false}) async {
    if (!platform.desktop) return null;
    try {
      final dir = await downloadsDir();
      if (dir == null) return null;
      final f = File('${dir.path}/${release.fileName}');
      if (!f.existsSync()) return null;
      if (check && !await hashCheck(f, release.sha256!)) return null;
      return f;
    } on Object catch (e) {
      debugPrint('Could not look in the Downloads folder: $e');
      return null;
    }
  }

  /// Moves the checked [file] from the cache into Downloads under the release's own name, and
  /// returns it there. Without a Downloads folder it stays where it is. It arrives whole or not at
  /// all, so what is shown in Downloads is always a complete, checked file.
  Future<File> _save(File file, ReleaseInfo release) async {
    final dir = await downloadsDir();
    if (dir == null) return file;
    await dir.create(recursive: true);
    final target = File('${dir.path}/${release.fileName}');
    final tmp = File('${target.path}.part');
    if (tmp.existsSync()) tmp.deleteSync();
    await file.copy(tmp.path);
    if (target.existsSync()) target.deleteSync();
    await tmp.rename(target.path);
    file.deleteSync();
    return target;
  }

  String _cacheName(ReleaseInfo release) => 'Berea-${release.version}.${platform.extension}';

  Future<File> _fetch(ReleaseInfo release) async {
    final dir = Directory('${(await cacheDir()).path}/updates');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${_cacheName(release)}');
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
          release.file,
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
String explainUpdateFailure(Object e, {UpdatePlatform platform = UpdatePlatform.android}) {
  final kind = e is PlatformException ? e.code : e.runtimeType.toString();
  final device = platform.device;
  final String what;
  if (e is DownloadDamaged || e is FormatException) {
    what = platform.desktop
        ? 'The download did not match the published file, so it was not kept. Try again.'
        : 'The download did not match the published file, so it was not installed. Try again.';
  } else if (e is PlatformException && e.code == 'no_installer') {
    what = 'This phone has no installer Berea can open. Download the update from the Berea release page instead.';
  } else if (e is PlatformException && e.code == 'bad_file') {
    what = 'The downloaded file could not be opened. Try again and it will be fetched fresh.';
  } else if (e is PlatformException || e is MissingPluginException) {
    what = 'Android would not open the installer. Try again.';
  } else if (e is FileSystemException && (e.osError?.errorCode == 28 || e.osError?.errorCode == 112)) {
    // 28 is "no space left" on Android, the Mac and Linux; 112 is the same on Windows.
    what = 'There is not enough free space on the $device for the update. Free some space and try again.';
  } else if (e is FileSystemException) {
    what = 'Berea could not save the update on the $device. Try again.';
  } else if (isTransientDownloadError(e)) {
    what = 'The connection kept dropping. What arrived is kept, so Try again continues from there.';
  } else {
    what = 'The update did not finish. Try again.';
  }
  return '$what ($kind)';
}

/// The reader's Downloads folder, or null where the system has none.
Future<Directory?> _downloadsFolder() async {
  try {
    return await getDownloadsDirectory();
  } on Object {
    return null;
  }
}

/// Shows [path] selected in the Finder, File Explorer or the file manager. Throws when the system
/// says it could not; the caller keeps the file and names its place.
Future<void> revealInFileManager(String path) async {
  final ProcessResult r;
  if (Platform.isMacOS) {
    r = await Process.run('open', ['-R', path]);
  } else if (Platform.isWindows) {
    // Explorer answers 1 even when it worked, so its exit code says nothing.
    await Process.run('explorer.exe', ['/select,${path.replaceAll('/', '\\')}']);
    return;
  } else {
    r = await Process.run('xdg-open', [File(path).parent.path]);
  }
  if (r.exitCode != 0) throw ProcessException('open', [path], '${r.stderr}'.trim(), r.exitCode);
}

/// Opens [page] in the reader's browser. Only the release page is ever passed in.
Future<void> openInBrowser(Uri page) async {
  final ProcessResult r;
  if (Platform.isMacOS) {
    r = await Process.run('open', [page.toString()]);
  } else if (Platform.isWindows) {
    r = await Process.run('rundll32', ['url.dll,FileProtocolHandler', page.toString()]);
  } else {
    r = await Process.run('xdg-open', [page.toString()]);
  }
  if (r.exitCode != 0) throw ProcessException('open', [page.toString()], '${r.stderr}'.trim(), r.exitCode);
}

Future<AppVersion?> _installedVersion() async =>
    AppVersion.tryParse((await PackageInfo.fromPlatform()).version);

Future<bool> _canInstallApks() async => await _appChannel.invokeMethod<bool>('canInstallApks') ?? false;

/// Opens the system screen where the reader allows Berea to install apps.
Future<void> _requestInstallPermission() => _appChannel.invokeMethod<void>('requestInstallPermission');

/// Hands [path] to Android's installer. Returns `needsPermission` when the reader first has to
/// allow Berea to install apps, which opens the screen for it.
Future<String?> _installApk(String path) => _appChannel.invokeMethod<String>('installApk', {'path': path});
