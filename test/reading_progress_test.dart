import 'package:berea/notebook_store.dart';
import 'package:berea/reading_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

NotebookSource source(int id, String title) =>
    NotebookSource(id, 1, SourceKind.text, title, 'starter:x|a|b|c|d|e|f', 1);

void main() {
  late SharedPreferences prefs;
  var clock = 1000;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    clock = 1000;
  });

  ReadingProgress make() => ReadingProgress(prefs, now: () => clock++);

  test('a reading nobody opened has no mark and is not finished', () {
    final p = make();
    expect(p.of(source(1, 'A')), isNull);
    expect(p.finished(source(1, 'A')), isFalse);
    expect(p.continueReading((_) => source(1, 'A')), isNull);
  });

  test('reaching far enough finishes a reading, and it never moves back', () {
    final p = make();
    final a = source(1, 'A');
    p.opened(a);
    p.reached(a, 0.4);
    expect(p.of(a)!.fraction, 0.4);
    expect(p.finished(a), isFalse);
    p.reached(a, 0.2);
    expect(p.of(a)!.fraction, 0.4, reason: 'scrolling back up does not lose progress');
    p.reached(a, 0.97);
    expect(p.finished(a), isTrue);
    p.reached(a, 0.1);
    expect(p.finished(a), isTrue);
  });

  test('small moves are not written or announced', () {
    final p = make();
    final a = source(1, 'A');
    p.opened(a);
    var told = 0;
    p.addListener(() => told++);
    p.reached(a, 0.01);
    p.reached(a, 0.02);
    expect(told, 0);
    p.reached(a, 0.2);
    expect(told, 1);
  });

  test('marks survive a restart', () {
    final a = source(7, 'Seven');
    make()
      ..opened(a)
      ..reached(a, 0.5);
    final again = make();
    expect(again.of(a)!.fraction, 0.5);
    expect(again.of(a)!.finished, isFalse);
  });

  test('a mark for another reading under the same id is ignored', () {
    final p = make()..reached(source(1, 'Old title'), 0.99);
    expect(p.finished(source(1, 'Another reading')), isFalse);
    expect(p.continueReading((_) => source(1, 'Another reading')), isNull);
  });

  test('Continue reading is the last one opened that is not finished, and still there', () {
    final p = make();
    final a = source(1, 'A');
    final b = source(2, 'B');
    final c = source(3, 'C');
    p
      ..opened(a)
      ..opened(b)
      ..opened(c)
      ..reached(c, 1);
    final byId = {1: a, 2: b, 3: c};
    expect(
      p.continueReading(byId.remove),
      same(b),
      reason: 'C is finished, B is the later of A and B',
    );
    expect(p.continueReading((id) => id == 2 ? null : byId[id]), same(a), reason: 'B was removed');
  });

  test('a damaged saved value is dropped, not thrown', () async {
    SharedPreferences.setMockInitialValues({ReadingProgress.prefsKey: '{not json'});
    prefs = await SharedPreferences.getInstance();
    expect(make().of(source(1, 'A')), isNull);
  });
}
