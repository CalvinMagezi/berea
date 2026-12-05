// The rules that make Level 0 listenable: which commentary words may be read out, which pack
// typos are patched at render time, and which words and topics are spotlighted.
import 'package:berea_harness/berea_harness.dart';

import 'checks.dart';

const _polemicWhy = 'polemic against a named group';
const excerptFloor = 25;
const excerptPreferred = 30;
const excerptCap = 80;

/// Commentators reword the King James as they quote it, so its runs are matched shorter.
const kjvGram = 5;

/// A shorter first sentence is a heading word or a gloss left over from the quoted lemma.
const openingFloor = 9;
const _lemmaMaxWords = 14;
const _lemmaShare = 0.7;

typedef Fix = ({String pack, String module, String ref, String before, String after, String note});

/// Exact-string fixes applied to spoken and shown excerpts. The packs are never changed.
const typoFixes = <Fix>[
  (
    pack: 'commentary-clarke',
    module: 'Clarke',
    ref: 'Acts 3:6',
    before: 'that their had nothing to give',
    after: 'that they had nothing to give',
    note: 'Plain typo. biblehub shows the same text, so the fix belongs upstream of the pack.',
  ),
  (
    pack: 'commentary-clarke',
    module: 'Clarke',
    ref: 'Acts 10:34',
    before: 'He does God esteem a Jew',
    after: 'Neither does God esteem a Jew',
    note:
        'GUESS: the next clause begins "nor does he detest", but no print edition was checked. '
        'biblehub shows the same text. Needs a printed copy and an upstream fix.',
  ),
  (
    pack: 'commentary-barnes',
    module: 'Barnes',
    ref: 'Acts 3:12',
    before: 'bestowed this oh us',
    after: 'bestowed this on us',
    note: 'Plain typo, belongs upstream of the pack.',
  ),
  (
    pack: 'commentary-barnes',
    module: 'Barnes',
    ref: 'Acts 17:11',
    before: 'with candour and With prayer',
    after: 'with candour and with prayer',
    note: 'Stray capital, belongs upstream of the pack.',
  ),
];

final _outline = RegExp(r'(?:^|\s)(?:I{2,3}|IV|VI{1,3}|IX|XI{1,2})\.|^[IVX]+\.|\(\d\)');
final _digits = RegExp(r'\d');
final _pointer = RegExp(
  r'\b(?:mentioned|noticed|referred to|spoken of|explained|quoted|stated|remarked|cited|given|as)\s+(?:above|below|before|already)\b'
  r'|\b(?:above|below)[- ](?:mentioned|cited|quoted|named)\b'
  r'|\b(?:the|these) (?:above|foregoing|preceding|following) (?:verses?|passages?|notes?|words?|purposes?|quotations?)\b'
  r'|\b(?:previous|last|next|preceding|following) (?:verse|note|chapter)\b'
  r'|\(\s*[Ss]ee\b|(?:^|[.;:]\s+)See\b|\b[Ss]ee (?:on|also|the notes?|notes?|Clarke|Barnes)\b'
  r'|\b(?:[Cc]omp\.|[Cc]ompare\b|[Cc]f\.|supra\b|infra\b)',
);
final _foreignOrLatin = RegExp(
  r'[Ͱ-Ͽἀ-῿֐-׿]|\bGr\.|\bGreek,|\bHeb\.|\bviz\b|\bi\.\s?e\.|\be\.\s?g\.|\bscil\b|\bLat\.|\bVulg',
);
final _polemic = RegExp(
  r'\bpopish\b|\bpapists?\b|\bpopery\b|\bromish\b|\bthe pope\b|\bheretics?\b|\binfidels?\b'
  r'|\b(?:blind|carnal|perfidious|obstinate|wicked|stubborn|malignant|bigoted) Jews\b'
  r'|\brabbins?\b|\brabbinical\b|\breputed saint\b|\bchurch of rome\b|\bromanists?\b'
  r'|\b(?:socinians?|arminians?|calvinists?|mohammedans?)\b',
  caseSensitive: false,
);
final _etc = RegExp(
  r',?\s*(?:\betc\b\.?|&c\.?)(?=\s*[,;:)"”]|\s*$|\s+[A-Z])|,\s*(?:etc\b\.?|&c\.?)',
);

/// A cited work cut short, which also splits the sentence in the wrong place.
final _cited = RegExp(r'\b(?:vit|lib|cap|sect|ib|ibid|loc|Apol|Hist|Antiq?|Annal)\.');

