import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'book.dart';
import 'text.dart';

// Import -----------------------------------------------------------------------------

class ImportedChapter {
  ImportedChapter(this.title);
  final String title;
  final scenes = <String>[];
}

final _chapterLine = RegExp(
    r'^(?:(?:chapter|part)\s+(?:\d+|[ivxlc]+|[a-z]+(?:[- ][a-z]+)?)(?:\s*[:.\-–—]\s*.*)?|prologue|epilogue)$',
    caseSensitive: false);

/// Splits a manuscript into chapters (headings, "Chapter 3") and scenes (*** or #).
List<ImportedChapter> splitManuscript(List<String> lines) {
  final out = <ImportedChapter>[];
  var scene = <String>[];
  void endScene() {
    final text = scene.join('\n').trim();
    scene = [];
    if (text.isEmpty) return;
    if (out.isEmpty) out.add(ImportedChapter(''));
    out.last.scenes.add(text);
  }

  for (final raw in lines) {
    final line = raw.trimRight();
    final heading = RegExp(r'^#{1,3}\s+(.*\S)').firstMatch(line)?[1];
    final bare = line.replaceAll('*', '').trim();
    if (heading != null || _chapterLine.hasMatch(bare)) {
      endScene();
      out.add(ImportedChapter((heading ?? bare).replaceAll('*', '')));
    } else if (isBreak(line)) {
      endScene();
    } else if (line.trim().isNotEmpty) {
      scene.add(line.trim());
    }
  }
  endScene();
  return out;
}

List<String> docxLines(Uint8List bytes) {
  const w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
  final part = ZipDecoder().decodeBytes(bytes).findFile('word/document.xml');
  if (part == null) throw const FormatException('This is not a Word document.');
  final doc = XmlDocument.parse(utf8.decode(part.readBytes()!));
  final lines = <String>[];
  for (final para in doc.findAllElements('p', namespaceUri: w)) {
    bool on(XmlElement run, String name) {
      final e = run.getElement('rPr', namespaceUri: w)?.getElement(name, namespaceUri: w);
      return e != null &&
          !const {'0', 'false'}.contains(e.getAttribute('val', namespaceUri: w));
    }

    // Neighbouring runs with the same look are joined, so marks wrap whole phrases.
    final runs = <(int, StringBuffer)>[];
    for (final r in para.findAllElements('r', namespaceUri: w)) {
      final text = StringBuffer();
      for (final e in r.childElements) {
        if (e.name.local == 't') text.write(e.innerText);
        if (e.name.local == 'tab') text.write(' ');
        if (e.name.local == 'br') text.write('\n');
        if (e.name.local == 'noBreakHyphen') text.write('-');
      }
      final marks = (on(r, 'i') || on(r, 'u') ? 1 : 0) + (on(r, 'b') ? 2 : 0);
      if (runs.isNotEmpty && runs.last.$1 == marks) {
        runs.last.$2.write(text);
      } else {
        runs.add((marks, text));
      }
    }
    final line = runs.map((r) {
      final m = RegExp(r'^(\s*)(.*?)(\s*)$', dotAll: true).firstMatch('${r.$2}')!;
      final s = '*' * r.$1;
      return m[2]!.isEmpty || m[2]!.contains('\n')
          ? '${r.$2}'
          : '${m[1]}$s${m[2]}$s${m[3]}';
    }).join();
    final style = para
            .getElement('pPr', namespaceUri: w)
            ?.getElement('pStyle', namespaceUri: w)
            ?.getAttribute('val', namespaceUri: w) ??
        '';
    final heading = RegExp(r'^heading ?[1-3]$', caseSensitive: false).hasMatch(style);
    lines.addAll(heading && line.trim().isNotEmpty
        ? ['# ${line.replaceAll('*', '').replaceAll('\n', ' ').trim()}']
        : line.split('\n'));
  }
  return lines;
}

