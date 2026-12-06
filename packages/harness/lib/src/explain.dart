import 'bible_db.dart';
import 'books.dart';
import 'explain_aliases.dart';
import 'topics.dart';

/// What the Explain sheet shows for a selected word or phrase: one answer, with where it comes from
/// and the rule that chose it. Nothing here is written by Berea except the alias list, and each
/// alias only points into Nave's or Torrey's own lines.
class ExplainEntry {
  /// The heading to show: the topic, then the author's own words for the line or numbered entry.
  final String title;

  /// The work the answer is read from, as [BibleDb.topicWorkName] names it.
  final String source;

  /// Why this entry came up, in a sentence the reader can check ("Numbered entry that cites Acts
  /// 21:8"; "Berea alias: ...").
  final String rule;

  /// The passages of the chosen line (or the lines that cite the verse). Empty for a whole topic.
  final List<TopicRef> refs;

  /// The topic in the pack and the lines of it to open: [firstLine] to [lastLine], inclusive, as
  /// [BibleDb.topicLines] numbers them. Both are -1 for a whole topic.
  final int topicId;
  final int firstLine;
  final int lastLine;

  /// True when this is one of several the reader has to choose between.
  final bool ambiguous;

  /// False for a whole topic, or one of every numbered entry of a topic when nothing said which
  /// (no verse cited, no extra words). Such entries are left out when another topic narrowed.
  final bool narrowed;

  const ExplainEntry({
    required this.title,
    required this.source,
    required this.rule,
    required this.refs,
    required this.topicId,
    this.firstLine = -1,
    this.lastLine = -1,
    this.ambiguous = false,
    this.narrowed = true,
  });

  /// The passage to jump to first, or null for a whole topic.
  TopicRef? get target => refs.isEmpty ? null : refs.first;
}

/// Which parts of the lookup run; the spike switches them off one by one to measure each.
class ExplainOptions {
  final bool aliases;
  final bool seeLinks;
  final bool senses;
  final bool verseLines;
  const ExplainOptions({
    this.aliases = true,
    this.seeLinks = true,
    this.senses = true,
    this.verseLines = true,
  });
}

const _stop = {'the', 'a', 'an', 'some', 'those', 'these'};

/// The lower-case words of [s] with quotes, punctuation, a possessive 's and leading "one of the"
/// or "the" (anywhere) removed. "one of the Seven" is `[seven]`; "the Lord's brother" is `[lord, brother]`.
List<String> explainTokens(String s) {
  final t = s
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r"'\s+s\b"), "'s")
      .replaceAll(RegExp(r"'s\b"), '')
      .replaceAll(RegExp(r"s'(?=\s|$)"), 's')
      .replaceAll(RegExp(r"[^a-z0-9 \-]"), ' ')
      .replaceAll('-', ' ');
  final w = t
      .split(RegExp(r'\s+'))
      .where((x) => x.isNotEmpty && x != 'the')
      .toList();
  while (w.isNotEmpty) {
    if (_stop.contains(w.first)) {
      w.removeAt(0);
    } else if (w.first == 'one' && w.length > 1 && w[1] == 'of') {
      w.removeAt(0);
      w.removeAt(0);
    } else {
      break;
    }
  }
  return w;
}

String _key(Iterable<String> words) => words.join(' ');

/// The forms of a one-word-ended key a name could be filed under: as typed, then without its
/// plural ending, then with one.
List<String> _variants(String k) {
  final out = <String>[k];
  if (k.endsWith('ies') && k.length > 4) {
    out.add('${k.substring(0, k.length - 3)}y');
  }
  if (k.endsWith('es') && k.length > 3) out.add(k.substring(0, k.length - 2));
  if (k.endsWith('s') && k.length > 3) out.add(k.substring(0, k.length - 1));
  out.add('${k}s');
  return out;
}

const _numberWords = {
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
  'thirty',
  'forty',
  'fifty',
  'seventy',
  'hundred',
};

