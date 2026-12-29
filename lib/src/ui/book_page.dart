import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../continuity.dart';
import '../files.dart';
import '../story_time.dart';
import '../text.dart';
import 'check_view.dart';
import 'dialogs.dart';
import 'dictation_bar.dart';
import 'editor.dart';
import 'listen_bar.dart';
import 'parsed_field.dart';
import 'research_panel.dart';
import 'sidebar.dart';
import 'timeline_view.dart';

class BookPage extends StatelessWidget {
  const BookPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final item = state.current;
    const ctrl = true;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: ctrl): state.flush,
        const SingleActivator(LogicalKeyboardKey.keyF, control: ctrl): () =>
            showFind(context, state),
        const SingleActivator(LogicalKeyboardKey.enter, control: ctrl): () =>
            state.addScene(after: item is Scene ? item : null),
        const SingleActivator(LogicalKeyboardKey.pageDown, control: ctrl): () =>
            state.step(1),
        const SingleActivator(LogicalKeyboardKey.pageUp, control: ctrl): () =>
            state.step(-1),
        const SingleActivator(LogicalKeyboardKey.keyD, control: ctrl): () =>
            startDictation(context, state),
        const SingleActivator(LogicalKeyboardKey.f11): () => state.setFocus(!state.focus),
        if (state.dictating != null)
          const SingleActivator(LogicalKeyboardKey.escape): state.stopDictating
        else if (state.focus)
          const SingleActivator(LogicalKeyboardKey.escape): () => state.setFocus(false),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(children: [
            if (!state.focus) _TopBar(state: state),
            Expanded(
              child: Row(children: [
                if (!state.focus && state.sidebar) ...[
                  SizedBox(width: 270, child: Sidebar(state: state)),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  child: switch (state.view) {
                    BookView.cards => _Cards(state: state),
                    BookView.timeline => TimelineView(state: state),
                    BookView.check => CheckView(state: state),
                    BookView.write => item == null
                        ? const Center(
                            child: Text('Choose something on the left, or add a scene.'))
                        : _writing(context, item),
                  },
                ),
                if (!state.focus && state.view == BookView.write && state.details && item != null) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: state.researching ? 340 : 270,
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: [
                            const ButtonSegment(value: false, label: Text('Details')),
                            ButtonSegment(
                                value: true,
                                label: Text(item.pins.isEmpty
                                    ? 'Research'
                                    : 'Research (${item.pins.length})')),
                          ],
                          selected: {state.researching},
                          onSelectionChanged: (v) =>
                              state.set(() => state.researching = v.first),
                        ),
                      ),
                      Expanded(
                        child: state.researching
                            ? ResearchPanel(state: state, item: item)
                            : _Details(
                                key: ValueKey('details ${item.id}'),
                                state: state,
                                item: item),
                      ),
                    ]),
                  ),
                ],
              ]),
            ),
            if (state.listening != null) ListenBar(state: state),
            if (state.dictating != null) DictationBar(state: state),
            if (!state.focus) _StatusBar(state: state, book: b),
          ]),
        ),
      ),
    );
  }

  Widget _writing(BuildContext context, Item item) => Column(children: [
        if (!state.focus)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Focus(
              onFocusChange: (on) {
                if (!on && state.book != null) state.renamed(item);
              },
              child: TextFormField(
                key: ValueKey('title ${item.id}'),
                initialValue: item.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
                decoration:
                    const InputDecoration(border: InputBorder.none, hintText: 'Untitled'),
                onChanged: (v) => state.rename(item, v),
              ),
            ),
          ),
        Expanded(
            child: Editor(
                key: ValueKey('text ${item.id} ${state.revision}'),
                state: state,
                item: item)),
      ]);
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state});
  final AppState state;

  void _export(BuildContext context, ExportFormat f) {
    final messenger = ScaffoldMessenger.of(context);
    state.export(
        f,
        (file) => messenger.showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            width: 520,
            persist: false,
            content: Text('Saved ${file.uri.pathSegments.last}'),
            action: SnackBarAction(
                label: 'Show', onPressed: () => showInExplorer(file.path)))));
  }

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, VoidCallback onPressed, {bool on = false}) =>
        IconButton(
            tooltip: tip, isSelected: on, onPressed: onPressed, icon: Icon(icon, size: 20));
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          button(Icons.arrow_back, 'Your books', state.closeBook),
          button(Icons.menu, 'Show or hide the scenes',
              () => state.set(() => state.sidebar = !state.sidebar)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(state.book!.title,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium)),
          SegmentedButton<BookView>(
            showSelectedIcon: false,
            segments: [
              for (final v in BookView.values) ButtonSegment(value: v, label: Text(v.label))
            ],
            selected: {state.view},
            onSelectionChanged: (v) => state.show(v.first),
          ),
          const SizedBox(width: 8),
          button(Icons.search, 'Find and replace (Ctrl+F)',
              () => showFind(context, state)),
          button(Icons.headphones_outlined, 'Listen (Ctrl+L: from where you are)', () {
            if (state.listening != null) return state.stopListening();
            final i = state.current;
            if (i == null) return;
            if (state.view != BookView.write) state.show(BookView.write);
            state.listen(i);
          }, on: state.listening != null),
          button(Icons.mic_none, 'Dictate (Ctrl+D)', () => startDictation(context, state),
              on: state.dictating != null),
          button(Icons.fullscreen, 'Just the page (F11, Esc to come back)', () => state.setFocus(true)),
          button(Icons.insights, 'Progress', () => showProgress(context, state)),
          PopupMenuButton<ExportFormat>(
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share, size: 20),
            onSelected: (f) => _export(context, f),
            itemBuilder: (_) => [
              for (final f in ExportFormat.values)
                PopupMenuItem(value: f, child: Text('${f.label} (.${f.ext})'))
            ],
          ),
          button(Icons.menu_book_outlined, 'Book details',
              () => showBookDetails(context, state)),
          button(Icons.settings_outlined, 'Settings', () => showSettings(context, state)),
          button(Icons.view_sidebar_outlined, 'Show or hide the details',
              () => state.set(() => state.details = !state.details),
              on: state.details),
        ]),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.state, required this.book});
  final AppState state;
  final Book book;

  @override
  Widget build(BuildContext context) {
    final b = book, item = state.current;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: DefaultTextStyle(
          style: Theme.of(context).textTheme.bodySmall!,
          child: Row(children: [
            if (item is Scene) ...[
              Text('Scene: ${plural(b.words(item.id), 'word')}'),
              const SizedBox(width: 20),
            ],
            Text('Book: ${plural(b.totalWords, 'word')}'),
            const SizedBox(width: 20),
            Text(b.dailyGoal > 0
                ? 'Today: ${grouped(b.today())} of ${grouped(b.dailyGoal)}'
                : 'Today: ${grouped(b.today())}'),
            const Spacer(),
            Text(state.unsaved ? 'Saving…' : 'Saved'),
          ]),
        ),
      ),
    );
  }
}

