import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../text.dart';

Future<T?> _show<T>(BuildContext context, WidgetBuilder builder) =>
    showDialog<T>(context: context, builder: builder);

/// Asks for a line of text; null when cancelled.
Future<String?> askText(BuildContext context, String title,
    {String label = 'Name', String initial = '', String ok = 'OK'}) {
  final c = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return _show(
      context,
      (context) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 360,
              child: TextField(
                controller: c,
                autofocus: true,
                decoration: InputDecoration(labelText: label),
                onSubmitted: (v) => Navigator.pop(context, v.trim()),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, c.text.trim()),
                  child: Text(ok)),
            ],
          ));
}

Future<bool> confirm(BuildContext context, String title, String text, String ok) async =>
    await _show<bool>(
        context,
        (context) => AlertDialog(
              title: Text(title),
              content: SizedBox(width: 400, child: Text(text)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true), child: Text(ok)),
              ],
            )) ??
    false;

Widget _closeButton(BuildContext context) =>
    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'));

void showSettings(BuildContext context, AppState state) => _show<void>(
    context,
    (context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final s = state.settings;
          Widget row(String label, Widget child) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(width: 150, child: Text(label)),
                Expanded(child: child),
              ]));
          return AlertDialog(
            title: const Text('Settings'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  row(
                      'Colours',
                      DropdownButton<AppTheme>(
                          isExpanded: true,
                          value: s.theme,
                          items: [
                            for (final t in AppTheme.values)
                              DropdownMenuItem(value: t, child: Text(t.label))
                          ],
                          onChanged: (v) => state.changeSettings((s) => s.theme = v!))),
                  row(
                      'Font',
                      DropdownButton<String>(
                          isExpanded: true,
                          value: s.font,
                          items: [
                            for (final f in {
                              'Georgia', 'Cambria', 'Palatino Linotype', //
                              'Times New Roman', 'Segoe UI', 'Courier New', s.font
                            })
                              DropdownMenuItem(
                                  value: f,
                                  child: Text(f, style: TextStyle(fontFamily: f)))
                          ],
                          onChanged: (v) => state.changeSettings((s) => s.font = v!))),
                  row(
                      'Text size',
                      Slider(
                          min: 12,
                          max: 32,
                          divisions: 20,
                          label: '${s.size.round()}',
                          value: s.size,
                          onChanged: (v) => state.changeSettings((s) => s.size = v))),
                  row(
                      'Page width',
                      Slider(
                          min: 400,
                          max: 1200,
                          divisions: 20,
                          label: '${s.width.round()}',
                          value: s.width,
                          onChanged: (v) => state.changeSettings((s) => s.width = v))),
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Curly quotes, dashes and ellipses while typing'),
                      value: s.smartTyping,
                      onChanged: (v) => state.changeSettings((s) => s.smartTyping = v)),
                  SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Check spelling'),
                      subtitle: Text(state.languages.isEmpty
                          ? 'Windows has no spelling dictionary installed'
                          : 'Uses the dictionaries in Windows, offline'),
                      value: s.spelling,
                      onChanged: (v) => state.changeSettings((s) => s.spelling = v)),
                  if (s.spelling && state.languages.contains(s.language))
                    row(
                        'Spelling language',
                        DropdownButton<String>(
                            isExpanded: true,
                            value: s.language,
                            items: [
                              for (final l in state.languages)
                                DropdownMenuItem(value: l, child: Text(l))
                            ],
                            onChanged: (v) =>
                                state.changeSettings((s) => s.language = v!))),
                  if (state.book == null)
                    row(
                        'Books folder',
                        Row(children: [
                          Expanded(
                              child: Text(state.library.path,
                                  overflow: TextOverflow.ellipsis)),
                          TextButton(
                              onPressed: () async {
                                final d = await getDirectoryPath();
                                if (d != null) {
                                  state.changeSettings((s) => s.library = d);
                                }
                              },
                              child: const Text('Change…')),
                        ])),
                ]),
              ),
            ),
            actions: [_closeButton(context)],
          );
        }));

