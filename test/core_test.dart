import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talestow/src/book.dart';
import 'package:talestow/src/files.dart';
import 'package:talestow/src/text.dart';
import 'package:xml/xml.dart';

String type(String keys, [String start = '']) {
  var v = TextEditingValue(
      text: start, selection: TextSelection.collapsed(offset: start.length));
  for (final k in keys.split('')) {
    final at = v.selection.start;
    v = SmartTyping().formatEditUpdate(
        v,
        TextEditingValue(
            text: v.text.substring(0, at) + k + v.text.substring(at),
            selection: TextSelection.collapsed(offset: at + 1)));
  }
  return v.text;
}

void main() {
  late Directory lib;
  setUp(() => lib = Directory.systemTemp.createTempSync('talestow'));
  tearDown(() => lib.deleteSync(recursive: true));

  test('counts words', () {
    expect(countWords('“Don’t,” she said—quietly. Well-worn 42.'), 6);
    expect(countWords('  \n *** '), 0);
    expect(grouped(1234567), '1,234,567');
  });

  test('disk format round-trips', () {
    for (final t in ['', 'a', 'a\nb', 'a\n\nb', 'a\n', '\na', 'a\n\n\nb\n\n']) {
      expect(fromDisk(toDisk(t)), t, reason: jsonEncode(t));
    }
    expect(fromDisk('a\r\n\r\nb\r\n'), 'a\nb');
  });

  test('emphasis', () {
    expect(parseRuns('a *b* **c** ***d*** 2 * 3 * 4'), const [
      TextRun('a '),
      TextRun('b', italic: true),
      TextRun(' '),
      TextRun('c', bold: true),
      TextRun(' '),
      TextRun('d', bold: true, italic: true),
      TextRun(' 2 * 3 * 4'),
    ]);
    expect(parseRuns('**a *b* c**'), const [
      TextRun('a ', bold: true),
      TextRun('b', bold: true, italic: true),
      TextRun(' c', bold: true),
    ]);
    expect(findEmphasis('***'), isEmpty);
  });

  test('smart typing', () {
    expect(type('"Don\'t," he said.'), '“Don’t,” he said.');
    expect(type('"Wait--"'), '“Wait—”');
    expect(type('Well... *"Go"*'), 'Well… *“Go”*');
    expect(type('---'), '---');
    expect(type('"\'Yes,\' he said."'), '“‘Yes,’ he said.”');
  });

  test('saves, reopens and keeps outside changes', () {
    final b = Book.create(lib, 'My: Book?');
    final s = Scene(title: 'One');
    b.chapters.add(Chapter(scenes: [s]));
    b.saveText(s, 'Hello there\nworld');
    b.save();
    expect(b.today(), 3);

    final again = Book.open(b.dir);
    expect(again.title, 'My: Book?');
    expect(again.text(s.id), 'Hello there\nworld');
    final file = Directory(p.join(b.dir.path, 'Manuscript')).listSync().single as File;
    file.writeAsStringSync('Edited elsewhere');
    again.saveText(again.scenes.first, 'Mine');
    expect(again.versions(s.id).single.read(), 'Edited elsewhere');

    again.scenes.first.title = 'Two';
    again.renameFile(again.scenes.first);
    expect(Book.open(b.dir).text(s.id), 'Mine');
  });

  test('a damaged book.json loses no scenes', () {
    final b = Book.create(lib, 'B');
    final s = Scene(title: 'One');
    b.chapters.add(Chapter(title: 'Start', scenes: [s]));
    b.saveText(s, 'Text');
    b.save();
    Book.open(b.dir); // makes the .bak
    final json = File(p.join(b.dir.path, 'book.json'))..writeAsStringSync('{"tit');
    expect(Book.open(b.dir).chapters.single.title, 'Start');
    File('${json.path}.bak').deleteSync();
    final found = Book.open(b.dir);
    expect(found.chapters.single.title, 'Found scenes');
    expect(found.text(found.scenes.single.id), 'Text');
    expect(File('${json.path}.damaged').existsSync(), isTrue);
  });

  test('versions: no duplicates, prunes automatic ones only', () {
    final b = Book.create(lib, 'B');
    b.addVersion('x', 'keep', label: 'First draft');
    for (var i = 0; i < 65; i++) {
      b.addVersion('x', 'v$i');
      b.addVersion('x', 'v$i');
    }
    final all = b.versions('x');
    expect(all.where((v) => v.label.isEmpty).length, 60);
    expect(all.last.label, 'First draft');
    expect(all.first.read(), 'v64');
  });

  test('moves rows', () {
    final b = Book.create(lib, 'B');
    Scene s(String t) => Scene(title: t);
    b.chapters.addAll([
      Chapter(title: 'A', scenes: [s('a1'), s('a2')]),
      Chapter(title: 'B', scenes: [s('b1')]),
      Chapter(title: 'C'),
    ]);
    String show() => b.rows
        .map((r) => r is Chapter ? r.title : (r as Scene).title)
        .join(' ');
    b.moveRow(1, 5);
    expect(show(), 'A a2 B b1 C a1');
    b.moveRow(5, 0);
    expect(show(), 'A a1 a2 B b1 C');
    b.moveRow(0, 5);
    expect(show(), 'B b1 C A a1 a2');
    b.moveRow(3, 0);
    expect(show(), 'A a1 a2 B b1 C');
  });

  test('trash and streak', () {
    final b = Book.create(lib, 'B');
    final s = Scene(title: 's');
    b.chapters.add(Chapter(scenes: [s]));
    b.saveText(s, 'text');
    b.toTrash(s);
    b.save();
    final again = Book.open(b.dir);
    expect(again.scenes, isEmpty);
    expect(again.trash.single, isA<Scene>());
    again.restore(again.trash.single);
    expect(again.scenes.single.id, s.id);
    final d = DateTime(2026, 3, 10);
    b.days
      ..clear()
      ..addAll({'2026-03-09': 5, '2026-03-08': 5, '2026-03-06': 5});
    expect(b.streak(d), 2);
    b.days['2026-03-10'] = 1;
    expect(b.streak(d), 3);
  });

  test('imports text and splits it', () {
    final f = File(p.join(lib.path, 'Draft.txt'))
      ..writeAsStringSync('Chapter One\r\n\r\nHi.\r\n\r\nThere.\r\n***\r\nLater.\r\n'
          'Chapter 2: Home\r\nChapter two of her life was dull.\r\n');
    final b = importBook(lib, f);
    expect(b.chapters.map((c) => c.title), ['Chapter One', 'Chapter 2: Home']);
    expect(b.scenes.map((s) => b.text(s.id)),
        ['Hi.\nThere.', 'Later.', 'Chapter two of her life was dull.']);
    expect(b.today(), 0);
  });

  test('exports; Word comes back in unchanged', () {
    final b = Book.create(lib, 'Salt & Ash', author: 'Jo Lee');
    final s1 = Scene(), s2 = Scene();
    b.chapters.add(Chapter(title: 'The <Sea>', scenes: [s1, s2]));
    b.saveText(s1, 'It was *very* cold.\n“Yes & no,” **he** said.');
    b.saveText(s2, 'Later.');
    final docx = exportBook(b, ExportFormat.docx);
    final back = readManuscript(docx).last;
    expect(back.title, 'The <Sea>');
    expect(back.scenes, [b.text(s1.id), 'Later.']);
    expect(exportBook(b, ExportFormat.docx).path, isNot(docx.path));

    for (final format in [ExportFormat.docx, ExportFormat.epub]) {
      final zip = ZipDecoder().decodeBytes(exportBook(b, format).readAsBytesSync());
      for (final f in zip.files) {
        if (RegExp(r'\.(xml|rels|opf|xhtml)$').hasMatch(f.name)) {
          XmlDocument.parse(utf8.decode(f.readBytes()!));
        }
      }
    }
    final epub = exportEpub(b);
    expect(latin1.decode(epub.sublist(30, 58)), 'mimetypeapplication/epub+zip');
    expect(exportMarkdown(b), contains('* * *\n\nLater.'));
  });

  test('daily backup once a day, newest 14 kept', () {
    final b = Book.create(lib, 'B');
    for (var d = 1; d <= 16; d++) {
      dailyBackup(b.dir.path, p.join(lib.path, 'Backups'), now: DateTime(2026, 1, d));
    }
    final zips = Directory(p.join(lib.path, 'Backups', 'B')).listSync();
    expect(zips.length, 14);
    expect(listBooks(lib).length, 1);
  });
}
