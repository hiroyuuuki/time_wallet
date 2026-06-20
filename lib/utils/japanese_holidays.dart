// Japanese public holiday calculator (2000–2099)
// Covers: fixed holidays, Happy Monday system, equinoxes,
// 振替休日 (substitute), 国民の休日 (sandwiched)

final _cache = <int, Map<DateTime, String>>{};

Map<DateTime, String> japaneseHolidaysForYear(int year) =>
    _cache.putIfAbsent(year, () => _compute(year));

bool isJapaneseHoliday(DateTime date) {
  final d = DateTime(date.year, date.month, date.day);
  return japaneseHolidaysForYear(date.year).containsKey(d);
}

String? getHolidayName(DateTime date) {
  final d = DateTime(date.year, date.month, date.day);
  return japaneseHolidaysForYear(date.year)[d];
}

// ── Internal computation ───────────────────────────────────────────────────

Map<DateTime, String> _compute(int year) {
  final h = <DateTime, String>{};

  void add(int m, int d, String name) => h[DateTime(year, m, d)] = name;

  void addNthMonday(int m, int n, String name) {
    final first = DateTime(year, m, 1);
    final daysToMon = (8 - first.weekday) % 7;
    h[first.add(Duration(days: daysToMon + (n - 1) * 7))] = name;
  }

  // Fixed-date holidays
  add(1, 1, '元日');
  add(2, 11, '建国記念の日');
  if (year >= 2020) {
    add(2, 23, '天皇誕生日');
  } else if (year >= 1989) {
    add(12, 23, '天皇誕生日');
  }
  add(4, 29, year >= 2007 ? '昭和の日' : '緑の日');
  add(5, 3, '憲法記念日');
  add(5, 4, year >= 2007 ? 'みどりの日' : (year >= 1986 ? '国民の休日' : 'みどりの日'));
  add(5, 5, 'こどもの日');
  if (year >= 2016) add(8, 11, '山の日');
  add(11, 3, '文化の日');
  add(11, 23, '勤労感謝の日');

  // Spring / autumnal equinox (formula valid 1980–2099)
  add(3, _vernal(year), '春分の日');
  add(9, _autumnal(year), '秋分の日');

  // Happy Monday system (成人の日 since 2000, others since 2003)
  if (year >= 2000) {
    addNthMonday(1, 2, '成人の日');
  } else {
    add(1, 15, '成人の日');
  }
  if (year >= 2003) {
    addNthMonday(7, 3, '海の日');
    addNthMonday(9, 3, '敬老の日');
    addNthMonday(10, 2, year >= 2020 ? 'スポーツの日' : '体育の日');
  } else {
    add(7, 20, '海の日');
    add(9, 15, '敬老の日');
    add(10, 10, '体育の日');
  }

  // 振替休日 – if a holiday falls on Sunday, next non-holiday weekday is off
  final subs = <DateTime, String>{};
  for (final entry in h.entries) {
    if (entry.key.weekday == DateTime.sunday) {
      var sub = entry.key.add(const Duration(days: 1));
      while (h.containsKey(sub) || subs.containsKey(sub)) {
        sub = sub.add(const Duration(days: 1));
      }
      subs[sub] = '振替休日';
    }
  }
  h.addAll(subs);

  // 国民の休日 – weekday sandwiched between two holidays
  final sandwiched = <DateTime, String>{};
  final sorted = h.keys.toList()..sort();
  for (int i = 0; i < sorted.length - 1; i++) {
    final a = sorted[i];
    final b = sorted[i + 1];
    if (b.difference(a).inDays == 2) {
      final mid = a.add(const Duration(days: 1));
      if (mid.weekday != DateTime.saturday &&
          mid.weekday != DateTime.sunday &&
          !h.containsKey(mid)) {
        sandwiched[mid] = '国民の休日';
      }
    }
  }
  h.addAll(sandwiched);

  return h;
}

// Vernal equinox day in March (formula for 1980–2099)
int _vernal(int year) {
  final y = year - 1980;
  return (20.8431 + 0.242194 * y).floor() - (y ~/ 4);
}

// Autumnal equinox day in September (formula for 1980–2099)
int _autumnal(int year) {
  final y = year - 1980;
  return (23.2488 + 0.242194 * y).floor() - (y ~/ 4);
}
