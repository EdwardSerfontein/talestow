import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Reads other apps' databases with the SQLite that is part of Windows.
final _lib = DynamicLibrary.open('winsqlite3.dll');

typedef _P = Pointer<Void>;
final _open = _lib.lookupFunction<
    Int32 Function(Pointer<Utf8>, Pointer<_P>, Int32, Pointer<Utf8>),
    int Function(Pointer<Utf8>, Pointer<_P>, int, Pointer<Utf8>)>('sqlite3_open_v2');
final _close =
    _lib.lookupFunction<Int32 Function(_P), int Function(_P)>('sqlite3_close_v2');
final _timeout = _lib.lookupFunction<Int32 Function(_P, Int32), int Function(_P, int)>(
    'sqlite3_busy_timeout');
final _prepare = _lib.lookupFunction<
    Int32 Function(_P, Pointer<Utf8>, Int32, Pointer<_P>, _P),
    int Function(_P, Pointer<Utf8>, int, Pointer<_P>, _P)>('sqlite3_prepare_v2');
final _bind = _lib.lookupFunction<
    Int32 Function(_P, Int32, Pointer<Utf8>, Int32, IntPtr),
    int Function(_P, int, Pointer<Utf8>, int, int)>('sqlite3_bind_text');
final _step = _lib.lookupFunction<Int32 Function(_P), int Function(_P)>('sqlite3_step');
final _finalize =
    _lib.lookupFunction<Int32 Function(_P), int Function(_P)>('sqlite3_finalize');
final _columns =
    _lib.lookupFunction<Int32 Function(_P), int Function(_P)>('sqlite3_column_count');
final _type = _lib.lookupFunction<Int32 Function(_P, Int32), int Function(_P, int)>(
    'sqlite3_column_type');
final _int = _lib.lookupFunction<Int64 Function(_P, Int32), int Function(_P, int)>(
    'sqlite3_column_int64');
final _text = _lib.lookupFunction<Pointer<Uint8> Function(_P, Int32),
    Pointer<Uint8> Function(_P, int)>('sqlite3_column_text');
final _bytes = _lib.lookupFunction<Int32 Function(_P, Int32), int Function(_P, int)>(
    'sqlite3_column_bytes');

/// Rows of a query on a database that is only read: whole numbers, text or null.
/// Empty when the database isn't there or can't answer.
List<List<Object?>> readRows(File db, String sql, [List<String> args = const []]) {
  if (!db.existsSync()) return [];
  const readOnly = 1, copyText = -1, row = 100, integer = 1, nothing = 5;
  return using((arena) {
    final handle = arena<_P>(), statement = arena<_P>();
    try {
      if (_open(db.path.toNativeUtf8(allocator: arena), handle, readOnly, nullptr) != 0) {
        return [];
      }
      _timeout(handle.value, 1500);
      if (_prepare(handle.value, sql.toNativeUtf8(allocator: arena), -1, statement,
              nullptr) !=
          0) {
        return [];
      }
      for (final (i, a) in args.indexed) {
        _bind(statement.value, i + 1, a.toNativeUtf8(allocator: arena), -1, copyText);
      }
      final out = <List<Object?>>[];
      while (_step(statement.value) == row) {
        out.add([
          for (var c = 0; c < _columns(statement.value); c++)
            switch (_type(statement.value, c)) {
              integer => _int(statement.value, c),
              nothing => null,
              _ => utf8.decode(
                  _text(statement.value, c).asTypedList(_bytes(statement.value, c)),
                  allowMalformed: true),
            }
        ]);
      }
      return out;
    } finally {
      if (statement.value != nullptr) _finalize(statement.value);
      if (handle.value != nullptr) _close(handle.value);
    }
  });
}