/// Talk about how a printed translation reads.
final _version = RegExp(
  r'\b(?:authorized|our|common) (?:translation|version)\b',
  caseSensitive: false,
);
final _subjectless = RegExp(
  r'^(?:Felt|Knew|Was|Were|Is|Are|Being|Having|Considered)\b(?![^.?!]*\?)',
);

/// An "etc." that also ends its sentence leaves the full stop behind.
final _etcLast = RegExp(r',?\s*(?:\betc\.|&c\.)(?=\s+[A-Z]|\s*$)');
final _dangling = RegExp(
  r'^(?:This|These|That|Those|Such|It|He|She|They|His|Their|Thus|But|And|Of this|Hence|So|Therefore|Then|For|Here|Now|Or|Nor|Neither|Which|Yet|Also|As|Because|Whose|Who|Whom|Not|Still|Others|Of|To|Both|Even|Rather|However|Moreover|Accordingly|Consequently|Likewise|Again|Indeed)\b',
);
final _ends = RegExp(r'[.?!]["”\x27’)]?$');

/// Why [sentence] may not be read aloud, or null. [quoted] holds BSB 6-grams and KJV 5-grams.
String? problemWith(String sentence, Set<String> quoted) {
  if (_outline.hasMatch(sentence)) return 'outline numbering';
  if (_cited.hasMatch(sentence)) return 'reference or number';
  if (sentence.contains('[') || sentence.contains(']')) return 'bracketed citation';
  if (_digits.hasMatch(sentence) || spokenRef.hasMatch(sentence)) return 'reference or number';
  if (RefParser.matches(sentence).isNotEmpty) return 'reference or number';
  if (_version.hasMatch(sentence)) return 'points at text the listener cannot hear';
  if (_pointer.hasMatch(sentence)) return 'points at text the listener cannot hear';
  if (RegExp(r'\betc\b|&c').hasMatch(sentence)) return 'etc.';
  if (_foreignOrLatin.hasMatch(sentence)) return 'Greek, Hebrew or Latin';
  if (_polemic.hasMatch(sentence)) return _polemicWhy;
  if ([scriptureGram, kjvGram].any((n) => grams(sentence, n).any(quoted.contains))) {
    return 'quotes Scripture';
  }
  if (!RegExp(r'^["“\x27‘(]?[A-Z]').hasMatch(sentence)) return 'fragment';
  if (!_ends.hasMatch(sentence)) return 'fragment';
  return null;
}

/// Why [sentence] may not be the first one read of an excerpt, or null.
String? opensBadly(String sentence) {
  if (_dangling.hasMatch(sentence)) return 'opens mid-thought';
  if (sentence.startsWith('(')) return 'opens in brackets';
  if (_subjectless.hasMatch(sentence)) return 'opens without a subject';
  if (wordsOf(sentence).length < openingFloor) return 'opens on a short fragment';
  return null;
}

/// Whether every quotation opened in [text] is also closed in it.
bool quotesClose(String text) =>
    '"'.allMatches(text).length.isEven &&
    '“'.allMatches(text).length == '”'.allMatches(text).length;

bool _isLemma(String head, String kjv, {required bool dashed}) {
  final words = [for (final w in wordsOf(head)) w.toLowerCase()];
  if (words.isEmpty || words.length > _lemmaMaxWords) return false;
  if (!dashed) return ' $kjv '.contains(' ${words.join(' ')} ');
  final known = kjv.split(' ').toSet();
  return words.where(known.contains).length >= words.length * _lemmaShare;
}

/// [paragraph] without the verse number and the quoted King James words that head it.
/// [kjv] is the KJV text of the verses commented on, as lower-case words.
String stripLemma(String paragraph, String kjv) {
  var s = paragraph.trim().replaceFirst(
    RegExp(r'^(?:Verses?\s+)?\d+(?:\s*[-–,]\s*\d+)?\.\s*|^Verses?\s+\d+(?:\s*[-–]\s*\d+)?\s*'),
    '',
  );
  while (true) {
    final dash = RegExp(r'\s*(?:--|—|\s-\s)\s*').firstMatch(s);
    if (dash != null && _isLemma(s.substring(0, dash.start), kjv, dashed: true)) {
      s = s.substring(dash.end);
      continue;
    }
    final stop = RegExp(r'[.?!;:,]\s+').firstMatch(s);
    final head = stop == null ? s : s.substring(0, stop.start);
    if (stop != null &&
        RegExp(r'[.?!:]').hasMatch(stop[0]!) &&
        _isLemma(head, kjv, dashed: false)) {
      s = s.substring(stop.end);
      continue;
    }
    return s.trim();
  }
}

