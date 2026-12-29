import 'package:flutter/services.dart';

final _word = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);

int countWords(String text) => _word.allMatches(text).length;

/// "1,234"
String grouped(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

String plural(int n, String one, [String? many]) =>
    '${grouped(n)} ${n == 1 ? one : many ?? '${one}s'}';

/// A line that marks a break inside a scene: ***, * * *, ---, or #.
bool isBreak(String line) =>
    RegExp(r'^\s*(\*\s*\*\s*\*|-\s*-\s*-|#)\s*$').hasMatch(line);

/// In the editor every Enter is a new paragraph. In a Markdown file paragraphs are
/// separated by an empty line, so other Markdown apps show them the same way.
String toDisk(String text) =>
    text.isEmpty ? '' : '${text.replaceAll('\n', '\n\n')}\n';

String fromDisk(String raw) {
  var t = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (t.startsWith('\uFEFF')) t = t.substring(1);
  if (t.endsWith('\n')) t = t.substring(0, t.length - 1);
  return t.replaceAll('\n\n', '\n');
}

class TextRun {
  const TextRun(this.text, {this.bold = false, this.italic = false});
  final String text;
  final bool bold, italic;

  @override
  bool operator ==(Object other) =>
      other is TextRun &&
      other.text == text &&
      other.bold == bold &&
      other.italic == italic;
  @override
  int get hashCode => Object.hash(text, bold, italic);
  @override
  String toString() => '${bold ? 'b' : ''}${italic ? 'i' : ''}"$text"';
}

/// *italic*, **bold** and ***both***, with positions relative to the line.
class Emphasis {
  const Emphasis(this.start, this.end, this.marks);
  final int start, end, marks;
}

final _emphasis = RegExp(r'(?<!\*)(\*{1,3})(?=[^\s*])(.+?)(?<=[^\s*])\1(?!\*)');

List<Emphasis> findEmphasis(String line) => isBreak(line) || !line.contains('*')
    ? const []
    : [
        for (final m in _emphasis.allMatches(line))
          Emphasis(m.start, m.end, m[1]!.length)
      ];

List<TextRun> parseRuns(String line, {bool bold = false, bool italic = false}) {
  final runs = <TextRun>[];
  void plain(String s) {
    if (s.isNotEmpty) runs.add(TextRun(s, bold: bold, italic: italic));
  }

  var at = 0;
  for (final e in findEmphasis(line)) {
    plain(line.substring(at, e.start));
    runs.addAll(parseRuns(line.substring(e.start + e.marks, e.end - e.marks),
        bold: bold || e.marks >= 2, italic: italic || e.marks != 2));
    at = e.end;
  }
  plain(line.substring(at));
  return runs;
}

/// Turns straight quotes, -- and ... into “curly quotes”, — and … while typing.
class SmartTyping extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final at = now.selection.baseOffset - 1;
    if (!now.selection.isCollapsed ||
        at < 0 ||
        now.composing.isValid && !now.composing.isCollapsed ||
        !old.selection.isValid ||
        old.selection.start != at) {
      return now;
    }
    final removed = old.selection.end - old.selection.start;
    if (now.text.length != old.text.length - removed + 1) return now;

    final before = now.text.substring(0, at);
    var drop = 0;
    String? put;
    switch (now.text[at]) {
      case '"':
        put = _opens(before, '“', '”') ? '“' : '”';
      case "'":
        put = _opens(before, '‘', '’') ? '‘' : '’';
      case '-' when before.endsWith('-') &&
            // A line of dashes is a break, not a dash.
            before.substring(before.lastIndexOf('\n') + 1).contains(RegExp('[^-]')):
        put = '—';
        drop = 1;
      case '.' when before.endsWith('..') && !before.endsWith('...'):
        put = '…';
        drop = 2;
    }
    if (put == null) return now;
    return TextEditingValue(
      text: before.substring(0, at - drop) + put + now.text.substring(at + 1),
      selection: TextSelection.collapsed(offset: at - drop + 1),
    );
  }

  static bool _opens(String before, String open, String close) {
    // Look past emphasis marks: *"Hello* opens, *hello*" closes.
    var i = before.length;
    while (i > 0 && before[i - 1] == '*') {
      i--;
    }
    if (i == 0) return true;
    final c = before[i - 1];
    if (RegExp(r'[\s(\[{]').hasMatch(c)) return true;
    if (c == '“' && open == '‘' || c == '‘' && open == '“') return true;
    if (c == '—' || c == '–' || c == '-') {
      // “Wait—” closes speech that was cut off; otherwise a quote after a dash opens.
      final line = before.substring(before.lastIndexOf('\n') + 1);
      return line.lastIndexOf(open) <= line.lastIndexOf(close);
    }
    return false;
  }
}

