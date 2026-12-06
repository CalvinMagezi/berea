part of 'commentary_sheet.dart';

/// Where the last work read on a whole chapter is kept, so the next chapter opens on it.
const chapterCommentaryWorkKey = 'chapterCommentaryWork';

/// Opens the installed commentaries on a whole chapter, one work at a time, from the reader.
Future<void> showChapterCommentary(BuildContext context, AppState s, Book book, int chapter) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ChapterCommentaryScreen(state: s, book: book, chapter: chapter),
    ),
  );
}

/// What one commentary work says on every verse of a chapter, in verse order, each comment under
/// the verses it is on. A comment that covers several verses is printed once, under its range.
/// The work is chosen at the top and the list builds lazily, so a long chapter of a long work
/// lays out only what is on screen. Tapping a verse heading opens the Bible at that verse.
class ChapterCommentaryScreen extends StatefulWidget {
  final AppState state;
  final Book book;
  final int chapter;
  const ChapterCommentaryScreen({
    super.key,
    required this.state,
    required this.book,
    required this.chapter,
  });

  @override
  State<ChapterCommentaryScreen> createState() => _ChapterCommentaryScreenState();
}

class _ChapterCommentaryScreenState extends State<ChapterCommentaryScreen> {
  final _scroll = ScrollController();
  late Book _book = widget.book;
  late int _chapter = widget.chapter;

  /// The works with a comment on this chapter, with how many each has.
  var _works = <(String, int)>[];
  var _modules = <String, CommentaryModule>{};
  String? _module;
  var _entries = <CommentaryEntry>[];
  var _intros = <CommentaryEntry>[];

  /// For the Catena: each comment split by writer, and the writers with how many passages.
  var _split = <(CommentaryEntry, List<CatenaPart>)>[];
  var _voices = <(CatenaVoice, int)>[];
  String? _voice;

  AppState get s => widget.state;
  CommentaryLibrary get _library => s.commentary.library;
  bool get _isCatena => _module == catenaModuleId;

