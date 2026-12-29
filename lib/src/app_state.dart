import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'book.dart';
import 'continuity.dart';
import 'dictation.dart';
import 'files.dart';
import 'native.dart';
import 'research.dart';
import 'stow.dart';
import 'text.dart';

enum AppTheme {
  system('Same as Windows'),
  light('Light'),
  sepia('Sepia'),
  dark('Dark');

  const AppTheme(this.label);
  final String label;
}

class Settings {
  AppTheme theme = AppTheme.system;
  String font = 'Georgia', language = '', library = '';
  double size = 18, width = 680;
  bool smartTyping = true, spelling = true;

  /// Reading aloud: the voice's id, and the speed from -10 to 10.
  String voice = '';
  int rate = 0;

  /// The language spoken for dictation.
  String dictation = 'en';

  void read(Map<String, dynamic> j) {
    T get<T>(String k, T other) => j[k] is T ? j[k] as T : other;
    theme = AppTheme.values.asNameMap()[j['theme']] ?? theme;
    font = get('font', font);
    language = get('language', language);
    library = get('library', library);
    size = get<num>('size', size).toDouble().clamp(12, 32);
    width = get<num>('width', width).toDouble().clamp(400, 1200);
    smartTyping = get('smartTyping', smartTyping);
    spelling = get('spelling', spelling);
    voice = get('voice', voice);
    rate = get<num>('rate', rate).toInt().clamp(-10, 10);
    dictation = get('dictation', dictation);
    if (!dictationLanguages.containsKey(dictation)) dictation = 'en';
  }

  Map<String, dynamic> toJson() => {
        'theme': theme.name,
        'font': font,
        'language': language,
        'library': library,
        'size': size,
        'width': width,
        'smartTyping': smartTyping,
        'spelling': spelling,
        'voice': voice,
        'rate': rate,
        'dictation': dictation,
      };
}

class SearchHit {
  SearchHit(this.item, this.start, this.end);
  final Item item;
  final int start, end;
}

enum BookView {
  write('Write'),
  cards('Cards'),
  timeline('Timeline'),
  check('Check');

  const BookView(this.label);
  final String label;
}

/// A scene being read aloud, sentence by sentence.
class Listening {
  Listening(this.item, this.sentences, this.index);
  final Item item;
  final List<(int, int)> sentences;
  int index;
  bool paused = false;
  (int, int) get sentence => sentences[index];
}

/// Speech being written down. The text it goes into can't be typed in meanwhile.
class Dictating {
  Dictating(this.item, this.at);
  final Item item;

  /// Where the next words go.
  int at;
  bool recording = true;

  /// Pieces of speech that aren't text yet.
  int waiting = 0;
  final level = ValueNotifier<double>(0);
}

class AppState extends ChangeNotifier {
  AppState(
      {this.saveDelay = const Duration(milliseconds: 700),
      this.background = true,
      Stow? stow,
      this.transcriberForTests})
      : stow = stow ?? Stow();
  final Transcriber? transcriberForTests;

  /// The other Stow apps.
  final Stow stow;
  late final research = Research(stow);
  late final Transcriber transcriber;
  final Duration saveDelay;

  /// Whether the check runs beside the interface; tests run it in place.
  final bool background;

  final settings = Settings();
  late File _settingsFile;
  late String defaultLibrary;
  List<String> languages = [];
  List<(String, String)> voices = [];

  List<BookInfo> books = [];
  Book? book;
  Item? current;
  BookView view = BookView.write;
  bool story = false, focus = false, details = true, sidebar = true;

  /// Whether the panel beside the text shows research instead of the details.
  bool researching = false;

  /// Where the cursor is in the open text.
  int caret = 0;

  /// Something the user should know: a failed save, a file that can't be read.
  String? error;

  /// Changes when the open text was replaced from outside the editor.
  int revision = 0;

  /// Where the editor should go when it opens [current].
  (int, int)? jump;

  /// Text typed but not on disk yet, by item id.
  final _pending = <String, (Item, String)>{};
  bool _bookDirty = false;
  Timer? _timer;
  final _lastVersion = <String, DateTime>{};
  bool get unsaved => _pending.isNotEmpty || _bookDirty;

  Directory get library =>
      Directory(settings.library.isEmpty ? defaultLibrary : settings.library);

