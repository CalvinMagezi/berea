import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/bible.dart';

const _john = 43;
const _genesis = 1;

// The Treasury of Scripture Knowledge's comment on John 1:1, as the published pack prints it.
const _tskJohn11 = '''
1 The divinity, humanity, office, and incarnation of Jesus Christ.
15 The testimony of John.
39 The calling of Andrew, Peter, etc.
the beginning.
2; Ge 1:1; Pr 8:22-31; Eph 3:9; Col 1:17; Heb 1:10; 7:3; 13:8
Re 1:2,8,11; 2:8; 21:6; 22:13
the Word.
14; 1Jo 1:1,2; 5:7; Re 19:13
with.
18; 16:28; 17:5; Pr 8:22-30; 1Jo 1:2
the Word was.
10:30-33; 20:28; Ps 45:6; Isa 7:14; 9:6; 40:9-11; Mt 1:23; Ro 9:5
Php 2:6; 1Ti 3:16; Tit 2:13; Heb 1:8-13; 2Pe 1:1; *Gr:
1Jo 5:7,20''';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('berea_card'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('older English', () {
    test('your is also looked for as thy and thine, and nothing else changes', () {
      expect(ExplainQuery('your only son').olderForms, ['thy only son', 'thine only son']);
      expect(ExplainQuery('the Word').olderForms, isEmpty);
    });

    test('you has three older forms, and fewer swapped words come first', () {
      final forms = ExplainQuery('you and your son').olderForms;
      expect(forms.take(5), [
        'you and thy son',
        'you and thine son',
        'thou and your son',
        'thee and your son',
        'ye and your son',
      ]);
      expect(forms.length, olderFormsLimit);
    });

    test('several stretches are swapped one at a time and stay apart', () {
      expect(ExplainQuery('your son $explainGap Isaac').olderForms, [
        'thy son $explainGap isaac',
        'thine son $explainGap isaac',
      ]);
    });

    test('a plain word that is only older English has no forms', () {
      expect(ExplainQuery('you').olderForms, isEmpty, reason: 'too plain to look for');
    });
  });

  group('Treasury parser', () {
    final john = bookById(_john);

    test('reads each phrase with the references printed under it, and drops headings', () {
      final anchors = parseTreasury(_tskJohn11, book: john, chapter: 1);
      expect(
        [for (final a in anchors) a.phrase],
        ['the beginning', 'the Word', 'with', 'the Word was'],
      );
      expect(
        [for (final r in anchors[1].refs) r.label],
        ['John 1:14', '1 John 1:1', '1 John 1:2', '1 John 5:7', 'Revelation 19:13'],
      );
    });

    test('a bare number is the same chapter, a bare chapter and verse is the book before', () {
      final the = parseTreasury(_tskJohn11, book: john, chapter: 1)[0];
      expect(the.refs.first.label, 'John 1:2');
      expect([for (final r in the.refs) r.label], contains('Hebrews 7:3'));
      expect([for (final r in the.refs) r.label], contains('Revelation 2:8'));
    });

    test('the lines after a phrase all belong to it, and a footnote mark is left out', () {
      final was = parseTreasury(_tskJohn11, book: john, chapter: 1).last;
      expect(was.phrase, 'the Word was');
      expect([
        for (final r in was.refs) r.label,
      ], containsAll(['John 10:30-33', 'Philippians 2:6']));
      expect([for (final r in was.refs) r.label], contains('1 John 5:20'));
      expect(was.refs.map((r) => r.label).toSet().length, was.refs.length, reason: 'each once');
    });

    test('a reference that is not in the Bible is left out', () {
      final anchors = parseTreasury(
        'Take.\n17:19; 21:12; Ge 99:1',
        book: bookById(_genesis),
        chapter: 22,
        exists: (r) => r.chapter < 60,
      );
      expect([for (final r in anchors.single.refs) r.label], ['Genesis 17:19', 'Genesis 21:12']);
    });

    test('text with no phrase before its references reads as nothing', () {
      expect(parseTreasury('14; 1Jo 1:1', book: john, chapter: 1), isEmpty);
    });
  });

  group('Treasury fit', () {
    test('the same words, a phrase that holds them, and words inside the phrase', () {
      final the = ExplainQuery('the Word');
      expect(treasuryFit('the Word', the), 0);
      expect(treasuryFit('the Word was', the), 1);
      expect(treasuryFit('with', ExplainQuery('the Word was with God')), isNull);
      expect(treasuryFit('the Word', ExplainQuery('the Word was with God')), 2);
      expect(treasuryFit('the beginning', the), isNull);
      expect(
        treasuryFit('the poor', ExplainQuery('poor in spirit')),
        2,
        reason: '"the" is dropped',
      );
      expect(
        treasuryFit('my', ExplainQuery('my shepherd')),
        isNull,
        reason: 'a function word alone',
      );
    });

    test('the older English of the King James text counts as the phrase', () {
      expect(treasuryFit('thine only son', ExplainQuery('your only son')), 0);
    });
  });

  group('the card', () {
    if (needsBibleText case final why?) {
      test('these tests open the built Bible', () {}, skip: why);
      return;
    }
    late BibleDb bible;
    late CommentaryLibrary library;
    setUp(() {
      bible = BibleDb(sqlite3.open(bibleDbFile().path, mode: OpenMode.readOnly));
      final path = '${dir.path}/commentary-core.sqlite';
      final db = sqlite3.open(path)..execute(commentaryPackSchema);
      db.execute("INSERT INTO meta VALUES ('format', ?)", [commentaryPackFormat]);
      for (final m in ['MHCC', 'JFB', 'TSK', 'Catena']) {
        db.execute("INSERT INTO modules VALUES (?, ?, 'Author', 'Public domain', 'test', 0)", [
          m,
          '$m title',
        ]);
      }
      for (final e in [
        [
          'MHCC',
          _john,
          1,
          1,
          5,
          'Verses 1-5. The plainest reason why the Son of God is called the Word, seems to be, '
              'that as our words explain our minds to others, so was the Son of God sent.',
        ],
        [
          'JFB',
          _john,
          1,
          1,
          1,
          'The Word was with God. In the word of the LORD there is power.\n'
              'In the Greek the Word is the Logos, who is to God what a man\'s word is to himself.',
        ],
        ['TSK', _john, 1, 1, 1, _tskJohn11],
        [
          'Catena',
          _john,
          1,
          1,
          1,
          'Ver. 1. In the beginning was the Word, and the Word was with God.\n'
              'Chrys.: John speaks of the Eternal Generation, saying, In the beginning was the Word.\n'
              'Basil: It calls the Only-Begotten Himself the Word of the Father in plain terms.\n'
              'Hilary: Nothing here is said about a name, but the eternal nature is shown plainly.',
        ],
      ]) {
        db.execute(
          'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) VALUES (?, ?, ?, ?, ?, ?)',
          e,
        );
      }
      db.execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')");
      db.dispose();
      library = CommentaryLibrary()..open('core', path);
      sqlite3.open('${dir.path}/t.sqlite')
        ..execute('''
        CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
        CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
        INSERT INTO topics VALUES (1, 'Nave', 'Word'), (2, 'Nave', 'Isaac'), (3, 'Nave', 'Moriah'),
          (4, 'Torrey', 'Sacrifice');
        INSERT INTO topic_lines VALUES
          (1, 0, 'A title of Jesus', '43:1:1:1:1;43:1:14:14:1;62:5:7:7:5;66:19:13:13:19'),
          (2, 0, 'Offered by Abraham', '1:22:2:2:22;1:22:9:9:22;58:11:17:17:11'),
          (3, 0, 'The land', '1:22:2:2:22'),
          (4, 0, 'Of children', '1:22:0:0:22;2:13:2:2:13');
      ''')
        ..dispose();
      expect(bible.attachTopics('${dir.path}/t.sqlite'), isTrue);
    });
    tearDown(() {
      library.closeAll();
      bible.close();
    });

    final john11 = Ref(bookById(_john), 1, 1, 1);

    ExplainCard card(String phrase, [Ref? verse]) {
      final q = ExplainQuery(phrase);
      final v = verse ?? john11;
      return buildExplainCard(
        bible,
        library,
        q,
        v,
        translation: defaultTranslation,
        entries: explainInBible(bible, q, v).entries,
      );
    }

    test(
      'the Nave line comes with the text of each verse it cites, and says where the BSB lacks it',
      () {
        final c = card('the Word');
        final t = c.topics.single;
        expect(t.entry.title, contains('A title of Jesus'));
        expect(
          [for (final v in t.verses) v.label],
          ['John 1:1', 'John 1:14', '1 John 5:7', 'Revelation 19:13'],
        );
        expect(t.verses[0].text, startsWith('In the beginning was the Word'));
        expect(t.verses[0].hasWords, isTrue);
        expect(t.verses[2].hasWords, isFalse, reason: 'the BSB has no "the Word" at 1 John 5:7');
        expect(t.total, 4);
      },
    );

    test(
      'one whole sentence of each commentary: the verse lead, repeats and lists are passed over',
      () {
        final c = card('the Word');
        expect([for (final s in c.sentences) s.module], ['MHCC', 'JFB']);
        expect(
          c.sentences[0].text,
          startsWith('The plainest reason why the Son of God is called the Word'),
          reason: '"Verses 1-5." is not a sentence of its own, and not the lead of this one',
        );
        expect(c.sentences[0].text, endsWith('sent.'), reason: 'whole, not cut');
        expect(
          c.sentences[1].text,
          startsWith('In the Greek the Word'),
          reason:
              '"The Word was with God." only repeats the verse; "the word of the LORD" is lower case',
        );
        expect(c.silent, isEmpty);
      },
    );

    test('the Treasury and the Catena are not among the sentences', () {
      final c = card('the Word');
      expect(c.sentences.map((s) => s.module), isNot(contains('TSK')));
      expect(c.sentences.map((s) => s.module), isNot(contains('Catena')));
    });

    test('the Treasury lines under the phrase, each reference with its text', () {
      final c = card('the Word');
      expect([for (final t in c.treasury) t.phrase], ['the Word', 'the Word was']);
      expect([for (final t in c.treasury) t.fit], [0, 1]);
      final first = c.treasury.first;
      expect(first.verses.first.label, 'John 1:14');
      expect(first.verses.first.text, startsWith('The Word became flesh'));
      expect(first.total, 5);
      expect(c.treasuryInstalled, isTrue);
      expect(c.treasuryMore, 0);
    });

    test('the Catena writers on the verse: sentences with the words first, the rest named', () {
      final c = card('the Word');
      expect(c.catena, isTrue);
      expect([for (final w in c.writers) w.voice.name], ['John Chrysostom', 'Basil', 'Hilary']);
      expect(c.writers[0].sentence?.text, contains('In the beginning was the Word'));
      expect(c.writers[1].sentence?.text, contains('Word of the Father'));
      expect(c.writers[2].sentence, isNull);
    });

    test(
      'with nothing filed under the words, the narrowest lines naming the verse are offered as a guess',
      () {
        final c = card('only son', Ref(bookById(_genesis), 22, 2, 2));
        expect(c.guessed, isTrue);
        expect(
          [for (final t in c.topics) t.entry.title],
          ['Moriah: The land', 'Isaac: Offered by Abraham'],
        );
        expect(c.topics.first.entry.rule, guessRule);
        expect(c.topics.first.verses.single.label, 'Genesis 22:2');
        expect(c.topicsTotal, 2, reason: 'a line that names only the whole chapter is left out');
      },
    );

    test('a guessed line with a word of the phrase in its heading comes before a narrower one', () {
      final c = card('offered', Ref(bookById(_genesis), 22, 2, 2));
      expect(c.guessed, isTrue);
      expect(c.topics.first.entry.title, 'Isaac: Offered by Abraham');
    });

    test('where the verse fits: chapter, book, the books the Treasury ties it to', () {
      final f = card('the Word').fits!;
      expect(f.chapter.label, 'John 1');
      expect(f.chapters, 21);
      expect(f.bookNumber, 43);
      expect(f.newTestament, isTrue);
      expect(f.chapterCommentary, isTrue, reason: 'the pack has comments on John 1');
      expect(f.treasuryRefs, greaterThan(15));
      expect(f.treasuryBooks.first.$2, greaterThanOrEqualTo(f.treasuryBooks.last.$2));
      expect(f.treasuryBooks.map((b) => b.$1.name), containsAll(['John', 'Revelation', 'Hebrews']));
      expect(f.topics, 1, reason: 'one topic of the test pack cites John 1:1');
    });

    test('a line filed under the words is the answer, not a guess', () {
      expect(card('the Word').guessed, isFalse);
    });

    test('a verse outside the Gospels has no Catena part', () {
      final c = card('Isaac', Ref(bookById(_genesis), 22, 2, 2));
      expect(c.catena, isFalse);
      expect(c.writers, isEmpty);
    });

    test('older English is looked for in the commentaries, and the sentence says which', () {
      sqlite3.open('${dir.path}/commentary-core.sqlite')
        ..execute(
          "INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) "
          "VALUES ('JFB', 1, 22, 2, 2, 'Take now thy son, thine only son whom thou lovest, even Isaac.')",
        )
        ..execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')")
        ..dispose();
      final c = card('your only son', Ref(bookById(_genesis), 22, 2, 2));
      expect(c.olderForms, ['thy only son', 'thine only son']);
      final s = c.sentences.single;
      expect(s.older, 'thine only son');
      expect(s.exact, isTrue);
      expect(s.text.substring(s.marks.single.$1, s.marks.single.$2), 'thine only son');
      final r = explainInCommentary(
        library,
        ExplainQuery('your only son'),
        Ref(bookById(_genesis), 22, 2, 2),
      );
      expect(r.here.single.older, 'thine only son');
    });

    test('a work with a comment on the verse but no sentence with the words is named', () {
      final c = card('Logos');
      expect([for (final s in c.sentences) s.module], ['JFB']);
      expect(c.silent, ['MHCC']);
    });

    test('a phrase too plain to look for has an empty card', () {
      expect(card('the').sentences, isEmpty);
      expect(card('the').topics, isEmpty);
    });
  });
}
