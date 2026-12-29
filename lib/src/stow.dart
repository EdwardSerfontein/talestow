import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'passages.dart';
import 'pin.dart';
import 'sqlite.dart';

/// Something found in the other Stow apps.
class Found {
  Found(this.title, this.from, this.text, this.link, {this.score = 0});
  final String title, from, text;

  /// Opens it in its app: `libstow://…` or `sitestow://…`.
  final String link;
  final double score;

  Pin get pin => Pin(title: title, from: from, text: text, link: link);
}

/// A program that answers on 127.0.0.1, started when it is first needed.
class LocalServer {
  LocalServer(this.exe, this.args, this.ready, {this.patience = 20});
  final File exe;
  final List<String> Function(int port) args;

  /// An address that answers once the program is ready.
  final String ready;

  /// How long starting may take, in seconds.
  final int patience;

  /// Makes a program stop with Talestow, however Talestow ends (set by the app).
  static Future<void> Function(int pid) tie = (_) async {};

  static final http = HttpClient()..findProxy = (_) => 'DIRECT';

  Future<Uri>? _address;
  Process? _process;
  bool get running => _process != null;

  Future<Uri> address() => _address ??= _start()..ignore();

  Future<Uri> _start() async {
    Process? process;
    try {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      process = _process =
          await Process.start(exe.path, args(port), workingDirectory: exe.parent.path);
      await tie(process.pid);
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      var ended = false;
      unawaited(process.exitCode.then((_) {
        ended = true;
        if (identical(_process, process)) stop();
      }));
      final base = Uri.parse('http://127.0.0.1:$port');
      final clock = Stopwatch()..start();
      while (clock.elapsed.inSeconds < patience && !ended) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        try {
          final r = await (await http.getUrl(base.resolve(ready))).close();
          await r.drain<void>();
          if (r.statusCode == 200) return base;
        } on IOException {
          // Not listening yet.
        }
      }
      throw StowException('${p.basenameWithoutExtension(exe.path)} did not start. '
          'The computer may be short of memory.');
    } catch (_) {
      if (identical(_process, process)) stop();
      rethrow;
    }
  }

  void stop() {
    _process?.kill();
    _process = null;
    _address = null;
  }
}

class StowException implements Exception {
  StowException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _link(String start, Map<String, String> query) =>
    '$start?${query.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

/// What the other Stow apps keep on this computer. Their data is only read.
class Stow {
  Stow({Map<String, String>? environment}) : _env = environment ?? Platform.environment;
  final Map<String, String> _env;

  String get _local => _env['LOCALAPPDATA'] ?? '.';
  String home(String app) => switch (_env['${app.toUpperCase()}_HOME']) {
        final h? when h.isNotEmpty => h,
        _ => p.join(_local, app)
      };
  File _in(String app, String a, [String? b, String? c]) => File(p.join(home(app), a, b, c));

  File program(String app) =>
      File(p.join(_local, 'Programs', app, '${app.toLowerCase()}.exe'));

  /// Opens a link in the app it belongs to. An open app comes forward.
  Future<void> open(String link) async {
    final app = switch (Uri.tryParse(link)?.scheme) {
      'libstow' => 'Libstow',
      'sitestow' => 'Sitestow',
      _ => throw StowException('This link can\'t be opened.')
    };
    final exe = program(app);
    if (!exe.existsSync()) throw StowException('$app isn\'t installed on this computer.');
    await Process.start(exe.path, [link],
        workingDirectory: exe.parent.path, mode: ProcessStartMode.detached);
  }

  // Libstow's books ------------------------------------------------------------------

  File get _library => _in('Libstow', 'library.xml');
  late final _kiwix = LocalServer(
      _in('Libstow', 'bin', 'kiwix', 'kiwix-serve.exe'),
      (port) => [
            '--address=127.0.0.1',
            '--port=$port',
            '--monitorLibrary',
            '--nosearchbar',
            '--skipInvalid',
            '--attachToProcess=$pid',
            '--library',
            _library.path,
          ],
      '/catalog/v2/entries?count=1');

