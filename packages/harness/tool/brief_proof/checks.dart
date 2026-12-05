// Lexical checks on model output. They catch borrowed names, numbers, references, quotations and
// Scripture wording; they cannot tell whether a sentence built from allowed words is true.
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';

const scriptureGram = 6;
const maxJoinWords = 20;
const bannedAuthoredWords = ['mean', 'should', 'must', 'worth', 'key', 'deeper', 'promise'];
final _application = RegExp(
  r'\b(?:today|for us|apply|our lives|your life)\b',
  caseSensitive: false,
);

final _word = RegExp(r"[\p{L}\p{M}]+(?:['’][\p{L}\p{M}]+)*", unicode: true);
final _digits = RegExp(r'\p{Nd}+', unicode: true);
final _quote = RegExp(r'["“”«»‹›‚„`′″]|(?<!\p{L})[‘’\x27]|<<|>>', unicode: true);

/// "chapter 3" and "verse six" are references that RefParser, wanting a book, does not see.
final spokenRef = RegExp(
  r'\b(?:chapters?|verses?)\s+(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|twenty|thirty|forty)\b',
  caseSensitive: false,
);

/// The only capitalised words that may open a sentence without being in the move's data. A wider
/// list let names that are also words (Mark, Ruth, Grace) through.
const _openers = {
  'a',
  'after',
  'all',
  'also',
  'although',
  'an',
  'and',
  'are',
  'as',
  'at',
  'be',
  'because',
  'before',
  'both',
  'but',
  'by',
  'can',
  'consider',
  'do',
  'does',
  'each',
  'even',
  'every',
  'for',
  'from',
  'he',
  'her',
  'here',
  'his',
  'how',
  'if',
  'in',
  'is',
  'it',
  'its',
  'let',
  'look',
  'many',
  'may',
  'next',
  'no',
  'not',
  'now',
  'of',
  'on',
  'only',
  'our',
  'she',
  'since',
  'so',
  'some',
  'such',
  'that',
  'the',
  'their',
  'then',
  'there',
  'therefore',
  'these',
  'they',
  'this',
  'those',
  'though',
  'thus',
  'to',
  'we',
  'what',
  'when',
  'while',
  'who',
  'why',
  'will',
  'with',
  'you',
};
const _shortTranslit = 5;
final _foreign = RegExp(r'[Ͱ-Ͽἀ-῿֐-׿]');
final sentenceBreak = RegExp(
  r'(?<=[.?!])(?<!\b(?:[Cc]omp|[Cc]f|[Vv]er|vv?|[Cc]h|[Cc]hap|St|Gr|Heb|viz|i\.e|e\.g|Mt|Mk|Lk|Jn)\.)\s+(?=[A-Z"“(])',
);
const _numberWords = {
  'one',
  'first',
  'once',
  'twice',
  'thrice',
  'half',
  'dozen',
  'million',
  'hundreds',
  'thousands',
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
  'thirteen',
  'fourteen',
  'fifteen',
  'sixteen',
  'seventeen',
  'eighteen',
  'nineteen',
  'twenty',
  'thirty',
  'forty',
  'fifty',
  'sixty',
  'seventy',
  'eighty',
  'ninety',
  'hundred',
  'thousand',
  'second',
  'third',
  'fourth',
  'fifth',
  'sixth',
  'seventh',
  'eighth',
  'ninth',
  'tenth',
};

List<String> wordsOf(String s) => [for (final m in _word.allMatches(s)) m[0]!];

const _marked = 'āáàâäēéèêëīíìîïōóòôöūúùûüḥḫṭṣśšṯḏḇḡḵṗẓʾʿə';
const _plainLetters = 'aaaaaeeeeeiiiiiooooouuuuuhhtssstdbgkpz   ';

/// [t] lower-cased with its transliteration marks taken off.
String unmarked(String t) =>
    t.toLowerCase().replaceAll(RegExp(r'\p{Mn}', unicode: true), '').split('').map((c) {
      final i = _marked.indexOf(c);
      return i < 0 ? c : _plainLetters[i].trim();
    }).join();

String _fold(String w) => w.toLowerCase().replaceAll('’', "'").replaceAll(RegExp(r"'s$"), '');

Set<String> grams(String text, int n) {
  final w = [for (final t in wordsOf(text)) _fold(t)];
  return {for (var i = 0; i + n <= w.length; i++) w.sublist(i, i + n).join(' ')};
}

class Checker {
  /// Every transliteration in the lexicon, without its marks; short ones that are English words
  /// ("men", "to") are left out.
  final Set<String> translits;

  /// Every run of [scriptureGram] words in the BSB.
  final Set<String> scripture;
  Checker(this.translits, this.scripture);

  static Checker load(Iterable<String> bsbVerses, Iterable<String> lexiconTranslits) {
    final english = {
      for (final w in File('/usr/share/dict/words').readAsLinesSync())
        if (w.isNotEmpty && w[0] == w[0].toLowerCase()) w,
    };
    return Checker(
      {
        for (final t in lexiconTranslits.map(unmarked))
          if (t.length >= _shortTranslit || !english.contains(t)) t,
      },
      {for (final v in bsbVerses) ...grams(v, scriptureGram)},
    );
  }

  /// Names, numbers and original-language words in [output] that [source] does not hold.
  List<String> unsupported(String output, String source) {
    final known = {for (final w in wordsOf(source)) _fold(w)};
    final numbers = {for (final m in _digits.allMatches(source)) m[0]!};
    final out = <String>[
      for (final m in _digits.allMatches(output))
        if (!numbers.contains(m[0])) 'number ${m[0]}',
    ];
    for (final sentence in output.split(sentenceBreak)) {
      final words = wordsOf(sentence);
      for (var i = 0; i < words.length; i++) {
        final w = words[i], low = _fold(w);
        if (known.contains(low)) continue;
        final capital = w[0] != w[0].toLowerCase() && w != 'I' && !w.startsWith("I'");
        if (_numberWords.contains(low)) {
          out.add('number $w');
        } else if (_foreign.hasMatch(w) || translits.contains(unmarked(low))) {
          out.add('original-language word $w');
        } else if (capital && !(i == 0 && _openers.contains(low))) {
          out.add('name $w');
        }
      }
    }
    return out;
  }

  /// Why [output] may not be spoken, empty when it may. [source] is all the data it may draw on.
  Map<String, List<String>> check(String output, String source, {bool allowSourceWording = false}) {
    final borrowed = grams(output, scriptureGram).intersection(scripture);
    if (allowSourceWording) borrowed.removeAll(grams(source, scriptureGram));
    final refs = [
      for (final m in RefParser.matches(output)) m.ref.label,
      for (final m in spokenRef.allMatches(output)) m[0]!,
    ];
    return {
      if (_quote.hasMatch(output)) 'quotation': [_quote.firstMatch(output)![0]!],
      if (refs.isNotEmpty) 'reference': refs,
      if (borrowed.isNotEmpty) 'scripture wording': borrowed.take(2).toList(),
      if (unsupported(output, source) case final u when u.isNotEmpty) 'unsupported': u,
    };
  }
}

/// Banned words and em-dashes in the hand-written lines.
List<String> authoredProblems(Iterable<String> lines) => [
  for (final line in lines) ...[
    for (final w in bannedAuthoredWords)
      if (RegExp('\\b$w(?:s|ing|t|ed)?\\b', caseSensitive: false).hasMatch(line)) '"$w" in: $line',
    if (line.contains('—')) 'em-dash in: $line',
    if (line.startsWith('Let us')) '"Let us" opens: $line',
    if (_application.hasMatch(line)) 'application in: $line',
  ],
];
