/// Finds contradictions in a book by exact rules: what the text says about people, and
/// where the timeline puts them. It reads English. Every finding names its sentences.
library;

import 'dart:math';

import 'book.dart';
import 'story_time.dart';
import 'text.dart';

class Quote {
  const Quote(this.sceneId, [this.start = 0, this.end = 0]);
  final String sceneId;
  final int start, end;
}

class Finding {
  Finding(this.key, this.title, this.detail, this.quotes);

  /// Stays the same while the contradiction does, so it can be accepted for good.
  final String key;
  final String title, detail;
  final List<Quote> quotes;
}

/// Something the text says about a character: eyes, hair or age.
class Fact {
  Fact(this.who, this.topic, this.value, this.quote, [this.colours = const {}]);
  final String who, topic, value;
  final Quote quote;
  final Set<String> colours;
}

class CheckResult {
  CheckResult(this.findings, this.facts);
  final List<Finding> findings;
  final List<Fact> facts;
}

/// What each colour word can mean. Two words contradict when they share nothing.
const _colours = {
  'blue': {'blue'}, 'azure': {'blue'}, 'sapphire': {'blue'}, //
  'green': {'green'}, 'emerald': {'green'}, 'hazel': {'brown', 'green'},
  'brown': {'brown'}, 'chestnut': {'brown', 'red'}, 'amber': {'brown', 'yellow'},
  'black': {'black'}, 'raven': {'black'}, 'dark': {'black', 'brown'},
  'grey': {'grey'}, 'gray': {'grey'}, 'silver': {'grey', 'white'}, 'white': {'white'},
  'violet': {'violet'}, 'purple': {'violet'},
  'red': {'red'}, 'ginger': {'red'}, 'copper': {'red'}, 'auburn': {'red', 'brown'},
  'blonde': {'blonde'}, 'blond': {'blonde'}, 'golden': {'blonde', 'yellow'},
  'yellow': {'blonde', 'yellow'}, 'fair': {'blonde'}, 'sandy': {'blonde', 'brown'},
};
const _looks = [
  'and', 'very', 'so', 'pale', 'light', 'deep', 'bright', 'clear', 'cold', 'cool', //
  'warm', 'soft', 'hard', 'sharp', 'kind', 'gentle', 'tired', 'sad', 'large', 'big',
  'small', 'wide', 'narrow', 'round', 'beautiful', 'lovely', 'pretty', 'piercing',
  'startling', 'steady', 'long', 'short', 'thick', 'thin', 'fine', 'curly', 'wavy',
  'straight', 'wild', 'messy', 'tangled', 'wet', 'dry', 'loose', 'shaggy', 'cropped',
  'glossy', 'shiny', 'old', 'young', 'same', 'usual', 'almost', 'quite', 'rather',
];
const _irregular = [
  'said', 'told', 'ran', 'sat', 'stood', 'shook', 'took', 'went', 'came', 'got', //
  'rose', 'fell', 'held', 'let', 'put', 'set', 'made', 'gave', 'drew', 'threw', 'left',
  'found', 'saw', 'heard', 'felt', 'knew', 'thought', 'spoke', 'began', 'bent', 'caught',
  'woke', 'ate', 'drank', 'slept', 'swore', 'sang', 'swung', 'leapt', 'crept', 'drove',
  'rode', 'wrote', 'read', 'bit', 'hit', 'lit', 'hid', 'met', 'says', 'asks', 'nods',
  'smiles', 'walks', 'looks', 'turns', 'stands', 'sits', 'takes', 'shakes', 'goes',
];
const _speech =
    'said|asked|replied|answered|whispered|shouted|muttered|called|murmured|cried|snapped';

const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', //
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen',
  'eighteen', 'nineteen'
];
const _tens = [
  'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety' //
];

int? readNumber(String s) {
  final n = int.tryParse(s);
  if (n != null) return n;
  final parts = s.toLowerCase().split(RegExp(r'[- ]'));
  final one = _ones.indexOf(parts.last), ten = _tens.indexOf(parts.first);
  if (parts.length == 1) return one >= 0 ? one : (ten >= 0 ? ten * 10 + 20 : null);
  return ten >= 0 && one > 0 && one < 10 ? ten * 10 + 20 + one : null;
}

