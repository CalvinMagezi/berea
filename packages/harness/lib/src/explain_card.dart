import 'bible_db.dart';
import 'books.dart';
import 'catena.dart';
import 'catena_index.dart';
import 'commentary.dart';
import 'explain.dart';
import 'explain_commentary.dart';
import 'ref_parser.dart';
import 'scripture_links.dart';
import 'search_text.dart';
import 'sword.dart' show otBookCount;
import 'topic_web.dart';
import 'topics.dart';

/// The answer card at the top of Explain: for a phrase on a verse, a few things quoted from the
/// works on this device, each with the rule that chose it. Berea writes none of it. The card holds,
/// in this order: the line of Nave and Torrey the phrase is filed under, with the text of the verses
/// it cites; one whole sentence from each installed commentary on the verse; the Treasury of
/// Scripture Knowledge's own references under the phrase; and the writers the Catena Aurea quotes
/// on the verse.

// ---------------------------------------------------------------------------------------------
// Older English

/// The older forms of a few words, which the King James Bible and the commentaries use where the
/// BSB uses the new ones. A short fixed list, shown to the reader whenever it is used: no rule
/// beyond a word-for-word swap, so "your only son" is also looked for as "thy only son" and
/// "thine only son".
const olderEnglish = <String, List<String>>{
  'your': ['thy', 'thine'],
  'yours': ['thine'],
  'yourself': ['thyself'],
  'you': ['thou', 'thee', 'ye'],
  'has': ['hath'],
  'does': ['doth'],
  'says': ['saith'],
};

/// At most this many older wordings are looked for.
const olderFormsLimit = 6;

/// The older wordings of the stretches [groups] of a phrase, fewest swapped words first. A phrase
/// with more than three swappable words is only swapped at the first three. Several stretches are
/// swapped one stretch at a time and joined with [explainGap].
List<String> olderFormsOf(List<List<String>> groups) {
  final out = <(int, String)>[];
  for (var g = 0; g < groups.length; g++) {
    final words = groups[g];
    final at = [
      for (var i = 0; i < words.length; i++)
        if (olderEnglish.containsKey(words[i])) i,
    ].take(3).toList();
    if (at.isEmpty) continue;
    // Every choice of one form (or the word as it is) at each swappable place.
    var choices = <List<String>>[<String>[]];
    for (final i in at) {
      choices = [
        for (final c in choices)
          for (final form in [words[i], ...olderEnglish[words[i]]!]) [...c, form],
      ];
    }
    for (final c in choices) {
      final swapped = [...words];
      var changed = 0;
      for (var k = 0; k < at.length; k++) {
        swapped[at[k]] = c[k];
        if (c[k] != words[at[k]]) changed++;
      }
      if (changed == 0) continue;
      final text = [
        for (var h = 0; h < groups.length; h++) (h == g ? swapped : groups[h]).join(' '),
      ].join(' $explainGap ');
      out.add((changed, text));
    }
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  final seen = <String>{};
  return [
    for (final (_, t) in out)
      if (seen.add(t)) t,
  ].take(olderFormsLimit).toList();
}

// ---------------------------------------------------------------------------------------------
// The Treasury of Scripture Knowledge

/// One phrase of a verse the Treasury anchors a list of references to, as it prints it: "the
/// Word." with "14; 1Jo 1:1,2; 5:7; Re 19:13" beneath it.
class TreasuryAnchor {
  /// The phrase, as printed, without its closing full stop.
  final String phrase;

  /// The passages of its list, in the order it prints them, each once.
  final List<Ref> refs;
  const TreasuryAnchor(this.phrase, this.refs);
}

final _refItem = RegExp(
  r'^\*?(?:[1-3]?[A-Za-z]{1,5}\.?[ ])?(?:\d{1,3}:)?\d{1,3}(?:[ ]?[-–][ ]?\d{1,3})?'
  r'(?:,[ ]?\d{1,3}(?:[ ]?[-–][ ]?\d{1,3})?)*$',
);

/// The Treasury ends a list with a mark for a note on the Greek or Hebrew ("; *Gr:"); the list is
/// what comes before it.
String _withoutFootnote(String line) =>
    line.trim().replaceFirst(RegExp(r';?[ ]*\*[A-Za-z]{1,4}:?$'), '').trim();

/// True for a line that is only a Treasury list of references: items between semicolons, each an
/// optional book, an optional chapter and a run of verses. A line that is a footnote ("*Gr:") or
/// a phrase is not.
bool _isReferenceLine(String line) {
  final t = _withoutFootnote(line);
  if (t.isEmpty || !RegExp(r'\d').hasMatch(t)) return false;
  return t.split(';').every((piece) => _refItem.hasMatch(piece.trim()));
}

/// The phrases of a Treasury comment on [book] [chapter] with the references printed under each.
///
/// The Treasury prints a phrase of the verse on a line ending in a full stop and the references
/// for it on the lines after. A reference with no book is read by the Treasury's own convention
/// ([referenceListLinks]); every other reference is read by [scriptureLinks]. A line that is
/// neither a phrase followed by references nor a list of references is ignored: the verse
/// headings at the top and "*Gr:" footnotes. Nothing is guessed: a list that cannot be read
/// whole is dropped.
List<TreasuryAnchor> parseTreasury(
  String text, {
  required Book book,
  required int chapter,
  bool Function(Ref)? exists,
}) {
  final out = <TreasuryAnchor>[];
  String? phrase;
  List<Ref>? refs;
  void close() {
    final p = phrase, r = refs;
    if (p != null && r != null && r.isNotEmpty) out.add(TreasuryAnchor(p, r));
    refs = null;
  }

  for (final raw in text.split('\n')) {
    final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.isEmpty) continue;
    if (_isReferenceLine(line)) {
      if (phrase == null) continue;
      final list = refs ??= [];
      final links = commentaryLinks(
        _withoutFootnote(line),
        module: treasuryModuleId,
        book: book,
        chapter: chapter,
        exists: exists,
      );
      for (final l in links) {
        if (!list.contains(l.ref)) list.add(l.ref);
      }
      continue;
    }
    if (line.startsWith('*')) continue;
    close();
    // A heading such as "1 The divinity, humanity, office..." is not a phrase of the verse.
    phrase = RegExp(r'^\d').hasMatch(line) ? null : line.replaceFirst(RegExp(r'\.+$'), '').trim();
  }
  close();
  return out;
}

