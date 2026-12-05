import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Romans (45), John (43) and Jude (65) with a few tagged words, and Genesis (1) with Hebrew.
/// The Received Text alone has a word Jude uses, which the headline text does not count.
BibleDb bookBible() {
  final raw = sqlite3.openInMemory()
    ..execute('''
      CREATE TABLE words(book INTEGER, chapter INTEGER, verse INTEGER, pos INTEGER, original TEXT,
        translit TEXT, gloss TEXT, strongs TEXT, morph TEXT, PRIMARY KEY(book, chapter, verse, pos));
      CREATE TABLE word_editions(book INTEGER, chapter INTEGER, verse INTEGER, pos INTEGER,
        editions TEXT, PRIMARY KEY(book, chapter, verse, pos));
      CREATE TABLE lexicon(key TEXT, base TEXT, lemma TEXT, translit TEXT, pos TEXT, gloss TEXT,
        definition TEXT);
    ''');
  var pos = 0;
  void word(int book, int chapter, int verse, String strongs, {String? editions}) {
    pos++;
    raw.execute("INSERT INTO words VALUES (?, ?, ?, ?, 'x', 'x', 'g', ?, 'm')", [
      book,
      chapter,
      verse,
      pos,
      strongs,
    ]);
    if (editions != null) {
      raw.execute('INSERT INTO word_editions VALUES (?, ?, ?, ?, ?)', [
        book,
        chapter,
        verse,
        pos,
        editions,
      ]);
    }
  }

  // Romans: nomos (G3551) three times, in two verses; the article (G3588) six times; hamartia
  // (G0266) twice; egkentrizo (G1461) once.
  for (final v in [1, 1, 2, 2, 2, 3]) {
    word(45, 3, v, 'G3588');
  }
  word(45, 3, 20, 'G3551');
  word(45, 3, 20, 'G3551');
  word(45, 3, 21, 'G3551');
  word(45, 3, 9, 'G0266');
  word(45, 5, 12, 'G0266');
  word(45, 11, 17, 'G1461');
  // John uses hamartia too and the article; nomos is not in John.
  word(43, 1, 1, 'G3588');
  word(43, 8, 34, 'G0266');
  // Jude: a word only the Received Text prints, and a word every text prints.
  word(65, 1, 1, 'G4999', editions: 'TR+Byz');
  word(65, 1, 2, 'G4999', editions: 'TR+Byz');
  word(65, 1, 3, 'G5000');
  word(65, 1, 4, 'G5000');
  // Romans uses G4999 once, in NA28 too.
  word(45, 9, 1, 'G4999', editions: 'NA28+TR');
  word(45, 9, 2, 'G4999', editions: 'NA28+TR');
  // Genesis: God, said, and a prefixed word filed under the word, not the "and".
  word(1, 1, 1, 'H0430G');
  word(1, 1, 2, 'H0430G');
  word(1, 1, 3, 'H9002 H0559');
  word(1, 1, 4, 'H9002 H0559');
  word(1, 1, 5, 'H9002');
  word(1, 2, 1, 'H0430G');
  word(1, 2, 2, 'H0430G');
  // Used in Genesis and Exodus.
  word(1, 3, 1, 'H0776G');
  word(1, 3, 2, 'H0776G');
  word(2, 1, 1, 'H0776G');
  for (final l in [
    ['G3588', 'G3588', 'ὁ', 'ho', 'G:T', 'the', 'the'],
    ['G3551', 'G3551', 'νόμος', 'nomos', 'G:N-M', 'law', 'law'],
    ['G0266', 'G0266', 'ἁμαρτία', 'hamartia', 'G:N-F', 'sin', 'sin'],
    ['G1461', 'G1461', 'ἐγκεντρίζω', 'egkentrizō', 'G:V', 'to ingraft', 'graft'],
    ['G4999', 'G4999', 'ἄλφα', 'alpha', 'G:N-N', 'alpha', 'a'],
    ['G5000', 'G5000', 'βῆτα', 'beta', 'G:N-N', 'beta', 'b'],
    ['H0430G', 'H0430', 'אֱלֹהִים', 'e.lo.him', 'H:N-M', 'God', 'God'],
    ['H0559', 'H0559', 'אָמַר', 'a.mar', 'H:V', 'to say', 'say'],
    ['H0776G', 'H0776', 'אֶרֶץ', 'e.rets', 'H:N-F', 'land', 'land'],
    ['H9002', 'H9002', 'וְ', 've.', 'H:Conj', 'and', 'and'],
  ]) {
    raw.execute('INSERT INTO lexicon VALUES (?, ?, ?, ?, ?, ?, ?)', l);
  }
  return BibleDb(raw)..buildWordIndex();
}

void main() {
  final db = bookBible();
  final romans = bookById(45);
  String codes(List<BookWord> words) => words.map((w) => w.code).join(' ');

  test('a book lists its most used words, leaving out function words and words used once', () {
    final words = db.bookWords(romans);
    expect(codes(words), 'G3551 G0266 G4999');
    final nomos = words.first;
    expect((nomos.uses, nomos.verses, nomos.total), (3, 2, 3));
    expect(nomos.entry?.gloss, 'law');
    expect(nomos.onlyHere, isTrue);
    final sin = words[1];
    expect((sin.uses, sin.verses, sin.total), (2, 2, 3), reason: 'John uses it once');
    expect(sin.onlyHere, isFalse);
    expect(db.bookWords(romans, limit: 1).single.code, 'G3551');
  });

  test('the counts are the word study\'s own, one source of truth', () {
    for (final w in [...db.bookWords(romans), ...db.bookOnlyWords(romans)]) {
      final here = db.wordBooks(w.code).firstWhere((b) => b.$1.id == romans.id).$2;
      expect(w.uses, here, reason: w.code);
      expect(w.total, db.wordCountsByText(w.code).first.uses, reason: w.code);
    }
  });

  test('words only one book uses are counted in the Nestlé-Aland text', () {
    expect(codes(db.bookOnlyWords(romans)), 'G3551 G4999 G1461');
    // The Received Text's two uses in Jude are not counted, so Romans has the word to itself.
    final alpha = db.bookOnlyWords(romans).firstWhere((w) => w.code == 'G4999');
    expect((alpha.uses, alpha.total), (2, 2));
    expect(codes(db.bookOnlyWords(bookById(65))), 'G5000');
    expect(db.bookWords(bookById(65)).map((w) => w.code), ['G5000']);
    // The article is a function word wherever it is.
    expect(codes(db.bookOnlyWords(bookById(43))), isEmpty);
  });

  test('a Hebrew book files a prefixed word under the word and counts every row', () {
    final genesis = bookById(1);
    expect(codes(db.bookWords(genesis)), 'H0430 H0559 H0776');
    expect(codes(db.bookOnlyWords(genesis)), 'H0430 H0559');
    final land = db.bookWords(genesis).last;
    expect((land.uses, land.total), (2, 3));
    // "and" alone is a particle; no list holds it.
    expect(db.bookWords(genesis).any((w) => w.code == 'H9002'), isFalse);
  });

  test('a book with no tagged words lists nothing', () {
    expect(db.bookWords(bookById(66)), isEmpty);
    expect(db.bookOnlyWords(bookById(66)), isEmpty);
  });
}
