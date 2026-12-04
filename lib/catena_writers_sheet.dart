import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';

const _sheetHeight = 0.85;

/// Aquinas's Catena Aurea on the Gospels gathers passages of the Fathers and other writers. This
/// lists each writer it quotes, and for any one of them every Gospel passage where they are quoted,
/// so a reader can follow one voice through the four Gospels. [voiceId] opens on one writer.
///
/// [onOpenPassage] shows a passage in the Bible; [onReadCatena] opens the Catena at a passage, on
/// the writer, so their words can be read there.
Future<void> showCatenaWriters(
  BuildContext context,
  AppState s, {
  String? voiceId,
  required void Function(Ref ref) onOpenPassage,
  required void Function(Ref ref, String voiceId) onReadCatena,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: _sheetHeight,
      child: CatenaWritersPanel(
        writers: s.catenaWriters(),
        initialVoice: voiceId,
        onOpenPassage: onOpenPassage,
        onReadCatena: onReadCatena,
      ),
    ),
  );
}

class CatenaWritersPanel extends StatefulWidget {
  final Future<List<CatenaWriter>> writers;
  final String? initialVoice;
  final void Function(Ref ref) onOpenPassage;
  final void Function(Ref ref, String voiceId) onReadCatena;
  const CatenaWritersPanel({
    super.key,
    required this.writers,
    required this.onOpenPassage,
    required this.onReadCatena,
    this.initialVoice,
  });

  @override
  State<CatenaWritersPanel> createState() => _CatenaWritersPanelState();
}

class _CatenaWritersPanelState extends State<CatenaWritersPanel> {
  late String? _voice = widget.initialVoice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: FutureBuilder<List<CatenaWriter>>(
        future: widget.writers,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final writers = snap.data ?? const <CatenaWriter>[];
          if (writers.isEmpty) {
            return Text(
              'The Catena Aurea is not installed. It comes with the core commentaries: open '
              'Settings and download them under Commentaries.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            );
          }
          final chosen = writers.where((w) => w.voice.id == _voice).firstOrNull;
          return chosen == null
              ? _WriterList(writers: writers, onPick: (w) => setState(() => _voice = w.voice.id))
              : _WriterPassages(
                  writer: chosen,
                  onBack: () => setState(() => _voice = null),
                  onOpenPassage: widget.onOpenPassage,
                  onReadCatena: widget.onReadCatena,
                );
        },
      ),
    );
  }
}

String _count(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _plural(int n, String one, [String? many]) =>
    '${_count(n)} ${n == 1 ? one : many ?? '${one}s'}';

String _summary(CatenaWriter w) => [
  ?w.voice.date,
  '${_plural(w.passages, 'passage')} in ${_plural(w.citations.length, 'section')}',
].join(' · ');

class _WriterList extends StatelessWidget {
  final List<CatenaWriter> writers;
  final void Function(CatenaWriter) onPick;
  const _WriterList({required this.writers, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12);
    final total = writers.fold<int>(0, (n, w) => n + w.passages);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Writers in the Catena Aurea', style: TextStyle(fontSize: 22)),
        Text('Thomas Aquinas, tr. John Henry Newman, 1842 · public domain', style: muted),
        const SizedBox(height: 8),
        Text(
          '${_plural(writers.length, 'writer')} and ${_plural(total, 'passage')}, counted on this '
          "phone from the installed text. A passage is a writer's when the Catena prints it under "
          "that writer's name; \"Pseudo-\" writers are counted apart from the writers they are "
          "named after. Dates are as the Catena's own list of authors gives them.",
          style: muted,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: writers.length,
            itemBuilder: (_, i) {
              final w = writers[i];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(w.voice.name),
                subtitle: Text(_summary(w)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onPick(w),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WriterPassages extends StatelessWidget {
  final CatenaWriter writer;
  final VoidCallback onBack;
  final void Function(Ref ref) onOpenPassage;
  final void Function(Ref ref, String voiceId) onReadCatena;
  const _WriterPassages({
    required this.writer,
    required this.onBack,
    required this.onOpenPassage,
    required this.onReadCatena,
  });

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12);
    final name = writer.voice.name;
    // One heading for each Gospel, then the sections in Bible order.
    final rows = <Object>[];
    int? lastBook;
    for (final c in writer.citations) {
      if (c.book != lastBook) {
        lastBook = c.book;
        final inBook = writer.citations.where((x) => x.book == c.book);
        rows.add((
          bookById(c.book).name,
          inBook.fold<int>(0, (n, x) => n + x.passages),
          inBook.length,
        ));
      }
      rows.add(c);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Back to the writers',
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack,
            ),
            Expanded(child: Text(name, style: const TextStyle(fontSize: 22))),
          ],
        ),
        Text(_summary(writer), style: muted),
        const SizedBox(height: 8),
        Text(
          "Every section of the Catena Aurea with a passage the Catena prints under $name's name, in "
          'Bible order. A verse opens in the Bible; the book beside it opens the Catena there, on '
          "$name.",
          style: muted,
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) {
              final row = rows[i];
              if (row case (final String book, final int passages, final int sections)) {
                return Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 2),
                  child: Text(
                    '$book · ${_plural(passages, 'passage')} in ${_plural(sections, 'section')}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                );
              }
              final c = row as CatenaCitation;
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(c.ref.label),
                subtitle: c.passages > 1 ? Text(_plural(c.passages, 'passage')) : null,
                onTap: () => onOpenPassage(c.ref),
                trailing: IconButton(
                  tooltip: 'Read $name in the Catena on ${c.ref.label}',
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: () => onReadCatena(c.ref, writer.voice.id),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
