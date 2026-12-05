import 'dart:typed_data';

import 'topics.dart';

/// The two small indexes the topics pack carries so that a verse can list the topics that cite it
/// and a topic can list the topics that share its passages. Both are counted from what Nave and
/// Torrey printed: no score is a guess, and nothing is written by Berea.
///
/// * `topic_chapters`: for each chapter, the ids of the topics with a passage in it, so a verse
///   looks at a few hundred topics and not all six thousand. The verse itself is then checked
///   against the author's own passage, so a chapter hit never lists a topic that does not cite
///   the verse.
/// * `topic_related`: for each topic, up to [topicRelatedLimit] other topics that cite at least
///   [topicRelatedMinShared] of the same verses, with that number. Only passages that name a verse
///   are counted: a whole chapter would make every topic that cites any verse of it a neighbour.

/// A topic is related only when it shares at least this many verses.
const topicRelatedMinShared = 3;

/// The most related topics kept for one topic.
const topicRelatedLimit = 12;

/// The first and last verse a passage covers, as (chapter, verse) pairs that compare in order. A
/// whole chapter starts at verse 1 and ends at [_endOfChapter], and so does a range whose end
/// names only a chapter.
const _endOfChapter = 1 << 20;

(int, int) _start(TopicRef r) => (r.chapter, r.verse == 0 ? 1 : r.verse);

(int, int) _end(TopicRef r) {
  final chapterEnd = r.chapterEnd < r.chapter ? r.chapter : r.chapterEnd;
  return (chapterEnd, r.verseEnd == 0 ? _endOfChapter : r.verseEnd);
}

/// Whether passage [r] covers [chapter]:[verse]. [r] must be in the book asked about; the caller
/// compares the book.
bool topicRefCovers(TopicRef r, int chapter, int verse) {
  final (c1, v1) = _start(r);
  final (c2, v2) = _end(r);
  if (chapter < c1 || chapter > c2) return false;
  if (chapter == c1 && verse < v1) return false;
  if (chapter == c2 && verse > v2) return false;
  return true;
}

/// Whether [r] names a whole chapter (or chapters) and no verse.
bool topicRefIsWholeChapter(TopicRef r) => r.verse == 0;

/// A topic of the pack, by its id, with the passages of its lines, for building the web.
typedef WebTopic = ({int id, List<TopicLine> lines});

/// What the web is built from, and what it came to, for a build to report.
class TopicWeb {
  /// Chapter to the encoded ids of the topics that have a passage in it, keyed `book * 1000 +
  /// chapter`.
  final Map<int, Uint8List> chapters;

  /// Topic id to its encoded related topics, best first.
  final Map<int, Uint8List> related;
  const TopicWeb(this.chapters, this.related);
}

/// Builds the web. [versesIn] gives the verses in a chapter of the KJV, which Nave and Torrey cite
/// by; it ends a range that runs to the end of a chapter, and tells a chapter that does not exist
/// (0) from one that does.
TopicWeb buildTopicWeb(List<WebTopic> topics, int Function(int book, int chapter) versesIn) {
  final inChapter = <int, Set<int>>{};
  final verses = <int, Set<int>>{};
  for (final t in topics) {
    final own = <int>{};
    for (final line in t.lines) {
      for (final r in line.refs) {
        if (r.book < 1 || r.book > 66 || r.chapter < 1) continue;
        final (c1, v1) = _start(r);
        final (c2, v2) = _end(r);
        for (var c = c1; c <= c2; c++) {
          final last = versesIn(r.book, c);
          if (last < 1) continue;
          inChapter.putIfAbsent(r.book * 1000 + c, () => {}).add(t.id);
          // A passage that names a whole chapter says nothing about which of its verses the topic
          // is about, so it counts toward a verse's topics but not toward two topics sharing it.
          if (topicRefIsWholeChapter(r)) continue;
          final from = c == c1 ? v1 : 1;
          final to = c == c2 ? (v2 > last ? last : v2) : last;
          for (var v = from; v <= to; v++) {
            own.add(_verseKey(r.book, c, v));
          }
        }
      }
    }
    if (own.isNotEmpty) verses[t.id] = own;
  }

  final chapters = {for (final e in inChapter.entries) e.key: encodeIds(e.value.toList()..sort())};

  // Each verse to the topics that cite it, then each topic's neighbours by counting along its
  // own verses. Ties break by id, so the same sources always give the same bytes.
  final citing = <int, List<int>>{};
  final ids = verses.keys.toList()..sort();
  for (final id in ids) {
    for (final k in verses[id]!) {
      citing.putIfAbsent(k, () => []).add(id);
    }
  }
  final related = <int, Uint8List>{};
  for (final id in ids) {
    final mine = verses[id]!;
    final shared = <int, int>{};
    for (final k in mine) {
      for (final other in citing[k]!) {
        if (other != id) shared[other] = (shared[other] ?? 0) + 1;
      }
    }
    final best = [
      for (final e in shared.entries)
        if (e.value >= topicRelatedMinShared) (id: e.key, shared: e.value),
    ];
    if (best.isEmpty) continue;
    // Ranked by shared / sqrt(mine * theirs), so a topic that cites nearly everything does not
    // head every list. Compared as shared^2 * theirs' size, exactly, with no rounding.
    int order(({int id, int shared}) a, ({int id, int shared}) b) {
      final left = a.shared * a.shared * verses[b.id]!.length;
      final right = b.shared * b.shared * verses[a.id]!.length;
      if (left != right) return right.compareTo(left);
      if (a.shared != b.shared) return b.shared.compareTo(a.shared);
      return a.id.compareTo(b.id);
    }

    best.sort(order);
    final out = BytesBuilder();
    for (final r in best.take(topicRelatedLimit)) {
      _putVarint(out, r.id);
      _putVarint(out, r.shared);
    }
    related[id] = out.toBytes();
  }
  return TopicWeb(chapters, related);
}

int _verseKey(int book, int chapter, int verse) => (book * 256 + chapter) * 256 + verse;

/// Ascending [ids] as the gaps between them, each a varint.
Uint8List encodeIds(List<int> ids) {
  final out = BytesBuilder();
  var last = 0;
  for (final id in ids) {
    _putVarint(out, id - last);
    last = id;
  }
  return out.toBytes();
}

List<int> decodeIds(Uint8List bytes) {
  final out = <int>[];
  var at = 0, last = 0;
  while (at < bytes.length) {
    final (gap, next) = _readVarint(bytes, at);
    last += gap;
    out.add(last);
    at = next;
  }
  return out;
}

/// A topic related to another, and how many verses they both cite.
typedef RelatedId = ({int id, int shared});

List<RelatedId> decodeRelated(Uint8List bytes) {
  final out = <RelatedId>[];
  var at = 0;
  while (at < bytes.length) {
    final (id, a) = _readVarint(bytes, at);
    final (shared, b) = _readVarint(bytes, a);
    out.add((id: id, shared: shared));
    at = b;
  }
  return out;
}

void _putVarint(BytesBuilder out, int n) {
  while (n >= 0x80) {
    out.addByte((n & 0x7f) | 0x80);
    n >>= 7;
  }
  out.addByte(n);
}

(int, int) _readVarint(Uint8List bytes, int at) {
  var n = 0, shift = 0;
  while (at < bytes.length) {
    final b = bytes[at++];
    n |= (b & 0x7f) << shift;
    if (b < 0x80) break;
    shift += 7;
  }
  return (n, at);
}
