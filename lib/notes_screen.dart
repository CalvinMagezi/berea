import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'export.dart';
import 'note_dialog.dart';
import 'notebook_store.dart';
import 'notebooks_screen.dart';
import 'study_store.dart';
import 'settings_sheet.dart';
import 'starter_notebook_screen.dart';
import 'starter_notebooks.dart';
import 'theme.dart';

/// Recent shows this many entries; older ones are in their notebooks.
const recentLimit = 50;
const _refsShown = 2;

/// Notebook [id]'s page, carrying its id so the sidebar can tell which notebook is open.
Route<void> notebookRoute(AppState s, int id) => MaterialPageRoute<void>(
  settings: RouteSettings(name: notebookRouteName, arguments: id),
  builder: (_) => NotebookScreen(state: s, notebookId: id),
);

const notebookRouteName = 'notebook';

/// Opens notebook [id] where the Notes place keeps its pages.
void openNotebook(BuildContext context, AppState s, int id) =>
    Navigator.push(context, notebookRoute(s, id));

/// Follows the Notes place's pages and tells which notebook is open under whatever is on top.
class OpenNotebookObserver extends NavigatorObserver {
  final open = ValueNotifier<int?>(null);
  final _stack = <Route<dynamic>>[];

  void _sync() => open.value =
      _stack.reversed
              .where((r) => r.settings.name == notebookRouteName)
              .firstOrNull
              ?.settings
              .arguments
          as int?;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = _stack.indexOf(oldRoute!);
    if (at < 0 || newRoute == null) return;
    _stack[at] = newRoute;
    _sync();
  }
}

/// Notes: the notebooks in a row, with New, and Recent: notes, kept words, study pages and
/// readings, newest first, each labelled with its notebook.
class NotesScreen extends StatefulWidget {
  final AppState state;
  const NotesScreen({super.key, required this.state});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  var _searching = false;
  var _filter = '';

  /// The entry shown beside the list on a wide screen.
  (Type, int)? _selected;
  var _wide = false;

  AppState get _s => widget.state;