bool _holds(List<String> whole, List<String> part) {
  if (part.isEmpty || part.length > whole.length) return false;
  for (var i = 0; i + part.length <= whole.length; i++) {
    var same = true;
    for (var j = 0; j < part.length && same; j++) {
      same = whole[i + j] == part[j];
    }
    if (same) return true;
  }
  return false;
}

List<String> _core(List<String> words) {
  var from = 0, to = words.length;
  while (from < to && searchStopWords.contains(words[from])) {
    from++;
  }
  while (to > from && searchStopWords.contains(words[to - 1])) {
    to--;
  }
  return words.sublist(from, to);
}

/// How [anchor] answers [phrase]: 0 the same words, 1 the anchor has the phrase's words, 2 the
/// phrase has the anchor's words, null when neither. Function words at either end ("the", "my",
/// "of") do not count in 1 and 2, so an anchor of function words alone fits nothing. Older wordings
/// of the phrase count as the phrase, since the Treasury is printed against the King James text.
int? treasuryFit(String anchor, ExplainQuery phrase) {
  final a = searchTokens(anchor);
  if (a.isEmpty) return null;
  final inner = _core(a);
  final groups = [...phrase.groups, for (final o in phrase.olderQueries) ...o.groups];
  int? best;
  for (final g in groups) {
    int? fit;
    final core = _core(g);
    if (g.join(' ') == a.join(' ')) {
      fit = 0;
    } else if (core.isNotEmpty && _holds(a, core)) {
      fit = 1;
    } else if (inner.isNotEmpty && _holds(g, inner)) {
      fit = 2;
    }
    if (fit != null && (best == null || fit < best)) best = fit;
  }
  return best;
}

/// Longest list of references one anchor shows on the card.
const treasuryRefsShown = 24;