/// What the writer knows about the open scene, or where a character turns up.
class _Details extends StatelessWidget {
  const _Details({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  Widget build(BuildContext context) {
    final i = item, b = state.book!;
    Widget text(String label, String value, void Function(String) set, int lines) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextFormField(
            initialValue: value,
            minLines: lines,
            maxLines: null,
            decoration: InputDecoration(
                labelText: label,
                alignLabelWithHint: true,
                border: const OutlineInputBorder()),
            onChanged: (v) {
              set(v);
              state.changed();
            },
          ),
        );
    final title = Theme.of(context).textTheme.titleSmall;
    final people = b.story.where((e) => e.kind == StoryKind.character);
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (i is Scene && i.marks.isNotEmpty) ...[
        Text('Marked', style: title),
        const SizedBox(height: 8),
        for (final m in [...i.marks])
          _MarkCard(key: ObjectKey(m), state: state, scene: i, mark: m),
        const SizedBox(height: 8),
      ],
      if (i is Scene) ...[
        text('What happens', i.synopsis, (v) => i.synopsis = v, 3),
        DropdownButtonFormField<SceneStatus>(
          initialValue: i.status,
          decoration: const InputDecoration(
              labelText: 'Status', border: OutlineInputBorder()),
          items: [
            for (final s in SceneStatus.values)
              DropdownMenuItem(
                  value: s,
                  child: Row(children: [
                    StatusDot(s),
                    const SizedBox(width: 10),
                    Text(s.label),
                  ]))
          ],
          onChanged: (v) {
            i.status = v!;
            state.changed();
          },
        ),
        const SizedBox(height: 16),
        _Pick(
            state: state,
            label: 'Told by',
            kind: StoryKind.character,
            value: i.pov,
            set: (v) => i.pov = v),
        _Pick(
            state: state,
            label: 'Place',
            kind: StoryKind.place,
            value: i.place,
            set: (v) => i.place = v),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: ParsedField(
              label: 'Day in the story',
              value: i.day == null ? '' : showDay(i.day!, b.storyStart),
              hint: dayHint(b),
              accept: (v) => setSceneDay(state, i, v)),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: ParsedField(
                  label: 'Starts at',
                  value: i.minute == null ? '' : showTime(i.minute!),
                  hint: '14:30',
                  accept: (v) {
                    final t = parseTime(v);
                    if (v.isNotEmpty && t == null) return false;
                    i.minute = t;
                    state.changed();
                    return true;
                  })),
          const SizedBox(width: 8),
          Expanded(
              child: ParsedField(
                  label: 'Lasts',
                  value: i.length == null ? '' : showLength(i.length!),
                  hint: '2 h',
                  accept: (v) {
                    final t = parseLength(v);
                    if (v.isNotEmpty && t == null) return false;
                    i.length = t;
                    state.changed();
                    return true;
                  })),
        ]),
        const SizedBox(height: 16),
        if (people.isNotEmpty) ...[
          Text('Who is there', style: title),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in people)
              FilterChip(
                  label: Text(e.title.isEmpty ? 'Untitled' : e.title),
                  selected: state.peopleIn(i).contains(e.id),
                  onSelected: (on) => state.setPresent(i, e.id, on)),
          ]),
          const SizedBox(height: 16),
        ],
        text('Notes to yourself', i.notes, (v) => i.notes = v, 4),
      ],
      if (i is StoryEntry && i.kind == StoryKind.character) ...[
        text('Other names, with commas', i.aliases, (v) => i.aliases = v, 1),
        SegmentedButton<String>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: const [
            ButtonSegment(value: 'he', label: Text('he')),
            ButtonSegment(value: 'she', label: Text('she')),
            ButtonSegment(value: 'they', label: Text('they')),
          ],
          selected: {if (i.pronoun.isNotEmpty) i.pronoun},
          onSelectionChanged: (v) {
            i.pronoun = v.firstOrNull ?? '';
            state.changed();
          },
        ),
        const SizedBox(height: 16),
        _day('Born', i.born, (d) => i.born = d),
        _day('Dies', i.died, (d) => i.died = d),
        if (_facts(context, b, i) case final facts when facts.isNotEmpty) ...[
          Text('What the book says', style: title),
          ...facts,
          const SizedBox(height: 16),
        ],
      ],
      if (i is StoryEntry && i.kind == StoryKind.place) ...[
        for (final o in b.story)
          if (o.kind == StoryKind.place && o != i && o.title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ParsedField(
                  key: ValueKey('way ${o.id}'),
                  label: 'Time to ${o.title}',
                  value: switch (i.travel[o.id] ?? o.travel[i.id]) {
                    final t? => showLength(t),
                    _ => ''
                  },
                  hint: '3 h',
                  accept: (v) {
                    final t = parseLength(v);
                    if (v.isNotEmpty && t == null) return false;
                    // One time for both ways, kept with one of them.
                    o.travel.remove(i.id);
                    t == null ? i.travel.remove(o.id) : i.travel[o.id] = t;
                    state.changed();
                    return true;
                  }),
            ),
      ],
      if (i is StoryEntry && i.kind != StoryKind.note && i.title.trim().isNotEmpty) ...[
        Text('Appears in', style: title),
        const SizedBox(height: 4),
        ..._appearsIn(context, b, i),
        const SizedBox(height: 16),
      ],
      OutlinedButton.icon(
          onPressed: () => showVersions(context, state, i),
          icon: const Icon(Icons.history, size: 18),
          label: const Text('Earlier versions')),
    ]);
  }

  List<Widget> _appearsIn(BuildContext context, Book b, StoryEntry e) {
    final names = (e.kind == StoryKind.character
            ? characterNames(b.story)[e.id] ?? const <String>[]
            : [e.title.trim()])
        .map((n) => searchPattern(n, matchCase: true, wholeWord: true))
        .toList();
    final found = [
      for (final s in b.scenes)
        if (names.any((n) => n.hasMatch(state.text(s))) ||
            s.pov == e.title ||
            s.place == e.title)
          s
    ];
    if (found.isEmpty) return [const Text('No scenes yet.')];
    return [
      for (final s in found)
        ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.title.isEmpty ? 'Untitled' : s.title),
            subtitle: Text(b.chapterTitle(b.chapterOf(s)!)),
            onTap: () => state.open(s))
    ];
  }

  /// What the text says about a character, one line per different thing.
  List<Widget> _facts(BuildContext context, Book b, StoryEntry e) {
    final first = <String, Fact>{};
    for (final f in state.facts.where((f) => f.who == e.id)) {
      first.putIfAbsent('${f.topic} ${f.value}', () => f);
    }
    final scenes = {for (final s in b.scenes) s.id: s};
    return [
      for (final f in first.values)
        if (scenes[f.quote.sceneId] case final s?)
          ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(f.topic == 'age' ? '${f.value} years old' : '${f.value} ${f.topic}'),
              subtitle: Text(s.title.isEmpty ? 'Untitled' : s.title),
              onTap: () => state.open(s, at: (f.quote.start, f.quote.end)))
    ];
  }

  Widget _day(String label, int? value, void Function(int?) set) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ParsedField(
            label: label,
            value: value == null ? '' : showDay(value, state.book!.storyStart),
            hint: state.book!.storyStart == null ? 'Day -7000' : '14 March 1923',
            accept: (v) {
              final d = parseDay(v, start: state.book!.storyStart);
              if (v.isNotEmpty && d == null) return false;
              set(d);
              state.changed();
              return true;
            }),
      );
}

