import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'notebook_store.dart';
import 'notebooks_screen.dart';
import 'starter_notebooks.dart';
import 'theme.dart';

/// The parts of an article of the Summa Theologiae, named by the headings CCEL prints.
enum ArticlePart { lead, objections, contrary, answer, replies }

/// One paragraph of an article. [labelLength] is how many characters of [text] are the source's
/// own heading ("Objection 1:", "On the contrary,"); it is 0 for a paragraph that continues the
/// one before.
class ArticleBlock {
  final ArticlePart part;
  final String text;
  final int labelLength;
  const ArticleBlock(this.part, this.text, this.labelLength);
}

final _articleMarkers = <(ArticlePart, RegExp)>[
  (ArticlePart.objections, RegExp(r'^Objection \d+:')),
  (ArticlePart.contrary, RegExp(r'^On the contrary,')),
  (ArticlePart.answer, RegExp(r'^I answer that,')),
  (ArticlePart.replies, RegExp(r'^Reply to Objection \d+:')),
];

/// Reads [text] as an article of the Summa by the headings it already carries, or null when it
/// has none of them. Every paragraph is kept, in order; a paragraph with no heading belongs to
/// the part before it.
List<ArticleBlock>? parseArticle(String text) {
  final blocks = <ArticleBlock>[];
  var part = ArticlePart.lead;
  var found = false;
  for (final paragraph in text.split('\n\n')) {
    var labelLength = 0;
    for (final (p, marker) in _articleMarkers) {
      if (marker.firstMatch(paragraph) case final m?) {
        part = p;
        labelLength = m.end;
        found = true;
        break;
      }
    }
    blocks.add(ArticleBlock(part, paragraph, labelLength));
  }
  return found ? blocks : null;
}

/// A paragraph of a work that numbers its paragraphs, such as the Fathers. [number] is the
/// source's own, cut from the front of [text]; a chapter heading is marked [heading].
class NumberedBlock {
  final String? number;
  final String text;
  final bool heading;
  const NumberedBlock(this.number, this.text, {this.heading = false});
}

final _paragraphNumber = RegExp(r'^(\d+)\.\s+');
final _chapterHeading = RegExp(r'^Chapter \d+\.—');

List<NumberedBlock> parseNumbered(String text) => [
  for (final paragraph in text.split('\n\n'))
    if (_paragraphNumber.firstMatch(paragraph) case final m?)
      NumberedBlock(m[1], paragraph.substring(m.end))
    else
      NumberedBlock(null, paragraph, heading: _chapterHeading.hasMatch(paragraph)),
];

/// What the sections sheet and the bar call each part of an article.
String articlePartLabel(ArticlePart p) => switch (p) {
  ArticlePart.lead => '',
  ArticlePart.objections => 'Objections',
  ArticlePart.contrary => 'On the contrary',
  ArticlePart.answer => 'I answer that',
  ArticlePart.replies => 'Replies',
};

/// A reading from a starter notebook as a page that can be read in parts: the work and place
/// above the question, who wrote it behind one tap, the text split by its own headings, a bar that
/// shows where you are, and a way to jump. Berea adds no words of its own to the text.
class StructuredReading extends StatefulWidget {
  final NotebookStore store;
  final NotebookSource source;
  final StarterOrigin origin;
  final bool embedded;
  const StructuredReading({
    super.key,
    required this.store,
    required this.source,
    required this.origin,
    this.embedded = false,
  });

  @override
  State<StructuredReading> createState() => _StructuredReadingState();
}

class _StructuredReadingState extends State<StructuredReading> {
  final _scroll = ScrollController();
  final _barKey = GlobalKey();
  final _progress = ValueNotifier<double>(0);
  late final String _text = widget.store.sourceText(widget.source.id);
  late final List<ArticleBlock>? _article = parseArticle(_text);
  late final List<NumberedBlock> _numbered = parseNumbered(_text);
  late final ReadingPlace _place = readingPlace(widget.source.title, widget.origin.section);
  final _partKeys = {for (final p in ArticlePart.values) p: GlobalKey()};
  late final _numberKeys = [for (final _ in _numbered) GlobalKey()];
  late final _current = ValueNotifier<String>(_place.locator);

