import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:talestow/main.dart';
import 'package:talestow/src/app_state.dart';
import 'package:talestow/src/book.dart';
import 'package:talestow/src/dictation.dart';
import 'package:talestow/src/passages.dart';
import 'package:talestow/src/stow.dart';
import 'package:talestow/src/text.dart';
import 'package:talestow/src/ui/editor.dart';

final _lamp = Found('Lamps', 'Wikibooks', 'Keepers wound the clockwork every two hours.',
    'libstow://page?book=b1&path=Lamps');

class FakeStow extends Stow {
  FakeStow(String home) : super(environment: {'LOCALAPPDATA': home});
  final opened = <String>[];
  @override
  Map<String, String> get books => {'b1': 'Wikibooks'};
  @override
  Future<List<Found>> searchBooks(String question, {int limit = 6, int length = 110}) async =>
      question.contains('nothing') ? [] : [_lamp];
  @override
  Stream<String> answer(String question, List<Found> sources) =>
      Stream.fromIterable(['By ', 'clockwork [1].']);
  @override
  Future<void> open(String link) async => opened.add(link);
}

class FakeTranscriber extends Transcriber {
  FakeTranscriber(super.dir, super.stow);
  final said = <String>[], hints = <String>[];
  bool broken = false;
  @override
  bool get installed => true;
  @override
  Future<String> transcribe(File wav, String language, {String hint = ''}) async {
    hints.add(hint);
    if (broken) throw StowException('No.');
    return said.removeAt(0);
  }
}

Int16List tone(double seconds, double loud) => Int16List.fromList([
      for (var i = 0; i < seconds * sampleRate; i++) (loud * sin(i / 6)).round()
    ]);

