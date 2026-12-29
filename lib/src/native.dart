import 'package:flutter/services.dart';

/// Calls into the Windows runner (windows/runner/flutter_window.cpp, spelling.cpp,
/// speech.cpp,
/// microphone.cpp).
class Native {
  static const _channel = MethodChannel('talestow/native');

  static Future<List<T>> _list<T>(String method, [Object? args]) async {
    try {
      return (await _channel.invokeListMethod<T>(method, args)) ?? [];
    } on PlatformException {
      return [];
    } on MissingPluginException {
      return []; // in tests
    }
  }

  static Future<void> _call(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // in tests
    }
  }

  static Future<List<String>> languages() => _list('languages');

  /// Start and length of each misspelled word, one after the other.
  static Future<List<int>> check(String text, String language) =>
      _list('check', {'text': text, 'language': language});

  static Future<List<String>> suggest(String word, String language) =>
      _list('suggest', {'text': word, 'language': language});

  static Future<void> fullScreen(bool on) => _call('fullScreen', on);

  /// Installed voices: id and name.
  static Future<List<(String, String)>> voices() async {
    final all = await _list<String>('voices');
    return [for (var i = 0; i + 1 < all.length; i += 2) (all[i], all[i + 1])];
  }

  /// Reads [text]; [onSpoken] and [onFinished] get the same [id] back.
  static Future<void> speak(int id, String text, String voice, int rate) =>
      _call('speak', {'id': id, 'text': text, 'voice': voice, 'rate': rate});
  static Future<void> pause() => _call('pause');
  static Future<void> resume() => _call('resume');
  static Future<void> stopSpeaking() => _call('stopSpeaking');

  /// Sound comes to onHeard until the microphone stops.
  static Future<void> startMicrophone() => _call('startMicrophone');
  static Future<void> stopMicrophone() => _call('stopMicrophone');

  /// Makes a program end when Talestow does.
  static Future<void> tie(int pid) => _call('tie', pid);

  static void listen(
      {required void Function(int id, int position) onSpoken,
      required void Function(int id) onFinished,
      required void Function(Uint8List sound) onHeard,
      required void Function(String link) onOpen}) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'spoken':
          final [id as int, position as int] = call.arguments as List;
          onSpoken(id, position);
        case 'finished':
          onFinished(call.arguments as int);
        case 'heard':
          onHeard(call.arguments as Uint8List);
        case 'open':
          onOpen(call.arguments as String);
      }
    });
  }
}
