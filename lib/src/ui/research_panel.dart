import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../passages.dart';
import '../research.dart';
import '../stow.dart';

/// Looks things up in the other Stow apps, beside the text; finds are pinned to the scene.
class ResearchPanel extends StatelessWidget {
  const ResearchPanel({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

  void _pin(Pin p) {
    item.pins.add(p);
    state.changed();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: state.research, builder: (context, _) => _build(context, state.research));

  Widget _build(BuildContext context, Research r) {
    final text = Theme.of(context).textTheme;
    final looked = keywords(r.searched);
    bool pinned(Found f) => item.pins.any((p) => p.link == f.link && p.text == f.text);
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextField(
        controller: r.words,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => r.search(),
        decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
            hintText: 'Words, or a question'),
      ),
      const SizedBox(height: 8),
      Row(children: [
        FilledButton.tonal(onPressed: r.search, child: const Text('Look up')),
        const SizedBox(width: 8),
        if (r.asked.isNotEmpty && r.busy)
          OutlinedButton(onPressed: r.stop, child: const Text('Stop'))
        else
          Tooltip(
            message: 'Libstow\'s AI answers from your books, on this computer',
            child: OutlinedButton(onPressed: r.ask, child: const Text('Ask')),
          ),
      ]),
      const SizedBox(height: 12),
      if (r.busy) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Text(r.stage, style: text.bodySmall),
        const SizedBox(height: 12),
      ],
      if (r.problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(r.problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      if (r.answer.isNotEmpty) ...[
        _Card(
          key: ValueKey('answer ${r.asked}'),
          state: state,
          title: r.asked,
          from: 'Written by a small AI from the passages below. It can be wrong: check them.',
          text: r.answer.trim(),
          open: true,
          action: r.busy
              ? null
              : IconButton(
                  tooltip: 'Keep with this scene',
                  iconSize: 18,
                  onPressed: () => _pin(Pin(
                      title: r.asked,
                      from: 'AI answer from ${r.found.map((f) => f.title).join(', ')}',
                      text: r.answer.trim())),
                  icon: const Icon(Icons.push_pin_outlined)),
        ),
      ],
      for (final (i, f) in r.found.indexed)
        _Card(
          key: ValueKey('${f.link} ${f.text.hashCode}'),
          state: state,
          title: r.asked.isEmpty ? f.title : '[${i + 1}] ${f.title}',
          from: f.from,
          text: f.text,
          link: f.link,
          words: looked,
          action: IconButton(
              tooltip: pinned(f) ? 'Kept with this scene' : 'Keep with this scene',
              iconSize: 18,
              isSelected: pinned(f),
              onPressed: pinned(f) ? null : () => _pin(f.pin),
              icon: Icon(pinned(f) ? Icons.push_pin : Icons.push_pin_outlined)),
        ),
      if (r.searched.isNotEmpty && !r.busy && r.found.isEmpty && r.problem == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('Nothing found. Try fewer or other words.', style: text.bodyMedium),
        ),
      if (item.pins.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text('Kept with this ${item is Scene ? 'scene' : 'page'}',
              style: text.titleSmall),
        ),
        for (final p in [...item.pins])
          _Card(
            key: ObjectKey(p),
            state: state,
            title: p.title,
            from: p.from,
            text: p.text,
            link: p.link,
            action: IconButton(
                tooltip: 'Remove',
                iconSize: 18,
                onPressed: () {
                  item.pins.remove(p);
                  state.changed();
                },
                icon: const Icon(Icons.close)),
          ),
      ] else if (r.searched.isEmpty)
        Text(
            r.stow.books.isEmpty && !r.stow.hasArticles
                ? 'This looks in your Libstow books and the articles saved in Sitestow. '
                    'There is nothing in them yet.'
                : 'Looks in your Libstow books, your Sitestow articles and your highlights. '
                    'In the text, select words and press Ctrl+R.',
            style: text.bodyMedium),
    ]);
  }
}

class _Card extends StatefulWidget {
  const _Card(
      {super.key,
      required this.state,
      required this.title,
      required this.from,
      required this.text,
      this.link = '',
      this.words = const [],
      this.open = false,
      this.action});
  final AppState state;
  final String title, from, text, link;
  final List<String> words;
  final bool open;
  final Widget? action;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  late bool _open = widget.open;

  Future<void> _go() async {
    try {
      await widget.state.stow.open(widget.link);
    } on Exception catch (e) {
      widget.state.report(e);
    }
  }

  TextSpan _marked(TextStyle style) {
    final t = widget.text;
    if (widget.words.isEmpty) return TextSpan(style: style, text: t);
    final pattern = RegExp(widget.words.map(RegExp.escape).join('|'), caseSensitive: false);
    final spans = <TextSpan>[];
    var at = 0;
    for (final m in pattern.allMatches(t)) {
      spans
        ..add(TextSpan(text: t.substring(at, m.start)))
        ..add(TextSpan(text: m[0], style: const TextStyle(fontWeight: FontWeight.bold)));
      at = m.end;
    }
    return TextSpan(style: style, children: [...spans, TextSpan(text: t.substring(at))]);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Libstow's page names can be whole paths; the end says most.
    final title = widget.title.split('/').last;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title.isEmpty ? widget.title : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall),
                  Text(widget.from, style: text.bodySmall),
                ]),
              ),
            ),
            if (widget.link.isNotEmpty)
              IconButton(
                  tooltip: widget.link.startsWith('libstow') ? 'Open in Libstow' : 'Open in Sitestow',
                  iconSize: 18,
                  onPressed: _go,
                  icon: const Icon(Icons.open_in_new)),
            ?widget.action,
          ]),
          const SizedBox(height: 6),
          if (_open)
            SelectableText.rich(_marked(text.bodyMedium!))
          else
            InkWell(
              onTap: () => setState(() => _open = true),
              child: Text.rich(_marked(text.bodyMedium!),
                  maxLines: 6, overflow: TextOverflow.ellipsis),
            ),
        ]),
      ),
    );
  }
}
