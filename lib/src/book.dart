import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'pin.dart';
import 'text.dart';

export 'pin.dart';

enum SceneStatus {
  idea('Idea'),
  draft('Draft'),
  revised('Revised'),
  done('Done');

  const SceneStatus(this.label);
  final String label;
}

enum StoryKind {
  character('Character', 'Characters'),
  place('Place', 'Places'),
  note('Note', 'Notes');

  const StoryKind(this.label, this.many);
  final String label, many;
}

T _byName<T extends Enum>(List<T> all, Object? name, T other) =>
    all.firstWhere((v) => v.name == name, orElse: () => other);

String _str(Object? v) => v is String ? v : '';
int _int(Object? v) => v is num ? v.toInt() : 0;
int? _maybeInt(Object? v) => v is num ? v.toInt() : null;
Set<String> _strings(Object? v) => v is List ? v.whereType<String>().toSet() : {};
List<Map<String, dynamic>> _maps(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : [];

final _random = Random();
String newId() => List.generate(
    8, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[_random.nextInt(36)]).join();

/// Anything whose text is a file of its own: a scene or a story entry.
abstract class Item {
  Item(this.id, this.title);
  final String id;
  String title;
  final pins = <Pin>[];
  String get folder;
  Map<String, dynamic> toJson();
}

/// A sentence to come back to, with a note. It is found again by its words.
class Mark {
  Mark(this.start, this.quote, {this.note = ''});
  int start;
  final String quote;
  String note;

  factory Mark.fromJson(Map<String, dynamic> j) =>
      Mark(_int(j['start']), _str(j['quote']), note: _str(j['note']));
  Map<String, dynamic> toJson() => {'start': start, 'quote': quote, 'note': note};
}

class Scene extends Item {
  Scene({String? id, String title = ''}) : super(id ?? newId(), title);
  String synopsis = '', notes = '', pov = '', place = '';
  SceneStatus status = SceneStatus.draft;

  /// Story time: the day, the minute of the day it starts, and how many minutes it lasts.
  int? day, minute, length;

  /// Characters the writer put in the scene or took out of it, by id.
  final present = <String>{}, absent = <String>{};
  final marks = <Mark>[];

  @override
  String get folder => 'Manuscript';

  factory Scene.fromJson(Map<String, dynamic> j) =>
      Scene(id: _str(j['id']), title: _str(j['title']))
        ..synopsis = _str(j['synopsis'])
        ..notes = _str(j['notes'])
        ..pov = _str(j['pov'])
        ..place = _str(j['place'])
        ..status = _byName(SceneStatus.values, j['status'], SceneStatus.draft)
        ..day = _maybeInt(j['day'])
        ..minute = _maybeInt(j['minute'])
        ..length = _maybeInt(j['length'])
        ..present.addAll(_strings(j['present']))
        ..absent.addAll(_strings(j['absent']))
        ..marks.addAll(_maps(j['marks']).map(Mark.fromJson))
        ..pins.addAll(_maps(j['pins']).map(Pin.fromJson));

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'synopsis': synopsis,
        'notes': notes,
        'pov': pov,
        'place': place,
        'status': status.name,
        'day': ?day,
        'minute': ?minute,
        'length': ?length,
        if (present.isNotEmpty) 'present': present.toList(),
        if (absent.isNotEmpty) 'absent': absent.toList(),
        if (marks.isNotEmpty) 'marks': [for (final m in marks) m.toJson()],
        if (pins.isNotEmpty) 'pins': [for (final n in pins) n.toJson()],
      };
}

class Chapter {
  Chapter({String? id, this.title = '', List<Scene>? scenes})
      : id = id ?? newId(),
        scenes = scenes ?? [];
  final String id;
  String title;
  final List<Scene> scenes;

  factory Chapter.fromJson(Map<String, dynamic> j) => Chapter(
      id: _str(j['id']),
      title: _str(j['title']),
      scenes: _maps(j['scenes']).map(Scene.fromJson).toList());

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'scenes': [for (final s in scenes) s.toJson()],
      };
}

class StoryEntry extends Item {
  StoryEntry({String? id, String title = '', this.kind = StoryKind.note})
      : super(id ?? newId(), title);
  final StoryKind kind;

  /// Characters: other names (with commas between), he, she or they, and the days of
  /// birth and death in story time.
  String aliases = '', pronoun = '';
  int? born, died;

  /// Places: minutes to other places, by id.
  final travel = <String, int>{};

  @override
  String get folder => 'Story';

