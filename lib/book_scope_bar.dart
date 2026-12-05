import 'dart:math';

import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

/// 3335 as "3,335", so a long count reads at a glance.
String groupedNumber(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// "1 verse", "311 verses": a count with its noun, [noun] given in the singular.
String countOf(int n, String noun) => '${groupedNumber(n)} $noun${n == 1 ? '' : 's'}';

/// Narrows what a screen lists to the whole Bible, one testament or one book, and, when [counts]
/// is given, draws where in the Bible those counts fall: one bar for each of the 66 books, in
/// Bible order, each as tall as its count. A tap on a bar, or a drag across them, picks that
/// book, and the same tap on the picked book's bar widens again. "Book" opens a list of all 66
/// for a reader who would rather read than aim, and that list shows the same counts.
///
/// Search uses it for the books a word's verses and comments are in; the key words of a book use
/// the same control with their own counts. It holds no state of its own: the screen keeps the
/// [scope] and answers [onChanged].
class BookScopeBar extends StatelessWidget {
  final BookScope scope;
  final ValueChanged<BookScope> onChanged;

  /// What is counted in each book, by [Book.id]; null draws only the choices.
  final Map<int, int>? counts;

  /// What [counts] counts, in the singular: "verse", "comment" or "use".
  final String noun;

  const BookScopeBar({
    super.key,
    required this.scope,
    required this.onChanged,
    this.counts,
    this.noun = 'verse',
  });

  static const _whole = BookScope.whole();
  static const _old = BookScope.oldTestament();
  static const _new = BookScope.newTestament();

  /// A run that is not the whole Bible or a testament is shown under the Book choice.
  bool get _bookChosen => scope != _whole && scope != _old && scope != _new;

  Future<void> _pickBook(BuildContext context) async {
    final picked = await showBookList(context, scope: scope, counts: counts, noun: noun);
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final drawn = counts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            children: [
              for (final (label, value) in [
                ('Whole Bible', _whole),
                ('Old Testament', _old),
                ('New Testament', _new),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: scope == value,
                  showCheckmark: false,
                  onSelected: (_) => onChanged(value),
                ),
              ChoiceChip(
                avatar: _bookChosen ? null : const Icon(Icons.expand_more, size: 18),
                label: Text(_bookChosen ? scope.label : 'Book'),
                selected: _bookChosen,
                showCheckmark: false,
                onSelected: (_) => _pickBook(context),
              ),
            ],
          ),
        ),
        if (drawn != null && drawn.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: BookStrip(counts: drawn, scope: scope, noun: noun, onChanged: onChanged),
          ),
      ],
    );
  }
}

/// The 66 bars, with a line under them that says what the finger is on, or what they total.
class BookStrip extends StatefulWidget {
  final Map<int, int> counts;
  final BookScope scope;
  final String noun;
  final ValueChanged<BookScope> onChanged;
  const BookStrip({
    super.key,
    required this.counts,
    required this.scope,
    required this.noun,
    required this.onChanged,
  });

  @override
  State<BookStrip> createState() => _BookStripState();
}

class _BookStripState extends State<BookStrip> {
  static const _height = 56.0;
  static const _bookCount = 66;
  static const _gap = 1.0;
  // Extra room between Malachi and Matthew, so the two testaments read as two.
  static const _testamentGap = 4.0;
  static const _firstNewBook = 39;

  /// The book under a finger that is down, or null.
  int? _probe;

  static double _barWidth(double width) =>
      (width - (_bookCount - 1) * _gap - _testamentGap) / _bookCount;

  static double _left(double width, int index) =>
      index * (_barWidth(width) + _gap) + (index >= _firstNewBook ? _testamentGap : 0);

  /// The book id at [dx], the nearest bar when the finger is in a gap.
  static int _bookAt(double width, double dx) {
    var best = 0;
    var bestDistance = double.infinity;
    // 66 bars is few enough to measure each, and it keeps the gaps exact.
    for (var i = 0; i < _bookCount; i++) {
      final centre = _left(width, i) + _barWidth(width) / 2;
      final d = (centre - dx).abs();
      if (d < bestDistance) {
        bestDistance = d;
        best = i;
      }
    }
    return best + 1;
  }

  void _pick(int book) {
    final one = BookScope.book(book);
    widget.onChanged(widget.scope == one ? const BookScope.whole() : one);
  }

