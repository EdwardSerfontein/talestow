import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:talestow/src/book.dart';
import 'package:talestow/src/continuity.dart';
import 'package:talestow/src/story_time.dart';
import 'package:talestow/src/text.dart';

void main() {
  late List<StoryEntry> story;
  late StoryEntry mirrin, tomas, port, tower;
  late List<Scene> scenes;
  late Map<String, String> texts;
  DateTime? start;

  setUp(() {
    StoryEntry person(String n, String p) =>
        StoryEntry(title: n, kind: StoryKind.character)..pronoun = p;
    mirrin = person('Mirrin Vael', 'she');
    tomas = person('Tomas', 'he');
    port = StoryEntry(title: 'The port', kind: StoryKind.place);
    tower = StoryEntry(title: 'The tower', kind: StoryKind.place);
    story = [mirrin, tomas, port, tower];
    scenes = [];
    texts = {};
    start = null;
  });
  Scene scene(String text, {int? day, int? minute, int? length, String place = ''}) {
    final s = Scene(title: 'S${scenes.length + 1}')
      ..day = day
      ..minute = minute
      ..length = length
      ..place = place;
    scenes.add(s);
    texts[s.id] = text;
    return s;
  }

  CheckResult check() => checkContinuity(scenes, story, texts, start);
  List<String> titles() => [for (final f in check().findings) f.title];

  test('story time', () {
    final d = DateTime.utc(1923, 3, 14);
    for (final s in ['14 March 1923', 'March 14, 1923', '1923-03-14', 'Wed 14 mar 1923']) {
      expect(parseDate(s), d, reason: s);
    }
    expect(parseDate('31 April 1923'), isNull);
    expect(parseDay('day 3'), 3);
    expect(parseDay('Next day', previous: 4), 5);
    expect(parseDay('+3', previous: 4), 7);
    expect(parseDay('16 March 1923', start: d), 3);
    expect(parseDay('16 March 1923'), isNull);
    expect(showDay(3, d), 'Fri 16 March 1923');
    expect(parseDay(showDay(-400, d), start: d), -400);
    expect([parseTime('14:30'), parseTime('2 pm'), parseTime('12am'), parseTime('25:00'), parseTime('7')],
        [870, 840, 0, null, null]);
    expect([parseLength('1 h 30 min'), parseLength('1.5 hours'), parseLength('3 days'), parseLength('soon')],
        [90, 90, 4320, null]);
    for (final n in [0, 45, 90, 1440, 1501]) {
      expect(parseLength(showLength(n)), n);
    }
  });

  test('sentences', () {
    const t = 'Mr. Vael left. “Stop!” she said. “Go. Now.” Done…\nNext *line.* Then';
    expect([for (final (a, b) in splitSentences(t)) t.substring(a, b)],
        ['Mr. Vael left.', '“Stop!” she said.', '“Go.', 'Now.”', 'Done…', 'Next *line.*', 'Then']);
    expect(locate('a cat, a cat', 'a cat', 6), 7);
    expect(locate('gone', 'cat', 0), isNull);
  });

  test('eye colour that changes, by name and by pronoun', () {
    scene('Mirrin’s bright green eyes narrowed.');
    scene('Mirrin turned. Her eyes were brown.');
    final f = check().findings.single;
    expect(f.title, 'Mirrin Vael’s eyes: green, then brown');
    expect(texts[f.quotes[1].sceneId]!.substring(f.quotes[1].start, f.quotes[1].end),
        'Her eyes were brown');
  });

  test('descriptions that do not contradict', () {
    scene('Mirrin had long dark hair. Green-eyed Mirrin smiled.');
    scene('Mirrin’s dark brown hair was wet. Mirrin’s hair was white with snow.');
    scene('Mirrin’s brother had blue eyes. Mirrin looked into his blue eyes.');
    scene('Mirrin wept. Her eyes were red.');
    scene('Tomas met Mirrin. “Her blue eyes,” he said.');
    expect(titles(), isEmpty);
  });

  test('the dead who come back', () {
    scene('Tomas died that night.');
    scene('“Hello,” said Tomas.');
    scene('Mirrin thought of Tomas. “Tomas laughed a lot,” she said.');
    expect(titles(), ['Tomas dies in “S1”, but is in “S2”']);
    scenes[0].day = 5;
    scenes[1].day = 2; // looks back
    expect(titles(), isEmpty);
    tomas.died = 1;
    expect(titles(), ['Tomas is dead, but is in “S2”']);
  });

  test('deaths that did not happen', () {
    scene('Tomas almost died. She thought Tomas was dead. “Tomas is dead,” she lied.');
    scene('Tomas laughed.');
    expect(titles(), isEmpty);
  });

  test('ages against story time', () {
    scene('Mirrin was twelve.', day: 1);
    scene('Mirrin, 13, waited.', day: 200);
    expect(titles(), isEmpty);
    scene('Twenty years on, thirty-year-old Mirrin sighed.', day: 400);
    expect(titles(), ['Mirrin Vael’s age: 12, then 30']);
    mirrin.born = 1 - (12.5 * 365).round();
    expect(titles(), ['Mirrin Vael’s age: 30, but should be 13']);
    expect(readNumber('forty-two'), 42);
  });

  test('two places at once, and too fast', () {
    scene('Tomas waited.', day: 1, minute: 600, length: 120, place: 'The port');
    scene('Tomas climbed.', day: 1, minute: 660, place: 'the tower');
    expect(titles(), ['Tomas is in two places at once']);
    scenes[1].minute = 780;
    expect(titles(), isEmpty);
    port.travel[tower.id] = 180;
    expect(titles(), ['Tomas travels too fast']);
    scenes[1].minute = null; // later that day, perhaps
    expect(titles(), isEmpty);
    scenes[1].minute = 780;
    scenes[1].absent.add(tomas.id);
    expect(titles(), isEmpty);
  });

  test('misspelled names, weekdays', () {
    scene('Mirren came. Marrin? Mirrins. The Tomasz.');
    expect(titles(), containsAll(['“Mirren” or “Mirrin”?', '“Marrin” or “Mirrin”?', '“Tomasz” or “Tomas”?']));
    expect(titles().length, 3);
    scenes.clear();
    start = DateTime.utc(1923, 3, 14);
    scene('It was a Monday.', day: 1);
    scene('It was Thursday.', day: 2);
    expect(titles(), ['“S1” says Monday, but the date is a Wednesday']);
  });

  test('first names two people share are left alone', () {
    story.add(StoryEntry(title: 'Mirrin Oake', kind: StoryKind.character));
    scene('Mirrin’s green eyes. Mirrin’s blue eyes.');
    expect(titles(), isEmpty);
  });

  test('everything new is saved', () {
    final lib = Directory.systemTemp.createTempSync('talestow');
    addTearDown(() => lib.deleteSync(recursive: true));
    final b = Book.create(lib, 'B')..storyStart = DateTime.utc(1923, 3, 14);
    final s = Scene(title: 's')
      ..day = -2
      ..minute = 60
      ..length = 30
      ..present.add('x')
      ..marks.add(Mark(3, 'word', note: 'clumsy'));
    b.chapters.add(Chapter(scenes: [s]));
    port.travel['y'] = 90;
    b.story.addAll([mirrin..born = -5000, port]);
    b.accepted.add('k');
    b.save();
    final again = Book.open(b.dir);
    expect(again.storyStart, b.storyStart);
    expect(again.accepted, {'k'});
    expect(again.scenes.single.toJson(), s.toJson());
    expect(again.story.map((e) => e.toJson()), b.story.map((e) => e.toJson()));
  });

  test('a long novel is checked quickly', () {
    final page = List.filled(
            40,
            'Mirrin walked down to the harbour and looked at the grey water for a while. '
            '“You came,” said Tomas. She had nothing to say to him, not today.')
        .join('\n');
    for (var i = 0; i < 120; i++) {
      scene(page, day: i + 1);
    }
    final watch = Stopwatch()..start();
    check();
    printOnFailure('${watch.elapsedMilliseconds} ms');
    // ignore: avoid_print
    print('${120 * countWords(page)} words in ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsed.inSeconds, lessThan(20));
  });
}
