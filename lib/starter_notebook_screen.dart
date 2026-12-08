import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'notes_screen.dart';
import 'starter_notebooks.dart';
import 'theme.dart';

/// What a starter notebook holds, before the reader adds it: who chose it, the Bible passages,
/// and each reading with its author, era and a link to the full text.
class StarterNotebookScreen extends StatefulWidget {
  final AppState state;
  final StarterNotebook starter;
  const StarterNotebookScreen({super.key, required this.state, required this.starter});

  @override
  State<StarterNotebookScreen> createState() => _StarterNotebookScreenState();
}

class _StarterNotebookScreenState extends State<StarterNotebookScreen> {
  var _adding = false;

  StarterNotebook get _n => widget.starter;

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      final id = await addStarterNotebook(widget.state, _n);
      if (!mounted) return;
      Navigator.pop(context);
      openNotebook(context, widget.state, id);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = TextStyle(color: scheme.onSurfaceVariant, height: 1.5);
    return ListenableBuilder(
      listenable: widget.state.notebooks,
      builder: (context, _) {
        final made = starterNotebookMade(widget.state, _n);
        return Scaffold(
          appBar: AppBar(title: Text(_n.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: contentMaxWidth),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  Text(_n.about, style: const TextStyle(height: 1.5)),
                  const SizedBox(height: 8),
                  Text(_n.selector, style: dim),
                  const SizedBox(height: 4),
                  Text(
                    'Everything in it is quoted whole from the named work. Berea adds no words. '
                    'It works offline and downloads nothing.',
                    style: dim,
                  ),
                  const SizedBox(height: 16),
                  if (made != null)
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        openNotebook(context, widget.state, made.id);
                      },
                      icon: const Icon(Icons.class_outlined),
                      label: const Text('Open your notebook'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: _adding ? null : _add,
                      icon: _adding
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.add),
                      label: Text(_adding ? 'Adding' : 'Add to my notebooks'),
                    ),
                  if (_n.passages.isNotEmpty) ...[
                    const _Heading('Bible passages'),
                    Text('${_n.passages.join(', ')}, in your reading translation.', style: dim),
                  ],
                  const _Heading('Readings'),
                  for (final r in _n.readings)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.title),
                      subtitle: Text('${r.author}, ${r.years} · ${eraName(r.era)}'),
                    ),
                  const _Heading('Source'),
                  Text(
                    'Texts from the ${_n.readings.first.source}, public domain. Each reading '
                    'opens with its author, translation and a link to the full text.',
                    style: dim,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 20, 0, 4),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 1.2,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

/// The top of a starter reading's page: author, work and section, translation, where the text
/// came from, and its link, which can be copied.
class StarterSourceHeader extends StatelessWidget {
  final StarterOrigin origin;
  final String title;
  const StarterSourceHeader({super.key, required this.origin, required this.title});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant, height: 1.5);
    return Container(
      key: const ValueKey('starter-source'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${origin.author}, ${origin.years}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(eraNote(origin.era), style: dim),
          const SizedBox(height: 6),
          Text(title, style: dim),
          Text('Translation: ${origin.translation}', style: dim),
          Text(
            'Text from the Christian Classics Ethereal Library (ccel.org), public domain.',
            style: dim,
          ),
          const SizedBox(height: 6),
          SelectableText(origin.url, style: dim),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: origin.url));
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Link copied.')));
                }
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy link to the full text'),
            ),
          ),
        ],
      ),
    );
  }
}
