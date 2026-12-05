/// Where one alias points: a topic of Nave's or Torrey's, and optionally one line of it (the line
/// whose heading starts with [line]) or one numbered entry ([sense], counted from 1). A target
/// with neither is the whole topic. Nothing else is stored: the words the reader sees are the
/// author's own.
class AliasTarget {
  final String work;
  final String topic;
  final String? line;
  final int? sense;
  const AliasTarget(this.work, this.topic, {this.line, this.sense});
}

/// Words a reader selects that Nave and Torrey do not file under that name, each pointed at the
/// topic or line that does. [phrases] are spelled as `explainTokens` reads them (lower case, no
/// "the", "'s" dropped, hyphens as spaces). [books] limits the alias to those book ids; empty
/// means every book. With [byVerse] and several targets, the ones that cite the verse
/// being read are shown, else all of them, marked as a choice.
class ExplainAlias {
  final List<String> phrases;
  final Set<int> books;
  final List<AliasTarget> targets;
  final bool byVerse;
  const ExplainAlias(
    this.phrases,
    this.targets, {
    this.books = const {},
    this.byVerse = false,
  });
}

final _nt = {for (var b = 40; b <= 66; b++) b};
final _afterGospels = {for (var b = 44; b <= 66; b++) b};

/// Written by hand; every target is checked against the real pack by the test
/// `explain aliases all point at lines the pack has`.
final explainAliases = <ExplainAlias>[
  // Groups of people by number.
  ExplainAlias(
    ['seven', 'seven men'],
    [AliasTarget('Nave', 'Deacon', line: 'Selected by the people')],
    books: {44},
  ),
  ExplainAlias(
    ['twelve', 'eleven'],
    [AliasTarget('Nave', 'Apostles', line: 'Names of')],
    books: _nt,
  ),
  ExplainAlias(
    ['seventy', 'seventy two'],
    [AliasTarget('Nave', 'Seventy', line: 'The seventy disciples')],
    books: _nt,
  ),
  // Group names the pack files under another word.
  ExplainAlias(
    ['hellenist', 'hellenistic jew', 'grecian jew', 'greek speaking jew'],
    [AliasTarget('Nave', 'Deacon', line: 'Selected by the people')],
    books: {44},
  ),
  ExplainAlias(
    ['tax collector', 'tax gatherer'],
    [AliasTarget('Nave', 'Publicans'), AliasTarget('Torrey', 'Publicans')],
  ),
  ExplainAlias(
    ['way'],
    [AliasTarget('Nave', 'way', line: 'Doctrines taught by Christ')],
    books: {44},
  ),
  ExplainAlias(
    [
      'lord brother',
      'brother of lord',
      'brothers of lord',
      'brother of jesus',
      'brothers of jesus',
      'jesus brother',
    ],
    [
      AliasTarget('Nave', 'James', sense: 3),
      AliasTarget('Nave', 'Judas (jude)', sense: 2),
      AliasTarget('Nave', 'Simon', sense: 3),
    ],
    byVerse: true,
  ),
  // Offices.
  ExplainAlias(
    ['high priest'],
    [AliasTarget('Nave', 'Priest', line: 'HIGH PRIEST')],
  ),
  ExplainAlias(
    ['overseer', 'bishop'],
    [AliasTarget('Nave', 'Bishop', line: '(An overseer')],
    books: _afterGospels,
  ),
  ExplainAlias(
    ['elder'],
    [
      AliasTarget('Nave', 'Elder', line: 'IN THE CHRISTIAN CHURCH'),
      AliasTarget('Nave', 'Elder', line: 'IN THE MOSAIC SYSTEM'),
    ],
    books: _afterGospels,
    byVerse: true,
  ),
  ExplainAlias(
    ['proconsul', 'deputy'],
    [AliasTarget('Nave', 'Sergius Paulus'), AliasTarget('Nave', 'Gallio')],
    books: {44},
    byVerse: true,
  ),
  ExplainAlias(
    ['governor'],
    [
      AliasTarget('Nave', 'Pilate, Pontius'),
      AliasTarget('Nave', 'Felix'),
      AliasTarget('Nave', 'Festus'),
    ],
    books: _nt,
    byVerse: true,
  ),
  // People who go by two names.
  ExplainAlias(
    ['philip evangelist'],
    [AliasTarget('Nave', 'Philip', sense: 3)],
  ),
  // Places and things named another way.
  ExplainAlias(
    [
      'lake of gennesaret',
      'sea of galilee',
      'lake of galilee',
      'sea of tiberias',
    ],
    [
      AliasTarget('Torrey', 'Galilee', line: 'Lake of Gennesaret'),
      AliasTarget('Nave', 'Tiberias', sense: 2),
    ],
  ),
  ExplainAlias(
    ['first day of week'],
    [AliasTarget('Nave', 'Sabbath')],
    books: _nt,
  ),
];