  factory StoryEntry.fromJson(Map<String, dynamic> j) => StoryEntry(
      id: _str(j['id']),
      title: _str(j['title']),
      kind: _byName(StoryKind.values, j['kind'], StoryKind.note))
    ..aliases = _str(j['aliases'])
    ..pronoun = _str(j['pronoun'])
    ..born = _maybeInt(j['born'])
    ..died = _maybeInt(j['died'])
    ..travel.addAll({
      if (j['travel'] case final Map<String, dynamic> t)
        for (final e in t.entries) e.key: _int(e.value)
    })
    ..pins.addAll(_maps(j['pins']).map(Pin.fromJson));

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'kind': kind.name,
        if (aliases.isNotEmpty) 'aliases': aliases,
        if (pronoun.isNotEmpty) 'pronoun': pronoun,
        'born': ?born,
        'died': ?died,
        if (travel.isNotEmpty) 'travel': travel,
        if (pins.isNotEmpty) 'pins': [for (final n in pins) n.toJson()],
      };
}

class Version {
  Version(this.file, this.when, this.label);
  final File file;
  final DateTime when;

  /// Empty for the versions Talestow keeps by itself.
  final String label;
  String read() => fromDisk(readTextFile(file));
}

/// Reads UTF-8, or Windows-1252-like text from older programs.
String readTextFile(File f) {
  final bytes = f.readAsBytesSync();
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Writes to a temporary file first, so a crash or a full disk never leaves half a file.
void writeAtomic(File f, List<int> bytes) {
  f.parent.createSync(recursive: true);
  final tmp = File('${f.path}.tmp');
  tmp.writeAsBytesSync(bytes, flush: true);
  tmp.renameSync(f.path);
}

String safeName(String title) {
  var s = title
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f\[\]]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (s.length > 60) s = s.substring(0, 60);
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)$', caseSensitive: false).hasMatch(s)) {
    s = '$s book';
  }
  return s;
}

String _two(int n) => n.toString().padLeft(2, '0');
String dayKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

final _idInName = RegExp(r'\[([a-z0-9]{8})\]\.md$');

/// One book: a folder with book.json (the order and the details) and a Markdown file for
/// each scene and story entry.
class Book {
  Book._(this.dir);

  final Directory dir;
  String title = '', author = '', lastScene = '';
  int target = 80000, dailyGoal = 500;
  final chapters = <Chapter>[];
  final story = <StoryEntry>[];
  final trash = <Item>[];

  /// Words added per day, by [dayKey].
  final days = <String, int>{};

  /// The date of Day 1, for stories that have dates.
  DateTime? storyStart;

  /// Contradictions the writer means to have, by their key.
  final accepted = <String>{};

  /// Words the spelling check should accept in this book.
  final dictionary = <String>{};

  /// Text of every item, as shown in the editor.
  final _texts = <String, String>{};
  final _files = <String, File>{};

  /// Items whose file is there but couldn't be read. They must not be written over.
  final unreadable = <String>{};

  File get _json => File(p.join(dir.path, 'book.json'));
  File get _jsonBackup => File(p.join(dir.path, 'book.json.bak'));

  Iterable<Scene> get scenes => chapters.expand((c) => c.scenes);
  Iterable<Item> get items => [...scenes, ...story];
  String text(String id) => _texts[id] ?? '';
  int words(String id) => _words[id] ??= countWords(text(id));
  final _words = <String, int>{};
  int get totalWords => scenes.fold(0, (n, s) => n + words(s.id));
  int today([DateTime? now]) => days[dayKey(now ?? DateTime.now())] ?? 0;

  /// Days in a row with words written, counting today only once something is written.
  int streak([DateTime? now]) {
    final d = now ?? DateTime.now();
    var i = (days[dayKey(d)] ?? 0) > 0 ? 0 : 1;
    final skipped = i;
    while ((days[dayKey(DateTime(d.year, d.month, d.day - i))] ?? 0) > 0) {
      i++;
    }
    return i - skipped;
  }

  static Book create(Directory library, String title, {String author = ''}) {
    final base = safeName(title).isEmpty ? 'Untitled' : safeName(title);
    var dir = Directory(p.join(library.path, base));
    for (var n = 2; dir.existsSync(); n++) {
      dir = Directory(p.join(library.path, '$base $n'));
    }
    dir.createSync(recursive: true);
    final b = Book._(dir)
      ..title = title.trim().isEmpty ? 'Untitled' : title.trim()
      ..author = author;
    b.save();
    return b;
  }

  static Map<String, dynamic>? _readJson(File f) {
    try {
      final j = jsonDecode(utf8.decode(f.readAsBytesSync()));
      return j is Map<String, dynamic> ? j : null;
    } on Exception {
      return null;
    }
  }

  static bool isBook(Directory d) =>
      File(p.join(d.path, 'book.json')).existsSync() ||
      File(p.join(d.path, 'book.json.bak')).existsSync();