  /// Finished books, by id.
  Map<String, String> get books {
    if (!_kiwix.exe.existsSync() || !_library.existsSync()) return {};
    try {
      return {
        for (final e in XmlDocument.parse(_library.readAsStringSync())
            .findAllElements('entry'))
          e.getElement('id')!.innerText.trim().replaceFirst('urn:uuid:', ''):
              e.getElement('title')?.innerText.trim() ?? 'Book'
      };
    } on Object {
      return {}; // being written just now
    }
  }

  Future<String> _get(String path, [Map<String, String>? query]) async {
    final base = await _kiwix.address();
    final request = await LocalServer.http
        .getUrl(base.resolve(path).replace(queryParameters: query));
    final r = await request.close().timeout(const Duration(seconds: 25));
    final body = await r
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw HttpException('${r.statusCode}');
    return body;
  }

  /// The name each book has in the addresses of its pages.
  Future<Map<String, String>> _names() async => {
        for (final e in XmlDocument.parse(
                await _get('/catalog/v2/entries', {'count': '-1'}))
            .findAllElements('entry'))
          for (final l in e.findElements('link'))
            if (l.getAttribute('type') == 'text/html')
              e.getElement('id')!.innerText.trim().replaceFirst('urn:uuid:', ''):
                  Uri.parse(l.getAttribute('href')!)
                      .pathSegments
                      .lastWhere((s) => s.isNotEmpty)
      };

  /// Pages that may be about [words], best first: title and (encoded) path.
  Future<List<(String, String, double)>> _pages(
      String id, String name, List<String> words, String? phrase) async {
    final out = <(String, String, double)>[];
    // A page named after what is asked is usually the best one.
    final longest = words.reduce((a, b) => b.length > a.length ? b : a);
    for (final term in {?phrase, words.join(' '), longest}) {
      try {
        final found = jsonDecode(
            await _get('/suggest', {'content': name, 'term': term, 'count': '3'}));
        var i = 0;
        for (final s in (found as List).whereType<Map<String, dynamic>>()) {
          if (s['kind'] != 'path') continue;
          final title = '${s['value']}';
          out.add((
            title,
            Uri(path: '${s['path']}').path,
            title.toLowerCase() == term.toLowerCase() ? 4 : 2.5 - i++ * 0.5
          ));
        }
      } on Exception {
        // No title search in this book.
      }
    }
    var got = 0;
    for (final (n, q) in searches(words).indexed) {
      final XmlDocument xml;
      try {
        xml = XmlDocument.parse(await _get('/search', {
          'books.id': id,
          'pattern': q,
          'format': 'xml',
          'start': '0',
          'pageLength': '5'
        }));
      } on Exception {
        break; // a book without full-text search
      }
      for (final (i, item) in xml.findAllElements('item').indexed) {
        final link = item.getElement('link')?.innerText.trim() ?? '';
        final path = link.replaceFirst(RegExp(r'^/content/[^/]*/'), '');
        final title = item.getElement('title')?.innerText.trim() ?? '';
        final named = words.any((w) => title.toLowerCase().contains(w.toLowerCase()));
        out.add((title, path, 3 - n * 0.6 - i * 0.3 + (named ? 1 : 0)));
        got++;
      }
      if (got >= 3) break;
    }
    return out;
  }

  /// The best passages of the books about [question].
  Future<List<Found>> searchBooks(String question, {int limit = 6, int length = 110}) async {
    final list = books, words = keywords(question);
    if (list.isEmpty || words.isEmpty) return [];
    final names = await _names();
    final phrase = namePhrase(question);
    final pages = [
      for (final found in await Future.wait([
        for (final b in list.entries)
          if (names[b.key] case final name?)
            _pages(b.key, name, words, phrase)
                .then((all) => [for (final f in all) (b.key, name, f)])
      ]))
        ...found
    ]..sort((a, b) => b.$3.$3.compareTo(a.$3.$3));
    final seen = <String>{};
    final read = await Future.wait([
      for (final (id, name, (title, path, rank)) in pages
          .where((c) => c.$3.$2.isNotEmpty && seen.add('${c.$1} ${c.$3.$2}'))
          .take(limit + 2))
        _read(id, list[id]!, '/content/$name/$path', title, path, rank, words, length)
    ]);
    return _best(read.nonNulls.toList(), limit);
  }

