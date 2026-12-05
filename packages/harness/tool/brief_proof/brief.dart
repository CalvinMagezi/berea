// Writes the script of a five-minute brief. voice.py speaks it.
// Usage: dart run tool/brief_proof/brief.dart [--refs "Acts 3;Acts 10;Acts 17"] [--data DIR]
//        [--out DIR] [--review FILE] [--models [--model gemma4:e2b]]
//        dart run tool/brief_proof/brief.dart --selftest [--data DIR]
// Level 0 uses no model. Levels 1 and 2 run only with --models.
import 'dart:convert';
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';

import 'checks.dart';
import 'data.dart';
import 'ear.dart';
import 'model.dart';
import 'moves.dart';
import 'review.dart';
import 'script.dart';

String _arg(List<String> args, String name, String fallback) {
  final i = args.indexOf(name);
  return i < 0 || i + 1 >= args.length ? fallback : args[i + 1];
}

Iterable<String> _authoredLines() => [
  for (final pool in [
    openMoves,
    commentatorMoves,
    rangeCommentMoves,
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
  List<String> said(String t) => [for (final w in wordsOf(t)) w.toLowerCase()];
  final misread = [
    for (final m in moves)
      for (final t in m.turns)
        for (final s in t.segments)
          if (s.kind == 'verse' && said(s.speech).join(' ') != said(s.text).join(' '))
            s.info['ref']!,
  ];
  return {
    // LORD and GOD compare without case, so what is checked is the sequence of words voiced.
    'spoken_words_differ': misread,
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
  _lint(lib, moves, level);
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

/// Fails the run when spoken or shown commentary of Level 0 still matches a scaffolding pattern.
void _lint(Library lib, List<Move> moves, int level) {
  if (level != 0) return;
  for (final s in [
    for (final m in moves)
      for (final t in m.turns) ...t.segments,
  ]) {
    if (s.kind != 'commentary') continue;
    final kjv = kjvWordsFor(lib, s.info['ref']!);
    for (final form in [s.text, s.speech]) {
      final hits = lintHits(form, kjv);
      if (hits.isNotEmpty) throw StateError('Scaffolding $hits in ${s.info['ref']}: $form');
    }
  }
}

/// Scaffolding in the commentary of a script already on disk, such as the earlier Level 0.
Map<String, int> _lintFile(Library lib, File script) {
  final total = <String, int>{};
  for (final t in (jsonDecode(script.readAsStringSync()) as Map)['turns'] as List) {
    for (final s in (t as Map)['segments'] as List) {
      if ((s as Map)['kind'] != 'commentary') continue;
      lintHits(
        s['text'] as String,
        kjvWordsFor(lib, s['ref'] as String),
      ).forEach((why, n) => total[why] = (total[why] ?? 0) + n);
    }
  }
  return total;
}

void _selftestEar(Library lib) {
  void expect(bool ok, String what) {
    if (!ok) throw StateError('selftest failed: $what');
  }

  const none = <String>{};
  expect(problemWith('II. The orders given him.', none) != null, 'outline passed');
  expect(problemWith('The rabbins believed it.', none) != null, 'rabbins passed');
  expect(opensBadly('Piety.') != null, 'short opening passed');
  expect(
    opensBadly('Because it was not possible to do so without a great tumult.') != null,
    'dangling',
  );
  expect(
    problemWith('Lo! he stayeth his rough wind on that day.', lib.quoted) != null,
    'reworded KJV passed',
  );
  expect(problemWith('Philostratus, in vit.', none) != null, 'cited work passed');
  expect(!sameThing('Courage', 'courts'), 'courage is not courts');
  expect(problemWith('Da Costa [Four Witnesses] says so.', none) != null, 'bracket passed');
  expect(
    opensBadly('Felt himself a creature who had no good but what he had received.') != null,
    'no subject',
  );
  expect(problemWith('The authorized translation says more.', none) != null, 'version passed');
  expect(!quotesClose('He said, "the first.'), 'open quotation passed');
  for (final fine in const [
    'He was a man above forty years old.',
    'I see that God has respect to character.',
    'The Jews expected a Messiah.',
  ]) {
    expect(problemWith(fine, none) == null, 'refused: $fine ${problemWith(fine, none)}');
  }
  for (final bad in const [
    'Yet for the purposes mentioned above they gave.',
    'Peter opened his mouth (See on the passage).',
    'See Isaiah for this.',
    'This is shown in 4:12 plainly.',
    'The popish writers are dexterous.',
    'Money, offerings, etc. were carried.',
  ]) {
    expect(problemWith(bad, none) != null, 'passed: $bad');
  }
  final kjv = kjvWordsFor(lib, 'Acts 3:16');
  expect(
    stripLemma('Verse 16. And his name. The name of Jesus is here put for him.', kjv) ==
        'The name of Jesus is here put for him.',
    stripLemma('Verse 16. And his name. The name of Jesus is here put for him.', kjv),
  );
  expect(sameThing('Idolatry', 'idols') && sameThing('Lameness', 'lame'), 'stems');
  expect(spotlightGloss('am proclaiming').$1 == 'proclaiming', 'am proclaiming');
  expect(spotlightGloss('and He determined').$1 == 'determined', 'and He determined');
  expect(spotlightGloss('the Athenians').$1 == null, 'gentilic');
  expect(spotlightGloss('is staying').$1 == null, 'staying');
  expect(falling('favoritism,') == 'favoritism.', falling('favoritism,'));
  expect(falling('“Your prayers before God.') == '“Your prayers before God.', 'open quote');
  expect(falling('He said, “Look,”') == 'He said, “Look.', falling('He said, “Look,”'));
  lib.checkFixes();
}

void _selftest(Library lib) {
  void expect(bool ok, String what) {
    if (!ok) throw StateError('selftest failed: $what');
  }

  _selftestEar(lib);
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
  lib.checkFixes();
  if (args.contains('--lint')) {
    stdout.writeln(jsonEncode(_lintFile(lib, File(_arg(args, '--lint', '')))));
    return;
  }
  final briefs = <Brief>[];
  for (final label in _arg(args, '--refs', 'Acts 3;Acts 10;Acts 17').split(';')) {
    final base = '$out/${label.replaceAll(RegExp(r'[ :]'), '-')}';
    final watch = Stopwatch()..start();
    final brief = Brief(lib, RefParser.parse(label).single);
    final moves = brief.level0();
    briefs.add(brief);
    final before = File('$base/level0/script.json');
    final stats = <String, Object>{
      'build_packet_seconds': watch.elapsedMicroseconds / 1e6,
      'dart_peak_rss_bytes': ProcessInfo.maxRss,
      'model': 'none',
      if (before.existsSync()) 'scaffolding_before': _lintFile(lib, before),
      'scaffolding_after': <String, int>{},
      'authors': {for (final c in brief.chosen) c.author}.toList(),
      'excerpt_candidates': brief.candidates,
      'skipped': {
        for (final MapEntry(:key, :value) in brief.skipped.entries)
          key: [for (final s in value) '${s.what}: ${s.why}'],
      },
      'sentences_refused': brief.refused,
      'typo_fixes': [
        for (final f in typoFixes)
          if (f.ref.startsWith('$label:'))
            '${f.ref}: "${f.before}" to "${f.after}", '
                '${brief.chosen.any((c) => c.fixes.contains(f)) ? 'read out' : 'not read out'}. '
                '${f.note}',
      ],
      'pause_table_seconds': pauseTable,
    };
    _write(Directory('$base/level0-ear'), lib, label, 0, moves, stats);
    stdout.writeln(
      '$label: ${brief.chosen.length} excerpts of ${brief.candidates}, '
      '${brief.chosen.map((c) => c.module).join(', ')}',
    );
    if (args.contains('--models')) {
      await _models(lib, label, brief, moves, base, _arg(args, '--model', 'gemma4:e2b'));
    }
  }
  final review = _arg(args, '--review', 'tool/brief_proof/REVIEW.md');
  File(review).writeAsStringSync(reviewMarkdown(briefs));
}

Future<void> _models(
  Library lib,
  String label,
  Brief brief,
  List<Move> moves,
  String base,
  String name,
) async {
  final checker = _checker(lib);
  for (final level in [1, 2]) {
    final model = Model(name);
    final tally = Tally();
    final played = level == 1
        ? await direct(model, checker, moves, tally)
        : await retell(model, checker, brief.fill, moves, tally);
    await model.measureMemory();
    _write(Directory('$base/level$level-ear'), lib, label, level, played, {
      'model': name,
      'model_calls': model.calls,
      'model_tokens_in': model.tokensIn,
      'model_tokens_out': model.tokensOut,
      'model_seconds': model.seconds,
      'model_loaded_bytes': model.loadedBytes,
      'checks': tally.toJson(),
    });
  }
}
