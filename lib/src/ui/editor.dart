import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../book.dart';
import '../native.dart';
import '../text.dart';
import '../stow_links.dart';

/// Shows *italic* and **bold** as such while typing, and underlines misspelled words.
class ManuscriptController extends TextEditingController {
  ManuscriptController({super.text});

  /// Misspelled words by paragraph text, so only changed paragraphs are checked again.
  Map<String, List<(int, int)>> misspelled = {};
  Set<String> known = {};

  bool isKnown(String word) {
    final w = word.toLowerCase().replaceAll('’', "'");
    return known.contains(w) ||
        w.endsWith("'s") && known.contains(w.substring(0, w.length - 2)) ||
        w.endsWith("'") && known.contains(w.substring(0, w.length - 1));
  }

  /// The sentence being read aloud, and the marked places.
  TextRange spoken = TextRange.empty;
  List<TextRange> marks = const [];

  /// The misspelled word at [offset], if any.
  TextRange? misspelledAt(int offset) {
    if (offset < 0 || offset > text.length) return null;
    final start = offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;
    var end = text.indexOf('\n', offset);
    if (end < 0) end = text.length;
    final line = text.substring(start, end);
    for (final (s, e) in misspelled[line] ?? const <(int, int)>[]) {
      if (offset - start >= s && offset - start <= e && !isKnown(line.substring(s, e))) {
        return TextRange(start: start + s, end: start + e);
      }
    }
    return null;
  }

  void refresh() => notifyListeners();

  static const _italic = 0, _bold = 1, _faint = 2, _wrong = 3, _composing = 4, _marked = 5, _spoken = 6;

  @override
  TextSpan buildTextSpan(
      {required BuildContext context, TextStyle? style, required bool withComposing}) {
    // Where each look starts (+1) and ends (-1).
    final events = <(int, int, int)>[];
    void mark(int from, int to, int look) {
      if (to > from) events.addAll([(from, look, 1), (to, look, -1)]);
    }

    void emphasis(String line, int offset) {
      for (final e in findEmphasis(line)) {
        final from = offset + e.start, to = offset + e.end;
        mark(from, from + e.marks, _faint);
        mark(to - e.marks, to, _faint);
        if (e.marks != 2) mark(from, to, _italic);
        if (e.marks >= 2) mark(from, to, _bold);
        emphasis(line.substring(e.start + e.marks, e.end - e.marks), from + e.marks);
      }
    }

    var offset = 0;
    final caret = selection.extentOffset;
    for (final line in text.split('\n')) {
      emphasis(line, offset);
      if (isBreak(line)) mark(offset, offset + line.length, _faint);
      for (final (s, e) in misspelled[line] ?? const <(int, int)>[]) {
        // Not while the word is still being typed.
        if (caret == offset + e || isKnown(line.substring(s, e))) continue;
        mark(offset + s, offset + e, _wrong);
      }
      offset += line.length + 1;
    }
    if (withComposing && value.isComposingRangeValid) {
      mark(value.composing.start, value.composing.end, _composing);
    }
    for (final r in marks) {
      if (r.end <= text.length) mark(r.start, r.end, _marked);
    }
    if (spoken.isValid && spoken.end <= text.length) {
      mark(spoken.start, spoken.end, _spoken);
    }
    if (events.isEmpty) return TextSpan(style: style, text: text);

    events.sort((a, b) => a.$1.compareTo(b.$1));
    final scheme = Theme.of(context).colorScheme;
    final on = List.filled(7, 0);
    final spans = <TextSpan>[];
    var at = 0;
    void upTo(int end) {
      if (end <= at) return;
      spans.add(TextSpan(
        text: text.substring(at, end),
        style: TextStyle(
          fontStyle: on[_italic] > 0 ? FontStyle.italic : null,
          fontWeight: on[_bold] > 0 ? FontWeight.bold : null,
          color: on[_faint] > 0 ? scheme.outline : null,
          backgroundColor: on[_spoken] > 0
              ? scheme.primaryContainer
              : on[_marked] > 0
                  ? scheme.tertiaryContainer
                  : null,
          decoration: on[_wrong] > 0 || on[_composing] > 0
              ? TextDecoration.underline
              : null,
          decorationStyle: on[_wrong] > 0 ? TextDecorationStyle.wavy : null,
          decorationColor: on[_wrong] > 0 ? scheme.error : null,
        ),
      ));
      at = end;
    }

    for (final (pos, look, by) in events) {
      upTo(pos);
      on[look] += by;
    }
    upTo(text.length);
    return TextSpan(style: style, children: spans);
  }
}

class Editor extends StatefulWidget {
  const Editor({super.key, required this.state, required this.item});
  final AppState state;
  final Item item;

  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  AppState get state => widget.state;
  late final ManuscriptController _text =
      ManuscriptController(text: state.text(widget.item));
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _spellTimer;
  String _language = '';

