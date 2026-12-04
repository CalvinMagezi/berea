import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'appearance.dart';
import 'home_shell.dart';
import 'licences.dart';
import 'setup_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledLicences();
  runApp(const BereaApp());
}

const startFailure =
    'Berea could not open the Bible. Close the app and open it again. If this keeps happening, '
    'restart the device and try once more.';

class BereaApp extends StatefulWidget {
  const BereaApp({super.key});

  @override
  State<BereaApp> createState() => _BereaAppState();
}

class _BereaAppState extends State<BereaApp> {
  final _launch = Stopwatch()..start();
  var _settingUp = false;

  /// The reader's theme and text size. Read before the Bible opens, so a reader who chose the
  /// dark theme never sees a light flash while the Bible is set up.
  var _look = const Settings();
  late final Future<AppState> _state = _open();

  Future<AppState> _open() async {
    final prefs = await SharedPreferences.getInstance();
    _showLook(Settings.load(prefs));
    final state = await AppState.bootstrap(
      prefs: prefs,
      onFirstSetup: () => setState(() => _settingUp = true),
    );
    state.addListener(() => _showLook(state.settings));
    return state;
  }

  void _showLook(Settings settings) {
    final changed =
        settings.themeMode != _look.themeMode ||
        settings.textScale != _look.textScale ||
        settings.lineSpacing != _look.lineSpacing;
    if (!changed || !mounted) return;
    setState(() => _look = settings);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Berea',
      debugShowCheckedModeBanner: false,
      theme: bereaTheme(Brightness.light),
      darkTheme: bereaTheme(Brightness.dark),
      themeMode: _look.themeMode,
      builder: (context, child) => LineSpacingScope(
        spacing: _look.lineSpacing,
        child: withAppTextScale(context, _look.textScale, child!),
      ),
      home: FutureBuilder<AppState>(
        future: _state,
        builder: (context, snap) {
          if (snap.hasError) {
            debugPrint('Berea did not start: ${snap.error}\n${snap.stackTrace}');
            final error = snap.error;
            return SetupScreen(failure: error is StartupFailure ? error.message : startFailure);
          }
          if (!snap.hasData) return SetupScreen(settingUp: _settingUp);
          if (_launch.isRunning) {
            _launch.stop();
            debugPrint('Bible ready in ${_launch.elapsedMilliseconds} ms');
          }
          return HomeShell(state: snap.data!);
        },
      ),
    );
  }
}
