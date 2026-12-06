// Reads the Explain answer card, and what the sheet listed before it, for ten phrases on ten
// verses, from the real packs, and prints a markdown table plus each card's top.
// Usage: dart run bin/explain_card_check.dart --bible berea.sqlite --topics topics.sqlite
//   --packs dir-with-commentary-core.sqlite-etc [--out report.md]
import 'dart:io';

import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';

String _opt(List<String> args, String name, String fallback) {
  final i = args.indexOf('--$name');
  return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
}

const _cases = <(String, int, int, String)>[
  ('John', 1, 1, 'the Word'),
  ('Genesis', 22, 2, 'your only son'),
  ('Romans', 3, 24, 'redemption'),
  ('Acts', 21, 8, 'the Seven'),
  ('Hebrews', 11, 1, 'faith'),
  ('Exodus', 3, 14, 'I AM'),
  ('Psalms', 23, 1, 'my shepherd'),
  ('Matthew', 5, 3, 'poor in spirit'),
  ('Luke', 2, 7, 'manger'),
  ('1 Samuel', 17, 49, 'sling'),
];

String _cut(String s, [int n = 110]) => s.length > n ? '${s.substring(0, n)}…' : s;

void main(List<String> args) {
  final bible = BibleDb(sqlite3.open(_opt(args, 'bible', 'berea.sqlite'), mode: OpenMode.readOnly));
  bible.attachTopics(_opt(args, 'topics', 'topics.sqlite'));
  final library = CommentaryLibrary();
  final dir = _opt(args, 'packs', '.');
  final installed = <String>[];
  for (final spec in commentaryPackSpecs) {
    final file = '$dir/${spec.fileName}';
    if (File(file).existsSync() && library.open(spec.id, file)) installed.add(spec.id);
  }
  final out = StringBuffer()
    ..writeln('# Explain answer card, ten verses\n')
    ..writeln('Packs read: ${installed.join(', ')}; topics pack; BSB.\n')
    ..writeln('"Before" is the sheet as 0.9.5 opened it. "After" is the card.\n')
    ..writeln(
      '| Verse and words | Before: commentary sentences listed ahead of the Bible-wide lists | Before: Nave/Torrey lines at the top (title only) | After: Nave/Torrey | After: commentary sentences | After: Treasury verses with text | After: Catena writers | After: where it fits |',
    )
    ..writeln('|---|---|---|---|---|---|---|---|');
  final tops = StringBuffer();
  for (final (name, chapter, verse, phrase) in _cases) {
    final ref = Ref(bookFor(name)!, chapter, verse, verse);
    final q = ExplainQuery(phrase);
    final sw = Stopwatch()..start();
    final inBible = explainInBible(bible, q, ref);
    final card = buildExplainCard(
      bible,
      library,
      q,
      ref,
      translation: defaultTranslation,
      entries: inBible.entries,
    );
    final ms = sw.elapsedMilliseconds;
    final old = explainInCommentary(library, q, ref);
    final exactHere = old.here.where((s) => s.exact).length;
    final exactNear = old.nearby.where((s) => s.exact).length;
    final before = exactHere + exactNear + old.elsewhere.length;
    final nave = card.topics.isEmpty
        ? 'none'
        : '${card.guessed ? 'guess: ' : ''}${card.topics.length} (${card.topics.map((t) => t.entry.title).join(' / ')})';
    final tsk = card.treasury.fold<int>(0, (n, t) => n + t.verses.length);
    final fits = card.fits;
    out.writeln(
      '| ${ref.label} "$phrase" | $before | ${inBible.entries.length} | ${_cut(nave, 80)} | ${card.sentences.length} of ${card.sentences.length + card.silent.length} works | $tsk | ${card.writers.length} | '
      '${fits?.sectionTitle ?? 'no heading'}; ${fits?.treasuryBooks.length ?? 0} books by the Treasury, ${fits?.crossBooks.length ?? 0} by cross references |',
    );
    tops
      ..writeln('\n## ${ref.label} "$phrase" ($ms ms)\n')
      ..writeln(
        'Looked for as well: ${card.olderForms.isEmpty ? 'nothing' : card.olderForms.join(', ')}\n',
      );
    if (fits != null) {
      tops.writeln(
        '- Fits: section ${fits.sectionTitle == null ? 'none' : '"${fits.sectionTitle}" ${fits.section?.label}'}; '
        '${fits.chapter.label} chapter ${fits.chapter.chapter} of ${fits.chapters}; book ${fits.bookNumber} of 66; '
        'Treasury ${fits.treasuryRefs} passages in ${fits.treasuryBooks.length} books (${fits.treasuryBooks.take(4).map((b) => '${b.$1.name} ${b.$2}').join(', ')}); '
        'cross references ${fits.crossRefs} in ${fits.crossBooks.length} books; topics ${fits.topics}',
      );
    }
    for (final t in card.topics) {
      tops.writeln(
        '- ${card.guessed ? 'Guess' : 'Nave/Torrey'}: **${t.entry.title}** (${t.entry.source}; ${t.total} passages): '
        '${t.verses.take(3).map((v) => '${v.label}${v.hasWords ? '' : '*'}').join(', ')}',
      );
    }
    for (final s in card.sentences) {
      tops.writeln('- ${s.module}: ${_cut(s.text, 160)}');
    }
    if (card.silent.isNotEmpty) {
      tops.writeln('- No sentence with the words: ${card.silent.join(', ')}');
    }
    for (final t in card.treasury) {
      tops.writeln(
        '- Treasury under "${t.phrase}": ${t.verses.take(5).map((v) => v.label).join('; ')} (${t.total})',
      );
    }
    for (final w in card.writers.take(4)) {
      tops.writeln(
        '- Catena, ${w.voice.name}: ${w.sentence == null ? '(named only)' : _cut(w.sentence!.text, 120)}',
      );
    }
  }
  out
    ..writeln('\n`*` after a verse: the BSB text has not got the words.')
    ..write(tops);
  final path = _opt(args, 'out', '');
  if (path.isEmpty) {
    stdout.write(out);
  } else {
    File(path).writeAsStringSync(out.toString());
    stdout.writeln('wrote $path');
  }
}
