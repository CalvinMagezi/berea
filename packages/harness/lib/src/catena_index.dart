import 'books.dart';
import 'catena.dart';
import 'commentary.dart';
import 'ref_parser.dart';

/// The module id of Aquinas's Catena Aurea, whose comments are split by the writer quoted.
const catenaModuleId = 'Catena';

/// A section of the Catena Aurea, which prints Aquinas's passages on one Gospel verse or run of
/// verses, and how many of those passages a writer has there.
class CatenaCitation {
  final int book;
  final int chapter;
  final int verseStart;
  final int verseEnd;
  final int passages;
  const CatenaCitation(this.book, this.chapter, this.verseStart, this.verseEnd, this.passages);

  /// The Gospel verses the section is printed on.
  Ref get ref => Ref(bookById(book), chapter, verseStart, verseEnd == verseStart ? null : verseEnd);
}

/// One writer the Catena quotes, with every section of the Catena that holds a passage of theirs.
class CatenaWriter {
  final CatenaVoice voice;

  /// Passages of this writer across the Catena: the quotations that open with the writer's name.
  final int passages;

  /// The sections that hold them, in Bible order.
  final List<CatenaCitation> citations;
  const CatenaWriter(this.voice, this.passages, this.citations);
}

/// Where each writer is quoted in the Catena Aurea, counted from [entries] by the same split the
/// Catena sheet shows ([splitCatena]): a passage is a writer's when it opens with that writer's name
/// and a colon. Nothing is read into a passage: a writer the Catena's list of authors does not give
/// is not counted, and "Pseudo-" writers are counted apart from the writers they are named after.
///
/// Most-quoted writers first, then by name; each writer's sections in Bible order.
List<CatenaWriter> catenaWritersFrom(Iterable<CommentaryEntry> entries) {
  final sections =
      [
        for (final e in entries)
          if (!e.isIntroduction) e,
      ]..sort((a, b) {
        final byBook = a.book.compareTo(b.book);
        if (byBook != 0) return byBook;
        final byChapter = a.chapter.compareTo(b.chapter);
        return byChapter != 0 ? byChapter : a.verseStart.compareTo(b.verseStart);
      });
  final voices = <String, CatenaVoice>{};
  final cited = <String, List<CatenaCitation>>{};
  for (final e in sections) {
    final counts = <String, int>{};
    for (final part in splitCatena(e.text)) {
      final voice = part.voice;
      if (part.kind != CatenaKind.quotation || voice == null) continue;
      voices[voice.id] = voice;
      counts[voice.id] = (counts[voice.id] ?? 0) + 1;
    }
    for (final MapEntry(key: id, value: n) in counts.entries) {
      (cited[id] ??= []).add(CatenaCitation(e.book, e.chapter, e.verseStart, e.verseEnd, n));
    }
  }
  final writers =
      [
        for (final MapEntry(key: id, value: list) in cited.entries)
          CatenaWriter(voices[id]!, list.fold(0, (n, c) => n + c.passages), list),
      ]..sort((a, b) {
        final byCount = b.passages.compareTo(a.passages);
        return byCount != 0 ? byCount : a.voice.name.compareTo(b.voice.name);
      });
  return writers;
}