/// A marked sentence with a note, until it is dealt with.
class _MarkCard extends StatelessWidget {
  const _MarkCard(
      {super.key, required this.state, required this.scene, required this.mark});
  final AppState state;
  final Scene scene;
  final Mark mark;

  @override
  Widget build(BuildContext context) {
    final t = state.text(scene);
    final at = locate(t, mark.quote, mark.start);
    return Card(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: InkWell(
                onTap: at == null
                    ? null
                    : () => state.open(scene, at: (at, at + mark.quote.length)),
                child: Text('${mark.quote}${at == null ? ' (changed since)' : ''}',
                    maxLines: 3, overflow: TextOverflow.ellipsis),
              ),
            ),
            IconButton(
                tooltip: 'Done',
                iconSize: 18,
                onPressed: () {
                  scene.marks.remove(mark);
                  state.changed();
                },
                icon: const Icon(Icons.check)),
          ]),
          TextFormField(
            initialValue: mark.note,
            minLines: 1,
            maxLines: null,
            style: Theme.of(context).textTheme.bodySmall,
            decoration: const InputDecoration(
                isDense: true, border: InputBorder.none, hintText: 'Add a note'),
            onChanged: (v) {
              mark.note = v;
              state.changed();
            },
          ),
        ]),
      ),
    );
  }
}