void showBookDetails(BuildContext context, AppState state) {
  final b = state.book!;
  Widget field(String label, String value, void Function(String) set,
          {bool number = false, int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: value,
          maxLines: lines,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label),
          onChanged: (v) {
            set(v.trim());
            state.changed();
          },
        ),
      );
  void number(String v, void Function(int) set) {
    final n = int.tryParse(v.replaceAll(RegExp(r'[,. ]'), ''));
    if (n != null || v.isEmpty) set(n ?? 0);
  }

  _show<void>(
      context,
      (context) => AlertDialog(
            title: const Text('Book details'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  field('Title', b.title, (v) => b.title = v.isEmpty ? 'Untitled' : v),
                  field('Author', b.author, (v) => b.author = v),
                  field('Words the book should have', '${b.target}',
                      (v) => number(v, (n) => b.target = n),
                      number: true),
                  field('Words to write each day', '${b.dailyGoal}',
                      (v) => number(v, (n) => b.dailyGoal = n),
                      number: true),
                  field('Words the spelling check accepts in this book',
                      (b.dictionary.toList()..sort()).join(', '), (v) {
                    b.dictionary
                      ..clear()
                      ..addAll(v
                          .split(RegExp(r'[,\n]'))
                          .map((w) => w.trim())
                          .where((w) => w.isNotEmpty));
                  }, lines: 3),
                ]),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => showInExplorer(b.dir.path),
                  child: const Text('Show folder')),
              _closeButton(context),
            ],
          ));
}

void showProgress(BuildContext context, AppState state) {
  state.flush();
  final b = state.book!;
  final now = DateTime.now();
  final week = [
    for (var i = 0; i < 7; i++) DateTime(now.year, now.month, now.day - i)
  ];
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  double part(int n, int of) => of <= 0 ? 0 : (n / of).clamp(0, 1).toDouble();
  Widget bar(String label, int n, int of) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(width: 80, child: Text(label)),
          Expanded(child: LinearProgressIndicator(value: part(n, of))),
          SizedBox(width: 80, child: Text(grouped(n), textAlign: TextAlign.end)),
        ]),
      );
  final streak = b.streak();
  _show<void>(
      context,
      (context) => AlertDialog(
            title: const Text('Progress'),
            content: SizedBox(
              width: 440,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.target > 0
                        ? '${grouped(b.totalWords)} of ${plural(b.target, 'word')}'
                        : plural(b.totalWords, 'word')),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: part(b.totalWords, b.target)),
                    const SizedBox(height: 20),
                    Text(b.dailyGoal > 0
                        ? 'Goal: ${plural(b.dailyGoal, 'word')} a day'
                        : 'The last 7 days'),
                    for (final (i, d) in week.indexed)
                      bar(i == 0 ? 'Today' : names[d.weekday - 1], b.today(d),
                          b.dailyGoal > 0 ? b.dailyGoal : 1000),
                    const SizedBox(height: 12),
                    Text(streak == 0
                        ? 'Write something today to start a streak.'
                        : 'You have written ${plural(streak, 'day')} in a row.'),
                  ]),
            ),
            actions: [_closeButton(context)],
          ));
}

void showTrash(BuildContext context, AppState state) => _show<void>(
    context,
    (context) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final items = state.book!.trash;
          return AlertDialog(
            title: const Text('Trash'),
            content: SizedBox(
              width: 480,
              height: 360,
              child: items.isEmpty
                  ? const Center(child: Text('Nothing here.'))
                  : ListView(children: [
                      for (final i in items)
                        ListTile(
                          title: Text(i.title.isEmpty ? 'Untitled' : i.title),
                          subtitle: Text(state.text(i).replaceAll('\n', ' '),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: TextButton(
                              onPressed: () {
                                state.book!.restore(i);
                                state.changed();
                              },
                              child: const Text('Put back')),
                        ),
                    ]),
            ),
            actions: [
              if (items.isNotEmpty)
                TextButton(
                    onPressed: () async {
                      if (await confirm(
                          context,
                          'Empty the trash?',
                          '${plural(items.length, 'item')} and their earlier versions '
                              'will be deleted. This can’t be undone.',
                          'Delete')) {
                        state.deleteForever([...items]);
                      }
                    },
                    child: const Text('Empty trash…')),
              _closeButton(context),
            ],
          );
        }));

String when(DateTime d) {
  final t = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  return dayKey(d) == dayKey(DateTime.now()) ? 'Today $t' : '${dayKey(d)} $t';
}

