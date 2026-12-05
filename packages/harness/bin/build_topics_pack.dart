// Builds the optional topics pack: Nave's Topical Bible (1903) and Torrey's New Topical Textbook
// (1897) from their CrossWire SWORD modules, each topic a list of passages under its author's
// name. Both modules state "Public Domain" in their own conf files. Not bundled; the app downloads
// it when the user asks. The pack also holds two small indexes counted from those passages: the
// topics that cite each chapter, and the topics that share most verses with each topic. The
// Bible database is read only for the number of verses in each KJV chapter, which both works cite
// by; run bin/build_db.dart first, or pass the database of a release with --bible.
// Usage: dart run bin/build_topics_pack.dart [--out ../../build/topics.sqlite] [--cache .cache]
//        [--bible ../../assets/berea.sqlite]
import 'dart:io';

import 'package:berea_harness/src/topic_web.dart';
import 'package:berea_harness/src/topics.dart';
import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

const _naveZip = 'https://crosswire.org/ftpmirror/pub/sword/packages/rawzip/Nave.zip';
const _naveSha256 = '52d9b7cde04c2abb5187ae804bcb97d93c7344a1358539f50ebc178ac0c945f0';
const _torreyZip = 'https://crosswire.org/ftpmirror/pub/sword/packages/rawzip/Torrey.zip';
const _torreySha256 = '9db6e3f1720f868cc9d68cf030db53d157f9726883f0afd49553d05ab4cb7c80';

/// Entries a build may fail to read before it stops: a single odd reference is reported, a parser
/// that has stopped understanding the file is not.
const _maxUnreadShare = 0.002;

Future<void> main(List<String> args) async {
  final out = _arg(args, '--out') ?? '../../build/topics.sqlite';
  final cache = _arg(args, '--cache') ?? '.cache';
  final bible = _arg(args, '--bible') ?? '../../assets/berea.sqlite';
  final v11n = _kjvVersification(bible);
  Directory(cache).createSync(recursive: true);
  final nave = await _unzip('$cache/Nave', _naveZip, _naveSha256);
  final torrey = await _unzip('$cache/Torrey', _torreyZip, _torreySha256);

  final topics = <(String, Topic)>[];
  final unread = <String>[];
  for (final e in readZLd('$nave/modules/lexdict/zld/nave/dict').entries) {
    final r = parseNave(e.key, e.value);
    unread.addAll(r.unread);
    for (final t in r.topics) {
      if (t.lines.isNotEmpty) topics.add(('Nave', t));
    }
  }
  final base = '$torrey/modules/lexdict/rawld/torrey/torrey';
  for (final entry in readRawLd('$base.idx', '$base.dat')) {
    final r = parseTorrey(entry);
    unread.addAll(r.unread);
    for (final t in r.topics) {
      if (t.lines.isNotEmpty) topics.add(('Torrey', t));
    }
  }

  var refs = 0;
  for (final (_, t) in topics) {
    for (final l in t.lines) {
      refs += l.refs.length;
    }
  }
  stdout.writeln('topics: ${topics.length}, passages: $refs, not read: ${unread.length}');
  for (final u in unread.take(15)) {
    stdout.writeln('  not read: $u');
  }
  if (unread.length > refs * _maxUnreadShare) {
    throw StateError('Too many references could not be read (${unread.length} of $refs).');
  }

  Directory(File(out).parent.path).createSync(recursive: true);
  if (File(out).existsSync()) File(out).deleteSync();
  final db = sqlite3.open(out);
  db.execute('''
    CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
    CREATE INDEX topics_name ON topics(name COLLATE NOCASE);
    CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord)) WITHOUT ROWID;
    CREATE TABLE topic_chapters(book INTEGER, chapter INTEGER, topics BLOB, PRIMARY KEY(book, chapter)) WITHOUT ROWID;
    CREATE TABLE topic_related(topic_id INTEGER PRIMARY KEY, related BLOB);
    CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
  ''');
  final addTopic = db.prepare('INSERT INTO topics(id, work, name) VALUES (?, ?, ?)');
  final addLine = db.prepare('INSERT INTO topic_lines VALUES (?, ?, ?, ?)');
  db.execute('BEGIN');
  for (var n = 0; n < topics.length; n++) {
    final (work, t) = topics[n];
    final id = n + 1;
    addTopic.execute([id, work, _titleCase(t.name)]);
    for (var i = 0; i < t.lines.length; i++) {
      addLine.execute([id, i, t.lines[i].label, encodeTopicRefs(t.lines[i].refs)]);
    }
  }
  final web = buildTopicWeb(
    [for (var n = 0; n < topics.length; n++) (id: n + 1, lines: topics[n].$2.lines)],
    (book, chapter) =>
        chapter < 1 || chapter > v11n[book - 1].length ? 0 : v11n[book - 1][chapter - 1],
  );
  for (final key in web.chapters.keys.toList()..sort()) {
    db.execute('INSERT INTO topic_chapters VALUES (?, ?, ?)', [
      key ~/ 1000,
      key % 1000,
      web.chapters[key],
    ]);
  }
  for (final id in web.related.keys.toList()..sort()) {
    db.execute('INSERT INTO topic_related VALUES (?, ?)', [id, web.related[id]]);
  }
  db.execute('COMMIT');
  stdout.writeln(
    'web: ${web.chapters.length} chapters, ${web.related.length} topics with related topics',
  );
  addTopic.dispose();
  addLine.dispose();
  const meta = {
    'nave':
        "Nave's Topical Bible, Orville J. Nave, 1903. SWORD module Nave 3.0 (CrossWire), Public Domain.",
    'torrey':
        "Torrey's New Topical Textbook, R. A. Torrey, 1897. SWORD module Torrey 1.3 (CrossWire), Public Domain.",
    'changes':
        'Tags removed and each reference parsed into a book, chapter and verses by Berea; the authors\' words are as the modules print them.',
    'web':
        'topic_chapters lists the topics with a passage in each chapter, and topic_related the topics that cite at least $topicRelatedMinShared of the same verses as each topic (the $topicRelatedLimit nearest, ranked by shared verses against the size of both topics). Both are counted from the passages above; nothing is written by Berea.',
  };
  for (final e in meta.entries) {
    db.execute('INSERT INTO meta VALUES (?, ?)', [e.key, e.value]);
  }
  db.execute('VACUUM');
  db.dispose();
  // SQLite stamps the version of the library that last wrote the file into bytes 96-99 of the
  // header. It changes nothing a reader sees, but it made the same sources give different bytes on
  // a laptop and on CI, and the app pins the file by SHA-256. Zero says "not recorded".
  final raf = File(out).openSync(mode: FileMode.append)..setPositionSync(96);
  raf.writeFromSync([0, 0, 0, 0]);
  raf.closeSync();
  stdout.writeln('wrote $out (${(File(out).lengthSync() / 1024).round()} KB)');
}

