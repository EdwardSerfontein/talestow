import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../continuity.dart';
import '../story_time.dart';
import '../text.dart';
import 'parsed_field.dart';
import 'sidebar.dart';

/// Reads a scene's day. A real date starts the calendar when nothing is dated yet.
bool setSceneDay(AppState state, Scene s, String typed) {
  final b = state.book!;
  if (typed.isEmpty) {
    s.day = null;
  } else {
    final all = b.scenes.toList();
    final previous =
        all.take(all.indexOf(s)).where((o) => o.day != null).lastOrNull?.day;
    final date = parseDate(typed);
    if (date != null && b.storyStart == null) {
      if (all.any((o) => o != s && o.day != null)) return false;
      b.storyStart = dateOf(2 - (s.day ?? 1), date);
    }
    final day = parseDay(typed, start: b.storyStart, previous: previous);
    if (day == null) return false;
    s.day = day;
  }
  state.changed();
  return true;
}

String dayHint(Book b) =>
    b.storyStart == null ? '3, next day, +2' : '14 March 1923, next day, +2';

/// The story in the order it happens: who is where, and when.
class TimelineView extends StatefulWidget {
  const TimelineView({super.key, required this.state});
  final AppState state;
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  String? _who;

  @override
  Widget build(BuildContext context) {
    final state = widget.state, b = state.book!;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final everyone = b.story.where((e) => e.kind == StoryKind.character).toList();
    if (!everyone.any((e) => e.id == _who)) _who = null;
    bool shown(Scene s) => _who == null || state.peopleIn(s).contains(_who);
    final dated = inStoryOrder(b.scenes).where(shown).toList();
    final undated = b.scenes.where((s) => s.day == null && shown(s)).toList();

    // Scenes told after something that happens later.
    final back = <String>{};
    final position = {for (final (i, s) in inStoryOrder(b.scenes).indexed) s.id: i};
    var latest = -1;
    for (final s in b.scenes.where((s) => s.day != null)) {
      final at = position[s.id]!;
      at < latest ? back.add(s.id) : latest = at;
    }
    final trouble = <String, List<String>>{};
    for (final f in state.findings) {
      if (!RegExp(r'^(places|travel|unborn|dead|age|ages|weekday)\|').hasMatch(f.key)) continue;
      for (final q in f.quotes) {
        (trouble[q.sceneId] ??= []).add(f.title);
      }
    }
    final names = {for (final e in everyone) e.id: e.title};

    Widget row(Scene s) => InkWell(
          onTap: () => state.open(s),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 110,
                  child: Text([
                    if (s.minute != null) showTime(s.minute!),
                    if (s.length != null) '(${showLength(s.length!)})',
                  ].join(' '))),
              Padding(padding: const EdgeInsets.only(top: 5), child: StatusDot(s.status)),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.title.isEmpty ? 'Untitled' : s.title, style: text.bodyLarge),
                  Text(
                      [
                        b.chapterTitle(b.chapterOf(s)!),
                        if (back.contains(s.id)) 'looks back',
                      ].join('  ·  '),
                      style: text.bodySmall),
                ]),
              ),
              Expanded(flex: 2, child: Text(s.place)),
              Expanded(
                flex: 3,
                child: Text([
                  for (final id in state.peopleIn(s)) ?names[id]
                ].join(', ')),
              ),
              SizedBox(
                width: 28,
                child: trouble[s.id] == null
                    ? null
                    : Tooltip(
                        message: trouble[s.id]!.toSet().join('\n'),
                        child: Icon(Icons.warning_amber, size: 20, color: scheme.error)),
              ),
            ]),
          ),
        );

    final rows = <Widget>[];
    int? last;
    for (final s in dated) {
      if (s.day != last) {
        final gap = last == null ? 0 : s.day! - last;
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 4),
          child: Row(children: [
            Text(showDay(s.day!, b.storyStart), style: text.titleSmall),
            const SizedBox(width: 12),
            if (gap > 1) Text('${plural(gap, 'day')} later', style: text.bodySmall),
            const SizedBox(width: 12),
            const Expanded(child: Divider()),
          ]),
        ));
        last = s.day;
      }
      rows.add(row(s));
    }

    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        SizedBox(
          width: 280,
          child: ParsedField(
              label: 'Date of Day 1 (if the story has dates)',
              value: b.storyStart == null ? '' : showDate(b.storyStart!),
              hint: '14 March 1923',
              dense: true,
              accept: (v) {
                final d = parseDate(v);
                if (v.isNotEmpty && d == null) return false;
                b.storyStart = d;
                state.changed();
                return true;
              }),
        ),
        const SizedBox(width: 16),
        DropdownButton<String?>(
          value: _who,
          items: [
            const DropdownMenuItem(value: null, child: Text('Everyone')),
            for (final e in everyone)
              DropdownMenuItem(
                  value: e.id, child: Text(e.title.isEmpty ? 'Untitled' : e.title)),
          ],
          onChanged: (v) => setState(() => _who = v),
        ),
      ]),
      if (dated.isEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Give scenes a day below, or in the details beside each scene. '
                'They line up here in the order they happen.')),
      ...rows,
      if (undated.isNotEmpty) ...[
        const SizedBox(height: 28),
        Text('Not on the timeline yet', style: text.titleSmall),
        const SizedBox(height: 8),
        for (final s in undated)
          Padding(
            key: ValueKey('undated ${s.id}'),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              SizedBox(
                  width: 280,
                  child: ParsedField(
                      label: 'Day',
                      value: '',
                      hint: dayHint(b),
                      dense: true,
                      accept: (v) => v.isEmpty || setSceneDay(state, s, v))),
              const SizedBox(width: 16),
              Expanded(
                  child: InkWell(
                      onTap: () => state.open(s),
                      child: Text(
                          '${s.title.isEmpty ? 'Untitled' : s.title}  ·  ${b.chapterTitle(b.chapterOf(s)!)}'))),
            ]),
          ),
      ],
    ]);
  }
}