List<ImportedChapter> readManuscript(File f) {
  if (p.extension(f.path).toLowerCase() == '.docx') {
    return splitManuscript(docxLines(f.readAsBytesSync()));
  }
  final raw = readTextFile(f).replaceAll('\r\n', '\n').replaceFirst('\uFEFF', '');
  return splitManuscript(raw.split('\n'));
}

Book importBook(Directory library, File f) {
  final chapters = readManuscript(f);
  if (chapters.every((c) => c.scenes.isEmpty)) {
    throw const FormatException('No text was found in this file.');
  }
  final book = Book.create(library, p.basenameWithoutExtension(f.path));
  for (final c in chapters) {
    final chapter = Chapter(title: c.title);
    book.chapters.add(chapter);
    for (final (i, text) in c.scenes.indexed) {
      final s = Scene(title: 'Scene ${i + 1}');
      chapter.scenes.add(s);
      book.saveText(s, text, counts: false);
    }
  }
  book.save();
  return book;
}

// Export -----------------------------------------------------------------------------

String _x(String s) => const HtmlEscape()
    .convert(s)
    .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'), '');

Iterable<String> _paragraphs(String text) =>
    text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);

/// Chapters with something in them, each scene as its paragraphs. Null is a scene break.
List<(String, List<String?>)> _contents(Book b) => [
      for (final c in b.chapters)
        if (c.scenes.any((s) => b.text(s.id).trim().isNotEmpty))
          (
            b.chapterTitle(c),
            [
              for (final (i, s) in c.scenes
                  .where((s) => b.text(s.id).trim().isNotEmpty)
                  .indexed) ...[
                if (i > 0) null,
                for (final l in _paragraphs(b.text(s.id))) isBreak(l) ? null : l,
              ]
            ]
          )
    ];

String exportMarkdown(Book b) {
  final out = StringBuffer('# ${b.title}\n\n');
  if (b.author.isNotEmpty) out.write('by ${b.author}\n\n');
  for (final (title, paras) in _contents(b)) {
    out.write('## $title\n\n');
    for (final l in paras) {
      out.write('${l ?? r'* * *'}\n\n');
    }
  }
  return out.toString();
}

ArchiveFile _entry(String name, String content) =>
    ArchiveFile.bytes(name, utf8.encode(content));

