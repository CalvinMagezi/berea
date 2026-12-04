import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'keep_sheet.dart';
import 'theme.dart';

/// Longer comments show this much, with the rest a tap away, so a whole-book preface never
/// has to lay out inside the sheet.
const commentaryPreviewChars = 1200;
const _sheetHeight = 0.85;

/// What the installed public domain commentaries say on [ref], each under its title, author
/// and licence. Book and chapter introductions are folded away at the end, open when
/// [openIntroductions] says the reader came for one.
Future<void> showCommentary(
  BuildContext context,
  AppState s,
  Ref ref, {
  bool openIntroductions = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => FractionallySizedBox(
      heightFactor: _sheetHeight,
      child: CommentaryPanel(
        library: s.commentary.library,
        passage: ref,
        openIntroductions: openIntroductions,
        onKeep: (title, body, verse) =>
            showKeepSheet(ctx, s, title: title, body: body, verse: verse),
      ),
    ),
  );
}

/// Files a comment, titled and attributed, in a notebook.
typedef KeepComment = void Function(String title, String body, Ref verse);

class CommentaryPanel extends StatelessWidget {
  final CommentaryLibrary library;
  final Ref passage;

  /// Null hides Keep on each comment.
  final KeepComment? onKeep;

  /// Shows the introductions open, for a reader who came to one.
  final bool openIntroductions;
  const CommentaryPanel({
    super.key,
    required this.library,
    required this.passage,
    this.onKeep,
    this.openIntroductions = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = passage.verseStart ?? 1;
    final entries = library.forRange(
      passage.book.id,
      passage.chapter,
      first,
      passage.verseEnd ?? first,
    );
    final intros = library.introductions(passage.book.id, passage.chapter);
    final modules = {for (final m in library.modules()) m.id: m};
    final byModule = <String, List<CommentaryEntry>>{};
    for (final e in entries) {
      byModule.putIfAbsent(e.module, () => []).add(e);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            passage.label,
            style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 22),
          ),
          Text(
            'Commentary, public domain, on this device',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                if (library.isEmpty)
                  _Muted(
                    'No commentaries are installed. They are optional: open Settings and '
                    'download them under Commentaries.',
                  )
                else if (entries.isEmpty)
                  _Muted('The installed commentaries have nothing on this passage.'),
                for (final e in byModule.entries)
                  _ModuleComments(
                    module: modules[e.key],
                    moduleId: e.key,
                    entries: e.value,
                    verse: passage.verseStart,
                    onKeep: onKeep,
                  ),
                if (intros.isNotEmpty)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    initiallyExpanded: openIntroductions,
                    title: const Text('Introductions'),
                    children: [
                      for (final e in intros) ...[
                        _Label(_introLabel(modules[e.module], e)),
                        _CommentText(text: e.text, title: _introLabel(modules[e.module], e)),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _introLabel(CommentaryModule? m, CommentaryEntry e) {
    final where = e.chapter == 0 ? passage.book.name : '${passage.book.name} ${e.chapter}';
    return '${m?.title ?? e.module}, on $where';
  }
}

class _ModuleComments extends StatelessWidget {
  final CommentaryModule? module;
  final String moduleId;
  final List<CommentaryEntry> entries;

  /// The first verse the reader asked about; null when the passage is a whole chapter.
  final int? verse;
  final KeepComment? onKeep;
  const _ModuleComments({
    required this.module,
    required this.moduleId,
    required this.entries,
    this.verse,
    this.onKeep,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = module;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(m?.title ?? moduleId, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (m != null)
            Text(
              '${m.author} · ${m.licence}',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          const SizedBox(height: 6),
          if (moduleId == catenaModuleId)
            _CatenaEntries(module: m, entries: entries, onKeep: onKeep)
          else
            for (final e in entries)
              _EntryComment(
                entry: e,
                title: '${m?.title ?? moduleId}, ${_rangeLabel(e)}',
                keepTitle: '${m?.title ?? moduleId} on ${_rangeLabel(e)}',
                attribution: m == null ? null : '${m.author} · ${m.licence}',
                verse: verse,
                onKeep: onKeep,
              ),
        ],
      ),
    );
  }
}

/// The module id of Aquinas's Catena Aurea, whose comments are split by the writer quoted.
const catenaModuleId = 'Catena';

Ref _range(CommentaryEntry e) => Ref(bookById(e.book), e.chapter, e.verseStart, e.verseEnd);

String _rangeLabel(CommentaryEntry e) => _range(e).label;

Widget _keepButton(KeepComment keep, String title, String body, Ref verse) => Align(
  alignment: Alignment.centerLeft,
  child: TextButton.icon(
    style: TextButton.styleFrom(padding: EdgeInsets.zero),
    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
    label: const Text('Keep in a notebook'),
    onPressed: () => keep(title, body, verse),
  ),
);

/// One comment on the passage. When it covers verses before the one asked about and a paragraph
/// opens by naming that verse, the comment opens there, marked, with the paragraphs before it a
/// tap away and the rest after it; the position is stated, nothing else is said about it.
class _EntryComment extends StatefulWidget {
  final CommentaryEntry entry;
  final String title;
  final String keepTitle;
  final String? attribution;
  final int? verse;
  final KeepComment? onKeep;
  const _EntryComment({
    required this.entry,
    required this.title,
    required this.keepTitle,
    required this.attribution,
    required this.verse,
    required this.onKeep,
  });

  @override
  State<_EntryComment> createState() => _EntryCommentState();
}

class _EntryCommentState extends State<_EntryComment> {
  bool _earlier = false;

  /// Where the comment names the verse asked about, when that is not at its start.
  VersePosition? _position() {
    final e = widget.entry;
    final v = widget.verse;
    if (v == null || e.isIntroduction || v <= e.verseStart || v > e.verseEnd) return null;
    final found = paragraphNamingVerse(e.text, e.chapter, v);
    return found == null || found.index == 0 ? null : found;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = widget.entry;
    final position = _position();
    final keep = widget.onKeep;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Label(_rangeLabel(e)),
          if (position != null)
            Text(position.label, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          if (position == null)
            _CommentText(text: e.text, title: widget.title)
          else
            _AnchoredText(
              text: e.text,
              position: position,
              title: widget.title,
              showEarlier: _earlier,
              onToggleEarlier: () => setState(() => _earlier = !_earlier),
            ),
          if (keep != null)
            _keepButton(
              keep,
              widget.keepTitle,
              [e.text, ?widget.attribution].join('\n\n'),
              _range(e),
            ),
        ],
      ),
    );
  }
}

/// A comment from the paragraph that names the verse, which carries a bar in the margin. The
/// paragraphs before it open on a tap; the ones after it run to the preview length, then "Read all".
class _AnchoredText extends StatelessWidget {
  final String text;
  final VersePosition position;
  final String title;
  final bool showEarlier;
  final VoidCallback onToggleEarlier;
  const _AnchoredText({
    required this.text,
    required this.position,
    required this.title,
    required this.showEarlier,
    required this.onToggleEarlier,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paragraphs = commentaryParagraphs(text);
    final from = position.index;
    var budget = commentaryPreviewChars;
    var cut = false;
    final shown = <Widget>[];
    for (var i = from; i < paragraphs.length; i++) {
      final p = paragraphs[i];
      if (budget <= 0) {
        cut = true;
        break;
      }
      final fits = p.length <= budget;
      budget -= p.length;
      final body = SelectableText(
        fits ? p : '${p.substring(0, p.length + budget).trimRight()}…',
        style: readingStyle(context),
      );
      shown.add(
        i == from
            ? _MarkedParagraph(color: scheme.primary, child: body)
            : Padding(padding: const EdgeInsets.only(top: 8), child: body),
      );
      if (!fits) {
        cut = true;
        break;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: onToggleEarlier,
          child: Text(
            showEarlier
                ? 'Hide what comes before it'
                : from == 1
                ? 'Show the paragraph before it'
                : 'Show the $from paragraphs before it',
          ),
        ),
        if (showEarlier)
          for (final p in paragraphs.take(from))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SelectableText(p, style: readingStyle(context)),
            ),
        ...shown,
        if (cut)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _openFullComment(
              context,
              title,
              text,
              startAt: from,
              positionLabel: position.label,
            ),
            child: const Text('Read all'),
          ),
      ],
    );
  }
}