/// Verse counts per chapter from the KJV in the Bible database; Nave and Torrey cite by the KJV.
List<List<int>> _kjvVersification(String path) {
  if (!File(path).existsSync()) {
    throw StateError('$path not found; run bin/build_db.dart first or pass --bible.');
  }
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    final v11n = [
      for (var b = 1; b <= 66; b++)
        [
          for (final r in db.select(
            "SELECT COUNT(*) AS n FROM verses WHERE translation = 'KJV' AND book = ? "
            'GROUP BY chapter ORDER BY chapter',
            [b],
          ))
            r['n'] as int,
        ],
    ];
    final chapters = v11n.fold<int>(0, (n, b) => n + b.length);
    final verses = v11n.fold<int>(0, (n, b) => n + b.fold<int>(0, (m, c) => m + c));
    if (chapters != 1189 || verses != 31102) {
      throw StateError('$path has $chapters KJV chapters and $verses verses; run build_db first.');
    }
    return v11n;
  } finally {
    db.dispose();
  }
}

String? _arg(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

String _titleCase(String s) => s
    .split(' ')
    .map(
      (w) => w.length <= 3 && w == w.toUpperCase() && !RegExp(r'^[IVX]+$').hasMatch(w)
          ? w.toLowerCase()
          : (w.isEmpty ? w : w[0] + w.substring(1).toLowerCase()),
    )
    .join(' ');

Future<String> _unzip(String dir, String url, String sha) async {
  final zip = File('$dir.zip');
  if (!zip.existsSync()) {
    final r = await http.get(Uri.parse(url));
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode} for $url');
    zip.writeAsBytesSync(r.bodyBytes);
  }
  final got = (await Process.run('shasum', [
    '-a',
    '256',
    zip.path,
  ])).stdout.toString().split(' ').first;
  if (got != sha) {
    throw StateError('SHA-256 mismatch for ${zip.path}: pinned $sha, got $got');
  }
  if (!Directory(dir).existsSync()) {
    final u = await Process.run('unzip', ['-o', '-q', zip.path, '-d', dir]);
    if (u.exitCode != 0) throw StateError('unzip failed: ${u.stderr}');
  }
  return dir;
}
