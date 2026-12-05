# Five-minute brief: audio ladder proof

Desktop proof, not for the app. Code is in `packages/harness/tool/brief_proof/`; every spoken
authored string is in `moves.dart`, marked DRAFT.

## Level 0 for the ear (second pass)

Calvin chose to improve Level 0. No model ran in this pass and the new scripts hold only authored
lines, BSB verses and attributed commentary. **Nobody, me included, has listened to the audio.**
Everything below comes from transcripts, counts and file measurements. The sections after this one
describe the first pass.

Listen at `~/Documents/berea-proof-out/index.html` (before and after side by side), voices at
`voices/index.html`. `packages/harness/tool/brief_proof/REVIEW.md` is the approval list: authored
lines, typo fixes, chosen excerpts and every skipped candidate with a reason.

### Before and after

| | Acts 3 before | Acts 3 after | Acts 10 before | Acts 10 after | Acts 17 (new) |
|---|---|---|---|---|---|
| Scaffolding hits | 11 | 0 | 8 | 0 | 0 |
| Excerpts in the brief | 4 | 5 | 4 | 5 | 5 |
| Authors | Clarke, Barnes, Henry | Henry, Barnes, Clarke, JFB | Clarke | Barnes, JFB, Henry, Clarke | Barnes, Clarke, Henry |
| Typo fixes listed / read out | 0 / 0 | 2 / 0 | 0 / 0 | 1 / 0 | 1 / 1 |
| Words | 751 | 611 | 747 | 663 | 690 |
| Minutes of audio | 5.25 | 4.41 | 5.66 | 4.84 | 5.00 |

"Before" hits are the new patterns run over the old scripts, by kind: Acts 3 lemma 3, reference or
number 3, short fragment opening 2, pointer 1, polemic 1, "etc." 1; Acts 10 lemma 4, Greek or
Latin 1, "etc." 1, mid-thought opening 1, reference 1. "0 after" means the lint ran and passed. The
same rules build the excerpts, so it does not show the excerpts are good.

| Commentary entries and excerpts | Acts 3 | Acts 10 | Acts 17 |
|---|---|---|---|
| No 25 clean words in a row | 20 | 56 | 41 |
| Spans many verses, author has narrower ones | 0 | 0 | 9 |
| Pass the rules | 37 | 53 | 46 |
| Of those, not used (next to a chosen one, or brief full) | 32 | 48 | 41 |

Most refused sentences hold a reference or number (263 to 328 a chapter), then Scripture wording
(141 to 163), Greek, Hebrew or Latin, and bracketed citations. Counts per reason are in each `report.json`.

### The rules (`ear.dart`)

1. Lemma: leading verse numbers, and quoted King James words before a dash, stop or colon, are cut.
2. A sentence is refused for: a number or reference, outline numbering ("II.", "(1)"), a bracket,
   "above", "below", "see", "compare" and the like, talk of the "authorized translation", Greek,
   Hebrew or Latin, a cited work cut short ("in vit."), six words in a row of the BSB or five of the
   KJV (any book; commentators reword the KJV as they quote it), or no capital or closing stop.
3. "etc." is removed; one that ended a sentence leaves the full stop.
4. A paragraph with one polemic sentence (popish, rabbins, reputed saint and so on), or one arguing
   from cited works, is dropped whole.
5. An excerpt may not open under 9 words, on a joining or pointing word (This, Because, Whose, Not
   and so on), without a subject (Felt, Being), or in brackets, nor leave a quotation open.
6. 30 to 80 words preferred, 25 the floor, whole consecutive sentences. Score favours short plain
   words. One author heard least goes first; no two excerpts on neighbouring verses.
7. A note on several verses is used only when that author has nothing narrower, and is led in with
   "{author}, on verses a to b:".
8. Words: nouns before verbs; the BSB gloss must be one plain word, not a name or a weak word.
9. Topics: skipped if it is a person or place of the chapter, repeats a spotlighted word, or names
   nothing in the chapter text.
