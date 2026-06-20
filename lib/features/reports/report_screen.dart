import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/category.dart';
import '../../models/time_entry.dart';
import '../../providers/entries_provider.dart';
import '../../utils/japanese_holidays.dart';

enum _Period { week, month }

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  _Period _period = _Period.month;
  late DateTime _anchor;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _anchor = DateTime(now.year, now.month);
  }

  (DateTime, DateTime) get _range {
    if (_period == _Period.week) {
      final d = DateTime(_anchor.year, _anchor.month, _anchor.day);
      final mon = d.subtract(Duration(days: d.weekday - 1));
      return (mon, mon.add(const Duration(days: 7)));
    } else {
      final start = DateTime(_anchor.year, _anchor.month);
      return (start, DateTime(_anchor.year, _anchor.month + 1));
    }
  }

  String get _title {
    if (_period == _Period.week) {
      final (s, e) = _range;
      final end = e.subtract(const Duration(days: 1));
      return s.month == end.month
          ? '${DateFormat('M月d日', 'ja').format(s)}〜${DateFormat('d日', 'ja').format(end)}'
          : '${DateFormat('M/d', 'ja').format(s)}〜${DateFormat('M/d', 'ja').format(end)}';
    }
    return DateFormat('yyyy年M月', 'ja').format(_anchor);
  }

  void _prev() => setState(() {
        _anchor = _period == _Period.week
            ? _anchor.subtract(const Duration(days: 7))
            : DateTime(_anchor.year, _anchor.month - 1);
      });

  void _next() => setState(() {
        _anchor = _period == _Period.week
            ? _anchor.add(const Duration(days: 7))
            : DateTime(_anchor.year, _anchor.month + 1);
      });

  void _goToday() => setState(() {
        final now = DateTime.now();
        _anchor = _period == _Period.week ? now : DateTime(now.year, now.month);
      });

  @override
  Widget build(BuildContext context) {
    final (start, end) = _range;
    final entries = ref.watch(entriesForRangeProvider((start, end)));

    return Scaffold(
      appBar: AppBar(title: const Text('レポート')),
      body: Column(
        children: [
          _PeriodNav(
            title: _title,
            period: _period,
            onPeriodChange: (p) {
              setState(() {
                _period = p;
                _goToday();
              });
            },
            onPrev: _prev,
            onNext: _next,
            onToday: _goToday,
          ),
          Expanded(
            child: entries.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('エラー: $e')),
              data: (list) => _ReportBody(
                entries: list,
                period: _period,
                range: _range,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Period nav ────────────────────────────────────────────────────────────

class _PeriodNav extends StatelessWidget {
  final String title;
  final _Period period;
  final ValueChanged<_Period> onPeriodChange;
  final VoidCallback onPrev, onNext, onToday;

  const _PeriodNav({
    required this.title,
    required this.period,
    required this.onPeriodChange,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant))),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        children: [
          IconButton(
              icon: const Icon(Icons.chevron_left, size: 20),
              onPressed: onPrev,
              visualDensity: VisualDensity.compact),
          Expanded(
            child: GestureDetector(
              onTap: onToday,
              child: Text(title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
            ),
          ),
          IconButton(
              icon: const Icon(Icons.chevron_right, size: 20),
              onPressed: onNext,
              visualDensity: VisualDensity.compact),
          const SizedBox(width: 4),
          SegmentedButton<_Period>(
            segments: const [
              ButtonSegment(value: _Period.week, label: Text('週')),
              ButtonSegment(value: _Period.month, label: Text('月')),
            ],
            selected: {period},
            onSelectionChanged: (s) => onPeriodChange(s.first),
            style: SegmentedButton.styleFrom(
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(fontSize: 12),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Report body ───────────────────────────────────────────────────────────

class _ReportBody extends StatelessWidget {
  final List<TimeEntry> entries;
  final _Period period;
  final (DateTime, DateTime) range;

  const _ReportBody(
      {required this.entries, required this.period, required this.range});

  @override
  Widget build(BuildContext context) {
    final timed = entries.where((e) => !e.isAllDay).toList();

    // Aggregate by category
    final byChild = <String, Duration>{};
    for (final e in timed) {
      byChild.update(e.categoryId, (d) => d + e.duration,
          ifAbsent: () => e.duration);
    }

    // Build parent stats
    final parents = <String, _ParentStat>{};
    for (final entry in byChild.entries) {
      final cat = findCategory(entry.key);
      if (cat == null) continue;
      final pid = cat.parentId ?? cat.id;
      parents.putIfAbsent(pid, () => _ParentStat(pid));
      parents[pid]!.total += entry.value;
      if (cat.parentId != null) {
        parents[pid]!.children.update(entry.key, (d) => d + entry.value,
            ifAbsent: () => entry.value);
      }
    }

    final sorted = parents.values.toList()
      ..sort((a, b) => b.total.compareTo(a.total));

    final totalMin =
        sorted.fold<int>(0, (s, p) => s + p.total.inMinutes);
    final total = Duration(minutes: totalMin);

    if (totalMin == 0) {
      return Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.bar_chart_outlined,
              size: 64,
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant),
          const SizedBox(height: 12),
          Text('この期間に記録はありません',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );
    }

    final slices = sorted.map((s) {
      final cat = findCategory(s.id);
      return _Slice(
          color: cat?.color ?? Colors.grey,
          fraction: s.total.inMinutes / totalMin);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Chart + legend ──────────────────────────────────────────────
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(
              width: 140,
              height: 140,
              child: CustomPaint(
                painter: _DonutPainter(slices: slices),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_fmtDur(total),
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      Text('合計',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: sorted.map((s) {
                  final cat = findCategory(s.id);
                  final pct = s.total.inMinutes * 100 / totalMin;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                              color: cat?.color ?? Colors.grey,
                              shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(cat?.name ?? s.id,
                              style: Theme.of(context).textTheme.labelMedium,
                              overflow: TextOverflow.ellipsis)),
                      Text('${pct.toStringAsFixed(0)}%',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                    ]),
                  );
                }).toList(),
              ),
            ),
          ]),

          // ── Daily bars (week view only) ──────────────────────────────────
          if (period == _Period.week) ...[
            const SizedBox(height: 20),
            Text('日別',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _DailyBars(entries: timed, range: range),
          ],

          // ── Category breakdown ───────────────────────────────────────────
          const SizedBox(height: 20),
          Text('カテゴリ別',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...sorted.expand((s) {
            final cat = findCategory(s.id);
            final pct = s.total.inMinutes * 100 / totalMin;
            final color = cat?.color ?? Colors.grey;

            final childRows = s.children.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            return [
              _CategoryRow(
                icon: cat?.icon ?? Icons.circle,
                color: color,
                name: cat?.name ?? s.id,
                dur: s.total,
                fraction: s.total.inMinutes / totalMin,
                pct: pct,
                indent: 0,
              ),
              ...childRows.map((c) {
                final cc = findCategory(c.key);
                return _CategoryRow(
                  icon: cc?.icon ?? Icons.circle_outlined,
                  color: cc?.color ?? Colors.grey,
                  name: cc?.name ?? c.key,
                  dur: c.value,
                  fraction: c.value.inMinutes / totalMin,
                  pct: c.value.inMinutes * 100 / totalMin,
                  indent: 20,
                );
              }),
            ];
          }),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _fmtDur(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    if (h == 0) return '$m分';
    if (m == 0) return '$h時間';
    return '$h時間$m分';
  }
}

// ── Daily bar chart ───────────────────────────────────────────────────────

class _DailyBars extends StatelessWidget {
  final List<TimeEntry> entries;
  final (DateTime, DateTime) range;

  const _DailyBars({required this.entries, required this.range});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (start, _) = range;
    final days = List.generate(7, (i) => start.add(Duration(days: i)));

    final byDay = <String, int>{};
    for (final e in entries) {
      final k =
          '${e.startTime.year}-${e.startTime.month}-${e.startTime.day}';
      byDay[k] = (byDay[k] ?? 0) + e.durationMinutes;
    }

    final maxMin = byDay.values.fold<int>(0, max);
    if (maxMin == 0) return const SizedBox();

    final now = DateTime.now();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: days.map((d) {
        final k = '${d.year}-${d.month}-${d.day}';
        final totalMin = byDay[k] ?? 0;
        final frac = totalMin / maxMin;
        final isToday = d.year == now.year &&
            d.month == now.month &&
            d.day == now.day;
        final isSun = d.weekday == DateTime.sunday;
        final isSat = d.weekday == DateTime.saturday;
        final holiday = getHolidayName(d);
        final redDay = isSun || holiday != null;

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 72,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut,
                      width: double.infinity,
                      height: max(frac * 72, totalMin > 0 ? 4.0 : 0.0),
                      decoration: BoxDecoration(
                        color: isToday
                            ? cs.primary
                            : cs.primary.withValues(alpha: 0.55),
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(DateFormat('E', 'ja').format(d),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 9,
                        color: redDay
                            ? Colors.red.shade400
                            : isSat
                                ? Colors.blue.shade400
                                : cs.onSurfaceVariant)),
                if (totalMin > 0)
                  Text(
                    totalMin >= 60
                        ? '${(totalMin / 60).toStringAsFixed(1)}h'
                        : '${totalMin}m',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 8, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ── Category row ─────────────────────────────────────────────────────────

class _CategoryRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String name;
  final Duration dur;
  final double fraction;
  final double pct;
  final double indent;

  const _CategoryRow({
    required this.icon,
    required this.color,
    required this.name,
    required this.dur,
    required this.fraction,
    required this.pct,
    required this.indent,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final h = dur.inHours;
    final m = dur.inMinutes % 60;
    final timeStr =
        h > 0 ? '$h時間${m > 0 ? "$m分" : ""}' : '$m分';

    return Padding(
      padding: EdgeInsets.only(left: indent, top: 5, bottom: 5),
      child: Row(children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        SizedBox(
          width: 72,
          child: Text(name,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: cs.onSurface),
              overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: fraction,
              backgroundColor: color.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation(color),
              minHeight: 8,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 60,
          child: Text(timeStr,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onSurface),
              textAlign: TextAlign.right),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 38,
          child: Text('${pct.toStringAsFixed(0)}%',
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.right),
        ),
      ]),
    );
  }
}

// ── Donut chart ───────────────────────────────────────────────────────────

class _Slice {
  final Color color;
  final double fraction;
  const _Slice({required this.color, required this.fraction});
}

class _DonutPainter extends CustomPainter {
  final List<_Slice> slices;
  const _DonutPainter({required this.slices});

  @override
  void paint(Canvas canvas, Size size) {
    const strokeW = 22.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - strokeW / 2;
    double angle = -pi / 2;

    for (final s in slices) {
      if (s.fraction <= 0) continue;
      final sweep = 2 * pi * s.fraction;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        angle + 0.05,
        max(sweep - 0.10, 0.01),
        false,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.butt,
      );
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter o) => o.slices != slices;
}

// ── Data helpers ─────────────────────────────────────────────────────────

class _ParentStat {
  final String id;
  Duration total = Duration.zero;
  final children = <String, Duration>{};
  _ParentStat(this.id);
}
