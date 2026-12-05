import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// A pack of the shape build_topics_pack.dart writes, holding only what these tests read.
BibleDb _fixture() {
  final dir = Directory.systemTemp.createTempSync('berea_explain');
  addTearDown(() => dir.deleteSync(recursive: true));
  sqlite3.open('${dir.path}/t.sqlite')
    ..execute('''
      CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
      CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
      INSERT INTO topics VALUES
        (1, 'Nave', 'Philip'), (2, 'Nave', 'Deacon'), (3, 'Nave', 'Seven'),
        (4, 'Nave', 'Nazarene'), (5, 'Nave', 'Nazareth'), (6, 'Nave', 'Pilate, Pontius'),
        (7, 'Nave', 'Caesarea'), (8, 'Nave', 'Apostles'), (9, 'Torrey', 'Apostles, the');
      INSERT INTO topic_lines VALUES
        (1, 0, '1. The brother of Herod Antipas', '41:6:17:17:6'),
        (1, 1, '2. Tetrarch of Iturea', '42:3:1:1:3'),
        (1, 2, '3. One of the seven servants (Greek: diakonos)', '44:6:5:5:6'),
        (1, 3, 'Preaches in Samaria', '44:8:4:14:8'),
        (1, 4, 'Lives at Caesarea', '44:21:8:8:21'),
        (2, 0, '(Servant, waiter)', ''),
        (2, 1, 'Selected by the people', '44:6:1:6:6'),
        (3, 0, 'DAYS Week consists of', '1:2:3:3:2'),
        (3, 1, 'Seven servants in the Jerusalem congregation', '44:6:3:3:6'),
        (4, 0, 'See NAZARETH', ''),
        (5, 0, 'Joseph and Mary live at', '40:2:23:23:2'),
        (6, 0, 'Roman governor of Judaea', '40:27:2:2:27;42:3:1:1:3'),
        (7, 0, 'The home of Philip', '44:8:40:40:8;44:21:8:8:21'),
        (7, 1, 'Cornelius, the centurion', '44:10:1:1:10'),
        (8, 0, 'Names of', '40:10:2:4:10'),
        (9, 0, 'Chosen', '42:6:13:13:6');
    ''')
    ..dispose();
  final db = BibleDb(sqlite3.openInMemory());
  expect(db.attachTopics('${dir.path}/t.sqlite'), isTrue);
  return db;
}

List<String> _titles(List<ExplainEntry> es) => [for (final e in es) e.title];