const _titles = {
  'the', 'mr', 'mrs', 'ms', 'miss', 'dr', 'sir', 'dame', 'lady', 'lord', 'old', 'young', //
  'little', 'big', 'aunt', 'uncle', 'king', 'queen', 'prince', 'princess', 'captain',
  'father', 'mother', 'brother', 'sister', 'saint', 'st', 'doctor', 'professor',
};

/// What a character is called: the full name, the other names given, and the first name
/// when nobody else has it.
Map<String, List<String>> characterNames(Iterable<StoryEntry> story) {
  final people = [
    for (final e in story)
      if (e.kind == StoryKind.character && e.title.trim().isNotEmpty) e
  ];
  String first(StoryEntry e) => e.title.trim().split(RegExp(r'\s+')).first;
  final names = {
    for (final e in people)
      e.id: {
        e.title.trim(),
        for (final a in e.aliases.split(','))
          if (a.trim().isNotEmpty) a.trim(),
        if (first(e).length > 1 &&
            !_titles.contains(first(e).toLowerCase().replaceAll('.', '')))
          first(e),
      }
  };
  final count = <String, int>{};
  for (final n in names.values.expand((n) => n)) {
    count[n] = (count[n] ?? 0) + 1;
  }
  return {
    for (final e in names.entries)
      e.key: [
        for (final n in e.value)
          if (count[n] == 1) n
      ]
  };
}