void main() {
  test('questions: words, names, searches', () {
    expect(keywords('How do I remove an item from a list?'), ['remove', 'item', 'list']);
    expect(keywords("What's Ray Charles's birthday in 1930?"),
        ['Ray', 'Charles', 'birthday', '1930']);
    expect(namePhrase('When was Ray Charles born?'), 'Ray Charles');
    expect(namePhrase('how are you'), isNull);
    expect(searches(['lenses', 'old', 'lighthouses']),
        ['lenses old lighthouses', 'lenses lighthouses', 'old lighthouses', 'lenses old',
          'lighthouses lenses', 'lighthouses', 'lenses']);
  });

  test('pages: paragraphs and the best passage', () {
    const html = '<html><head><title>Lists</title><style>p{}</style></head><body class="x">'
        '<nav>Menu menu menu menu menu menu</nav><p>Python has many built-in types for your data.</p>'
        '<p>To remove an <b>item</b> from a list, call list.remove(x) or use del &amp; an index.</p>'
        '<table><tr><td>a b c d e f g</td></tr></table>'
        '<P>Tuples can&#39;t be changed once they are made.</P>'
        '<script>var x = "<p>no no no no no no no</p>";</script></body></html>';
    final all = pageParagraphs(html);
    expect(all, hasLength(3));
    expect(all[2], "Tuples can't be changed once they are made.");
    final best = bestPassage(all, keywords('how to remove items from a list'), 15)!;
    expect(best.text, startsWith('To remove an item'));
    expect(best.at, 1);
    final long = bestPassage(
        ['${'word ' * 300}lantern ${'word ' * 300}'.trim()], ['lantern'], 50)!;
    expect(long.text, contains('lantern'));
    expect(countWords(long.text), 50);
  });

  test('speech is cut at pauses and silence is left out', () {
    final c = SpeechCutter();
    final pieces = <Int16List>[];
    void hear(Int16List s) {
      for (var i = 0; i < s.length; i += 1600) {
        final piece = c.add(s.sublist(i, min(i + 1600, s.length)));
        if (piece != null) pieces.add(piece);
      }
    }

    hear(tone(1, 20));
    hear(tone(5, 6000));
    hear(tone(1, 20));
    expect(pieces, isEmpty); // too short to be worth it yet
    hear(tone(7, 6000));
    hear(tone(1, 20));
    expect(pieces, hasLength(1));
    hear(tone(40, 20)); // silence
    expect(pieces, hasLength(1));
    hear(tone(30, 6000)); // no pause at all
    expect(pieces, hasLength(2));
    final last = c.finish()!;
    // Nothing that was said is lost.
    final said = [...pieces, last].fold(0, (n, s) => n + s.where((v) => v.abs() > 100).length);
    final all = tone(42, 6000).where((v) => v.abs() > 100).length;
    expect(said, closeTo(all, all * 0.01));
    expect(c.finish(), isNull);
    expect(c.heard, isTrue);
    expect((SpeechCutter()..add(Int16List(16000))).heard, isFalse);
    final wav = wavFile(Int16List.fromList([1, -1]));
    expect(wav.length, 48);
    expect(String.fromCharCodes(wav.take(4)), 'RIFF');
  });

  test('spoken marks and curly quotes', () {
    expect(cleanSpeech(' [Music] She left. New paragraph. nobody (coughs) spoke.\n'),
        'She left.\nNobody spoke.');
    expect(cleanSpeech('Open quote, where is it? Close quote, she asked.'),
        '“Where is it?” she asked.');
    expect(curl('"Don\'t," he said... "Go--"'), '“Don’t,” he said… “Go—”');
  });

  test('where a search is about', () {
    const t = 'The storm had gone. Mirrin found the boat.\nThe boat lay on its side.';
    String at(String find) {
      final r = bestPlace(t, find)!;
      return t.substring(r.$1, r.$2);
    }

    expect(at('found the BOAT'), 'found the BOAT'.toLowerCase());
    expect(at('boat side'), 'The boat lay on its side.');
    expect(bestPlace(t, 'whale'), isNull);
    expect(bestPlace(t, ''), isNull);
  });

  group('in the app', () {
    late Directory home;
    late AppState state;
    late FakeStow stow;
    late FakeTranscriber writer;
    final calls = <String>[];

    Future<void> begin(WidgetTester t) async {
      t.view
        ..physicalSize = const Size(1500, 900)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      home = Directory.systemTemp.createTempSync('talestow-stow');
      stow = FakeStow(home.path);
      writer = FakeTranscriber(home, stow);
      state = AppState(background: false, stow: stow, transcriberForTests: writer);
      calls.clear();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('talestow/native'), (call) async {
        calls.add(call.method);
        return switch (call.method) { 'voices' || 'languages' => <String>[], _ => null };
      });
      await t.runAsync(() async {
        await state.start(home: home.path);
        state.createBook('The Lighthouse', 'Jo Lee');
        final backups = Directory(p.join(home.path, 'Books', 'Backups'));
        for (var i = 0; i < 100; i++) {
          if (backups.existsSync() &&
              backups.listSync(recursive: true).any((f) => f.path.endsWith('.zip'))) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await t.pumpWidget(TalestowApp(state: state));
      await t.pumpAndSettle();
    }

    tearDown(() {
      state.dispose();
      home.deleteSync(recursive: true);
    });

    Finder body() =>
        find.descendant(of: find.byType(Editor), matching: find.byType(TextField));
    TextEditingController text(WidgetTester t) => t.widget<TextField>(body()).controller!;

    Future<void> native(WidgetTester t, String method, Object arguments) async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage('talestow/native',
          const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)), (_) {});
    }

    Future<void> keys(WidgetTester t, LogicalKeyboardKey k) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(k);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
    }

    testWidgets('research: look up, keep, open, ask', (t) async {
      await begin(t);
      await t.enterText(body(), 'The lamp turned.');
      text(t).selection = const TextSelection(baseOffset: 4, extentOffset: 8);
      await t.pump();
      await keys(t, LogicalKeyboardKey.keyR);
      expect(state.research.words.text, 'lamp');
      expect(find.text('Lamps'), findsOneWidget);
      await t.tap(find.byTooltip('Open in Libstow'));
      expect(stow.opened.single, _lamp.link);
      await t.tap(find.byTooltip('Keep with this scene'));
      await t.pumpAndSettle();
      expect(find.text('Research (1)'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      final kept = Book.open(state.book!.dir).scenes.first.pins.single;
      expect((kept.title, kept.link, kept.text), (_lamp.title, _lamp.link, _lamp.text));

      state.research.words.text = 'How did the lamp turn?';
      await t.tap(find.text('Ask'));
      await t.pumpAndSettle();
      expect(find.text('By clockwork [1].'), findsOneWidget);
      expect(find.text('[1] Lamps'), findsOneWidget);
      state.research.words.text = 'nothing';
      await t.tap(find.text('Look up'));
      await t.pumpAndSettle();
      expect(find.textContaining('Nothing found'), findsOneWidget);
      await t.tap(find.byTooltip('Remove'));
      await t.pumpAndSettle();
      expect(state.current!.pins, isEmpty);
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('dictation: goes in at the cursor, in order, and is never lost', (t) async {
      await begin(t);
      state.addStory(StoryKind.character, 'Mirrin Vael');
      state.open(state.book!.scenes.first);
      await t.pumpAndSettle();
      await t.enterText(body(), 'Before. After.');
      text(t).selection = const TextSelection.collapsed(offset: 7);
      await t.pump();
      await keys(t, LogicalKeyboardKey.keyD);
      expect(calls, contains('startMicrophone'));
      expect(t.widget<TextField>(body()).readOnly, isTrue);

      Future<void> settle() async {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pumpAndSettle();
      }

      writer.said.addAll(['"Go," she said.', 'He went.']);
      await native(t, 'heard', tone(13, 6000).buffer.asUint8List());
      await native(t, 'heard', tone(1, 20).buffer.asUint8List());
      await settle();
      expect(text(t).text, 'Before. “Go,” she said. After.');
      expect(writer.hints.single, 'Mirrin Vael. Before.');
      await native(t, 'heard', tone(2, 6000).buffer.asUint8List());
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(state.dictating, isNull);
      expect(text(t).text, 'Before. “Go,” she said. He went. After.');
      expect(t.widget<TextField>(body()).readOnly, isFalse);
      final kept = Directory(p.join(home.path, 'Recordings'));
      expect(kept.listSync(), isEmpty);
      await t.pump(const Duration(seconds: 1));
      expect(Book.open(state.book!.dir).text(state.current!.id), text(t).text);

      // Closing waits, and a failure keeps the sound.
      writer.broken = true;
      await keys(t, LogicalKeyboardKey.keyD);
      await native(t, 'heard', tone(2, 6000).buffer.asUint8List());
      state.closeBook();
      expect(state.book, isNotNull);
      await settle();
      expect(state.dictating, isNull);
      expect(kept.listSync(), hasLength(1));
      expect(state.error, contains('kept in'));

      // A microphone that is blocked gives zeros.
      await keys(t, LogicalKeyboardKey.keyD);
      await native(t, 'heard', Uint8List(64000));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(state.error, contains('gave no sound'));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('links from Findstow', (t) async {
      await begin(t);
      final b = state.book!, s = b.scenes.first;
      await t.enterText(body(), 'One thing. The harbour lay empty.');
      state.addScene();
      await t.pumpAndSettle();
      final folder = Uri.encodeComponent(p.basename(b.dir.path));
      await native(t, 'open', 'talestow://scene?book=$folder&id=${s.id}&find=empty%20harbour');
      await t.pumpAndSettle();
      expect(state.current, s);
      expect(text(t).selection.textInside(text(t).text), 'The harbour lay empty.');

      state.closeBook();
      await t.pumpAndSettle();
      await t.runAsync(() async {
        state.openLink('talestow://scene?book=$folder&id=${s.id}');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      expect(state.current!.id, s.id);
      state.openLink('talestow://scene?book=$folder&id=gone');
      expect(state.error, contains('no longer in the book'));
      state.closeBook();
      state.openLink('talestow://scene?book=..%5CElsewhere&id=${s.id}');
      expect(state.book, isNull);
      expect(state.error, contains('isn\'t in your books folder'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });
}
