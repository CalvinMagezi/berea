import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'theme.dart';
import 'word_study_screen.dart';

/// Words a book lists under "Most used" before "Show more", and each tap of it adds.
const bookWordsPage = 40;

/// Opens the Hebrew and Greek words [book] uses: the ones it uses most, and the ones only it
/// uses. A word opens the word study, on the verses of that book.
Future<void> showBookWords(BuildContext context, AppState s, Book book) {
  return Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (ctx) => BookWordsScreen(
        db: s.db,
        book: book,
        onOpenWord: (w) => showWordStudyOf(ctx, s, w.code, book: book),
      ),
    ),
  );
}

enum _List { used, only }

/// The words one book uses, counted from the word index. Nothing is scored or weighed: a count in
/// the book sits beside the count in the whole Testament, so the reader sees which words are the
/// book's own and which every book has.
class BookWordsScreen extends StatefulWidget {
  final BibleDb db;
  final Book book;
  final void Function(BookWord word) onOpenWord;
  const BookWordsScreen({
    super.key,
    required this.db,
    required this.book,
    required this.onOpenWord,
  });

  @override
  State<BookWordsScreen> createState() => _BookWordsScreenState();
}

class _BookWordsScreenState extends State<BookWordsScreen> {
  var _list = _List.used;
  var _limit = bookWordsPage;
  late List<BookWord> _used = widget.db.bookWords(widget.book, limit: _limit + 1);
  late final List<BookWord> _only = widget.db.bookOnlyWords(widget.book);
  var _onlyShown = bookWordsPage;

  String get _testament => widget.book.id < 40 ? 'Old Testament' : 'New Testament';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final book = widget.book.name;
    final words = _list == _List.used
        ? _used.take(_limit).toList()
        : _only.take(_onlyShown).toList();
    final more = _list == _List.used ? _used.length > _limit : _only.length > _onlyShown;
    final nothing = !widget.db.hasBookWords(widget.book);
    return Scaffold(
      appBar: AppBar(title: Text('Words in $book')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  nothing
                      ? 'This database has no Hebrew or Greek words for $book.'
                      : 'Counted in ${widget.db.mainTextFor(_sampleCode) ?? 'the text'}. '
                            'Articles, conjunctions, prepositions, pronouns and particles are left out. '
                            'Tap a word to see where $book uses it.',
                  style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.4),
                ),
              ),
              if (!nothing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Most used'),
                        selected: _list == _List.used,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _list = _List.used),
                      ),
                      ChoiceChip(
                        label: Text('Only in $book ${_only.length}'),
                        selected: _list == _List.only,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _list = _List.only),
                      ),
                    ],
                  ),
                ),
              if (!nothing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    _list == _List.used
                        ? 'Used at least ${BibleDb.bookWordsMinUses} times in $book, most used first'
                        : 'Found nowhere else in the $_testament, most used in $book first',
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              if (!nothing && words.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _list == _List.used
                        ? 'No word is used ${BibleDb.bookWordsMinUses} times in $book.'
                        : 'No word is found only in $book.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              for (final w in words)
                _WordRow(
                  word: w,
                  book: book,
                  testament: _testament,
                  onTap: () => widget.onOpenWord(w),
                ),
              if (more)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: TextButton(
                      onPressed: () => setState(() {
                        if (_list == _List.used) {
                          _limit += bookWordsPage;
                          _used = widget.db.bookWords(widget.book, limit: _limit + 1);
                        } else {
                          _onlyShown += bookWordsPage;
                        }
                      }),
                      child: const Text('Show more'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A code in the book's language, to ask which text the counts come from.
  String get _sampleCode => widget.book.id < 40 ? 'H0001' : 'G0001';
}

String _n(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _times(int n) => '${_n(n)} ${n == 1 ? 'time' : 'times'}';

class _WordRow extends StatelessWidget {
  final BookWord word;
  final String book;
  final String testament;
  final VoidCallback onTap;
  const _WordRow({
    required this.word,
    required this.book,
    required this.testament,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = word.entry;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5);
    final where = word.onlyHere ? 'only in $book' : '${_n(word.total)} in the $testament';
    return ListTile(
      isThreeLine: true,
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: e?.lemma ?? word.code,
              style: TextStyle(
                fontFamilyFallback: scriptureFontFallback,
                fontSize: 20,
                color: scheme.primary,
              ),
            ),
            if (e != null && e.translit.isNotEmpty)
              TextSpan(text: '   ${e.translit}', style: muted),
          ],
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e != null && e.gloss.isNotEmpty)
            Text(e.gloss, style: TextStyle(color: scheme.onSurface)),
          Text(
            '${word.code} · used ${_times(word.uses)} in ${_n(word.verses)} ${word.verses == 1 ? 'verse' : 'verses'} of $book · $where',
            style: muted,
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
