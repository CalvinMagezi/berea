import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

TopicRef ref(int b, int c, int v, [int? ve, int? ce]) =>
    (book: b, chapter: c, verse: v, verseEnd: ve ?? v, chapterEnd: ce ?? c);

/// Verses per chapter for the books the tests use: every chapter has 30 verses, Jude one of 25.
int versesIn(int book, int chapter) =>
    book == 65 ? (chapter == 1 ? 25 : 0) : (chapter <= 50 ? 30 : 0);

WebTopic topic(int id, List<List<TopicRef>> lines) =>
    (id: id, lines: [for (final l in lines) TopicLine('', l)]);

void main() {
  group('a passage covers a verse', () {
    test('a single verse covers only itself', () {
      expect(topicRefCovers(ref(43, 3, 16), 3, 16), isTrue);
      expect(topicRefCovers(ref(43, 3, 16), 3, 17), isFalse);
      expect(topicRefCovers(ref(43, 3, 16), 4, 16), isFalse);
    });

    test('a range covers its first and last verse and those between', () {
      final r = ref(43, 3, 14, 18);
      expect([13, 14, 16, 18, 19].map((v) => topicRefCovers(r, 3, v)), [
        false,
        true,
        true,
        true,
        false,
      ]);
    });

    test('a range into the next chapter covers the end of one and the start of the other', () {
      final r = ref(1, 1, 30, 2, 2);
      expect(topicRefCovers(r, 1, 29), isFalse);
      expect(topicRefCovers(r, 1, 30), isTrue);
      expect(topicRefCovers(r, 2, 2), isTrue);
      expect(topicRefCovers(r, 2, 3), isFalse);
    });

    test('a whole chapter, or chapters, covers every verse of them', () {
      final r = (book: 19, chapter: 23, verse: 0, verseEnd: 0, chapterEnd: 24);
      expect(topicRefCovers(r, 23, 1), isTrue);
      expect(topicRefCovers(r, 24, 99), isTrue);
      expect(topicRefCovers(r, 25, 1), isFalse);
      expect(topicRefIsWholeChapter(r), isTrue);
      expect(topicRefIsWholeChapter(ref(19, 23, 1)), isFalse);
    });
  });

  test('ids and related topics survive their encoding', () {
    expect(decodeIds(encodeIds([1, 2, 130, 70000])), [1, 2, 130, 70000]);
    expect(decodeIds(encodeIds([])), isEmpty);
  });

  group('the web', () {
    test('a chapter lists the topics with a passage in it, once each, in order', () {
      final web = buildTopicWeb([
        topic(7, [
          [ref(43, 3, 16), ref(43, 3, 17)],
        ]),
        topic(2, [
          [ref(43, 3, 1)],
          [ref(43, 4, 1)],
        ]),
      ], versesIn);
      expect(decodeIds(web.chapters[43 * 1000 + 3]!), [2, 7]);
      expect(decodeIds(web.chapters[43 * 1000 + 4]!), [2]);
      expect(web.chapters.containsKey(43 * 1000 + 5), isFalse);
    });

    test('a range across chapters and a whole chapter reach every chapter they touch', () {
      final web = buildTopicWeb([
        topic(1, [
          [ref(1, 1, 30, 2, 2)],
        ]),
        topic(2, [
          [(book: 19, chapter: 23, verse: 0, verseEnd: 0, chapterEnd: 24)],
        ]),
      ], versesIn);
      expect(decodeIds(web.chapters[1 * 1000 + 1]!), [1]);
      expect(decodeIds(web.chapters[1 * 1000 + 2]!), [1]);
      expect(decodeIds(web.chapters[19 * 1000 + 23]!), [2]);
      expect(decodeIds(web.chapters[19 * 1000 + 24]!), [2]);
    });

    test('a chapter that does not exist, or a book outside the Bible, is left out', () {
      final web = buildTopicWeb([
        topic(1, [
          [ref(1, 99, 1), ref(70, 1, 1)],
        ]),
      ], versesIn);
      expect(web.chapters, isEmpty);
    });

    test('topics that cite three or more of the same verses are related, with that count', () {
      final web = buildTopicWeb([
        topic(1, [
          [ref(43, 3, 14, 18)], // 5 verses
        ]),
        topic(2, [
          [ref(43, 3, 16, 17)], // 2 of them
          [ref(43, 3, 18)], // and a third
        ]),
        topic(3, [
          [ref(43, 3, 14, 15)], // 2 of them: too few
        ]),
      ], versesIn);
      expect(decodeRelated(web.related[1]!), [(id: 2, shared: 3)]);
      expect(decodeRelated(web.related[2]!), [(id: 1, shared: 3)]);
      expect(web.related.containsKey(3), isFalse);
    });

    test('a whole chapter makes no topic related to the topics that cite its verses', () {
      final web = buildTopicWeb([
        topic(1, [
          [(book: 43, chapter: 3, verse: 0, verseEnd: 0, chapterEnd: 3)],
        ]),
        topic(2, [
          [ref(43, 3, 1, 10)],
        ]),
      ], versesIn);
      expect(web.related, isEmpty);
    });

    test('a range that names only the last chapter runs to its end', () {
      final web = buildTopicWeb([
        topic(1, [
          [(book: 1, chapter: 1, verse: 28, verseEnd: 0, chapterEnd: 1)],
        ]), // 28 to the end of 30: 3 verses
        topic(2, [
          [ref(1, 1, 1, 30)],
        ]),
      ], versesIn);
      expect(decodeRelated(web.related[1]!), [(id: 2, shared: 3)]);
    });

    test('neighbours are ranked by the share of both topics, not by size, and ties go by id', () {
      // Topic 1 cites verses 1-6. Topic 2 cites 3 of them and nothing else. Topic 3 cites the
      // same 3 and 27 more verses. Topic 4 cites the same 3 as topic 2.
      final web = buildTopicWeb([
        topic(1, [
          [ref(43, 3, 1, 6)],
        ]),
        topic(2, [
          [ref(43, 3, 1, 3)],
        ]),
        topic(3, [
          [ref(43, 3, 1, 30)],
        ]),
        topic(4, [
          [ref(43, 3, 1, 3)],
        ]),
      ], versesIn);
      expect(decodeRelated(web.related[1]!).map((r) => r.id), [2, 4, 3]);
    });

    test('at most topicRelatedLimit neighbours are kept', () {
      final web = buildTopicWeb([
        for (var id = 1; id <= topicRelatedLimit + 5; id++)
          topic(id, [
            [ref(43, 3, 1, 5)],
          ]),
      ], versesIn);
      expect(decodeRelated(web.related[1]!), hasLength(topicRelatedLimit));
    });

    test('the same topics always give the same bytes', () {
      List<WebTopic> make() => [
        for (var id = 1; id <= 20; id++)
          topic(id, [
            [ref(43, 3, id, id + 4), ref(1, 1, 1, 3)],
          ]),
      ];
      final a = buildTopicWeb(make(), versesIn);
      final b = buildTopicWeb(make(), versesIn);
      expect(
        [for (final k in a.related.keys.toList()..sort()) a.related[k]],
        [for (final k in b.related.keys.toList()..sort()) b.related[k]],
      );
    });
  });

  group('a pack with the web', () {
    late Directory dir;
    late BibleDb db;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('berea_topic_web');
      addTearDown(() => dir.deleteSync(recursive: true));
      db = BibleDb(sqlite3.openInMemory());
    });

    /// A pack of [topics] (work, name, lines of label and refs), with or without the web.
    String pack(List<(String, String, List<(String, List<TopicRef>)>)> topics, {bool web = true}) {
      final path = '${dir.path}/t.sqlite';
      final raw = sqlite3.open(path)
        ..execute('''
          CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
          CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
        ''');
      if (web) {
        raw.execute('''
          CREATE TABLE topic_chapters(book INTEGER, chapter INTEGER, topics BLOB, PRIMARY KEY(book, chapter)) WITHOUT ROWID;
          CREATE TABLE topic_related(topic_id INTEGER PRIMARY KEY, related BLOB);
        ''');
      }
      final forWeb = <WebTopic>[];
      for (var i = 0; i < topics.length; i++) {
        final (work, name, lines) = topics[i];
        raw.execute('INSERT INTO topics VALUES (?, ?, ?)', [i + 1, work, name]);
        for (var o = 0; o < lines.length; o++) {
          raw.execute('INSERT INTO topic_lines VALUES (?, ?, ?, ?)', [
            i + 1,
            o,
            lines[o].$1,
            encodeTopicRefs(lines[o].$2),
          ]);
        }
        forWeb.add((id: i + 1, lines: [for (final l in lines) TopicLine(l.$1, l.$2)]));
      }
      if (web) {
        final w = buildTopicWeb(forWeb, versesIn);
        for (final e in w.chapters.entries) {
          raw.execute('INSERT INTO topic_chapters VALUES (?, ?, ?)', [
            e.key ~/ 1000,
            e.key % 1000,
            e.value,
          ]);
        }
        for (final e in w.related.entries) {
          raw.execute('INSERT INTO topic_related VALUES (?, ?)', [e.key, e.value]);
        }
      }
      raw.dispose();
      return path;
    }

    test('a verse lists the topics that cite it, with the author\'s words for the line', () {
      db.attachTopics(
        pack([
          (
            'Nave',
            'Forgiveness',
            [
              ('OF ENEMIES', [ref(40, 6, 14, 15)]),
              ('Unrelated', [ref(40, 7, 1)]),
            ],
          ),
          (
            'Torrey',
            'Mercy',
            [
              ('', [ref(40, 6, 14)]),
            ],
          ),
          (
            'Nave',
            'Prayer',
            [
              ('See FORGIVENESS', []),
              ('The Lord\'s', [(book: 40, chapter: 6, verse: 0, verseEnd: 0, chapterEnd: 6)]),
            ],
          ),
          (
            'Nave',
            'Faith',
            [
              ('IN CHRIST', [ref(43, 3, 16)]),
            ],
          ),
        ]),
      );
      expect(db.hasTopicWeb, isTrue);
      final cites = db.topicsCiting(40, 6, 14);
      expect(cites.map((c) => '${c.topic.work} ${c.topic.name}'), [
        'Nave Forgiveness',
        'Torrey Mercy',
        'Nave Prayer',
      ]);
      expect(cites.map((c) => c.wholeChapter), [
        false,
        false,
        true,
      ], reason: 'the whole chapter comes last');
      expect(cites.first.labels, ['OF ENEMIES']);
      expect(cites[1].labels, isEmpty);
      expect(cites.last.labels, ["The Lord's"]);
      expect(db.topicsCiting(40, 6, 16).map((c) => c.topic.name), [
        'Prayer',
      ], reason: 'only its chapter');
      expect(db.topicsCiting(40, 6, 15).map((c) => c.topic.name), ['Forgiveness', 'Prayer']);
      expect(db.topicsCiting(43, 3, 16).single.topic.name, 'Faith');
      expect(db.topicsCiting(43, 3, 15), isEmpty);
      expect(db.topicsCiting(1, 1, 1), isEmpty);
    });

    test('a topic lists the topics that share its passages, with the count', () {
      db.attachTopics(
        pack([
          (
            'Nave',
            'Forgiveness',
            [
              ('', [ref(40, 6, 12, 15)]),
            ],
          ),
          (
            'Torrey',
            'Forgiveness of Injuries',
            [
              ('', [ref(40, 6, 14, 15), ref(40, 6, 12)]),
            ],
          ),
          (
            'Nave',
            'Faith',
            [
              ('', [ref(43, 3, 16, 18)]),
            ],
          ),
        ]),
      );
      final related = db.relatedTopics(1);
      expect(related.map((r) => (r.topic.name, r.topic.work, r.shared)), [
        ('Forgiveness of Injuries', 'Torrey', 3),
      ]);
      expect(db.relatedTopics(3), isEmpty);
      expect(db.relatedTopics(99), isEmpty);
    });

    test('a pack from before the web still attaches and searches but lists neither', () {
      db.attachTopics(
        pack([
          (
            'Nave',
            'Forgiveness',
            [
              ('', [ref(40, 6, 12, 15)]),
            ],
          ),
        ], web: false),
      );
      expect(db.hasTopics, isTrue);
      expect(db.hasTopicWeb, isFalse);
      expect(db.searchTopics('forgiv'), hasLength(1));
      expect(db.topicsCiting(40, 6, 14), isEmpty);
      expect(db.relatedTopics(1), isEmpty);
    });

    test('detaching forgets the web, so a replaced pack is probed again', () {
      final path = pack([
        (
          'Nave',
          'Forgiveness',
          [
            ('', [ref(40, 6, 12, 15)]),
          ],
        ),
      ]);
      db.attachTopics(path);
      expect(db.hasTopicWeb, isTrue);
      db.detachTopics();
      expect(db.hasTopicWeb, isFalse);
      expect(db.topicsCiting(40, 6, 14), isEmpty);
    });
  });
}