/// A character or place from the story notes, or any other name.
class _Pick extends StatefulWidget {
  const _Pick(
      {required this.state,
      required this.label,
      required this.kind,
      required this.value,
      required this.set});
  final AppState state;
  final String label, value;
  final StoryKind kind;
  final void Function(String) set;

  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(String v) {
    widget.set(v);
    widget.state.changed();
  }

  @override
  Widget build(BuildContext context) {
    final names = [
      for (final e in widget.state.book!.story)
        if (e.kind == widget.kind && e.title.isNotEmpty) e.title
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: _text,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
          suffixIcon: names.isEmpty
              ? null
              : PopupMenuButton<String>(
                  tooltip: 'Choose',
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (v) {
                    _text.text = v;
                    _set(v);
                  },
                  itemBuilder: (_) =>
                      [for (final n in names) PopupMenuItem(value: n, child: Text(n))],
                ),
        ),
        onChanged: _set,
      ),
    );
  }
}

/// The whole story at a glance: a card per scene with what happens in it.
class _Cards extends StatelessWidget {
  const _Cards({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final text = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(24), children: [
      for (final c in b.chapters) ...[
        Text(b.chapterTitle(c), style: text.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final s in c.scenes)
            SizedBox(
              key: ValueKey('card ${s.id}'),
              width: 250,
              height: 190,
              child: Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  InkWell(
                    onTap: () => state.open(s),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(children: [
                        StatusDot(s.status),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(s.title.isEmpty ? 'Untitled' : s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleSmall)),
                        Text(grouped(b.words(s.id)), style: text.bodySmall),
                      ]),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextFormField(
                        initialValue: s.synopsis,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        style: text.bodyMedium,
                        decoration: const InputDecoration(
                            border: InputBorder.none, hintText: 'What happens?'),
                        onChanged: (v) {
                          s.synopsis = v;
                          state.changed();
                        },
                      ),
                    ),
                  ),
                  if (s.pov.isNotEmpty || s.place.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Text(
                          [s.pov, s.place].where((v) => v.isNotEmpty).join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall),
                    ),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 24),
      ],
    ]);
  }
}
