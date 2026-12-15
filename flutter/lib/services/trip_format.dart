/// Date and duration wording for trips, shared by Home, History and
/// Trip Summary.
library;

import '../l10n/tr.dart';

const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _two(int n) => n.toString().padLeft(2, '0');

/// "08:42"
String clockText(DateTime? t) => t == null ? '--:--' : '${_two(t.hour)}:${_two(t.minute)}';

/// "Today" · "Yesterday" · "Mon 19 Oct" (· year when it isn't this year)
String dayText(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(t.year, t.month, t.day)).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Yesterday');
  final year = t.year == now.year ? '' : ' ${t.year}';
  return '${tr(_shortDays[t.weekday - 1])} ${t.day} ${tr(_months[t.month - 1])}$year';
}

/// "Today, 08:42" · "Yesterday, 17:10" · "Mon 19 Oct, 07:55"
String tripWhen(DateTime? t) => t == null ? tr('Trip') : '${dayText(t)}${AppLanguage.isArabic ? '،' : ','} ${clockText(t)}';

/// "Today, 08:12 – 09:04"
String tripSpan(DateTime? start, DateTime? end) {
  if (start == null) return tr('Trip');
  return end == null ? '${tripWhen(start)} – ${tr('now')}' : '${tripWhen(start)} – ${clockText(end)}';
}

/// "38 min" · "1 h 12 min"
String durationText(Duration d) {
  final m = d.inMinutes;
  if (m < 1) return tr('< 1 min');
  if (m < 60) return tr('{n} min', {'n': m});
  final rest = m % 60;
  return rest == 0 ? tr('{n} h', {'n': m ~/ 60}) : tr('{h} h {m} min', {'h': m ~/ 60, 'm': rest});
}

/// "00:38:12"
String durationClock(Duration d) =>
    '${_two(d.inHours)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';
