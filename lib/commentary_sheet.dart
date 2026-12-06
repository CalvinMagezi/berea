import 'dart:async' show unawaited;
import 'dart:math' show min;

import 'package:berea_harness/berea_harness.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'catena_writers_sheet.dart';
import 'keep_sheet.dart';
import 'theme.dart';

// The whole-chapter page shares this file's private widgets: the comment texts, their links and
// the Catena blocks.
part 'chapter_commentary_screen.dart';

/// Longer comments show this much, with the rest a tap away, so a whole-book preface never
/// has to lay out inside the sheet.
const commentaryPreviewChars = 1200;
const _sheetHeight = 0.85;

/// What the installed public domain commentaries say on [ref], each under its title, author
/// and licence. Book and chapter introductions are folded away at the end, open when
/// [openIntroductions] says the reader came for one. [onlyModule] shows one work alone, and
/// [voice] opens the Catena Aurea on one of the writers it quotes.
///
/// A Scripture reference a comment prints opens the Bible at that verse.
Future<void> showCommentary(
  BuildContext context,
  AppState s,
  Ref ref, {
  bool openIntroductions = false,
  String? onlyModule,
  String? voice,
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
        onlyModule: onlyModule,
        voice: voice,
        onKeep: (title, body, verse) =>
            showKeepSheet(ctx, s, title: title, body: body, verse: verse),
        onOpenPassage: (r) => openPassageInBible(ctx, s, r),
        verseExists: s.verseExists,
        onWriters: (id) => showCatenaWriters(
          ctx,
          s,
          voiceId: id,
          onOpenPassage: (r) => openPassageInBible(ctx, s, r),
          onReadCatena: (r, voice) =>
              showCommentary(ctx, s, r, onlyModule: catenaModuleId, voice: voice),
        ),
      ),
    ),
  );
}

/// Closes every sheet and page above the Bible and shows [ref] there, so a reference in a comment
/// takes the reader to the verse itself.
void openPassageInBible(BuildContext context, AppState s, Ref ref) {
  Navigator.of(context).popUntil((route) => route.isFirst);
  s.openInReader(ref);
}

/// Opens the Bible at a passage a comment names.
typedef OpenPassage = void Function(Ref ref);

/// What the sheet's texts need to make a printed reference a link, kept above them so a comment
/// opened on its own page links the same way.
class _Links extends InheritedWidget {
  final OpenPassage? open;

  /// Whether a passage is in the Bible; a reference that is not stays plain text.
  final bool Function(Ref)? exists;

  /// Opens the list of where a writer of the Catena is quoted: all writers when the id is null.
  final void Function(String? voiceId)? writers;
  const _Links({
    required this.open,
    required this.exists,
    required this.writers,
    required super.child,
  });

  static _Links? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Links>();

  @override
  bool updateShouldNotify(_Links old) =>
      open != old.open || exists != old.exists || writers != old.writers;
}

/// Where a comment sits, so a list of references without books can be read in its own book.
class _Source {
  final String module;
  final Book book;
  final int chapter;
  const _Source(this.module, this.book, this.chapter);

  factory _Source.of(CommentaryEntry e) => _Source(e.module, bookById(e.book), e.chapter);

  @override
  bool operator ==(Object other) =>
      other is _Source &&
      other.module == module &&
      other.book.id == book.id &&
      other.chapter == chapter;

  @override
  int get hashCode => Object.hash(module, book.id, chapter);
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

  /// Shows this work alone, with no introductions.
  final String? onlyModule;

  /// Opens the Catena Aurea on this writer: the id [CatenaVoice.id] gives.
  final String? voice;

  /// Null leaves every reference a comment prints as plain text.
  final OpenPassage? onOpenPassage;

  /// Whether a passage is in the Bible. A reference that is not stays plain text.
  final bool Function(Ref)? verseExists;