  @override
  void initState() {
    super.initState();
    final jump = state.jump;
    state.jump = null;
    final n = _text.text.length;
    _text.selection = jump == null
        ? TextSelection.collapsed(offset: n)
        : TextSelection(baseOffset: min(jump.$1, n), extentOffset: min(jump.$2, n));
    state.caret = _text.selection.end;
    _text.addListener(_changed);
    state.addListener(_settingsChanged);
    _text.known = state.knownWords;
    _showPlaces();
    _language = state.settings.language;
    _checkSpelling();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_listening == null) _focus.requestFocus();
      _field?.bringIntoView(_text.selection.extent);
    });
  }

  EditableTextState? get _field {
    EditableTextState? found;
    void visit(Element e) {
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
      } else if (found == null) {
        e.visitChildren(visit);
      }
    }

    context.visitChildElements(visit);
    return found;
  }

  /// The reading of this text, when it is being read aloud.
  Listening? get _listening =>
      state.listening?.item == widget.item ? state.listening : null;

  /// The dictation that goes into this text, if any.
  Dictating? get _dictating =>
      state.dictating?.item == widget.item ? state.dictating : null;
  bool _wasDictating = false;

  /// Shows what is spoken and marked. True when that changed.
  bool _showPlaces() {
    final l = _listening, t = _text.text;
    final spoken = l == null
        ? TextRange.empty
        : TextRange(start: l.sentence.$1, end: l.sentence.$2);
    final marks = <TextRange>[
      if (widget.item case final Scene s)
        for (final m in s.marks)
          // Remember where it moved to, to tell it from the same words elsewhere.
          if (locate(t, m.quote, m.start) case final at?)
            TextRange(start: m.start = at, end: at + m.quote.length)
    ];
    if (spoken == _text.spoken && listEquals(marks, _text.marks)) return false;
    final was = _text.spoken;
    _text
      ..spoken = spoken
      ..marks = marks;
    _focus.canRequestFocus = l == null;
    if (l != null && spoken != was) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _field?.bringIntoView(TextPosition(offset: spoken.start));
      });
    } else if (l == null && was.isValid) {
      // Done listening: write on from that sentence.
      _text.selection = TextSelection.collapsed(offset: min(was.start, t.length));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    return true;
  }

  void _settingsChanged() {
    final b = state.book;
    if (b == null) return;
    final d = _dictating;
    if (d != null && _text.text != state.text(widget.item)) {
      _text.value = TextEditingValue(
          text: state.text(widget.item), selection: TextSelection.collapsed(offset: d.at));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _field?.bringIntoView(_text.selection.extent);
      });
    }
    if (d == null && _wasDictating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    _wasDictating = d != null;
    if (_showPlaces()) _text.refresh();
    final known = state.knownWords;
    if (known.length != _text.known.length || !known.containsAll(_text.known)) {
      _text.known = known;
      _text.refresh();
    }
    if (_language != state.settings.language) {
      _language = state.settings.language;
      _text.misspelled = {};
    }
    if (!state.settings.spelling && _text.misspelled.isNotEmpty) {
      _text.misspelled = {};
      _text.refresh();
    }
    _spellSoon();
  }

  void _changed() {
    if (_text.marks.isNotEmpty) _showPlaces();
    state.caret = max(0, _text.selection.end);
    state.edited(widget.item, _text.text);
    _spellSoon();
  }

  void _spellSoon() {
    _spellTimer?.cancel();
    _spellTimer = Timer(const Duration(milliseconds: 500), _checkSpelling);
  }

  Future<void> _checkSpelling() async {
    if (!state.settings.spelling || _language.isEmpty) return;
    final language = _language;
    final lines = _text.text.split('\n').toSet()..remove('');
    final fresh = lines.where((l) => !_text.misspelled.containsKey(l)).toList();
    if (fresh.isEmpty) return;
    // Same length, so positions stay right: marks aren't words, and the checker
    // knows straight apostrophes better.
    final found = await Native.check(
        fresh.join('\n').replaceAll('*', ' ').replaceAll('’', "'"), language);
    if (!mounted || language != _language || !state.settings.spelling) return;
    final next = {
      for (final l in lines)
        l: ?_text.misspelled[l],
      for (final l in fresh) l: <(int, int)>[],
    };
    var line = 0, start = 0;
    for (var i = 0; i + 1 < found.length; i += 2) {
      while (found[i] > start + fresh[line].length) {
        start += fresh[line].length + 1;
        line++;
      }
      final s = found[i] - start;
      next[fresh[line]]!.add((s, min(s + found[i + 1], fresh[line].length)));
    }
    _text.misspelled = next;
    _text.refresh();
  }

  @override
  void dispose() {
    _spellTimer?.cancel();
    state.removeListener(_settingsChanged);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _wrap(String marks) {
    final s = _text.selection;
    if (!s.isValid) return;
    final t = _text.text, inside = s.textInside(t);
    final before = s.textBefore(t), after = s.textAfter(t);
    final n = marks.length;
    TextEditingValue value;
    if (before.endsWith(marks) && after.startsWith(marks)) {
      value = TextEditingValue(
          text: before.substring(0, before.length - n) + inside + after.substring(n),
          selection:
              TextSelection(baseOffset: s.start - n, extentOffset: s.end - n));
    } else {
      // Emphasis stays within a paragraph, so mark each one.
      final marked = inside.isEmpty
          ? '$marks$marks'
          : inside
              .split('\n')
              .map((l) => l.trim().isEmpty ? l : '$marks$l$marks')
              .join('\n');
      final one = !inside.contains('\n');
      value = TextEditingValue(
          text: before + marked + after,
          selection: one
              ? TextSelection(baseOffset: s.start + n, extentOffset: s.end + n)
              : TextSelection(
                  baseOffset: s.start, extentOffset: s.start + marked.length));
    }
    _text.value = value;
  }

  void _mark() {
    if (widget.item case final Scene s) {
      final at = _text.selection;
      if (!at.isValid) return;
      state.mark(
          s,
          at.isCollapsed
              ? splitSentences(_text.text)
                      .where((r) => r.$1 <= at.start && r.$2 >= at.start)
                      .firstOrNull ??
                  (0, 0)
              : (at.start, at.end));
    }
  }

  /// Looks up what is selected, or the word at the cursor.
  void _lookUp() {
    final s = _text.selection;
    if (!s.isValid) return;
    if (!s.isCollapsed) return state.lookUp(s.textInside(_text.text));
    final word = RegExp(r"[\p{L}\p{N}'’-]+", unicode: true)
        .allMatches(_text.text)
        .where((m) => m.start <= s.start && m.end >= s.start)
        .firstOrNull;
    if (word != null) state.lookUp(word[0]!);
  }

  void _replace(TextRange r, String word) {
    _text.value = TextEditingValue(
        text: _text.text.replaceRange(r.start, r.end, word),
        selection: TextSelection.collapsed(offset: r.start + word.length));
  }

  Widget _menu(BuildContext context, EditableTextState field) {
    final range = _text.misspelledAt(_text.selection.extentOffset);
    Widget bar([List<ContextMenuButtonItem> extra = const []]) =>
        AdaptiveTextSelectionToolbar.buttonItems(
            anchors: field.contextMenuAnchors,
            buttonItems: [
              ...extra,
              ...field.contextMenuButtonItems,
              if (!_text.selection.isCollapsed)
                ContextMenuButtonItem(
                    label: 'Look up',
                    onPressed: () {
                      field.hideToolbar();
                      _lookUp();
                    }),
              if (!_text.selection.isCollapsed && hasStowApp('Findstow'))
                ContextMenuButtonItem(
                    label: 'Find in Findstow',
                    onPressed: () async {
                      field.hideToolbar();
                      final problem = await findEverywhere(
                          _text.selection.textInside(_text.text));
                      if (problem != null) state.report(problem);
                    }),
            ]);
    if (range == null) return bar();
    final word = range.textInside(_text.text);
    ContextMenuButtonItem item(String label, VoidCallback action) =>
        ContextMenuButtonItem(
            label: label,
            onPressed: () {
              field.hideToolbar();
              action();
            });
    return FutureBuilder(
      future: Native.suggest(word.replaceAll('’', "'"), _language),
      builder: (_, found) => bar([
        for (final w in (found.data ?? const <String>[]).take(5))
          item(w, () => _replace(range, w.replaceAll("'", '’'))),
        item('Accept in this book', () {
          state.book!.dictionary.add(word);
          state.changed();
        }),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = state.settings;
    final scheme = Theme.of(context).colorScheme;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyI, control: true): () => _wrap('*'),
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () => _wrap('**'),
        const SingleActivator(LogicalKeyboardKey.keyM, control: true): _mark,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _lookUp,
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
            state.listen(widget.item, from: max(0, _text.selection.start)),
      },
      child: LayoutBuilder(
        builder: (context, box) => TextField(
          controller: _text,
          focusNode: _focus,
          scrollController: _scroll,
          readOnly: _listening != null ||
              _dictating != null ||
              state.book!.unreadable.contains(widget.item.id),
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.top,
          keyboardType: TextInputType.multiline,
          inputFormatters: [if (s.smartTyping) SmartTyping()],
          contextMenuBuilder: _menu,
          style: TextStyle(
              fontFamily: s.font,
              fontSize: s.size,
              height: 1.7,
              color: scheme.onSurface),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: widget.item is Scene ? 'Start writing…' : 'Write what you know so far…',
            contentPadding: EdgeInsets.symmetric(
                horizontal: max(24, (box.maxWidth - s.width) / 2), vertical: 24),
          ),
        ),
      ),
    );
  }
}
