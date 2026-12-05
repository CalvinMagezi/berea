// Measures the Explain lookup against a hand-written list of phrases, each with the passages a
// careful reader would want and the topics that count as the right one. Prints a table and writes
// the per-phrase detail as JSON.
// Usage: dart run bin/explain_check.dart --topics topics.sqlite --gold gold.json [--out report.json]
import 'dart:convert';
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';

String _opt(List<String> args, String name, String fallback) {
  final i = args.indexOf('--$name');
  return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
}

bool _overlap(TopicRef r, List<dynamic> g) {
  if (r.book != g[0]) return false;
  final gc = g[1] as int, gv1 = g[2] as int, gv2 = g[3] as int;
  if (gc < r.chapter || gc > r.chapterEnd) return false;
  if (r.verse == 0) return true;
  if (gc == r.chapter && gv2 < r.verse) return false;
  if (gc == r.chapterEnd && gv1 > r.verseEnd) return false;
  return true;
}

bool _hits(Iterable<TopicRef> refs, List<dynamic> gold) =>
    refs.any((r) => gold.any((g) => _overlap(r, g as List<dynamic>)));

const arms = <String, ExplainOptions>{
  'A name only': ExplainOptions(
    aliases: false,
    seeLinks: false,
    senses: false,
    verseLines: false,
  ),
  'A+ with See links': ExplainOptions(
    aliases: false,
    senses: false,
    verseLines: false,
  ),
  'B numbered entries and verse lines': ExplainOptions(aliases: false),
  'C with Berea aliases': ExplainOptions(),
};

void main(List<String> args) {
  final raw = sqlite3.openInMemory();
  final db = BibleDb(raw);
  if (!db.attachTopics(_opt(args, 'topics', 'topics.sqlite'))) {
    stderr.writeln('no topics pack');
    exit(2);
  }
  final gold =
      (jsonDecode(File(_opt(args, 'gold', 'gold.json')).readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
  final noVerse = args.contains('--no-verse');
  final report = <String, dynamic>{};
  final summary = <String, Map<String, int>>{};
  for (final MapEntry(key: arm, value: opt) in arms.entries) {
    final rows = <Map<String, dynamic>>[];
    final count = <String, int>{};
    for (final g in gold) {
      final entries = explainPhrase(
        db,
        g['phrase'] as String,
        book: noVerse ? null : g['book'],
        chapter: noVerse ? null : g['chapter'],
        verse: noVerse ? null : g['verse'],
        options: opt,
      );
      final goldRefs = g['refs'] as List<dynamic>;
      final goldTopics = [
        for (final t in g['topics'] as List<dynamic>)
          (t as String).toLowerCase(),
      ];
      var hitEntries = 0, topicEntries = 0, strict = 0;
      for (final e in entries) {
        final lines = db.topicLines(e.topicId);
        final topicName = e.title.split(':').first.toLowerCase();
        final topicRight = goldTopics.any(
          (t) =>
              topicName == t ||
              topicName.startsWith('$t (') ||
              topicName.startsWith('$t,'),
        );
        if (e.firstLine >= 0) {
          final section = [
            for (var i = e.firstLine; i <= e.lastLine && i < lines.length; i++)
              ...lines[i].refs,
          ];
          if (_hits(section, goldRefs)) {
            hitEntries++;
          } else if (topicRight) {
            topicEntries++;
          }
          if (_hits(e.refs, goldRefs)) strict++;
        } else {
          final name = e.title.toLowerCase();
          final right = goldTopics.isEmpty
              ? lines.any((l) => _hits(l.refs, goldRefs))
              : goldTopics.any(
                  (t) =>
                      name == t ||
                      name.startsWith('$t (') ||
                      name.startsWith('$t,'),
                );
          if (right) topicEntries++;
        }
      }
      String outcome;
      if (entries.isEmpty) {
        outcome = g['none_ok'] == true ? 'ok none' : 'none';
      } else if (g['none_ok'] == true) {
        outcome = 'wrong';
      } else if (hitEntries > 0 && !entries.any((e) => e.ambiguous)) {
        outcome = 'resolved';
      } else if (hitEntries > 0) {
        outcome = 'listed';
      } else if (topicEntries > 0) {
        outcome = 'topic only';
      } else {
        outcome = 'wrong';
      }
      count[outcome] = (count[outcome] ?? 0) + 1;
      final noisy = entries.length - hitEntries - topicEntries;
      if (noisy > 0 && outcome != 'wrong') {
        count['with stray entries'] = (count['with stray entries'] ?? 0) + 1;
      }
      rows.add({
        'phrase': g['phrase'],
        'verse': g['verseLabel'],
        'kind': g['kind'],
        'outcome': outcome,
        'strictLanding': strict > 0,
        'entries': [
          for (final e in entries)
            {
              'title': e.title,
              'source': e.source,
              'rule': e.rule,
              'target': e.target == null ? null : topicRefLabel(e.target!),
              'ambiguous': e.ambiguous,
            },
        ],
      });
    }
    report[arm] = rows;
    summary[arm] = count;
  }
  // Which of the phrases C resolves or lists could not be read without an alias?
  final b = (report['B numbered entries and verse lines'] as List)
      .cast<Map<String, dynamic>>();
  final c = (report['C with Berea aliases'] as List)
      .cast<Map<String, dynamic>>();
  bool good(String o) =>
      o == 'resolved' || o == 'listed' || o == 'topic only' || o == 'ok none';
  final needAlias = [
    for (var i = 0; i < c.length; i++)
      if (good(c[i]['outcome'] as String) &&
          (!good(b[i]['outcome'] as String) ||
              (b[i]['outcome'] == 'topic only' &&
                  c[i]['outcome'] == 'resolved')))
        '${c[i]['phrase']} @ ${c[i]['verse']}: ${b[i]['outcome']} -> ${c[i]['outcome']}',
  ];
  report['needAlias'] = needAlias;
  report['summary'] = summary;
  final outs = {
    'resolved',
    'listed',
    'topic only',
    'ok none',
    'wrong',
    'none',
    'with stray entries',
  };
  stdout.writeln('${gold.length} phrases');
  stdout.writeln(
    '${'arm'.padRight(38)}${outs.map((o) => o.padLeft(18)).join()}',
  );
  for (final MapEntry(key: arm, value: n) in summary.entries) {
    stdout.writeln(
      '${arm.padRight(38)}${outs.map((o) => '${n[o] ?? 0}'.padLeft(18)).join()}',
    );
  }
  final clock = Stopwatch()..start();
  var lookups = 0;
  for (var rep = 0; rep < 20; rep++) {
    for (final g in gold) {
      explainPhrase(
        db,
        g['phrase'] as String,
        book: g['book'],
        chapter: g['chapter'],
        verse: g['verse'],
      );
      lookups++;
    }
  }
  final perLookup = (clock.elapsedMicroseconds / lookups / 1000);
  stdout.writeln(
    'lookup: ${perLookup.toStringAsFixed(2)} ms each over $lookups lookups (index built once)',
  );
  report['msPerLookup'] = perLookup;
  final o = _opt(args, 'out', '');
  if (o.isNotEmpty) {
    File(
      o,
    ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
  }
}