  static Book open(Directory dir) {
    final b = Book._(dir);
    final main = _readJson(b._json);
    final j = main ?? _readJson(b._jsonBackup) ?? <String, dynamic>{};
    // Keep a damaged book.json instead of writing over it.
    if (main == null && b._json.existsSync()) {
      b._json.copySync(p.join(dir.path, 'book.json.damaged'));
    }
    b
      ..title = _str(j['title']).isEmpty ? p.basename(dir.path) : _str(j['title'])
      ..author = _str(j['author'])
      ..lastScene = _str(j['lastScene'])
      ..target = j['target'] == null ? 80000 : _int(j['target'])
      ..dailyGoal = j['dailyGoal'] == null ? 500 : _int(j['dailyGoal']);
    b.chapters.addAll(_maps(j['chapters']).map(Chapter.fromJson));
    b.story.addAll(_maps(j['story']).map(StoryEntry.fromJson));
    b.trash.addAll(_maps(j['trash']).map((t) =>
        t.containsKey('kind') ? StoryEntry.fromJson(t) : Scene.fromJson(t)));
    if (j['days'] case final Map<String, dynamic> d) {
      d.forEach((k, v) => b.days[k] = _int(v));
    }
    if (j['dictionary'] case final List<dynamic> d) {
      b.dictionary.addAll(d.whereType<String>());
    }
    b.storyStart = DateTime.tryParse(_str(j['storyStart']));
    b.accepted.addAll(_strings(j['accepted']));
    b._loadFiles();
    if (main != null) b._json.copySync(b._jsonBackup.path);
    return b;
  }

