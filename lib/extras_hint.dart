import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'settings_sheet.dart';

const commentaryHint =
    'No commentaries are downloaded yet. They are free, and add what Matthew Henry, Barnes and '
    'others wrote on each passage.';
const searchCommentaryHint =
    'No commentaries are downloaded yet, so none were searched. They are free, and add what '
    'Matthew Henry, Barnes and others wrote on each passage.';
const listenCommentaryHint =
    'The deep dive can quote commentators once commentaries are downloaded. They are free.';
const searchTopicsHint =
    "Nave's Topical Bible and Torrey's New Topical Textbook list the passages on a subject, "
    'such as fear or work. They are free, about 4 MB.';
const searchTopicsOfVerseHint =
    "Nave's Topical Bible and Torrey's New Topical Textbook list the topics that cite a verse, "
    'such as John 3:16. They are free, about 4 MB.';
const searchTopicsOfVerseUpdateHint =
    'The topics you downloaded earlier cannot list the topics that cite a verse, or the topics '
    'that share a topic\'s passages. The new file is free, about 4 MB, and replaces the old one.';
const lexiconHint =
    'The complete Greek lexicon gives the full entry for every New Testament word. It is free, '
    'about 9 MB.';

/// Whether any commentary pack is installed.
bool hasCommentary(AppState s) => s.commentary.library.modules().isNotEmpty;

/// A quiet line saying what an optional download would add, with a button to it in Settings.
class ExtrasHint extends StatelessWidget {
  final AppState state;
  final SettingsPart part;
  final String text;
  final String button;
  const ExtrasHint({
    super.key,
    required this.state,
    required this.part,
    required this.text,
    this.button = 'Download in Settings',
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 8),
            child: Icon(Icons.download_outlined, size: 18, color: scheme.onSurfaceVariant),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => showSettingsSheet(context, state, show: part),
                  child: Text(button),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
