import 'verse_paragraph.dart';

/// One of the writers Aquinas gathers in the Catena Aurea, under the name the Catena's own list of
/// authors gives, with the date that list prints beside it where it has one.
class CatenaVoice {
  final String id;
  final String name;

  /// As the Catena's list of authors prints it ("A.D. 398"); null where that list has no date.
  final String? date;
  const CatenaVoice(this.id, this.name, [this.date]);

  @override
  bool operator ==(Object other) => other is CatenaVoice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

enum CatenaKind {
  /// Before the first named writer: the verse as the Catena prints it.
  lead,

  /// A passage from a named writer.
  quotation,

  /// The Catena's own words joining one passage of the Gospel to the next ("It goes on:").
  link,
}

/// One piece of a Catena Aurea entry, as the Catena prints it.
class CatenaPart {
  final CatenaKind kind;

  /// The writer, for a [CatenaKind.quotation] whose label names one the Catena's list gives.
  final CatenaVoice? voice;

  /// The label before the colon, as printed: "Chrys., Hom. in Matt., Hom. ii". Null for a lead.
  final String? label;
  final String text;
  const CatenaPart(this.kind, this.voice, this.label, this.text);

  CatenaPart _more(String line) => CatenaPart(kind, voice, label, '$text\n$line');
}

/// Each name a label can start with, as written in the Catena after its full stops and capitals
/// are removed, and the writer it names. A longer name is tried first, so "Gregory Naz." is not
/// "Gregory", and "Chrysol." is not "Chrys.".
const _aliases = <String, CatenaVoice>{
  'origen': _origen,
  'origin': _origen,
  'pseudo-origen': CatenaVoice('pseudo-origen', 'Pseudo-Origen'),
  'cyprian': CatenaVoice('cyprian', 'Cyprian', 'A.D. 248'),
  'eusebius': _eusebius,
  'euseb': _eusebius,
  'athanasius': _athanasius,
  'athan': _athanasius,
  'pseudo-athanasius': CatenaVoice('pseudo-athanasius', 'Pseudo-Athanasius'),
  'pseudo-athan': CatenaVoice('pseudo-athanasius', 'Pseudo-Athanasius'),
  'pseudo-dionysius': _dionysius,
  'dionysius': _dionysius,
  'dionys': _dionysius,
  'hilary': _hilary,
  'hil': _hilary,
  'gregory naz': _nazianzen,
  'gregory nazianzen': _nazianzen,
  'gregory of nazianzus': _nazianzen,
  'gregory nyss': _nyssa,
  'gregory nyssa': _nyssa,
  'gregory of nyssa': _nyssa,
  'gregory': _gregory,
  'greg': _gregory,
  'ambrose': CatenaVoice('ambrose', 'Ambrose', 'A.D. 374'),
  'ambrosiaster': CatenaVoice('ambrosiaster', 'Ambrosiaster'),
  'jerome': CatenaVoice('jerome', 'Jerome', 'A.D. 378'),
  'pseudo-jerome': CatenaVoice('pseudo-jerome', 'Pseudo-Jerome'),
  'nemesius': CatenaVoice('nemesius', 'Nemesius', 'A.D. 380'),
  'augustine': _augustine,
  'aug': _augustine,
  'pseudo-augustine': _pseudoAugustine,
  'pseudo-aug': _pseudoAugustine,
  'psuedo-aug': _pseudoAugustine,
  'chrysostom': _chrysostom,
  'chrys': _chrysostom,
  'chyrs': _chrysostom,
  'john chrysostom': _chrysostom,
  'pseudo-chrysostom': _pseudoChrysostom,
  'pseudo-chrys': _pseudoChrysostom,
  'pseudo-chyrs': _pseudoChrysostom,
  'psuedo-chrys': _pseudoChrysostom,
  'cyril': _cyril,
  'cyril of alexandria': _cyril,
  'maximus': _maximus,
  'max': _maximus,
  'cassian': CatenaVoice('cassian', 'Cassian', 'A.D. 424'),
  'chrysologus': _chrysologus,
  'chrysol': _chrysologus,
  'peter chrysologus': _chrysologus,
  'severianus chrysologus': CatenaVoice('severianus-chrysologus', 'Severianus Chrysologus'),
  'severianus': CatenaVoice('severianus', 'Severianus'),
  'council of ephesus': _ephesus,
  'the council of ephesus': _ephesus,
  'ex gestis concilii ephesini': _ephesus,
  'second council of constantinople': CatenaVoice(
    'second-constantinople',
    'Second Council of Constantinople',
  ),
  'theodotus': _theodotus,
  'theod': _theodotus,
  'leo': _leo,
  'pope leo': _leo,
  'gennadius': CatenaVoice('gennadius', 'Gennadius', 'A.D. 495'),
  'isidore of pelusium': CatenaVoice('isidore-pelusium', 'Isidore of Pelusium'),
  'isidore': _isidore,
  'isid': _isidore,
  'bede': CatenaVoice('bede', 'Bede', 'A.D. 700'),
  'john of damascus': _damascene,
  'damascenus': _damascene,
  'damascene': _damascene,
  'damas': _damascene,
  'damasc': _damascene,
  'rabanus': _rabanus,
  'rabanus maurus': _rabanus,
  'raban': _rabanus,
  'haymo': _haymo,
  'ilaymo': _haymo,
  'remigius': _remigius,
  'remig': _remigius,
  'paschasius': CatenaVoice('paschasius', 'Paschasius Radbertus', 'A.D. 850'),
  'lanfranc': CatenaVoice('lanfranc', 'Lanfranc', 'A.D. 1080'),
  'anselm': CatenaVoice('anselm', 'Anselm', 'A.D. 1093'),
  'basil': CatenaVoice('basil', 'Basil'),
  'pseudo-basil': CatenaVoice('pseudo-basil', 'Pseudo-Basil'),
  'theophylact': CatenaVoice('theophylact', 'Theophylact'),
  'theophyl': CatenaVoice('theophylact', 'Theophylact'),
  'alcuin': CatenaVoice('alcuin', 'Alcuin'),
  'titus of bostra': CatenaVoice('titus', 'Titus of Bostra'),
  'titus': CatenaVoice('titus', 'Titus of Bostra'),
  'didymus': CatenaVoice('didymus', 'Didymus'),
  'epiphanius': CatenaVoice('epiphanius', 'Epiphanius'),
  'faustus': CatenaVoice('faustus', 'Faustus'),
  'josephus': CatenaVoice('josephus', 'Josephus'),
  'petrus alfonsus': CatenaVoice('petrus-alfonsus', 'Petrus Alfonsus'),
  'a greek expositor': CatenaVoice('greek-expositor', 'A Greek expositor'),
};

const _origen = CatenaVoice('origen', 'Origen', 'A.D. 230');
const _eusebius = CatenaVoice('eusebius', 'Eusebius', 'A.D. 315');
const _athanasius = CatenaVoice('athanasius', 'Athanasius', 'A.D. 326');
const _dionysius = CatenaVoice('pseudo-dionysius', 'Pseudo-Dionysius', 'A.D. 340–530');
const _hilary = CatenaVoice('hilary', 'Hilary', 'A.D. 354');
const _nazianzen = CatenaVoice('gregory-nazianzen', 'Gregory of Nazianzus', 'A.D. 370');
const _nyssa = CatenaVoice('gregory-nyssa', 'Gregory of Nyssa', 'A.D. 370');
const _gregory = CatenaVoice('gregory', 'Gregory the Great', 'A.D. 590');
const _augustine = CatenaVoice('augustine', 'Augustine', 'A.D. 396');
const _pseudoAugustine = CatenaVoice('pseudo-augustine', 'Pseudo-Augustine');
const _chrysostom = CatenaVoice('chrysostom', 'John Chrysostom', 'A.D. 398');
const _pseudoChrysostom = CatenaVoice('pseudo-chrysostom', 'Pseudo-Chrysostom');
const _cyril = CatenaVoice('cyril', 'Cyril of Alexandria', 'A.D. 412');
const _maximus = CatenaVoice('maximus', 'Maximus of Turin', 'A.D. 422');
const _chrysologus = CatenaVoice('chrysologus', 'Peter Chrysologus', 'A.D. 433');
const _ephesus = CatenaVoice('council-ephesus', 'Council of Ephesus', 'A.D. 431');
const _theodotus = CatenaVoice('theodotus', 'Theodotus of Ancyra', 'A.D. 431');
const _leo = CatenaVoice('leo', 'Leo the Great', 'A.D. 440');
const _isidore = CatenaVoice('isidore', 'Isidore of Seville', 'A.D. 595');
const _damascene = CatenaVoice('damascene', 'John of Damascus', 'A.D. 730');
const _rabanus = CatenaVoice('rabanus', 'Rabanus Maurus', 'A.D. 847');
const _haymo = CatenaVoice('haymo', 'Haymo', 'A.D. 853');
const _remigius = CatenaVoice('remigius', 'Remigius', 'A.D. 880');
const _glossa = CatenaVoice('glossa', 'Glossa');
const _glossaOrdinaria = CatenaVoice('glossa-ordinaria', 'Glossa Ordinaria', 'ninth century');
const _glossaInterlinearis = CatenaVoice(
  'glossa-interlinearis',
  'Glossa Interlinearis',
  'twelfth century',
);

/// The aliases longest first, so the longest name a label starts with wins.
final _byLength = [for (final e in _aliases.entries) (e.key, e.value)]
  ..sort((a, b) => b.$1.length.compareTo(a.$1.length));

final _isLetter = RegExp(r'\p{L}', unicode: true);
final _gloss = RegExp(r'^gloss(?:a|(?![a-z]))');

/// The writer a label starts with, or null when it names none the Catena's list gives.
///
/// "Chrys., Hom. in Matt., Hom. ii" and "Chrysostom" are John Chrysostom; "Pseudo-Chrys." is
/// kept apart as Pseudo-Chrysostom, and "Gloss." is the Gloss, never a Father.
CatenaVoice? catenaVoiceOf(String label) {
  final name = label
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll('.', '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (_gloss.hasMatch(name)) {
    if (name.contains('interlin')) return _glossaInterlinearis;
    if (name.contains('ord')) return _glossaOrdinaria;
    return _glossa;
  }
  for (final (alias, voice) in _byLength) {
    if (!name.startsWith(alias)) continue;
    final after = name.length == alias.length ? '' : name[alias.length];
    if (after.isEmpty || !_isLetter.hasMatch(after)) return voice;
  }
  return null;
}

final _label = RegExp(r'^([^:]{1,120}?):[,\s]*(.*)$');

/// The Catena's own joining words, which belong to no writer.
final _linkWords = RegExp(
  r'^(?:and |wherefore |therefore |for )*(?:it goes on|there follows|it follows|it continues|it is said)$',
  caseSensitive: false,
);

/// A line that prints the Gospel text itself: "Ver. 5." or "Vers. 5-7".
final _verseLine = RegExp(r'^vers?\.?\s*\d', caseSensitive: false);

/// Splits a Catena Aurea entry into the passages of the writers it gathers.
///
/// A line that opens with a name from the Catena's list of authors and a colon starts that
/// writer's passage; every line after it, up to the next such label, is the same passage, which is
/// how the Catena prints a writer who runs to several paragraphs. A line that opens "Ver. 5." is
/// the Gospel's own words and starts a part of its own, so it is never read as a writer's. A line
/// that opens with a name that is not in the list stays with the passage before it: the split
/// never invents a writer, and never drops or reorders text. Joined back, the parts hold every
/// line of [text].
List<CatenaPart> splitCatena(String text) {
  final parts = <CatenaPart>[];
  for (final line in commentaryParagraphs(text)) {
    if (_verseLine.hasMatch(line)) {
      parts.add(CatenaPart(CatenaKind.lead, null, null, line));
      continue;
    }
    final m = _label.firstMatch(line);
    if (m != null) {
      final label = m[1]!.trim();
      final body = m[2]!.trim();
      if (_linkWords.hasMatch(label)) {
        parts.add(CatenaPart(CatenaKind.link, null, label, body));
        continue;
      }
      final voice = label.toLowerCase() == 'idem' ? _lastVoice(parts) : catenaVoiceOf(label);
      if (voice != null) {
        parts.add(CatenaPart(CatenaKind.quotation, voice, label, body));
        continue;
      }
    }
    if (parts.isEmpty) {
      parts.add(CatenaPart(CatenaKind.lead, null, null, line));
    } else {
      parts[parts.length - 1] = parts.last._more(line);
    }
  }
  return parts;
}

CatenaVoice? _lastVoice(List<CatenaPart> parts) {
  for (final p in parts.reversed) {
    if (p.voice != null) return p.voice;
  }
  return null;
}

/// The writers in [parts] in the order they first appear, each with how many passages it has.
List<(CatenaVoice, int)> catenaVoices(Iterable<CatenaPart> parts) {
  final counts = <CatenaVoice, int>{};
  for (final p in parts) {
    if (p.voice case final v?) counts[v] = (counts[v] ?? 0) + 1;
  }
  return [for (final e in counts.entries) (e.key, e.value)];
}
