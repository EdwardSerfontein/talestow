import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../dictation.dart';

/// Starts writing down speech where the cursor is; the first time, after a download.
Future<void> startDictation(BuildContext context, AppState state) async {
  if (state.dictating != null) return state.stopDictating();
  final item = state.current;
  if (item == null) return;
  if (state.view != BookView.write) state.show(BookView.write);
  if (!state.transcriber.installed) {
    final ready = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SetUp(transcriber: state.transcriber));
    if (ready != true) return;
  }
  await state.dictate(item, state.caret);
}

class _SetUp extends StatefulWidget {
  const _SetUp({required this.transcriber});
  final Transcriber transcriber;

  @override
  State<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends State<_SetUp> {
  double? _done;
  String? _problem;

  Future<void> _install() async {
    setState(() {
      _done = 0;
      _problem = null;
    });
    try {
      await widget.transcriber.install((d) {
        if (mounted && d - _done! >= 0.01) setState(() => _done = d);
      });
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _done = null;
        _problem = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Set up dictation'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dictation needs one download of '
                '${(Transcriber.downloadSize / 1e6).round()} MB: the whisper.cpp program from '
                'GitHub and its speech model from Hugging Face.\n\nAfter that it works without '
                'internet. What you say never leaves this computer.'),
            if (_done != null) ...[
              const SizedBox(height: 20),
              LinearProgressIndicator(value: _done),
            ],
            if (_problem != null) ...[
              const SizedBox(height: 16),
              Text(_problem!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]),
        ),
        actions: _done != null
            ? null
            : [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(onPressed: _install, child: const Text('Download')),
              ],
      );
}

class DictationBar extends StatelessWidget {
  const DictationBar({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final d = state.dictating!;
    final scheme = Theme.of(context).colorScheme;
    return Material(
          color: scheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(d.recording ? Icons.mic : Icons.mic_off, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: ValueListenableBuilder(
                    valueListenable: d.level,
                    builder: (_, level, _) =>
                        LinearProgressIndicator(value: d.recording ? level : 0)),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Text(
                    !d.recording
                        ? 'Writing the last of it…'
                        : d.waiting > 0
                            ? 'Listening, and writing what you said…'
                            : 'Listening. The words appear when you pause. You can say '
                                '“new paragraph”, “open quote” and “close quote”.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 12),
              PopupMenuButton<String>(
                tooltip: 'The language you speak',
                onSelected: (v) => state.changeSettings((s) => s.dictation = v),
                itemBuilder: (_) => [
                  for (final e in dictationLanguages.entries)
                    PopupMenuItem(value: e.key, child: Text(e.value))
                ],
                child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(dictationLanguages[state.settings.dictation] ?? 'English')),
              ),
              if (d.recording)
                FilledButton.icon(
                    onPressed: state.stopDictating,
                    icon: const Icon(Icons.stop, size: 18),
                    label: const Text('Stop (Esc)')),
            ]),
          ),
    );
  }
}
