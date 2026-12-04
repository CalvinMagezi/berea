import 'package:material_ui/material_ui.dart';

import 'app_update.dart';
import 'data_guard.dart';

/// What the guard says about the size when GitHub did not report one. The app is about 60 MB.
const _sizeUnknown = 'about 60 MB';

/// Names the update while it waits for Wi-Fi.
String updateDownloadKey(ReleaseInfo release) => 'update:${release.version}';

/// A bar at the foot of the page, above the places, when a newer Berea is out. One tap
/// downloads it and opens the installer; Later puts it away until the next release.
///
/// On a Mac, Windows or Linux computer the tap downloads the file, checks it and shows it in the
/// Downloads folder, with the one step left to do in words. Berea does not replace itself there.
///
/// The update is about 58 MB, so the bar says so, and the download goes through the same data
/// guard as a commentary: on mobile data, or on Wi-Fi Android marks as metered, it asks first.
class UpdateBar extends StatelessWidget {
  final UpdateService updates;
  final DataGuard guard;
  const UpdateBar({super.key, required this.updates, required this.guard});

  /// Asks the guard, then downloads. What is already on the phone from an earlier try is not
  /// counted again: the reader is shown only what is left to fetch.
  Future<void> _start(BuildContext context, ReleaseInfo release) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final kept = await updates.keptBytes();
    final total = release.bytes;
    final left = total == null ? null : total - kept;
    // Everything is here already: the installer opens and no data is spent.
    if (left != null && left <= 0) return updates.update();
    if (!context.mounted) return;
    await startDownload(
      context,
      guard,
      DownloadRequest(
        key: updateDownloadKey(release),
        name: 'Berea ${release.version}',
        size: left == null ? _sizeUnknown : megabytes(left),
        alreadyHere: kept > 0
            ? '${megabytes(kept)} of it is already on this phone from an earlier try, so only '
                  'the rest is downloaded.'
            : null,
        run: updates.update,
        say: (m) {
          messenger?.hideCurrentSnackBar();
          messenger?.showSnackBar(SnackBar(content: Text(m)));
        },
      ),
    );
  }

  Future<void> _show(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await updates.show()) return;
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text('Berea could not open the folder. The file is at ${updates.savedAs}.')),
    );
  }

  Future<void> _page(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await updates.showReleasePage()) return;
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text('Berea could not open your browser. The page is ${updates.available?.page ?? releasesPage}.')),
    );
  }

  void _later(ReleaseInfo release) {
    // A download that waits for Wi-Fi must not start after the reader put the bar away.
    guard.cancelWaiting(updateDownloadKey(release));
    updates.later();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([updates, guard]),
    builder: (context, _) {
      final release = updates.available;
      if (release == null || !release.installable) return const SizedBox.shrink();
      final scheme = Theme.of(context).colorScheme;
      final stage = updates.stage;
      final (got, total) = updates.progress;
      final busy = stage == UpdateStage.downloading || stage == UpdateStage.installing;
      final waiting = !busy && guard.isWaiting(updateDownloadKey(release));
      final percent = total == null || total == 0 ? null : (got * 100 ~/ total).clamp(0, 100);
      final size = release.bytes == null ? null : megabytes(release.bytes!);
      final desktop = updates.platform.desktop;
      final text = switch (stage) {
        UpdateStage.downloading =>
          updates.note ??
              (percent == null
                  ? 'Downloading Berea ${release.version}'
                  : 'Downloading Berea ${release.version} · $percent%'),
        UpdateStage.installing => 'Opening the installer',
        UpdateStage.ready =>
          'Berea ${release.version} is downloaded and checked (${release.fileName}). '
              '${updates.platform.nextSteps} Your notes and settings are kept.',
        UpdateStage.failed => updates.failure ?? 'The update did not finish.',
        UpdateStage.idle when waiting =>
          'Waiting for Wi-Fi to download Berea ${release.version}'
              '${size == null ? '' : ' ($size)'}. It starts when this phone is on Wi-Fi and '
              'Berea is open.',
        UpdateStage.idle when updates.paused =>
          'Download paused${percent == null ? '' : ' at $percent%'}. Update continues from there.',
        UpdateStage.idle => 'Berea ${release.version} is available${size == null ? '' : ' · $size'}',
      };
      return Material(
        color: scheme.primaryContainer,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(Icons.system_update_alt, size: 20, color: scheme.onPrimaryContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        text,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (stage == UpdateStage.downloading)
                      TextButton(onPressed: updates.stop, child: const Text('Pause')),
                    if (waiting)
                      TextButton(
                        onPressed: () => guard.cancelWaiting(updateDownloadKey(release)),
                        child: const Text('Cancel'),
                      ),
                    if (stage == UpdateStage.ready) ...[
                      TextButton(onPressed: () => _later(release), child: const Text('Done')),
                      FilledButton(onPressed: () => _show(context), child: const Text('Show file')),
                    ] else if (!busy) ...[
                      TextButton(onPressed: () => _later(release), child: const Text('Later')),
                      // Where Berea cannot fetch the file itself, the release page is the way out.
                      if (desktop && stage == UpdateStage.failed)
                        TextButton(onPressed: () => _page(context), child: const Text('Release page')),
                      if (!waiting)
                        FilledButton(
                          onPressed: () => _start(context, release),
                          child: Text(
                            stage == UpdateStage.failed
                                ? 'Try again'
                                : (updates.paused ? 'Continue' : (desktop ? 'Download' : 'Update')),
                          ),
                        ),
                    ],
                  ],
                ),
                if (stage == UpdateStage.downloading)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 8),
                    child: LinearProgressIndicator(
                      value: total == null || total == 0 ? null : (got / total).clamp(0.0, 1.0),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
