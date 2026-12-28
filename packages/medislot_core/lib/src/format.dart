/// Dates and times as people read them. All values are wall-clock times at the clinic.
library;

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// The server sends `2026-12-28T09:30:00+01:00`. The offset is dropped so the app shows clinic time
/// wherever the phone is.
DateTime clinicTime(String iso) => DateTime.parse(iso.substring(0, 19));

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String isoDate(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

String _two(int n) => n.toString().padLeft(2, '0');

String clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String weekday(DateTime d) => _days[d.weekday - 1];
String weekdayShort(DateTime d) => _days[d.weekday - 1].substring(0, 3);
String weekdayName(int index) => _days[index];
String month(DateTime d) => _months[d.month - 1];
String monthShort(DateTime d) => _months[d.month - 1].substring(0, 3);
String longDate(DateTime d) => '${weekday(d)} ${d.day} ${month(d)}';
String shortDate(DateTime d) => '${weekdayShort(d)} ${d.day} ${monthShort(d)}';
String fullDate(DateTime d) => '${d.day} ${month(d)} ${d.year}';

String relativeDay(DateTime d, {DateTime? now}) {
  final diff = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc((now ?? DateTime.now()).year, (now ?? DateTime.now()).month, (now ?? DateTime.now()).day))
      .inDays;
  return switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    > 1 && < 7 => 'In $diff days',
    _ => shortDate(d),
  };
}

/// The same words inside a sentence: "in 2 days", but still "Mon 4 Jan".
String relativeDayInline(DateTime d) {
  final text = relativeDay(d);
  return RegExp('^(Today|Tomorrow|Yesterday|In )').hasMatch(text) ? text[0].toLowerCase() + text.substring(1) : text;
}

String percent(num value) => '${(value * 100).round()}%';

String initials(String name) {
  final parts = name.replaceFirst(RegExp(r'^Dr\.? '), '').trim().split(RegExp(r'\s+'));
  return [parts.first, if (parts.length > 1) parts.last].map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
}

String visitTypeLabel(String type) => switch (type) {
      'first_visit' => 'First visit',
      'check_up' => 'Check-up',
      'procedure' => 'Procedure',
      _ => 'Follow-up',
    };

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';