class _MarkedParagraph extends StatelessWidget {
  final Color color;
  final Widget child;
  const _MarkedParagraph({required this.color, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 10),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: color, width: 3)),
    ),
    child: child,
  );
}

/// The Catena Aurea on a passage, one block for each writer Aquinas quotes. The Catena's own list
/// of authors names them; a label it does not list stays with the passage before it. A row of
/// writers, with how many passages each has, shows one voice at a time.
class _CatenaEntries extends StatefulWidget {
  final CommentaryModule? module;
  final List<CommentaryEntry> entries;
  final KeepComment? onKeep;
  const _CatenaEntries({required this.module, required this.entries, this.onKeep});

  @override
  State<_CatenaEntries> createState() => _CatenaEntriesState();
}

class _CatenaEntriesState extends State<_CatenaEntries> {
  String? _only;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final split = [for (final e in widget.entries) (e, splitCatena(e.text))];
    final voices = catenaVoices([for (final s in split) ...s.$2]);
    final only = voices.any((v) => v.$1.id == _only) ? _only : null;
    var dated = false;
    final blocks = <Widget>[];
    for (final (e, parts) in split) {
      final visible = [
        for (final p in parts)
          if (only == null || p.voice?.id == only) p,
      ];
      if (visible.isEmpty) continue;
      dated = dated || visible.any((p) => p.voice?.date != null);
      blocks
        ..add(_Label(_rangeLabel(e)))
        ..addAll([for (final p in visible) _catenaPart(e, p)])
        ..add(const SizedBox(height: 10));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (voices.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('All'),
                  selected: only == null,
                  onSelected: (_) => setState(() => _only = null),
                ),
                for (final (voice, count) in voices)
                  ChoiceChip(
                    label: Text('${voice.name} · $count'),
                    selected: only == voice.id,
                    onSelected: (_) => setState(() => _only = only == voice.id ? null : voice.id),
                  ),
              ],
            ),
          ),
        ...blocks,
        if (dated)
          Text(
            "Dates as the Catena's own list of authors gives them.",
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }

  Widget _catenaPart(CommentaryEntry e, CatenaPart part) {
    final scheme = Theme.of(context).colorScheme;
    final m = widget.module;
    final range = _rangeLabel(e);
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final voice = part.voice;
    switch (part.kind) {
      case CatenaKind.lead:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SelectableText(
            part.text,
            style: readingStyle(context).copyWith(
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      case CatenaKind.link:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SelectableText(
            '${part.label}: ${part.text}',
            style: readingStyle(context).copyWith(color: scheme.onSurfaceVariant),
          ),
        );
      case CatenaKind.quotation:
        final keep = widget.onKeep;
        final name = voice?.name ?? part.label ?? '';
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (voice?.date case final date?) TextSpan(text: ' · $date', style: muted),
                  ],
                ),
              ),
              if (part.label != null && part.label != name) Text(part.label!, style: muted),
              const SizedBox(height: 4),
              _CommentText(text: part.text, title: '${m?.title ?? catenaModuleId}, $name, $range'),
              if (keep != null)
                _keepButton(
                  keep,
                  '${m?.title ?? catenaModuleId}, $name, on $range',
                  [
                    '${part.label}:\n${part.text}',
                    if (m != null) '${m.author} · ${m.licence}',
                  ].join('\n\n'),
                  _range(e),
                ),
            ],
          ),
        );
    }
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary));
}

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant));
}