void main() {
  test(
    'words are read without "one of the", "the", a possessive or hyphens',
    () {
      expect(explainTokens('one of the Seven'), ['seven']);
      expect(explainTokens("the Lord’s brother"), ['lord', 'brother']);
      expect(explainTokens("Sabbath Day' s Journey"), [
        'sabbath',
        'day',
        'journey',
      ]);
      expect(explainTokens('the seventy-two'), ['seventy', 'two']);
      expect(explainTokens('   '), isEmpty);
    },
  );

  test('every alias is spelled the way explainTokens reads a phrase', () {
    for (final a in explainAliases) {
      for (final p in a.phrases) {
        expect(explainTokens(p).join(' '), p, reason: 'alias "$p"');
      }
    }
  });

  test(
    'a name is matched whole, with its plural, "X, the" and an inverted name',
    () {
      final db = _fixture();
      expect(_titles(explainPhrase(db, 'apostles')), [
        'Apostles',
        'Apostles, the',
      ]);
      expect(_titles(explainPhrase(db, 'the Apostle')), [
        'Apostles',
        'Apostles, the',
      ]);
      expect(_titles(explainPhrase(db, 'Pontius Pilate')), ['Pilate, Pontius']);
      expect(
        _titles(explainPhrase(db, 'Pilate', book: 40, chapter: 27, verse: 2)),
        ['Pilate, Pontius: Roman governor of Judaea'],
      );
      expect(
        explainPhrase(db, 'Pontius Pilate').single.rule,
        contains('inverted name'),
      );
      expect(explainPhrase(db, 'zzz'), isEmpty);
      expect(explainPhrase(db, ''), isEmpty);
    },
  );

  test('a topic that only says See X is followed, and the chain is shown', () {
    final db = _fixture();
    final e = explainPhrase(
      db,
      'the Nazarene',
      book: 40,
      chapter: 2,
      verse: 23,
    ).single;
    expect(e.title, 'Nazareth: Joseph and Mary live at');
    expect(e.rule, startsWith('Nazarene (see Nazareth) → '));
    expect(topicRefLabel(e.target!), 'Matthew 2:23');
    expect(
      explainPhrase(
        db,
        'the Nazarene',
        options: const ExplainOptions(seeLinks: false),
      ).single.title,
      'Nazarene',
    );
  });

  test(
    'a numbered entry is chosen by the verse that it cites, and says so',
    () {
      final db = _fixture();
      final e = explainPhrase(
        db,
        'Philip',
        book: 44,
        chapter: 21,
        verse: 8,
      ).single;
      expect(e.title, 'Philip: 3. One of the seven servants (Greek: diakonos)');
      expect(e.rule, contains('the numbered entry that cites Acts 21:8'));
      expect(e.firstLine, 2);
      expect(e.lastLine, 4, reason: 'the section runs to the end of the topic');
      expect(e.ambiguous, isFalse);
      expect(
        explainPhrase(
          db,
          'Philip',
          book: 42,
          chapter: 3,
          verse: 1,
        ).single.title,
        contains('2. Tetrarch'),
      );
    },
  );

  test(
    'with no verse, or a verse that no entry cites, every numbered entry is shown as a choice',
    () {
      final db = _fixture();
      final all = explainPhrase(db, 'Philip');
      expect(all, hasLength(3));
      expect(all.every((e) => e.ambiguous && !e.narrowed), isTrue);
      expect(all.first.rule, contains('3 numbered entries and none cites'));
      expect(
        explainPhrase(db, 'Philip', book: 43, chapter: 1, verse: 43),
        hasLength(3),
      );
    },
  );

  test(
    'extra words pick the numbered entry whose heading has them; words no entry has match nothing',
    () {
      final db = _fixture();
      expect(
        explainPhrase(db, 'Philip the tetrarch').single.title,
        contains('2. Tetrarch'),
      );
      expect(
        explainPhrase(
          db,
          'Philip the evangelist',
          options: const ExplainOptions(aliases: false),
        ),
        isEmpty,
      );
    },
  );

  test(
    'a topic without numbered entries gives the lines that cite the verse, else the whole topic',
    () {
      final db = _fixture();
      final e = explainPhrase(
        db,
        'Caesarea',
        book: 44,
        chapter: 21,
        verse: 8,
      ).single;
      expect(e.title, 'Caesarea: The home of Philip');
      expect(e.rule, contains('the line that cites Acts 21:8'));
      final whole = explainPhrase(
        db,
        'Caesarea',
        book: 44,
        chapter: 1,
        verse: 1,
      ).single;
      expect(whole.refs, isEmpty);
      expect(whole.firstLine, -1);
      expect(whole.narrowed, isFalse);
    },
  );

  test(
    '"one of the Seven" is the servants of Acts 6, not the number, wherever it is read in Acts',
    () {
      final db = _fixture();
      final plain = explainPhrase(
        db,
        'one of the Seven',
        book: 44,
        chapter: 21,
        verse: 8,
        options: const ExplainOptions(aliases: false),
      );
      expect(
        plain.single.title,
        'Seven',
        reason: 'without the alias it is the number',
      );
      final e = explainPhrase(
        db,
        'one of the Seven',
        book: 44,
        chapter: 21,
        verse: 8,
      ).single;
      expect(e.title, 'Deacon: Selected by the people');
      expect(
        e.rule,
        startsWith(
          'Berea list: "one of the Seven" is filed with Nave\'s "Deacon"',
        ),
      );
      expect(topicRefLabel(e.target!), 'Acts 6:1-6');
      expect(e.source, "Nave's Topical Bible (1903)");
      // Outside Acts the alias does not apply: Genesis' seven is the number.
      expect(
        explainPhrase(
          db,
          'the Seven',
          book: 1,
          chapter: 7,
          verse: 4,
        ).single.title,
        'Seven',
      );
    },
  );

  test(
    'a number before a name is left out when nothing is filed under the whole',
    () {
      final db = _fixture();
      final e = explainPhrase(db, 'the twelve apostles');
      expect(_titles(e), ['Apostles', 'Apostles, the']);
      expect(
        e.first.rule,
        startsWith('read "the twelve apostles" as "apostles"'),
      );
    },
  );

  test('aliases all point at lines the pack has', () {
    final path = Platform.environment['BEREA_TOPICS'];
    if (path == null || !File(path).existsSync()) {
      markTestSkipped(
        'needs the topics pack: set BEREA_TOPICS to topics.sqlite',
      );
      return;
    }
    final db = BibleDb(sqlite3.openInMemory());
    expect(db.attachTopics(path), isTrue);
    for (final a in explainAliases) {
      for (final t in a.targets) {
        // A verse in the middle of every book keeps byVerse from narrowing; one entry must come back
        // for each target when the alias is read with no verse.
        final es = explainPhrase(
          db,
          a.phrases.first,
          book: a.books.isEmpty ? 44 : a.books.first,
        );
        expect(es, isNotEmpty, reason: '${a.phrases.first} -> ${t.topic}');
      }
      final n = a.targets.length;
      final es = explainPhrase(
        db,
        a.phrases.first,
        book: a.books.isEmpty ? 44 : a.books.first,
      );
      expect(
        es.length,
        greaterThanOrEqualTo(n),
        reason: '${a.phrases.first}: every target resolves',
      );
    }
  });
}
