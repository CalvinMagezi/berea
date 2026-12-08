import 'dart:convert';

import 'package:flutter/services.dart';

import 'app_state.dart';
import 'notebook_store.dart';

/// The asset the starter notebooks ship in, built by `tool/build_starter_notebooks.py` from
/// CCEL's files. Each reading in it is one division of a work, exactly as CCEL prints it.
const starterAsset = 'assets/starter_notebooks.json';

/// A starter notebook's readings carry their source in the reading's origin, which begins with
/// this word, so a notebook made from it is found again and each reading shows who wrote it.
const starterOriginPrefix = 'starter:';

/// One quoted division of a work, with who wrote it and where the text came from.
class StarterReading {
  final String title;
  final String author;
  final String years;
  final String era;
  final String work;
  final String section;
  final String translation;
  final String source;
  final String url;
  final String text;
  const StarterReading({
    required this.title,
    required this.author,
    required this.years,
    required this.era,
    required this.work,
    required this.section,
    required this.translation,
    required this.source,
    required this.url,
    required this.text,
  });

  factory StarterReading.fromJson(Map<String, Object?> j) => StarterReading(
    title: j['title']! as String,
    author: j['author']! as String,
    years: j['years']! as String,
    era: j['era']! as String,
    work: j['work']! as String,
    section: j['section']! as String,
    translation: j['translation']! as String,
    source: j['source']! as String,
    url: j['url']! as String,
    text: j['text']! as String,
  );
}

/// A notebook made before the app was installed: Bible passages from the reader's own
/// translation, then quoted readings from named works.
class StarterNotebook {
  final String id;
  final String title;

  /// What is in it and who chose it, in one sentence each. Written by the maintainer.
  final String about;
  final String selector;

  /// Bible references, shown in the reader's translation.
  final List<String> passages;
  final List<StarterReading> readings;
  const StarterNotebook({
    required this.id,
    required this.title,
    required this.about,
    required this.selector,
    required this.passages,
    required this.readings,
  });

  factory StarterNotebook.fromJson(Map<String, Object?> j) => StarterNotebook(
    id: j['id']! as String,
    title: j['title']! as String,
    about: j['about']! as String,
    selector: j['selector']! as String,
    passages: [for (final p in j['passages']! as List) p as String],
    readings: [
      for (final r in j['readings']! as List) StarterReading.fromJson(r as Map<String, Object?>),
    ],
  );

  /// The authors, in the order of the readings.
  List<String> get authors => {for (final r in readings) r.author}.toList();

  /// "Medieval", "Early church", or both when a notebook mixes them.
  String get eraLabel => {for (final r in readings) eraName(r.era)}.join(' and ');

  /// Size of the readings' text as the reader would count it, for the card.
  int get characters => readings.fold(0, (n, r) => n + r.text.length);
}

/// The era as a heading: "Early church", "Medieval".
String eraName(String era) => era.isEmpty ? era : era[0].toUpperCase() + era.substring(1);

/// What the era says about the writer, in the words a reader needs to place them.
String eraNote(String era) => switch (era) {
  'medieval' => 'Medieval theologian, not one of the early Fathers.',
  'early church' => 'Early church writer.',
  _ => '',
};

/// Reads the starter notebooks out of [json].
List<StarterNotebook> parseStarterNotebooks(String json) {
  final root = jsonDecode(json) as Map<String, Object?>;
  if (root['version'] != 1) throw const FormatException('Unknown starter notebook file.');
  return [
    for (final n in root['notebooks']! as List) StarterNotebook.fromJson(n as Map<String, Object?>),
  ];
}

/// Loads the bundled starter notebooks; tests replace it to avoid the asset bundle.
Future<List<StarterNotebook>> Function() starterNotebooksLoader = () async =>
    parseStarterNotebooks(await rootBundle.loadString(starterAsset));

/// Where a stored reading came from, read back from its origin.
class StarterOrigin {
  final String notebookId;
  final String author;
  final String years;
  final String era;
  final String section;
  final String translation;
  final String url;
  const StarterOrigin({
    required this.notebookId,
    required this.author,
    required this.years,
    required this.era,
    required this.section,
    required this.translation,
    required this.url,
  });

