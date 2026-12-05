import 'package:berea_harness/berea_harness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/bible.dart';

void main() {
  if (needsFullDatabase case final why?) {
    test('these tests read the full Bible database', () {}, skip: why);
    return;
  }
  late BibleDb db;
  setUpAll(() => db = BibleDb(sqlite3.open(bibleDbFile().path, mode: OpenMode.readOnly)));
  tearDownAll(() => db.close());

  const romans = 45;

  test('the verses a Hebrew or Greek word is tagged in are narrowed to the scope, like the rest', () {
    final whole = db.searchResult('grace', perGroup: 5000);
    final narrow = db.searchResult('grace', perGroup: 5000, scope: BookScope.book(romans));
    final glossed = narrow.groups.where((g) => g.label.startsWith('Verses with '));
    expect(glossed, isNotEmpty, reason: 'Romans has verses tagged with the Greek for grace');
    for (final g in glossed) {
      expect(g.verses.every((v) => v.book.id == romans), isTrue, reason: g.label);
      final all = whole.groups.firstWhere((w) => w.label == g.label);
      expect(g.total, lessThan(all.total), reason: 'fewer than the whole Bible has');
    }
  });

  test('a scope with none of a word\'s verses leaves that group out', () {
    final r = db.searchResult('grace', perGroup: 5000, scope: BookScope.book(1));
    expect(r.groups.where((g) => g.label.contains('G5485')), isEmpty);
  });
}
