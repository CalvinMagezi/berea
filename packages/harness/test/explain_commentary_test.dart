import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/bible.dart';

const _acts = 44;
final _acts21 = Ref(bookById(_acts), 21, 8, 8);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('berea_explain'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('sentences', () {
    test('a comment is split into the sentences it prints, a line at a time', () {
      expect(
        commentarySentences(
          'One of the seven deacons, Acts 6:5. He went to Caesarea.\nThe evangelist.',
        ),
        ['One of the seven deacons, Acts 6:5.', 'He went to Caesarea.', 'The evangelist.'],
      );
    });

    test('a full stop after an initial or a short form does not end a sentence', () {
      expect(
        commentarySentences(
          'Robert Jamieson, A. R. Fausset and David Brown wrote it. St. Paul agreed.',
        ),
        ['Robert Jamieson, A. R. Fausset and David Brown wrote it.', 'St. Paul agreed.'],
      );
    });

    test('a verse number inside a quoted passage starts the next sentence', () {
      expect(commentarySentences('He abode with him. 9 And the same man had four daughters.'), [
        'He abode with him.',
        '9 And the same man had four daughters.',
      ]);
    });

    test('sentences run together in the source ("Philip.One") are told apart', () {
      expect(commentarySentences('Into the house of Philip.One of the seven deacons, Acts 6:5.'), [
        'Into the house of Philip.',
        'One of the seven deacons, Acts 6:5.',
      ]);
    });

    test('a marginal list of references and words is not a sentence', () {
      expect(commentarySentences('A real line.\n(b) "Philip" Acts 8:26-40 (d) "seven" Acts 6:5'), [
        'A real line.',
      ]);
    });
  });

  group('phrase', () {
    test('marks the words as written, in any case, whole words only', () {
      final p = ExplainQuery('the Seven');
      expect(p.exactMarks('He was one of the seven deacons.'), [(14, 23)]);
      expect(p.exactMarks('the sevens'), isEmpty);
      expect(p.exactMarks('seven the'), isEmpty);
    });

    test('has every content word in another order, or as another form', () {
      final p = ExplainQuery('the Seven');
      expect(p.hasAllForms('They tarried there seven days.'), isTrue);
      expect(p.hasAllForms('There were none.'), isFalse);
      expect(ExplainQuery('the').isTooCommon, isTrue);
      expect(ExplainQuery('  ').isTooCommon, isTrue);
      expect(ExplainQuery('the seven').isTooCommon, isFalse);
    });
  });

  group('choices', () {
    const verse =
        'Leaving the next day, we went on to Caesarea and stayed at the home of Philip the '
        'evangelist, who was one of the Seven.';

    test('names and titles come first, a "the" before one comes along, then the other words', () {
      final c = explainChoices(verse);
      expect(c.take(3), ['Caesarea', 'Philip', 'the Seven']);
      expect(c, containsAll(['evangelist', 'leaving', 'stayed']));
      expect(c, isNot(contains('the')));
    });

    test('a capital that only opens the verse is a name only when the lexicon says so', () {
      expect(explainChoices('Leaving the next day.'), isNot(contains('Leaving')));
      expect(explainChoices('Leaving the next day.'), contains('leaving'));
      expect(explainChoices('Jesus wept.', isName: (w) => w == 'Jesus').first, 'Jesus');
    });

    test('a run of capitalised words stays together', () {
      expect(explainChoices('and the Holy Spirit came').first, 'the Holy Spirit');
    });
  });

  group('commentary', () {
    CommentaryLibrary library() {
      final path = '${dir.path}/core.sqlite';
      final db = sqlite3.open(path)..execute(commentaryPackSchema);
      db.execute("INSERT INTO meta VALUES ('format', ?)", [commentaryPackFormat]);
      for (final m in ['JFB', 'Barnes', 'Clarke', 'MHC']) {
        db.execute("INSERT INTO modules VALUES (?, ?, 'Author', 'Public domain', 'test', 0)", [
          m,
          '$m title',
        ]);
      }
      final rows = <List<Object>>[
        [
          'JFB',
          _acts,
          21,
          8,
          10,
          'Philip the evangelist--a missionary.\none of the seven--deacons, who had purchased a good degree (1Ti 3:13).',
        ],
        [
          'Barnes',
          _acts,
          21,
          8,
          8,
          'Into the house of Philip.One of the seven deacons, Acts 6:5.\nThe evangelist. A preacher.',
        ],
        ['Clarke', _acts, 21, 8, 8, 'Philip the evangelist - One of the seven deacons, Act 6:5.'],
        ['MHC', _acts, 21, 1, 7, 'They tarried there seven days.'],
        ['MHC', _acts, 21, 27, 40, 'Now the seven days were almost ended.'],
        [
          'Barnes',
          _acts,
          6,
          5,
          5,
          'As this is the only proselyte among the seven deacons, the rest were Jews.',
        ],
        ['Clarke', _acts, 6, 3, 3, 'Probably the seven men took each his day of service.'],
        ['Clarke', _acts, 8, 5, 5, 'Then Philip - One of the seven deacons, Act 6:5.'],
        ['Barnes', 66, 1, 4, 4, 'The seven churches in Asia.'],
        ['Barnes', _acts, 0, 0, 0, 'Introduction: the seven deacons are chosen in this book.'],
      ];
      for (final r in rows) {
        db.execute(
          'INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) VALUES (?, ?, ?, ?, ?, ?)',
          r,
        );
      }
      db.execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')");
      db.dispose();
      return CommentaryLibrary()..open('core', path);
    }

    test('the Seven at Acts 21:8 lists the comments on the verse, each sentence marked', () {
      final lib = library();
      addTearDown(lib.closeAll);
      final r = explainInCommentary(lib, ExplainQuery('the Seven'), _acts21);
      expect(
        [for (final s in r.here) '${s.module}: ${s.text}'],
        [
          'JFB: one of the seven--deacons, who had purchased a good degree (1Ti 3:13).',
          'Clarke: Philip the evangelist - One of the seven deacons, Act 6:5.',
          'Barnes: One of the seven deacons, Acts 6:5.',
        ],
      );
      for (final s in r.here) {
        expect(s.exact, isTrue);
        expect(s.text.substring(s.marks.single.$1, s.marks.single.$2).toLowerCase(), 'the seven');
      }
    });

    test(
      'a sentence with only the words, on a verse beside it, is told apart from an exact one',
      () {
        final lib = library();
        addTearDown(lib.closeAll);
        final r = explainInCommentary(lib, ExplainQuery('the Seven'), _acts21);
        expect(r.nearby.map((s) => s.text), ['They tarried there seven days.']);
        expect(r.nearby.single.exact, isFalse);
      },
    );

    test(
      'elsewhere lists the exact phrase in other comments of the book in scope, not this passage',
      () {
        final lib = library();
        addTearDown(lib.closeAll);
        final r = explainInCommentary(
          lib,
          ExplainQuery('the Seven'),
          _acts21,
          scope: const BookScope.book(_acts),
        );
        expect(
          [for (final s in r.elsewhere) '${s.module} ${s.comment.label}'],
          unorderedEquals([
            'MHC Acts 21:27-40',
            'Barnes Acts 6:5',
            'Clarke Acts 6:3',
            'Clarke Acts 8:5',
          ]),
          reason:
              'nothing from Revelation, from an introduction, or from the verses already listed',
        );
        expect(r.elsewhere.every((s) => s.exact), isTrue);
        expect(r.elsewhere.first.comment.chapter, 21, reason: 'nearest first');
        // Without a scope the other books are read too.
        final whole = explainInCommentary(lib, ExplainQuery('the Seven'), _acts21);
        expect(whole.elsewhere.map((s) => s.comment.book.id), contains(66));
        expect(r.capped, isFalse);
      },
    );

    test('a very common phrase is read from the comments nearest the verse', () {
      final lib = library();
      addTearDown(lib.closeAll);
      final found = lib.nearestMatching(
        '"seven"',
        near: _acts21,
        scope: const BookScope.book(_acts),
        limit: 2,
      );
      expect(found.capped, isTrue);
      expect(found.entries, hasLength(2));
      expect(found.entries.first.chapter, 21, reason: 'the same chapter first');
    });

    test('a single plain word is refused, and no commentary installed finds nothing', () {
      final lib = library();
      addTearDown(lib.closeAll);
      expect(explainInCommentary(lib, ExplainQuery('the'), _acts21).isEmpty, isTrue);
      expect(
        explainInCommentary(CommentaryLibrary(), ExplainQuery('Philip'), _acts21).isEmpty,
        isTrue,
      );
    });

    test('a long sentence is cut around the phrase', () {
      final path = '${dir.path}/long.sqlite';
      final db = sqlite3.open(path)..execute(commentaryPackSchema);
      db.execute("INSERT INTO meta VALUES ('format', ?)", [commentaryPackFormat]);
      db.execute(
        "INSERT INTO modules VALUES ('JFB', 'JFB title', 'Author', 'Public domain', 'test', 0)",
      );
      final long =
          '${List.filled(60, 'word').join(' ')} the seven deacons ${List.filled(60, 'more').join(' ')}.';
      db.execute(
        "INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) VALUES ('JFB', ?, 21, 8, 8, ?)",
        [_acts, long],
      );
      db.execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')");
      db.dispose();
      final lib = CommentaryLibrary()..open('core', path);
      addTearDown(lib.closeAll);
      final s = explainInCommentary(lib, ExplainQuery('the seven'), _acts21).here.single;
      expect(s.text.length, lessThanOrEqualTo(explainSentenceChars + 2));
      expect(s.text, startsWith('…'));
      expect(s.text, endsWith('…'));
      expect(s.text.substring(s.marks.single.$1, s.marks.single.$2), 'the seven');
    });
  });

  group('topics', () {
    BibleDb withTopics() {
      sqlite3.open('${dir.path}/t.sqlite')
        ..execute('''
        CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
        CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
        INSERT INTO topics VALUES (1, 'Nave', 'Deacons'), (2, 'Torrey', 'Evangelists'), (3, 'Nave', 'Philip'),
          (4, 'Nave', 'Seven'), (5, 'Nave', 'Elsewhere');
        INSERT INTO topic_lines VALUES
          (1, 0, 'Seven chosen', '44:6:5:5:6'),
          (2, 0, 'Ministry', '44:21:8:8:21'),
          (3, 0, 'The deacon', '44:6:5:5:6;44:21:8:8:21'),
          (3, 1, 'Whole chapter', '44:21:0:0:21'),
          (4, 0, 'A long passage that begins earlier', '44:20:30:0:21'),
          (5, 0, 'Not here', '44:21:9:9:21;43:3:16:16:3');
      ''')
        ..dispose();
      final db = BibleDb(sqlite3.openInMemory());
      expect(db.attachTopics('${dir.path}/t.sqlite'), isTrue);
      return db;
    }

    test('lists the topics that cite the verse, a passage from an earlier chapter included', () {
      final db = withTopics();
      final found = topicsCitingVerse(db, _acts, 21, 8);
      expect(found.map((t) => t.topic.name).toSet(), {'Evangelists', 'Philip', 'Seven'});
      expect(found.firstWhere((t) => t.topic.name == 'Philip').labels, [
        'The deacon',
        'Whole chapter',
      ]);
    });

    test('a topic whose name has a word of the phrase comes first', () {
      final db = withTopics();
      final found = topicsCitingVerse(db, _acts, 21, 8, ExplainQuery('the Seven'));
      expect(found.first.topic.name, 'Seven');
      expect(found.first.namesPhrase, isTrue);
      expect(found.skip(1).any((t) => t.namesPhrase), isFalse);
    });

    test('a pack with the verse index answers from it, and the two ways agree', () {
      final scan = topicsCitingVerse(withTopics(), _acts, 21, 8).map((t) => t.topic.id).toSet();
      final path = '${dir.path}/t.sqlite';
      sqlite3.open(path)
        ..execute('CREATE TABLE topic_chapters(book INTEGER, chapter INTEGER, topics BLOB)')
        ..execute('CREATE TABLE topic_related(topic_id INTEGER, related BLOB)')
        ..execute('INSERT INTO topic_chapters VALUES (44, 21, ?)', [
          encodeIds([1, 2, 3, 4, 5]),
        ])
        ..dispose();
      final db = BibleDb(sqlite3.openInMemory());
      expect(db.attachTopics(path), isTrue);
      expect(db.hasTopicWeb, isTrue);
      final indexed = topicsCitingVerse(db, _acts, 21, 8, ExplainQuery('Philip'));
      expect(indexed.map((t) => t.topic.id).toSet(), scan);
      expect(indexed.first.topic.name, 'Philip');
    });

    test('with no pack there are no topics', () {
      expect(topicsCitingVerse(BibleDb(sqlite3.openInMemory()), _acts, 21, 8), isEmpty);
    });
  });

  group('the Bible', () {
    if (needsBibleText case final why?) {
      test('these tests open the built Bible', () {}, skip: why);
      return;
    }
    late BibleDb bible;
    setUp(() => bible = BibleDb(sqlite3.open(bibleDbFile().path, mode: OpenMode.readOnly)));
    tearDown(() => bible.close());

    test('Philip: the verses before Acts 21:8 in Acts that have the name, in Bible order', () {
      final r = explainInBible(
        bible,
        ExplainQuery('Philip'),
        _acts21,
        scope: const BookScope.book(_acts),
      );
      final labels = r.earlier.map((v) => v.label).toList();
      expect(labels, containsAll(['Acts 6:5', 'Acts 8:5', 'Acts 8:26']));
      expect(labels.every((l) => l.startsWith('Acts ')), isTrue);
      expect(labels.first, 'Acts 1:13');
      expect(r.earlier.every((v) => v.chapter < 21 || (v.chapter == 21 && v.verse < 8)), isTrue);
      expect(r.byBook.keys, contains(_acts));
      expect(
        r.byBook.length,
        greaterThan(1),
        reason: 'the strip counts the whole Bible, not the scope',
      );
    });

    test('a scope that leaves no earlier verse says so with an empty list', () {
      final r = explainInBible(
        bible,
        ExplainQuery('Philip'),
        _acts21,
        scope: const BookScope.book(1),
      );
      expect(r.earlier, isEmpty);
    });

    test('a book after the verse is never listed as earlier', () {
      final r = explainInBible(bible, ExplainQuery('Philip'), _acts21);
      expect(r.earlier.every((v) => v.book.id <= _acts), isTrue);
    });
  });
}