  Future<void> start({String? home}) async {
    home ??= Platform.environment['TALESTOW_HOME'];
    if (home != null && home.isNotEmpty) {
      _settingsFile = File(p.join(home, 'settings.json'));
      defaultLibrary = p.join(home, 'Books');
    } else {
      _settingsFile = File(p.join(
          Platform.environment['LOCALAPPDATA'] ?? '.', 'Talestow', 'settings.json'));
      defaultLibrary =
          p.join((await getApplicationDocumentsDirectory()).path, 'Talestow');
    }
    try {
      settings.read(jsonDecode(_settingsFile.readAsStringSync()) as Map<String, dynamic>);
    } on Object {
      // First start, or a damaged file: the usual settings.
    }
    languages = await Native.languages();
    if (!languages.contains(settings.language)) {
      final here = PlatformDispatcher.instance.locale;
      settings.language = [here.toLanguageTag(), 'en-US'].firstWhere(
          languages.contains,
          orElse: () => languages.firstOrNull ?? '');
    }
    voices = await Native.voices();
    if (!voices.any((v) => v.$1 == settings.voice)) {
      settings.voice = voices.firstOrNull?.$1 ?? '';
    }
    transcriber = transcriberForTests ??
        Transcriber(Directory(p.join(_settingsFile.parent.path, 'whisper')), stow);
    LocalServer.tie = Native.tie;
    Native.listen(
        onSpoken: _spoken, onFinished: _finished, onHeard: _heard, onOpen: openLink);
    refresh();
  }

  void report(Object e) {
    error = switch (e) {
      FileSystemException(:final message, :final path, :final osError) =>
        '$message${osError == null ? '' : ': ${osError.message}'}${path == null ? '' : '\n$path'}',
      FormatException(:final message) => message,
      _ => '$e',
    };
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  void changeSettings(void Function(Settings) change) {
    final before = settings.library;
    change(settings);
    try {
      writeAtomic(_settingsFile, utf8.encode(jsonEncode(settings.toJson())));
    } on FileSystemException catch (e) {
      report(e);
    }
    if (settings.library != before) refresh();
    notifyListeners();
  }

  void refresh() {
    try {
      books = listBooks(library);
      if (settings.library.isNotEmpty && !library.existsSync()) {
        error = 'The books folder can\'t be found: ${library.path}\n'
            'If it is on a drive that is unplugged, plug it in and start Talestow again.';
      }
    } on FileSystemException catch (e) {
      books = [];
      report(e);
    }
    notifyListeners();
  }

  // Books ----------------------------------------------------------------------------

  void createBook(String title, String author) {
    try {
      final b = Book.create(library, title, author: author);
      final s = Scene(title: 'Scene 1');
      b.chapters.add(Chapter(scenes: [s]));
      b
        ..saveText(s, '')
        ..save();
      openBook(b.dir);
    } on FileSystemException catch (e) {
      report(e);
    }
  }

  void importFile(String path) {
    try {
      openBook(importBook(library, File(path)).dir);
    } on Exception catch (e) {
      report(e);
    }
  }

  void openBook(Directory dir) {
    try {
      final b = Book.open(dir);
      book = b;
      current = b.scenes.where((s) => s.id == b.lastScene).firstOrNull ??
          b.scenes.firstOrNull;
      jump = null;
      view = BookView.write;
      story = false;
      _result = null;
      _acting.clear();
      _lastVersion.clear();
      final n = b.unreadable.length;
      error = n == 0
          ? null
          : '${plural(n, 'file')} in this book could not be read. Talestow leaves '
              '${n == 1 ? 'it' : 'them'} as is; close other programs that use the book '
              'folder and open the book again.';
      notifyListeners();
      _backup(dir.path, p.join(library.path, 'Backups'));
    } on Exception catch (e) {
      report(e);
    }
  }

  Future<void> _backup(String dir, String to) async {
    try {
      await Isolate.run(() => dailyBackup(dir, to));
    } on Exception catch (e) {
      report('Today\'s backup could not be made. $e');
    }
  }

  void closeBook() {
    if (!flush()) return;
    if (finishDictating()) return;
    if (listening != null) stopListening();
    book = null;
    current = null;
    refresh();
  }

  /// Moves the book's folder to "Deleted books" in the library.
  void deleteBook(BookInfo b) {
    try {
      final bin = Directory(p.join(library.path, 'Deleted books'))
        ..createSync(recursive: true);
      var to = p.join(bin.path, p.basename(b.dir.path));
      for (var i = 2; Directory(to).existsSync(); i++) {
        to = p.join(bin.path, '${p.basename(b.dir.path)} $i');
      }
      b.dir.renameSync(to);
    } on FileSystemException catch (e) {
      report(e);
    }
    refresh();
  }

  /// Opens a `talestow://scene?book=<folder>&id=<id>&find=<words>` link, from Findstow.
  /// Only books in the books folder can be opened this way.
  void openLink(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null || uri.scheme != 'talestow') return;
    final to = uri.queryParameters;
    if (book == null || p.basename(book!.dir.path) != to['book']) {
      if (book != null) closeBook();
      if (book != null) return;
      final b = books.where((b) => p.basename(b.dir.path) == to['book']).firstOrNull;
      if (b == null) return report('That book isn\'t in your books folder.');
      openBook(b.dir);
    }
    final i = book?.items.where((i) => i.id == to['id']).firstOrNull;
    if (book == null) return;
    if (i == null) return report('That text is no longer in the book. Look in its trash.');
    open(i, at: bestPlace(text(i), to['find'] ?? ''));
  }

