import 'dart:math';

// Finding the part of a page that answers something. The same way of working as
// Libstow's "Ask your library".

const _common = {
  'a', 'about', 'after', 'all', 'also', 'am', 'an', 'and', 'any', 'are', 'as', 'at', 'be',
  'because', 'been', 'before', 'being', 'between', 'both', 'but', 'by', 'can', 'could',
  'did', 'do', 'does', 'doing', 'done', 'for', 'from', 'get', 'give', 'had', 'has', 'have',
  'having', 'he', 'her', 'here', 'him', 'his', 'how', 'i', 'if', 'in', 'into', 'is', 'it',
  'its', 'just', 'know', 'like', 'make', 'me', 'mean', 'means', 'more', 'most', 'much',
  'my', 'need', 'no', 'not', 'of', 'on', 'one', 'or', 'other', 'our', 'out', 'over',
  'please', 'should', 'so', 'some', 'such', 'tell', 'than', 'that', 'the', 'their', 'them',
  'then', 'there', 'these', 'they', 'this', 'those', 'to', 'too', 'up', 'use', 'used',
  'using', 'very', 'want', 'was', 'way', 'we', 'were', 'what', 'whats', 'when', 'where',
  'which', 'while', 'who', 'whom', 'why', 'will', 'with', 'would', 'you', 'your',
  'explain', 'describe', 'difference', 'best', 'good', 'happens', 'happen', 'work',
  'works', 'thing', 'things', 'really', 'many',
};

/// The words that matter in a question.
List<String> keywords(String question) {
  final seen = <String>{};
  return [
    for (final m in RegExp(r"[\p{L}\p{N}]+(?:['’._-][\p{L}\p{N}]+)*", unicode: true)
        .allMatches(question))
      if (m[0]!.replaceFirst(RegExp(r"['’]s$"), '') case final w
          when (w.length > 1 || RegExp(r'\d').hasMatch(w)) &&
              !_common.contains(w.toLowerCase()) &&
              seen.add(w.toLowerCase()))
        w
  ].take(8).toList();
}

/// The longest name in a question: "When was Ray Charles born?" gives "Ray Charles".
String? namePhrase(String question) {
  var best = <String>[], run = <String>[];
  for (final part in [...question.split(RegExp(r'\s+')), '']) {
    final w = part.replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
    if (RegExp(r'^\p{Lu}', unicode: true).hasMatch(w) && !_common.contains(w.toLowerCase())) {
      run.add(w);
    } else {
      if (run.length > best.length) best = run;
      run = [];
    }
  }
  return best.isEmpty ? null : best.join(' ');
}

/// Searches from all the words to fewer: a book's search wants every word on the page.
List<String> searches(List<String> words) {
  if (words.isEmpty) return [];
  final byLength = [...words]..sort((a, b) => b.length.compareTo(a.length));
  final out = [
    words.join(' '),
    if (words.length > 2)
      for (final drop in byLength.reversed.take(3)) words.where((w) => w != drop).join(' '),
    if (words.length > 1) ...['${byLength[0]} ${byLength[1]}', byLength[0], byLength[1]],
  ];
  final seen = <String>{};
  return out.where((q) => seen.add(q.toLowerCase())).toList();
}

final _notText = RegExp(
    r'<!--.*?-->|<(script|style|noscript|svg|math|nav|footer|sup|table)\b[^>]*>.*?</\1\s*>',
    caseSensitive: false,
    dotAll: true);
final _block = RegExp(
    r'</?(?:p|div|li|h[1-6]|br|tr|dd|dt|pre|blockquote|section|ul|ol|dl|figcaption)\b[^>]*>',
    caseSensitive: false);
final _tag = RegExp(r'<[^>]*>');
const _entities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'ndash': '–',
  'mdash': '—', 'hellip': '…', 'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“',
};

/// The readable paragraphs of a web page, without menus, tables and scripts.
List<String> pageParagraphs(String html) {
  final body = html.indexOf('<body');
  return (body < 0 ? html : html.substring(body))
      .replaceAll(_notText, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(_block, '\n')
      .replaceAll(_tag, '')
      .replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-z]+);'), (m) {
        final e = m[1]!;
        if (!e.startsWith('#')) return _entities[e] ?? m[0]!;
        final n = e[1] == 'x'
            ? int.tryParse(e.substring(2), radix: 16)
            : int.tryParse(e.substring(1));
        return n == null || n > 0x10FFFF ? m[0]! : String.fromCharCode(n);
      })
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.split(' ').length >= 6)
      .toList();
}

String _stem(String w) {
  final s = w.toLowerCase();
  return s.substring(0, min(6, s.length));
}

final _letters = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// The run of paragraphs, up to [limit] words, that says most about [words]; where it
/// starts; and how good it is. Rare words count for more.
({String text, int at, double score})? bestPassage(
    List<String> paragraphs, List<String> words, int limit) {
  if (paragraphs.isEmpty) return null;
  // "harbour-master's" is found by its parts, as the page's own words are.
  final stems = {
    for (final w in words)
      for (final m in _letters.allMatches(w))
        if (m[0]!.length > 1) _stem(m[0]!)
  };
  final has = [
    for (final p in paragraphs)
      {for (final m in _letters.allMatches(p)) _stem(m[0]!)}.intersection(stems)
  ];
  final sizes = [for (final p in paragraphs) p.split(' ').length];
  final weight = {
    for (final s in stems)
      s: switch (has.where((h) => h.contains(s)).length) {
        0 => 0.0,
        final d => 1 + log(paragraphs.length / d),
      }
  };
  final total = weight.values.fold(0.0, (n, w) => n + max(w, 1.0));
  var from = 0, to = 1, best = -1.0;
  for (var start = 0; start < paragraphs.length; start++) {
    final covered = <String>{};
    var count = 0, end = start;
    while (end < paragraphs.length && (end == start || count + sizes[end] <= limit)) {
      count += sizes[end];
      covered.addAll(has[end++]);
    }
    final score = covered.fold(0.0, (n, s) => n + weight[s]!) / max(total, 1) +
        (start == 0 ? 0.05 : 0);
    if (score > best) (from, to, best) = (start, end, score);
  }
  var text = paragraphs.sublist(from, to).join('\n');
  final all = text.split(' ');
  if (all.length > limit + 20) {
    // One long paragraph: the part with the words in it.
    var first = all.indexWhere(
        (w) => _letters.allMatches(w).any((m) => stems.contains(_stem(m[0]!))));
    first = first < limit ~/ 2 ? 0 : min(first - limit ~/ 4, all.length - limit);
    text = '${first > 0 ? '… ' : ''}${all.sublist(first, first + limit).join(' ')}'
        '${first + limit < all.length ? ' …' : ''}';
  }
  return (text: text, at: from, score: best);
}