  void _loadFiles() {
    final known = {for (final i in [...items, ...trash]) i.id};
    final found = <Scene>[];
    for (final folder in ['Manuscript', 'Story']) {
      final d = Directory(p.join(dir.path, folder));
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        final name = p.basename(f.path);
        final id = _idInName.firstMatch(name)?[1];
        if (id == null) continue;
        _files[id] = f;
        try {
          _texts[id] = fromDisk(readTextFile(f));
        } on FileSystemException {
          unreadable.add(id);
        }
        if (known.contains(id)) continue;
        // A file that book.json doesn't mention (it was damaged or restored): show it.
        final title = name.substring(0, name.lastIndexOf('[')).trim();
        folder == 'Story'
            ? story.add(StoryEntry(id: id, title: title))
            : found.add(Scene(id: id, title: title));
      }
    }
    if (found.isNotEmpty) chapters.add(Chapter(title: 'Found scenes', scenes: found));
  }

  void save() {
    writeAtomic(
        _json,
        utf8.encode(const JsonEncoder.withIndent(' ').convert({
          'app': 'Talestow',
          'format': 1,
          'title': title,
          'author': author,
          'lastScene': lastScene,
          'target': target,
          'dailyGoal': dailyGoal,
          'words': totalWords,
          'chapters': [for (final c in chapters) c.toJson()],
          'story': [for (final s in story) s.toJson()],
          'trash': [for (final t in trash) t.toJson()],
          'days': days,
          'dictionary': dictionary.toList()..sort(),
          'storyStart': ?storyStart?.toIso8601String(),
          if (accepted.isNotEmpty) 'accepted': accepted.toList(),
        })));
  }

  File _fileFor(Item i) {
    final name = safeName(i.title);
    return File(p.join(
        dir.path, i.folder, '${name.isEmpty ? 'Untitled' : name} [${i.id}].md'));
  }

  /// Saves an item's text. [counts] adds the change to today's words.
  void saveText(Item item, String text, {bool counts = true}) {
    if (unreadable.contains(item.id)) {
      throw FileSystemException('This file could not be read, so it is not written over',
          _files[item.id]?.path);
    }
    final file = _files[item.id] ?? _fileFor(item);
    final before = _texts[item.id] ?? '';
    final was = words(item.id);
    if (file.existsSync()) {
      // Another program (or a sync tool) changed the file since: keep that as a version.
      final onDisk = fromDisk(readTextFile(file));
      if (onDisk != before && onDisk != text) {
        addVersion(item.id, onDisk, label: 'Changed outside Talestow');
      }
    }
    writeAtomic(file, utf8.encode(toDisk(text)));
    _files[item.id] = file;
    _texts[item.id] = text;
    _words[item.id] = countWords(text);
    if (counts && item is Scene) {
      final k = dayKey(DateTime.now());
      days[k] = (days[k] ?? 0) + words(item.id) - was;
    }
  }

  /// Gives the item's file its new title. The id in the name keeps it findable either way.
  void renameFile(Item item) {
    final file = _files[item.id];
    final wanted = _fileFor(item);
    if (file == null || file.path == wanted.path) return;
    try {
      _files[item.id] = file.renameSync(wanted.path);
    } on FileSystemException {
      // In use by another program; the old name works too.
    }
  }

  // Versions -------------------------------------------------------------------------

  Directory _versionsDir(String id) => Directory(p.join(dir.path, 'Versions', id));

  static final _versionName = RegExp(
      r'^(\d{4})-(\d\d)-(\d\d) (\d\d)\.(\d\d)\.(\d\d)\.(\d{3})(?: (.*))?\.md$');

  List<Version> versions(String id) {
    final d = _versionsDir(id);
    if (!d.existsSync()) return [];
    final out = <Version>[];
    for (final f in d.listSync().whereType<File>()) {
      final m = _versionName.firstMatch(p.basename(f.path));
      if (m == null) continue;
      int n(int i) => int.parse(m[i]!);
      out.add(Version(f, DateTime(n(1), n(2), n(3), n(4), n(5), n(6), n(7)), m[8] ?? ''));
    }
    return out..sort((a, b) => b.when.compareTo(a.when));
  }

  /// Keeps [text] as a version, unless it's the same as the newest one.
  void addVersion(String id, String text, {String label = '', DateTime? now}) {
    if (text.trim().isEmpty) return;
    final all = versions(id);
    if (label.isEmpty && all.isNotEmpty && all.first.read() == text) return;
    var t = now ?? DateTime.now();
    File file() => File(p.join(
        _versionsDir(id).path,
        '${dayKey(t)} ${_two(t.hour)}.${_two(t.minute)}.${_two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}'
        '${label.isEmpty ? '' : ' ${safeName(label)}'}.md'));
    while (file().existsSync()) {
      t = t.add(const Duration(milliseconds: 1));
    }
    writeAtomic(file(), utf8.encode(toDisk(text)));
    // Named versions stay; of the automatic ones the newest 60 do.
    for (final old in all.where((v) => v.label.isEmpty).skip(59)) {
      old.file.deleteSync();
    }
  }

  // Structure ------------------------------------------------------------------------

  Chapter? chapterOf(Scene s) {
    for (final c in chapters) {
      if (c.scenes.contains(s)) return c;
    }
    return null;
  }

  String chapterTitle(Chapter c) =>
      c.title.isEmpty ? 'Chapter ${chapters.indexOf(c) + 1}' : c.title;

  /// Chapters and their scenes in one list, as the sidebar shows them.
  List<Object> get rows => [
        for (final c in chapters) ...[c, ...c.scenes]
      ];

  /// Moves a sidebar row so it ends up at [to] in the list without it. A chapter takes its
  /// scenes along and lands between chapters.
  void moveRow(int from, int to) {
    final row = rows[from];
    if (row is Scene) {
      chapterOf(row)!.scenes.remove(row);
      final rest = rows;
      if (to <= 0) {
        chapters.first.scenes.insert(0, row);
        return;
      }
      final above = rest[min(to, rest.length) - 1];
      if (above is Chapter) {
        above.scenes.insert(0, row);
      } else {
        final c = chapterOf(above as Scene)!;
        c.scenes.insert(c.scenes.indexOf(above) + 1, row);
      }
    } else if (row is Chapter) {
      final above = (rows..removeAt(from)).take(to);
      chapters.remove(row);
      chapters.insert(
          above.whereType<Chapter>().where((c) => c != row).length, row);
    }
  }

  void toTrash(Item i) {
    for (final c in chapters) {
      c.scenes.remove(i);
    }
    story.remove(i);
    trash.insert(0, i);
  }

  void restore(Item i) {
    trash.remove(i);
    if (i is StoryEntry) {
      story.add(i);
    } else if (i is Scene) {
      if (chapters.isEmpty) chapters.add(Chapter());
      chapters.last.scenes.add(i);
    }
  }

  void deleteForever(Item i) {
    trash.remove(i);
    save();
    final f = _files.remove(i.id);
    if (f != null && f.existsSync()) f.deleteSync();
    final v = _versionsDir(i.id);
    if (v.existsSync()) v.deleteSync(recursive: true);
    _texts.remove(i.id);
    _words.remove(i.id);
  }
}

class BookInfo {
  BookInfo(this.dir, this.title, this.author, this.words, this.target, this.changed);
  final Directory dir;
  final String title, author;
  final int words, target;
  final DateTime changed;
}

/// The books in [root], last changed first.
List<BookInfo> listBooks(Directory root) {
  if (!root.existsSync()) return [];
  final out = <BookInfo>[];
  for (final d in root.listSync().whereType<Directory>()) {
    if (!Book.isBook(d)) continue;
    final f = File(p.join(d.path, 'book.json'));
    final j = Book._readJson(f) ?? {};
    out.add(BookInfo(
        d,
        _str(j['title']).isEmpty ? p.basename(d.path) : _str(j['title']),
        _str(j['author']),
        _int(j['words']),
        _int(j['target']),
        f.existsSync() ? f.lastModifiedSync() : DateTime(2000)));
  }
  return out..sort((a, b) => b.changed.compareTo(a.changed));
}
