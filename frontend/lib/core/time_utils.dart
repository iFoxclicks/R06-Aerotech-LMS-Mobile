/// Accepts "08:30 AM" (timetable slots) and 24h "08:30" (shift period
/// definitions) and returns minutes since midnight, or null.
int? minsOf(String? val) {
  if (val == null) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$', caseSensitive: false)
      .firstMatch(val.trim());
  if (m == null) return null;
  var h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  final suffix = m.group(3)?.toUpperCase();
  if (suffix == 'PM' && h != 12) h += 12;
  if (suffix == 'AM' && h == 12) h = 0;
  return h * 60 + min;
}

/// "13:05" / "01:05 PM" -> "01:05 PM". Falls back to the input.
String to12h(String? val) {
  final mins = minsOf(val);
  if (mins == null) return (val ?? '').trim();
  final h24 = mins ~/ 60;
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  final suffix = h24 >= 12 ? 'PM' : 'AM';
  return '${h12.toString().padLeft(2, '0')}:${(mins % 60).toString().padLeft(2, '0')} $suffix';
}

/// The date the attendance backend treats as "today" for saving and checking
/// student attendance. The server builds it from the UTC date
/// (`new Date().toISOString().slice(0, 10)`), and so does the web app. Using
/// the phone's local date instead puts attendance on the wrong day between
/// midnight and 5:30 AM IST, and the period then never shows as "saved".
String attendanceDateToday() =>
    DateTime.now().toUtc().toIso8601String().substring(0, 10);

/// Local calendar date as yyyy-MM-dd (what the attendance endpoints expect).
String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