/// A Word document in standard manuscript format: 12-point Times New Roman, double-spaced,
/// one-inch margins, a title page, and "Name / TITLE / page" at the top.
List<int> exportDocx(Book b) {
  const ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';
  String run(TextRun r) => '<w:r>'
      '${r.bold || r.italic ? '<w:rPr>${r.bold ? '<w:b/>' : ''}${r.italic ? '<w:i/>' : ''}</w:rPr>' : ''}'
      '<w:t xml:space="preserve">${_x(r.text)}</w:t></w:r>';
  String para(String style, String line) =>
      '<w:p><w:pPr><w:pStyle w:val="$style"/></w:pPr>${parseRuns(line).map(run).join()}</w:p>';

  final words = b.totalWords;
  final rounded = words < 1000 ? words : (words / 1000).round() * 1000;
  final body = StringBuffer()
    ..write(para('Contact', b.author))
    ..write(para('Contact', 'About ${plural(rounded, 'word')}'))
    ..write(para('Title', b.title));
  if (b.author.isNotEmpty) body.write(para('Byline', 'by ${b.author}'));
  for (final (title, paras) in _contents(b)) {
    body.write(para('Heading1', title));
    var first = true;
    for (final l in paras) {
      body.write(l == null
          ? para('SceneBreak', '#')
          : para(first ? 'FirstParagraph' : 'Normal', l));
      first = l == null;
    }
  }
  final surname = b.author.trim().split(RegExp(r'\s+')).last;
  final head = [if (surname.isNotEmpty) surname, b.title.toUpperCase(), ''].join(' / ');

  const spacing = '<w:spacing w:before="0" w:after="0" w:line="480" w:lineRule="auto"/>';
  String style(String id, String name, String ppr, [String rpr = '']) =>
      '<w:style w:type="paragraph" ${id == 'Normal' ? 'w:default="1" ' : ''}w:styleId="$id"><w:name w:val="$name"/>'
      '${id == 'Normal' ? '' : '<w:basedOn w:val="Normal"/>'}<w:qFormat/>'
      '<w:pPr>$ppr</w:pPr><w:rPr>$rpr</w:rPr></w:style>';

  final zip = Archive()
    ..add(_entry('[Content_Types].xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/header1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>'))
    ..add(_entry('_rels/.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>'))
    ..add(_entry('docProps/core.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>${_x(b.title)}</dc:title><dc:creator>${_x(b.author)}</dc:creator></cp:coreProperties>'))
    ..add(_entry('word/_rels/document.xml.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="header1.xml"/></Relationships>'))
    ..add(_entry('word/header1.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:hdr $ns><w:p><w:pPr><w:pStyle w:val="Header"/></w:pPr>${run(TextRun(head))}<w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>2</w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:hdr>'))
    ..add(_entry(
        'word/styles.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles $ns>'
            '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman" w:eastAsia="Times New Roman"/><w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr></w:rPrDefault></w:docDefaults>'
            '${style('Normal', 'Normal', '$spacing<w:ind w:firstLine="720"/>')}'
            '${style('FirstParagraph', 'First Paragraph', '<w:ind w:firstLine="0"/>')}'
            '${style('Contact', 'Contact', '<w:spacing w:line="240" w:lineRule="auto"/><w:ind w:firstLine="0"/>')}'
            '${style('Title', 'Title', '<w:spacing w:before="4800"/><w:ind w:firstLine="0"/><w:jc w:val="center"/>', '<w:b/>')}'
            '${style('Byline', 'Byline', '<w:ind w:firstLine="0"/><w:jc w:val="center"/>')}'
            '${style('SceneBreak', 'Scene Break', '<w:ind w:firstLine="0"/><w:jc w:val="center"/>')}'
            '${style('Heading1', 'heading 1', '<w:keepNext/><w:pageBreakBefore/><w:spacing w:before="2400" w:after="480"/><w:ind w:firstLine="0"/><w:jc w:val="center"/><w:outlineLvl w:val="0"/>')}'
            '${style('Header', 'header', '<w:spacing w:line="240" w:lineRule="auto"/><w:ind w:firstLine="0"/><w:jc w:val="right"/>')}'
            '</w:styles>'))
    ..add(_entry(
        'word/document.xml',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document $ns><w:body>$body'
            '<w:sectPr><w:headerReference w:type="default" r:id="rId2"/><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/><w:titlePg/></w:sectPr>'
            '</w:body></w:document>'));
  return ZipEncoder().encode(zip);
}