  Future<Found?> _read(String id, String book, String address, String title, String path,
      double rank, List<String> words, int length) async {
    try {
      final html = await _get(address);
      final best = await Isolate.run(() => bestPassage(pageParagraphs(html), words, length));
      if (best == null || best.score <= 0.05) return null;
      return Found(
          title,
          book,
          best.text,
          _link('libstow://page', {'book': id, 'path': path, 'find': words.join(' ')}),
          score: best.score + rank * 0.15);
    } on Exception {
      return null;
    }
  }

  static List<Found> _best(List<Found> all, int limit) {
    all.sort((a, b) => b.score.compareTo(a.score));
    // Without the weak ones, once there is a good one.
    return all.where((f) => f.score >= all.first.score * 0.35).take(limit).toList();
  }

  // Highlights and saved articles ----------------------------------------------------

  File get _reading => _in('Sitestow', 'reading.db');
  File get _marks => _in('Libstow', 'libstow.db');

  bool get hasArticles =>
      readRows(_reading, 'SELECT 1 FROM articles LIMIT 1').isNotEmpty;

  /// Highlights and notes, in Libstow and Sitestow, with every word in them.
  List<Found> searchHighlights(String question) {
    final words = keywords(question).map((w) => w.toLowerCase()).toList();
    if (words.isEmpty) return [];
    bool about(List<Object?> r) {
      final all = r.whereType<String>().join('\n').toLowerCase();
      return words.every(all.contains);
    }

    String text(Object? quote, Object? note) =>
        [quote, note].whereType<String>().where((s) => s.trim().isNotEmpty).join('\n');
    return [
      for (final r in readRows(_marks,
          'SELECT id, book_id, path, page_title, text, note FROM highlights ORDER BY at DESC'))
        if (about(r.sublist(3)))
          Found('${r[3]}', 'Your highlight in Libstow', text(r[4], r[5]),
              _link('libstow://page',
                  {'book': '${r[1]}', 'path': '${r[2]}', 'highlight': '${r[0]}'})),
      for (final r in readRows(
          _reading,
          'SELECT h.id, h.article_id, h.start_block, a.title, h.text, h.note '
          'FROM highlights h JOIN articles a ON a.id = h.article_id ORDER BY h.created_at DESC'))
        if (about(r.sublist(3)))
          Found('${r[3]}', 'Your highlight in Sitestow', text(r[4], r[5]),
              _link('sitestow://article',
                  {'id': '${r[1]}', 'block': '${r[2]}', 'highlight': '${r[0]}'})),
    ].take(10).toList();
  }

  /// Saved articles about [question]: every word, or for a question any of them.
  List<Found> searchArticles(String question,
      {int limit = 4, int length = 110, bool any = false}) {
    final words = keywords(question);
    if (words.isEmpty) return [];
    final query = words.map((w) => '"$w"${w.length > 3 ? '*' : ''}').join(any ? ' OR ' : ' AND ');
    final found = <Found>[];
    for (final r in readRows(
        _reading,
        'SELECT a.id, a.title, a.site, article_fts.body FROM article_fts '
        'JOIN articles a ON a.id = article_fts.rowid WHERE article_fts MATCH ?1 '
        'ORDER BY bm25(article_fts, 8.0, 2.0, 1.0, 4.0) LIMIT $limit',
        [query])) {
      final body = '${r[3]}'.split('\n');
      final best = bestPassage(body, words, length);
      if (best == null) continue;
      found.add(Found(
          '${r[1]}',
          '${r[2]}, saved in Sitestow',
          best.text,
          _link('sitestow://article',
              {'id': '${r[0]}', 'block': '${best.at}', 'find': words.join(' ')}),
          score: best.score + 0.45));
    }
    return found;
  }

  // Libstow's AI ---------------------------------------------------------------------

