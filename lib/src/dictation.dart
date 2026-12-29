import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'stow.dart';

/// Languages offered for dictation, by the code Whisper knows them by.
const dictationLanguages = {
  'en': 'English',
  'af': 'Afrikaans',
  'nl': 'Dutch',
  'fr': 'French',
  'de': 'German',
  'it': 'Italian',
  'pt': 'Portuguese',
  'es': 'Spanish',
  'auto': 'Find out by itself',
};

/// Turns speech into text on this computer, with whisper.cpp. The same program and model
/// as Reelstow's transcripts, so Reelstow's copy is used when it is there.
class Transcriber {
  Transcriber(this.dir, Stow stow)
      : _reelstow = Directory(p.join(stow.home('Reelstow'), 'bin', 'whisper'));
  final Directory dir, _reelstow;

  static const _program = (
    'https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-x64.zip',
    'ecca07b277d943e9b9f4712856a144b857271a6b333104e511e1988e80db582b',
    9168428
  );
  static const _speech = (
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin',
    '422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898',
    59707625
  );
  static final downloadSize = _program.$3 + _speech.$3;

  File _exe(Directory d) => File(p.join(d.path, 'whisper-cli.exe'));
  File _model(Directory d) => File(p.join(d.path, 'ggml-base-q5_1.bin'));

  Directory? get _installed => [dir, _reelstow]
      .where((d) => _exe(d).existsSync() && _model(d).existsSync())
      .firstOrNull;
  bool get installed => _installed != null;

  /// Downloads what is missing, once; [progress] goes from 0 to 1. Both files are checked
  /// against known SHA-256 sums before they are used.
  Future<void> install(void Function(double) progress) async {
    dir.createSync(recursive: true);
    if (!_exe(dir).existsSync()) {
      final zip = File(p.join(dir.path, 'whisper.zip.download'));
      await _download(_program, zip, (n) => progress(n / downloadSize));
      // The program goes last: when it is there, all of it is.
      final files = ZipDecoder().decodeBytes(zip.readAsBytesSync()).files.where((f) {
        final n = p.posix.basename(f.name).toLowerCase();
        return f.isFile &&
            (n == 'whisper-cli.exe' || n.endsWith('.dll') && n != 'sdl2.dll');
      }).toList()
        ..sort((a, b) => (a.name.endsWith('.exe') ? 1 : 0) - (b.name.endsWith('.exe') ? 1 : 0));
      for (final f in files) {
        File(p.join(dir.path, p.posix.basename(f.name))).writeAsBytesSync(f.content);
      }
      zip.deleteSync();
    }
    if (!_model(dir).existsSync()) {
      final tmp = File(p.join(dir.path, 'model.download'));
      await _download(_speech, tmp, (n) => progress((_program.$3 + n) / downloadSize));
      tmp.renameSync(_model(dir).path);
    }
  }

  static Future<void> _download(
      (String, String, int) what, File to, void Function(int) progress) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    final out = to.openWrite();
    try {
      final r = await (await http.getUrl(Uri.parse(what.$1))).close();
      if (r.statusCode != 200) throw HttpException('The download failed (${r.statusCode})');
      var n = 0;
      await out.addStream(r.timeout(const Duration(seconds: 60)).map((b) {
        progress(n += b.length);
        return b;
      }));
    } finally {
      await out.close();
      http.close(force: true);
    }
    final sum = await sha256.bind(to.openRead()).first;
    if ('$sum' != what.$2) {
      to.deleteSync();
      throw StowException('The download was damaged. Try again.');
    }
  }

  /// What is said in [wav]. [hint] shows it names and the words before.
  Future<String> transcribe(File wav, String language, {String hint = ''}) async {
    final d = _installed ?? (throw StowException('Dictation isn\'t set up.'));
    final out = p.withoutExtension(wav.path);
    final process = await Process.start(
        _exe(d).path,
        [
          '-m', _model(d).path,
          '-f', wav.path,
          '-l', language,
          '-t', '${Platform.numberOfProcessors.clamp(1, 8)}',
          '-bs', '1', '-bo', '1', '-nt', '-np', '-otxt', '-of', out,
          if (hint.isNotEmpty) ...['--prompt', hint],
        ],
        workingDirectory: d.path);
    await LocalServer.tie(process.pid);
    final said = process.stdout.drain<void>();
    final wrong = process.stderr.transform(const SystemEncoding().decoder).join();
    final code = await process.exitCode;
    await said;
    final txt = File('$out.txt');
    if (code != 0 || !txt.existsSync()) {
      throw StowException('The speech could not be turned into text. ${(await wrong).trim().split('\n').last}');
    }
    final text = cleanSpeech(txt.readAsStringSync());
    txt.deleteSync();
    return text;
  }
}

