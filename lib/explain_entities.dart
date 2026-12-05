import 'package:berea_harness/berea_harness.dart';

/// One entry of a reference table that names the phrase: a person, place or title, with the
/// table it comes from, the rule that tied it to the phrase, and the passage it points to.
class EntityMatch {
  /// The entry's own heading, as its source prints it.
  final String title;

  /// The named source the entry is read from.
  final String source;

  /// The exact rule that matched, in a line a reader can check: "the heading is the phrase".
  final String rule;

  /// The passage the entry points to.
  final Ref target;
  const EntityMatch({
    required this.title,
    required this.source,
    required this.rule,
    required this.target,
  });
}

/// Finds the entries that name [phrase], read on [verse]. A lookup answers only with entries a
/// table holds; it never writes one.
typedef EntityLookup = List<EntityMatch> Function(String phrase, Ref verse);
