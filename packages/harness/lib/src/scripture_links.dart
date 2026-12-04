import 'books.dart';
import 'ref_parser.dart';

/// A Scripture reference printed in a comment: where it sits in the text, and the passage it names.
class ScriptureLink {
  /// The characters of the text that carry the reference, as the commentary prints them.
  final int start;
  final int end;
  final Ref ref;
  const ScriptureLink(this.start, this.end, this.ref);

  @override
  bool operator ==(Object other) =>
      other is ScriptureLink && other.start == start && other.end == end && other.ref == ref;

  @override
  int get hashCode => Object.hash(start, end, ref);

  @override
  String toString() => 'ScriptureLink($start-$end, $ref)';
}

/// The short names the CrossWire commentaries print that the reference parser, which reads what a
/// person types, does not take: "Lu 2:14", "De 5:6", "Is 53:5". Each is only ever the book named
/// (every chapter number the three commentaries print after "Ha" is 3 or less, which is Habakkuk).
final _printedNames = {
  for (final (name, id) in const [
    ('lu', 42),
    ('de', 5),
    ('is', 23),
    ('jr', 24),
    ('am', 30),
    ('he', 58),
    ('joe', 29),
    ('ep', 49),
    ('es', 17),
    ('so', 22),
    ('ha', 35),
  ])
    name: bookById(id),
};

Book? _bookOf(String name) => bookFor(name) ?? _printedNames[normalizeBookKey(name)];

/// A book name, then a chapter, then optionally a colon and a verse and a run to a later verse.
/// A space may separate the name from the number, a line break may not.
final _reference = RegExp(
  '(?<![\\p{L}\\p{N}])(${RefParser.bookPattern}|${_printedNames.keys.join('|')})\\.?[ \\u00a0]?(\\d{1,3})'
  '(?::(\\d{1,3}))?(?:[ ]?[-\\u2013][ ]?(\\d{1,3}))?(?![\\d:])',
  caseSensitive: false,
  unicode: true,
);

/// More verses of the same chapter after a reference: "4:9,10,19" or "5:8, 10-12".
final _moreVerses = RegExp(
  r',[ ]?(\d{1,3})(?:[ ]?[-–][ ]?(\d{1,3}))?(?![\d:]|[  ]?\p{L})',
  unicode: true,
);

final _startsWithName = RegExp(r'^[\p{Lu}\d]', unicode: true);

/// Books of one chapter, where a number alone ("Jude 14") names a verse.
final _oneChapter = {
  for (final n in ['Obadiah', 'Philemon', '2 John', '3 John', 'Jude']) bookFor(n)!.id,
};

/// The Scripture references a comment prints, in the order it prints them, each with its place in
/// [text] so the text itself is shown as written.
///
/// A reference is linked only when it can be read with no guess: a book name the Bible knows, in
/// capitals as a name is written ("Ro", "1Co", "Isa", never "mark 3:2" in a sentence), on the same
/// line as its chapter and verse written with a colon ("Ro 5:8", "Joh 3:16-18"). A run of
/// verses after the first ("4:9,10,19") links each verse of that chapter. A book of one chapter may
/// give its verse alone ("Jude 14"). Everything else stays plain text: a chapter without a verse,
/// a number with no book ("15", "8:32") and a form like "Luke 23. 41".
///
/// [exists], when given, must say that the passage is in the Bible, so "Dan 62" in a census table
/// and "Ps 151:1" link to nothing.
List<ScriptureLink> scriptureLinks(String text, {bool Function(Ref)? exists}) {
  final out = <ScriptureLink>[];
  for (final m in _reference.allMatches(text)) {
    final whole = text.substring(m.start, m.end);
    if (whole.contains('\n') || !_startsWithName.hasMatch(whole)) continue;
    final book = _bookOf(m[1]!);
    if (book == null) continue;
    final colon = m[3] != null;
    if (!colon && !_oneChapter.contains(book.id)) continue;
    final chapter = colon ? int.parse(m[2]!) : 1;
    final first = int.parse(colon ? m[3]! : m[2]!);
    final last = m[4] == null ? first : int.parse(m[4]!);
    if (!_add(out, m.start, m.end, Ref(book, chapter, first, last), exists)) continue;
    // Verses after the first, each its own link on its own digits.
    var end = m.end;
    for (
      var more = _moreVerses.matchAsPrefix(text, end);
      more != null;
      more = _moreVerses.matchAsPrefix(text, end)
    ) {
      final from = int.parse(more[1]!);
      final to = more[2] == null ? from : int.parse(more[2]!);
      final start = more.start + more[0]!.indexOf(more[1]!);
      _add(out, start, more.end, Ref(book, chapter, from, to), exists);
      end = more.end;
    }
  }
  return out;
}