/// An EPUB 3 e-book, for reading on a phone, tablet or e-reader.
List<int> exportEpub(Book b, {DateTime? now}) {
  final stamp = '${(now ?? DateTime.now()).toUtc().toIso8601String().split('.').first}Z';
  final id = 'talestow-${(b.chapters.firstOrNull?.id ?? 'empty')}';
  String page(String title, String body) =>
      '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE html>'
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">'
      '<head><title>${_x(title)}</title><link rel="stylesheet" type="text/css" href="style.css"/></head>'
      '<body>$body</body></html>';
  String inline(String line) => parseRuns(line).map((r) {
        var s = _x(r.text);
        if (r.italic) s = '<em>$s</em>';
        if (r.bold) s = '<strong>$s</strong>';
        return s;
      }).join();

  final contents = _contents(b);
  final zip = Archive()
    // The file type comes first and uncompressed, as the format asks.
    ..add(_entry('mimetype', 'application/epub+zip')
      ..compression = CompressionType.none)
    ..add(_entry('META-INF/container.xml',
        '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'))
    ..add(_entry('OEBPS/style.css',
        'body{line-height:1.5}h1{text-align:center;margin:3em 0 2em}p{margin:0;text-indent:1.5em}p.first{text-indent:0}p.break{text-align:center;text-indent:0;margin:1em 0}.title{text-align:center;margin-top:30%}.title p{text-indent:0}'))
    ..add(_entry(
        'OEBPS/title.xhtml',
        page(b.title,
            '<div class="title"><h1>${_x(b.title)}</h1><p>${_x(b.author)}</p></div>')))
    ..add(_entry(
        'OEBPS/nav.xhtml',
        page('Contents',
            '<nav epub:type="toc"><h1>Contents</h1><ol><li><a href="title.xhtml">${_x(b.title)}</a></li>${[
          for (final (i, c) in contents.indexed)
            '<li><a href="c${i + 1}.xhtml">${_x(c.$1)}</a></li>'
        ].join()}</ol></nav>')));
  for (final (i, (title, paras)) in contents.indexed) {
    var first = true;
    final body = StringBuffer('<h1>${_x(title)}</h1>');
    for (final l in paras) {
      body.write(l == null
          ? '<p class="break">* * *</p>'
          : '<p${first ? ' class="first"' : ''}>${inline(l)}</p>');
      first = l == null;
    }
    zip.add(_entry('OEBPS/c${i + 1}.xhtml', page(title, '$body')));
  }
  final n = [for (var i = 1; i <= contents.length; i++) i];
  zip.add(_entry(
      'OEBPS/content.opf',
      '<?xml version="1.0" encoding="UTF-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">'
          '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">$id</dc:identifier><dc:title>${_x(b.title)}</dc:title>'
          '${b.author.isEmpty ? '' : '<dc:creator>${_x(b.author)}</dc:creator>'}<dc:language>en</dc:language><meta property="dcterms:modified">$stamp</meta></metadata>'
          '<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="css" href="style.css" media-type="text/css"/><item id="title" href="title.xhtml" media-type="application/xhtml+xml"/>'
          '${n.map((i) => '<item id="c$i" href="c$i.xhtml" media-type="application/xhtml+xml"/>').join()}</manifest>'
          '<spine><itemref idref="title"/>${n.map((i) => '<itemref idref="c$i"/>').join()}</spine></package>'));
  return ZipEncoder().encode(zip);
}

enum ExportFormat {
  docx('Word manuscript', 'docx'),
  epub('E-book', 'epub'),
  markdown('Markdown', 'md');

  const ExportFormat(this.label, this.ext);
  final String label, ext;
}

/// Writes the book to its Exports folder, never over an earlier export.
File exportBook(Book b, ExportFormat format) {
  final bytes = switch (format) {
    ExportFormat.docx => exportDocx(b),
    ExportFormat.epub => exportEpub(b),
    ExportFormat.markdown => utf8.encode(exportMarkdown(b)),
  };
  final name = safeName(b.title).isEmpty ? 'Untitled' : safeName(b.title);
  final base = '$name ${dayKey(DateTime.now())}';
  File at(String n) => File(p.join(b.dir.path, 'Exports', '$n.${format.ext}'));
  var f = at(base);
  for (var i = 2; f.existsSync(); i++) {
    f = at('$base ($i)');
  }
  writeAtomic(f, bytes);
  return f;
}

// Backup -----------------------------------------------------------------------------

/// Once a day, zips the book folder (without exports) and keeps the newest 14 zips.
void dailyBackup(String bookDir, String backupRoot, {DateTime? now}) {
  final out = Directory(p.join(backupRoot, p.basename(bookDir)));
  final file = File(p.join(out.path, '${dayKey(now ?? DateTime.now())}.zip'));
  if (file.existsSync()) return;
  final zip = Archive();
  for (final f in Directory(bookDir).listSync(recursive: true).whereType<File>()) {
    final rel = p.relative(f.path, from: bookDir).replaceAll('\\', '/');
    if (rel.startsWith('Exports/') || rel.endsWith('.tmp')) continue;
    zip.add(ArchiveFile.bytes(rel, f.readAsBytesSync()));
  }
  writeAtomic(file, ZipEncoder().encode(zip));
  final old = out
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'^\d{4}-\d\d-\d\d\.zip$').hasMatch(p.basename(f.path)))
      .toList()
    ..sort((a, b) => b.path.compareTo(a.path));
  for (final f in old.skip(14)) {
    f.deleteSync();
  }
}