class Excerpt {
  final String text;
  final int words;
  final double score;
  Excerpt(this.text, this.words, this.score);
}

double _score(String text, int words, int sentences, {required bool atStart}) {
  final all = wordsOf(text);
  final long = all.where((w) => w.length > 8).length / all.length;
  final letters = all.fold(0, (n, w) => n + w.length) / all.length;
  final archaic = all
      .where(
        const {
          'thou',
          'thee',
          'thy',
          'hath',
          'doth',
          'wherein',
          'whereby',
          'wrought',
          'unto',
        }.contains,
      )
      .length;
  final run = words / sentences;
  return 100 -
      long * 120 -
      (letters > 4.4 ? (letters - 4.4) * 20 : 0) -
      (run > 24 ? (run - 24) * 1.5 : 0) -
      (words < excerptPreferred ? 15 : 0) -
      archaic * 6 +
      (atStart ? 8 : 0);
}

/// The best run of consecutive clean sentences in one paragraph, never with a sentence taken out
/// of its middle, and the reasons sentences were refused.
(Excerpt?, Map<String, int>) bestExcerpt(List<String> paragraphs, String kjv, Set<String> quoted) {
  Excerpt? best;
  final refused = <String, int>{};
  for (final p in paragraphs) {
    final sentences = [
      for (final s in stripLemma(
        p,
        kjv,
      ).replaceAll(_etcLast, '.').replaceAll(_etc, '').split(sentenceBreak))
        if (s.trim().isNotEmpty) s.trim(),
    ];
    final problems = [for (final s in sentences) problemWith(s, quoted)];
    for (final why in problems.nonNulls) {
      refused[why] = (refused[why] ?? 0) + 1;
    }
    // A paragraph that attacks a group, or argues from cited works, is about that throughout.
    if (problems.contains(_polemicWhy) || _cited.hasMatch(p)) continue;
    for (var from = 0; from < sentences.length; from++) {
      if (problems[from] != null || opensBadly(sentences[from]) != null) continue;
      var words = 0, to = from;
      while (to < sentences.length && problems[to] == null) {
        final n = wordsOf(sentences[to]).length;
        if (words + n > excerptCap) break;
        words += n;
        to++;
      }
      if (words < excerptFloor || !quotesClose(sentences.sublist(from, to).join(' '))) continue;
      final text = sentences.sublist(from, to).join(' ');
      final score = _score(text, words, to - from, atStart: from == 0);
      if (best == null || score > best.score) best = Excerpt(text, words, score);
    }
  }
  return (best, refused);
}

String _stem(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

/// Whether two words are the same thing: one stem, or the shorter one but its last letter.
bool sameThing(String a, String b) {
  final x = _stem(a), y = _stem(b);
  if (wordStem(x) == wordStem(y)) return true;
  final n = x.length < y.length ? x.length : y.length;
  if (n < 4) return false;
  final need = n == 4 ? 4 : n - 1;
  return x.substring(0, need) == y.substring(0, need);
}

final _leading = RegExp(
  r'^(?:(?:and|but|then|the|a|an|to|am|is|are|was|were|be|will|would|shall|may|can|has|have|had|he|she|they|we|you|I|it|his|her|their|your|our|my|did|do|does|not)\s+)+',
  caseSensitive: false,
);
const _weak = {
  'be',
  'been',
  'being',
  'am',
  'is',
  'are',
  'was',
  'were',
  'have',
  'had',
  'has',
  'do',
  'did',
  'done',
  'make',
  'made',
  'come',
  'came',
  'go',
  'went',
  'say',
  'said',
  'staying',
  'stay',
  'become',
  'became',
  'all',
  'one',
  'thing',
  'things',
  'another',
  'other',
  'also',
  'many',
  'man',
  'men',
  'way',
};

/// The one plain word inside a BSB gloss, or why it makes a weak spotlight.
(String?, String) spotlightGloss(String gloss) {
  final core = gloss
      .replaceAll(RegExp(r'[^\p{L}\x27’\- ]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(_leading, '');
  if (core.isEmpty) return (null, 'no content word');
  if (core.contains(' ')) return (null, 'more than one word');
  if (core[0] != core[0].toLowerCase()) return (null, 'a name');
  if (_weak.contains(core.toLowerCase())) return (null, 'weak word');
  return (core, '');
}
