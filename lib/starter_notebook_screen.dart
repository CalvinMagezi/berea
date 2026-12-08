import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'notebooks_screen.dart';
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

/// A small outlined tag that marks a notebook as made from a starter notebook.
class StarterBadge extends StatelessWidget {
  const StarterBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text('Starter', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
    );
  }
}

/// One author's starter notebooks, in the order the file lists them.
class _AuthorGroup {
  final List<String> authors;
  final List<String> years;
  final String era;
  final List<StarterNotebook> notebooks = [];
  _AuthorGroup(this.authors, this.years, this.era);
}

/// The starter notebooks grouped by who wrote them, so an author's name, dates and era appear
/// once. A notebook of two writers forms a group of its own.
List<_AuthorGroup> _byAuthor(List<StarterNotebook> starters) {
  final groups = <String, _AuthorGroup>{};
  for (final n in starters) {
    final authors = n.authors;
    final group = groups.putIfAbsent(
      authors.join('|'),
      () => _AuthorGroup(authors, [
        for (final a in authors) n.readings.firstWhere((r) => r.author == a).years,
      ], n.readings.first.era),
    );
    group.notebooks.add(n);
  }
  return groups.values.toList();
}

/// Every starter notebook, under its author. A notebook already added says so and opens; the
/// others can be looked at first or added from the row.
class StarterCatalogueScreen extends StatefulWidget {
  final AppState state;
  final List<StarterNotebook> starters;
  const StarterCatalogueScreen({super.key, required this.state, required this.starters});

  @override
  State<StarterCatalogueScreen> createState() => _StarterCatalogueScreenState();
}

class _StarterCatalogueScreenState extends State<StarterCatalogueScreen> {
  final _adding = <String>{};

  Future<void> _add(StarterNotebook n) async {
    setState(() => _adding.add(n.id));
    try {
      await addStarterNotebook(widget.state, n);
    } finally {
      if (mounted) setState(() => _adding.remove(n.id));
    }
  }

  void _look(StarterNotebook n) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => StarterNotebookScreen(state: widget.state, starter: n),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = TextStyle(color: scheme.onSurfaceVariant, height: 1.5);
    return Scaffold(
      appBar: AppBar(title: const Text('Starter notebooks')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: ListenableBuilder(
            listenable: widget.state.notebooks,
            builder: (context, _) {
              final added = addedStarterIds(widget.state);
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                children: [
                  Text(
                    'Quoted whole from the named work. Berea adds no words. They work offline '
                    'and download nothing.',
                    style: dim,
                  ),
                  for (final g in _byAuthor(widget.starters)) ...[
                    const SizedBox(height: 20),
                    Text(
                      g.authors.join(' and '),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                    for (var i = 0; i < g.authors.length; i++)
                      Text(
                        g.authors.length == 1
                            ? '${g.years[i]} · ${eraName(g.era)}'
                            : '${g.authors[i]}, ${g.years[i]}',
                        style: dim,
                      ),
                    if (eraNote(g.era).isNotEmpty) Text(eraNote(g.era), style: dim),
                    for (final n in g.notebooks)
                      _StarterRowTile(
                        starter: n,
                        added: added.contains(n.id),
                        adding: _adding.contains(n.id),
                        onLook: () => _look(n),
                        onAdd: () => _add(n),
                        onOpen: () {
                          final made = starterNotebookMade(widget.state, n);
                          if (made != null) openNotebook(context, widget.state, made.id);
                        },
                      ),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    'Chosen by Berea\'s maintainer, not by CCEL or by the authors. Texts from the '
                    '${widget.starters.first.readings.first.source}, public domain.',
                    style: dim,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StarterRowTile extends StatelessWidget {
  final StarterNotebook starter;
  final bool added;
  final bool adding;
  final VoidCallback onLook;
  final VoidCallback onAdd;
  final VoidCallback onOpen;
  const _StarterRowTile({
    required this.starter,
    required this.added,
    required this.adding,
    required this.onLook,
    required this.onAdd,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: added ? onOpen : onLook,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(starter.title),
                    Text(
                      plural(starter.readings.length, 'reading', 'readings'),
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (added)
            OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.check, size: 18),
              label: const Text('Added'),
            )
          else
            FilledButton.tonal(
              onPressed: adding ? null : onAdd,
              child: Text(adding ? 'Adding' : 'Add'),
            ),
        ],
      ),
    );
  }
}
