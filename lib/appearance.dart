import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The sizes a reader can pick, as a multiple of the device's own text size. 100% is what the
/// reader sees today, so nobody's text changes until they choose.
const textScaleSteps = [1.0, 1.15, 1.3, 1.5, 1.75];
const defaultTextScale = 1.0;

/// The step nearest [saved]; the default when nothing, or something unreadable, was saved.
double nearestTextScale(double? saved) {
  if (saved == null || !saved.isFinite) return defaultTextScale;
  var best = textScaleSteps.first;
  for (final step in textScaleSteps) {
    if ((step - saved).abs() < (best - saved).abs()) best = step;
  }
  return best;
}

String textScaleLabel(double scale) => '${(scale * 100).round()}%';

/// The theme saved under [name]; the device's own until the reader chooses.
ThemeMode themeModeFromName(String? name) =>
    ThemeMode.values.where((m) => m.name == name).firstOrNull ?? ThemeMode.system;

/// The device's text size, times the reader's own step. A device that grows large text less
/// than linearly keeps doing so; Berea only adds its step on top.
class AppTextScaler extends TextScaler {
  final TextScaler device;
  final double factor;
  const AppTextScaler(this.device, this.factor);

  @override
  double scale(double fontSize) => device.scale(fontSize) * factor;

  // The old single-number view of a scaler, which the base class still asks for.
  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is AppTextScaler && other.device == device && other.factor == factor;

  @override
  int get hashCode => Object.hash(device, factor);
}

/// Wraps [child] so every text in the app follows the reader's step. The step 1.0 changes nothing.
Widget withAppTextScale(BuildContext context, double factor, Widget child) {
  if (factor == defaultTextScale) return child;
  final media = MediaQuery.of(context);
  return MediaQuery(
    data: media.copyWith(textScaler: AppTextScaler(media.textScaler, factor)),
    child: child,
  );
}

/// Theme and text size, as Settings shows them. A choice takes effect at once, so the reader
/// sees what it does as they pick it, and stays after Cancel.
class AppearanceSection extends StatelessWidget {
  final ThemeMode themeMode;
  final double textScale;
  final ValueChanged<ThemeMode> onThemeMode;
  final ValueChanged<double> onTextScale;
  const AppearanceSection({
    super.key,
    required this.themeMode,
    required this.textScale,
    required this.onThemeMode,
    required this.onTextScale,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final index = textScaleSteps.indexOf(nearestTextScale(textScale));
    final last = textScaleSteps.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Appearance', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: ThemeMode.system,
              icon: Icon(Icons.brightness_auto_outlined),
              label: Text('Device'),
            ),
            ButtonSegment(
              value: ThemeMode.light,
              icon: Icon(Icons.light_mode_outlined),
              label: Text('Light'),
            ),
            ButtonSegment(
              value: ThemeMode.dark,
              icon: Icon(Icons.dark_mode_outlined),
              label: Text('Dark'),
            ),
          ],
          selected: {themeMode},
          onSelectionChanged: (chosen) => onThemeMode(chosen.first),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('Text size', style: Theme.of(context).textTheme.bodyMedium)),
            Text(
              textScaleLabel(textScaleSteps[index]),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        Row(
          children: [
            ExcludeSemantics(
              child: Text('A', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ),
            Expanded(
              child: Slider(
                value: index.toDouble(),
                min: 0,
                max: last.toDouble(),
                divisions: last,
                label: textScaleLabel(textScaleSteps[index]),
                semanticFormatterCallback: (v) =>
                    'Text size ${textScaleLabel(textScaleSteps[v.round().clamp(0, last)])}',
                onChanged: (v) => onTextScale(textScaleSteps[v.round().clamp(0, last)]),
              ),
            ),
            ExcludeSemantics(
              child: Text('A', style: TextStyle(fontSize: 24, color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'The Lord is my shepherd; I shall not want.',
            style: scriptureStyle(context).copyWith(fontSize: 18, height: 1.6),
          ),
        ),
      ],
    );
  }
}
