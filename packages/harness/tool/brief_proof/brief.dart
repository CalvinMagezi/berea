// Writes the script of a five-minute brief at three levels. voice.py speaks them.
// Usage: dart run tool/brief_proof/brief.dart --ref "Acts 3" [--data DIR] [--out DIR]
//        [--model gemma4:e2b] [--tag NAME]
//        dart run tool/brief_proof/brief.dart --selftest [--data DIR]
import 'dart:convert';
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';

import 'checks.dart';
import 'data.dart';
import 'model.dart';
import 'moves.dart';
import 'script.dart';

String _arg(List<String> args, String name, String fallback) {
  final i = args.indexOf(name);
  return i < 0 || i + 1 >= args.length ? fallback : args[i + 1];
}

Iterable<String> _authoredLines() => [
  for (final pool in [
    openMoves,
    commentatorMoves,
    wordMoves,
    crossMoves,
    topicMoves,
    recallMoves,
    closeMoves,
  ])
    for (final variant in pool)
      for (final (_, line) in variant) line,
  ...rewriteIntros,
  ...interjections,
];

Checker _checker(Library lib) => Checker.load(
  [
    for (final r in lib.db.db.select("SELECT text FROM verses WHERE translation = 'BSB'"))
      r['text'] as String,
  ],
  [for (final r in lib.db.db.select('SELECT translit FROM lexicon')) r['translit'] as String],
);

/// Every spoken verse compared with the BSB, halves rejoined.
Map<String, Object> _verbatim(Library lib, List<Move> moves) {
  var checked = 0;
  final wrong = <String>[];
  final halves = <String, List<String>>{};
  for (final s in [
    for (final m in moves)
      for (final t in m.turns) ...t.segments,
  ]) {
    if (s.kind != 'verse') continue;
    final ref = s.info['ref']!;
    if (s.info['half'] != null) {
      halves.putIfAbsent(ref, () => []).add(s.text);
      continue;
    }
    checked++;
    if (s.text != lib.verseText(RefParser.parse(ref).single)) wrong.add(ref);
  }
  for (final MapEntry(key: ref, value: parts) in halves.entries) {
    checked++;
    if (parts.join(' ') != lib.verseText(RefParser.parse(ref).single)) wrong.add(ref);
  }
  return {
    'verses_checked': checked,
    'wrong': wrong,
    // The voice gets LORD as Lord, GOD as God and a dash as a comma; these verses differ so.
    'spoken_form_differs': [
      for (final m in moves)
        for (final t in m.turns)
          for (final s in t.segments)
            if (s.kind == 'verse' && s.speech != s.text) s.info['ref']!,
    ],
    'verbatim_percent': checked == 0 ? 0 : 100 * (checked - wrong.length) / checked,
  };
}

void _write(
  Directory dir,
  Library lib,
  String ref,
  int level,
  List<Move> moves,
  Map<String, Object> stats,
) {
  dir.createSync(recursive: true);
  final modules = {
    for (final m in moves)
      if (m.comment != null) m.comment!.module,
  };
  if (!authors.keys.toSet().containsAll(modules)) throw StateError('Unlisted source: $modules');
  File('${dir.path}/script.json').writeAsStringSync(
    const JsonEncoder.withIndent(' ').convert({
      'ref': ref,
      'level': level,
      'moves': [for (final m in moves) m.id],
      'turns': [
        for (final m in moves)
          for (final t in m.turns) t.toJson(m.id),
      ],
      'stats': {
        ...stats,
        'scripture': _verbatim(lib, moves),
        'commentary_modules': modules.toList(),
      },
    }),
  );
}