/// A comment, cut to a preview when long; the whole text opens on its own page.
class _CommentText extends StatelessWidget {
  final String text;
  final String title;
  const _CommentText({required this.text, required this.title});

  @override
  Widget build(BuildContext context) {
    if (text.length <= commentaryPreviewChars) return SelectableText(text, style: readingStyle(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${text.substring(0, commentaryPreviewChars).trimRight()}…', style: readingStyle(context)),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => _openFullComment(context, title, text),
          child: const Text('Read all'),
        ),
      ],
    );
  }
}

/// Opens the whole of a comment on its own page, at paragraph [startAt] (counted from 0) with a bar
/// in the margin when it is given, and the paragraphs before it above, a scroll away.
Future<void> _openFullComment(
  BuildContext context,
  String title,
  String text, {
  int? startAt,
  String? positionLabel,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          _FullComment(title: title, text: text, startAt: startAt, positionLabel: positionLabel),
    ),
  );
}

class _FullComment extends StatelessWidget {
  final String title;
  final String text;
  final int? startAt;

  /// Where [startAt] sits in the comment, stated beside the bar.
  final String? positionLabel;
  const _FullComment({required this.title, required this.text, this.startAt, this.positionLabel});

  static const _start = ValueKey('comment-start');

  @override
  Widget build(BuildContext context) {
    final paragraphs = commentaryParagraphs(text);
    final from = (startAt ?? 0).clamp(0, paragraphs.isEmpty ? 0 : paragraphs.length - 1);
    final marked = startAt != null && from > 0;
    final color = Theme.of(context).colorScheme.primary;
    Widget paragraph(int i) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SelectableText(paragraphs[i], style: readingStyle(context)),
    );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: CustomScrollView(
            // The list grows up from the paragraph that names the verse and down from it, so it
            // opens there with the earlier paragraphs above.
            center: _start,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                sliver: SliverList.builder(
                  itemCount: from,
                  itemBuilder: (_, i) => paragraph(from - 1 - i),
                ),
              ),
              SliverPadding(
                key: _start,
                padding: EdgeInsets.fromLTRB(20, from == 0 ? 12 : 0, 20, 40),
                sliver: SliverList.builder(
                  itemCount: paragraphs.length - from,
                  itemBuilder: (_, i) {
                    final index = from + i;
                    if (!(marked && i == 0)) return paragraph(index);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MarkedParagraph(
                        color: color,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (positionLabel != null)
                              Text(
                                positionLabel!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            SelectableText(paragraphs[index], style: readingStyle(context)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
