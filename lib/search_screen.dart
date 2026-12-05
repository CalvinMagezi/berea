import 'dart:async';
import 'dart:math';

import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'book_scope_bar.dart';
import 'book_words_screen.dart';
import 'commentary_sheet.dart';
import 'extras_hint.dart';
import 'settings_sheet.dart';
import 'theme.dart';
import 'topic_screen.dart';
import 'word_study_screen.dart';

/// Verses a group lists at first, and each time "Show more" is tapped.
const searchResultLimit = 100;
const _minQueryLength = 2;
// Long enough that typing a word does not search each letter, short enough to feel immediate.
const _searchDelay = Duration(milliseconds: 300);

/// Word studies and commentary comments listed under "All" before "Show all"; the rest of each
/// kind is one tap away on its own chip.
const _wordsPreview = 5;
const _topicsPreview = 4;
const _citesPreview = 6;
const _commentsPreviewPerWork = 1;
const _commentsPerWork = 5;

/// A query of this many words or fewer is a word or a short phrase to look into, so the word
/// studies and commentary come before the verses; a longer one is most likely a verse being
/// recalled, and the verses come first.
const _deepFirstWords = 2;

/// The kinds of result Search lists, and the chip that shows only one of them.
enum _Kind { all, verses, words, topics, commentary }

/// Search: one box for verses, the Hebrew and Greek words behind a word, and what the installed
/// commentaries say. A reference in the query jumps straight to it.
class SearchScreen extends StatefulWidget {
  final AppState state;

  /// True while Search is the place on screen. It takes the keyboard when it becomes so.
  final bool active;
  const SearchScreen({super.key, required this.state, this.active = true});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  var _query = '';
  var _groups = const <SearchGroup>[];
  Spelling? _spelling;
  var _words = const <WordMatch>[];
  var _commentary = CommentarySearch.empty;
  var _topics = const <TopicMatch>[];
  var _cites = const <TopicCite>[];
  Ref? _citedVerse;
  final _field = TextEditingController();
  final _focus = FocusNode();
  var _kind = _Kind.all;

  /// The books the search is narrowed to, the translation the reader picked here (null: the one
  /// set for reading), and the one commentary work (null: all of them). None is remembered once
  /// the box is empty again; Berea keeps no search history.
  var _scope = const BookScope.whole();
  String? _pickedTranslation;
  String? _work;

  /// Verses that hold the words, by book, and the translation they are counted in.
  var _byBook = const <int, int>{};
  var _matchedAnywhere = false;

  /// Verses with the exact words in each translation, within the scope.
  var _counts = const <String, int>{};

  /// Verses read after the first page of a group, by the group's label.
  final _more = <String, List<Verse>>{};

  /// The searches of the current query that have not answered yet.
  final _waiting = <_Kind>{};
  var _verseSearchFailed = false;
  var _request = 0;
  Timer? _pending;

  bool get _searching => _waiting.isNotEmpty;

  String get _translation => _pickedTranslation ?? widget.state.settings.translation;

  /// The query has been searched in full, not just started.
  bool get _searched => _query.length >= _minQueryLength && !_searching && _pending?.isActive != true;