/// The most anchors the card shows.
const treasuryAnchorsShown = 4;

// ---------------------------------------------------------------------------------------------
// The card

/// A passage and, when the Bible has it, its text.
class CardVerse {
  /// As the author printed it: "Hebrews 1:8-10".
  final String label;

  /// Where a tap goes.
  final Ref ref;

  /// The BSB (or the chosen translation) text of the first verses of it; null for a whole chapter.
  final String? text;

  /// True when the text has the phrase as asked, or in its older wording.
  final bool hasWords;
  const CardVerse(this.label, this.ref, {this.text, this.hasWords = false});
}

/// A line of Nave or Torrey the phrase is filed under, with the verses it cites.
class CardTopic {
  final ExplainEntry entry;

  /// The first passages of the line, with their text.
  final List<CardVerse> verses;

  /// How many passages the line cites in all.
  final int total;
  const CardTopic(this.entry, this.verses, this.total);
}

/// A phrase of the Treasury and the passages it lists.
class CardTreasury {
  final String phrase;

  /// How the printed phrase relates to the one asked about; see [treasuryFit].
  final int fit;
  final List<CardVerse> verses;
  final int total;
  const CardTreasury(this.phrase, this.fit, this.verses, this.total);
}

/// A writer the Catena Aurea quotes on the verse, with the first sentence of theirs that has the
/// phrase, when one does.
class CardWriter {
  final CatenaVoice voice;
  final ExplainSentence? sentence;
  const CardWriter(this.voice, this.sentence);
}

/// Where the verse stands, from the verse outward, each rung read from one source: the section
/// the publisher heads, the chapter, the book, and the books the Treasury of Scripture Knowledge
/// and the OpenBible cross references tie the verse to. Counts and names only; nothing is said
/// about what the verse is for.
class WhereItFits {
  /// The BSB heading over the verse and the verses it runs over; null when the database has none.
  final String? sectionTitle;
  final Ref? section;

  /// The chapter, how many chapters the book has, and whether any installed commentary speaks on it.
  final Ref chapter;
  final int chapters;
  final bool chapterCommentary;

  /// The book's place in the Bible: 1 to 66, and whether it is in the New Testament.
  final int bookNumber;
  final bool newTestament;

  /// Books the Treasury's lists on this verse point to, most references first, and how many
  /// references that is; empty when the Treasury is not installed.
  final List<(Book, int)> treasuryBooks;
  final int treasuryRefs;

  /// The same for OpenBible's cross references from the verse; empty without them.
  final List<(Book, int)> crossBooks;
  final int crossRefs;

  /// How many topics of Nave and Torrey cite the verse; null without the topics pack.
  final int? topics;
  const WhereItFits({
    this.sectionTitle,
    this.section,
    required this.chapter,
    required this.chapters,
    this.chapterCommentary = false,
    required this.bookNumber,
    required this.newTestament,
    this.treasuryBooks = const [],
    this.treasuryRefs = 0,
    this.crossBooks = const [],
    this.crossRefs = 0,
    this.topics,
  });
}

/// The books of [refs] with how many of the references are in each, most first, then in Bible order.
List<(Book, int)> _booksOf(Iterable<Ref> refs) {
  final counts = <int, int>{};
  for (final r in refs) {
    counts[r.book.id] = (counts[r.book.id] ?? 0) + 1;
  }
  final out = [for (final e in counts.entries) (bookById(e.key), e.value)];
  out.sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$1.id.compareTo(b.$1.id));
  return out;
}

