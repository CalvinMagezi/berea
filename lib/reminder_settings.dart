import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'daily_reminder.dart';
import 'prayer_sheet.dart' show passageText;

const _sheetPadding = 24.0;

/// Enough lines to show the verse and the prayer line under it in the preview.
const _previewLines = 7;

const deniedMessage =
    'Berea could not turn this on. Check that notifications are allowed for Berea in your '
    'device settings, then try again.';

/// Settings: the daily verse and prayer. Off until turned on, set on this device, and never
/// showing the reader's own prayers. Not shown where this build cannot schedule notifications.
class ReminderSettingsSection extends StatelessWidget {
  final AppState state;
  final ValueChanged<String> onMessage;
  const ReminderSettingsSection({super.key, required this.state, required this.onMessage});

  Future<void> _choose(BuildContext context, {required bool changing}) async {
    final denied = await showReminderSheet(context, state, changing: changing);
    if (denied == true) onMessage(deniedMessage);
  }

  @override
  Widget build(BuildContext context) {
    final platform = state.reminderPlatform;
    if (platform == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => _section(context, platform),
    );
  }

  Widget _section(BuildContext context, ReminderPlatform platform) {
    final r = state.reminder;
    final muted = TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Text('Daily prayer', style: Theme.of(context).textTheme.titleSmall),
        if (state.remindersBlocked) _BlockedNotice(platform: platform),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Verse of the day'),
          subtitle: Text(
            'A notification each morning, set on this device. Your own prayers never appear in it.',
            style: muted,
          ),
          value: r.on,
          onChanged: (on) =>
              on ? _choose(context, changing: false) : state.turnOffReminder().then((_) {}),
        ),
        if (r.on)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('At ${reminderTimeLabel(r.minutes)}'),
            subtitle: Text(
              r.referenceOnly ? 'The reference only on the lock screen' : 'The verse',
              style: muted,
            ),
            trailing: TextButton(
              onPressed: () => _choose(context, changing: true),
              child: const Text('Change'),
            ),
          ),
      ],
    );
  }
}

/// Said when a reminder is on and the system is not letting Berea notify, which looks from outside
/// exactly like a reminder that works. The button goes to where it can be switched back on.
class _BlockedNotice extends StatelessWidget {
  final ReminderPlatform platform;
  const _BlockedNotice({required this.platform});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.notifications_off_outlined, size: 20, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Notifications are switched off for Berea in your device settings, so no '
                  'reminder will arrive until they are on again.',
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
          if (platform.canOpenSystemSettings)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: platform.openSystemSettings,
                child: const Text('Open settings'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Choose a time and what the lock screen shows, then turn it on. Resolves to true when the
/// person said no to notifications, so the caller can say how to allow them.
Future<bool?> showReminderSheet(BuildContext context, AppState state, {required bool changing}) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ReminderSheet(state: state, changing: changing),
    );

class _ReminderSheet extends StatefulWidget {
  final AppState state;
  final bool changing;
  const _ReminderSheet({required this.state, required this.changing});

  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  late var _minutes = widget.changing ? widget.state.reminder.minutes : defaultReminderMinutes;
  late var _referenceOnly = widget.state.reminder.referenceOnly;
  var _asking = false;

  Future<void> _other() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _minutes ~/ 60, minute: _minutes % 60),
    );
    if (picked != null) setState(() => _minutes = picked.hour * 60 + picked.minute);
  }

  Future<void> _turnOn() async {
    setState(() => _asking = true);
    var on = false;
    try {
      on = await widget.state.turnOnReminder(_minutes, referenceOnly: _referenceOnly);
    } finally {
      if (mounted) Navigator.pop(context, on ? null : true);
    }
  }

  /// Today's message as the notification will show it.
  (String, String) _preview() {
    final s = widget.state;
    final verse = s.verseOfTheDay(DateTime.now());
    if (verse == null) return ('Verse of the day', 'There is no verse of the day in this Bible.');
    if (_referenceOnly) return ('Verse of the day', verse.label);
    return (verse.label, passageText(s.db.passage(verse, translation: s.settings.translation)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final custom = !reminderTimes.contains(_minutes);
    final (title, body) = _preview();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(_sheetPadding, 0, _sheetPadding, _sheetPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Verse of the day', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'The verse of the day, at the time you choose. Set on this device; nothing is sent.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          Text('When', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final t in reminderTimes)
                ChoiceChip(
                  label: Text(reminderTimeLabel(t)),
                  selected: _minutes == t,
                  onSelected: (_) => setState(() => _minutes = t),
                ),
              ChoiceChip(
                label: Text(custom ? reminderTimeLabel(_minutes) : 'Other time'),
                selected: custom,
                onSelected: (_) => _other(),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text('On the lock screen', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('The verse')),
              ButtonSegment(value: true, label: Text('Reference only')),
            ],
            selected: {_referenceOnly},
            onSelectionChanged: (v) => setState(() => _referenceOnly = v.first),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Berea · preview', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(body, maxLines: _previewLines, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _asking ? null : _turnOn,
            child: Text(widget.changing ? 'Save' : 'Turn on'),
          ),
          if (!widget.changing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Your device will ask to allow notifications from Berea.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