void showVersions(BuildContext context, AppState state, Item item) {
  state.flush();
  Version? chosen;
  _show<void>(
      context,
      (context) => StatefulBuilder(builder: (context, setState) {
            final all = state.book!.versions(item.id);
            chosen ??= all.firstOrNull;
            final text = chosen?.read() ?? '';
            return AlertDialog(
              title: Text('Earlier versions of “${item.title}”'),
              content: SizedBox(
                width: 860,
                height: 520,
                child: all.isEmpty
                    ? const Center(
                        child: Text('None yet. Talestow keeps one when you start '
                            'changing a text, and every half hour while you write.'))
                    : Row(children: [
                        SizedBox(
                          width: 260,
                          child: ListView(children: [
                            for (final v in all)
                              ListTile(
                                selected: v.file.path == chosen?.file.path,
                                title: Text(when(v.when)),
                                subtitle: v.label.isEmpty ? null : Text(v.label),
                                onTap: () => setState(() => chosen = v),
                              ),
                          ]),
                        ),
                        const VerticalDivider(),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${plural(countWords(text), 'word')}; now '
                                    '${plural(state.book!.words(item.id), 'word')}'),
                                const SizedBox(height: 8),
                                Expanded(
                                    child: SingleChildScrollView(
                                        child: SelectableText(text,
                                            style: TextStyle(
                                                fontFamily: state.settings.font,
                                                height: 1.6)))),
                              ]),
                        ),
                      ]),
              ),
              actions: [
                TextButton(
                    onPressed: () async {
                      final name = await askText(context, 'Keep the current text',
                          label: 'Name, such as “Before the rewrite”', ok: 'Keep');
                      if (name == null) return;
                      state.keepVersion(item, name);
                      if (context.mounted) setState(() => chosen = null);
                    },
                    child: const Text('Keep current text…')),
                if (chosen != null)
                  FilledButton(
                      onPressed: () {
                        state.replaceText(item, text, 'Before going back');
                        Navigator.pop(context);
                      },
                      child: const Text('Go back to this version')),
                _closeButton(context),
              ],
            );
          }));
}

void showFind(BuildContext context, AppState state) {
  state.flush();
  _show<void>(context, (_) => _SearchDialog(state));
}

class _SearchDialog extends StatefulWidget {
  const _SearchDialog(this.state);
  final AppState state;
  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final _find = TextEditingController(), _to = TextEditingController();
  bool _case = false, _whole = false;
  String _done = '';

  @override
  void dispose() {
    _find.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final query = _find.text;
    final pattern = searchPattern(query, matchCase: _case, wholeWord: _whole);
    final hits = query.trim().isEmpty ? <SearchHit>[] : state.search(pattern);
    final inScenes = hits.where((h) => h.item is Scene).length;
    return AlertDialog(
      title: const Text('Find in the book'),
      content: SizedBox(
        width: 640,
        height: 520,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
              controller: _find,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Find'),
              onChanged: (_) => setState(() => _done = '')),
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _to,
                    decoration: const InputDecoration(labelText: 'Replace with'))),
            const SizedBox(width: 12),
            FilledButton.tonal(
                onPressed: inScenes == 0
                    ? null
                    : () async {
                        final to = _to.text;
                        if (!await confirm(
                            context,
                            'Replace in ${plural(inScenes, 'place')}?',
                            '“$query” becomes “$to” in every scene. Each changed scene '
                                'keeps its text from before as a version.',
                            'Replace')) {
                          return;
                        }
                        final n = state.replaceAll(pattern, to);
                        if (mounted) {
                          setState(() => _done = 'Replaced in ${plural(n, 'place')}.');
                        }
                      },
                child: const Text('Replace all…')),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(
                label: const Text('Match case'),
                selected: _case,
                onSelected: (v) => setState(() => _case = v)),
            FilterChip(
                label: const Text('Whole words'),
                selected: _whole,
                onSelected: (v) => setState(() => _whole = v)),
            Text(_done.isNotEmpty
                ? _done
                : query.trim().isEmpty
                    ? ''
                    : hits.isEmpty
                        ? 'Not found'
                        : plural(hits.length, 'result')),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: hits.length,
              itemBuilder: (context, n) {
                final h = hits[n];
                final t = state.text(h.item);
                var from = h.start - 40, to = h.end + 60;
                from = from < 0 ? 0 : from;
                to = to > t.length ? t.length : to;
                String flat(int a, int b) => t.substring(a, b).replaceAll('\n', ' ');
                return ListTile(
                  dense: true,
                  title: Text.rich(TextSpan(children: [
                    TextSpan(text: '${from > 0 ? '…' : ''}${flat(from, h.start)}'),
                    TextSpan(
                        text: flat(h.start, h.end),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    TextSpan(text: '${flat(h.end, to)}${to < t.length ? '…' : ''}'),
                  ])),
                  subtitle: Text(h.item.title.isEmpty ? 'Untitled' : h.item.title),
                  onTap: () {
                    Navigator.pop(context);
                    state.open(h.item, at: (h.start, h.end));
                  },
                );
              },
            ),
          ),
        ]),
      ),
      actions: [_closeButton(context)],
    );
  }
}
