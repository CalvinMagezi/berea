import 'package:berea_harness/berea_harness.dart';
import 'package:test/test.dart';

// Matthew 1:1 as the Catena Aurea prints it, cut to a few of its passages.
const _matthew = '''
Ver. 1. The book of the generation of Jesus Christ, the Son of David, the Son of Abraham.
Jerome, Ez, i. 5. Hier. Prolog. in Com. in Matt.: ’The face of a man’ signifies Matthew.
Rabanus: By this exordium he shews that it is the birth of Christ according to the flesh.
Pseudo-Chrysostom, Hom. in Matt., Hom. i:, Matthew wrote for the Jews, and in Hebrew [a note].
To them it was unnecessary to explain the divinity which they recognized.
Gloss. Ordinaria: The full expression would be "This is the book of the generation."
"Generation," he says in the singular number.
Chrys., Hom. in Matt., Hom. ii: Or he therefore entitles it, "The book of the generation."''';

void main() {
  group('catenaVoiceOf', () {
    test('short and long forms of a name are one writer', () {
      expect(catenaVoiceOf('Chrysostom')?.id, 'chrysostom');
      expect(catenaVoiceOf('Chrys., Hom. in Matt., Hom. ii')?.id, 'chrysostom');
      expect(catenaVoiceOf('Aug.')?.id, 'augustine');
      expect(catenaVoiceOf('Aug. Quaest. Ev.')?.id, 'augustine');
      expect(catenaVoiceOf('Raban., e Bed. in Luc., Mat 18:3')?.id, 'rabanus');
      expect(catenaVoiceOf('Greg.')?.id, 'gregory');
    });

    test('a longer name wins over the shorter one it starts with', () {
      expect(catenaVoiceOf('Gregory Naz.')?.id, 'gregory-nazianzen');
      expect(catenaVoiceOf('Gregory Nyss.')?.id, 'gregory-nyssa');
      expect(catenaVoiceOf('Gregory of Nyssa')?.id, 'gregory-nyssa');
      expect(catenaVoiceOf('Chrysol.')?.id, 'chrysologus');
      expect(catenaVoiceOf('Isidore of Pelusium')?.id, 'isidore-pelusium');
      expect(catenaVoiceOf('Ambrosiaster Comm. in 1 Cor 12')?.id, 'ambrosiaster');
    });

    test('a writer the Catena marks as pseudo is never the writer it is named after', () {
      expect(catenaVoiceOf('Pseudo-Chrys.')?.id, 'pseudo-chrysostom');
      expect(catenaVoiceOf('Psuedo-Chrys.')?.id, 'pseudo-chrysostom');
      expect(catenaVoiceOf('Pseudo-Chrysostom, Hom. in Matt., Hom. i')?.id, 'pseudo-chrysostom');
      expect(catenaVoiceOf('Pseudo-Aug.')?.id, 'pseudo-augustine');
      expect(catenaVoiceOf('Pseudo-Jerome')?.id, 'pseudo-jerome');
    });

    test('the Gloss is its own voice, not a Father', () {
      expect(catenaVoiceOf('Gloss.')?.id, 'glossa');
      expect(catenaVoiceOf('Gloss. ord.')?.id, 'glossa-ordinaria');
      expect(catenaVoiceOf('Gloss. interlin.')?.id, 'glossa-interlinearis');
      expect(catenaVoiceOf('Gloss., ap Anselm')?.id, 'glossa');
      expect(catenaVoiceOf('Gloss., interlin.')?.id, 'glossa-interlinearis');
    });

    test('a name that only begins like a writer, or none, is null', () {
      expect(catenaVoiceOf('Augustinian'), isNull);
      expect(catenaVoiceOf('Leonard'), isNull);
      expect(catenaVoiceOf('On Pilate giving sentence, the soldiers crucified Jesus'), isNull);
      expect(catenaVoiceOf('Ver. 3. Blessed are the poor in spirit'), isNull);
    });

    test('a date is the one the Catena\'s list of authors prints, or none', () {
      expect(catenaVoiceOf('Chrysostom')?.date, 'A.D. 398');
      expect(catenaVoiceOf('Augustine')?.date, 'A.D. 396');
      expect(catenaVoiceOf('Theophylact')?.date, isNull);
    });
  });

  group('splitCatena', () {
    test('the verse comes first, then one part for each writer', () {
      final parts = splitCatena(_matthew);
      expect(
        [for (final p in parts) p.kind],
        [
          CatenaKind.lead,
          CatenaKind.quotation,
          CatenaKind.quotation,
          CatenaKind.quotation,
          CatenaKind.quotation,
          CatenaKind.quotation,
        ],
      );
      expect(parts.first.text, startsWith('Ver. 1. The book of the generation'));
      expect(
        [for (final p in parts.skip(1)) p.voice?.id],
        ['jerome', 'rabanus', 'pseudo-chrysostom', 'glossa-ordinaria', 'chrysostom'],
      );
    });

    test('a label is kept as the Catena prints it, and the words after it are the passage', () {
      final jerome = splitCatena(_matthew)[1];
      expect(jerome.label, 'Jerome, Ez, i. 5. Hier. Prolog. in Com. in Matt.');
      expect(jerome.text, '’The face of a man’ signifies Matthew.');
      final pseudo = splitCatena(_matthew)[3];
      expect(pseudo.text, startsWith('Matthew wrote for the Jews'));
    });

    test('a paragraph with no label of its own stays with the writer before it', () {
      final pseudo = splitCatena(_matthew)[3];
      expect(
        pseudo.text,
        endsWith(
          '[a note].\nTo them it was unnecessary to explain the divinity which they recognized.',
        ),
      );
      final gloss = splitCatena(_matthew)[4];
      expect(gloss.text, endsWith('"Generation," he says in the singular number.'));
    });

    test('Idem takes the writer before it', () {
      final parts = splitCatena('Aug.: First.\nIdem: Then more.');
      expect([for (final p in parts) p.voice?.id], ['augustine', 'augustine']);
      expect(parts.last.label, 'Idem');
    });

    test('Idem with no writer before it joins the paragraph before', () {
      final parts = splitCatena('Ver. 1. Text.\nIdem: more.');
      expect(parts, hasLength(1));
      expect(parts.single.kind, CatenaKind.lead);
    });

    test('the Catena\'s joining words are a link and belong to no writer', () {
      final parts = splitCatena(
        'Chrys.: Before.\nIt goes on: "And Andrew."\nWherefore it goes on: "Next."\nBede: After.',
      );
      expect(
        [for (final p in parts) p.kind],
        [CatenaKind.quotation, CatenaKind.link, CatenaKind.link, CatenaKind.quotation],
      );
      expect(parts[1].voice, isNull);
      expect(parts[1].text, '"And Andrew."');
    });

    test('a label the Catena\'s list does not give stays in the passage before it', () {
      final parts = splitCatena(
        'Chrys.: Before.\nMystically, Syria is interpreted lofty: or a wheel.\nBede: After.',
      );
      expect(parts, hasLength(2));
      expect(parts.first.text, 'Before.\nMystically, Syria is interpreted lofty: or a wheel.');
    });

    test('a sentence that only begins with a name is not a label', () {
      final parts = splitCatena(
        'Chrys.: Before.\nOrigen is cited here in a long sentence that runs on and on and on and on and on and on and on and on and on and on and on: still going.',
      );
      expect(parts, hasLength(1));
    });

    test('a Gospel line in the middle of an entry is not any writer\'s', () {
      final parts = splitCatena('Chrys.: Before.\nVer. 5. "Blessed are the meek."\nAug.: After.');
      expect(
        [for (final p in parts) p.kind],
        [CatenaKind.quotation, CatenaKind.lead, CatenaKind.quotation],
      );
      expect(parts.first.text, 'Before.');
      expect(parts[1].text, 'Ver. 5. "Blessed are the meek."');
    });

    test('a comment with no named writer is one lead part', () {
      final parts = splitCatena('Preface by Newman.\nThe second paragraph.');
      expect(parts, hasLength(1));
      expect(parts.single.kind, CatenaKind.lead);
      expect(parts.single.text, 'Preface by Newman.\nThe second paragraph.');
    });

    test('every line of the entry is in exactly one part, in order', () {
      final parts = splitCatena(_matthew);
      final lines = [for (final p in parts) ...p.text.split('\n')];
      expect(lines, hasLength(commentaryParagraphs(_matthew).length));
      expect(lines.first, startsWith('Ver. 1.'));
      expect(lines.last, startsWith('Or he therefore entitles it'));
    });

    test('catenaVoices counts each writer once, in the order they appear', () {
      final parts = splitCatena('Aug.: A.\nChrys.: B.\nAug.: C.\nGloss.: D.');
      expect(
        [for (final (v, n) in catenaVoices(parts)) (v.id, n)],
        [('augustine', 2), ('chrysostom', 1), ('glossa', 1)],
      );
    });
  });
}