10. A verse ending on a comma or open quotation gets a full stop in the voice only. The transcript
    stays verbatim (100%, and the spoken word sequence matches too).
11. More than two headings: the open says how many and names the first; the close names two.

| Pause | Seconds |
|---|---|
| Between turns | 0.35 |
| After a verse | 0.7 |
| Between moves | 1.0 |
| Before a new BSB section | 1.8 |
| Before a recall answer | 3.0 |

### Pack typos (render time only, packs untouched)

| Pack, verse | Before | After | Upstream |
|---|---|---|---|
| Clarke, Acts 3:6 | that their had nothing to give | that they had nothing to give | yes |
| Barnes, Acts 3:12 | bestowed this oh us | bestowed this on us | yes |
| Clarke, Acts 10:34 | He does God esteem a Jew | Neither does God esteem a Jew | yes, and the reading is a guess |
| Barnes, Acts 17:11 | with candour and With prayer | with candour and with prayer | yes |

Only the Acts 17:11 fix is read out now; the other three sentences lost to another rule or choice.
The list stays so a fix applies if its sentence is chosen again, and the run fails if a "before"
leaves its pack. biblehub shows both Clarke readings too. No printed copy was checked.

### Voices and flow steps

Pairs A (ids 3 and 6, the default), B (1 and 9), C (0 and 7), D (4 and 8) read the same 25 seconds.
Last measured median pitch, female then male: A 204 and 84 Hz, B 212 and 90, C 191 and 106, D 178
and 127. The figures move by up to about 25 Hz between runs (id 5 measured 124 Hz in the first pass,
135 to 148 in this one), so the voice output is not identical run to run and pitch is a rough guide.

On pair A, 25.2 s of audio took 2.40 s to make at 5 flow steps and 3.77 s at 8 (medians of 3, M4
Pro), about 1.6 times as long. The audio length is the same. Whether 8 sounds better needs ears.

### Three weakest things left

1. Excerpts that pass every rule and still do not stand alone: "they should be the object of
   constant study" (Barnes, 17:11, "they" is never named), "Though sleights and feints may be
   allowable" (Clarke, 17:14, answers a question the listener never heard). Rules see words, not
   sense.
2. Notes on several verses are spoken without those verses being read: "this way of showing
   respect" (JFB, 10:25-29) points at a bow the listener never heard. Old usage also stays ("the
   gay", Barnes, 17:30), and a Scripture quotation reworded below five KJV words still passes.
3. Thin data moves: "hour" and "synagogue" as word spotlights, "Vision" and "Religion" as topics,
   a topic or word asked about a verse the listener has not heard, and loosely linked cross
   references (Isaiah 34:16 beside Acts 17:11).

### Not fixable by a rule

Whether a sentence makes sense alone, whether it is the best thing said on the verse, the right
reading at Acts 10:34, and how any of it sounds. Those need Calvin's eye on REVIEW.md and ears on
the audio. The share of authored 4-grams seen in the other chapters is 29 to 34% (three chapters;
the first pass compared two, so the figures do not compare).

## Verdict (first pass)

Level 0 (no model) is the only level fit to play to anyone. The model added nothing at Level 1 and
changed meanings at Level 2 in ways the lexical checks do not see. Level 3 was not built.

## Setup

- Mac: Apple M4 Pro, 24 GB RAM, macOS 26.6.2. None of these timings say anything about a Galaxy
  A32 (Helio G80, 5.5 GB).
- Voice: Supertonic 3 int8 from release `voice-supertonic3-1` (SHA-256s match the old
  `listen_voice.dart`), sherpa-onnx 2.0.3, 5 steps, 4 threads.
- Model: `gemma4:e2b` in Ollama, temperature 0, seed 7, thinking off. `gemma4:e4b` was not run:
  it is a 6.6 GB download.
- Data: BSB database, commentary packs `core`, `mhc`, `clarke`, `barnes` and `topics-2`. Only
  Barnes, Clarke, JFB and Matthew Henry are ever quoted (the `core` pack also holds TSK and the
  Catena, which are excluded).

