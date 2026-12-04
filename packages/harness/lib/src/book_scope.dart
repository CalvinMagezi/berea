import 'books.dart';
import 'sword.dart' show otBookCount;

/// A run of consecutive books that a search, or a list of a word's uses, is narrowed to: the whole
/// Bible, one testament, or one book. Books are numbered 1 to 66 in Bible order, so a run is two
/// numbers, and a database answers it with a range, not a list.
class BookScope {
  /// The first and last book of the run, as [Book.id].
  final int first;
  final int last;
  const BookScope(this.first, this.last) : assert(first >= 1 && last >= first && last <= 66);

  /// All 66 books.
  const BookScope.whole() : first = 1, last = 66;

  /// Genesis to Malachi.
  const BookScope.oldTestament() : first = 1, last = otBookCount;

  /// Matthew to Revelation.
  const BookScope.newTestament() : first = otBookCount + 1, last = 66;

  /// One book, by [Book.id].
  const BookScope.book(int id) : first = id, last = id;

  bool get isWhole => first == 1 && last == 66;
  bool get isBook => first == last;

  /// The book, when the run is exactly one.
  Book? get singleBook => isBook ? bookById(first) : null;

  bool contains(int book) => book >= first && book <= last;

  /// What the reader sees for it: "Whole Bible", "Old Testament", "New Testament" or a book's name.
  String get label {
    if (isWhole) return 'Whole Bible';
    if (this == const BookScope.oldTestament()) return 'Old Testament';
    if (this == const BookScope.newTestament()) return 'New Testament';
    if (isBook) return bookById(first).name;
    return '${bookById(first).name} to ${bookById(last).name}';
  }

  /// A SQL condition on [column] that keeps only these books, led by " AND " so it can follow a
  /// WHERE clause; empty for the whole Bible. The numbers come from this class, never from a
  /// reader's text.
  String sqlAnd(String column) => isWhole ? '' : ' AND $column BETWEEN $first AND $last';

  @override
  bool operator ==(Object other) =>
      other is BookScope && other.first == first && other.last == last;

  @override
  int get hashCode => Object.hash(first, last);

  @override
  String toString() => 'BookScope($first-$last)';
}
