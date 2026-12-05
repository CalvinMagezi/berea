// DRAFT: every spoken string in this file waits for Calvin to read and approve it.
//
// Host A asks, host B answers. {slot} is filled from data. <<V:ref>> is filled with the BSB text of
// that verse by the tool, <<V:ref|1>> and <<V:ref|2>> with its two halves, and <<C>> with the
// commentary paragraph. Nothing else in a line may be Scripture.

/// One variant of a move: its turns in order.
typedef Variant = List<(String host, String line)>;

const asker = 'A';
const answerer = 'B';

const openMoves = <Variant>[
  // DRAFT
  [
    ('A', 'This time we are in {book}, chapter {chapter}. What is in front of us?'),
    ('B', 'Verses {first} to {last}. In the Berean Standard Bible: {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'We have about five minutes with {book} {chapter}. Where do we start?'),
    ('B', 'At verse {first}, and we go to verse {last}. On the page: {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'Open with me at {book}, chapter {chapter}.'),
    ('B', 'It runs from verse {first} to verse {last}. Printed above it: {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'This is a short walk through {book} {chapter}. How long is the chapter?'),
    ('B', 'It goes up to verse {last}. As the page sets it: {shape}.'),
  ],
  // DRAFT
  [
    ('A', '{book}, chapter {chapter}. Tell me the shape of it.'),
    ('B', 'Verses {first} to {last}. As printed: {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'Our chapter is {book} {chapter}. What are we looking at?'),
    ('B', '{last} verses. The Berean Standard Bible shows {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'Where are we this time?'),
    ('B', '{book}, chapter {chapter}, verses {first} to {last}. The page has {shape}.'),
  ],
  // DRAFT
  [
    ('A', 'Set the scene for {book} {chapter}.'),
    ('B', 'From verse {first} to verse {last}. The page shows {shape}.'),
  ],
];

const commentatorMoves = <Variant>[
  // DRAFT
  [
    ('B', 'Here is verse {verse}. <<V:{ref}>>'),
    ('A', 'What does {author} say about verse {verse}?'),
    ('B', '{author} writes: <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Verse {verse} reads like this. <<V:{ref}>>'),
    ('A', 'And what does {author} say here?'),
    ('B', 'These are the words of {author}. <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Listen to verse {verse}. <<V:{ref}>>'),
    ('A', 'Is there a note from {author} on that?'),
    ('B', 'From {author}: <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Now verse {verse}. <<V:{ref}>>'),
    ('A', 'Does {author} have anything on verse {verse}?'),
    ('B', 'Yes. This is {author}. <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'We come to verse {verse}. <<V:{ref}>>'),
    ('A', 'Read me {author} on verse {verse}.'),
    ('B', 'Here is the note from {author}. <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'This is verse {verse}. <<V:{ref}>>'),
    ('A', 'How does {author} comment on it?'),
    ('B', 'In the words of {author}: <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Next, verse {verse}. <<V:{ref}>>'),
    ('A', 'What did {author} write beside it?'),
    ('B', 'Beside it, {author} wrote: <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Verse {verse}. <<V:{ref}>>'),
    ('A', 'Which words does {author} give it?'),
    ('B', 'These, from {author}. <<C>>'),
  ],
];

/// For a note on several verses, which are not read out first.
const rangeCommentMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Is there a wider note on this part?'),
    ('B', '{author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'What covers the verses from {verse} onward?'),
    ('B', 'One writer does. {author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'Does anyone treat verses {verse} to {end} together?'),
    ('B', '{author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'Step back to verses {verse} through {end}. Who has written on them?'),
    ('B', '{author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'Give me a note on a longer stretch.'),
    ('B', 'Here is {author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'One writer takes several verses at once. Which?'),
    ('B', '{author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'What do we have across verses {verse} to {end}?'),
    ('B', 'From {author}, on verses {verse} to {end}: <<C>>'),
  ],
  // DRAFT
  [
    ('A', 'Read me the broader comment here.'),
    ('B', 'These words are by {author}, on verses {verse} to {end}: <<C>>'),
  ],
];

/// Said in place of the last turn when a model rewrote the paragraph.
const rewriteIntros = <String>[
  // DRAFT
  'Put plainly, this is the note from {author}. <<C>>',
  // DRAFT
  'In simpler words than the book uses, {author} says this. <<C>>',
  // DRAFT
  'This is a plain retelling of {author}, not the exact wording. <<C>>',
  // DRAFT
  'I will retell the note by {author} in everyday speech. <<C>>',
  // DRAFT
  'Retold simply, here is {author}. <<C>>',
];

const wordMoves = <Variant>[
  // DRAFT
  [
    ('A', 'There is a {language} word here, {translit}. How does it come into English?'),
    (
      'B',
      'In verse {verse} the Berean Standard Bible has: {gloss}. It is used {times} in this passage.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Tell me about the {language} word {translit}.'),
    (
      'B',
      'It first shows up here in verse {verse}, translated: {gloss}. The passage uses it {times}.',
    ),
  ],
  // DRAFT
  [
    ('A', 'One word to listen for: {translit}. Which language is that?'),
    (
      'B',
      '{language}. The Berean Standard Bible renders it in verse {verse} as: {gloss}. Count it {times} here.',
    ),
  ],
  // DRAFT
  [
    ('A', 'What sits under the English at verse {verse}?'),
    (
      'B',
      'The {language} word {translit}, translated there: {gloss}. It appears {times} in the passage.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Give me a word from the original.'),
    (
      'B',
      '{translit}, a {language} word. Verse {verse} has it as: {gloss}. In this passage it turns up {times}.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Which {language} word stands out by count?'),
    ('B', '{translit}. In verse {verse} it reads as: {gloss}. It comes {times}.'),
  ],
  // DRAFT
  [
    ('A', 'I hear the word {gloss} in verse {verse}. What stands behind it?'),
    ('B', 'The {language} word {translit}. The passage has it {times}.'),
  ],
  // DRAFT
  [
    ('A', 'Name one {language} word from this chapter.'),
    ('B', '{translit}. The English at verse {verse} is: {gloss}. Used {times} here.'),
  ],
];

const crossMoves = <Variant>[
  // DRAFT
  [('A', 'Where does verse {verse} send us?'), ('B', 'To {ref2}. It reads: <<V:{ref2}>>')],
  // DRAFT
  [
    ('A', 'Is there another passage linked to verse {verse}?'),
    ('B', 'There is: {ref2}. <<V:{ref2}>>'),
  ],
  // DRAFT
  [
    ('A', 'Follow a cross reference from verse {verse} for me.'),
    ('B', 'This one goes to {ref2}, which says: <<V:{ref2}>>'),
  ],
  // DRAFT
  [
    ('A', 'What can we set beside verse {verse}?'),
    ('B', 'The cross references offer {ref2}. <<V:{ref2}>>'),
  ],
  // DRAFT
  [('A', 'Turn from verse {verse} to a linked verse.'), ('B', 'Turning to {ref2}. <<V:{ref2}>>')],
  // DRAFT
  [('A', 'Which other place goes with verse {verse}?'), ('B', '{ref2}. <<V:{ref2}>>')],
  // DRAFT
  [('A', 'Show me where verse {verse} points.'), ('B', 'It points to {ref2}. <<V:{ref2}>>')],
  // DRAFT
  [
    ('A', 'One cross reference for verse {verse}, please.'),
    ('B', 'Here it is, {ref2}. <<V:{ref2}>>'),
  ],
];

const topicMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Do the topical books file verse {verse} anywhere?'),
    ('B', '{work} lists it under {topic}.'),
  ],
  // DRAFT
  [
    ('A', 'Under which topic would I find verse {verse}?'),
    ('B', 'One place is {topic}, in {work}.'),
  ],
  // DRAFT
  [
    ('A', 'Is there a topic heading for verse {verse}?'),
    ('B', 'Yes, {topic}. That is how {work} files it.'),
  ],
  // DRAFT
  [
    ('A', 'Where would an older topical index put verse {verse}?'),
    ('B', '{work} puts it under {topic}.'),
  ],
  // DRAFT
  [
    ('A', 'Name a topic that gathers verse {verse} with others.'),
    ('B', '{topic}. You will find it in {work}.'),
  ],
  // DRAFT
  [
    ('A', 'What subject is verse {verse} indexed by?'),
    ('B', 'By {topic}, among others, in {work}.'),
  ],
  // DRAFT
  [
    ('A', 'Look up verse {verse} by subject.'),
    ('B', 'The subject is {topic}. The index is {work}.'),
  ],
  // DRAFT
  [('A', 'Has an indexer tagged verse {verse}?'), ('B', 'Yes. {work} has it at {topic}.')],
];

const recallMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Try recalling verse {verse}. I start, you finish. <<V:{ref}|1>>'),
    ('B', '<<V:{ref}|2>>'),
  ],
  // DRAFT
  [('A', 'Finish verse {verse} in your head after me. <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [
    ('A', 'A quick recall. Here is the first part of verse {verse}. <<V:{ref}|1>>'),
    ('B', '<<V:{ref}|2>>'),
  ],
  // DRAFT
  [('A', 'Say the rest with us. Verse {verse} begins: <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [('A', 'Pause with me on verse {verse}. How does it end? <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [('A', 'Memory check, verse {verse}. <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [('A', 'You have heard verse {verse}. Complete it. <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [('A', 'Half of verse {verse} from me, half from you. <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
];

const closeMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Before we stop, what did we pass through?'),
    (
      'B',
      'The headings: {shape}. The words we heard were {words}. In this passage, verse {verse} has the most cross references.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Gather it up for me.'),
    (
      'B',
      'Headings: {shape}. Words from the original: {words}. The verse with the most cross references is verse {verse}.',
    ),
  ],
  // DRAFT
  [
    ('A', 'We are nearly done. What can I take with me?'),
    (
      'B',
      'These headings: {shape}. These words: {words}. And verse {verse}, which links to the most places.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Give me the short list.'),
    ('B', 'Headings, {shape}. Words, {words}. Most cross references, verse {verse}.'),
  ],
  // DRAFT
  [
    ('A', 'How do we close?'),
    (
      'B',
      'With the headings, {shape}, and the words {words}. Verse {verse} carries the most cross references here.',
    ),
  ],
  // DRAFT
  [
    ('A', 'What did we cover?'),
    (
      'B',
      'Under {shape} we heard {words}. Verse {verse} has the longest list of cross references.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Sum it up in a breath.'),
    ('B', '{shape}. {words}. And verse {verse} for cross references.'),
  ],
  // DRAFT
  [
    ('A', 'Last thing. Where do I look first?'),
    (
      'B',
      'Start at verse {verse}, which has the most cross references. The headings were {shape}, and the words {words}.',
    ),
  ],
];

/// Short turns by host A after a commentary excerpt.
const interjections = <String>[
  // DRAFT
  'All right.',
  // DRAFT
  'Thank you. On we go.',
  // DRAFT
  'I follow.',
  // DRAFT
  'That was {author}.',
  // DRAFT
  'Noted. What comes next?',
  // DRAFT
  'Mm. Keep going.',
  // DRAFT
  'Thank you, that was {author}.',
  // DRAFT
  'Right. The next thing.',
];
