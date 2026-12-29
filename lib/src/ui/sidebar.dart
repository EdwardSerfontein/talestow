import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../text.dart';
import 'dialogs.dart';

Color statusColor(SceneStatus s) => switch (s) {
      SceneStatus.idea => const Color(0xFF9E9E9E),
      SceneStatus.draft => const Color(0xFFD9922E),
      SceneStatus.revised => const Color(0xFF3F88C5),
      SceneStatus.done => const Color(0xFF3E9B5F),
    };

class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key});
  final SceneStatus status;
  @override
  Widget build(BuildContext context) => Tooltip(
      message: status.label,
      child: Container(
          width: 10,
          height: 10,
          decoration:
              BoxDecoration(color: statusColor(status), shape: BoxShape.circle)));
}

/// Chapters and scenes in order (drag to move), or the story's people, places and notes.
class Sidebar extends StatelessWidget {
  const Sidebar({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Scenes')),
            ButtonSegment(value: true, label: Text('Story')),
          ],
          selected: {state.story},
          onSelectionChanged: (v) => state.set(() => state.story = v.first),
        ),
      ),
      Expanded(child: state.story ? _story(context, b) : _scenes(context, b)),
      const Divider(height: 1),
      if (!state.story)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(children: [
            Expanded(
                child: TextButton(
                    onPressed: () => state.addScene(
                        after: state.current is Scene ? state.current as Scene : null),
                    child: const Text('+ Scene'))),
            Expanded(
                child: TextButton(
                    onPressed: state.addChapter, child: const Text('+ Chapter'))),
          ]),
        ),
      ListTile(
          dense: true,
          leading: const Icon(Icons.delete_outline, size: 18),
          title: Text(b.trash.isEmpty ? 'Trash' : 'Trash (${b.trash.length})'),
          onTap: () => showTrash(context, state)),
    ]);
  }

  Widget _scenes(BuildContext context, Book b) {
    final rows = b.rows;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: rows.length,
      onReorderItem: (from, to) {
        b.moveRow(from, to);
        state.changed();
      },
      itemBuilder: (context, i) => switch (rows[i]) {
        final Chapter c => _Row(
            key: ValueKey(c.id),
            index: i,
            title: b.chapterTitle(c),
            bold: true,
            trailing: grouped(c.scenes.fold(0, (n, s) => n + b.words(s.id))),
            menu: [
              ('Rename…', () => _renameChapter(context, c)),
              ('Add a scene', () => state.addScene(chapter: c)),
              ('Move to trash…', () => _trashChapter(context, b, c)),
            ],
            onTap: () => _renameChapter(context, c),
          ),
        final Scene s => _Row(
            key: ValueKey(s.id),
            index: i,
            title: s.title.isEmpty ? 'Untitled' : s.title,
            leading: StatusDot(s.status),
            trailing: grouped(b.words(s.id)),
            selected: state.current == s,
            menu: _itemMenu(context, s),
            onTap: () => state.open(s),
          ),
        _ => throw StateError('unknown row'),
      },
    );
  }

  List<(String, VoidCallback)> _itemMenu(BuildContext context, Item i) => [
        (
          'Rename…',
          () async {
            final t = await askText(context, 'Rename', initial: i.title);
            if (t == null) return;
            state.rename(i, t);
            state.renamed(i);
          }
        ),
        if (i is Scene) ('Add a scene below', () => state.addScene(after: i)),
        ('Earlier versions…', () => showVersions(context, state, i)),
        ('Move to trash', () => state.trash([i])),
      ];

  Future<void> _renameChapter(BuildContext context, Chapter c) async {
    final t = await askText(context, 'Chapter title',
        label: 'Leave empty for “Chapter” and its number', initial: c.title);
    if (t == null) return;
    c.title = t;
    state.changed();
  }

  Future<void> _trashChapter(BuildContext context, Book b, Chapter c) async {
    if (c.scenes.isEmpty ||
        await confirm(
            context,
            'Move “${b.chapterTitle(c)}” to the trash?',
            'Its ${plural(c.scenes.length, 'scene')} can be put back from there.',
            'Move to trash')) {
      state.trashChapter(c);
    }
  }

  Widget _story(BuildContext context, Book b) => ListView(children: [
        for (final kind in StoryKind.values) ...[
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(children: [
              Expanded(
                  child: Text(kind.many, style: Theme.of(context).textTheme.titleSmall)),
              IconButton(
                  iconSize: 18,
                  tooltip: 'New ${kind.label.toLowerCase()}',
                  onPressed: () async {
                    final n = await askText(context, 'New ${kind.label.toLowerCase()}',
                        ok: 'Add');
                    if (n != null && n.isNotEmpty) state.addStory(kind, n);
                  },
                  icon: const Icon(Icons.add)),
            ]),
          ),
          for (final e in b.story.where((e) => e.kind == kind))
            _Row(
                key: ValueKey(e.id),
                title: e.title.isEmpty ? 'Untitled' : e.title,
                selected: state.current == e,
                menu: _itemMenu(context, e),
                onTap: () => state.open(e)),
        ],
      ]);
}

class _Row extends StatelessWidget {
  const _Row(
      {super.key,
      this.index,
      required this.title,
      this.bold = false,
      this.leading,
      this.trailing = '',
      this.selected = false,
      required this.menu,
      required this.onTap});

  /// Place in the list, for rows that can be dragged.
  final int? index;
  final String title, trailing;
  final bool bold, selected;
  final Widget? leading;
  final List<(String, VoidCallback)> menu;
  final VoidCallback onTap;

  Future<void> _open(BuildContext context, Offset at) async {
    final size = MediaQuery.sizeOf(context);
    final f = await showMenu<VoidCallback>(
        context: context,
        position:
            RelativeRect.fromLTRB(at.dx, at.dy, size.width - at.dx, size.height - at.dy),
        items: [
          for (final (label, action) in menu)
            PopupMenuItem(value: action, child: Text(label))
        ]);
    f?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onSecondaryTapDown: (d) => _open(context, d.globalPosition),
        child: Padding(
          padding: EdgeInsets.fromLTRB(bold ? 16 : 28, bold ? 10 : 7, 12, 7),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: bold ? FontWeight.w600 : null))),
            Text(trailing,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ]),
        ),
      ),
    );
    return index == null
        ? row
        : ReorderableDragStartListener(index: index!, child: row);
  }
}
