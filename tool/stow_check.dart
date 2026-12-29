// ignore_for_file: avoid_print
// Tries the parts that use the other Stow apps against what is on this computer:
//   dart run tool/stow_check.dart search lighthouse
//   dart run tool/stow_check.dart ask "How were lighthouses lit?"
//   dart run tool/stow_check.dart write recording.wav en <folder for the transcriber>
import 'dart:io';

import 'package:talestow/src/dictation.dart';
import 'package:talestow/src/stow.dart';

Future<void> main(List<String> args) async {
  final stow = Stow(), clock = Stopwatch()..start();
  void show(List<Found> all) {
    for (final f in all) {
      print('* ${f.title} | ${f.from} | ${f.score.toStringAsFixed(2)}\n  ${f.link}\n  ${f.text}');
    }
    print('-- ${all.length} in ${clock.elapsedMilliseconds} ms');
  }

  try {
    switch (args[0]) {
      case 'search':
        show(stow.searchHighlights(args[1]));
        show(stow.searchArticles(args[1]));
        show(await stow.searchBooks(args[1]));
      case 'ask':
        final from = await stow.sources(args[1]);
        show(from);
        await stow.answer(args[1], from).forEach(stdout.write);
        print('\n-- ${clock.elapsedMilliseconds} ms');
      case 'write':
        final t = Transcriber(Directory(args[3]), stow);
        if (!t.installed) await t.install((_) {});
        print('ready after ${clock.elapsedMilliseconds} ms');
        clock.reset();
        print(await t.transcribe(File(args[1]), args[2], hint: args.elementAtOrNull(4) ?? ''));
        print('-- ${clock.elapsedMilliseconds} ms');
    }
  } finally {
    stow.close();
  }
  exit(0);
}