  /// Null hides the way into the list of where each Catena writer is quoted.
  final void Function(String? voiceId)? onWriters;
  const CommentaryPanel({
    super.key,
    required this.library,
    required this.passage,
    this.onKeep,
    this.openIntroductions = false,
    this.onlyModule,
    this.voice,
    this.onOpenPassage,
    this.verseExists,
    this.onWriters,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = passage.verseStart ?? 1;
    final only = onlyModule;
    final entries = [
      for (final e in library.forRange(
        passage.book.id,
        passage.chapter,
        first,
        passage.verseEnd ?? first,
      ))
        if (only == null || e.module == only) e,
    ];
    final intros = only == null ? library.introductions(passage.book.id, passage.chapter) : [];
    final modules = {for (final m in library.modules()) m.id: m};
    final byModule = <String, List<CommentaryEntry>>{};
    for (final e in entries) {
      byModule.putIfAbsent(e.module, () => []).add(e);
    }
    return _Links(
      open: onOpenPassage,
      exists: verseExists,
      writers: onWriters,
      child: Padding(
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
                      verseEnd: passage.verseEnd ?? passage.verseStart,
                      voice: voice,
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
                          _CommentText(
                            text: e.text,
                            title: _introLabel(modules[e.module], e),
                            source: _Source.of(e),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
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

  /// The last verse the reader asked about; null when the passage is a whole chapter.
  final int? verseEnd;

  /// The Catena writer to open on, when this is the Catena.
  final String? voice;
  final KeepComment? onKeep;
  const _ModuleComments({
    required this.module,
    required this.moduleId,
    required this.entries,
    this.verse,
    this.verseEnd,
    this.voice,
    this.onKeep,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = module;
    final first = verse, last = verseEnd;
    // A comment that runs past the verses asked about is on a longer passage, of which they are
    // one part. Those on the verses themselves come first; the longer ones are shown whole when
    // they are all the work has, and folded away when the work has something nearer.
    bool longer(CommentaryEntry e) =>
        first != null && last != null && (e.verseStart < first || e.verseEnd > last);
    final near = [
      for (final e in entries)
        if (!longer(e)) e,
    ];
    final far = [
      for (final e in entries)
        if (longer(e)) e,
    ];
    Widget entryView(CommentaryEntry e) => _EntryComment(
      entry: e,
      title: '${m?.title ?? moduleId}, ${_rangeLabel(e)}',
      keepTitle: '${m?.title ?? moduleId} on ${_rangeLabel(e)}',
      attribution: m == null ? null : '${m.author} · ${m.licence}',
      verse: verse,
      onKeep: onKeep,
      coverNote: longer(e)
          ? 'One comment on verses ${e.verseStart}-${e.verseEnd}. Where it is on '
                '${first == last ? 'verse $first' : 'verses $first-$last'} is not marked in the text.'
          : null,
    );
    final linked = _Links.maybeOf(context)?.open != null;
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
          if (linked && moduleId == treasuryModuleId)
            Text(
              'A reference opens in the Bible. A chapter and verse with no book name is read in the '
              'book before it in its list, as the Treasury prints them.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          const SizedBox(height: 6),
          if (moduleId == catenaModuleId)
            _CatenaEntries(module: m, entries: entries, voice: voice, onKeep: onKeep)
          else ...[
            for (final e in near) entryView(e),
            if (near.isEmpty) for (final e in far) entryView(e),
            if (near.isNotEmpty && far.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Also in a comment on ${far.map(_rangeLabel).join(', ')}',
                  style: const TextStyle(fontSize: 14),
                ),
                children: [for (final e in far) entryView(e)],
              ),
          ],
        ],
      ),
    );
  }
}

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

  /// When given, the verse heading opens the Bible at the comment's first verse.
  final VoidCallback? onOpenVerse;

  /// Said under the heading of a comment on more verses than were asked about, when the text
  /// itself does not say which part is on them.
  final String? coverNote;
  const _EntryComment({
    required this.entry,
    required this.title,
    required this.keepTitle,
    required this.attribution,
    required this.verse,
    required this.onKeep,
    this.onOpenVerse,
    this.coverNote,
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
          _Label(_rangeLabel(e), onOpen: widget.onOpenVerse),
          if (position != null)
            Text(position.label, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
          else if (widget.coverNote case final note?)
            Text(note, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          if (position == null)
            _CommentText(text: e.text, title: widget.title, source: _Source.of(e))
          else
            _AnchoredText(
              text: e.text,
              source: _Source.of(e),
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
  final _Source source;
  final VersePosition position;
  final String title;
  final bool showEarlier;
  final VoidCallback onToggleEarlier;
  const _AnchoredText({
    required this.text,
    required this.source,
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
      final body = _LinkedText(p, source: source, limit: fits ? null : p.length + budget);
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
              child: _LinkedText(p, source: source),
            ),
        ...shown,
        if (cut)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _openFullComment(
              context,
              title,
              text,
              source,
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

  /// The writer whose passages show alone at first.
  final String? voice;
  final KeepComment? onKeep;
  const _CatenaEntries({required this.module, required this.entries, this.voice, this.onKeep});

  @override
  State<_CatenaEntries> createState() => _CatenaEntriesState();
}

class _CatenaEntriesState extends State<_CatenaEntries> {
  late String? _only = widget.voice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final split = [for (final e in widget.entries) (e, splitCatena(e.text))];
    final voices = catenaVoices([for (final s in split) ...s.$2]);
    final only = voices.any((v) => v.$1.id == _only) ? _only : null;
    final writers = _Links.maybeOf(context)?.writers;
    final chosen = only == null ? null : voices.firstWhere((v) => v.$1.id == only).$1;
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
        ..addAll([
          for (final p in visible)
            _CatenaPartView(module: widget.module, entry: e, part: p, onKeep: widget.onKeep),
        ])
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
        if (writers != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              spacing: 12,
              children: [
                if (chosen != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    icon: const Icon(Icons.format_list_bulleted, size: 18),
                    label: Text('Every passage of ${chosen.name}'),
                    onPressed: () => writers(chosen.id),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: const Icon(Icons.groups_outlined, size: 18),
                  label: const Text('Where each writer is quoted'),
                  onPressed: () => writers(null),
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
}

/// One passage of the Catena Aurea on a verse: the verse as it prints it, a link between writers,
/// or a named writer's quotation, which carries Keep.
class _CatenaPartView extends StatelessWidget {
  final CommentaryModule? module;
  final CommentaryEntry entry;
  final CatenaPart part;
  final KeepComment? onKeep;
  const _CatenaPartView({
    required this.module,
    required this.entry,
    required this.part,
    required this.onKeep,
  });

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final scheme = Theme.of(context).colorScheme;
    final m = module;
    final range = _rangeLabel(e);
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final voice = part.voice;
    switch (part.kind) {
      case CatenaKind.lead:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _LinkedText(
            part.text,
            source: _Source.of(e),
            style: readingStyle(context).copyWith(
              fontStyle: FontStyle.italic,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      case CatenaKind.link:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _LinkedText(
            '${part.label}: ${part.text}',
            source: _Source.of(e),
            style: readingStyle(context).copyWith(color: scheme.onSurfaceVariant),
          ),
        );
      case CatenaKind.quotation:
        final keep = onKeep;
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
              _CommentText(
                text: part.text,
                title: '${m?.title ?? catenaModuleId}, $name, $range',
                source: _Source.of(e),
              ),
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

  /// When given, the label is a button that opens the verse it names in the Bible.
  final VoidCallback? onOpen;
  const _Label(this.text, {this.onOpen});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final label = Text(text, style: TextStyle(fontSize: 12, color: color));
    final open = onOpen;
    if (open == null) return label;
    return Semantics(
      button: true,
      label: 'Open $text in the Bible',
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _headingTap),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color),
              ),
              const SizedBox(width: 4),
              Icon(Icons.north_east, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// The least height of a verse heading that opens the Bible, so it is a fair target for a thumb.
const _headingTap = 40.0;

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant));
}

/// How far past a cut a preview reads for references.
const _readPastCut = 80;

/// A comment, cut to a preview when long; the whole text opens on its own page.
class _CommentText extends StatelessWidget {
  final String text;
  final String title;
  final _Source source;
  const _CommentText({required this.text, required this.title, required this.source});

  @override
  Widget build(BuildContext context) {
    if (text.length <= commentaryPreviewChars) return _LinkedText(text, source: source);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LinkedText(text, source: source, limit: commentaryPreviewChars, selectable: false),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => _openFullComment(context, title, text, source),
          child: const Text('Read all'),
        ),
      ],
    );
  }
}

/// A comment's text with each Scripture reference it prints made a link to the verse.
///
/// The text is shown as written: a reference is underlined where it stands, never replaced, and
/// the passage it opens is the label a screen reader speaks. With a [limit] the text is cut there
/// with an ellipsis, and a reference the cut runs through is left plain, because half of one names
/// a different verse.
class _LinkedText extends StatefulWidget {
  final String text;
  final _Source source;
  final int? limit;
  final bool selectable;
  final TextStyle? style;
  const _LinkedText(
    this.text, {
    required this.source,
    this.limit,
    this.selectable = true,
    this.style,
  });

  @override
  State<_LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<_LinkedText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _release() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _release();
    final scope = _Links.maybeOf(context);
    final style = widget.style ?? readingStyle(context);
    final open = scope?.open;
    final limit = widget.limit;
    final cut = limit != null && widget.text.length > limit;
    final shown = cut ? widget.text.substring(0, limit).trimRight() : widget.text;
    final links = open == null
        ? const <ScriptureLink>[]
        : [
            // A cut comment reads a little past the cut, so a reference the cut runs through is
            // seen whole, and left plain, instead of being read as a shorter one.
            for (final l in commentaryLinks(
              cut
                  ? widget.text.substring(0, min(widget.text.length, limit + _readPastCut))
                  : widget.text,
              module: widget.source.module,
              book: widget.source.book,
              chapter: widget.source.chapter,
              exists: scope!.exists,
            ))
              if (l.end <= shown.length) l,
          ];
    if (links.isEmpty) {
      final text = cut ? '$shown…' : shown;
      return widget.selectable
          ? SelectableText(text, style: style)
          : Text(text, style: style);
    }
    final color = Theme.of(context).colorScheme.primary;
    final spans = <InlineSpan>[];
    var at = 0;
    for (final l in links) {
      if (l.start > at) spans.add(TextSpan(text: shown.substring(at, l.start)));
      final recognizer = TapGestureRecognizer()..onTap = () => open!(l.ref);
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: shown.substring(l.start, l.end),
          semanticsLabel: 'Open ${l.ref.label} in the Bible',
          recognizer: recognizer,
          mouseCursor: SystemMouseCursors.click,
          style: TextStyle(
            color: color,
            decoration: TextDecoration.underline,
            decorationColor: color,
          ),
        ),
      );
      at = l.end;
    }
    if (at < shown.length) spans.add(TextSpan(text: shown.substring(at)));
    if (cut) spans.add(const TextSpan(text: '…'));
    final root = TextSpan(children: spans);
    return widget.selectable
        ? SelectableText.rich(root, style: style)
        : Text.rich(root, style: style);
  }
}

/// Opens the whole of a comment on its own page, at paragraph [startAt] (counted from 0) with a bar
/// in the margin when it is given, and the paragraphs before it above, a scroll away.
Future<void> _openFullComment(
  BuildContext context,
  String title,
  String text,
  _Source source, {
  int? startAt,
  String? positionLabel,
}) {
  // The page is a route of its own, below the sheet's inherited widgets, so it carries them.
  final links = _Links.maybeOf(context);
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _Links(
        open: links?.open,
        exists: links?.exists,
        writers: links?.writers,
        child: _FullComment(
          title: title,
          text: text,
          source: source,
          startAt: startAt,
          positionLabel: positionLabel,
        ),
      ),
    ),
  );
}

class _FullComment extends StatelessWidget {
  final String title;
  final String text;
  final _Source source;
  final int? startAt;

  /// Where [startAt] sits in the comment, stated beside the bar.
  final String? positionLabel;
  const _FullComment({
    required this.title,
    required this.text,
    required this.source,
    this.startAt,
    this.positionLabel,
  });

  static const _start = ValueKey('comment-start');

  @override
  Widget build(BuildContext context) {
    final paragraphs = commentaryParagraphs(text);
    final from = (startAt ?? 0).clamp(0, paragraphs.isEmpty ? 0 : paragraphs.length - 1);
    final marked = startAt != null && from > 0;
    final color = Theme.of(context).colorScheme.primary;
    Widget paragraph(int i) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _LinkedText(paragraphs[i], source: source),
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
                            _LinkedText(paragraphs[index], source: source),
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