WhereItFits _whereItFits(
  BibleDb bible,
  CommentaryLibrary library,
  Ref verse,
  String translation,
  List<Ref> treasury,
  bool treasuryInstalled,
) {
  final first = verse.verseStart ?? 1;
  final headings = bible.headings(verse.book, verse.chapter, translation: translation);
  Heading? over;
  for (final h in headings) {
    if (h.verse > first) continue;
    // The section heading, not a division above it or a stanza below it, when there is one.
    if (over == null || h.rank == 1 || (over.rank != 1 && h.rank >= over.rank)) over = h;
  }
  Ref? section;
  if (over != null) {
    final span = sectionSpan(headings, over, bible.lastVerse(verse.book, verse.chapter));
    section = Ref(verse.book, verse.chapter, span.start, span.end);
  }
  var cross = <Ref>[];
  try {
    cross = [for (final x in bible.xrefs(verse, k: 200)) x.to];
  } on Object {
    cross = [];
  }
  return WhereItFits(
    sectionTitle: over == null ? null : cleanTopicText(over.text),
    section: section,
    chapter: Ref(verse.book, verse.chapter),
    chapters: bible.chapterCount(verse.book, translation: translation),
    chapterCommentary: library.chapterWorks(verse.book.id, verse.chapter).isNotEmpty,
    bookNumber: verse.book.id,
    newTestament: verse.book.id > otBookCount,
    treasuryBooks: treasuryInstalled ? _booksOf(treasury) : const [],
    treasuryRefs: treasuryInstalled ? treasury.length : 0,
    crossBooks: _booksOf(cross),
    crossRefs: cross.length,
    topics: bible.hasTopics
        ? topicsCitingVerse(bible, verse.book.id, verse.chapter, first).length
        : null,
  );
}

class ExplainCard {
  /// The older wordings looked for as well, shown so a gap in wording never reads as "none".
  final List<String> olderForms;

  /// Lines of Nave and Torrey filed under the phrase, at most [cardTopicsShown].
  final List<CardTopic> topics;

  /// How many lines were filed under the phrase in all (or, for a [guessed] card, how many fit).
  final int topicsTotal;

  /// True when no line is filed under the phrase and [topics] are instead lines that cite the verse,
  /// chosen by a stated rule ([guessRule]); the card must not present them as the answer.
  final bool guessed;

  /// One sentence from each installed commentary that has one on the verse.
  final List<ExplainSentence> sentences;

  /// Works that have a comment on the verse but no sentence that has the phrase.
  final List<String> silent;

  /// False when no commentary is installed.
  final bool hasCommentaries;

  /// The Treasury's phrases for this one; [treasuryInstalled] says whether the Treasury is there.
  final List<CardTreasury> treasury;
  final bool treasuryInstalled;

  /// How many Treasury phrases fit, beyond those shown.
  final int treasuryMore;

  /// The writers of the Catena Aurea on the verse, those with a sentence that has the phrase first.
  final List<CardWriter> writers;

  /// True when the Catena Aurea is installed and has comments on the verse.
  final bool catena;

  /// Where the verse stands in its section, chapter, book and the Bible; null for an empty card.
  final WhereItFits? fits;
  const ExplainCard({
    this.olderForms = const [],
    this.topics = const [],
    this.topicsTotal = 0,
    this.guessed = false,
    this.sentences = const [],
    this.silent = const [],
    this.hasCommentaries = false,
    this.treasury = const [],
    this.treasuryInstalled = false,
    this.treasuryMore = 0,
    this.writers = const [],
    this.catena = false,
    this.fits,
  });

  static const empty = ExplainCard();
}

const cardTopicsShown = 3;

/// The rule behind a guessed line, printed with it.
const guessRule =
    'Not filed under these words. Of the lines of Nave and Torrey that name this verse, those '
    'with a word of your phrase in their name or heading come first, then those that cite the '
    'fewest passages in all.';

