import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../text.dart';
import 'dialogs.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, required this.state});
  final AppState state;

  Future<void> _new(BuildContext context) async {
    final title = await askText(context, 'New book', label: 'Title', ok: 'Create');
    if (title == null) return;
    // The author is usually the same person every time.
    state.createBook(title, state.books.firstOrNull?.author ?? '');
  }

  Future<void> _import() async {
    final f = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Manuscripts', extensions: ['docx', 'md', 'txt'])
    ]);
    if (f != null) state.importFile(f.path);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Your books', style: text.headlineMedium)),
                IconButton(
                    tooltip: 'Settings',
                    onPressed: () => showSettings(context, state),
                    icon: const Icon(Icons.settings_outlined)),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                    onPressed: _import,
                    icon: const Icon(Icons.file_open_outlined),
                    label: const Text('Import…')),
                const SizedBox(width: 8),
                FilledButton.icon(
                    onPressed: () => _new(context),
                    icon: const Icon(Icons.add),
                    label: const Text('New book')),
              ]),
              const SizedBox(height: 24),
              Expanded(
                child: state.books.isEmpty
                    ? Center(
                        child: Text(
                            'Start a new book, or import a manuscript from Word, '
                            'Markdown or plain text.\nEverything stays on this computer.',
                            textAlign: TextAlign.center,
                            style: text.bodyLarge))
                    : ListView(children: [
                        for (final b in state.books) _BookTile(state: state, book: b)
                      ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  const _BookTile({required this.state, required this.book});
  final AppState state;
  final BookInfo book;

  @override
  Widget build(BuildContext context) {
    final b = book;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
        title: Text(b.title),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([
            if (b.author.isNotEmpty) b.author,
            b.target > 0
                ? '${grouped(b.words)} of ${plural(b.target, 'word')}'
                : plural(b.words, 'word'),
            when(b.changed),
          ].join('  ·  ')),
          if (b.target > 0)
            Padding(
                padding: const EdgeInsets.only(top: 8, right: 12),
                child: LinearProgressIndicator(
                    value: (b.words / b.target).clamp(0, 1).toDouble())),
        ]),
        trailing: PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          onSelected: (f) => f(),
          itemBuilder: (_) => [
            PopupMenuItem(
                value: () => showInExplorer(b.dir.path),
                child: const Text('Show folder')),
            PopupMenuItem(
                value: () async {
                  if (await confirm(
                      context,
                      'Delete “${b.title}”?',
                      'Its folder moves to “Deleted books” in your books folder. '
                          'Move it back from there to undo this.',
                      'Delete')) {
                    state.deleteBook(b);
                  }
                },
                child: const Text('Delete…')),
          ],
        ),
        onTap: () => state.openBook(b.dir),
      ),
    );
  }
}