  /// Parts the reader opened or folded away from how they start.
  final _toggled = <ArticlePart>{};
  var _details = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // After the first frame, so that listeners of the progress do not rebuild during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final progress = widget.store.progress;
      final mark = progress?.of(widget.source);
      progress?.opened(widget.source);
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (max <= 0) {
        // Nothing to scroll: the whole reading is on the screen.
        progress?.reached(widget.source, 1);
      } else if (mark != null && !mark.finished && mark.fraction > 0.02) {
        _scroll.jumpTo(max * mark.fraction);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _progress.dispose();
    _current.dispose();
    super.dispose();
  }

  bool _folds(ArticlePart p) => p == ArticlePart.objections || p == ArticlePart.replies;

  bool _isOpen(ArticlePart p) => !_folds(p) || _toggled.contains(p);

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    _progress.value = max <= 0 ? 0 : (_scroll.position.pixels / max).clamp(0, 1);
    if (max > 0) widget.store.progress?.reached(widget.source, _progress.value);
    final bar = _barKey.currentContext?.findRenderObject();
    if (bar is! RenderBox || !bar.attached) return;
    final edge = bar.localToGlobal(Offset(0, bar.size.height)).dy;
    var name = _place.locator;
    if (_article case final blocks?) {
      for (final p in ArticlePart.values.skip(1)) {
        if (!blocks.any((b) => b.part == p)) continue;
        final box = _partKeys[p]!.currentContext?.findRenderObject();
        if (box is RenderBox && box.attached && box.localToGlobal(Offset.zero).dy <= edge + 2) {
          name = articlePartLabel(p);
        }
      }
    } else {
      for (var i = 0; i < _numbered.length; i++) {
        final number = _numbered[i].number;
        if (number == null) continue;
        final box = _numberKeys[i].currentContext?.findRenderObject();
        if (box is RenderBox && box.attached && box.localToGlobal(Offset.zero).dy <= edge + 40) {
          name = 'Paragraph $number';
        }
      }
    }
    _current.value = name;
  }

  void _scrollTo(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = key.currentContext;
      if (ctx == null) return;
      unawaited(
        Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 200), alignment: 0),
      );
    });
  }

  Future<void> _jump() async {
    final article = _article;
    if (article != null) {
      final parts = [
        for (final p in ArticlePart.values.skip(1))
          if (article.any((b) => b.part == p)) p,
      ];
      final chosen = await showModalBottomSheet<ArticlePart>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final p in parts)
                ListTile(
                  title: Text(articlePartLabel(p)),
                  trailing: _folds(p)
                      ? Text('${article.where((b) => b.part == p && b.labelLength > 0).length}')
                      : null,
                  onTap: () => Navigator.pop(ctx, p),
                ),
            ],
          ),
        ),
      );
      if (chosen == null) return;
      setState(() => _toggled.add(chosen));
      _scrollTo(_partKeys[chosen]!);
      return;
    }
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _numbered.length; i++)
                if (_numbered[i].number case final n?)
                  ActionChip(label: Text(n), onPressed: () => Navigator.pop(ctx, i)),
            ],
          ),
        ),
      ),
    );
    if (index != null) _scrollTo(_numberKeys[index]);
  }

  bool get _canJump => _article != null || _numbered.where((b) => b.number != null).length >= 3;

  String get _jumpLabel => _article != null ? 'Sections' : 'Paragraphs';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final o = widget.origin;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(o.author, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: Column(
            children: [
              Container(
                key: _barKey,
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: ValueListenableBuilder<String>(
                              valueListenable: _current,
                              builder: (_, name, _) =>
                                  Text(name, style: TextStyle(color: scheme.onSurfaceVariant)),
                            ),
                          ),
                          if (_canJump)
                            TextButton.icon(
                              onPressed: _jump,
                              icon: const Icon(Icons.format_list_bulleted, size: 18),
                              label: Text(_jumpLabel),
                            ),
                        ],
                      ),
                    ),
                    ValueListenableBuilder<double>(
                      valueListenable: _progress,
                      builder: (_, value, _) => LinearProgressIndicator(
                        value: value,
                        minHeight: 3,
                        semanticsLabel: 'Reading progress',
                        backgroundColor: scheme.outlineVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(context),
                      if (_article case final blocks?)
                        ..._articleBody(context, blocks)
                      else
                        ..._numberedBody(context),
                      if (!widget.embedded) _next(context),
                      const SizedBox(height: 16),
                      Text(
                        'Text from the Christian Classics Ethereal Library (ccel.org), '
                        'public domain.',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dim = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant, height: 1.5);
    final o = widget.origin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_place.part.isEmpty ? _place.work : '${_place.work} · ${_place.part}', style: dim),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _place.locator,
                  style: TextStyle(color: scheme.primary),
                ),
                if (_place.heading.isNotEmpty) TextSpan(text: '  ${_place.heading}'),
              ],
            ),
            style: TextStyle(fontFamilyFallback: scriptureFontFallback, fontSize: 20, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text('${o.author} · ${eraName(o.era)}', style: dim),
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 40),
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => setState(() => _details = !_details),
            child: Text(_details ? 'Hide source details' : 'Source details'),
          ),
          if (_details) _details_(context, dim),
        ],
      ),
    );
  }

  /// Dates and era, translation, the CCEL credit and the link, which can be copied.
  Widget _details_(BuildContext context, TextStyle dim) {
    final scheme = Theme.of(context).colorScheme;
    final o = widget.origin;
    return Container(
      key: const ValueKey('starter-source'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${o.author}, ${o.years}', style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(eraNote(o.era), style: dim),
          const SizedBox(height: 6),
          Text('Translation: ${o.translation}', style: dim),
          Text(
            'Text from the Christian Classics Ethereal Library (ccel.org), public domain.',
            style: dim,
          ),
          const SizedBox(height: 6),
          SelectableText(o.url, style: dim),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: o.url));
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

  static const _bodyStyle = TextStyle(height: 1.55);

  Widget _paragraph(BuildContext context, String text, {int labelLength = 0}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SelectableText.rich(
        TextSpan(
          children: [
            if (labelLength > 0)
              TextSpan(
                text: text.substring(0, labelLength),
                style: TextStyle(fontWeight: FontWeight.w700, color: scheme.primary),
              ),
            TextSpan(text: text.substring(labelLength)),
          ],
        ),
        style: _bodyStyle,
      ),
    );
  }

  List<Widget> _articleBody(BuildContext context, List<ArticleBlock> blocks) {
    final scheme = Theme.of(context).colorScheme;
    final out = <Widget>[
      for (final b in blocks.where((b) => b.part == ArticlePart.lead)) _paragraph(context, b.text),
    ];
    for (final p in ArticlePart.values.skip(1)) {
      final mine = blocks.where((b) => b.part == p).toList();
      if (mine.isEmpty) continue;
      final folds = _folds(p);
      final open = _isOpen(p);
      final count = mine.where((b) => b.labelLength > 0).length;
      out.add(
        Column(
          key: _partKeys[p],
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (folds)
              InkWell(
                onTap: () => setState(() {
                  if (!_toggled.remove(p)) _toggled.add(p);
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: scheme.outlineVariant)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: articlePartLabel(p),
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              TextSpan(
                                text: '  $count',
                                style: TextStyle(color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Icon(open ? Icons.expand_less : Icons.expand_more),
                    ],
                  ),
                ),
              ),
            if (open)
              if (folds)
                for (final b in mine) _paragraph(context, b.text, labelLength: b.labelLength)
              else
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: scheme.primary, width: 2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final b in mine) _paragraph(context, b.text, labelLength: b.labelLength),
                    ],
                  ),
                ),
          ],
        ),
      );
    }
    return out;
  }

  List<Widget> _numberedBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      for (var i = 0; i < _numbered.length; i++)
        KeyedSubtree(
          key: _numberKeys[i],
          child: switch (_numbered[i]) {
            NumberedBlock(heading: true, :final text) => Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: SelectableText(text, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            NumberedBlock(number: final number?, :final text) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 28),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      number,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                        height: 1.55,
                      ),
                    ),
                  ),
                ),
                Expanded(child: _paragraph(context, text)),
              ],
            ),
            NumberedBlock(:final text) => _paragraph(context, text),
          },
        ),
    ];
  }

  /// A link to the next starter reading in this notebook, when there is one.
  Widget _next(BuildContext context) {
    final readings = [
      for (final r in widget.store.sources(widget.source.notebookId))
        if (StarterOrigin.parse(r.origin) != null) r,
    ];
    final at = readings.indexWhere((r) => r.id == widget.source.id);
    if (at < 0 || at + 1 >= readings.length) return const SizedBox.shrink();
    final next = readings[at + 1];
    final place = readingPlace(next.title, StarterOrigin.parse(next.origin)!.section);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Next reading'),
        subtitle: Text(
          [place.locator, place.heading].where((s) => s.isNotEmpty).join('  '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) => SourceScreen(store: widget.store, source: next),
          ),
        ),
      ),
    );
  }
}