final _paragraph = RegExp(
    r'[,;]?\s*\b(?:new paragraph|nuwe paragraaf)\b[.,;:!]?\s*(["“]?\p{L}?)',
    caseSensitive: false,
    unicode: true);
final _openQuote = RegExp(
    r'\b(?:open quotes?|open aanhaling)\b[.,;:!]?\s*(\p{L}?)',
    caseSensitive: false,
    unicode: true);
final _closeQuote =
    RegExp(r'\s*\b(?:close quotes?|sluit aanhaling)\b[.,;:!]?', caseSensitive: false);

/// Without "[Music]" and "(coughs)", and with "new paragraph", "open quote" and "close
/// quote" done instead of written.
String cleanSpeech(String raw) => raw
    .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)|♪|^\s*-\s', multiLine: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAllMapped(_openQuote, (m) => '“${m[1]!.toUpperCase()}')
    .replaceAll(_closeQuote, '”')
    .replaceAllMapped(_paragraph, (m) => '\n${m[1]!.toUpperCase()}')
    .replaceAll(RegExp(r' *\n *'), '\n')
    .replaceAll(RegExp(r'^ +| +$'), '');

const sampleRate = 16000;

/// Cuts what the microphone hears into pieces to write down, at pauses, and leaves out
/// silence.
class SpeechCutter {
  SpeechCutter({this.shortest = 12, this.longest = 28});

  /// Seconds.
  final int shortest, longest;

  static const _block = sampleRate ~/ 10;
  final _samples = <int>[];
  final _levels = <double>[];
  final _recent = <double>[];

  /// How loud it is now, from 0 to 1.
  double level = 0;

  /// Whether anything at all was heard; a blocked microphone gives only zeros.
  bool heard = false;

  /// Louder than the room by itself.
  double get _speech {
    if (_recent.isEmpty) return 200;
    final sorted = [..._recent]..sort();
    return max(200, min(sorted[sorted.length ~/ 10] * 3, 1500));
  }

  /// A piece that is complete now, if any.
  Int16List? add(Int16List samples) {
    _samples.addAll(samples);
    while ((_levels.length + 1) * _block <= _samples.length) {
      var sum = 0.0;
      for (var i = _levels.length * _block; i < (_levels.length + 1) * _block; i++) {
        sum += _samples[i] * _samples[i];
      }
      final l = sqrt(sum / _block);
      if (l > 0) heard = true;
      level = min(1, sqrt(l / 6000));
      _levels.add(l);
      _recent.add(l);
      if (_recent.length > 600) _recent.removeAt(0);
    }
    final n = _levels.length, quiet = _speech;
    if (n >= shortest * 10 && _levels.skip(n - 6).every((l) => l < quiet)) return _cut(n);
    if (n < longest * 10) return null;
    // Someone who doesn't pause: cut at the quietest moment of the last eight seconds.
    var at = n - 80;
    for (var i = at; i < n; i++) {
      if (_levels[i] < _levels[at]) at = i;
    }
    return _cut(at + 1);
  }

  Int16List? _cut(int blocks) {
    final quiet = _speech;
    final spoken = _levels.take(blocks).where((l) => l >= quiet).length >= 3;
    final end = min(blocks * _block, _samples.length);
    final out = spoken ? Int16List.fromList(_samples.sublist(0, end)) : null;
    _samples.removeRange(0, end);
    _levels.removeRange(0, min(blocks, _levels.length));
    return out;
  }

  /// What is left, when the microphone stops.
  Int16List? finish() => _cut(_levels.length);
}

Uint8List wavFile(Int16List samples) {
  final data = samples.buffer.asUint8List(samples.offsetInBytes, samples.lengthInBytes);
  final h = ByteData(44);
  void word(int at, String s) {
    for (var i = 0; i < 4; i++) {
      h.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  word(0, 'RIFF');
  h.setUint32(4, 36 + data.length, Endian.little);
  word(8, 'WAVE');
  word(12, 'fmt ');
  h
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  word(36, 'data');
  h.setUint32(40, data.length, Endian.little);
  return (BytesBuilder()
        ..add(h.buffer.asUint8List())
        ..add(data))
      .toBytes();
}
