import 'package:berea_harness/berea_harness.dart';
import 'package:test/test.dart';

CommentaryEntry section(int book, int chapter, int start, int end, String text) =>
    CommentaryEntry('Catena', book, chapter, start, end, text);

void main() {
  test('each writer is counted in each section that holds a passage of theirs', () {
    final writers = catenaWritersFrom([
      section(
        43,
        1,
        1,
        1,
        'Ver. 1. In the beginning was the Word.\n'
        'Chrys.: He says this first.\nAug.: And this second.\n'
        'Chrys., Hom. ii: A third thing, in a second paragraph.\nIt runs on.',
      ),
      section(40, 5, 3, 12, 'Ver. 3. Blessed.\nAug.: One.\nGloss. Ord.: Not a Father.'),
      section(40, 5, 13, 13, 'Chrys.: One more.\nPseudo-Chrys.: Another hand.'),
    ]);
    final byId = {for (final w in writers) w.voice.id: w};
    expect(byId['chrysostom']!.passages, 3);
    expect(
      [for (final c in byId['chrysostom']!.citations) (c.ref.label, c.passages)],
      [('Matthew 5:13', 1), ('John 1:1', 2)],
    );
    expect(
      [for (final c in byId['augustine']!.citations) c.ref.label],
      ['Matthew 5:3-12', 'John 1:1'],
    );
    // A writer the Catena marks "Pseudo-" is not the writer it is named after.
    expect(byId['pseudo-chrysostom']!.passages, 1);
  });

  test('writers come most quoted first, then by name; the Gloss is a source of its own', () {
    final writers = catenaWritersFrom([
      section(40, 1, 1, 1, 'Jerome: a.\nAug.: b.\nAug.: c.\nOrigen: d.\nChrys.: e.'),
    ]);
    expect(
      [for (final w in writers) w.voice.name],
      ['Augustine', 'Jerome', 'John Chrysostom', 'Origen'],
    );
  });

  test('a label the Catena does not list, links, leads and introductions count for no one', () {
    final writers = catenaWritersFrom([
      section(40, 1, 1, 1, 'Ver. 1. Text.\nNobody Known: stays with nothing.\nIt goes on: Aug.: x'),
      CommentaryEntry('Catena', 40, 0, 0, 0, 'Chrys.: an introduction'),
      CommentaryEntry('Catena', 40, 1, 0, 0, 'Chrys.: a chapter outline'),
    ]);
    expect(writers, isEmpty);
  });

  test('sections are listed in Bible order whatever order they were read in', () {
    final writers = catenaWritersFrom([
      section(43, 1, 1, 1, 'Aug.: a'),
      section(40, 2, 1, 1, 'Aug.: b'),
      section(40, 1, 2, 2, 'Aug.: c'),
      section(40, 1, 1, 1, 'Aug.: d'),
    ]);
    expect(
      [for (final c in writers.single.citations) c.ref.label],
      ['Matthew 1:1', 'Matthew 1:2', 'Matthew 2:1', 'John 1:1'],
    );
  });
}