  Future<void> _newNotebook() async {
    final id = await createNotebook(context, _s.notebooks);
    if (id != null && mounted) openNotebook(context, _s, id);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Search notes and readings',
                  isDense: true,
                ),
              )
            : Text(
                'Notes',
                style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 24),
              ),
        actions: [
          IconButton(
            tooltip: _searching ? 'Stop searching' : 'Search notes',
            icon: Icon(_searching ? Icons.close : Icons.find_in_page_outlined),
            onPressed: () => setState(() {
              _searching = !_searching;
              _filter = '';
            }),
          ),
          SettingsButton(state: _s),
          IconButton(
            tooltip: 'Export all as Markdown',
            icon: const Icon(Icons.ios_share),
            onPressed: () => saveMarkdown(
              'berea-notes.md',
              allNotesMarkdown(_s.study, _s.db, _s.settings.translation),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showNoteEditor(context, _s),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Write'),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([_s.notebooks, ?_s.notebooks.progress]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, c) {
            _wide = c.maxWidth >= notesWideBreakpoint;
            final notebooks = _s.notebooks.notebooks();
            final recent = _recent(notebooks);
            final list = _list(notebooks, [for (final (_, tile) in recent) tile]);
            if (!_wide) {
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: contentMaxWidth),
                  child: list,
                ),
              );
            }
            final chosen = recent
                .map((r) => r.$1)
                .where((e) => entryKey(e) == _selected)
                .firstOrNull;
            return ListAndDetail(
              list: list,
              detail: chosen == null
                  ? Center(
                      child: Text(
                        'Choose a note to read it here.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  : EntryDetail(state: _s, entry: chosen, onChanged: () => setState(() {})),
            );
          },
        ),
      ),
    );
  }

  Widget _list(List<Notebook> notebooks, List<Widget> recent) {
    final scheme = Theme.of(context).colorScheme;
    final infos = {for (final n in notebooks) n.id: _NotebookInfo.of(_s, n)};
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
      children: [
        if (!_searching) ...[
          ?_continueReading(),
          const _Header('Notebooks'),
          for (final n in notebooks)
            _NotebookTile(
              notebook: n,
              info: infos[n.id]!,
              written: writtenCount(_s.study, n.id),
              onTap: () => openNotebook(context, _s, n.id),
            ),
          ListTile(
            leading: const Icon(Icons.add),
            title: const Text('New notebook'),
            onTap: _newNotebook,
          ),
          _StarterRow(state: _s, added: {for (final i in infos.values) ...i.starterIds}),
        ],
        const _Header('Recent'),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _filter.isEmpty
                  ? 'Notes you write, words you keep and study pages appear here. Readings are '
                        'in their notebooks. Everything stays on this device.'
                  : 'Nothing matches "$_filter".',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ),
        ...recent,
      ],
    );
  }

  /// The reading opened last and not finished, under its work and part, with how far down the
  /// reader got. Null when there is none.
  Widget? _continueReading() {
    final progress = _s.notebooks.progress;
    final r = progress?.continueReading(_s.notebooks.source);
    final origin = r == null ? null : StarterOrigin.parse(r.origin);
    if (progress == null || r == null || origin == null) return null;
    final place = readingPlace(r.title, origin.section);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Header('Continue reading'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Material(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => openEntryPage(context, _s, r),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        origin.author,
                        place.work,
                        if (place.part.isNotEmpty) place.part,
                      ].join(' · '),
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: place.locator,
                            style: TextStyle(fontWeight: FontWeight.w600, color: scheme.primary),
                          ),
                          if (place.heading.isNotEmpty) TextSpan(text: '  ${place.heading}'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: progress.of(r)?.fraction ?? 0,
                      minHeight: 3,
                      semanticsLabel: 'How far you have read',
                      backgroundColor: scheme.outlineVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool _matches(Iterable<String> fields) =>
      _filter.isEmpty || fields.any((f) => f.toLowerCase().contains(_filter));

  /// Notes and study pages by when they changed. Readings carry no date of their own and a
  /// notebook can hold dozens, so they join the list only while searching.
  List<(Object, Widget)> _recent(List<Notebook> notebooks) {
    final byId = {for (final n in notebooks) n.id: n};
    final dated = <(DateTime, Object, Widget)>[
      for (final (n, nb) in allNotes(_s.study, _s.notebooks))
        if (_matches([n.title, n.text, n.verse?.label ?? '', nb.title]))
          (n.updated, n, _noteTile(n, nb)),
      for (final p in _s.study.studyPages())
        if (byId[p.notebookId] case final nb?)
          if (_matches([p.ref.label, p.observation, nb.title])) (p.updated, p, _pageTile(p, nb)),
      for (final nb in notebooks)
        for (final r in _s.notebooks.sources(nb.id))
          if (_filter.isNotEmpty && r.kind != SourceKind.note && _matches([r.title, nb.title]))
            (nb.updated, r, _readingTile(r, nb)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, entry, tile) in dated.take(recentLimit)) (entry, tile)];
  }

  /// A wide screen shows the entry beside the list; otherwise it opens on its own.
  void _open(Object entry) =>
      _wide ? setState(() => _selected = entryKey(entry)) : openEntryPage(context, _s, entry);

  bool _isSelected(Object entry) => _wide && entryKey(entry) == _selected;

  Widget _noteTile(Note n, Notebook nb) {
    final where = switch (n.verse) {
      final v? => [v.label],
      null => RefParser.parse(n.text).take(_refsShown).map((r) => r.label),
    };
    final detail = n.title.isEmpty
        ? n.text
        : [...where, noteDate(n.updated, short: true)].join(' · ');
    return LabelledTile(
      label: '${noteKind(n)} · ${nb.title}',
      title: noteHeading(n),
      detail: detail,
      selected: _isSelected(n),
      onTap: () => _open(n),
    );
  }

  Widget _pageTile(StudyPageRecord p, Notebook nb) => LabelledTile(
    label: 'Study page · ${nb.title}',
    title: p.ref.label,
    detail: p.observation.isEmpty ? null : 'Observation: ${p.observation}',
    selected: _isSelected(p),
    onTap: () => _open(p),
  );

  Widget _readingTile(NotebookSource r, Notebook nb) => LabelledTile(
    label: 'Reading · ${nb.title}',
    title: r.title,
    detail: [
      StarterOrigin.parse(r.origin)?.shortLabel ?? r.kind.label,
      if (r.pinned) 'Always included',
    ].join(' · '),
    selected: _isSelected(r),
    onTap: () => _open(r),
  );
}

