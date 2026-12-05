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
    ('A', 'Today we are in {book}, chapter {chapter}. What is in front of us?'),
    ('B', 'Verses {first} to {last}. The Berean Standard Bible prints these headings: {headings}.'),
  ],
  // DRAFT
  [
    ('A', 'We have about five minutes with {book} {chapter}. Where do we start?'),
    ('B', 'At verse {first}, and we go to verse {last}. The headings read: {headings}.'),
  ],
  // DRAFT
  [
    ('A', 'Open with me at {book}, chapter {chapter}.'),
    ('B', 'It runs from verse {first} to verse {last}, under these headings: {headings}.'),
  ],
  // DRAFT
  [
    ('A', 'This is a short walk through {book} {chapter}. How long is the chapter?'),
    ('B', 'It goes up to verse {last}. Its headings in the Berean Standard Bible are {headings}.'),
  ],
  // DRAFT
  [
    ('A', '{book}, chapter {chapter}. Tell me the shape of it.'),
    ('B', 'Verses {first} to {last}. The printed headings are {headings}.'),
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
    ('A', 'And what does {author} say about verse {verse}?'),
    ('B', 'These are the words of {author}. <<C>>'),
  ],
  // DRAFT
  [
    ('B', 'Listen to verse {verse}. <<V:{ref}>>'),
    ('A', 'Let us hear {author} on verse {verse}. What is there?'),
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
    ('A', 'How does {author} comment on verse {verse}?'),
    ('B', 'In the words of {author}: <<C>>'),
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
];

const recallMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Let us see what stayed with us. Verse {verse}. I start, you finish. <<V:{ref}|1>>'),
    ('B', '<<V:{ref}|2>>'),
  ],
  // DRAFT
  [
    ('A', 'Try to finish verse {verse} in your head after me. <<V:{ref}|1>>'),
    ('B', '<<V:{ref}|2>>'),
  ],
  // DRAFT
  [
    ('A', 'A quick recall. Here is the first part of verse {verse}. <<V:{ref}|1>>'),
    ('B', '<<V:{ref}|2>>'),
  ],
  // DRAFT
  [('A', 'Say the rest with us. Verse {verse} begins: <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
  // DRAFT
  [('A', 'Pause with me on verse {verse}. How does it end? <<V:{ref}|1>>'), ('B', '<<V:{ref}|2>>')],
];

const closeMoves = <Variant>[
  // DRAFT
  [
    ('A', 'Before we stop, what did we pass through?'),
    (
      'B',
      'The headings were {headings}. The words we heard were {words}. In this passage, verse {verse} has the most cross references.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Gather it up for me.'),
    (
      'B',
      'Headings: {headings}. Words from the original: {words}. The verse with the most cross references is verse {verse}.',
    ),
  ],
  // DRAFT
  [
    ('A', 'We are nearly done. What can I take with me?'),
    (
      'B',
      'The headings, {headings}. The words, {words}. And verse {verse}, which links to the most places.',
    ),
  ],
  // DRAFT
  [
    ('A', 'Give me the short list.'),
    (
      'B',
      'Under {headings} we heard {words}. If you open one verse again, verse {verse} has the most cross references.',
    ),
  ],
  // DRAFT
  [
    ('A', 'How do we close?'),
    (
      'B',
      'With the headings, {headings}, and the words {words}. Verse {verse} carries the most cross references here.',
    ),
  ],
];

/// Short turns by host A after a commentary paragraph.
const interjections = <String>[
  // DRAFT
  'All right.',
  // DRAFT
  'Thank you. Let us go on.',
  // DRAFT
  'I follow.',
  // DRAFT
  'That was {author}.',
  // DRAFT
  'Noted. What comes next?',
  // DRAFT
  'Mm. Keep going.',
];