  /// Looks words from the text up in the other Stow apps.
  void lookUp(String what) {
    if (what.trim().isEmpty) return;
    details = researching = true;
    research.words.text = what.trim();
    notifyListeners();
    research.search();
  }

  // Writing --------------------------------------------------------------------------

  String text(Item i) => _pending[i.id]?.$2 ?? book!.text(i.id);

  void open(Item i, {(int, int)? at}) {
    if (listening != null && listening!.item != i) stopListening();
    flush();
    current = i;
    jump = at;
    if (at != null) revision++;
    view = BookView.write;
    story = i is StoryEntry;
    if (i is Scene) {
      book!.lastScene = i.id;
      _bookDirty = true;
      _schedule();
    }
    notifyListeners();
    // For what the book says about this character.
    if (i is StoryEntry && i.kind == StoryKind.character) check();
  }

  void step(int by) {
    final all = <Item>[...story ? book!.story : book!.scenes];
    final i = current == null ? -1 : all.indexOf(current!);
    if (i >= 0 && i + by >= 0 && i + by < all.length) open(all[i + by]);
  }

  void edited(Item i, String text) {
    if (text == this.text(i)) return;
    final last = _lastVersion[i.id];
    if (last == null || DateTime.now().difference(last).inMinutes >= 30) {
      _version(i, '');
    }
    final was = unsaved;
    _pending[i.id] = (i, text);
    _schedule();
    if (!was) notifyListeners();
  }

  void _version(Item i, String label) {
    try {
      book!.addVersion(i.id, text(i), label: label);
      _lastVersion[i.id] = DateTime.now();
    } on FileSystemException catch (e) {
      report(e);
    }
  }

  void keepVersion(Item i, String label) {
    flush();
    _version(i, label.trim().isEmpty ? 'Kept' : label);
    notifyListeners();
  }

  /// Replaces an item's text, keeping what was there as a version.
  void replaceText(Item i, String text, String label) {
    if (listening?.item == i) stopListening();
    _version(i, label);
    _pending[i.id] = (i, text);
    revision++;
    flush();
    notifyListeners();
  }

  void changed() {
    _bookDirty = true;
    _schedule();
    notifyListeners();
    if (view == BookView.timeline || view == BookView.check) check();
  }

  void _schedule([Duration? after]) {
    _timer?.cancel();
    _timer = Timer(after ?? saveDelay, flush);
  }

  /// Puts everything on disk. False when that failed; the text is kept and tried again.
  bool flush() {
    _timer?.cancel();
    final b = book;
    if (b == null || !unsaved) return true;
    try {
      for (final (item, text) in _pending.values.toList()) {
        b.saveText(item, text);
        _pending.remove(item.id);
      }
      b.save();
      _bookDirty = false;
      if (error?.startsWith(_notSaved) ?? false) error = null;
      notifyListeners();
      return true;
    } on FileSystemException catch (e) {
      _bookDirty = true;
      _schedule(const Duration(seconds: 10));
      report(e);
      error = '$_notSaved $error';
      return false;
    }
  }

  static const _notSaved = 'Not saved yet, trying again every 10 seconds.';

  // Structure ------------------------------------------------------------------------

  void addChapter() {
    final s = Scene(title: 'Scene 1');
    book!.chapters.add(Chapter(scenes: [s]));
    changed();
    open(s);
  }