  static const _separator = '|';

  String get encoded => [
    '$starterOriginPrefix$notebookId',
    author,
    years,
    era,
    section,
    translation,
    url,
  ].join(_separator);

  /// Null for any origin that a starter notebook did not write.
  static StarterOrigin? parse(String origin) {
    if (!origin.startsWith(starterOriginPrefix)) return null;
    final f = origin.split(_separator);
    if (f.length != 7) return null;
    return StarterOrigin(
      notebookId: f[0].substring(starterOriginPrefix.length),
      author: f[1],
      years: f[2],
      era: f[3],
      section: f[4],
      translation: f[5],
      url: f[6],
    );
  }

  /// "Thomas Aquinas · Medieval", for a list.
  String get shortLabel => '$author · ${eraName(era)}';
}

/// Where a starter reading sits in its work, cut at the source's own punctuation so that nothing
/// is reworded: "I-II, Q. 62, Art. 1: Whether there are any theological virtues?" in
/// "Summa Theologiae" is part "I-II, Q. 62", locator "Art. 1" and the question; "chapters 8 to 11
/// (Our Father)" has no part, the locator "chapters 8 to 11" and the heading "Our Father".
class ReadingPlace {
  final String work;
  final String part;
  final String locator;
  final String heading;
  const ReadingPlace({
    required this.work,
    required this.part,
    required this.locator,
    required this.heading,
  });
}

/// Reads a stored reading's [title] and the [section] its origin keeps. The work is the title
/// without ", section".
ReadingPlace readingPlace(String title, String section) {
  final suffix = ', $section';
  final work = title.endsWith(suffix) && title.length > suffix.length
      ? title.substring(0, title.length - suffix.length)
      : title;
  var part = '';
  var locator = section;
  var heading = '';
  final colon = section.indexOf(': ');
  if (colon >= 0) {
    heading = section.substring(colon + 2);
    final head = section.substring(0, colon);
    final comma = head.lastIndexOf(', ');
    if (comma >= 0) {
      part = head.substring(0, comma);
      locator = head.substring(comma + 2);
    } else {
      locator = head;
    }
  } else if (RegExp(r'^(.*?) \((.*)\)$').firstMatch(section) case final m?) {
    locator = m[1]!;
    heading = m[2]!;
  }
  return ReadingPlace(work: work, part: part, locator: locator, heading: heading);
}

/// The notebook already made from [starter], or null. Found by what its readings say, so a
/// renamed notebook is still found.
Notebook? starterNotebookMade(AppState s, StarterNotebook starter) {
  for (final n in s.notebooks.notebooks()) {
    for (final r in s.notebooks.sources(n.id)) {
      if (StarterOrigin.parse(r.origin)?.notebookId == starter.id) return n;
    }
  }
  return null;
}

/// The ids of the starter notebooks the reader has already added, found in one pass.
Set<String> addedStarterIds(AppState s) => {
  for (final n in s.notebooks.notebooks())
    for (final r in s.notebooks.sources(n.id)) ?StarterOrigin.parse(r.origin)?.notebookId,
};

/// Makes [starter] a notebook of the reader's own, or opens the one made before: its Bible
/// passages in the reader's translation, then each reading. Returns the notebook's id. The
/// reader can add to it, rename it or delete it like any other.
Future<int> addStarterNotebook(AppState s, StarterNotebook starter) async {
  final made = starterNotebookMade(s, starter);
  if (made != null) return made.id;
  final id = s.notebooks.createNotebook(starter.title);
  for (final reference in starter.passages) {
    final passage = passageSource(s.db, reference, s.settings.translation);
    if (passage != null) await s.notebooks.addSource(id, passage);
  }
  for (final r in starter.readings) {
    await s.notebooks.addSource(
      id,
      SourceRequest(
        SourceKind.text,
        r.title,
        origin: StarterOrigin(
          notebookId: starter.id,
          author: r.author,
          years: r.years,
          era: r.era,
          section: r.section,
          translation: r.translation,
          url: r.url,
        ).encoded,
        text: r.text,
      ),
    );
  }
  s.touch();
  return id;
}
