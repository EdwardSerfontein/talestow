import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';

/// Speeds as people say them, and as Windows' voices count them.
const speeds = {'0.75×': -3, '1×': 0, '1.25×': 2, '1.5×': 4, '2×': 6};

/// Controls while a scene is read aloud. It has the keyboard, so single keys work.
class ListenBar extends StatelessWidget {
  const ListenBar({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final l = state.listening!;
    final s = state.settings;
    final playPause = l.paused ? state.resumeListening : state.pauseListening;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): playPause,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => state.skip(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => state.skip(1),
        const SingleActivator(LogicalKeyboardKey.keyM): state.markSpoken,
        const SingleActivator(LogicalKeyboardKey.escape): state.stopListening,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  tooltip: 'Sentence before (←)',
                  onPressed: () => state.skip(-1),
                  icon: const Icon(Icons.skip_previous)),
              IconButton(
                  tooltip: l.paused ? 'Go on (Space)' : 'Pause (Space)',
                  onPressed: playPause,
                  icon: Icon(l.paused ? Icons.play_arrow : Icons.pause)),
              IconButton(
                  tooltip: 'Next sentence (→)',
                  onPressed: () => state.skip(1),
                  icon: const Icon(Icons.skip_next)),
              const SizedBox(width: 12),
              FilledButton.icon(
                  onPressed: state.markSpoken,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: const Text('Mark this sentence (M)')),
              const SizedBox(width: 12),
              PopupMenuButton<int>(
                tooltip: 'Speed',
                onSelected: (v) => state.changeVoice((s) => s.rate = v),
                itemBuilder: (_) => [
                  for (final e in speeds.entries)
                    PopupMenuItem(value: e.value, child: Text(e.key))
                ],
                child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(speeds.entries
                            .where((e) => e.value == s.rate)
                            .firstOrNull
                            ?.key ??
                        '1×')),
              ),
              if (state.voices.length > 1)
                Flexible(
                  child: PopupMenuButton<String>(
                    tooltip: 'Voice',
                    onSelected: (v) => state.changeVoice((s) => s.voice = v),
                    itemBuilder: (_) => [
                      for (final (id, name) in state.voices)
                        PopupMenuItem(value: id, child: Text(name))
                    ],
                    child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                            state.voices
                                    .where((v) => v.$1 == s.voice)
                                    .firstOrNull
                                    ?.$2 ??
                                '',
                            overflow: TextOverflow.ellipsis)),
                  ),
                ),
              IconButton(
                  tooltip: 'Stop, and write from here (Esc)',
                  onPressed: state.stopListening,
                  icon: const Icon(Icons.close)),
            ]),
          ),
        ),
      ),
    );
  }
}
