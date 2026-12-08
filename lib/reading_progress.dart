import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notebook_store.dart';

/// How far a reader has got in one reading.
class ReadingMark {
  /// The reading's title when the mark was made, so a mark that outlived a restore onto other
  /// notebooks is not shown against a different reading.
  final String title;

  /// The furthest point reached, 0 to 1.
  final double fraction;
  final bool finished;

  /// When the reading was last opened, in milliseconds since 1970.
  final int opened;
  const ReadingMark(this.title, this.fraction, this.finished, this.opened);
}

/// Where the reader is in each starter reading: how far down, whether it was finished, and which
/// was opened last. Kept on this device only (not in backups), so a restore never claims a
/// reading was read on a phone where it was not.
class ReadingProgress extends ChangeNotifier {
  static const prefsKey = 'readingProgress';

  /// A reading counts as finished from this far down.
  static const finishedAt = 0.95;

  /// The bar and the saved mark move at least this much before they are redrawn or written.
  static const _step = 0.03;

  final SharedPreferences prefs;
  final Map<int, ReadingMark> _marks;

  /// Time source, replaced in tests.
  final int Function() now;

  ReadingProgress(this.prefs, {int Function()? now})
    : now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
      _marks = _load(prefs);

  static Map<int, ReadingMark> _load(SharedPreferences prefs) {
    final raw = prefs.getString(prefsKey);
    if (raw == null) return {};
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final MapEntry(:key, :value) in json.entries)
          ?int.tryParse(key):
            ReadingMark(
              value[0] as String,
              (value[1] as num).toDouble(),
              value[2] == 1,
              value[3] as int,
            ),
      };
    } catch (_) {
      return {};
    }
  }

  void _save() => prefs.setString(
    prefsKey,
    jsonEncode({
      for (final MapEntry(:key, :value) in _marks.entries)
        '$key': [value.title, value.fraction, value.finished ? 1 : 0, value.opened],
    }),
  );

  /// The mark for [r], or null when it was never opened or the mark is for another reading.
  ReadingMark? of(NotebookSource r) {
    final m = _marks[r.id];
    return m != null && m.title == r.title ? m : null;
  }

  bool finished(NotebookSource r) => of(r)?.finished ?? false;

  /// Notes that [r] was opened now.
  void opened(NotebookSource r) {
    final m = of(r);
    _marks[r.id] = ReadingMark(r.title, m?.fraction ?? 0, m?.finished ?? false, now());
    _save();
    notifyListeners();
  }

  /// Records that the reader reached [fraction] of [r]. Never moves back, and a finished
  /// reading stays finished.
  void reached(NotebookSource r, double fraction) {
    final m = of(r);
    final best = (m == null || fraction > m.fraction) ? fraction.clamp(0.0, 1.0) : m.fraction;
    final done = (m?.finished ?? false) || best >= finishedAt;
    if (m != null && done == m.finished && best - m.fraction < _step) return;
    _marks[r.id] = ReadingMark(r.title, best, done, m?.opened ?? now());
    _save();
    notifyListeners();
  }

  /// The reading opened last that is not finished, or null. [source] finds a reading by id and
  /// returns null for one that has been removed.
  NotebookSource? continueReading(NotebookSource? Function(int id) source) {
    final byOpened = _marks.entries.where((e) => !e.value.finished && e.value.opened > 0).toList()
      ..sort((a, b) => b.value.opened.compareTo(a.value.opened));
    for (final e in byOpened) {
      final r = source(e.key);
      if (r != null && r.title == e.value.title) return r;
    }
    return null;
  }
}
