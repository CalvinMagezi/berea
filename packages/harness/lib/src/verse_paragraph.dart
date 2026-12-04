/// Where in a comment a verse is named: the paragraph, counted from 0, and how many there are.
class VersePosition {
  final int index;
  final int count;
  final int verse;
  const VersePosition(this.index, this.count, this.verse);

  /// "Paragraph 4 of 11 names verse 5": a position and nothing more.
  String get label => 'Paragraph ${index + 1} of $count names verse $verse';

  @override
  bool operator ==(Object other) =>
      other is VersePosition &&
      other.index == index &&
      other.count == count &&
      other.verse == verse;

  @override
  int get hashCode => Object.hash(index, count, verse);

  @override
  String toString() => 'VersePosition($index of $count, verse $verse)';
}

/// "Verse 5", "Verses 5-7", "Ver. 5." or "v. 5" at the start of a paragraph.
final _verseWord = RegExp(
  r'^(?:verses?|vers?\.?|vv?\.)\s*(\d+)[a-z]?(?:\s*[-–—]\s*(\d+)[a-z]?)?(?![\d:])',
  caseSensitive: false,
);

/// "Isa 1:5", "1 Cor 13:4-7" or "Matt. 5:3" at the start of a paragraph, as Clarke and Barnes head
/// their notes.
final _chapterVerse = RegExp(
  r'^(?![Vv]ers?e?s?\b)(?:[1-3]\s?)?[A-Z][a-z]{1,9}\.?\s+(\d+):(\d+)[a-z]?(?:\s*[-–—]\s*(?:(\d+):)?(\d+)[a-z]?)?',
);

/// The paragraph of [text] that opens by naming [verse] of [chapter], or null when none does.
///
/// Only a paragraph that starts with the verse's number counts ("Verse 5", "Ver. 5", "v. 5", or
/// "Isa 1:5" with the chapter the comment is on), so a mention in the middle of a sentence never
/// moves the reader. Where several paragraphs name the verse, the narrowest one wins ("Verse 5"
/// over "Verses 1-8"), and the first of equals. Comments are plain text with one paragraph a
/// line, as [commentaryPlainText] leaves them.
VersePosition? paragraphNamingVerse(String text, int chapter, int verse) {
  final paragraphs = commentaryParagraphs(text);
  int? best;
  var bestSpan = 0;
  for (var i = 0; i < paragraphs.length; i++) {
    final range = _namedRange(paragraphs[i], chapter);
    if (range == null || verse < range.$1 || verse > range.$2) continue;
    final span = range.$2 - range.$1;
    if (best == null || span < bestSpan) {
      best = i;
      bestSpan = span;
    }
  }
  return best == null ? null : VersePosition(best, paragraphs.length, verse);
}

/// The lines of a comment that have words in them.
List<String> commentaryParagraphs(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line,
];

(int, int)? _namedRange(String paragraph, int chapter) {
  final trimmed = paragraph.trimLeft();
  final word = _verseWord.firstMatch(trimmed);
  if (word != null) {
    final from = int.parse(word[1]!);
    final to = word[2] == null ? from : int.parse(word[2]!);
    return to >= from ? (from, to) : null;
  }
  final ref = _chapterVerse.firstMatch(trimmed);
  if (ref != null && int.parse(ref[1]!) == chapter) {
    final from = int.parse(ref[2]!);
    final endChapter = ref[3] == null ? chapter : int.parse(ref[3]!);
    final to = ref[4] == null || endChapter != chapter ? from : int.parse(ref[4]!);
    return to >= from ? (from, to) : null;
  }
  return null;
}