/// When no line of Nave or Torrey is filed under the words, the lines that name the verse itself
/// (not only its chapter), one line for each topic: first those with a word of the phrase in the
/// topic's name or the line's heading, then the fewest passages in all, then by name. Only a rule,
/// not a reading: a line that cites few passages is narrow, and that is all this says.
List<(ExplainEntry, int)> _guessedLines(BibleDb bible, Ref verse, ExplainQuery phrase) {
  final first = verse.verseStart ?? 1;
  final words = phrase.content.toSet();
  bool has(String text) => searchTokens(text).any(words.contains);
  final out = <(ExplainEntry, int)>[];
  final named = <ExplainEntry>{};
  for (final t in topicsCitingVerse(bible, verse.book.id, verse.chapter, first, phrase)) {
    final lines = bible.topicLines(t.topic.id);
    int? best;
    for (var i = 0; i < lines.length; i++) {
      final refs = lines[i].refs;
      final names = refs.any(
        (r) => r.book == verse.book.id && r.verse != 0 && topicRefCovers(r, verse.chapter, first),
      );
      if (!names) continue;
      if (best == null || refs.length < lines[best].refs.length) best = i;
    }
    if (best == null) continue;
    final label = cleanTopicText(lines[best].label);
    final name = cleanTopicText(t.topic.name);
    final entry = ExplainEntry(
      title: label.isEmpty ? name : '$name: $label',
      source: BibleDb.topicWorkName(t.topic.work),
      rule: guessRule,
      refs: lines[best].refs,
      topicId: t.topic.id,
      firstLine: best,
      lastLine: best,
    );
    if (has(name) || has(label)) named.add(entry);
    out.add((entry, lines[best].refs.length));
  }
  out.sort((a, b) {
    final byWord = (named.contains(a.$1) ? 0 : 1).compareTo(named.contains(b.$1) ? 0 : 1);
    if (byWord != 0) return byWord;
    final byCount = a.$2.compareTo(b.$2);
    return byCount != 0 ? byCount : a.$1.title.compareTo(b.$1.title);
  });
  return out;
}

const cardVersesShown = 6;
const _cardVerseCount = 3;

/// A sentence needs at least this many words to stand as an answer.
const cardSentenceWords = 5;

final _verseLead = RegExp(
  r'^(?:Verses?|Vv?s?|Ver)\.?[ ]?\d{1,3}(?:[ ]?[-–,][ ]?\d{1,3})*[ ]?[.:,;]?[ ]*',
  caseSensitive: false,
);

/// [sentence] without a "Verses 1-5" lead, when words are left; and null when it is no answer: too
/// short, mostly numbers, or only words the verse itself has.
String? _answer(String sentence, Set<String> verseWords) {
  var s = sentence;
  final lead = _verseLead.firstMatch(s);
  if (lead != null && s.length > lead.end) s = s.substring(lead.end);
  final tokens = searchTokens(s);
  if (tokens.length < cardSentenceWords) return null;
  final numbers = tokens.where((t) => RegExp(r'^\d+$').hasMatch(t)).length;
  if (numbers * 3 > tokens.length) return null;
  if (tokens.every(verseWords.contains)) return null;
  return s.trim();
}

List<CardVerse> _versesOf(BibleDb bible, List<Ref> refs, ExplainQuery phrase, String translation) {
  final out = <CardVerse>[];
  for (final ref in refs) {
    out.add(_verseFor(bible, ref.label, ref, phrase, translation));
  }
  return out;
}

CardVerse _verseFor(BibleDb bible, String label, Ref ref, ExplainQuery phrase, String translation) {
  if (ref.verseStart == null) return CardVerse(label, ref);
  final whole = bible.passage(ref, translation: translation);
  if (whole.isEmpty) return CardVerse(label, ref);
  String join(Iterable<Verse> vs) => vs.map((v) => v.text).join(' ').trim();
  final all = join(whole);
  // The words are looked for in the whole passage; the text shown is its first verses.
  final has =
      phrase.exactMarks(all).isNotEmpty ||
      phrase.olderQueries.any((o) => o.exactMarks(all).isNotEmpty);
  final shown = whole.length <= _cardVerseCount ? all : join(whole.take(_cardVerseCount));
  return CardVerse(label, ref, text: shown, hasWords: has);
}

Ref _refOf(TopicRef r) => r.verse == 0
    ? Ref(bookById(r.book), r.chapter)
    : Ref(bookById(r.book), r.chapter, r.verse, r.chapterEnd == r.chapter ? r.verseEnd : r.verse);

