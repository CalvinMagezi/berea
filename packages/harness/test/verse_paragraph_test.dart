import 'package:berea_harness/berea_harness.dart';
import 'package:test/test.dart';

void main() {
  const clarke =
      'Preface to the chapter.\nVerse 1\nThe first verse.\nVerse 2\nThe second.\nVerses 3-5\nA run.\nVerse 4\nJust four.';

  test('finds the paragraph that opens with the verse', () {
    expect(paragraphNamingVerse(clarke, 1, 2), const VersePosition(3, 9, 2));
    expect(paragraphNamingVerse(clarke, 1, 1), const VersePosition(1, 9, 1));
  });

  test('a run of verses covers each verse in it, and the narrowest paragraph wins', () {
    expect(paragraphNamingVerse(clarke, 1, 3)?.index, 5);
    expect(paragraphNamingVerse(clarke, 1, 5)?.index, 5);
    expect(paragraphNamingVerse(clarke, 1, 4)?.index, 7);
  });

  test('a verse that no paragraph opens with is null, not a guess', () {
    expect(paragraphNamingVerse(clarke, 1, 9), isNull);
    expect(paragraphNamingVerse('A long comment with no verse headings.', 1, 3), isNull);
    expect(paragraphNamingVerse('', 1, 3), isNull);
  });

  test('a mention inside a paragraph does not count', () {
    expect(paragraphNamingVerse('Intro.\nAs verse 3 says, the Lord is near.', 1, 3), isNull);
    expect(paragraphNamingVerse('Intro.\nSee also Verse 3 above.', 1, 3), isNull);
  });

  test('the forms the commentaries use', () {
    for (final heading in [
      'Ver. 5.',
      'Ver 5',
      'Vers. 5',
      'v. 5',
      'V. 5',
      'verse 5',
      'Verse 5a',
      'Vv. 4-6',
      'Verses 4–6',
    ]) {
      expect(paragraphNamingVerse('Intro.\n$heading The text.', 1, 5)?.index, 1, reason: heading);
    }
  });

  test('a chapter and verse heading counts only for the chapter the comment is on', () {
    const text = 'Intro.\nIsa 1:5 Why will ye be stricken?\nIsa 2:5 Come ye.';
    expect(paragraphNamingVerse(text, 1, 5)?.index, 1);
    expect(paragraphNamingVerse(text, 2, 5)?.index, 2);
    expect(paragraphNamingVerse(text, 3, 5), isNull);
    expect(paragraphNamingVerse('Intro.\n1 Cor 13:4-7 Love is patient.', 13, 6)?.index, 1);
    expect(paragraphNamingVerse('Intro.\nMatt. 5:3 Blessed.', 5, 3)?.index, 1);
  });

  test('a word that begins like a verse mark but is not one', () {
    expect(paragraphNamingVerse('Intro.\nVery 5 men came.', 1, 5), isNull);
    expect(paragraphNamingVerse('Intro.\nVerse 3:5 elsewhere.', 3, 5), isNull);
  });

  test('the position reads as a place and nothing else', () {
    expect(const VersePosition(3, 11, 5).label, 'Paragraph 4 of 11 names verse 5');
  });

  test('blank lines are not paragraphs', () {
    expect(commentaryParagraphs('One.\n\n  \nTwo.'), ['One.', 'Two.']);
    expect(paragraphNamingVerse('One.\n\nVerse 2. Two.', 1, 2), const VersePosition(1, 2, 2));
  });
}
