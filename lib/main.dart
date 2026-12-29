import 'dart:ui' show AppExitResponse;

import 'package:material_ui/material_ui.dart';

import 'src/app_state.dart';
import 'src/ui/book_page.dart';
import 'src/ui/library_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.start();
  // A link from Findstow.
  if (args.isNotEmpty) state.openLink(args.first);
  runApp(TalestowApp(state: state));
}

class TalestowApp extends StatefulWidget {
  const TalestowApp({super.key, required this.state});
  final AppState state;

  @override
  State<TalestowApp> createState() => _TalestowAppState();
}

class _TalestowAppState extends State<TalestowApp> {
  late final AppLifecycleListener _lifecycle;
  bool _warned = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: widget.state.flush,
      onExitRequested: () async {
        // When the last words can't be saved, closing works only the second time.
        if (widget.state.flush() && !widget.state.finishDictating() || _warned) {
          return AppExitResponse.exit;
        }
        _warned = true;
        return AppExitResponse.cancel;
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  static ThemeData _theme(Brightness brightness, {bool sepia = false}) {
    var scheme =
        ColorScheme.fromSeed(seedColor: const Color(0xFF265C52), brightness: brightness);
    if (sepia) {
      scheme = scheme.copyWith(
        surface: const Color(0xFFF7EEDC),
        onSurface: const Color(0xFF3A2E22),
        surfaceContainerLow: const Color(0xFFFBF5E8),
        surfaceContainer: const Color(0xFFEFE3CC),
        surfaceContainerHigh: const Color(0xFFF3E8D3),
      );
    }
    return ThemeData(colorScheme: scheme, useMaterial3: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final state = widget.state;
          final theme = state.settings.theme;
          return MaterialApp(
            title: 'Talestow',
            debugShowCheckedModeBanner: false,
            themeMode: switch (theme) {
              AppTheme.system => ThemeMode.system,
              AppTheme.dark => ThemeMode.dark,
              _ => ThemeMode.light,
            },
            theme: _theme(Brightness.light, sepia: theme == AppTheme.sepia),
            darkTheme: _theme(Brightness.dark),
            builder: (context, child) => Column(children: [
              if (state.error case final error?)
                Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(children: [
                      Expanded(child: Text(error)),
                      TextButton(onPressed: state.clearError, child: const Text('OK')),
                    ]),
                  ),
                ),
              Expanded(child: child!),
            ]),
            home: state.book == null
                ? LibraryPage(state: state)
                : BookPage(key: ValueKey(state.book!.dir.path), state: state),
          );
        },
      );
}
