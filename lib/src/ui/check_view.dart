import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../continuity.dart';
import '../text.dart';

/// Contradictions in the book, each with the sentences it is about.
class CheckView extends StatelessWidget {
  const CheckView({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final text = Theme.of(context).textTheme;
    final scenes = {for (final s in b.scenes) s.id: s};
    final found = state.findings;
    final people = b.story.where((e) => e.kind == StoryKind.character);
    final unsaid = people.where((e) => e.pronoun.isEmpty).length;
    final undated = b.scenes.where((s) => s.day == null).length;

    Widget quote(Quote q) {
      final s = scenes[q.sceneId];
      if (s == null) return const SizedBox();
      final t = state.text(s);
      final end = q.end > t.length ? t.length : q.end;
      final whole = q.end > q.start && q.start < end;
      final sentence = whole
          ? splitSentences(t).where((r) => r.$1 <= q.start && r.$2 > q.start).firstOrNull
          : null;
      final from = sentence?.$1 ?? q.start;
      final to = (sentence?.$2 ?? end) < end ? end : (sentence?.$2 ?? end);
      return ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: whole
            ? Text.rich(TextSpan(children: [
                TextSpan(text: t.substring(from, q.start)),
                TextSpan(
                    text: t.substring(q.start, end),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                TextSpan(text: t.substring(end, to)),
              ]))
            : Text(s.title.isEmpty ? 'Untitled' : s.title),
        subtitle: Text([
          if (whole) s.title.isEmpty ? 'Untitled' : s.title,
          b.chapterTitle(b.chapterOf(s)!),
        ].join('  ·  ')),
        onTap: () => state.open(s, at: whole ? (q.start, end) : null),
      );
    }

    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Expanded(
            child: Text(
                state.checking && found.isEmpty
                    ? 'Checking…'
                    : found.isEmpty
                        ? 'No contradictions found'
                        : plural(found.length, 'thing to look at', 'things to look at'),
                style: text.titleLarge)),
        if (b.accepted.isNotEmpty)
          TextButton(
              onPressed: () {
                b.accepted.clear();
                state.changed();
              },
              child: Text('Show ${b.accepted.length} accepted again')),
      ]),
      const SizedBox(height: 4),
      Text(
          'Looks at eye and hair colours, ages, deaths, names spelled two ways, and who '
          'is where when. It reads English and follows simple rules, so it can miss things '
          'and be wrong. It never changes your text.',
          style: text.bodySmall),
      const SizedBox(height: 16),
      for (final f in found)
        Card(
          key: ValueKey(f.key),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(children: [
                  Expanded(
                    child:
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.title, style: text.titleMedium),
                      Text(f.detail, style: text.bodySmall),
                    ]),
                  ),
                  TextButton(
                      onPressed: () => state.accept(f),
                      child: const Text('It’s meant to be')),
                ]),
              ),
              for (final q in f.quotes) quote(q),
            ]),
          ),
        ),
      if (people.isEmpty || unsaid > 0 || undated > 0) ...[
        const SizedBox(height: 12),
        Text('To find more', style: text.titleSmall),
        const SizedBox(height: 4),
        if (people.isEmpty) const Text('Add your characters under Story, on the left.'),
        if (unsaid > 0)
          Text('Choose he, she or they for ${plural(unsaid, 'character')}, so “her eyes” '
              'can be matched to a person.'),
        if (undated > 0)
          Text('Give ${plural(undated, 'scene')} a day on the timeline.'),
      ],
    ]);
  }
}