  void addScene({Chapter? chapter, Scene? after}) {
    final b = book!;
    if (b.chapters.isEmpty) b.chapters.add(Chapter());
    final c = (after == null ? chapter : b.chapterOf(after)) ?? b.chapters.last;
    final s = Scene(title: 'Scene ${c.scenes.length + 1}');
    c.scenes.insert(after == null ? c.scenes.length : c.scenes.indexOf(after) + 1, s);
    changed();
    open(s);
  }

  void addStory(StoryKind kind, String name) {
    final e = StoryEntry(title: name, kind: kind);
    book!.story.add(e);
    final start = switch (kind) {
      StoryKind.character =>
        '**Role:** \n**Looks:** \n**Wants:** \n**Fears:** \n**Secret:** \n**Voice:** \n**History:** ',
      StoryKind.place => '**Looks:** \n**Sounds and smells:** \n**What happens here:** ',
      StoryKind.note => '',
    };
    _pending[e.id] = (e, start);
    changed();
    open(e);
  }

  void rename(Item i, String title) {
    i.title = title;
    changed();
  }

  void renamed(Item i) => book!.renameFile(i);

  void trash(List<Item> items) {
    if (items.contains(listening?.item)) stopListening();
    flush();
    for (final i in items) {
      book!.toTrash(i);
    }
    if (items.contains(current)) current = null;
    changed();
  }

  void trashChapter(Chapter c) {
    trash([...c.scenes]);
    book!.chapters.remove(c);
    changed();
  }

  void deleteForever(List<Item> items) {
    flush();
    try {
      for (final i in items) {
        book!.deleteForever(i);
      }
    } on FileSystemException catch (e) {
      report(e);
    }
    notifyListeners();
  }

  // Search ---------------------------------------------------------------------------

  List<SearchHit> search(RegExp pattern) => [
        for (final i in book!.items)
          for (final m in pattern.allMatches(text(i)))
            if (m.end > m.start) SearchHit(i, m.start, m.end)
      ];

  /// Replaces in the scenes and returns how many places changed.
  int replaceAll(RegExp pattern, String to) {
    var n = 0;
    for (final s in book!.scenes.toList()) {
      final hits = pattern.allMatches(text(s)).length;
      if (hits == 0) continue;
      n += hits;
      replaceText(s, text(s).replaceAll(pattern, to), 'Before replacing');
    }
    return n;
  }

  /// Names from the story notes and the book's own words, which are spelled right.
  Set<String> get knownWords => {
        for (final w in [
          ...book!.dictionary,
          for (final s in book!.story) '${s.title} ${s.aliases}'
        ])
          for (final part in w.toLowerCase().split(RegExp(r"[^\p{L}\p{N}'’]+", unicode: true)))
            if (part.isNotEmpty) part.replaceAll('’', "'"),
      };

  void export(ExportFormat f, void Function(File) done) {
    if (!flush()) return;
    try {
      done(exportBook(book!, f));
    } on Exception catch (e) {
      report(e);
    }
  }

  void setFocus(bool on) {
    focus = on;
    if (on) view = BookView.write;
    Native.fullScreen(on);
    notifyListeners();
  }

  void show(BookView v) {
    if (v != BookView.write && listening != null) stopListening();
    flush();
    view = v;
    notifyListeners();
    if (v == BookView.timeline || v == BookView.check) check();
  }

  // Continuity -----------------------------------------------------------------------

  CheckResult? _result;
  bool checking = false, _checkAgain = false;

  /// Contradictions the writer hasn't accepted, in scenes that are still there.
  List<Finding> get findings {
    final ids = {for (final s in book!.scenes) s.id};
    return [
      for (final f in _result?.findings ?? const <Finding>[])
        if (!book!.accepted.contains(f.key) && f.quotes.every((q) => ids.contains(q.sceneId)))
          f
    ];
  }

  List<Fact> get facts => _result?.facts ?? const [];

  Future<void> check() async {
    if (checking) {
      _checkAgain = true;
      return;
    }
    final b = book;
    if (b == null) return;
    checking = true;
    try {
      final scenes = b.scenes.toList(), story = b.story.toList(), start = b.storyStart;
      final texts = {for (final s in scenes) s.id: text(s)};
      final result = background
          ? await _checkApart(scenes, story, texts, start)
          : checkContinuity(scenes, story, texts, start);
      if (book == b) _result = result;
    } finally {
      checking = false;
    }
    if (book != null) notifyListeners();
    if (_checkAgain) {
      _checkAgain = false;
      await check();
    }
  }

