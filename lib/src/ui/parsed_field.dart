import 'package:material_ui/material_ui.dart';

/// A field for something with a form of its own, like a time. It is taken over on Enter or
/// when leaving the field; what can't be read stays, with a hint.
class ParsedField extends StatefulWidget {
  const ParsedField(
      {super.key,
      required this.label,
      required this.value,
      required this.hint,
      required this.accept,
      this.dense = false});
  final String label, value, hint;
  final bool dense;

  /// Reads the text (empty clears) and says whether it was understood.
  final bool Function(String) accept;

  @override
  State<ParsedField> createState() => _ParsedFieldState();
}

class _ParsedFieldState extends State<ParsedField> {
  late final _text = TextEditingController(text: widget.value);
  late final _focus = FocusNode()..addListener(_left);
  bool _wrong = false;

  @override
  void didUpdateWidget(ParsedField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) _text.text = widget.value;
  }

  void _left() {
    if (!_focus.hasFocus) _take();
  }

  void _take() {
    final typed = _text.text.trim();
    if (typed == widget.value) {
      if (_wrong) setState(() => _wrong = false);
      return;
    }
    final ok = widget.accept(typed);
    if (!mounted) return;
    setState(() => _wrong = !ok);
    // Show it the way it was understood, once the new value is here.
    if (ok) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _text.text = widget.value;
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _text,
        focusNode: _focus,
        onSubmitted: (_) => _take(),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          errorText: _wrong ? 'Write it like ${widget.hint}' : null,
          errorMaxLines: 3,
          isDense: widget.dense,
          border: const OutlineInputBorder(),
        ),
      );
}