final _numbered = RegExp(r'^\d+\.\s');
final _entity = RegExp(r'&#(\d+);');

String _clean(String s) => s
    .replaceAllMapped(_entity, (m) => String.fromCharCode(int.parse(m[1]!)))
    .replaceAll('&amp;', '&')
    .replaceAll('\u0000', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// [s] as the author's words for a heading: entities decoded, spaces tidied.
String cleanTopicText(String s) => _clean(s);

class _Topic {
  final int id;
  final String work;
  final String name;
  _Topic(this.id, this.work, this.name);
}

class _Index {
  /// Key to the topics filed under it, and how: 0 the name itself, 1 an inverted name ("Pilate,
  /// Pontius"), 2 the words in a bracket ("Eucharist (the Lord's Supper)").
  final byKey = <String, List<(_Topic, int)>>{};
  final byExact = <String, _Topic>{};
  int count = 0;
}

final _indexes = Expando<_Index>('explain index');

_Index _indexOf(BibleDb db) {
  final have = _indexes[db];
  final n =
      db.db.select('SELECT COUNT(*) AS n FROM tp.topics').first['n'] as int;
  if (have != null && have.count == n) return have;
  final idx = _Index()..count = n;
  void add(String k, _Topic t, int how) {
    if (k.isEmpty) return;
    final list = idx.byKey.putIfAbsent(k, () => []);
    if (!list.any((e) => e.$1.id == t.id)) list.add((t, how));
  }

  for (final r in db.db.select(
    'SELECT id, work, name FROM tp.topics ORDER BY work, id',
  )) {
    final t = _Topic(r['id'] as int, r['work'] as String, r['name'] as String);
    var name = t.name;
    idx.byExact.putIfAbsent('${t.work}|${name.toLowerCase()}', () => t);
    final paren = RegExp(r'\(([^)]*)\)').firstMatch(name);
    if (paren != null) {
      add(_key(explainTokens(paren[1]!)), t, 2);
      name = name.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    }
    final the = RegExp(r',\s*the\s*$', caseSensitive: false);
    name = name.replaceAll(the, '');
    final comma = name.indexOf(',');
    if (comma > 0) {
      final first = name.substring(0, comma), rest = name.substring(comma + 1);
      add(_key(explainTokens(first)), t, 1);
      add(_key(explainTokens('$rest $first')), t, 1);
    } else {
      add(_key(explainTokens(name)), t, 0);
    }
  }
  _indexes[db] = idx;
  return idx;
}

bool _cites(List<TopicRef> refs, int? book, int? chapter, int? verse) {
  if (book == null || chapter == null || verse == null) return false;
  for (final r in refs) {
    if (r.book != book || r.verse == 0) continue;
    final after =
        chapter > r.chapter || (chapter == r.chapter && verse >= r.verse);
    final before =
        chapter < r.chapterEnd ||
        (chapter == r.chapterEnd && verse <= r.verseEnd);
    if (after && before) return true;
  }
  return false;
}

bool _isHeader(TopicLine l) =>
    _numbered.hasMatch(l.label) ||
    (l.label == l.label.toUpperCase() && RegExp(r'[A-Z]{2}').hasMatch(l.label));

/// The last line of the section that begins at [start]: a numbered entry or an upper-case heading
/// without passages runs to the next one; any other line stands alone.
int _sectionEnd(List<TopicLine> lines, int start) {
  if (!_isHeader(lines[start])) return start;
  var end = start;
  while (end + 1 < lines.length && !_isHeader(lines[end + 1])) {
    end++;
  }
  return end;
}

List<TopicRef> _sectionRefs(List<TopicLine> lines, int a, int b) => [
  for (var i = a; i <= b; i++) ...lines[i].refs,
];

/// The lines of a topic that cite the verse being read (at most three; more says nothing).
List<ExplainEntry> _verseLines(
  _Topic topic,
  List<TopicLine> lines,
  String name,
  String source,
  String head,
  int how,
  int? book,
  int? chapter,
  int? verse,
  String at,
  String rule,
) {
  final cite = [
    for (var i = 0; i < lines.length; i++)
      if (_cites(lines[i].refs, book, chapter, verse)) i,
  ];
  if (cite.isEmpty || cite.length > 3) return const [];
  return [
    for (final i in cite)
      ExplainEntry(
        title: '$name: ${_clean(lines[i].label)}',
        source: source,
        rule: '$head$rule; the line that cites $at',
        refs: lines[i].refs,
        topicId: topic.id,
        firstLine: i,
        lastLine: _sectionEnd(lines, i),
      ),
  ];
}

final _trailingSee = RegExp(r"\bSee\s+([A-Z][A-Za-z' ]*?)\s*$");

String _where(int? book, int? chapter, int? verse) =>
    book == null || chapter == null || verse == null
    ? ''
    : '${bookById(book).name} $chapter:$verse';

/// What the reader gets for [phrase] read in [book] [chapter]:[verse] (all three optional). The
/// list is empty when nothing in Nave or Torrey is filed under those words; several entries mean
/// the words fit more than one and nothing here could tell which (each is then [ExplainEntry.ambiguous]).
///
/// The rules, in order: a Berea alias for the words (see `explain_aliases.dart`), else a topic named
/// by the words (plural, "X, the", an inverted name or a bracket included), following a pure "See X"
/// topic to X; then for a topic whose entries are numbered ("1. The brother of Herod", "3. One of
/// the seven servants") the numbered entry that names the extra words or that cites the verse; for
/// any other topic the lines that cite the verse.
List<ExplainEntry> explainPhrase(
  BibleDb db,
  String phrase, {
  int? book,
  int? chapter,
  int? verse,
  ExplainOptions options = const ExplainOptions(),
  int limit = 8,
}) {
  if (!db.hasTopics) return const [];
  final tokens = explainTokens(phrase);
  if (tokens.isEmpty) return const [];
  final idx = _indexOf(db);
  final at = _where(book, chapter, verse);
  final shown = phrase.trim();

  if (options.aliases) {
    final key = _key(tokens);
    final forms = _variants(key).toSet();
    for (final a in explainAliases) {
      if (!a.phrases.any(forms.contains)) continue;
      if (a.books.isNotEmpty && (book == null || !a.books.contains(book))) {
        continue;
      }
      return _prefer(
        _aliasEntries(db, idx, a, shown, book, chapter, verse, at),
      ).take(limit).toList();
    }
  }

  // A topic named by all of the words, else by the first or last of them with the rest as extra
  // words that must pick one numbered entry.
  final found = <(_Topic, int, List<String>)>[];
  List<String> read = const [];
  void collect(List<String> words, List<String> extra) {
    for (final v in _variants(_key(words))) {
      final es = idx.byKey[v];
      if (es == null) continue;
      for (final e in es) {
        if (!found.any((f) => f.$1.id == e.$1.id)) {
          found.add((e.$1, e.$2, extra));
        }
      }
      return; // the name as typed wins over its plural or singular
    }
  }

  collect(tokens, const []);
  if (found.isEmpty &&
      tokens.length > 1 &&
      _numberWords.contains(tokens.first)) {
    collect(tokens.sublist(1), const []);
    if (found.isNotEmpty) {
      read = [
        'read "$shown" as "${tokens.sublist(1).join(' ')}", leaving out the number',
      ];
    }
  }

  if (found.isEmpty && options.senses && tokens.length > 1) {
    for (var n = tokens.length - 1; n >= 1 && found.isEmpty; n--) {
      collect(tokens.sublist(0, n), tokens.sublist(n));
    }
    for (var n = 1; n < tokens.length && found.isEmpty; n++) {
      collect(tokens.sublist(n), tokens.sublist(0, n));
    }
  }

  final out = <ExplainEntry>[];
  for (final (topic, how, extra) in found) {
    out.addAll(
      _topicEntries(
        db,
        idx,
        topic,
        how,
        extra,
        shown,
        book,
        chapter,
        verse,
        at,
        options,
        0,
        read,
      ),
    );
  }
  return _prefer(out).take(limit).toList();
}

/// Entries a rule narrowed push out the ones nothing narrowed.
List<ExplainEntry> _prefer(List<ExplainEntry> all) {
  if (!all.any((e) => e.narrowed)) return all;
  return [
    for (final e in all)
      if (e.narrowed) e,
  ];
}

String _filedAs(int how) => switch (how) {
  1 => ', an inverted name',
  2 => ', the words in its bracket',
  _ => '',
};

List<ExplainEntry> _topicEntries(
  BibleDb db,
  _Index idx,
  _Topic topic,
  int how,
  List<String> extra,
  String shown,
  int? book,
  int? chapter,
  int? verse,
  String at,
  ExplainOptions options,
  int hops,
  List<String> chain,
) {
  final lines = db.topicLines(topic.id);
  final source = BibleDb.topicWorkName(topic.work);
  final head = chain.isEmpty ? '' : '${chain.join(' → ')} → ';

  // A topic that only says "See X" is followed to X.
  if (options.seeLinks &&
      hops < 2 &&
      lines.isNotEmpty &&
      lines.every(
        (l) => l.refs.isEmpty && l.label.toLowerCase().startsWith('see '),
      )) {
    final out = <ExplainEntry>[];
    for (final l in lines) {
      final target = l.label
          .substring(4)
          .split(RegExp(r'\s+,|\s+Also\b|,'))
          .first
          .trim();
      for (final v in _variants(_key(explainTokens(target)))) {
        for (final e in idx.byKey[v] ?? const <(_Topic, int)>[]) {
          if (e.$1.work != topic.work || e.$1.id == topic.id) continue;
          out.addAll(
            _topicEntries(
              db,
              idx,
              e.$1,
              e.$2,
              extra,
              shown,
              book,
              chapter,
              verse,
              at,
              options,
              hops + 1,
              [...chain, '${topic.name} (see ${e.$1.name})'],
            ),
          );
        }
      }
      if (out.isNotEmpty) break;
    }
    if (out.isNotEmpty) return out;
  }

  final numbered = [
    for (var i = 0; i < lines.length; i++)
      if (_numbered.hasMatch(lines[i].label)) i,
  ];
  final name = _clean(topic.name);

  ExplainEntry sense(
    int i,
    String rule, {
    bool ambiguous = false,
    bool narrowed = true,
  }) {
    final end = _sectionEnd(lines, i);
    final inSection = _sectionRefs(lines, i, end);
    final citing = [
      for (var j = i; j <= end; j++)
        if (_cites(lines[j].refs, book, chapter, verse)) ...lines[j].refs,
    ];
    final refs = citing.isNotEmpty
        ? citing
        : (lines[i].refs.isNotEmpty
              ? lines[i].refs
              : inSection.take(6).toList());
    return ExplainEntry(
      title: '$name: ${_clean(lines[i].label)}',
      source: source,
      rule: '$head$rule',
      refs: refs,
      topicId: topic.id,
      firstLine: i,
      lastLine: end,
      ambiguous: ambiguous,
      narrowed: narrowed,
    );
  }

  // A numbered entry that only says "See X" (4. Whose surname was Mark See MARK) lends X's lines
  // that cite the verse, or X itself when [whole].
  List<ExplainEntry> lend(int i, {required bool whole}) {
    if (!options.seeLinks ||
        _sectionRefs(lines, i, _sectionEnd(lines, i)).isNotEmpty) {
      return const [];
    }
    final m = _trailingSee.firstMatch(_clean(lines[i].label));
    if (m == null) return const [];
    final out = <ExplainEntry>[];
    for (final v in _variants(_key(explainTokens(m[1]!)))) {
      final es = idx.byKey[v];
      if (es == null) continue;
      for (final e in es) {
        if (e.$1.work != topic.work || e.$1.id == topic.id) continue;
        final why =
            'Name match on "${topic.name}"; numbered entry ${lines[i].label.split('.').first} says "See ${e.$1.name}"';
        final cite = _verseLines(
          e.$1,
          db.topicLines(e.$1.id),
          _clean(e.$1.name),
          source,
          head,
          e.$2,
          book,
          chapter,
          verse,
          at,
          why,
        );
        if (cite.isNotEmpty) {
          out.addAll(cite);
        } else if (whole) {
          out.add(
            ExplainEntry(
              title: _clean(e.$1.name),
              source: source,
              rule: '$head$why',
              refs: const [],
              topicId: e.$1.id,
              narrowed: false,
            ),
          );
        }
      }
      break;
    }
    return out;
  }

  if (options.senses && numbered.length >= 2) {
    final words = [
      for (final w in extra)
        if (w.length >= 3 && w != 'the') w,
    ];
    if (words.isNotEmpty) {
      var named = [
        for (final i in numbered)
          if (words.every(
            (w) => _clean(lines[i].label).toLowerCase().contains(w),
          ))
            i,
      ];
      if (named.length > 1) {
        // Prefer the entry whose heading begins with the words or sends the reader to them.
        final w = words.join(' ');
        final best = [
          for (final i in named)
            if (_clean(lines[i].label)
                    .toLowerCase()
                    .replaceFirst(RegExp(r'^\d+\.\s*'), '')
                    .startsWith(w) ||
                _clean(lines[i].label).toLowerCase().endsWith('see $w'))
              i,
        ];
        if (best.isNotEmpty) named = best;
      }
      if (named.isNotEmpty) {
        final out = <ExplainEntry>[];
        for (final i in named) {
          final lentLines = lend(i, whole: true);
          out.addAll(
            lentLines.isNotEmpty
                ? lentLines
                : [
                    sense(
                      i,
                      'Name match on "${topic.name}"${_filedAs(how)}; the numbered entry whose heading has "${words.join(' ')}"',
                      ambiguous: named.length > 1,
                    ),
                  ],
          );
        }
        return out;
      }
    }
    final citing = [
      for (final i in numbered)
        if (_sectionRefs(
          lines,
          i,
          _sectionEnd(lines, i),
        ).any((r) => _cites([r], book, chapter, verse)))
          i,
    ];
    if (citing.isNotEmpty) {
      return [
        for (final i in citing)
          sense(
            i,
            'Name match on "${topic.name}"${_filedAs(how)}; the numbered entry that cites $at',
            ambiguous: citing.length > 1,
          ),
      ];
    }
    final lent = [for (final i in numbered) ...lend(i, whole: false)];
    if (lent.isNotEmpty) return lent;
    if (words.isNotEmpty) {
      return const []; // extra words that no entry has: not this topic
    }
    return [
      for (final i in numbered)
        sense(
          i,
          'Name match on "${topic.name}"${_filedAs(how)}; ${numbered.length} numbered entries and none cites ${at.isEmpty ? 'a verse you are reading' : at}',
          ambiguous: true,
          narrowed: false,
        ),
    ];
  }
  if (extra.isNotEmpty && numbered.length < 2) {
    return const []; // extra words need numbered entries to pick from
  }

  if (options.verseLines) {
    final cite = _verseLines(
      topic,
      lines,
      name,
      source,
      head,
      how,
      book,
      chapter,
      verse,
      at,
      'Name match on "${topic.name}"${_filedAs(how)}',
    );
    if (cite.isNotEmpty) return cite;
  }
  return [
    ExplainEntry(
      title: name,
      source: source,
      rule: '${head}Name match on "${topic.name}"${_filedAs(how)}',
      refs: const [],
      topicId: topic.id,
      narrowed: false,
    ),
  ];
}

List<ExplainEntry> _aliasEntries(
  BibleDb db,
  _Index idx,
  ExplainAlias a,
  String shown,
  int? book,
  int? chapter,
  int? verse,
  String at,
) {
  final made = <(AliasTarget, ExplainEntry)>[];
  for (final t in a.targets) {
    final topic = idx.byExact['${t.work}|${t.topic.toLowerCase()}'];
    if (topic == null) continue;
    final lines = db.topicLines(topic.id);
    final source = BibleDb.topicWorkName(topic.work);
    final said =
        'Berea list: "$shown" is filed with ${topic.work}\'s "${topic.name}"';
    int? at0;
    if (t.sense != null) {
      var n = 0;
      for (var i = 0; i < lines.length; i++) {
        if (_numbered.hasMatch(lines[i].label) && ++n == t.sense) {
          at0 = i;
          break;
        }
      }
    } else if (t.line != null) {
      for (var i = 0; i < lines.length; i++) {
        if (_clean(
          lines[i].label,
        ).toLowerCase().startsWith(t.line!.toLowerCase())) {
          at0 = i;
          break;
        }
      }
    }
    if ((t.sense != null || t.line != null) && at0 == null) continue;
    if (at0 == null) {
      final cite = _verseLines(
        topic,
        lines,
        _clean(topic.name),
        source,
        '',
        0,
        book,
        chapter,
        verse,
        at,
        said,
      );
      if (cite.isNotEmpty) {
        for (final e in cite) {
          made.add((t, e));
        }
      } else {
        made.add((
          t,
          ExplainEntry(
            title: _clean(topic.name),
            source: source,
            rule: said,
            refs: const [],
            topicId: topic.id,
            narrowed: false,
          ),
        ));
      }
    } else {
      final end = _sectionEnd(lines, at0);
      final inSection = _sectionRefs(lines, at0, end);
      made.add((
        t,
        ExplainEntry(
          title: '${_clean(topic.name)}: ${_clean(lines[at0].label)}',
          source: source,
          rule: '$said, "${_clean(lines[at0].label)}"',
          refs: lines[at0].refs.isNotEmpty
              ? lines[at0].refs
              : inSection.take(6).toList(),
          topicId: topic.id,
          firstLine: at0,
          lastLine: end,
        ),
      ));
    }
  }
  if (a.byVerse && made.length > 1) {
    final citing = [
      for (final m in made)
        if (m.$2.firstLine >= 0
            ? _sectionRefs(
                db.topicLines(m.$2.topicId),
                m.$2.firstLine,
                m.$2.lastLine,
              ).any((r) => _cites([r], book, chapter, verse))
            : db
                  .topicLines(m.$2.topicId)
                  .any((l) => _cites(l.refs, book, chapter, verse)))
          m.$2,
    ];
    if (citing.isNotEmpty) {
      return [
        for (final e in citing)
          ExplainEntry(
            title: e.title,
            source: e.source,
            rule: '${e.rule}; the one that cites $at',
            refs: e.refs,
            topicId: e.topicId,
            firstLine: e.firstLine,
            lastLine: e.lastLine,
            ambiguous: citing.length > 1,
          ),
      ];
    }
    return [
      for (final m in made)
        ExplainEntry(
          title: m.$2.title,
          source: m.$2.source,
          rule:
              '${m.$2.rule}; none of these cites ${at.isEmpty ? 'a verse you are reading' : at}',
          refs: m.$2.refs,
          topicId: m.$2.topicId,
          firstLine: m.$2.firstLine,
          lastLine: m.$2.lastLine,
          ambiguous: true,
        ),
    ];
  }
  return [for (final m in made) m.$2];
}