String _any(Iterable<String> words) =>
    (words.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map((w) => RegExp.escape(w).replaceAll(RegExp("['’]"), "['’]"))
        .join('|');

/// Whether [offset] is inside “speech”.
bool inSpeech(String text, int offset) {
  final line = text.substring(
      offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1, offset);
  if (line.contains('“') || line.contains('”')) {
    return line.lastIndexOf('“') > line.lastIndexOf('”');
  }
  return '"'.allMatches(line).length.isOdd;
}

/// Who does something in a text, by character id. Only being talked about doesn't count.
class People {
  People(Iterable<StoryEntry> story) {
    characterNames(story).forEach((id, names) {
      for (final n in names) {
        ids[n.replaceAll('’', "'")] = id;
      }
    });
    if (ids.isEmpty) return;
    name = '(?<![\\p{L}\\p{N}])(${_any(ids.keys)})(?![\\p{L}\\p{N}])';
    _acts = RegExp(
        '$name,? (?:\\p{Ll}+ly )?(?!died|killed|named|called|buried)(?:\\p{Ll}+ed|${_irregular.join('|')})(?!\\p{L})'
        '|(?:$_speech) $name',
        unicode: true);
    anyone = RegExp(name, unicode: true);
  }

  final ids = <String, String>{};
  late final String name;
  late final RegExp _acts, anyone;

  String? id(String? name) => name == null ? null : ids[name.replaceAll('’', "'")];

  /// The first place each person does something.
  Map<String, Quote> acting(String sceneId, String text) {
    final out = <String, Quote>{};
    if (ids.isEmpty) return out;
    for (final m in _acts.allMatches(text)) {
      final who = id(m[1] ?? m[2])!;
      if (out.containsKey(who) || inSpeech(text, m.start)) continue;
      out[who] = Quote(sceneId, m.start, m.end);
    }
    return out;
  }

  /// Who is in the scene: acting, telling it, or put there by the writer.
  Set<String> inScene(Scene s, String text) => {
        ...acting(s.id, text).keys,
        ?id(s.pov.trim()),
        ...s.present,
      }..removeAll(s.absent);
}

/// Scenes in story order. Undated ones are left out.
List<Scene> inStoryOrder(Iterable<Scene> scenes) {
  final all = scenes.toList();
  final place = {for (final (i, s) in all.indexed) s.id: i};
  return all.where((s) => s.day != null).toList()
    ..sort((a, b) {
      final d = a.day!.compareTo(b.day!);
      if (d != 0) return d;
      if (a.minute != null && b.minute != null && a.minute != b.minute) {
        return a.minute!.compareTo(b.minute!);
      }
      return place[a.id]!.compareTo(place[b.id]!);
    });
}

class _Checker {
  _Checker(this.scenes, this.story, this.texts, this.start)
      : people = People(story),
        entries = {for (final e in story) e.id: e},
        order = {for (final (i, s) in scenes.indexed) s.id: i};

  final List<Scene> scenes;
  final List<StoryEntry> story;
  final Map<String, String> texts;
  final DateTime? start;
  final People people;
  final Map<String, StoryEntry> entries;
  final Map<String, int> order;
  final facts = <Fact>[];
  final findings = <Finding>[];

  String text(Scene s) => texts[s.id] ?? '';
  String title(Scene s) => s.title.isEmpty ? 'Untitled' : s.title;
  String name(String id) => entries[id]!.title.trim();

  CheckResult run() {
    if (people.ids.isNotEmpty) {
      for (final s in scenes) {
        _readFacts(s);
      }
      _colourConflicts();
      _ages();
      _deaths();
      _whereabouts();
    }
    _spellings();
    _weekdays();
    return CheckResult(findings, facts);
  }

  // What the text says ---------------------------------------------------------------

  late final _word = '(?:${_any([..._colours.keys, ..._looks])})';
  late final _owner = '(?:${people.name}[\'’]s?|(?<!\\p{L})([Hh]is|[Hh]er|[Tt]heir|[Mm]y))';
  late final _subject = '(?:${people.name}|(?<!\\p{L})([Hh]e|[Ss]he|[Tt]hey|I))';

  /// name, pronoun, words, eyes or hair
  late final _described = RegExp(
      '$_owner((?:[ ,-]+$_word){1,5}) (eyes|hair)(?!\\p{L})'
      '|$_subject,? (?:had|has|have|with)(?: a| the| his| her| their)?((?:[ ,-]+$_word){1,5}) (eyes|hair)(?!\\p{L})',
      unicode: true);
  late final _is = RegExp(
      '$_owner (?:$_word )*(eyes|hair) (?:was|were|are|is)((?:[ ,-]+$_word){1,4})(?!\\p{L})',
      unicode: true);
  late final _compound = RegExp(
      '((?:${_any(_colours.keys)}))-(eyed|haired) ${people.name}',
      unicode: true);

  static const _number =
      r'\d{1,2}|(?:twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)(?:-(?:one|two|three|four|five|six|seven|eight|nine))?|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen';
  late final _age = RegExp(
      '${people.name} (?:was|is|turned|had turned|had just turned) ($_number)(?= years old|[.,;!?])'
      '|($_number)-year-old ${people.name}'
      '|${people.name}, ($_number),',
      unicode: true);

  void _readFacts(Scene s) {
    final t = text(s);
    final sentences = splitSentences(t);

    /// The one person a pronoun can mean: in this sentence before it, or in the last one.
    String? meant(String pronoun, int at) {
      final p = pronoun.toLowerCase();
      if (inSpeech(t, at)) return null;
      if (p == 'my' || p == 'i') return people.id(s.pov.trim());
      final called = switch (p) { 'he' || 'his' => 'he', 'she' || 'her' => 'she', _ => 'they' };
      Set<String> named(int from, int to) => {
            for (final m in people.anyone.allMatches(t.substring(from, to)))
              if (entries[people.id(m[1])]!.pronoun == called) people.id(m[1])!
          };
      final i = sentences.lastIndexWhere((r) => r.$1 <= at);
      if (i < 0) return null;
      var found = named(sentences[i].$1, at);
      if (found.isEmpty && i > 0) found = named(sentences[i - 1].$1, sentences[i - 1].$2);
      return found.length == 1 ? found.single : null;
    }

    void colour(String? who, String words, String topic, Match m) {
      if (who == null) return;
      final said = [
        for (final w in words.toLowerCase().split(RegExp('[^a-z]+')))
          if (_colours.containsKey(w)) w
      ];
      // "dark brown" is brown.
      if (said.length > 1) said.remove('dark');
      // Red eyes are from crying, not a colour of eyes.
      if (topic == 'eyes') said.removeWhere(const {'red', 'white', 'fair'}.contains);
      if (said.isEmpty) return;
      facts.add(Fact(who, topic, said.join(' and '), Quote(s.id, m.start, m.end),
          {for (final w in said) ..._colours[w]!}));
    }

    for (final m in _described.allMatches(t)) {
      final first = m[3] != null;
      final byName = first ? m[1] : m[5], byPronoun = first ? m[2] : m[6];
      colour(byName != null ? people.id(byName) : meant(byPronoun!, m.start),
          (first ? m[3] : m[7])!, (first ? m[4] : m[8])!, m);
    }
    for (final m in _is.allMatches(t)) {
      // "white with snow" is not a hair colour.
      if (t.startsWith(RegExp(',? (?:with|from) '), m.end)) continue;
      colour(m[1] != null ? people.id(m[1]) : meant(m[2]!, m.start), m[4]!, m[3]!, m);
    }
    for (final m in _compound.allMatches(t)) {
      colour(people.id(m[3]), m[1]!, m[2] == 'eyed' ? 'eyes' : 'hair', m);
    }
    for (final m in _age.allMatches(t)) {
      final who = people.id(m[1] ?? m[4] ?? m[5])!;
      final n = readNumber((m[2] ?? m[3] ?? m[6])!);
      if (n != null) facts.add(Fact(who, 'age', '$n', Quote(s.id, m.start, m.end)));
    }
  }

  void _colourConflicts() {
    for (final id in people.ids.values.toSet()) {
      for (final topic in ['eyes', 'hair']) {
        final said = facts.where((f) => f.who == id && f.topic == topic).toList();
        final odd = <String, Fact>{};
        for (final f in said) {
          if (said.any((g) => g.colours.intersection(f.colours).isEmpty)) {
            odd.putIfAbsent(f.value, () => f);
          }
        }
        if (odd.isEmpty) continue;
        findings.add(Finding(
            '$topic|$id|${(odd.keys.toList()..sort()).join(',')}',
            '${name(id)}’s $topic: ${odd.keys.join(', then ')}',
            'The book gives different colours.',
            [for (final f in odd.values) f.quote]));
      }
    }
  }

  void _ages() {
    final byId = {for (final s in scenes) s.id: s};
    for (final id in people.ids.values.toSet()) {
      final e = entries[id]!;
      final said = [
        for (final f in facts)
          if (f.who == id && f.topic == 'age' && byId[f.quote.sceneId]!.day != null) f
      ];
      // The first and last day the character can have been born, by what is said.
      (double, double) born(Fact f) {
        final day = byId[f.quote.sceneId]!.day!, age = int.parse(f.value);
        return (day - (age + 1) * 365.25 - 1, day - age * 365.25 + 1);
      }

      for (final (i, f) in said.indexed) {
        final (from, to) = born(f);
        final day = byId[f.quote.sceneId]!.day!;
        if (e.born != null) {
          if (e.born! >= from && e.born! <= to) continue;
          final age = ((day - e.born!) / 365.25).floor();
          findings.add(Finding(
              'age|$id|${f.value}|${f.quote.sceneId}|${e.born}|$day',
              '${name(id)}’s age: ${f.value}, but should be '
                  '${age < 0 ? 'not born yet' : '$age'}',
              'Born ${showDay(e.born!, start)}; the scene is on ${showDay(day, start)}.',
              [f.quote]));
          continue;
        }
        for (final g in said.take(i)) {
          final (from2, to2) = born(g);
          if (from <= to2 && from2 <= to) continue;
          final day2 = byId[g.quote.sceneId]!.day!;
          findings.add(Finding(
              'ages|$id|${g.value}|${g.quote.sceneId}|${f.value}|${f.quote.sceneId}|${day - day2}',
              '${name(id)}’s age: ${g.value}, then ${f.value}',
              'That doesn’t fit the time between: ${showDay(day2, start)} and '
                  '${showDay(day, start)}.',
              [g.quote, f.quote]));
          break;
        }
      }
    }
  }

  bool _after(Scene b, Scene a) {
    if (a.day != null && b.day != null && a.day != b.day) return b.day! > a.day!;
    if (a.day != null && a.day == b.day && a.minute != null && b.minute != null &&
        a.minute != b.minute) {
      return b.minute! > a.minute!;
    }
    return order[b.id]! > order[a.id]!;
  }

  void _deaths() {
    final dies = RegExp(
        '${people.name} (?:died|was dead|is dead|lay dead|was killed|had been killed|fell dead|breathed (?:his|her|their) last)(?!\\p{L})',
        unicode: true);
    final unsure = RegExp(
        r"\b(if|almost|nearly|might|would|could|may|thought|believed|dreamed|dreamt|imagined|not|never|wish\w*|pretend\w*|until|before)\b|n['’]t\b",
        caseSensitive: false);
    final dead = <String, (Scene, Quote)>{};
    for (final s in scenes) {
      final t = text(s);
      for (final (from, to) in splitSentences(t)) {
        final sentence = t.substring(from, to);
        final m = dies.firstMatch(sentence);
        if (m == null || unsure.hasMatch(sentence) || inSpeech(t, from + m.start)) continue;
        dead.putIfAbsent(
            people.id(m[1])!, () => (s, Quote(s.id, from + m.start, from + m.end)));
      }
    }
    for (final e in story.where((e) => e.kind == StoryKind.character)) {
      if (e.died == null && !dead.containsKey(e.id)) continue;
      for (final s in scenes) {
        final alive = people.acting(s.id, text(s))[e.id] ??
            (people.id(s.pov.trim()) == e.id || s.present.contains(e.id)
                ? Quote(s.id)
                : null);
        if (alive == null || s.absent.contains(e.id)) continue;
        if (e.died != null) {
          if (s.day == null || s.day! <= e.died!) continue;
          findings.add(Finding('dead|${e.id}|${s.id}|${e.died}',
              '${name(e.id)} is dead, but is in “${title(s)}”',
              'Died ${showDay(e.died!, start)}; the scene is on ${showDay(s.day!, start)}.',
              [alive]));
        } else {
          final (where, quote) = dead[e.id]!;
          if (s == where || !_after(s, where)) continue;
          findings.add(Finding('dead|${e.id}|${s.id}|${where.id}',
              '${name(e.id)} dies in “${title(where)}”, but is in “${title(s)}”',
              s.day == null || where.day == null
                  ? 'If one of these scenes looks back, give both a date.'
                  : 'The second scene is later in the story.',
              [quote, alive]));
        }
      }
    }
  }

  // The timeline ---------------------------------------------------------------------

  void _whereabouts() {
    final here = {for (final s in scenes) s.id: people.inScene(s, text(s))};
    final placeIds = {
      for (final e in story)
        if (e.kind == StoryKind.place) e.title.trim().toLowerCase(): e
    };
    int? travel(String a, String b) {
      final x = placeIds[a], y = placeIds[b];
      if (x == null || y == null) return null;
      return x.travel[y.id] ?? y.travel[x.id];
    }

    final dated = inStoryOrder(scenes);
    for (final e in story.where((e) => e.kind == StoryKind.character)) {
      final path = [
        for (final s in dated)
          if (here[s.id]!.contains(e.id)) s
      ];
      if (e.born != null) {
        for (final s in path.where((s) => s.day! < e.born!)) {
          findings.add(Finding('unborn|${e.id}|${s.id}|${e.born}',
              '${name(e.id)} isn’t born yet in “${title(s)}”',
              'Born ${showDay(e.born!, start)}; the scene is on ${showDay(s.day!, start)}.',
              [Quote(s.id)]));
        }
      }
      final placed = [for (final s in path) if (s.place.trim().isNotEmpty) s];
      for (final (i, b) in placed.indexed) {
        for (final a in placed.take(i)) {
          final pa = a.place.trim().toLowerCase(), pb = b.place.trim().toLowerCase();
          if (pa == pb) continue;
          final known = a.minute != null && b.minute != null;
          // What is not known counts in the writer's favour.
          final leaves = a.day! * 1440 + (a.minute ?? 0) + (a.length ?? 0);
          final arrives = b.day! * 1440 + (b.minute ?? 1439);
          final starts = a.day! * 1440 + (a.minute ?? 0);
          if (known && (arrives < leaves || arrives == starts)) {
            findings.add(Finding('places|${e.id}|${a.id}|${b.id}|$pa|$pb',
                '${name(e.id)} is in two places at once',
                '${a.place} and ${b.place}, ${showDay(b.day!, start)} at ${showTime(b.minute!)}.',
                [Quote(a.id), Quote(b.id)]));
            continue;
          }
          final need = travel(pa, pb);
          // Only the last place before this one: the way there may be broken up.
          if (need == null || a != placed[i - 1] || arrives - leaves >= need) continue;
          findings.add(Finding('travel|${e.id}|${a.id}|${b.id}|$need',
              '${name(e.id)} travels too fast',
              '${a.place} to ${b.place} takes ${showLength(need)}, but there is '
                  '${showLength(max(0, arrives - leaves))} between these scenes.',
              [Quote(a.id), Quote(b.id)]));
        }
      }
    }
  }

  void _weekdays() {
    if (start == null) return;
    final says = RegExp('\\b(?:It was|Today was|It is|Today is)(?: a)? (${weekdays.join('|')})\\b');
    for (final s in scenes.where((s) => s.day != null)) {
      final real = weekdays[dateOf(s.day!, start!).weekday - 1];
      for (final m in says.allMatches(text(s))) {
        if (m[1] == real) continue;
        findings.add(Finding('weekday|${s.id}|${m[1]}|${s.day}',
            '“${title(s)}” says ${m[1]}, but the date is a $real',
            showDay(s.day!, start), [Quote(s.id, m.start, m.end)]));
      }
    }
  }

  // Names ----------------------------------------------------------------------------

  /// Mirren for Mirrin: a capitalised word one letter away from a name.
  void _spellings() {
    final known = <String>{};
    for (final e in story) {
      for (final w in RegExp(r'\p{L}+', unicode: true).allMatches('${e.title} ${e.aliases}')) {
        known.add(w[0]!);
      }
    }
    final names = known.where((w) => w.length >= 4 && w[0] != w[0].toLowerCase()).toList();
    if (names.isEmpty) return;
    final seen = <String, List<Quote>>{};
    final ordinary = <String>{};
    for (final s in scenes) {
      for (final m in RegExp(r'\p{L}{4,}', unicode: true).allMatches(text(s))) {
        final w = m[0]!;
        if (w[0] == w[0].toLowerCase()) {
          ordinary.add(w);
        } else if (!known.contains(w)) {
          (seen[w] ??= []).add(Quote(s.id, m.start, m.end));
        }
      }
    }
    seen.forEach((w, quotes) {
      if (ordinary.contains(w.toLowerCase())) return;
      for (final n in names) {
        if (n[0] != w[0] || w == '${n}s' || !oneAway(n, w)) continue;
        findings.add(Finding('name|$n|$w', '“$w” or “$n”?',
            'Written ${plural(quotes.length, 'time')} with this spelling. If it is '
                'someone else, add them to the story.',
            quotes.take(5).toList()));
        return;
      }
    });
  }
}

/// One letter changed, added, left out, or two neighbours swapped.
bool oneAway(String a, String b) {
  if (a == b || (a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  String rest(String s, int from) => from >= s.length ? '' : s.substring(from);
  if (rest(a, i + 1) == rest(b, i + 1) && a.length == b.length) return true;
  if (rest(a, i + 1) == rest(b, i) || rest(a, i) == rest(b, i + 1)) return true;
  return a.length == b.length &&
      i + 1 < a.length &&
      a[i] == b[i + 1] &&
      a[i + 1] == b[i] &&
      rest(a, i + 2) == rest(b, i + 2);
}

CheckResult checkContinuity(List<Scene> scenes, List<StoryEntry> story,
        Map<String, String> texts, DateTime? start) =>
    _Checker(scenes, story, texts, start).run();
