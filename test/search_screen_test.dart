import 'dart:io';

import 'package:berea/app_state.dart';
import 'package:berea/book_scope_bar.dart';
import 'package:berea/book_words_screen.dart';
import 'package:berea/commentary_packs.dart';
import 'package:berea/commentary_sheet.dart';
import 'package:berea/extras_hint.dart';
import 'package:berea/search_screen.dart';
import 'package:berea/theme.dart';
import 'package:berea/word_study_screen.dart';
import 'package:berea_harness/berea_harness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/bible.dart';

// Tall, because the list builds lazily and the full Bible has more lines above the ones asserted.
const _phone = Size(600, 5000);
const _afterDelay = Duration(milliseconds: 400);
const _searchWait = Duration(seconds: 3);

void main() {
  verifyCommentaryPacks = false;
  if (needsBibleText case final why?) {
    test('these tests open the built Bible', () {}, skip: why);
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureBereaDbAssets();
  final dirs = <Directory>[];
  tearDownAll(() {
    for (final d in dirs) {
      d.deleteSync(recursive: true);
    }
  });

  /// A fresh app. The topics pack is attached empty unless [withTopics] is false, so the offer to
  /// download it does not sit among what the other tests look for.
  Future<AppState> open({bool withTopics = true}) async {
    final dir = Directory.systemTemp.createTempSync('berea-search');
    dirs.add(dir);
    SharedPreferences.setMockInitialValues({'tipT14Done': true});
    final state = await AppState.bootstrap(
      supportDir: dir,
      prefs: await SharedPreferences.getInstance(),
    );
    if (withTopics) {
      sqlite3.open(state.topicsPackPath)
        ..execute('CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT)')
        ..execute(
          'CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord))',
        )
        ..dispose();
      state.db.attachTopics(state.topicsPackPath);
    }
    return state;
  }

  Future<void> search(WidgetTester tester, AppState state, String query) async {
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: bereaTheme(Brightness.light), home: SearchScreen(state: state)),
    );
    await tester.enterText(find.byType(TextField), query);
    await tester.pump(_afterDelay);
    // The search runs on another isolate, which only real time advances.
    await tester.runAsync(() => Future<void>.delayed(_searchWait));
    await tester.pumpAndSettle();
  }

  /// Lets a search that a tap started run to its end, on another isolate.
  Future<void> searchAgain(WidgetTester tester) async {
    await tester.pump(_afterDelay);
    await tester.runAsync(() => Future<void>.delayed(_searchWait));
    await tester.pumpAndSettle();
  }

  /// Where the strip's bar for [book] is, so a test can tap it.
  Offset barOf(WidgetTester tester, int book) {
    final box = tester.getRect(
      find.descendant(of: find.byType(BookStrip), matching: find.byType(CustomPaint)).first,
    );
    final bar = (box.width - 65 - 4) / 66;
    final i = book - 1;
    return Offset(box.left + i * (bar + 1) + (i >= 39 ? 4 : 0) + bar / 2, box.center.dy);
  }

  testWidgets('"Jesus" finds verses, under a header that names how they were found', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'Jesus');
    expect(find.textContaining('Exact words ·'), findsOneWidget);
    expect(find.text('No verse in the BSB has those words.'), findsNothing);
    expect(find.textContaining('Matthew 1:1'), findsWidgets);
  });

  testWidgets('a word in no verse says so', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'zzzqqq');
    expect(find.text('No verse in the ${state.settings.translation} has those words.'), findsOneWidget);
  });

  testWidgets('a lone function word says it is in too many verses', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'the');
    expect(find.text('"the" is in too many verses to list. Add another word.'), findsOneWidget);
  });

  testWidgets('a misspelt word offers the words one letter away, and a tap searches the word', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'Jeus');
    expect(find.text('No verses have "jeus". Words one letter away that verses do have:'), findsOneWidget);
    await tester.tap(find.text('jesus'));
    await tester.pump(_afterDelay);
    await tester.runAsync(() => Future<void>.delayed(_searchWait));
    await tester.pumpAndSettle();
    expect(find.textContaining('Exact words ·'), findsOneWidget);
  });
  /// How STEPBible tags "holy", for the BSB-only test database that has no original words: hagios
  /// in two New Testament verses, qadosh in one Old Testament verse.
  void addHolyWords(AppState state) {
    final raw = state.db.db;
    // The full database tags thousands of words; the counts asserted here assume only these three.
    raw.execute('DELETE FROM words');
    raw.execute('DELETE FROM lexicon');
    // The BSB's renderings of these numbers would push the lines under test off screen.
    if (raw.select("SELECT 1 FROM sqlite_master WHERE name = 'bsb_renderings'").isNotEmpty) {
      raw.execute('DELETE FROM bsb_renderings');
    }
    void word(int book, int chapter, int verse, String original, String translit, String strongs) =>
        raw.execute('INSERT OR IGNORE INTO words VALUES (?, ?, ?, 1, ?, ?, ?, ?, ?)', [
          book,
          chapter,
          verse,
          original,
          translit,
          'holy',
          strongs,
          strongs.startsWith('G') ? 'A-NSM' : 'HAamsa',
        ]);
    word(43, 14, 26, 'ἅγιον', 'hagion', 'G0040');
    word(46, 3, 17, 'ἅγιος', 'hagios', 'G0040');
    word(3, 19, 2, 'קָדוֹשׁ', 'qa.dosh', 'H6918');
    for (final l in [
      ['G0040G', 'G0040', 'ἅγιος', 'hagios', 'G:A', 'holy', 'set apart for God'],
      ['H6918G', 'H6918', 'קָדוֹשׁ', 'qa.dosh', 'H:A', 'holy', 'sacred, holy'],
    ]) {
      raw.execute('INSERT OR IGNORE INTO lexicon VALUES (?, ?, ?, ?, ?, ?, ?)', l);
    }
    state.db.buildWordIndex();
  }

  /// A commentary pack with two comments on holiness, installed the way a downloaded one is. With
  /// [secondWork], a second work in the pack has one comment on holiness in Romans.
  Future<void> installHolyCommentary(AppState state, {bool secondWork = false}) async {
    final dir = Directory.systemTemp.createTempSync('berea-search-pack');
    dirs.add(dir);
    final path = '${dir.path}/commentary-core.sqlite';
    final db = sqlite3.open(path)..execute(commentaryPackSchema);
    db
      ..execute("INSERT INTO meta VALUES ('format', '$commentaryPackFormat')")
      ..execute("INSERT INTO meta VALUES ('pack', 'core')")
      ..execute(
        "INSERT INTO modules VALUES ('MHCC', 'Matthew Henry''s Concise Commentary', "
        "'Matthew Henry', 'Public domain', 'test', 0)",
      );
    for (final e in [
      [3, 19, 2, 2, 'Be ye holy, for the LORD your God is holy. Holiness is the aim of every law.'],
      [46, 3, 16, 17, 'The church of God is holy ground, and he who defiles it will be destroyed.'],
    ]) {
      db.execute(
        "INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) "
        "VALUES ('MHCC', ?, ?, ?, ?, ?)",
        e,
      );
    }
    if (secondWork) {
      db
        ..execute("INSERT INTO modules VALUES ('JFB', 'Jamieson, Fausset and Brown', 'JFB', 'Public domain', 'test', 1)")
        ..execute(
          "INSERT INTO entries(module, book, chapter, verse_start, verse_end, html_or_text) "
          "VALUES ('JFB', 45, 6, 22, 22, 'Holy is the fruit, and the end everlasting life.')",
        );
    }
    db.execute("INSERT INTO entries_fts(entries_fts) VALUES('rebuild')");
    db.dispose();
    await state.commentary.installFromFile(path);
  }

  testWidgets('"Holy" puts the words behind it first, each saying why, then the verses', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'Holy');
    expect(find.textContaining('Word studies · 2 Hebrew and Greek words'), findsOneWidget);
    expect(find.textContaining('ἅγιος'), findsOneWidget);
    expect(find.textContaining('hagios'), findsOneWidget);
    expect(find.textContaining('STEPBible glosses it "holy" twice'), findsOneWidget);
    expect(find.textContaining('Greek · G0040 · used 2 times in 2 verses'), findsOneWidget);
    expect(find.textContaining('Hebrew · H6918 · used 1 time in 1 verse'), findsOneWidget);
    expect(find.textContaining('Exact words ·'), findsOneWidget);
    final words = tester.getTopLeft(find.textContaining('Word studies ·')).dy;
    final verses = tester.getTopLeft(find.textContaining('Exact words ·')).dy;
    expect(words, lessThan(verses), reason: 'a single word is looked into before it is listed');
  });

  testWidgets('a book named in the box offers the words it uses, and a word opens on that book', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'Leviticus 19');
    expect(find.text('Go to Leviticus 19'), findsOneWidget);
    expect(find.text('Words in Leviticus'), findsOneWidget);
    await tester.tap(find.text('Words in Leviticus'));
    await tester.pumpAndSettle();
    expect(find.byType(BookWordsScreen), findsOneWidget);
    await tester.tap(find.text('Only in Leviticus 1'));
    await tester.pump();
    await tester.tap(find.textContaining('qa.dosh'));
    await tester.pumpAndSettle();
    expect(find.byType(WordStudyScreen), findsOneWidget);
    expect(find.text('IN LEVITICUS'), findsOneWidget);
  });

  testWidgets('a book with no Hebrew or Greek words in the database offers no word list', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'Genesis 1');
    expect(find.text('Go to Genesis 1'), findsOneWidget);
    expect(find.textContaining('Words in'), findsNothing);
  });

  testWidgets('a long query, most likely a verse being recalled, lists verses before words', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'love your enemies');
    expect(find.textContaining('Exact words ·'), findsOneWidget);
    expect(find.textContaining('Matthew 5:44'), findsWidgets);
    expect(find.textContaining('No commentaries are downloaded'), findsNothing);
  });

  testWidgets('a word study opens from its row, on the word and not on a verse', (tester) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'Holy');
    await tester.tap(find.textContaining('hagios'));
    await tester.pumpAndSettle();
    expect(find.byType(WordStudyScreen), findsOneWidget);
    expect(find.text('Word study'), findsOneWidget);
    expect(find.text('ἅγιος'), findsOneWidget);
    expect(find.text("Scholar's lexicon entry"), findsOneWidget);
    expect(find.textContaining('used 2 times'), findsNothing, reason: 'the study has its own words');
    expect(find.textContaining('You will find it twice in 2 verses'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('OTHER WORDS GLOSSED'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('OTHER WORDS GLOSSED'), findsOneWidget, reason: 'qadosh is one tap away');
  });

  testWidgets('the chips show one kind at a time, with how many there are', (tester) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await tester.runAsync(() => installHolyCommentary(state));
    await search(tester, state, 'Holy');
    expect(find.widgetWithText(ChoiceChip, 'All'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Word studies 2'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Commentary 2'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is ChoiceChip && w.label is Text && (w.label as Text).data!.startsWith('Verses '),
      ),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'Word studies 2'));
    await tester.pump();
    expect(find.textContaining('Word studies ·'), findsOneWidget);
    expect(find.textContaining('Exact words ·'), findsNothing);
    expect(find.textContaining('Commentary · 2 comments in 1 work'), findsNothing);
    expect(find.text('Show all 2 word studies'), findsNothing, reason: 'it is all of them now');

    await tester.tap(find.widgetWithText(ChoiceChip, 'Commentary 2'));
    await tester.pump();
    expect(find.textContaining('Commentary · 2 comments in 1 work'), findsOneWidget);
    expect(find.textContaining('Word studies ·'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pump();
    expect(find.textContaining('Word studies ·'), findsOneWidget);
    expect(find.textContaining('Commentary · 2 comments in 1 work'), findsOneWidget);
    expect(find.textContaining('Exact words ·'), findsOneWidget);
  });

  testWidgets('commentary on the word is listed by work, with the words marked', (tester) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await tester.runAsync(() => installHolyCommentary(state));
    await search(tester, state, 'Holy');
    expect(
      find.textContaining('Commentary · 2 comments in 1 work, best matches first'),
      findsOneWidget,
    );
    expect(find.textContaining("Matthew Henry's Concise Commentary · 2 comments"), findsOneWidget);
    expect(find.textContaining('Leviticus 19:2'), findsOneWidget);
    expect(find.textContaining('Be ye holy'), findsOneWidget);
    final snippet = tester.widget<Text>(find.textContaining('Be ye holy'));
    final bold = <String>[];
    snippet.textSpan!.visitChildren((span) {
      if (span is TextSpan && span.style?.fontWeight == FontWeight.w700) bold.add(span.text!);
      return true;
    });
    expect(bold, containsAll(['holy', 'Holiness']));
  });

  testWidgets('a commentary row opens the commentary on its passage', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => installHolyCommentary(state));
    await search(tester, state, 'Holy');
    await tester.tap(find.textContaining('Leviticus 19:2'));
    await tester.pumpAndSettle();
    expect(find.byType(CommentaryPanel), findsOneWidget);
    expect(find.textContaining('Be ye holy, for the LORD'), findsWidgets);
  });

  testWidgets('with no commentary downloaded, a word search offers the download', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'Holy');
    expect(
      find.textContaining('No commentaries are downloaded yet, so none were searched.'),
      findsOneWidget,
    );
    expect(find.text('Download in Settings'), findsOneWidget);
  });

  testWidgets('a Strong\'s number lists that word, and clearing the box clears the results', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await search(tester, state, 'g40');
    expect(find.textContaining('Word studies · 1 Hebrew and Greek word'), findsOneWidget);
    expect(find.textContaining("the Strong's number you typed"), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Word studies'), findsNothing);
    expect(find.byTooltip('Clear'), findsNothing);
  });
  testWidgets('an empty box says what Search does, and an example runs when tapped', (tester) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    tester.view.physicalSize = _phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: bereaTheme(Brightness.light), home: SearchScreen(state: state)),
    );
    expect(find.textContaining('Look a word up in the verses'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, 'G26'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'G26');
    await tester.runAsync(() => Future<void>.delayed(_searchWait));
    await tester.pumpAndSettle();
    expect(find.textContaining('Look a word up in the verses'), findsNothing);
    expect(find.textContaining('Word studies ·'), findsNothing, reason: 'G26 is not in the fixture');
    expect(find.text('No verse in the BSB has those words.'), findsOneWidget);
  });

  testWidgets('a subject finds Nave and Torrey topics, opens one, and a passage opens the reader', (
    tester,
  ) async {
    final state = (await tester.runAsync(() => open(withTopics: false)))!;
    final pack = '${state.supportDir.path}/t.sqlite';
    sqlite3.open(pack)
      ..execute('''
        CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
        CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
        INSERT INTO topics VALUES (1, 'Torrey', 'Forgiveness'), (2, 'Nave', 'Pardon');
        INSERT INTO topic_lines VALUES (1, 0, 'Is promised', '19:86:5:5:86;40:6:14:15:6'), (2, 0, 'See FORGIVENESS', '');
      ''')
      ..dispose();
    state.db.attachTopics(pack);
    await search(tester, state, 'forgiveness');
    expect(find.textContaining('Topics · 1'), findsOneWidget);
    expect(find.text("Torrey's New Topical Textbook (1897) · 1 line with passages"), findsOneWidget);
    await tester.tap(find.text('Forgiveness'));
    await tester.pumpAndSettle();
    expect(find.text('Is promised'), findsOneWidget);
    expect(find.text('Psalms 86:5'), findsOneWidget);
    expect(find.text('Matthew 6:14-15'), findsOneWidget);
    await tester.tap(find.text('Matthew 6:14-15'));
    await tester.pumpAndSettle();
  });

  testWidgets('without the topics pack a subject search says where to get it', (tester) async {
    final state = (await tester.runAsync(() => open(withTopics: false)))!;
    await search(tester, state, 'forgiveness');
    await tester.scrollUntilVisible(
      find.textContaining('Nave\'s Topical Bible and Torrey\'s New Topical Textbook'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Nave\'s Topical Bible and Torrey\'s New Topical Textbook'), findsOneWidget);
  });

  /// A topics pack of [topics] (work, name, lines of label and passages) with the verse and related
  /// topic indexes, at [path].
  void webPack(String path, List<(String, String, List<(String, List<TopicRef>)>)> topics) {
    final raw = sqlite3.open(path)
      ..execute('''
        CREATE TABLE topics(id INTEGER PRIMARY KEY, work TEXT, name TEXT);
        CREATE TABLE topic_lines(topic_id INTEGER, ord INTEGER, label TEXT, refs TEXT, PRIMARY KEY(topic_id, ord));
        CREATE TABLE topic_chapters(book INTEGER, chapter INTEGER, topics BLOB, PRIMARY KEY(book, chapter)) WITHOUT ROWID;
        CREATE TABLE topic_related(topic_id INTEGER PRIMARY KEY, related BLOB);
      ''');
    final forWeb = <WebTopic>[];
    for (var i = 0; i < topics.length; i++) {
      final (work, name, lines) = topics[i];
      raw.execute('INSERT INTO topics VALUES (?, ?, ?)', [i + 1, work, name]);
      for (var o = 0; o < lines.length; o++) {
        raw.execute('INSERT INTO topic_lines VALUES (?, ?, ?, ?)', [
          i + 1,
          o,
          lines[o].$1,
          encodeTopicRefs(lines[o].$2),
        ]);
      }
      forWeb.add((id: i + 1, lines: [for (final l in lines) TopicLine(l.$1, l.$2)]));
    }
    final web = buildTopicWeb(forWeb, (book, chapter) => 40);
    for (final e in web.chapters.entries) {
      raw.execute('INSERT INTO topic_chapters VALUES (?, ?, ?)', [e.key ~/ 1000, e.key % 1000, e.value]);
    }
    for (final e in web.related.entries) {
      raw.execute('INSERT INTO topic_related VALUES (?, ?)', [e.key, e.value]);
    }
    raw.dispose();
  }

  TopicRef passage(int book, int chapter, int verse, [int? verseEnd]) =>
      (book: book, chapter: chapter, verse: verse, verseEnd: verseEnd ?? verse, chapterEnd: chapter);

  testWidgets('a verse lists the topics that cite it, and a topic lists those that share its passages', (
    tester,
  ) async {
    final state = (await tester.runAsync(() => open(withTopics: false)))!;
    final pack = '${state.supportDir.path}/web.sqlite';
    webPack(pack, [
      ('Nave', 'Faith', [('IN CHRIST', [passage(43, 3, 14, 18)])]),
      ('Torrey', 'Belief', [('Brings life', [passage(43, 3, 15, 17)])]),
      ('Nave', 'Water', [('', [passage(43, 4, 14)])]),
    ]);
    state.db.attachTopics(pack);
    await search(tester, state, 'John 3:16');
    expect(find.text('Topics that cite John 3:16 · 2'), findsOneWidget);
    expect(find.text('Nave · IN CHRIST'), findsOneWidget);
    expect(find.text('Torrey · Brings life'), findsOneWidget);
    expect(find.text('Water'), findsNothing);

    await tester.tap(find.text('Belief'));
    await tester.pumpAndSettle();
    expect(find.text('Brings life'), findsOneWidget);
    expect(find.text('Topics that share its passages'), findsOneWidget);
    expect(find.text('Nave · 3 shared verses'), findsOneWidget);
    await tester.tap(find.text('Faith'));
    await tester.pumpAndSettle();
    expect(find.text('IN CHRIST'), findsOneWidget);
    expect(find.text('Torrey · 3 shared verses'), findsOneWidget);
  });

  testWidgets('a verse no topic cites says so, and a chapter or a range lists no topics', (tester) async {
    final state = (await tester.runAsync(() => open(withTopics: false)))!;
    final pack = '${state.supportDir.path}/web.sqlite';
    webPack(pack, [
      ('Nave', 'Faith', [('', [passage(43, 3, 16)])]),
    ]);
    state.db.attachTopics(pack);
    await search(tester, state, 'John 3:17');
    expect(find.text("No topic in Nave's or Torrey's lists cites John 3:17."), findsOneWidget);
    await search(tester, state, 'John 3');
    expect(find.textContaining('Topics that cite'), findsNothing);
    await search(tester, state, 'John 3:16-17');
    expect(find.textContaining('Topics that cite'), findsNothing);
  });

  testWidgets('a verse search without the topics pack, or with an older one, says what to download', (
    tester,
  ) async {
    final none = (await tester.runAsync(() => open(withTopics: false)))!;
    await search(tester, none, 'John 3:16');
    expect(find.text('Topics that cite John 3:16'), findsOneWidget);
    expect(find.text(searchTopicsOfVerseHint), findsOneWidget);
    expect(find.text('Download in Settings'), findsOneWidget);

    final old = (await tester.runAsync(open))!;
    await search(tester, old, 'John 3:16');
    expect(find.text(searchTopicsOfVerseUpdateHint), findsOneWidget);
    expect(find.text('Update in Settings'), findsOneWidget);
  });

  testWidgets('the strip shows where the word is, and a testament narrows every kind of result', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    addHolyWords(state);
    await tester.runAsync(() => installHolyCommentary(state));
    await search(tester, state, 'Holy');
    expect(find.byType(BookStrip), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Whole Bible'), findsOneWidget);
    expect(find.textContaining('Tap a bar to narrow to that book.'), findsOneWidget);
    expect(find.textContaining('Leviticus 19:2'), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Old Testament'));
    await searchAgain(tester);
    expect(find.textContaining('Exact words · '), findsOneWidget);
    expect(find.textContaining('verses in Old Testament, in Bible order'), findsWidgets);
    expect(find.textContaining('John 14:26'), findsNothing);
    expect(find.textContaining('Leviticus 19:2'), findsWidgets);
    expect(find.textContaining('not used in Old Testament'), findsOneWidget, reason: 'hagios is Greek');
    expect(find.textContaining('used 1 time in 1 verse of STEPBible\'s Leningrad text in Old Testament'), findsOneWidget);
    expect(find.textContaining('Commentary on Old Testament · 1 comment in 1 work'), findsOneWidget);
    expect(find.byType(BookStrip), findsOneWidget, reason: 'the whole Bible is still drawn');

    await tester.tap(find.widgetWithText(ChoiceChip, 'Whole Bible'));
    await searchAgain(tester);
    expect(find.textContaining('in Old Testament'), findsNothing);
    expect(find.textContaining('Commentary · 2 comments in 1 work'), findsOneWidget);
  });

  testWidgets('a tap on a bar picks the book under it, and a second tap widens again', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'grace');
    // Romans, where grace is most.
    await tester.tapAt(barOf(tester, 45));
    await searchAgain(tester);
    expect(find.widgetWithText(ChoiceChip, 'Romans'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Romans')).selected, isTrue);
    expect(find.textContaining('verses in Romans, in Bible order'), findsWidgets);
    expect(find.textContaining('Romans · '), findsWidgets, reason: 'the line under the strip names the book');
    expect(find.textContaining('Tap its bar again to widen.'), findsOneWidget);
    expect(find.textContaining('Matthew 1:1'), findsNothing);

    await tester.tapAt(barOf(tester, 45));
    await searchAgain(tester);
    expect(find.textContaining('in Romans'), findsNothing);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Whole Bible')).selected, isTrue);
  });

  testWidgets('the Book choice lists the 66 books with their counts, and a scope with nothing says so', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    // The full database has word studies for "grace" that are listed even where they are not used;
    // this test is about a scope with nothing at all.
    state.db.db.execute('DELETE FROM words');
    state.db.db.execute('DELETE FROM lexicon');
    await search(tester, state, 'grace');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Book'));
    await tester.pumpAndSettle();
    Finder inList(String text) => find.descendant(of: find.byType(BottomSheet), matching: find.text(text));
    expect(inList('Old Testament'), findsOneWidget);
    expect(inList('Genesis'), findsOneWidget);
    expect(inList('none'), findsWidgets, reason: 'a book with no verse of grace says so');
    await tester.ensureVisible(inList('Obadiah'));
    await tester.pumpAndSettle();
    await tester.tap(inList('Obadiah'));
    await searchAgain(tester);
    expect(
      find.text('Nothing in Obadiah has those words. Pick another book above, or the whole Bible.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, 'Whole Bible'), findsOneWidget, reason: 'the way back is in view');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Whole Bible'));
    await searchAgain(tester);
    expect(find.textContaining('Exact words ·'), findsOneWidget);
  });

  testWidgets('a group shows a hundred verses and reads a hundred more when asked', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'God');
    expect(find.textContaining(RegExp(r'Exact words · 100 of [\d,]+ verses, in Bible order')), findsOneWidget);
    final more = find.textContaining('Show 100 more');
    await tester.scrollUntilVisible(more, 800, scrollable: find.byType(Scrollable).first);
    await tester.tap(more);
    await tester.pumpAndSettle();
    // The header scrolled out of the list when the button was reached; bring it back.
    await tester.scrollUntilVisible(
      find.textContaining('Exact words ·'),
      -800,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining(RegExp(r'Exact words · 200 of [\d,]+ verses, in Bible order')), findsOneWidget);
  });

  testWidgets('each translation is counted, and a tap searches that one without changing the reader', (
    tester,
  ) async {
    final state = (await tester.runAsync(open))!;
    state.db.importCsv('Book,Chapter,Verse,Text\nJohn,3,16,For God so loved the world\n', 'TST');
    await search(tester, state, 'God');
    expect(find.text('Verses with the exact words, by translation'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'TST 1'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is ChoiceChip && (w.label as Text).data!.startsWith('BSB ')), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'TST 1'));
    await searchAgain(tester);
    expect(find.text('Exact words · 1 verse, in Bible order'), findsOneWidget);
    expect(find.textContaining('John 3:16'), findsWidgets);
    expect(state.settings.translation, isNot('TST'), reason: 'reading keeps its own translation');
  });

  testWidgets('a commentary work can be picked, and the others stay offered', (tester) async {
    final state = (await tester.runAsync(open))!;
    await tester.runAsync(() => installHolyCommentary(state, secondWork: true));
    await search(tester, state, 'Holy');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Commentary 3'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'All works 3'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, "Matthew Henry's Concise Commentary 2"), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jamieson, Fausset and Brown 1'));
    await searchAgain(tester);
    expect(find.textContaining('Commentary · 1 comment in 1 work'), findsOneWidget);
    expect(find.textContaining('Romans 6:22'), findsOneWidget);
    expect(find.textContaining('Leviticus 19:2'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, "Matthew Henry's Concise Commentary 2"), findsOneWidget);
  });

  testWidgets('clearing the box forgets the scope, as Berea keeps no search history', (tester) async {
    final state = (await tester.runAsync(open))!;
    await search(tester, state, 'grace');
    await tester.tap(find.widgetWithText(ChoiceChip, 'New Testament'));
    await searchAgain(tester);
    expect(find.textContaining('in New Testament'), findsWidgets);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'grace');
    await searchAgain(tester);
    expect(find.textContaining('in New Testament'), findsNothing);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Whole Bible')).selected, isTrue);
  });
}