  @override
  void didUpdateWidget(SearchScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      // The place is on screen only after this frame; focus then, not while it is still hidden.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active) _focus.requestFocus();
      });
    } else if (!widget.active && old.active) {
      _release();
    }
  }

  @override
  void dispose() {
    _pending?.cancel();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    _request++;
    _pending?.cancel();
    setState(() {
      _query = query;
      _waiting.clear();
      _verseSearchFailed = false;
      if (query.length < _minQueryLength) {
        _clearResults();
        _scope = const BookScope.whole();
        _pickedTranslation = null;
        _work = null;
      }
    });
    if (query.length >= _minQueryLength) _pending = Timer(_searchDelay, () => _run(query));
  }

  void _clearResults() {
    _groups = const [];
    _spelling = null;
    _words = const [];
    _commentary = CommentarySearch.empty;
    _topics = const [];
    _cites = const [];
    _citedVerse = null;
    _byBook = const {};
    _matchedAnywhere = false;
    _counts = const {};
    _more.clear();
    _kind = _Kind.all;
  }

  void _clear() {
    _field.clear();
    _onChanged('');
    _focus.requestFocus();
  }

  /// Searches [query]. A new query clears what was shown; [only] runs again just those searches
  /// after a change of scope, translation or work, and leaves the rest standing until the new
  /// answer replaces it, so the strip does not blink.
  Future<void> _run(String query, {Set<_Kind>? only, bool recount = true}) async {
    final request = ++_request;
    final s = widget.state;
    final scope = _scope;
    final translation = _translation;
    // An earlier search still waiting was just superseded, so it runs again with this one.
    final kinds = only == null
        ? {_Kind.verses, _Kind.words, _Kind.topics, _Kind.commentary}
        : {...only, ..._waiting};
    setState(() {
      if (only == null) _clearResults();
      _more.clear();
      if (kinds.contains(_Kind.verses)) _verseSearchFailed = false;
      _waiting.addAll(kinds);
    });
    await Future.wait([
      if (kinds.contains(_Kind.verses))
        _answer(
          request,
          _Kind.verses,
          () => s.searchVerses(
            query,
            translation: translation,
            perGroup: searchResultLimit,
            scope: scope,
          ),
          (found) {
            _groups = found.groups;
            _spelling = found.spelling;
            _byBook = found.byBook;
            _matchedAnywhere = found.matchedAnywhere;
          },
          failed: () => _verseSearchFailed = true,
        ),
      if (kinds.contains(_Kind.words))
        _answer(
          request,
          _Kind.words,
          () => s.searchWords(query, limit: _wordsListed, scope: scope),
          (found) => _words = found,
        ),
      if (kinds.contains(_Kind.topics))
        _answer(
          request,
          _Kind.topics,
          () async {
            final verse = _singleVerse(query);
            return (
              s.db.searchTopics(query, limit: _topicsListed),
              verse,
              verse == null
                  ? const <TopicCite>[]
                  : s.db.topicsCiting(verse.book.id, verse.chapter, verse.verseStart!),
            );
          },
          (found) {
            _topics = found.$1;
            _citedVerse = found.$2;
            _cites = found.$3;
          },
        ),
      if (kinds.contains(_Kind.commentary))
        _answer(
          request,
          _Kind.commentary,
          () => s.searchCommentary(
            query,
            perModule: _commentsPerWork,
            scope: scope,
            works: _work == null ? null : {_work!},
          ),
          (found) => _commentary = found,
        ),
      if (recount && kinds.contains(_Kind.verses)) _countTranslations(request, query, scope),
    ]);
  }

  /// How many verses have the exact words in each translation. It is not one of the results the
  /// bar waits for; the counts appear when they are ready, and a failure leaves them out.
  Future<void> _countTranslations(int request, String query, BookScope scope) async {
    Map<String, int>? found;
    try {
      found = await widget.state.searchCounts(query, scope: scope);
    } on Object catch (e) {
      debugPrint('Counting the translations failed: $e');
    }
    if (!mounted || request != _request || found == null) return;
    setState(() => _counts = found!);
  }

  /// Runs again the searches a changed choice touches. A query still being typed has not run at
  /// all yet, so it runs in full.
  void _rerun(Set<_Kind> only, {bool recount = true}) {
    if (_query.length < _minQueryLength) return;
    final typing = _pending?.isActive == true;
    _pending?.cancel();
    _run(_query, only: typing ? null : only, recount: recount);
  }

  /// Narrows to [scope], or widens, and searches again.
  void _setScope(BookScope scope) {
    if (scope == _scope) return;
    setState(() => _scope = scope);
    _rerun({_Kind.verses, _Kind.words, _Kind.commentary});
  }

  void _setTranslation(String code) {
    if (code == _translation) return;
    setState(() => _pickedTranslation = code);
    _rerun({_Kind.verses}, recount: false);
  }

  void _setWork(String? id) {
    if (id == _work) return;
    setState(() => _work = id);
    _rerun({_Kind.commentary});
  }

  /// Reads the next page of a group's verses, the ones its [SearchGroup.ids] name.
  void _showMore(SearchGroup group) {
    final have = group.verses.length + (_more[group.label]?.length ?? 0);
    if (have >= group.ids.length) return;
    final next = group.ids.sublist(have, min(have + searchResultLimit, group.ids.length));
    final verses = widget.state.db.versesByIds(next);
    setState(() => _more[group.label] = [...?_more[group.label], ...verses]);
  }

  /// Shows one search's answer as it lands, unless a newer keystroke owns the screen. The searches
  /// are separate, so the quick ones show while the slow one is still running.
  Future<void> _answer<T>(
    int request,
    _Kind kind,
    Future<T> Function() run,
    void Function(T found) apply, {
    void Function()? failed,
  }) async {
    T? found;
    try {
      found = await run();
    } on Object catch (e) {
      debugPrint('Search for $kind failed: $e');
    }
    if (!mounted || request != _request) return;
    setState(() {
      if (found != null) {
        apply(found);
      } else {
        failed?.call();
      }
      _waiting.remove(kind);
    });
  }

  void _submit(String value) {
    final query = value.trim();
    if (query.length < _minQueryLength) return;
    _pending?.cancel();
    _run(query);
  }

  /// Puts the keyboard away by handing focus back to the shell, which owns the place shortcuts.
  /// Unfocusing the field alone would leave focus on the route, above the shortcuts.
  void _release() {
    // The places sit in an IndexedStack, whose own focus node cannot take focus; the next one up
    // is the shell's.
    var holder = Focus.maybeOf(context);
    while (holder != null && !holder.canRequestFocus) {
      holder = holder.parent;
    }
    if (holder != null) {
      holder.requestFocus();
    } else {
      _focus.unfocus();
    }
  }

  void _openVerse(Ref ref) {
    _release();
    widget.state.openInReader(ref);
  }

  /// The books the typed references name, once each, that have Hebrew or Greek words to list.
  List<Book> _booksOf(List<Ref> refs) {
    final seen = <int>{};
    return [
      for (final r in refs)
        if (seen.add(r.book.id) && widget.state.db.hasBookWords(r.book)) r.book,
    ];
  }

  /// How many of each kind there are, for the chips.
  int _count(_Kind kind) => switch (kind) {
    _Kind.all => 0,
    _Kind.verses => _groups.fold(0, (n, g) => n + g.total),
    _Kind.words => _words.length,
    _Kind.topics => _topics.length + _cites.length,
    _Kind.commentary => _commentary.total,
  };

  /// The one verse a query names, such as John 3:16. A chapter or a range names none: topics are
  /// listed for a verse, and a range would need a choice of which verse Berea does not make.
  static Ref? _singleVerse(String query) {
    final found = RefParser.parse(query);
    if (found.length != 1) return null;
    final r = found.single;
    final v = r.verseStart;
    return v == null || (r.verseEnd != null && r.verseEnd != v) ? null : r;
  }

  /// The strip counts comments when the Commentary chip is on, or when no verse has the words
  /// and the commentaries do; otherwise verses.
  bool get _stripIsComments =>
      _kind == _Kind.commentary ||
      (_kind != _Kind.verses && _byBook.isEmpty && _commentary.byBook.isNotEmpty);

  Map<int, int> get _stripCounts => _stripIsComments ? _commentary.byBook : _byBook;

  /// The scope shows once there is something to scope, and stays while it narrows to nothing, so
  /// the way back out is in view.
  bool get _showScope =>
      _query.length >= _minQueryLength && (!_scope.isWhole || _stripCounts.isNotEmpty);

  bool get _deepFirst =>
      RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(_query).length <= _deepFirstWords;

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final translation = _translation;
    final refs = RefParser.parse(_query);
    // The kind on show keeps its chip even when the scope leaves none of it, so it can be left.
    final kinds = [for (final k in _Kind.values.skip(1)) if (_count(k) > 0 || k == _kind) k];
    return Scaffold(
      appBar: AppBar(
        // A phone has no sidebar, so Settings is here, as in the other places.
        actions: [
          if (MediaQuery.sizeOf(context).width < wideLayoutBreakpoint) SettingsButton(state: s),
        ],
        title: TextField(
          autofocus: widget.active,
          controller: _field,
          focusNode: _focus,
          onChanged: _onChanged,
          onSubmitted: _submit,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search a word, a phrase or a reference',
            filled: false,
            border: InputBorder.none,
            suffixIcon: _field.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: _clear,
                  ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: contentMaxWidth),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              if (_searching) const LinearProgressIndicator(),
              if (_showScope)
                BookScopeBar(
                  scope: _scope,
                  onChanged: _setScope,
                  counts: _stripCounts,
                  noun: _stripIsComments ? 'comment' : 'verse',
                ),
              if (_counts.length > 1 && (_kind == _Kind.all || _kind == _Kind.verses))
                _TranslationChips(
                  counts: _counts,
                  selected: translation,
                  scope: _scope,
                  onSelected: _setTranslation,
                ),
              if (kinds.length > 1)
                _KindChips(
                  kinds: kinds,
                  selected: _kind,
                  count: _count,
                  onSelected: (k) => setState(() => _kind = k),
                ),
              for (final r in refs)
                ListTile(
                  leading: Icon(Icons.arrow_forward, color: scheme.primary),
                  title: Text('Go to ${r.label}'),
                  onTap: () => _openVerse(r),
                ),
              for (final b in _booksOf(refs))
                ListTile(
                  leading: Icon(Icons.translate, color: scheme.primary),
                  title: Text('Words in ${b.name}'),
                  subtitle: Text(
                    'The Hebrew or Greek words ${b.name} uses most, and the ones only it uses',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  onTap: () {
                    _release();
                    showBookWords(context, s, b);
                  },
                ),
              if (_verseSearchFailed)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'The search could not be run. Try typing it again.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              ..._sections(context, translation, refs.isNotEmpty),
            ],
          ),
        ),
      ),
    );
  }

  /// Tapping an example fills the box and searches at once.
  void _try(String example) {
    _field.text = example;
    _field.selection = TextSelection.collapsed(offset: example.length);
    _onChanged(example);
    _submit(example);
  }

  List<Widget> _sections(BuildContext context, String translation, bool hasRefs) {
    final scheme = Theme.of(context).colorScheme;
    if (_query.isEmpty) return [_Examples(onTry: _try)];
    final nothing =
        _groups.isEmpty && _words.isEmpty && _topics.isEmpty && _cites.isEmpty && _commentary.hits.isEmpty;
    if (_searched && !_verseSearchFailed && nothing && _spelling == null && !hasRefs) {
      // Nothing in the scope is not the same as nothing in the Bible; the strip shows where it is.
      final elsewhere = !_scope.isWhole && (_matchedAnywhere || _commentary.byBook.isNotEmpty);
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            searchIsTooCommon(_query)
                ? '"$_query" is in too many verses to list. Add another word.'
                : elsewhere
                ? 'Nothing in ${_scope.label} has those words. Pick another book above, or the '
                      'whole Bible.'
                : 'No verse in the $translation has those words.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      ];
    }
    final verses = _verseSection(context, translation);
    final words = _wordSection(context);
    final topics = _topicSection(context);
    final topicsOffer = _topics.isEmpty ? topics : const <Widget>[];
    final comments = _commentarySection(context);
    final cites = _citeSection(context);
    return switch (_kind) {
      _Kind.verses => verses,
      _Kind.words => words,
      _Kind.topics => [...cites, ...topics],
      _Kind.commentary => comments,
      _Kind.all =>
        _deepFirst
            ? [...cites, ...words, ...topics, ...comments, ...verses]
            : [...cites, ...verses, ...words, ...(_topics.isEmpty ? const [] : topics), ...comments, ...topicsOffer],
    };
  }

  List<Widget> _verseSection(BuildContext context, String translation) {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (_searched && _groups.isEmpty && _spelling != null) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            'No verses have "${_spelling!.word}". Words one letter away that verses do have:',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
        for (final (word, verses) in _spelling!.near)
          ListTile(
            title: Text(word),
            subtitle: Text('$verses ${verses == 1 ? 'verse' : 'verses'}'),
            onTap: () {
              _field.text = _query.replaceAll(phrasePattern([_spelling!.word]), word);
              _onChanged(_field.text);
            },
          ),
      ],
      if (_searched && _groups.isEmpty && _spelling == null && _byBook.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(
            'No verse in the $translation has those words in ${_scope.label}.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      for (final g in _groups) ...[
        _GroupHeader(
          group: g,
          shown: g.verses.length + (_more[g.label]?.length ?? 0),
          scope: _scope,
        ),
        for (final v in [...g.verses, ...?_more[g.label]])
          ListTile(
            title: Text(
              v.label,
              style: TextStyle(fontFamilyFallback: scriptureFontFallback, color: scheme.primary),
            ),
            subtitle: Text(v.text, style: scriptureStyle(context).copyWith(fontSize: 15)),
            onTap: () => _openVerse(Ref(v.book, v.chapter, v.verse)),
          ),
        if (g.verses.length + (_more[g.label]?.length ?? 0) < g.ids.length)
          _ShowAll(
            'Show ${min(searchResultLimit, g.ids.length - g.verses.length - (_more[g.label]?.length ?? 0))} more '
            '· ${_n(g.ids.length - g.verses.length - (_more[g.label]?.length ?? 0))} not yet shown',
            () => _showMore(g),
          ),
      ],
    ];
  }

  List<Widget> _wordSection(BuildContext context) {
    if (_words.isEmpty) return const [];
    final preview = _kind == _Kind.all && _words.length > _wordsPreview;
    final shown = preview ? _words.take(_wordsPreview).toList() : _words;
    final capped = _words.length >= _wordsListed;
    return [
      _Header(
        'Word studies · ${_words.length}${capped ? '+' : ''} Hebrew and Greek '
        '${_words.length == 1 ? 'word' : 'words'}',
      ),
      for (final w in shown)
        _WordTile(
          match: w,
          scope: _scope,
          onTap: () {
            _release();
            showWordStudyOf(context, widget.state, w.code, english: w.term.isEmpty ? null : w.term);
          },
        ),
      if (preview)
        _ShowAll(
          'Show all ${_words.length} word studies',
          () => setState(() => _kind = _Kind.words),
        ),
    ];
  }

  /// The topics that cite the verse a query names, from the topics pack: the verse itself first,
  /// then the topics that cite only its whole chapter. Each shows the author's own words for the
  /// line that cites it.
  List<Widget> _citeSection(BuildContext context) {
    final verse = _citedVerse;
    if (verse == null || !_searched) return const [];
    final s = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant);
    if (!s.db.hasTopicWeb) {
      return [
        _Header('Topics that cite ${verse.label}'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: s.db.hasTopics
              ? ExtrasHint(
                  state: s,
                  part: SettingsPart.topics,
                  text: searchTopicsOfVerseUpdateHint,
                  button: 'Update in Settings',
                )
              : ExtrasHint(state: s, part: SettingsPart.topics, text: searchTopicsOfVerseHint),
        ),
      ];
    }
    if (_cites.isEmpty) {
      return [
        _Header('Topics that cite ${verse.label}'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text("No topic in Nave's or Torrey's lists cites ${verse.label}.", style: muted),
        ),
      ];
    }
    final preview = _kind == _Kind.all;
    final shown = preview ? _cites.take(_citesPreview).toList() : _cites;
    return [
      _Header('Topics that cite ${verse.label} · ${_cites.length}'),
      for (final c in shown)
        ListTile(
          title: Text(c.topic.name),
          subtitle: Text(_citeLine(c), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            _release();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TopicScreen(state: s, topic: c.topic)),
            );
          },
        ),
      if (preview && _cites.length > shown.length)
        _ShowAll('Show all ${_cites.length} topics', () => setState(() => _kind = _Kind.topics)),
    ];
  }

  /// The work, then the author's words for the lines that cite the verse.
  static String _citeLine(TopicCite c) {
    final words = c.labels.take(2).join(' · ');
    final what = c.wholeChapter ? 'names the whole chapter' : words;
    return what.isEmpty ? c.topic.work : '${c.topic.work} · $what';
  }

  List<Widget> _topicSection(BuildContext context) {
    final s = widget.state;
    final scheme = Theme.of(context).colorScheme;
    if (_topics.isEmpty) {
      final asked = _kind == _Kind.topics || (_kind == _Kind.all && _deepFirst);
      return s.db.hasTopics || !asked || !_searched
          ? const []
          : [
              const _Header('Topics'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ExtrasHint(state: s, part: SettingsPart.topics, text: searchTopicsHint),
              ),
            ];
    }
    final preview = _kind == _Kind.all;
    final shown = preview ? _topics.take(_topicsPreview).toList() : _topics;
    return [
      _Header('Topics · ${_topics.length}${_topics.length >= _topicsListed ? '+' : ''}'),
      for (final t in shown)
        ListTile(
          title: Text(t.name),
          subtitle: Text(
            '${BibleDb.topicWorkName(t.work)} · ${_plural(t.lines, 'line')} with passages',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () {
            _release();
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TopicScreen(state: s, topic: t)),
            );
          },
        ),
      if (preview && _topics.length > shown.length)
        _ShowAll('Show all ${_topics.length} topics', () => setState(() => _kind = _Kind.topics)),
    ];
  }

  /// One chip for each work that has a comment on the words in the scope, and one for all.
  List<Widget> _workChips(Map<String, CommentaryModule> modules) {
    final byWork = _commentary.byWork;
    if (byWork.length < 2 && _work == null) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text('All works ${_n(byWork.values.fold(0, (a, b) => a + b))}'),
              selected: _work == null,
              showCheckmark: false,
              onSelected: (_) => _setWork(null),
            ),
            for (final m in modules.values)
              if (byWork.containsKey(m.id) || m.id == _work)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: ChoiceChip(
                    label: Text(
                      '${m.title} ${_n(byWork[m.id] ?? 0)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _work == m.id,
                    showCheckmark: false,
                    onSelected: (_) => _setWork(_work == m.id ? null : m.id),
                  ),
                ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _commentarySection(BuildContext context) {
    final s = widget.state;
    if (!_searched && _commentary.hits.isEmpty) return const [];
    final modules = {for (final m in s.commentary.library.modules()) m.id: m};
    final chips = _kind == _Kind.commentary || _work != null
        ? _workChips(modules)
        : const <Widget>[];
    final narrowed = _work != null || !_scope.isWhole;
    if (_commentary.hits.isEmpty && _searched && narrowed && hasCommentary(s) &&
        (_commentary.byWork.isNotEmpty || _commentary.byBook.isNotEmpty)) {
      return [
        const _Header('Commentary'),
        ...chips,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'No comment${_work == null ? '' : ' in ${modules[_work]?.title ?? _work}'} has those '
            'words${_scope.isWhole ? '' : ' in ${_scope.label}'}.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      ];
    }
    if (_commentary.hits.isEmpty) {
      // Nothing found is one thing to say, nothing installed another; and a long query that is
      // most likely a verse being recalled is not the moment to offer a download.
      final asked = _kind == _Kind.commentary || (_kind == _Kind.all && _deepFirst);
      return hasCommentary(s) || !asked
          ? const []
          : [
              const _Header('Commentary'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ExtrasHint(
                  state: s,
                  part: SettingsPart.commentary,
                  text: searchCommentaryHint,
                ),
              ),
            ];
    }
    final byWork = <String, List<CommentaryHit>>{};
    for (final h in _commentary.hits) {
      byWork.putIfAbsent(h.module, () => []).add(h);
    }
    final preview = _kind == _Kind.all;
    final works = byWork.length;
    return [
      _Header(
        '${_scope.isWhole ? 'Commentary' : 'Commentary on ${_scope.label}'} · '
        '${_plural(_commentary.total, 'comment')} in ${_plural(works, 'work')}, '
        'best matches first',
      ),
      ...chips,
      for (final MapEntry(key: id, value: hits) in byWork.entries) ...[
        if (!preview || works > 1 || hits.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '${modules[id]?.title ?? id} · ${_plural(_commentary.totals[id] ?? hits.length, 'comment')}',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        for (final h in preview ? hits.take(_commentsPreviewPerWork) : hits)
          _CommentTile(
            hit: h,
            onOpen: () {
              _release();
              showCommentary(context, s, _refOf(h), openIntroductions: h.isIntroduction);
            },
            onRead: () => _openVerse(_refOf(h)),
          ),
      ],
      if (preview && _commentary.hits.length > works * _commentsPreviewPerWork)
        _ShowAll(
          'Show more from these ${_plural(works, 'work')}',
          () => setState(() => _kind = _Kind.commentary),
        ),
    ];
  }
}

/// The search lists at most this many words, so a full list is shown with a plus.
const _wordsListed = 40;
const _topicsListed = 40;

/// 3335 as "3,335", so a long count reads at a glance.
String _n(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _plural(int n, String noun) => '${_n(n)} $noun${n == 1 ? '' : 's'}';

/// The passage a hit comments on; a book or chapter introduction opens at the chapter.
Ref _refOf(CommentaryHit h) => Ref(
  bookById(h.book),
  h.chapter == 0 ? 1 : h.chapter,
  h.verseStart == 0 ? null : h.verseStart,
  h.verseStart == 0 ? null : h.verseEnd,
);

/// What Search does and a few things to try, for an empty box.
class _Examples extends StatelessWidget {
  final ValueChanged<String> onTry;
  const _Examples({required this.onTry});

  /// A word, a name of a word, a passage and a Strong's number: one of each way in.
  static const examples = ['holy', 'grace', 'Romans 8', 'G26'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Look a word up in the verses, in the Hebrew and Greek behind it, and in what the '
            'commentaries say. Or type a passage, or a Strong\'s number, to go straight to it.',
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45),
          ),
          const SizedBox(height: 16),
          Text('Try', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final e in examples) ActionChip(label: Text(e), onPressed: () => onTry(e)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// Names how the verses below were found, and how many there are, so the order is checkable.
class _GroupHeader extends StatelessWidget {
  final SearchGroup group;

  /// How many of the group's verses are listed so far.
  final int shown;
  final BookScope scope;
  const _GroupHeader({required this.group, required this.shown, required this.scope});

  @override
  Widget build(BuildContext context) {
    final where = scope.isWhole ? '' : ' in ${scope.label}';
    final count = shown < group.total
        ? '${_n(shown)} of ${_n(group.total)} verses$where, in Bible order'
        : '${_n(group.total)} ${group.total == 1 ? 'verse' : 'verses'}$where, in Bible order';
    return _Header('${group.label} · $count');
  }
}

/// One chip for each translation, with how many verses have the exact words in it; tapping one
/// searches that translation, here only. Reading keeps the translation set in Settings.
class _TranslationChips extends StatelessWidget {
  final Map<String, int> counts;
  final String selected;
  final BookScope scope;
  final ValueChanged<String> onSelected;
  const _TranslationChips({
    required this.counts,
    required this.selected,
    required this.scope,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Verses with the exact words${scope.isWhole ? '' : ' in ${scope.label}'}, by translation',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(key: code, value: n) in counts.entries)
                ChoiceChip(
                  label: Text('$code ${_n(n)}'),
                  selected: code == selected,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(code),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShowAll extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const _ShowAll(this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: TextButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

/// Choose one kind of result, or all of them. The chips wrap, so on a narrow phone every kind is
/// in view and none hides off the side.
class _KindChips extends StatelessWidget {
  final List<_Kind> kinds;
  final _Kind selected;
  final int Function(_Kind kind) count;
  final ValueChanged<_Kind> onSelected;
  const _KindChips({
    required this.kinds,
    required this.selected,
    required this.count,
    required this.onSelected,
  });

  static String _label(_Kind k) => switch (k) {
    _Kind.all => 'All',
    _Kind.verses => 'Verses',
    _Kind.words => 'Word studies',
    _Kind.topics => 'Topics',
    _Kind.commentary => 'Commentary',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Wrap(
        spacing: 8,
        children: [
          for (final k in [_Kind.all, ...kinds])
            ChoiceChip(
              label: Text(k == _Kind.all ? _label(k) : '${_label(k)} ${_n(count(k))}'),
              selected: selected == k,
              showCheckmark: false,
              onSelected: (_) => onSelected(k),
            ),
        ],
      ),
    );
  }
}

class _WordTile extends StatelessWidget {
  final WordMatch match;

  /// The books the counts are of; the whole Bible unless the reader narrowed the search.
  final BookScope scope;
  final VoidCallback onTap;
  const _WordTile({required this.match, required this.scope, required this.onTap});

  String get _usage {
    if (scope.isWhole) {
      return match.uses == 0 && match.text != null
          ? 'not in ${match.text}'
          : 'used ${_plural(match.uses, 'time')} in ${_plural(match.verses, 'verse')}'
                '${match.text == null ? '' : ' of ${match.text}'}';
    }
    if (match.uses == 0) return 'not used in ${scope.label}';
    return 'used ${_plural(match.uses, 'time')} in ${_plural(match.verses, 'verse')}'
        '${match.text == null ? '' : ' of ${match.text}'} in ${scope.label}';
  }

  /// Why the word is listed, in the words of what was done to find it.
  String get _why => switch (match.kind) {
    WordMatchKind.number => "the Strong's number you typed",
    WordMatchKind.original => 'the spelling you typed',
    WordMatchKind.glossed =>
      'STEPBible glosses it "${match.term}" ${_times(match.glossed)}',
    WordMatchKind.defined => 'its lexicon gloss has "${match.term}"',
  };

  static String _times(int n) => n == 1 ? 'once' : (n == 2 ? 'twice' : '$n times');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = match.entry;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5);
    return ListTile(
      isThreeLine: true,
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: e.lemma,
              style: TextStyle(
                fontFamilyFallback: scriptureFontFallback,
                fontSize: 20,
                color: scheme.primary,
              ),
            ),
            if (e.translit.isNotEmpty) TextSpan(text: '   ${e.translit}', style: muted),
          ],
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (e.gloss.isNotEmpty) Text(e.gloss, style: TextStyle(color: scheme.onSurface)),
          Text(
            '${match.language} · ${match.code} · $_usage · $_why',
            style: muted,
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _CommentTile extends StatelessWidget {
  final CommentaryHit hit;
  final VoidCallback onOpen;
  final VoidCallback onRead;
  const _CommentTile({required this.hit, required this.onOpen, required this.onRead});

  String get _label {
    final book = bookById(hit.book).name;
    if (hit.chapter == 0) return '$book, introduction';
    if (hit.verseStart == 0) return '$book ${hit.chapter}, introduction';
    return _refOf(hit).label;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = hit.snippet;
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in hit.marks) {
      if (start < at) continue;
      spans
        ..add(TextSpan(text: text.substring(at, start)))
        ..add(
          TextSpan(
            text: text.substring(start, end),
            style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onSurface),
          ),
        );
      at = end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return ListTile(
      isThreeLine: true,
      title: Text(
        _label,
        style: TextStyle(fontFamilyFallback: scriptureFontFallback, color: scheme.primary),
      ),
      subtitle: Text.rich(
        TextSpan(children: spans),
        style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
      ),
      trailing: IconButton(
        tooltip: 'Open in the Bible',
        icon: const Icon(Icons.menu_book_outlined),
        onPressed: onRead,
      ),
      onTap: onOpen,
    );
  }
}
