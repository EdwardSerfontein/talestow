import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:talestow/main.dart';
import 'package:talestow/src/app_state.dart';
import 'package:talestow/src/book.dart';
import 'package:talestow/src/ui/editor.dart';

void main() {
  late Directory home;
  late AppState state;
  final calls = <MethodCall>[];

  Future<void> begin(WidgetTester t) async {
    t.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    home = Directory.systemTemp.createTempSync('talestow-ui');
    state = AppState(background: false);
    calls.clear();
    // The spelling checker of the runner: "teh" is wrong.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('talestow/native'), (call) async {
      calls.add(call);
      switch (call.method) {
        case 'voices':
          return ['v1', 'Zira', 'v2', 'Mark'];
        case 'languages':
          return ['en-US'];
        case 'check':
          final text = (call.arguments as Map)['text'] as String;
          return [
            for (final m in RegExp(r'\b(teh|Zorblax)\b').allMatches(text)) ...[
              m.start,
              m.end - m.start
            ]
          ];
        case 'suggest':
          return ['the'];
      }
      return null;
    });
    await t.runAsync(() async {
      await state.start(home: home.path);
      state.createBook('The Lighthouse', 'Jo Lee');
      // Let the daily backup finish.
      final backups = Directory(p.join(home.path, 'Books', 'Backups'));
      for (var i = 0;
          i < 100 &&
              !(backups.existsSync() &&
                  backups.listSync(recursive: true).any((f) => f.path.endsWith('.zip')));
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await t.pumpWidget(TalestowApp(state: state));
    await t.pumpAndSettle();
  }

  Finder body() => find.descendant(
      of: find.byType(Editor), matching: find.byType(TextField));
  String onDisk() => Book.open(state.book!.dir).text(state.current!.id);

  tearDown(() {
    state.dispose();
    home.deleteSync(recursive: true);
  });

  testWidgets('writes, saves by itself, counts and styles', (t) async {
    await begin(t);
    await t.enterText(body(), 'It was *very* cold.\nShe waited.');
    await t.pump(const Duration(seconds: 1));
    expect(state.unsaved, isFalse);
    expect(onDisk(), 'It was *very* cold.\nShe waited.');
    await t.pump();
    expect(find.text('Scene: 6 words'), findsOneWidget);
    expect(find.text('Today: 6 of 500'), findsOneWidget);

    final c = t.widget<TextField>(body()).controller! as ManuscriptController;
    final span = c.buildTextSpan(
        context: t.element(body()), style: const TextStyle(), withComposing: false);
    expect(span.toPlainText(), c.text);
    expect(
        span.children!.cast<TextSpan>().firstWhere((s) => s.text == 'very').style!.fontStyle,
        FontStyle.italic);

    c.selection = const TextSelection(baseOffset: 21, extentOffset: 24);
    expect(c.selection.textInside(c.text), 'he ');
    c.selection = const TextSelection(baseOffset: 20, extentOffset: 23);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(c.text, endsWith('**She** waited.'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('keeps text when switching scenes, and versions', (t) async {
    await begin(t);
    final first = state.current!;
    await t.enterText(body(), 'First text');
    await t.tap(find.text('+ Scene'));
    await t.pumpAndSettle();
    expect(state.current, isNot(first));
    await t.enterText(body(), 'Second');
    state.open(first);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(body()).controller!.text, 'First text');
    state.replaceText(first, 'New', 'Before test');
    await t.pumpAndSettle();
    expect(t.widget<TextField>(body()).controller!.text, 'New');
    expect(state.book!.versions(first.id).first.read(), 'First text');
    await t.tap(find.text('Earlier versions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Go back to this version'));
    await t.pumpAndSettle();
    expect(onDisk(), 'First text');
  });

  testWidgets('spelling: wrong words, and names from the story', (t) async {
    await begin(t);
    await t.enterText(body(), 'He saw teh sea.\nZorblax spoke.');
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    final c = t.widget<TextField>(body()).controller! as ManuscriptController;
    expect(c.misspelledAt(8), const TextRange(start: 7, end: 10));
    expect(c.misspelledAt(18), const TextRange(start: 16, end: 23));
    expect(c.misspelledAt(1), isNull);
    final scene = state.current!;
    state.addStory(StoryKind.character, 'Zorblax the Mild');
    await t.pumpAndSettle();
    expect(find.text('Appears in'), findsOneWidget);
    expect(find.widgetWithText(ListTile, scene.title), findsOneWidget);
    state.open(scene);
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    final again = t.widget<TextField>(body()).controller! as ManuscriptController;
    expect(again.misspelledAt(18), isNull);
    expect(again.misspelledAt(8), isNotNull);
  });

  testWidgets('find, replace all, cards, focus, every dialog', (t) async {
    await begin(t);
    await t.enterText(body(), 'Anna met Annabel. Anna left.');
    await t.pump(const Duration(seconds: 1));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Find'), 'anna');
    await t.pumpAndSettle();
    expect(find.text('3 results'), findsOneWidget);
    await t.tap(find.text('Whole words'));
    await t.pumpAndSettle();
    expect(find.text('2 results'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Replace with'), 'Mia');
    await t.tap(find.text('Replace all…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Replace'));
    await t.pumpAndSettle();
    expect(onDisk(), 'Mia met Annabel. Mia left.');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await t.tap(find.text('Cards'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'What happens?'), 'They meet');
    await t.pump(const Duration(seconds: 1));
    expect(Book.open(state.book!.dir).scenes.single.synopsis, 'They meet');
    await t.tap(find.text('Write'));
    await t.pumpAndSettle();

    for (final tip in ['Progress', 'Book details', 'Settings']) {
      await t.tap(find.byTooltip(tip));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget, reason: tip);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    }
    await t.sendKeyEvent(LogicalKeyboardKey.f11);
    await t.pumpAndSettle();
    expect(find.text('Cards'), findsNothing);
    expect(body(), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Cards'), findsOneWidget);

    state.trash([state.current!]);
    await t.pumpAndSettle();
    await t.tap(find.text('Trash (1)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Put back'));
    await t.pumpAndSettle();
    expect(state.book!.scenes.length, 1);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Your books'));
    await t.pumpAndSettle();
    expect(find.text('The Lighthouse'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  Future<void> fromVoice(WidgetTester t, String method, Object args) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage('talestow/native',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)), (_) {});
    await t.pump();
  }

  testWidgets('timeline: dates, who is where, trouble', (t) async {
    await begin(t);
    final b = state.book!;
    final tomas = StoryEntry(title: 'Tomas', kind: StoryKind.character);
    b.story.add(tomas);
    await t.enterText(body(), 'Tomas waited.');
    state.addScene();
    await t.pumpAndSettle();
    await t.enterText(body(), 'Tomas climbed.');
    b.scenes.first.place = 'Port';
    b.scenes.last.place = 'Tower';
    await t.tap(find.text('Timeline'));
    await t.pumpAndSettle();
    expect(find.text('Not on the timeline yet'), findsOneWidget);

    Future<void> day(String v) async {
      await t.enterText(find.widgetWithText(TextField, 'Day').first, v);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }

    await day('whenever');
    expect(find.textContaining('Write it like'), findsOneWidget);
    await day('14 March 1923');
    expect(b.scenes.first.day, 1);
    expect(find.text('Wed 14 March 1923'), findsOneWidget);
    await day('next day');
    expect(b.scenes.last.day, 2);
    expect(find.text('Not on the timeline yet'), findsNothing);
    expect(find.text('Tomas'), findsNWidgets(2));
    expect(find.byIcon(Icons.warning_amber), findsNothing);

    b.scenes.last.day = 1;
    b.scenes.first.minute = b.scenes.last.minute = 600;
    state.changed();
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.warning_amber), findsNWidgets(2));
    await t.tap(find.text('Check'));
    await t.pumpAndSettle();
    expect(find.text('Tomas is in two places at once'), findsOneWidget);

    // The details beside a scene say it too, and can take Tomas out of it.
    state.open(b.scenes.last);
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, '10:00'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(FilterChip, 'Tomas'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilterChip, 'Tomas'));
    await t.pumpAndSettle();
    expect(b.scenes.last.absent, {tomas.id});
    state.show(BookView.check);
    await t.pumpAndSettle();
    expect(find.text('No contradictions found'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('check: opens the sentence, accepts what is meant', (t) async {
    await begin(t);
    state.book!.story.add(StoryEntry(title: 'Mirrin', kind: StoryKind.character));
    await t.enterText(body(), 'Mirrin’s green eyes shone.\nLater, Mirrin’s brown eyes closed.');
    await t.tap(find.text('Check'));
    await t.pumpAndSettle();
    expect(find.text('Mirrin’s eyes: green, then brown'), findsOneWidget);
    await t.tap(find.textContaining('Later, '));
    await t.pumpAndSettle();
    final c = t.widget<TextField>(body()).controller!;
    expect(c.selection.textInside(c.text), 'Mirrin’s brown eyes');
    await t.tap(find.text('Check'));
    await t.pumpAndSettle();
    await t.tap(find.text('It’s meant to be'));
    await t.pumpAndSettle();
    expect(find.text('No contradictions found'), findsOneWidget);
    await t.tap(find.text('Show 1 accepted again'));
    await t.pumpAndSettle();
    expect(find.text('Mirrin’s eyes: green, then brown'), findsOneWidget);

    state.open(state.book!.story.single);
    await t.pumpAndSettle();
    expect(find.text('What the book says'), findsOneWidget);
    expect(find.text('brown eyes'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('listen: follows, marks, goes on, stops where it was', (t) async {
    await begin(t);
    final first = state.current! as Scene;
    await t.enterText(body(), 'One *is* here. Two is here.\nThree.');
    state.addScene();
    await t.pumpAndSettle();
    await t.enterText(body(), 'The next scene.');
    state.open(first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Listen (Ctrl+L: from where you are)'));
    await t.pumpAndSettle();
    MethodCall spoken() => calls.lastWhere((c) => c.method == 'speak');
    Map<Object?, Object?> args() => spoken().arguments as Map<Object?, Object?>;
    expect(args()['text'], 'One  is  here. Two is here.\nThree.');
    expect(args()['voice'], 'v1');

    await fromVoice(t, 'spoken', [args()['id'], 15]);
    expect(state.listening!.index, 1);
    var c = t.widget<TextField>(body()).controller! as ManuscriptController;
    expect(c.spoken.textInside(c.text), 'Two is here.');
    await fromVoice(t, 'spoken', [-1, 0]); // from an earlier reading
    expect(state.listening!.index, 1);

    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await t.pumpAndSettle();
    expect(first.marks.single.quote, 'Two is here.');
    expect(find.text('Marked'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(state.listening!.paused, isTrue);
    expect(calls.last.method, 'pause');
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(args()['text'], 'Three.');

    await fromVoice(t, 'finished', args()['id']!);
    await t.pumpAndSettle();
    expect(state.current, isNot(first));
    expect(args()['text'], 'The next scene.');
    await fromVoice(t, 'finished', args()['id']!);
    await t.pumpAndSettle();
    expect(state.listening, isNull);

    state.open(first);
    await t.pumpAndSettle();
    state.listen(first, from: 16);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(state.listening, isNull);
    c = t.widget<TextField>(body()).controller! as ManuscriptController;
    expect(c.selection.start, 15);
    expect(t.widget<TextField>(body()).focusNode!.hasFocus, isTrue);

    // The mark follows its words when the text before it changes.
    await t.enterText(body(), 'Before. ${c.text}');
    await t.pump(const Duration(seconds: 1));
    expect(c.marks.single.textInside(c.text), 'Two is here.');
    expect(Book.open(state.book!.dir).scenes.first.marks.single.quote, 'Two is here.');
    await t.tap(find.byTooltip('Done'));
    await t.pumpAndSettle();
    expect(find.text('Marked'), findsNothing);
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('says so when the drive with the books is missing', (t) async {
    await begin(t);
    final other = Directory(p.join(home.path, 'Other'))..createSync();
    state.changeSettings((s) => s.library = other.path);
    expect(state.error, isNull);
    other.deleteSync();
    await t.runAsync(() async {
      final again = AppState(background: false);
      await again.start(home: home.path);
      expect(again.error, contains(other.path));
      expect(other.existsSync(), isFalse);
    });
  });

  testWidgets('a failed save keeps the text and says so', (t) async {
    await begin(t);
    final folder = Directory(p.join(state.book!.dir.path, 'Manuscript'));
    folder.deleteSync(recursive: true);
    final block = File(folder.path)..writeAsStringSync('in the way');
    await t.enterText(body(), 'Precious');
    await t.pump(const Duration(seconds: 1));
    expect(state.unsaved, isTrue);
    expect(state.error, startsWith('Not saved yet'));
    block.deleteSync();
    await t.pump(const Duration(seconds: 11));
    expect(state.error, isNull);
    expect(onDisk(), 'Precious');
  });
}
