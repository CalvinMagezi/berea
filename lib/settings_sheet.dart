import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'appearance.dart';
import 'backup.dart';
import 'commentary_settings.dart';
import 'data_guard.dart';
import 'practice_reminder_settings.dart';
import 'setup_screen.dart';
import 'reminder_settings.dart';
import 'update_settings.dart';
import 'share_berea.dart';

const minPassphraseLength = 8;

/// The Settings button every place shows in its app bar, as Study does.
class SettingsButton extends StatelessWidget {
  final AppState state;
  const SettingsButton({super.key, required this.state});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Settings',
    icon: const Icon(Icons.settings_outlined),
    onPressed: () => showSettingsSheet(context, state),
  );
}

/// A part of Settings a hint can open straight to.
enum SettingsPart { commentary, lexicon, topics }

/// Opens Settings, scrolled to [show] when given.
Future<void> showSettingsSheet(BuildContext context, AppState state, {SettingsPart? show}) {
  return showDialog<void>(context: context, builder: (_) => _SettingsDialog(state, show: show));
}

class _SettingsDialog extends StatefulWidget {
  final AppState state;
  final SettingsPart? show;
  const _SettingsDialog(this.state, {this.show});

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late Settings draft = widget.state.settings;

  final _parts = {for (final p in SettingsPart.values) p: GlobalKey()};

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_refresh);
    if (widget.show case final part?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _parts[part]!.currentContext;
        if (at != null && at.mounted) Scrollable.ensureVisible(at, alignment: 0.1);
      });
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  /// Theme, text size and line spacing apply as they are picked, so the reader sees the result at
  /// once; the rest of Settings waits for Save.
  void _appearance({ThemeMode? themeMode, double? textScale, double? lineSpacing}) {
    setState(
      () => draft = draft.copyWith(
        themeMode: themeMode,
        textScale: textScale,
        lineSpacing: lineSpacing,
      ),
    );
    widget.state.updateSettings(
      widget.state.settings.copyWith(
        themeMode: themeMode,
        textScale: textScale,
        lineSpacing: lineSpacing,
      ),
    );
  }

  /// Result of the last action, shown inside the dialog where it cannot be hidden.
  String? _message;

  void _say(String message) {
    if (mounted) setState(() => _message = message);
  }

  /// A translation the user owns: CSV, USFM book files, OSIS, Zefania, or a zip of those.
  /// Stays on this device.
  Future<void> _importTranslation(BuildContext context) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'usfm', 'sfm', 'xml', 'osis', 'zip'],
    );
    if (picked.isEmpty) return;
    final files = [for (final f in picked) (name: f.name, bytes: await f.readAsBytes())];
    if (!context.mounted) return;
    final guess = picked.first.name
        .split('.')
        .first
        .replaceAll(RegExp('[^A-Za-z]'), '')
        .toUpperCase();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = TextEditingController(text: guess.length > 8 ? guess.substring(0, 8) : guess);
        return AlertDialog(
          title: const Text('Translation code'),
          content: TextField(
            controller: c,
            autofocus: true,
            maxLength: 8,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: 'NIV, NLT, ESV'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim().toUpperCase()),
              child: const Text('Import'),
            ),
          ],
        );
      },
    );
    if (code == null || code.isEmpty || !context.mounted) return;
    try {
      final n = await widget.state.importTranslation(files, code);
      setState(() => draft = draft.copyWith(translation: code));
      _say('Imported $code: $n verses');
    } catch (e) {
      _say(plainFailure(e, 'The translation could not be imported.'));
    }
  }

  Future<String?> _askPassphrase(BuildContext context, {required bool confirm}) {
    final a = TextEditingController();
    final b = TextEditingController();
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: Text(confirm ? 'Choose a passphrase' : 'Backup passphrase'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: a,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Passphrase'),
              ),
              if (confirm) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: b,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Repeat passphrase'),
                ),
              ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (a.text.length < minPassphraseLength) {
                  setInner(() => error = 'Use at least $minPassphraseLength characters.');
                } else if (confirm && a.text != b.text) {
                  setInner(() => error = 'The passphrases differ.');
                } else {
                  Navigator.pop(ctx, a.text);
                }
              },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  /// A pack from the Berea releases: from a file it installs at once; downloaded, it goes through
  /// the data guard, which shows the size and waits for Wi-Fi when the reader wants.
  Future<void> _installPack(
    BuildContext context, {
    required bool fromFile,
    required String key,
    required String name,
    required String size,
    required Future<void> Function({Uint8List? bytes}) install,
    required String done,
    required String failed,
  }) async {
    Future<void> run(Uint8List? bytes) async {
      try {
        await install(bytes: bytes);
        if (mounted) setState(() {});
        _say(done);
      } catch (e) {
        _say(plainFailure(e, failed));
      }
    }

    if (!fromFile) {
      return startDownload(
        context,
        widget.state.dataGuard,
        DownloadRequest(key: key, name: name, size: size, run: () => run(null), say: _say),
      );
    }
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    await run(await picked.single.readAsBytes());
  }

  Future<void> _installLexicon(BuildContext context, {required bool fromFile}) => _installPack(
    context,
    fromFile: fromFile,
    key: 'lexicon',
    name: 'The full Greek lexicon',
    size: lexiconSize,
    install: widget.state.installLexiconPack,
    done: 'Full lexicon installed.',
    failed: 'The lexicon pack could not be installed.',
  );

  Future<void> _installTopics(BuildContext context, {required bool fromFile}) => _installPack(
    context,
    fromFile: fromFile,
    key: 'topics',
    name: "Nave's and Torrey's topics",
    size: topicsSize,
    install: widget.state.installTopicsPack,
    done: 'Topics installed.',
    failed: 'The topics pack could not be installed.',
  );

  Future<void> _installMiddleLiddell(BuildContext context, {required bool fromFile}) =>
      _installPack(
        context,
        fromFile: fromFile,
        key: 'middleLiddell',
        name: 'The Middle Liddell definitions',
        size: middleLiddellSize,
        install: widget.state.installMiddleLiddellPack,
        done: 'Middle Liddell definitions installed.',
        failed: 'The Middle Liddell pack could not be installed.',
      );

  /// The Download button of a pack, or the wait for Wi-Fi it stands in for.
  Widget _downloadButton(String key, String size, VoidCallback onStart, {String verb = 'Download'}) {
    final guard = widget.state.dataGuard;
    if (guard.isWaiting(key)) {
      return TextButton.icon(
        icon: const Icon(Icons.wifi_find_outlined),
        label: const Text('Waiting for Wi-Fi. Cancel'),
        onPressed: () => guard.cancelWaiting(key),
      );
    }
    return TextButton.icon(
      icon: const Icon(Icons.download_outlined),
      label: Text('$verb, $size'),
      onPressed: onStart,
    );
  }

  /// A dialog where the reader writes to the Berea maker and sees, as they type, the whole message
  /// that will be offered to the share sheet. Nothing is sent from here.
  Future<void> _writeFeedback(BuildContext context) async {
    final version = (await PackageInfo.fromPlatform()).version;
    if (!context.mounted) return;
    final words = TextEditingController();
    final message = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: const Text('Feedback'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: words,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 8,
                  decoration: const InputDecoration(labelText: 'What worked, and what did not'),
                  onChanged: (_) => setInner(() {}),
                ),
                const SizedBox(height: 12),
                Text(
                  'This is the whole message. Berea sends nothing itself; you choose where it goes.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(feedbackMessage(words.text, version: version)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: words.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(ctx, feedbackMessage(words.text, version: version)),
              child: const Text('Choose where to send it'),
            ),
          ],
        ),
      ),
    );
    words.dispose();
    if (message != null) await sendFeedback(message);
  }

  Future<void> _backup(BuildContext context) async {
    final pass = await _askPassphrase(context, confirm: true);
    if (pass == null || !context.mounted) return;
    final bytes = await widget.state.backup(pass);
    final saved = await FilePicker.saveFile(
      fileName: 'berea-backup.berea',
      bytes: bytes,
      type: FileType.any,
    );
    if (saved != null) _say('Backup saved.');
  }

  Future<void> _restore(BuildContext context) async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;
    final bytes = await picked.single.readAsBytes();
    if (!context.mounted) return;
    final pass = await _askPassphrase(context, confirm: false);
    if (pass == null || !context.mounted) return;
    _say('Checking the backup\u2026');
    final BackupContents contents;
    try {
      contents = await widget.state.openBackup(bytes, pass);
    } catch (e) {
      _say(plainFailure(e, 'The backup could not be opened. Nothing changed.'));
      return;
    }
    if (!context.mounted) return;
    String count(String t, String one, String many) {
      final n = contents.tables[t]?.length ?? 0;
      return '$n ${n == 1 ? one : many}';
    }

    final summary = [
      count('notes', 'note', 'notes'),
      count('conversations', 'saved study', 'saved studies'),
      count('study_pages', 'study page', 'study pages'),
      count('highlights', 'highlight', 'highlights'),
      if (contents.hasNotebooks) count('notebooks', 'notebook', 'notebooks'),
      if (contents.imports.isNotEmpty) 'translations ${contents.imports.keys.join(', ')}',
    ].join(', ');
    final replaced = contents.hasNotebooks
        ? 'note, study, plan, highlight and notebook'
        : 'note, study, plan and highlight';
    final notebooksNote = contents.hasNotebooks
        ? ''
        : ' This backup was made before notebooks, so your notebooks are kept.';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace your data?'),
        content: Text(
          'This backup holds $summary. Restoring replaces every $replaced on this device '
          'with it. This cannot be undone.$notebooksNote',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok != true) {
      _say('Restore cancelled. Nothing changed.');
      return;
    }
    try {
      final skipped = widget.state.applyBackup(contents);
      _say(
        skipped.isEmpty
            ? 'Backup restored.'
            : 'Backup restored. These imported translations could not be read: '
                  '${skipped.join(', ')}.',
      );
    } catch (e) {
      _say(plainFailure(e, 'The backup could not be restored.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final translations = widget.state.db.translations();
    return AlertDialog(
      title: const Text('Settings'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppearanceSection(
                themeMode: draft.themeMode,
                textScale: draft.textScale,
                lineSpacing: draft.lineSpacing,
                onThemeMode: (m) => _appearance(themeMode: m),
                onTextScale: (s) => _appearance(textScale: s),
                onLineSpacing: (s) => _appearance(lineSpacing: s),
              ),
              const Divider(height: 24),
              DropdownButtonFormField<String>(
                initialValue: draft.translation,
                decoration: const InputDecoration(labelText: 'Translation'),
                items: [for (final t in translations) DropdownMenuItem(value: t, child: Text(t))],
                onChanged: (t) => setState(() => draft = draft.copyWith(translation: t)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Red letters'),
                subtitle: const Text('The BSB publisher marks the words of Jesus.'),
                value: draft.redLetters,
                onChanged: (on) => setState(() => draft = draft.copyWith(redLetters: on)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Supplied words in italics'),
                subtitle: const Text('Words the BSB translators added so the English reads well.'),
                value: draft.suppliedWords,
                onChanged: (on) => setState(() => draft = draft.copyWith(suppliedWords: on)),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('Import a translation'),
                  onPressed: () => _importTranslation(context),
                ),
              ),
              if (widget.state.setAsideImports.isNotEmpty)
                Text(
                  'Could not load imported translations: ${widget.state.setAsideImports.join(', ')}. '
                  'Import them again from the original files.',
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error),
                ),
              const Divider(height: 24),
              Text(
                'Full Greek lexicon',
                key: _parts[SettingsPart.lexicon],
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                widget.state.db.hasFullLexicon
                    ? 'Installed. Long-press a New Testament verse and tap a word to read it.'
                    : 'Optional, about 9 MB: the complete Liddell-Scott-Jones entries for every '
                          'Greek word in the New Testament (STEPBible, CC BY). Downloaded only if you '
                          'ask, from the Berea releases on GitHub.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (!widget.state.db.hasFullLexicon)
                Wrap(
                  spacing: 8,
                  children: [
                    _downloadButton(
                      'lexicon',
                      lexiconSize,
                      () => _installLexicon(context, fromFile: false),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('From a file'),
                      onPressed: () => _installLexicon(context, fromFile: true),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              Text(
                'Topics',
                key: _parts[SettingsPart.topics],
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                widget.state.db.hasTopicWeb
                    ? "Installed. Search a subject to find Nave's and Torrey's lists of passages on "
                          'it, or a verse such as John 3:16 to find the topics that cite it.'
                    : widget.state.db.hasTopics
                    ? "Installed, from before topics could be found by verse. The new file, about 4 MB, adds the "
                          "topics that cite a verse and the topics that share a topic's passages. It replaces "
                          'the old one and is downloaded only if you ask.'
                    : "Optional, about 4 MB: Nave's Topical Bible (1903) and Torrey's New Topical "
                          'Textbook (1897), public domain, as lists of passages on about 6,000 '
                          'subjects, and the topics that cite each verse. Downloaded only if you ask, '
                          'from the Berea releases on GitHub.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (!widget.state.db.hasTopicWeb)
                Wrap(
                  spacing: 8,
                  children: [
                    _downloadButton(
                      'topics',
                      topicsSize,
                      () => _installTopics(context, fromFile: false),
                      verb: widget.state.db.hasTopics ? 'Update' : 'Download',
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('From a file'),
                      onPressed: () => _installTopics(context, fromFile: true),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              Text('Middle Liddell definitions', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                widget.state.db.hasMiddleLiddell
                    ? 'Installed. Greek entries whose definition is Middle Liddell\'s show it, with its credit.'
                    : 'Optional, under 1 MB: the definitions STEPBible takes from Middle Liddell (the '
                          'Perseus Digital Library, share-alike) for about 2,000 Greek entries. They are '
                          'kept in their own file and downloaded only if you ask, from the Berea releases '
                          'on GitHub.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (!widget.state.db.hasMiddleLiddell)
                Wrap(
                  spacing: 8,
                  children: [
                    _downloadButton(
                      'middleLiddell',
                      middleLiddellSize,
                      () => _installMiddleLiddell(context, fromFile: false),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('From a file'),
                      onPressed: () => _installMiddleLiddell(context, fromFile: true),
                    ),
                  ],
                ),
              const Divider(height: 24),
              Text('Feedback', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Tell the people who make Berea what worked and what did not. You read the whole '
                'message before it goes anywhere.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Write feedback'),
                onPressed: () => _writeFeedback(context),
              ),
              if (canShareApp) ...[
                const Divider(height: 24),
                Text('Share Berea', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'Pass the installed app, and any pack you downloaded, to a friend as files through '
                  'the share sheet. They need no download of their own.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share the app'),
                      onPressed: () async {
                        if (!await shareApp()) _say('This device would not say where Berea is installed.');
                      },
                    ),
                    for (final pack in sharePacks(widget.state))
                      TextButton.icon(
                        icon: const Icon(Icons.share_outlined),
                        label: Text('Share ${pack.label}'),
                        onPressed: () => sharePack(pack),
                      ),
                  ],
                ),
              ],
              if (onPhone(context)) ...[
                const Divider(height: 24),
                Text('Downloads', style: Theme.of(context).textTheme.titleSmall),
                WifiOnlySetting(guard: widget.state.dataGuard),
              ],
              if (!widget.state.firstStepsOn)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Show first steps in the Bible'),
                    onPressed: () {
                      widget.state.setFirstSteps(true);
                      _say('First steps are back above the chapter.');
                    },
                  ),
                ),
              const Divider(height: 24),
              CommentarySettings(
                key: _parts[SettingsPart.commentary],
                state: widget.state,
                onMessage: _say,
              ),
              ReminderSettingsSection(state: widget.state, onMessage: _say),
              PracticeReminderSettings(state: widget.state, onMessage: _say),
              UpdateSettingsSection(state: widget.state, onMessage: _say),
              const Divider(height: 24),
              Text('Your data', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Notes, studies, notebooks, plans and imports live only on this device. A backup is one '
                'encrypted file you keep; without its passphrase nobody, including you, can open it.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Back up'),
                    onPressed: () => _backup(context),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.restore),
                    label: const Text('Restore'),
                    onPressed: () => _restore(context),
                  ),
                ],
              ),
              if (_message != null)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_message!),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            widget.state.updateSettings(draft);
            Navigator.pop(context);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