void _selftest(Library lib) {
  void expect(bool ok, String what) {
    if (!ok) throw StateError('selftest failed: $what');
  }

  expect(authoredProblems(_authoredLines()).isEmpty, authoredProblems(_authoredLines()).join('\n'));
  final c = _checker(lib);
  const source = 'Peter healed the lame man at the gate. He had nothing to give.';
  expect(
    c.check('Peter had nothing to give the lame man.', source).isEmpty,
    'clean sentence rejected',
  );
  expect(c.check('Next we hear about the man.', source).isEmpty, 'plain opener rejected');
  for (final bad in const [
    'Mark arrived.',
    'Ruth stayed at the gate.',
    'Then Ṣadoq arrived.',
    'He had one thing to give.',
    'Thousands saw the man.',
    'He had ４０ years.',
    'He said ‹rise› to him.',
    'The man heard of agape at the gate.',
    'Peter healed him in chapter three.',
  ]) {
    expect(c.check(bad, source).isNotEmpty, 'passed: $bad');
  }
  expect(c.check('Then Paul arrived.', source).containsKey('unsupported'), 'new name passed');
  expect(
    c.check('Paul arrived at the gate.', source).containsKey('unsupported'),
    'first-word name passed',
  );
  expect(
    c.check('He waited forty years.', source).containsKey('unsupported'),
    'number word passed',
  );
  expect(c.check('He waited 40 years.', source).containsKey('unsupported'), 'digits passed');
  expect(c.check('Luke 5:1 tells it.', source).containsKey('reference'), 'reference passed');
  expect(c.check('He said "rise" to him.', source).containsKey('quotation'), 'quotation passed');
  expect(c.check('The word is agapē here.', source).containsKey('unsupported'), 'translit passed');
  final verse = lib.verseText(RefParser.parse('Acts 3:6').single);
  expect(c.check(verse, source).containsKey('scripture wording'), 'verse text passed');
  final (a, b) = halves(verse);
  expect('$a $b' == verse && a.isNotEmpty && b.isNotEmpty, 'halves do not rejoin');
  expect(
    spoken('Comp. Acts 4:10.') == 'Compare Acts chapter 4, verse 10.',
    spoken('Comp. Acts 4:10.'),
  );
  stdout.writeln('selftest ok: ${_authoredLines().length} authored lines');
}

Future<void> main(List<String> args) async {
  final home = Platform.environment['HOME']!;
  final out = _arg(args, '--out', '$home/Documents/berea-proof-out');
  final lib = Library.open(_arg(args, '--data', '$out/data'));
  if (args.contains('--selftest')) return _selftest(lib);
  final label = _arg(args, '--ref', 'Acts 3');
  final chapter = RefParser.parse(label).single;
  final name = _arg(args, '--model', 'gemma4:e2b');
  final tag = _arg(args, '--tag', '');
  final base = '$out/${label.replaceAll(RegExp(r'[ :]'), '-')}';

  var watch = Stopwatch()..start();
  final brief = Brief(lib, chapter);
  final moves = brief.level0();
  final buildSeconds = watch.elapsedMicroseconds / 1e6;
  Map<String, Object> build() => {
    'build_packet_seconds': buildSeconds,
    'dart_peak_rss_bytes': ProcessInfo.maxRss,
  };
  _write(Directory('$base/level0'), lib, label, 0, moves, {...build(), 'model': 'none'});

  watch = Stopwatch()..start();
  final checker = _checker(lib);
  final checkerSeconds = watch.elapsedMicroseconds / 1e6;
  for (final level in [1, 2]) {
    final model = Model(name);
    final tally = Tally();
    final played = level == 1
        ? await direct(model, checker, moves, tally)
        : await retell(model, checker, brief.fill, moves, tally);
    await model.measureMemory();
    _write(Directory('$base/level$level$tag'), lib, label, level, played, {
      ...build(),
      'checker_load_seconds': checkerSeconds,
      'model': name,
      'model_calls': model.calls,
      'model_tokens_in': model.tokensIn,
      'model_tokens_out': model.tokensOut,
      'model_seconds': model.seconds,
      'model_loaded_bytes': model.loadedBytes,
      'checks': tally.toJson(),
    });
    stdout.writeln(
      '$label level $level: ${tally.rejected}/${tally.attempts} rejected, ${model.seconds.toStringAsFixed(1)} s',
    );
  }
}
