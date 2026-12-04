import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'commentary_packs.dart';
import 'commentary_sheet.dart';
import 'data_guard.dart';
import 'extras_hint.dart';
import 'interlinear_sheet.dart';

const _cardRadius = 16.0;

/// The pack a new reader is offered first: the shortest way to commentary.
const firstRunPackId = 'core';

/// The verse the first steps open: where the Bible opens the first time.
Ref get firstStepsVerse => Ref(bookById(AppState.firstOpenBook), 1, 1);

/// A new install's two ways into study, above the first chapter: the original words behind a
/// verse, which work at once, and commentaries, which wait for a download the reader chooses and
/// is told the size of. Hidden by its close button; Settings brings it back.
class FirstStepsCard extends StatelessWidget {
  final AppState state;
  const FirstStepsCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state, state.dataGuard]),
    builder: (context, _) => state.firstStepsOn ? _card(context) : const SizedBox.shrink(),
  );

  CommentaryPackSpec get _pack => commentaryPackSpecs.firstWhere((s) => s.id == firstRunPackId);

  Widget _card(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final verse = firstStepsVerse;
    final haveCommentary = hasCommentary(state);
    final progress = state.commentary.progress[_pack.id];
    final waiting = state.dataGuard.isWaiting('commentary:${_pack.id}');
    final size = commentaryPins[_pack.id]?.sizeLabel;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(_cardRadius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'First steps',
                      style: TextStyle(fontWeight: FontWeight.w600, color: scheme.primary),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hide first steps',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => state.setFirstSteps(false),
                  ),
                ],
              ),
              _step(
                context,
                done: state.wordStudyTried,
                icon: Icons.translate,
                title: 'See the Hebrew or Greek behind a word',
                body:
                    'Press and hold a word in any verse. This works without a connection and '
                    'costs no data.',
                action: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () {
                    state.markWordStudyTried();
                    showInterlinear(context, state, verse);
                  },
                  child: Text('Try it on ${verse.label}'),
                ),
              ),
              const SizedBox(height: 8),
              _step(
                context,
                done: haveCommentary,
                icon: Icons.menu_book_outlined,
                title: 'Read what others wrote on a verse',
                body: haveCommentary
                    ? 'Select a verse and tap Commentary, or swipe right on it.'
                    : "Matthew Henry, Jamieson, Fausset and Brown, the Treasury of Scripture "
                          "Knowledge and Aquinas's Catena Aurea on the Gospels. Free. Downloaded "
                          'once${size == null ? '' : ', $size'}, then kept on this phone.',
                action: _commentaryAction(context, haveCommentary, progress, waiting, verse),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _commentaryAction(
    BuildContext context,
    bool haveCommentary,
    double? progress,
    bool waiting,
    Ref verse,
  ) {
    if (haveCommentary) {
      return TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () => showCommentary(context, state, verse),
        child: Text('Open commentary on ${verse.label}'),
      );
    }
    if (progress != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(
          value: progress,
          semanticsLabel: 'Downloading ${_pack.title}',
        ),
      );
    }
    if (waiting) {
      return TextButton(
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () => state.dataGuard.cancelWaiting('commentary:${_pack.id}'),
        child: const Text('Waiting for Wi-Fi. Cancel'),
      );
    }
    return TextButton(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: () => startDownload(
        context,
        state.dataGuard,
        commentaryRequest(state.commentary, _pack, say: (m) => _say(context, m)),
      ),
      child: Text('Download ${_pack.title}'),
    );
  }

  Widget _step(
    BuildContext context, {
    required bool done,
    required IconData icon,
    required String title,
    required String body,
    required Widget action,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, right: 12),
          child: Icon(
            done ? Icons.check_circle : icon,
            size: 20,
            color: done ? scheme.primary : scheme.onSurfaceVariant,
            semanticLabel: done ? 'Done' : null,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(body, style: TextStyle(color: scheme.onSurfaceVariant)),
              action,
            ],
          ),
        ),
      ],
    );
  }

  void _say(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }
}