  // Apart from the state, which can't be sent to another isolate.
  static Future<CheckResult> _checkApart(List<Scene> scenes, List<StoryEntry> story,
          Map<String, String> texts, DateTime? start) =>
      Isolate.run(() => checkContinuity(scenes, story, texts, start));

  void accept(Finding f) {
    book!.accepted.add(f.key);
    changed();
  }

  People? _people;
  String _peopleKey = '';
  final _acting = <String, (String, Set<String>)>{};

  /// Who is in a scene, by character id.
  Set<String> peopleIn(Scene s) {
    final key = [
      for (final e in book!.story)
        if (e.kind == StoryKind.character) '${e.id}|${e.title}|${e.aliases}'
    ].join('\n');
    if (_people == null || key != _peopleKey) {
      _people = People(book!.story);
      _peopleKey = key;
      _acting.clear();
    }
    final t = text(s);
    if (_acting[s.id]?.$1 != t) {
      _acting[s.id] = (t, _people!.acting(s.id, t).keys.toSet());
    }
    return {..._acting[s.id]!.$2, ?_people!.id(s.pov.trim()), ...s.present}
      ..removeAll(s.absent);
  }

  void setPresent(Scene s, String id, bool on) {
    s.present.remove(id);
    s.absent.remove(id);
    if (peopleIn(s).contains(id) != on) (on ? s.present : s.absent).add(id);
    changed();
  }

  // Listening ------------------------------------------------------------------------

  Listening? listening;
  int _utterance = 0;

  /// Where the voice's text starts in the scene.
  int _spokenFrom = 0;

  /// Reads [i] aloud from the sentence at [from].
  void listen(Item i, {int from = 0}) {
    if (dictating != null) return;
    flush();
    final t = text(i);
    final sentences = [
      for (final r in splitSentences(t))
        if (countWords(t.substring(r.$1, r.$2)) > 0) r
    ];
    if (sentences.isEmpty) return;
    var at = sentences.indexWhere((r) => r.$2 > from);
    if (at < 0) at = 0;
    listening = Listening(i, sentences, at);
    _speak();
  }

  Future<void> _speak() async {
    final l = listening!;
    l.paused = false;
    _spokenFrom = l.sentence.$1;
    notifyListeners();
    try {
      await Native.speak(++_utterance, text(l.item).substring(_spokenFrom).replaceAll('*', ' '),
          settings.voice, settings.rate);
    } on PlatformException catch (e) {
      listening = null;
      report(e.message ?? '$e');
    }
  }

  void _spoken(int id, int position) {
    final l = listening;
    if (l == null || id != _utterance) return;
    final at = _spokenFrom + position;
    final i = l.sentences.lastIndexWhere((r) => r.$1 <= at);
    if (i < 0 || i == l.index) return;
    l.index = i;
    notifyListeners();
  }

  /// Goes on with the next scene of the chapter.
  void _finished(int id) {
    final l = listening;
    if (l == null || id != _utterance) return;
    if (l.item case final Scene s) {
      final rest = book!.chapterOf(s)!.scenes.skipWhile((o) => o != s).skip(1);
      final next = rest.where((o) => countWords(text(o)) > 0).firstOrNull;
      if (next != null) {
        listening = null;
        open(next);
        listen(next);
        return;
      }
    }
    stopListening();
  }

  void pauseListening() {
    listening!.paused = true;
    Native.pause();
    notifyListeners();
  }

  void resumeListening() {
    listening!.paused = false;
    Native.resume();
    notifyListeners();
  }

  void skip(int by) {
    final l = listening!;
    l.index = (l.index + by).clamp(0, l.sentences.length - 1);
    _speak();
  }

  void changeVoice(void Function(Settings) change) {
    changeSettings(change);
    if (listening != null) _speak();
  }

  void stopListening() {
    listening = null;
    _utterance++;
    Native.stopSpeaking();
    notifyListeners();
  }

  void markSpoken() {
    final l = listening!;
    if (l.item case final Scene s) mark(s, l.sentence);
  }

  // Dictation ------------------------------------------------------------------------

  Dictating? dictating;
  SpeechCutter? _cutter;
  Future<void> _writing = Future.value();