  @override
  void initState() {
    super.initState();
    _load(prefer: s.prefs.getString(chapterCommentaryWorkKey));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Reads the chapter's comments of the work in use, or of [prefer] when it has some here, or of
  /// the first work that has any.
  void _load({String? prefer}) {
    _modules = {for (final m in _library.modules()) m.id: m};
    _works = _library.chapterWorks(_book.id, _chapter);
    bool has(String? id) => id != null && _works.any((w) => w.$1 == id);
    _module = has(_module)
        ? _module
        : has(prefer)
        ? prefer
        : _works.firstOrNull?.$1;
    _readWork();
  }

  void _readWork() {
    final id = _module;
    _voice = null;
    _split = [];
    _voices = [];
    if (id == null) {
      _entries = [];
      _intros = [];
      return;
    }
    _entries = _library.forChapter(_book.id, _chapter, id);
    _intros = [
      for (final e in _library.introductions(_book.id, _chapter))
        if (e.module == id) e,
    ];
    if (id == catenaModuleId) {
      _split = [for (final e in _entries) (e, splitCatena(e.text))];
      _voices = catenaVoices([for (final (_, parts) in _split) ...parts]);
    }
  }

  void _toTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _chooseWork(String id) {
    if (id == _module) return;
    unawaited(s.prefs.setString(chapterCommentaryWorkKey, id));
    setState(() {
      _module = id;
      _readWork();
    });
    _toTop();
  }

  void _goTo(Book book, int chapter) {
    setState(() {
      _book = book;
      _chapter = chapter;
      _load();
    });
    _toTop();
  }

  /// The chapter before ([delta] -1) or after (1), crossing into the next book as the reader does.
  (Book, int)? _neighbour(int delta) {
    final translation = s.settings.translation;
    if (delta < 0) {
      if (_chapter > 1) return (_book, _chapter - 1);
      if (_book.id <= 1) return null;
      final b = bookById(_book.id - 1);
      return (b, s.db.chapterCount(b, translation: translation));
    }
    if (_chapter < s.db.chapterCount(_book, translation: translation)) {
      return (_book, _chapter + 1);
    }
    return _book.id >= books.length ? null : (bookById(_book.id + 1), 1);
  }

  void _openVerse(CommentaryEntry e) =>
      openPassageInBible(context, s, Ref(_book, _chapter, e.verseStart));

  void _keep(String title, String body, Ref verse) =>
      showKeepSheet(context, s, title: title, body: body, verse: verse);

  String _introLabel(CommentaryEntry e) {
    final where = e.chapter == 0 ? _book.name : '${_book.name} ${e.chapter}';
    return '${_modules[e.module]?.title ?? e.module}, on $where';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final module = _modules[_module];
    final catena = _isCatena;
    final visible = _voice == null
        ? _split
        : [
            for (final (e, parts) in _split)
              if (parts.any((p) => p.voice?.id == _voice))
                (
                  e,
                  [
                    for (final p in parts)
                      if (p.voice?.id == _voice) p,
                  ],
                ),
          ];
    final count = catena ? visible.length : _entries.length;
    final hasIntros = _intros.isNotEmpty;
    final hasVoices = catena && _voices.length > 1;
    // Above the comments: introductions, then the Catena's writers. Below them: the way on.
    final before = (hasIntros ? 1 : 0) + (hasVoices ? 1 : 0);
    return _Links(
      open: (r) => openPassageInBible(context, s, r),
      exists: s.verseExists,
      writers: (id) => showCatenaWriters(
        context,
        s,
        voiceId: id,
        onOpenPassage: (r) => openPassageInBible(context, s, r),
        onReadCatena: (r, voice) =>
            showCommentary(context, s, r, onlyModule: catenaModuleId, voice: voice),
      ),
      child: Scaffold(
        appBar: AppBar(title: Text('Commentary on ${_book.name} $_chapter')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: contentMaxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: _WorkPicker(
                    module: module,
                    moduleId: _module,
                    works: _works,
                    modules: _modules,
                    onChoose: _chooseWork,
                  ),
                ),
                Expanded(
                  child: _module == null
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          children: [
                            _Muted(
                              _library.isEmpty
                                  ? 'No commentaries are installed. They are optional: open '
                                        'Settings and download them under Commentaries.'
                                  : 'The installed commentaries have nothing on this chapter.',
                            ),
                            _ChapterCommentaryNav(
                              before: _neighbour(-1),
                              after: _neighbour(1),
                              onGo: _goTo,
                            ),
                          ],
                        )
                      : ListView.builder(
                          // A new chapter or work is a new list, so no comment keeps another's state.
                          key: ValueKey((_book.id, _chapter, _module)),
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: before + count + 1,
                          itemBuilder: (context, i) {
                            if (i < before) {
                              final intros = hasIntros && i == 0;
                              return intros ? _introductions() : _voiceChips(scheme);
                            }
                            final at = i - before;
                            if (at == count) {
                              return _ChapterCommentaryNav(
                                before: _neighbour(-1),
                                after: _neighbour(1),
                                onGo: _goTo,
                              );
                            }
                            return catena ? _catenaBlock(visible[at], at) : _entryBlock(at);
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _introductions() => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: const Text('Introductions'),
    children: [
      for (final e in _intros) ...[
        _Label(_introLabel(e)),
        _CommentText(text: e.text, title: _introLabel(e), source: _Source.of(e)),
        const SizedBox(height: 12),
      ],
    ],
  );

  Widget _voiceChips(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        ChoiceChip(
          label: const Text('All'),
          selected: _voice == null,
          onSelected: (_) => setState(() => _voice = null),
        ),
        for (final (voice, n) in _voices)
          ChoiceChip(
            label: Text('${voice.name} · $n'),
            selected: _voice == voice.id,
            onSelected: (_) => setState(() => _voice = _voice == voice.id ? null : voice.id),
          ),
      ],
    ),
  );

  Widget _entryBlock(int i) {
    final e = _entries[i];
    final m = _modules[e.module];
    final label = _rangeLabel(e);
    return Padding(
      key: ValueKey(('entry', i)),
      padding: const EdgeInsets.only(top: 6),
      child: _EntryComment(
        entry: e,
        title: '${m?.title ?? e.module}, $label',
        keepTitle: '${m?.title ?? e.module} on $label',
        attribution: m == null ? null : '${m.author} · ${m.licence}',
        verse: null,
        onKeep: _keep,
        onOpenVerse: () => _openVerse(e),
      ),
    );
  }

  Widget _catenaBlock((CommentaryEntry, List<CatenaPart>) block, int i) {
    final (e, parts) = block;
    final m = _modules[e.module];
    return Padding(
      key: ValueKey(('catena', i, _voice)),
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Label(_rangeLabel(e), onOpen: () => _openVerse(e)),
          for (final p in parts) _CatenaPartView(module: m, entry: e, part: p, onKeep: _keep),
        ],
      ),
    );
  }
}

/// The work being read, with its author and licence, and a menu of the works that have a comment
/// on the chapter.
class _WorkPicker extends StatelessWidget {
  final CommentaryModule? module;
  final String? moduleId;
  final List<(String, int)> works;
  final Map<String, CommentaryModule> modules;
  final ValueChanged<String> onChoose;
  const _WorkPicker({
    required this.module,
    required this.moduleId,
    required this.works,
    required this.modules,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = module;
    if (m == null) return const SizedBox.shrink();
    final choosable = works.length > 1;
    final title = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                '${m.author} · ${m.licence}',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
        if (choosable) const Icon(Icons.arrow_drop_down),
      ],
    );
    if (!choosable) return title;
    return PopupMenuButton<String>(
      tooltip: 'Choose a commentary',
      position: PopupMenuPosition.under,
      onSelected: onChoose,
      itemBuilder: (_) => [
        for (final (id, n) in works)
          PopupMenuItem(
            value: id,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  modules[id]?.title ?? id,
                  style: TextStyle(fontWeight: id == moduleId ? FontWeight.w700 : null),
                ),
                Text(
                  n == 1 ? '1 comment on the chapter' : '$n comments on the chapter',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
      ],
      child: title,
    );
  }
}

/// Previous and next chapter, so a work reads on through a book.
class _ChapterCommentaryNav extends StatelessWidget {
  final (Book, int)? before;
  final (Book, int)? after;
  final void Function(Book, int) onGo;
  const _ChapterCommentaryNav({required this.before, required this.after, required this.onGo});

  @override
  Widget build(BuildContext context) {
    final prev = before;
    final next = after;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (prev != null)
                TextButton.icon(
                  onPressed: () => onGo(prev.$1, prev.$2),
                  icon: const Icon(Icons.chevron_left),
                  label: Text('${prev.$1.name} ${prev.$2}'),
                )
              else
                const SizedBox.shrink(),
              if (next != null)
                TextButton.icon(
                  onPressed: () => onGo(next.$1, next.$2),
                  icon: const Icon(Icons.chevron_right),
                  label: Text('${next.$1.name} ${next.$2}'),
                  iconAlignment: IconAlignment.end,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
