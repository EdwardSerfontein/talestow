import 'dart:async';

import 'package:flutter/widgets.dart';

import 'stow.dart';

/// Looking things up in the other Stow apps, and asking Libstow's AI.
class Research extends ChangeNotifier {
  Research(this.stow);
  final Stow stow;

  final words = TextEditingController();

  /// What was looked up last, and what was asked, if it was a question for the AI.
  String searched = '', asked = '';
  List<Found> found = [];
  String answer = '';

  /// What is going on now, in words. Empty when nothing is.
  String stage = '';
  String? problem;
  int _turn = 0;
  bool get busy => stage.isNotEmpty;

  int _begin(String what, String stage) {
    if (asked.isNotEmpty && busy) stow.stopAnswer();
    searched = what;
    asked = answer = '';
    found = [];
    problem = null;
    this.stage = stage;
    notifyListeners();
    return ++_turn;
  }

  /// Runs [work] and keeps its outcome only when nothing newer was started.
  Future<void> _run(int turn, Future<void> Function() work) async {
    String? wrong;
    try {
      await work();
    } on Exception catch (e) {
      wrong = '$e';
    }
    if (turn != _turn) return;
    problem = wrong;
    stage = '';
    notifyListeners();
  }

  Future<void> search() async {
    final what = words.text.trim();
    if (what.isEmpty) return;
    final turn = _begin(what, 'Looking in your books…');
    await _run(turn, () async {
      found = [...stow.searchHighlights(what), ...stow.searchArticles(what)];
      notifyListeners();
      final more = await stow.searchBooks(what);
      if (turn == _turn) found = [...found, ...more];
    });
  }

  Future<void> ask() async {
    final what = words.text.trim();
    if (what.isEmpty) return;
    final turn = _begin(what, 'Looking in your books…');
    asked = what;
    await _run(turn, () async {
      final from = await stow.sources(what);
      if (turn != _turn) return;
      found = from;
      if (from.isEmpty) return;
      stage = 'Reading what was found. This can take a minute…';
      notifyListeners();
      await for (final piece in stow.answer(what, from)) {
        if (turn != _turn) return;
        stage = 'Writing…';
        answer += piece;
        notifyListeners();
      }
    });
  }

  void stop() {
    _turn++;
    stage = '';
    stow.stopAnswer();
    notifyListeners();
  }

  @override
  void dispose() {
    _turn++;
    words.dispose();
    stow.close();
    super.dispose();
  }
}