  Directory get _recordings =>
      Directory(p.join(_settingsFile.parent.path, 'Recordings'));

  Future<void> dictate(Item i, int at) async {
    if (dictating != null) return;
    if (listening != null) stopListening();
    dictating = Dictating(i, at);
    _cutter = SpeechCutter();
    notifyListeners();
    try {
      await Native.startMicrophone();
    } on PlatformException catch (e) {
      dictating = null;
      _cutter = null;
      report(e.message ?? '$e');
    }
  }

  void _heard(Uint8List sound) {
    final d = dictating, cutter = _cutter;
    if (d == null || cutter == null) return;
    final piece = cutter.add(Uint8List.fromList(sound).buffer.asInt16List());
    d.level.value = cutter.level;
    if (piece != null) _writeDown(d, piece);
  }

  Future<void> stopDictating() async {
    final d = dictating;
    if (d == null || !d.recording) return;
    d.recording = false;
    notifyListeners();
    await Native.stopMicrophone(); // what it still had comes in first
    final cutter = _cutter!;
    _cutter = null;
    final last = cutter.finish();
    if (last != null) _writeDown(d, last);
    if (!cutter.heard) {
      report('The microphone gave no sound. Check that it is on, and Windows Settings > '
          'Privacy & security > Microphone.');
    }
    _dictated(d);
  }

  /// Stops dictation before something closes. True when there is speech left to write.
  bool finishDictating() {
    if (dictating == null) return false;
    stopDictating();
    report('Talestow is still writing down what you said. Close again in a moment.');
    return true;
  }

  void _writeDown(Dictating d, Int16List piece) {
    d.waiting++;
    notifyListeners();
    _writing = _writing.then((_) async {
      final wav = File(p.join(_recordings.path,
          '${DateTime.now().toIso8601String().replaceAll(':', '.')}.wav'));
      try {
        _recordings.createSync(recursive: true);
        wav.writeAsBytesSync(wavFile(piece));
        final said = await transcriber.transcribe(wav, settings.dictation, hint: _hint(d));
        if (book == null) return;
        _insert(d, said);
        wav.deleteSync();
      } on Exception catch (e) {
        report('$e\nWhat you said is kept in ${wav.path}');
      } finally {
        d.waiting--;
        _dictated(d);
      }
    });
  }

  void _dictated(Dictating d) {
    if (!d.recording && d.waiting == 0 && dictating == d) dictating = null;
    if (book != null) notifyListeners();
  }

  /// Names in the story, so they are spelled right, and the words just before.
  String _hint(Dictating d) {
    final t = text(d.item).substring(0, min(d.at, text(d.item).length));
    final names = book!.story
        .where((e) => e.kind != StoryKind.note && e.title.trim().isNotEmpty)
        .take(25)
        .map((e) => e.title.trim())
        .join(', ');
    final before = t.substring(max(0, t.length - 200)).replaceAll(RegExp(r'[\s*]+'), ' ');
    return [if (names.isNotEmpty) '$names.', before.trim()].join(' ').trim();
  }

  void _insert(Dictating d, String said) {
    if (said.isEmpty) return;
    final t = text(d.item), at = min(d.at, t.length);
    final before = t.substring(0, at), after = t.substring(at);
    final gap = before.isNotEmpty &&
            !RegExp(r'[\s“‘(—]$').hasMatch(before) &&
            !RegExp(r'^[\n”’.,;:!?]').hasMatch(said)
        ? ' '
        : '';
    var s = '$gap${settings.smartTyping ? curl(said, before: '$before$gap') : said}';
    if (after.isNotEmpty && !RegExp(r'^[\s”’.,;:!?]').hasMatch(after)) s = '$s ';
    d.at = at + s.length;
    edited(d.item, '$before$s$after');
    notifyListeners(); // the editor takes it over
  }

  /// Marks a place to come back to.
  void mark(Scene s, (int, int) at) {
    final quote = text(s).substring(at.$1, at.$2);
    if (quote.trim().isEmpty || s.marks.any((m) => m.start == at.$1 && m.quote == quote)) {
      return;
    }
    s.marks.add(Mark(at.$1, quote));
    details = true;
    changed();
  }

  void set(void Function() change) {
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    research.dispose();
    super.dispose();
  }
}

void showInExplorer(String path) => Process.start('explorer.exe', ['/select,', path]);