/// What a notebook's row says about what it holds, read from its sources once.
class _NotebookInfo {
  final int passages;
  final int readings;

  /// The starter notebooks this notebook was made from; empty for a notebook of the reader's own.
  final Set<String> starterIds;

  /// How many of its starter readings the reader has finished, and how many there are.
  final int read;
  final int starterReadings;
  const _NotebookInfo(
    this.passages,
    this.readings,
    this.starterIds, {
    this.read = 0,
    this.starterReadings = 0,
  });

  factory _NotebookInfo.of(AppState s, Notebook n) {
    var passages = 0;
    var readings = 0;
    var read = 0;
    var starterReadings = 0;
    final starters = <String>{};
    for (final r in s.notebooks.sources(n.id)) {
      if (StarterOrigin.parse(r.origin)?.notebookId case final id?) {
        starters.add(id);
        starterReadings++;
        if (s.notebooks.progress?.finished(r) ?? false) read++;
      }
      switch (r.kind) {
        case SourceKind.note:
          break;
        case SourceKind.passage:
          passages++;
        default:
          readings++;
      }
    }
    return _NotebookInfo(
      passages,
      readings,
      starters,
      read: read,
      starterReadings: starterReadings,
    );
  }

  bool get starter => starterIds.isNotEmpty;
}

/// One notebook in the list: its whole title, wrapped, and what it holds.
class _NotebookTile extends StatelessWidget {
  final Notebook notebook;
  final _NotebookInfo info;
  final int written;
  final VoidCallback onTap;
  const _NotebookTile({
    required this.notebook,
    required this.info,
    required this.written,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final counts = [
      plural(written, 'note', 'notes'),
      if (info.passages > 0) plural(info.passages, 'passage', 'passages'),
      if (info.readings > 0) plural(info.readings, 'reading', 'readings'),
      if (info.read > 0) '${info.read} of ${info.starterReadings} read',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                info.starter ? Icons.local_library_outlined : Icons.class_outlined,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(notebook.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (info.starter) const StarterBadge(),
                      Text(counts, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// One row that opens the starter catalogue, and says how many starters are still to add. A
/// starter that is already a notebook shows in Notebooks, not here.
class _StarterRow extends StatefulWidget {
  final AppState state;

  /// Ids of the starter notebooks the reader has already added.
  final Set<String> added;
  const _StarterRow({required this.state, required this.added});

  @override
  State<_StarterRow> createState() => _StarterRowState();
}

class _StarterRowState extends State<_StarterRow> {
  late final Future<List<StarterNotebook>> _starters = starterNotebooksLoader();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<StarterNotebook>>(
    future: _starters,
    builder: (context, snap) {
      final starters = snap.data;
      if (starters == null || starters.isEmpty) return const SizedBox.shrink();
      final left = starters.where((n) => !widget.added.contains(n.id)).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 24),
          ListTile(
            leading: const Icon(Icons.local_library_outlined),
            title: const Text('Starter notebooks'),
            subtitle: Text(left == 0 ? 'All added' : '$left to add'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => StarterCatalogueScreen(state: widget.state, starters: starters),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
}
