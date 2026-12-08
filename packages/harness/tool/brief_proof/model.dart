// Levels 1 and 2: a local Ollama model orders the moves and adds joins, or retells paragraphs.
// Whatever it writes passes the checks or is dropped.
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'checks.dart';
import 'data.dart';
import 'moves.dart';
import 'script.dart';

const _ollama = 'http://127.0.0.1:11434';
const _seed = 7;
const _context = 4096;
const _timeout = Duration(minutes: 5);

class Model {
  final String name;
  int calls = 0, tokensIn = 0, tokensOut = 0;
  double seconds = 0;
  int loadedBytes = 0;
  Model(this.name);

  Future<Map<String, dynamic>> ask(String system, String user, Map<String, Object> schema) async {
    final watch = Stopwatch()..start();
    final response = await http
        .post(
          Uri.parse('$_ollama/api/chat'),
          body: jsonEncode({
            'model': name,
            'stream': false,
            'think': false,
            'format': schema,
            'options': {'temperature': 0, 'seed': _seed, 'num_ctx': _context},
            'messages': [
              {'role': 'system', 'content': system},
              {'role': 'user', 'content': user},
            ],
          }),
        )
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw StateError('Ollama ${response.statusCode}: ${response.body}');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    seconds += watch.elapsedMicroseconds / 1e6;
    calls++;
    tokensIn += (body['prompt_eval_count'] as int?) ?? 0;
    tokensOut += (body['eval_count'] as int?) ?? 0;
    try {
      return jsonDecode((body['message'] as Map)['content'] as String) as Map<String, dynamic>;
    } on FormatException {
      return {};
    }
  }

  Future<void> measureMemory() async {
    final body = jsonDecode((await http.get(Uri.parse('$_ollama/api/ps'))).body) as Map;
    for (final m in body['models'] as List) {
      if ((m as Map)['name'] == name) loadedBytes = m['size'] as int;
    }
  }
}

/// What the checks did to one level's model output.
class Tally {
  int emptyJoins = 0;
  int attempts = 0, rejected = 0, unsupportedBefore = 0, unsupportedAfter = 0;
  final byCheck = <String, int>{};
  final log = <Map<String, Object>>[];

  bool judge(String move, String output, Map<String, List<String>> problems) {
    attempts++;
    unsupportedBefore += problems['unsupported']?.length ?? 0;
    if (problems.isEmpty) return true;
    rejected++;
    for (final k in problems.keys) {
      byCheck[k] = (byCheck[k] ?? 0) + 1;
    }
    log.add({'move': move, 'output': output, 'problems': problems});
    return false;
  }

  Map<String, Object> toJson() => {
    'turns_attempted': attempts,
    'empty_joins': emptyJoins,
    'turns_rejected': rejected,
    'fallback_rate': attempts == 0 ? 0 : rejected / attempts,
    'rejected_by_check': byCheck,
    'unsupported_before_checks': unsupportedBefore,
    'unsupported_after_checks': unsupportedAfter,
    'rejections': log,
  };
}

const _directorSystem =
    'You arrange a short two-voice Bible study. Choose the next segment from the list, keeping '
    'roughly the order of the verses. Then write join: one short, plain sentence the first host '
    'says to lead into it, at most fifteen words. Do not use numbers, verse references, quotation '
    'marks, or any name or foreign word that the segment description does not contain. Do not '
    'quote or paraphrase the Bible. Do not explain the passage. Use an empty string if no join is needed.';

/// The moves in the order the model chose, each with its checked join in front.
Future<List<Move>> direct(Model model, Checker checker, List<Move> moves, Tally tally) async {
  final rest = moves.sublist(1, moves.length - 1);
  final out = [moves.first];
  while (rest.isNotEmpty) {
    final comments = out.where((m) => m.kind == 'comment').length;
    final waiting = rest.where((m) => m.kind == 'comment').length;
    final allowed = [
      for (final m in rest)
        if (m.kind != 'recall' || comments >= 2 || waiting == 0) m,
    ];
    final answer = await model.ask(
      _directorSystem,
      'Already played: ${out.map((m) => m.about).join('; ')}\nChoose from:\n'
      '${allowed.map((m) => '- ${m.id}: ${m.about}').join('\n')}',
      {
        'type': 'object',
        'properties': {
          'next': {
            'type': 'string',
            'enum': [for (final m in allowed) m.id],
          },
          'join': {'type': 'string'},
        },
        'required': ['next', 'join'],
      },
    );
    final move = allowed.firstWhere((m) => m.id == answer['next'], orElse: () => allowed.first);
    rest.remove(move);
    out.add(_joined(move, '${answer['join'] ?? ''}'.trim(), checker, tally));
  }
  return [...out, moves.last];
}

Move _joined(Move m, String join, Checker checker, Tally tally) {
  if (join.isEmpty) {
    tally.emptyJoins++;
    return m;
  }
  final problems = {
    ...checker.check(join, '${m.bundle} ${m.about}'),
    if (wordsOf(join).length > maxJoinWords || join.split(sentenceBreak).length > 1)
      'length': ['more than one short sentence'],
  };
  if (!tally.judge(m.id, join, problems)) return m;
  tally.unsupportedAfter += checker.unsupported(join, '${m.bundle} ${m.about}').length;
  final turn = Turn(asker, [Segment('model', join)]);
  return Move(m.id, m.kind, m.verse, m.about, m.bundle, [turn, ...m.turns], comment: m.comment);
}

const _retellSystem =
    'Retell the paragraph from an old Bible commentary as two or three plain spoken sentences. '
    'Say only what the paragraph says. Add no name, number, place, verse reference or quotation. '
    'Do not use quotation marks. Do not quote the Bible. Do not mention the author or yourself.';

/// [moves] with each commentary paragraph retold by the model where the retelling passes.
Future<List<Move>> retell(
  Model model,
  Checker checker,
  Filler fill,
  List<Move> moves,
  Tally tally,
) async {
  final out = <Move>[];
  var used = 0;
  for (final m in moves) {
    final c = m.comment;
    if (c == null) {
      out.add(m);
      continue;
    }
    final answer = await model.ask(_retellSystem, c.exact, {
      'type': 'object',
      'properties': {
        'sentences': {
          'type': 'array',
          'items': {'type': 'string'},
          'minItems': 2,
          'maxItems': 3,
        },
      },
      'required': ['sentences'],
    });
    final sentences = [for (final s in (answer['sentences'] as List?) ?? []) '$s'.trim()];
    final text = sentences.join(' ');
    final problems = {
      ...checker.check(text, c.exact),
      if (sentences.length < 2 || text.split(sentenceBreak).length > 3)
        'length': ['not two or three sentences'],
    };
    if (!tally.judge(m.id, text, problems)) {
      out.add(m);
      continue;
    }
    tally.unsupportedAfter += checker.unsupported(text, c.exact).length;
    out.add(_rewritten(m, c, text, rewriteIntros[used++ % rewriteIntros.length], fill));
  }
  return out;
}

Move _rewritten(Move m, Comment c, String text, String intro, Filler fill) {
  final turns = [
    for (final t in m.turns)
      if (t.segments.any((s) => s.kind == 'commentary'))
        Turn(
          t.host,
          fill.line(
            intro,
            {'author': c.author},
            Segment(
              'rewrite',
              text,
              info: {
                ...t.segments.firstWhere((s) => s.kind == 'commentary').info,
                'original': c.exact,
              },
            ),
          ),
          pause: t.pause,
        )
      else
        t,
  ];
  return Move(m.id, m.kind, m.verse, m.about, m.bundle, turns, comment: c);
}