/// Straight quotes, -- and ... in [text] as [SmartTyping] would have made them.
String curl(String text, {String before = ''}) {
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    out.write(switch (c) {
      '"' => SmartTyping._opens('$before$out', '“', '”') ? '“' : '”',
      "'" => SmartTyping._opens('$before$out', '‘', '’') ? '‘' : '’',
      _ => c
    });
  }
  return '$out'.replaceAll('...', '…').replaceAll('--', '—');
}

RegExp searchPattern(String query, {bool matchCase = false, bool wholeWord = false}) {
  // Straight and curly quotes find each other.
  final q = RegExp.escape(query)
      .replaceAll(RegExp('["“”]'), '["“”]')
      .replaceAll(RegExp("['‘’]"), "['‘’]");
  return RegExp(
      wholeWord ? '(?<![\\p{L}\\p{N}])(?:$q)(?![\\p{L}\\p{N}])' : q,
      caseSensitive: matchCase,
      unicode: true);
}

final _sentenceEnd = RegExp(
    r"""[.!?…]+["”’')\]*]*\s+(?=["“‘(\[*]*[\p{Lu}\p{N}])""",
    unicode: true);
final _shortened = RegExp(r'\b(?:Mr|Mrs|Ms|Dr|St|Prof|Capt|Sgt|Lt)\.\s+$');

/// Start and end of each sentence. A paragraph always ends one.
List<(int, int)> splitSentences(String text) {
  final out = <(int, int)>[];
  void add(int from, int to) {
    while (from < to && text[from].trim().isEmpty) {
      from++;
    }
    while (to > from && text[to - 1].trim().isEmpty) {
      to--;
    }
    if (to > from) out.add((from, to));
  }

  var offset = 0;
  for (final line in text.split('\n')) {
    var at = 0;
    for (final m in _sentenceEnd.allMatches(line)) {
      if (_shortened.hasMatch(line.substring(at, m.end))) continue;
      add(offset + at, offset + m.end);
      at = m.end;
    }
    add(offset + at, offset + line.length);
    offset += line.length + 1;
  }
  return out;
}

/// The place in [text] that a search for [find] is about: the words as they are, or else
/// the sentence with most of them.
(int, int)? bestPlace(String text, String find) {
  final whole = find.trim().isEmpty ? null : searchPattern(find.trim()).firstMatch(text);
  if (whole != null) return (whole.start, whole.end);
  final words = [for (final m in _word.allMatches(find)) searchPattern(m[0]!)];
  (int, int)? best;
  var most = 0;
  for (final s in splitSentences(text)) {
    final here = text.substring(s.$1, s.$2);
    final n = words.where((w) => w.hasMatch(here)).length;
    if (n > most) (best, most) = (s, n);
  }
  return best;
}

/// Where [quote] is now: the place nearest to where it was. Null when it's gone.
int? locate(String text, String quote, int near) {
  if (quote.isEmpty) return null;
  int? best;
  for (var i = text.indexOf(quote); i >= 0; i = text.indexOf(quote, i + 1)) {
    if (best == null || (i - near).abs() < (best - near).abs()) best = i;
  }
  return best;
}