/// The card for [phrase] on [verse], read from the Bible [bible], the commentaries [library] and
/// the lines of Nave and Torrey [entries] already found for the phrase.
ExplainCard buildExplainCard(
  BibleDb bible,
  CommentaryLibrary library,
  ExplainQuery phrase,
  Ref verse, {
  required String translation,
  required List<ExplainEntry> entries,
}) {
  if (phrase.isTooCommon) return ExplainCard.empty;
  final first = verse.verseStart ?? 1;
  final last = verse.verseEnd ?? first;
  final verseText = bible.passage(verse, translation: translation).map((v) => v.text).join(' ');
  final verseWords = searchTokens(verseText).toSet();

  final guess = entries.isEmpty && bible.hasTopics
      ? [for (final (e, _) in _guessedLines(bible, verse, phrase)) e]
      : const <ExplainEntry>[];
  final shownEntries = entries.isNotEmpty ? entries : guess;
  final topics = [
    for (final e in shownEntries.take(cardTopicsShown))
      CardTopic(e, [
        for (final r in e.refs.take(cardVersesShown))
          _verseFor(bible, topicRefLabel(r), _refOf(r), phrase, translation),
      ], e.refs.length),
  ];

  final onVerse = library.isEmpty
      ? const <CommentaryEntry>[]
      : library.forRange(verse.book.id, verse.chapter, first, last);

  // One sentence of each work: the first, in the comments on the verse, that has the phrase as
  // asked or in older wording; failing that, the first that has all its words in another order.
  final sentences = <ExplainSentence>[];
  final silent = <String>[];
  final modules = <String>[];
  for (final e in onVerse) {
    if (e.module == treasuryModuleId || e.module == catenaModuleId) continue;
    if (!modules.contains(e.module)) modules.add(e.module);
  }
  for (final m in modules) {
    ExplainSentence? asWritten;
    ExplainSentence? exact;
    ExplainSentence? words;
    for (final e in onVerse.where((e) => e.module == m)) {
      final ref = Ref(bookById(e.book), e.chapter, e.verseStart, e.verseEnd);
      for (final raw in commentarySentences(e.text)) {
        final s = _answer(raw, verseWords);
        if (s == null) continue;
        final found = _match(m, ref, s, phrase);
        if (found == null) continue;
        if (!found.exact) {
          words ??= found;
        } else if (_sameCapitals(found, phrase)) {
          asWritten = found;
          break;
        } else {
          exact ??= found;
        }
      }
      if (asWritten != null) break;
    }
    final pick = asWritten ?? exact ?? words;
    if (pick == null) {
      silent.add(m);
    } else {
      sentences.add(pick);
    }
  }
  sentences.sort((a, b) => _order(a.module).compareTo(_order(b.module)));
  silent.sort((a, b) => _order(a).compareTo(_order(b)));

  // The Treasury's own references under the phrase.
  final treasuryInstalled = library.modules().any((m) => m.id == treasuryModuleId);
  final fitted = <CardTreasury>[];
  var more = 0;
  final reach = <Ref>{};
  if (treasuryInstalled) {
    final seen = <String>{};
    final all = <(int, TreasuryAnchor)>[];
    for (final e in onVerse.where((e) => e.module == treasuryModuleId)) {
      for (final a in parseTreasury(
        e.text,
        book: bookById(e.book),
        chapter: e.chapter,
        exists: (r) => bible.exists(r, translation: translation),
      )) {
        final refs = [
          for (final r in a.refs)
            if (!(r.book.id == verse.book.id &&
                r.chapter == verse.chapter &&
                (r.verseStart ?? 0) >= first &&
                (r.verseEnd ?? r.verseStart ?? 0) <= last))
              r,
        ];
        reach.addAll(refs);
        final fit = treasuryFit(a.phrase, phrase);
        if (fit == null || !seen.add(a.phrase.toLowerCase())) continue;
        if (refs.isEmpty) continue;
        all.add((fit, TreasuryAnchor(a.phrase, refs)));
      }
    }
    all.sort((a, b) {
      final byFit = a.$1.compareTo(b.$1);
      if (byFit != 0) return byFit;
      // Within a fit, the anchor nearest the phrase in length (a longer anchor when the anchor is
      // inside the phrase, a shorter one when the phrase is inside the anchor), then the longer list.
      final byLength = searchTokens(a.$2.phrase).length.compareTo(searchTokens(b.$2.phrase).length);
      if (byLength != 0) return a.$1 == 2 ? -byLength : byLength;
      return b.$2.refs.length.compareTo(a.$2.refs.length);
    });
    for (final (fit, a) in all.take(treasuryAnchorsShown)) {
      fitted.add(
        CardTreasury(
          a.phrase,
          fit,
          _versesOf(bible, a.refs.take(treasuryRefsShown).toList(), phrase, translation),
          a.refs.length,
        ),
      );
    }
    more = all.length > treasuryAnchorsShown ? all.length - treasuryAnchorsShown : 0;
  }

  // The writers of the Catena Aurea on the verse.
  final writers = <CardWriter>[];
  final catenaEntries = onVerse.where((e) => e.module == catenaModuleId).toList();
  final spoken = <String, CardWriter>{};
  final order = <String>[];
  for (final e in catenaEntries) {
    final ref = Ref(bookById(e.book), e.chapter, e.verseStart, e.verseEnd);
    for (final part in splitCatena(e.text)) {
      final voice = part.voice;
      if (part.kind != CatenaKind.quotation || voice == null) continue;
      if (!order.contains(voice.id)) order.add(voice.id);
      if (spoken[voice.id]?.sentence != null) continue;
      ExplainSentence? pick;
      for (final raw in commentarySentences(part.text)) {
        final s = _answer(raw, verseWords);
        if (s == null) continue;
        final found = _match(catenaModuleId, ref, s, phrase);
        if (found == null || !found.exact) continue;
        if (_sameCapitals(found, phrase)) {
          pick = found;
          break;
        }
        pick ??= found;
      }
      spoken[voice.id] = CardWriter(voice, pick);
    }
  }
  final withSentence = [
    for (final id in order)
      if (spoken[id]!.sentence != null) spoken[id]!,
  ];
  final others = [
    for (final id in order)
      if (spoken[id]!.sentence == null) spoken[id]!,
  ];
  writers
    ..addAll(withSentence)
    ..addAll(others);

  return ExplainCard(
    olderForms: phrase.olderForms,
    topics: topics,
    topicsTotal: shownEntries.length,
    guessed: entries.isEmpty && guess.isNotEmpty,
    sentences: sentences,
    silent: silent,
    hasCommentaries: !library.isEmpty,
    treasury: fitted,
    treasuryInstalled: treasuryInstalled,
    treasuryMore: more,
    writers: writers,
    catena: catenaEntries.isNotEmpty,
    fits: _whereItFits(bible, library, verse, translation, reach.toList(), treasuryInstalled),
  );
}

