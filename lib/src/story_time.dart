/// Story time. A scene's day is a number (Day 1 is the first day of the story, earlier days
/// are 0 and below). When the book says which date Day 1 is, days show as dates.
library;

const _months = [
  'january', 'february', 'march', 'april', 'may', 'june', 'july', //
  'august', 'september', 'october', 'november', 'december'
];
const weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday' //
];

DateTime dateOf(int day, DateTime start) =>
    DateTime.utc(start.year, start.month, start.day + day - 1);

int dayOf(DateTime date, DateTime start) =>
    DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays +
    1;

String showDate(DateTime d) {
  final m = _months[d.month - 1];
  return '${d.day} ${m[0].toUpperCase()}${m.substring(1)} ${d.year}';
}

String showDay(int day, DateTime? start) => start == null
    ? 'Day $day'
    : '${weekdays[dateOf(day, start).weekday - 1].substring(0, 3)} ${showDate(dateOf(day, start))}';

/// "14 March 1923", "March 14, 1923" or "1923-03-14".
DateTime? parseDate(String s) {
  final t = s.trim().toLowerCase().replaceAll(',', ' ').replaceFirst(
      RegExp(r'^(mon|tue|wed|thu|fri|sat|sun)[a-z]*\s+'), '');
  int? y, m, d;
  int? month(String name) {
    if (name.length < 3) return null;
    final i = _months.indexWhere((v) => v.startsWith(name));
    return i < 0 ? null : i + 1;
  }

  if (RegExp(r'^(\d{1,4})-(\d\d?)-(\d\d?)$').firstMatch(t) case final r?) {
    (y, m, d) = (int.parse(r[1]!), int.parse(r[2]!), int.parse(r[3]!));
  } else if (RegExp(r'^(\d\d?)(?:st|nd|rd|th)?\s+([a-z]+)\s+(\d{1,4})$').firstMatch(t)
      case final r?) {
    (y, m, d) = (int.parse(r[3]!), month(r[2]!), int.parse(r[1]!));
  } else if (RegExp(r'^([a-z]+)\s+(\d\d?)(?:st|nd|rd|th)?\s+(\d{1,4})$').firstMatch(t)
      case final r?) {
    (y, m, d) = (int.parse(r[3]!), month(r[1]!), int.parse(r[2]!));
  }
  if (y == null || m == null || d == null) return null;
  final date = DateTime.utc(y, m, d);
  return date.month == m && date.day == d ? date : null; // not 31 April
}

/// "3", "day 3", "same day", "next day", "+2", or a date when [start] is known.
int? parseDay(String s, {DateTime? start, int? previous}) {
  final t = s.trim().toLowerCase();
  if (RegExp(r'^(?:day\s*)?(-?\d+)$').firstMatch(t) case final r?) {
    return int.tryParse(r[1]!);
  }
  if (previous != null) {
    if (t == 'same day') return previous;
    if (t == 'next day') return previous + 1;
    if (RegExp(r'^\+\s*(\d+)(?:\s*days?)?$').firstMatch(t) case final r?) {
      return previous + int.parse(r[1]!);
    }
  }
  final date = parseDate(t);
  return date == null || start == null ? null : dayOf(date, start);
}

/// Minutes after midnight from "14:30", "2 pm" or "2:30pm".
int? parseTime(String s) {
  final r = RegExp(r'^(\d\d?)(?:[:.](\d\d))?\s*(am|pm)?$')
      .firstMatch(s.trim().toLowerCase().replaceAll('.m.', 'm'));
  if (r == null || r[2] == null && r[3] == null) return null;
  var h = int.parse(r[1]!);
  final m = int.parse(r[2] ?? '0');
  if (r[3] != null) {
    if (h < 1 || h > 12) return null;
    h = h % 12 + (r[3] == 'pm' ? 12 : 0);
  }
  return h > 23 || m > 59 ? null : h * 60 + m;
}

String showTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

/// Minutes from "45 min", "2 hours", "1 h 30 min", "1.5 h" or "3 days".
int? parseLength(String s) {
  final t = s.trim().toLowerCase();
  final part = RegExp(
      r'(\d+(?:\.\d+)?)\s*(minutes?|mins?|m|hours?|hrs?|h|days?|d)(?![a-z])\s*(?:and\s+)?');
  var total = 0.0, at = 0;
  for (final m in part.allMatches(t)) {
    if (m.start != at) return null;
    at = m.end;
    total += double.parse(m[1]!) *
        switch (m[2]![0]) { 'm' => 1, 'h' => 60, _ => 24 * 60 };
  }
  return at == 0 || at != t.length ? null : total.round();
}

String showLength(int minutes) {
  final d = minutes ~/ 1440, h = minutes % 1440 ~/ 60, m = minutes % 60;
  return [
    if (d > 0) '$d ${d == 1 ? 'day' : 'days'}',
    if (h > 0) '$h h',
    if (m > 0 || minutes == 0) '$m min',
  ].join(' ');
}