  String get _caption {
    final counts = widget.counts;
    final noun = widget.noun;
    final book = _probe ?? widget.scope.singleBook?.id;
    if (book != null) {
      final n = counts[book] ?? 0;
      final name = bookById(book).name;
      return _probe != null || !widget.scope.isBook
          ? '$name · ${countOf(n, noun)}'
          : '$name · ${countOf(n, noun)}. Tap its bar again to widen.';
    }
    final total = counts.values.fold(0, (a, b) => a + b);
    final inBooks = counts.values.where((n) => n > 0).length;
    return '${countOf(total, noun)} in $inBooks ${inBooks == 1 ? 'book' : 'books'}. '
        'Tap a bar to narrow to that book.';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    final total = widget.counts.values.fold(0, (a, b) => a + b);
    return Semantics(
      container: true,
      label:
          'Where the ${widget.noun}s are, book by book: ${countOf(total, widget.noun)}. '
          'The Book choice above lists every book with its count.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _pick(_bookAt(width, d.localPosition.dx)),
                  onHorizontalDragStart: (d) =>
                      setState(() => _probe = _bookAt(width, d.localPosition.dx)),
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _probe = _bookAt(width, d.localPosition.dx)),
                  onHorizontalDragEnd: (_) {
                    final picked = _probe;
                    setState(() => _probe = null);
                    if (picked != null) _pick(picked);
                  },
                  onHorizontalDragCancel: () => setState(() => _probe = null),
                  child: SizedBox(
                    height: _height,
                    width: width,
                    child: CustomPaint(
                      painter: _StripPainter(
                        counts: widget.counts,
                        scope: widget.scope,
                        probe: _probe,
                        bar: scheme.primary,
                        rest: scheme.outlineVariant,
                        probeColor: scheme.onSurface,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 2),
            LayoutBuilder(
              builder: (context, box) => SizedBox(
                height: 16,
                width: box.maxWidth,
                child: Stack(
                  children: [
                    Positioned(left: 0, child: Text('Genesis', style: small)),
                    Positioned(
                      left: _left(box.maxWidth, _firstNewBook),
                      child: Text('Matthew', style: small),
                    ),
                    Positioned(right: 0, child: Text('Revelation', style: small)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_caption, style: small),
            ),
          ],
        ),
      ),
    );
  }
}

class _StripPainter extends CustomPainter {
  final Map<int, int> counts;
  final BookScope scope;
  final int? probe;
  final Color bar;
  final Color rest;
  final Color probeColor;
  const _StripPainter({
    required this.counts,
    required this.scope,
    required this.probe,
    required this.bar,
    required this.rest,
    required this.probeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final most = counts.values.fold(0, max);
    if (most == 0) return;
    final width = _BookStripState._barWidth(size.width);
    for (var i = 0; i < 66; i++) {
      final book = i + 1;
      final n = counts[book] ?? 0;
      final left = _BookStripState._left(size.width, i);
      // A book with the word shows at least two pixels, so one verse is not lost beside 60.
      final h = n == 0 ? 1.0 : max(2.0, size.height * n / most);
      final inScope = scope.contains(book);
      final color = book == probe
          ? probeColor
          : n == 0
          ? rest
          : bar.withValues(alpha: inScope ? 0.85 : 0.25);
      canvas.drawRect(Rect.fromLTWH(left, size.height - h, width, h), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.counts != counts || old.scope != scope || old.probe != probe || old.bar != bar;
}

/// A list of the 66 books, each with its count when [counts] is given, in two parts. Returns the
/// book picked, or null when it is closed without one.
Future<BookScope?> showBookList(
  BuildContext context, {
  required BookScope scope,
  Map<int, int>? counts,
  String noun = 'verse',
}) {
  return showModalBottomSheet<BookScope>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, controller) {
        final scheme = Theme.of(sheet).colorScheme;
        Widget part(String title, Iterable<Book> of) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                title,
                style: Theme.of(sheet).textTheme.labelLarge
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            for (final b in of)
              ListTile(
                dense: true,
                title: Text(b.name),
                selected: scope == BookScope.book(b.id),
                trailing: counts == null
                    ? null
                    : Text(
                        (counts[b.id] ?? 0) == 0 ? 'none' : countOf(counts[b.id]!, noun),
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                onTap: () => Navigator.of(sheet).pop(BookScope.book(b.id)),
              ),
          ],
        );
        return ListView(
          controller: controller,
          children: [part('Old Testament', books.take(39)), part('New Testament', books.skip(39))],
        );
      },
    ),
  );
}