## Voices

The model has 10 speaker ids. Median pitch of one test line: ids 0 to 4 measured 156 to 233 Hz,
ids 5 to 9 measured 95 to 124 Hz, which fits the third-party claim (female, then male). Host A is
id 3 (199 Hz), host B is id 6 (101 Hz). They were chosen by pitch measurement, not by ear.
Test clips: `~/Documents/berea-proof-out/voice-test/sid0.wav` to `sid9.wav`.

## Numbers

| Chapter | Level | Words | Minutes | Model s | Tokens in/out | Voice s | Rejected | Verbatim |
|---------|-------|-------|---------|---------|---------------|---------|----------|----------|
| Acts 3 | 0 | 751 | 5.25 | 0 | 0 | 34 | none to check | 100% |
| Acts 3 | 1 | 842 | 5.80 | 7.6 | 2567/295 | 38 | 0 of 10 | 100% |
| Acts 3 | 2 | 602 | 4.25 | 2.0 | 646/228 | 28 | 0 of 4 | 100% |
| Acts 10 | 0 | 747 | 5.66 | 0 | 0 | 37 | none to check | 100% |
| Acts 10 | 1 | 840 | 6.22 | 3.6 | 2601/299 | 41 | 0 of 10 | 100% |
| Acts 10 | 2 | 735 | 5.59 | 2.0 | 634/213 | 36 | 2 of 4 (50%) | 100% |

- Building the moves took 0.25 to 0.45 s; loading the checker's word lists 0.5 s; loading the
  voice 0.3 s. Voicing runs at about 0.11 of real time. Level 1 takes under 4 s with the model
  already loaded and 7.6 to 9.7 s when it also has to load (Acts 3, first in each run).
- Peak memory: voice process up to 1.1 GB, Dart process 0.44 GB, `gemma4:e2b` loaded 7.5 GB (as
  Ollama reports it). Both process figures are the peak of the whole run so far, not of one level.
  The model as Ollama loads it here is larger than the A32's whole RAM.
- Opus at 24 kbps: 0.7 to 1.0 MB per brief.
- The verbatim check compares the transcript text with the BSB. The voice is given `LORD` as
  `Lord` and a dash as a comma; no verse in these two chapters differed that way. It does not
  check what the voice pronounced.
- Repetition (share of 4-grams): between the two chapters 5 to 10% of all text and 18 to 23% of
  authored text. Level 1 repeats 91% of Level 0; Level 2 72 to 87%. Two chapters is too few
  to judge how soon the variants wear out.
- A review of the checks found ways through them (names that are also words, `Ṣ`-type letters,
  "chapter three", other quotation marks). They are closed and in the self-test; the counts above
  are from after the fix and did not change.
- Level 0 reproduces. The model levels do not fully: one Acts 10 Level 1 join differed between
  two runs with the same prompts, temperature 0 and seed 7, so model counts are one sample.
- Turn durations are in each `report.json`. No turn of 8 words or more had a pace far from the
  median (0.35 to 0.39 s a word), which argues against cut-off audio but not against garbling.
- Reused from the repo: `RefParser`, the app's verse paragraph picker, the study packet and the
  commentary library. `citation_guard` was not used, because every reference in model output is
  rejected outright; the download pins were checked with `shasum`.

## Checks that fired

Both on Acts 10, Level 2, and both fell back to the exact paragraph:

1. `unsupported`: the retelling said "He favors the Jewish people because they are Jewish" where
   Clarke says God does not. It was caught only because "Jewish" is not the paragraph's word
   "Jew". Had the model reused "Jew", the reversed claim would have been spoken.
2. `scripture wording`: "is the fulfillment of the law" matched six words of the BSB. The sentence
   was a fair retelling, so this one is a false alarm.

The unsupported names and numbers count was 2 before checks and 0 after. "After" is recounted by
the same checker, so it shows the filter ran, not that nothing is wrong.

## What the checks let through

- "The popish writers are very dexterous at forming analogies" became "the writers did not make
  comparisons" (Acts 3:6). Who the writers are is gone.
