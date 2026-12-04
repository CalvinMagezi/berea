import 'package:berea_harness/berea_harness.dart';
import 'package:test/test.dart';

/// What [links] mark in [text], as "printed text -> passage".
List<String> marked(String text, List<ScriptureLink> links) => [
  for (final l in links) '${text.substring(l.start, l.end)} -> ${l.ref}',
];

void main() {
  group('scriptureLinks', () {
    test('a reference is linked on exactly the characters the commentary prints', () {
      const text = 'God loved the world (Joh 3:16-18); see also Ro 5:8.';
      expect(marked(text, scriptureLinks(text)), [
        'Joh 3:16-18 -> John 3:16-18',
        'Ro 5:8 -> Romans 5:8',
      ]);
    });

    test('a run of verses after the first links each verse of that chapter', () {
      const text = '1Jo 4:9,10,19; Ro 5:8, 10-12.';
      expect(marked(text, scriptureLinks(text)), [
        '1Jo 4:9 -> 1 John 4:9',
        '10 -> 1 John 4:10',
        '19 -> 1 John 4:19',
        'Ro 5:8 -> Romans 5:8',
        '10-12 -> Romans 5:10-12',
      ]);
    });

    test('a number after a comma that begins another name or a word is not a verse', () {
      const text = 'Ge 1:1, 2 Kings 3:4 and Mt 5:3, 4 men and Mt 6:1, 2000 years';
      expect(marked(text, scriptureLinks(text)), [
        'Ge 1:1 -> Genesis 1:1',
        '2 Kings 3:4 -> 2 Kings 3:4',
        'Mt 5:3 -> Matthew 5:3',
        'Mt 6:1 -> Matthew 6:1',
      ]);
    });

    test('the short names the CrossWire commentaries print are read', () {
      const text = 'Lu 2:14; De 5:6; Is 53:5; He 1:3; Ha 2:4';
      expect(
        [for (final l in scriptureLinks(text)) l.ref.book.name],
        ['Luke', 'Deuteronomy', 'Isaiah', 'Hebrews', 'Habakkuk'],
      );
    });

    test('a book of one chapter may give its verse alone', () {
      const text = 'compare Jude 14; Ob 10-12; 2Jo 5, 8; Phm 16 and 3Jo 11.';
      expect(marked(text, scriptureLinks(text)), [
        'Jude 14 -> Jude 1:14',
        'Ob 10-12 -> Obadiah 1:10-12',
        '2Jo 5 -> 2 John 1:5',
        '8 -> 2 John 1:8',
        'Phm 16 -> Philemon 1:16',
        '3Jo 11 -> 3 John 1:11',
      ]);
    });

    test('what cannot be read without a guess stays plain', () {
      for (final text in [
        'Psalm 18 is a song.', // a chapter with no verse
        'see Mt 6 and Lu 11', // chapters only
        'Luke 23. 41', // a full stop for the colon
        'mark 3:2 in a sentence', // a name in lower case
        'the sixth of Dan 62,700 men', // a number that is not a verse
        'Joshua\n13:4', // a name and number on different lines
        'Ro 5:8:3', // more colons than a reference has
        'Gen 1:', // no verse
        '15; 8:32', // numbers with no book
        'Genesis 0:1 and Genesis 1:0', // there is no chapter or verse 0
        'Ro 5:10-8', // a run that goes backwards
      ]) {
        expect(scriptureLinks(text), isEmpty, reason: text);
      }
    });

    test('a passage the Bible does not have is not linked, nor the verses after it', () {
      bool exists(Ref r) => r.chapter <= 3 && (r.verseEnd ?? r.verseStart!) <= 31;
      const text = 'Ge 1:1; Ge 40:1; Ge 3:24,40; Ge 2:20-99; Ge 2:5, 7';
      expect(marked(text, scriptureLinks(text, exists: exists)), [
        'Ge 1:1 -> Genesis 1:1',
        'Ge 3:24 -> Genesis 3:24',
        'Ge 2:5 -> Genesis 2:5',
        '7 -> Genesis 2:7',
      ]);
    });

    test('a single verse is a single verse, and a run keeps both ends', () {
      final links = scriptureLinks('Ro 5:8 and Ro 5:8-9 and Ro 5:8-8');
      expect(links[0].ref, Ref(bookFor('Romans')!, 5, 8));
      expect(links[1].ref, Ref(bookFor('Romans')!, 5, 8, 9));
      expect(links[2].ref, Ref(bookFor('Romans')!, 5, 8));
    });
  });

  group('referenceListLinks', () {
    final john = bookFor('John')!;
    List<String> read(String text) =>
        marked(text, commentaryLinks(text, module: treasuryModuleId, book: john, chapter: 3));

    test("a chapter and verse with no book takes the book before it, or the comment's own", () {
      expect(read('1:14,18; Ge 22:12; Ro 5:10; 8:32'), [
        '1:14 -> John 1:14',
        '18 -> John 1:18',
        'Ge 22:12 -> Genesis 22:12',
        'Ro 5:10 -> Romans 5:10',
        '8:32 -> Romans 8:32',
      ]);
    });

    test("a first item that is only a verse is a verse of the comment's chapter", () {
      expect(read('15,16; Mt 9:13'), [
        '15 -> John 3:15',
        '16 -> John 3:16',
        'Mt 9:13 -> Matthew 9:13',
      ]);
    });

    test('a bare verse after the first item, and any line with other words, is left whole', () {
      // The references that name their book still link; the bare ones do not.
      expect(read('Ge 1:1; 5; 4:2'), ['Ge 1:1 -> Genesis 1:1']);
      expect(read('and Ro 5:10; 8:32'), ['Ro 5:10 -> Romans 5:10']);
      expect(read('Xx 5:10; 8:32'), isEmpty);
      expect(read('46; *marg:'), isEmpty);
    });

    test('the lists apply only to the Treasury', () {
      final text = '1:14,18; Ge 22:12';
      expect(marked(text, commentaryLinks(text, module: 'JFB', book: john, chapter: 3)), [
        'Ge 22:12 -> Genesis 22:12',
      ]);
    });

    test('each list on its own line gets its own book, and links sit on the right characters', () {
      const text = 'gave.\n1:14,18; Ge 22:12\nthat whosoever.\n15; Mt 9:13';
      final links = commentaryLinks(text, module: treasuryModuleId, book: john, chapter: 3);
      expect(marked(text, links), [
        '1:14 -> John 1:14',
        '18 -> John 1:18',
        'Ge 22:12 -> Genesis 22:12',
        '15 -> John 3:15',
        'Mt 9:13 -> Matthew 9:13',
      ]);
    });
  });
}