/// Adds the link when the passage is a real, forward-running one; returns whether it did.
bool _add(List<ScriptureLink> out, int start, int end, Ref ref, bool Function(Ref)? exists) {
  final from = ref.verseStart!;
  final to = ref.verseEnd!;
  if (ref.chapter < 1 || from < 1 || to < from) return false;
  if (exists != null && !exists(ref)) return false;
  out.add(ScriptureLink(start, end, from == to ? Ref(ref.book, ref.chapter, from) : ref));
  return true;
}

/// The Treasury of Scripture Knowledge, whose comments are lists of references.
const treasuryModuleId = 'TSK';

const _verseRun = r'\d{1,3}(?:[ ]?[-–][ ]?\d{1,3})?(?:,[ ]?\d{1,3}(?:[ ]?[-–][ ]?\d{1,3})?)*';
final _listItem = RegExp('^(?:([1-3]?[A-Za-z]{1,5})[ ])?(?:(\\d{1,3}):)?($_verseRun)\$');
final _verseInRun = RegExp(r'(\d{1,3})(?:[ ]?[-–][ ]?(\d{1,3}))?');

/// The references in a list the Treasury prints that name no book, which [scriptureLinks] leaves
/// plain; each is read by the Treasury's own convention and by nothing else.
///
/// The Treasury prints a list of references under each phrase of a verse, on a line of its own,
/// separated by semicolons: "Ro 5:8; 8:32" is Romans 5:8 and Romans 8:32, and "1:14,18; Ge 22:12" on
/// a comment on John opens with John 1:14 and 1:18. So on a line that is nothing but such a list, a
/// chapter and verse with no book takes the book of the item before it, or [book] when it is the
/// first, and a first item that is only a verse ("15; Mt 9:13") is a verse of [chapter]. A line with
/// anything else on it, with a bare number after its first item, or with a name the Bible does not
/// know is left whole.
List<ScriptureLink> referenceListLinks(
  String text, {
  required Book book,
  required int chapter,
  bool Function(Ref)? exists,
}) {
  final out = <ScriptureLink>[];
  var lineStart = 0;
  for (final line in text.split('\n')) {
    final at = lineStart;
    lineStart += line.length + 1;
    var offset = 0;
    var current = book;
    var first = true;
    final found = <ScriptureLink>[];
    var ok = true;
    for (final piece in line.split(';')) {
      final lead = piece.length - piece.trimLeft().length;
      final start = at + offset + lead;
      offset += piece.length + 1;
      final trimmed = piece.trim();
      final item = _listItem.firstMatch(trimmed);
      if (item == null) {
        ok = false;
        break;
      }
      final named = item[1] == null ? null : _bookOf(item[1]!);
      if (item[1] != null && named == null) {
        ok = false;
        break;
      }
      if (named != null) current = named;
      final itemChapter = item[2] == null ? null : int.parse(item[2]!);
      final headOfList = first;
      first = false;
      // An item that names its book is linked by scriptureLinks; a bare verse is a verse of this
      // comment's chapter, and only at the head of the list.
      if (named != null) continue;
      if (itemChapter == null && !headOfList) {
        ok = false;
        break;
      }
      final run = item[3]!;
      final runStart = start + trimmed.length - run.length;
      for (final v in _verseInRun.allMatches(run)) {
        final from = int.parse(v[1]!);
        final to = v[2] == null ? from : int.parse(v[2]!);
        final ref = Ref(current, itemChapter ?? chapter, from, to);
        if (to < from || from < 1 || ref.chapter < 1) continue;
        if (exists != null && !exists(ref)) continue;
        // The first verse of a "chapter:verse" item is linked with its chapter, as it is printed.
        found.add(
          ScriptureLink(
            v.start == 0 ? start : runStart + v.start,
            runStart + v.end,
            from == to ? Ref(current, ref.chapter, from) : ref,
          ),
        );
      }
    }
    if (ok) out.addAll(found);
  }
  return out;
}

/// Every link in a comment of [module] on [book] [chapter]: the references it names in full, and,
/// in the Treasury, the ones its lists leave without a book.
List<ScriptureLink> commentaryLinks(
  String text, {
  required String module,
  required Book book,
  required int chapter,
  bool Function(Ref)? exists,
}) {
  final links = scriptureLinks(text, exists: exists);
  if (module != treasuryModuleId || chapter < 1) return links;
  return [...links, ...referenceListLinks(text, book: book, chapter: chapter, exists: exists)]
    ..sort((a, b) => a.start.compareTo(b.start));
}