- "Repentance is to be solemnly charged upon the consciences" became "It is absolutely necessary
  to charge everyone who wants their sins forgiven" (Acts 3:19). That says something else.
- An earlier run, before short stubs were skipped, gave the model "To him give, etc. Lk 24:27,44."
  and it wrote "Give to him what is due to him. Give to him what is owed. Give to him what is his."
  All three sentences passed.
- Level 1 joins: 20 accepted, none rejected, none useful. All 20 open "Let us"; 6 say what the
  passage means "for us today", promising application the brief never gives. Others invent a
  theme ("the nature of true faith", "how they stayed in place").
- Level 1 order: close to Level 0. On Acts 10 it played a verse 6 word before verse 4.

## What sounded wrong at Level 0

Judged from the transcripts and the speech text. Nobody has listened to these yet.

- Old commentary prose read aloud: "Verse 16. And his name.", "etc.", bare references such as
  "4:12" after "Acts chapter 1, verse 15", and "the purposes mentioned above" with nothing above.
- Clarke on Acts 3:6 spends its paragraph on a polemic about the pope.
- The pack text has errors that a voice repeats: "their had nothing to give" (Acts 3:6) and "He
  does God esteem a Jew" (Acts 10:34), which reads as the reverse of the sentence after it.
- BSB verses that are half sentences end in a comma or an open quotation (Acts 3:19, 10:34).
- Six headings in a row at the open and again at the close of Acts 10.
- Weak data choices: the topic "Temple" straight after the word "temple", and "Catholicity" for
  Acts 10:1. Word glosses such as "to call for" and "is staying" are a thin thing to spotlight.
- Acts 10 quotes only Clarke: the other authors had no excerpt inside the 25 to 90 word rule for
  those verses. JFB's and
  Matthew Henry's comments often span too many verses to be asked about one.

## Limits

- The checks are lexical. They cannot see a reversed or invented claim built from allowed words.
- Scripture wording is detected from six words in a row; a shorter or reworded echo passes.
- The 90-word cap drops whole sentences, and a picked paragraph under 25 words is skipped.
- Commentary paragraphs quote the King James wording, and it is spoken as part of the attributed
  paragraph. Only the BSB verses are checked as Scripture.
- A sentence may open with a capitalised word only from a short fixed list or the source, so some
  fair retellings may be rejected.
- One small model, two chapters, no listener test.

## What I would change

1. Ship nothing model-written. Spend the effort on Level 0: approve or rewrite `moves.dart`, and
   test it on listeners.
2. Choose commentary for the ear: a hand-reviewed list of excerpts, or rules that drop leading
   lemmas, reference lists and "see above" sentences. This matters more than any model.
3. Report the pack typos upstream or patch them at pack build.
4. Shorten the open and close when a chapter has many headings.
5. Listen on the A32 before anything else: voice speed and memory there are unknown here.

## Delivery ideas: audio with something to look at

Not researched, only what this proof suggests.

- Render on a desktop, let a person approve each brief, and ship it as a small pinned pack like the
  commentary packs. About 0.9 MB a chapter, so roughly 1 GB for all 1,189 chapters (computed).
  The phone then needs a player, no voice model and no language model.
- The turn start times already drive `transcript.html`. The same data could drive a reading view
  where the verse, the commentary paragraph or the word card on screen follows the audio, and a tap
  on a card opens it in the reader.
- Scripture could be Bob Souer's recorded narration, with synthetic voices only for the two hosts,
  so a person reads every verse. Only John is built today, and the plan's licence check applies.
- A synthetic voice reading is what section 13 of the plan says to cut. Taking any of this into the
  app reopens that decision.

## Running it

`packages/harness/tool/brief_proof/run.sh` (header lists what it needs). Output goes to
`~/Documents/berea-proof-out/`; `index.html` there plays Level 0 before and after and links the earlier model transcripts. `run.sh`
uses no model; levels 1 and 2 need `--models` and Ollama.