  static const _models = {
    'careful': ('Qwen3.5-2B-Q4_K_M.gguf', 1280835840, 450),
    'quick': ('Qwen3.5-0.8B-Q8_0.gguf', 833590240, 520),
  };

  File get _llama => _in('Libstow', 'bin', 'llama', 'llama-server.exe');

  /// The model chosen in Libstow, or else one that is there, and how many words of
  /// sources it gets.
  (File, int)? get model {
    if (!_llama.existsSync()) return null;
    final chosen = readRows(_marks, "SELECT value FROM settings WHERE key = 'ai_model'")
        .firstOrNull
        ?.first;
    for (final key in {'$chosen', ..._models.keys}) {
      final (name, size, words) = _models[key] ?? ('', 0, 0);
      final f = _in('Libstow', 'models', name);
      if (name.isNotEmpty && f.existsSync() && f.lengthSync() == size) return (f, words);
    }
    return null;
  }

  LocalServer? _ai;
  HttpClientRequest? _asking;
  Timer? _rest;

  static const _system = 'You answer questions using only the numbered sources below. '
      'After each fact, write the number of the source it comes from in square brackets, like [1]. '
      'If the sources don\'t answer the question, say: "I couldn\'t find this in your books." '
      'Don\'t add facts that aren\'t in the sources. Keep the answer short: a few sentences.';

  /// What to answer from.
  Future<List<Found>> sources(String question) async {
    final budget = model?.$2 ?? 450;
    final all = _best([
      ...await searchBooks(question, limit: 4, length: 190),
      ...searchArticles(question, limit: 3, length: 190, any: true),
    ], 4);
    var used = 0;
    return [
      for (final f in all)
        if (f.text.split(RegExp(r'\s+')).length case final n
            when used == 0 || used + n <= budget)
          () {
            used += n;
            return f;
          }()
    ];
  }

  /// The answer, piece by piece. Stop listening to stop the AI.
  Stream<String> answer(String question, List<Found> sources) async* {
    final (file, _) = model ?? (throw StowException('The AI isn\'t set up.'));
    _rest?.cancel();
    final ai = _ai ??= LocalServer(
        _llama,
        (port) => [
              '--model', file.path,
              '--host', '127.0.0.1', '--port', '$port',
              '--ctx-size', '4096', '--parallel', '1',
              '--threads', '${Platform.numberOfProcessors.clamp(1, 8)}',
              '--no-webui',
            ],
        '/health',
        patience: 120);
    HttpClientRequest? request;
    try {
      final base = await ai.address();
      request = _asking = await LocalServer.http.postUrl(base.resolve('/v1/chat/completions'));
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode({
        'messages': [
          {'role': 'system', 'content': _system},
          {
            'role': 'user',
            'content': 'Sources:\n\n${[
              for (final (i, s) in sources.indexed)
                '[${i + 1}] ${s.title} (${s.from})\n${s.text}\n\n'
            ].join()}Question: ${question.trim()}'
          },
        ],
        'stream': true,
        'temperature': 0.2,
        'max_tokens': 450,
        'cache_prompt': true,
        'chat_template_kwargs': {'enable_thinking': false},
      })));
      final r = await request.close();
      if (r.statusCode != 200) {
        await r.drain<void>();
        throw StowException('The AI could not answer (${r.statusCode}).');
      }
      await for (final line in r.transform(utf8.decoder).transform(const LineSplitter())) {
        if (!line.startsWith('data: ') || line.contains('[DONE]')) continue;
        final j = jsonDecode(line.substring(6));
        if (j case {'choices': [{'delta': {'content': final String t}}, ...]}
            when t.isNotEmpty) {
          yield t;
        }
      }
    } finally {
      request?.abort();
      if (identical(_asking, request)) _asking = null;
      // Give the memory back after a while.
      _rest = Timer(const Duration(minutes: 10), ai.stop);
    }
  }

  void stopAnswer() => _asking?.abort();

  void close() {
    _rest?.cancel();
    if (_ai?.running ?? false) _ai!.stop();
    if (_kiwix.running) _kiwix.stop();
  }
}