/// True when the sentence has each stretch of the phrase with the capitals the reader picked it
/// with ("the Word", not "the word"); the first letter's case does not count, since a sentence
/// may open with it.
bool _sameCapitals(ExplainSentence s, ExplainQuery phrase) {
  if (s.older != null) return false;
  String rest(String t) => t.length < 2 ? '' : t.substring(1);
  final found = [
    for (final (a, b) in s.marks) s.text.substring(a, b).replaceAll(RegExp(r'\s+'), ' '),
  ];
  return phrase.phrases.every((p) => found.any((f) => rest(f) == rest(p.trim())));
}

int _order(String module) {
  final i = commentaryModules.indexWhere((m) => m.id == module);
  return i < 0 ? commentaryModules.length : i;
}

/// [sentence] as an [ExplainSentence] when it has the phrase as asked, in older wording, or (not
/// exact) every word of it; null otherwise. The sentence is kept whole, up to
/// [explainCardSentenceChars].
ExplainSentence? _match(String module, Ref comment, String sentence, ExplainQuery phrase) {
  var marks = phrase.exactMarks(sentence);
  var exact = marks.isNotEmpty;
  String? older;
  if (!exact) {
    for (final o in phrase.olderQueries) {
      marks = o.exactMarks(sentence);
      if (marks.isEmpty) continue;
      exact = true;
      older = o.text;
      break;
    }
  }
  if (!exact) {
    if (!phrase.hasAllForms(sentence)) return null;
    marks = phrase.formMarks(sentence);
  }
  final (shown, shownMarks) = fitSentence(sentence, marks, explainCardSentenceChars);
  return ExplainSentence(module, comment, shown, shownMarks, exact: exact, older: older);
}
