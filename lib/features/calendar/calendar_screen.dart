import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/category.dart';
import '../../models/time_entry.dart';
import '../../providers/auth_provider.dart';
import '../../providers/entries_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/japanese_holidays.dart';
import '../timeline/timeline_screen.dart';

// ── Quick-entry parser ─────────────────────────────────────────────────────

class _Parsed {
  final DateTime startTime;
  final DateTime endTime;
  final String categoryId;
  final String note;
  final bool isAllDay;

  const _Parsed({
    required this.startTime,
    required this.endTime,
    required this.categoryId,
    required this.note,
    required this.isAllDay,
  });
}

String? _suggestCat(DateTime t) {
  final isWe = t.weekday == DateTime.saturday || t.weekday == DateTime.sunday;
  final h = t.hour;
  if (h >= 23 || h < 6) return 'life_sleep';
  if (isWe) {
    return (h >= 7 && h < 9) || (h >= 12 && h < 13) || (h >= 19 && h < 21)
        ? 'life_meals'
        : 'hobby';
  }
  if (h >= 7 && h < 8) return 'life_commute';
  if (h >= 8 && h < 12) return 'work';
  if (h >= 12 && h < 13) return 'life_meals';
  if (h >= 13 && h < 18) return 'work';
  if (h >= 18 && h < 19) return 'life_commute';
  if (h >= 19 && h < 21) return 'life_meals';
  return 'break_rest';
}

_Parsed? _parseQuickEntry(String raw, DateTime base) {
  if (raw.trim().isEmpty) return null;
  String text = raw.trim();
  DateTime date = base;

  // ── 1. Date ──────────────────────────────────────────────────────────────
  final dateRe = RegExp(r'^(\d{1,2})[/月](\d{1,2})[日]?\s*');
  var dm = dateRe.firstMatch(text);
  if (dm != null) {
    date = DateTime(base.year, int.parse(dm.group(1)!), int.parse(dm.group(2)!));
    text = text.substring(dm.end);
  } else if (text.startsWith('明後日')) {
    date = base.add(const Duration(days: 2));
    text = text.replaceFirst(RegExp(r'^明後日\s*'), '');
  } else if (text.startsWith('明日')) {
    date = base.add(const Duration(days: 1));
    text = text.replaceFirst(RegExp(r'^明日\s*'), '');
  } else {
    text = text.replaceFirst(RegExp(r'^今日?\s*'), '');
  }

  // ── 2. Start time ─────────────────────────────────────────────────────────
  // Patterns tried in order: 午前/午後、H:MM、H時MM分、HHMM (no colon, e.g. 0900)
  final tRe   = RegExp(r'^(\d{1,2})[：:](\d{2})分?\s*');
  final hRe   = RegExp(r'^(\d{1,2})時(?:(\d{2})分)?\s*');
  final apmRe = RegExp(r'^(午前|午後)(\d{1,2})[時：:](\d{2})?分?\s*');
  // HHMM without colon – not followed by digit/分/時間 to avoid matching durations
  final hmm4Re = RegExp(r'^(\d{1,2})(\d{2})(?!\d|分|時間)\s*');
  DateTime? startTime;

  DateTime? parseHm(RegExpMatch m, {bool applyApm = false, String? ampm}) {
    var h = int.parse(m.group(applyApm ? 2 : 1)!);
    final mn = m.group(applyApm ? 3 : 2) != null
        ? int.parse(m.group(applyApm ? 3 : 2)!)
        : 0;
    if (applyApm && ampm == '午後' && h < 12) h += 12;
    if (h > 23 || mn > 59) return null;
    return DateTime(date.year, date.month, date.day, h, mn);
  }

  var tm = apmRe.firstMatch(text);
  if (tm != null) {
    startTime = parseHm(tm, applyApm: true, ampm: tm.group(1));
    if (startTime != null) text = text.substring(tm.end);
  }
  if (startTime == null) {
    tm = tRe.firstMatch(text);
    if (tm != null) {
      startTime = parseHm(tm);
      if (startTime != null) text = text.substring(tm.end);
    }
  }
  if (startTime == null) {
    tm = hRe.firstMatch(text);
    if (tm != null) {
      final mn = tm.group(2) != null ? int.parse(tm.group(2)!) : 0;
      final h = int.parse(tm.group(1)!);
      if (h <= 23 && mn <= 59) {
        startTime = DateTime(date.year, date.month, date.day, h, mn);
        text = text.substring(tm.end);
      }
    }
  }
  if (startTime == null) {
    // HHMM fallback (e.g. 0900, 1800)
    tm = hmm4Re.firstMatch(text);
    if (tm != null) {
      final h = int.parse(tm.group(1)!);
      final mn = int.parse(tm.group(2)!);
      if (h <= 23 && mn <= 59) {
        startTime = DateTime(date.year, date.month, date.day, h, mn);
        text = text.substring(tm.end);
      }
    }
  }

  // ── 3. Separator ─────────────────────────────────────────────────────────
  text = text.replaceFirst(RegExp(r'^[-−~〜]\s*'), '');

  // ── 4. End time or duration ───────────────────────────────────────────────
  DateTime? endTime;
  final durRe = RegExp(r'^(\d+)時間(?:(\d+)分)?\s*');
  final minRe = RegExp(r'^(\d+)分\s*');

  // Try H:MM end time
  var eTm = tRe.firstMatch(text);
  if (eTm != null) {
    endTime = parseHm(eTm);
    if (endTime != null) text = text.substring(eTm.end);
  }
  // Try HHMM end time (e.g. 1800)
  if (endTime == null) {
    eTm = hmm4Re.firstMatch(text);
    if (eTm != null) {
      final h = int.parse(eTm.group(1)!);
      final mn = int.parse(eTm.group(2)!);
      if (h <= 23 && mn <= 59) {
        endTime = DateTime(date.year, date.month, date.day, h, mn);
        text = text.substring(eTm.end);
      }
    }
  }
  // Try duration patterns
  if (endTime == null) {
    final dm2 = durRe.firstMatch(text);
    if (dm2 != null) {
      final h = int.parse(dm2.group(1)!);
      final mn = dm2.group(2) != null ? int.parse(dm2.group(2)!) : 0;
      if (startTime != null) endTime = startTime.add(Duration(hours: h, minutes: mn));
      text = text.substring(dm2.end);
    } else {
      final mm = minRe.firstMatch(text);
      if (mm != null) {
        final mn = int.parse(mm.group(1)!);
        if (startTime != null) endTime = startTime.add(Duration(minutes: mn));
        text = text.substring(mm.end);
      }
    }
  }
  // Default duration = 1 hour
  if (startTime != null && endTime == null) {
    endTime = startTime.add(const Duration(hours: 1));
  }

  text = text.trim();

  // ── 5. Category ───────────────────────────────────────────────────────────
  String? categoryId;
  String note = '';
  // Longest match first
  final sorted = [...kDefaultCategories]
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final cat in sorted) {
    if (text.contains(cat.name)) {
      categoryId = cat.id;
      note = text.replaceFirst(cat.name, '').trim();
      break;
    }
  }
  if (categoryId == null) {
    note = text;
    categoryId = startTime != null
        ? (_suggestCat(startTime) ?? kDefaultCategories.first.id)
        : 'break_rest';
  }

  final isAllDay = startTime == null;
  final s = startTime ?? DateTime(date.year, date.month, date.day);
  final e = endTime ?? DateTime(date.year, date.month, date.day + 1);

  return _Parsed(
      startTime: s, endTime: e, categoryId: categoryId, note: note, isAllDay: isAllDay);
}

// ── CalendarScreen ────────────────────────────────────────────────────────

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _month;
  final _calFocus = FocusNode();
  double _splitRatio = 0.44;
  double _layoutWidth = 800;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    // Request focus after frame so we win over TimelineScreen's autofocus
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _calFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _calFocus.dispose();
    super.dispose();
  }

  void _selectDate(DateTime d) {
    ref.read(selectedDateProvider.notifier).set(d);
    final nm = DateTime(d.year, d.month);
    if (nm != _month) setState(() => _month = nm);
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;

    // Alt+Shift+N → かんたん入力
    if (isAlt && isShift && event.logicalKey == LogicalKeyboardKey.keyN) {
      _showQuickInput(context);
      return KeyEventResult.handled;
    }

    // Arrow key navigation (no modifier)
    if (!isAlt && !isCtrl && !isShift) {
      final cur = ref.read(selectedDateProvider);
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft:
          _selectDate(cur.subtract(const Duration(days: 1)));
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowRight:
          _selectDate(cur.add(const Duration(days: 1)));
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowUp:
          _selectDate(cur.subtract(const Duration(days: 7)));
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowDown:
          _selectDate(cur.add(const Duration(days: 7)));
          return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  void _showQuickInput(BuildContext context) {
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _QuickEntrySheet(
        userId: uid,
        selectedDate: ref.read(selectedDateProvider),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedDateProvider);
    final entries = ref.watch(entriesForMonthProvider(_month));

    final calPanel = _CalendarPanel(
      month: _month,
      selected: selected,
      entries: entries,
      onSelectDate: (d) {
        _selectDate(d);
        _calFocus.requestFocus();
      },
      onOpenFull: () => ref.read(selectedTabProvider.notifier).select(0),
      onPrevMonth: () =>
          setState(() => _month = DateTime(_month.year, _month.month - 1)),
      onNextMonth: () =>
          setState(() => _month = DateTime(_month.year, _month.month + 1)),
      onToday: () {
        final now = DateTime.now();
        setState(() => _month = DateTime(now.year, now.month));
        _selectDate(now);
        _calFocus.requestFocus();
      },
      onQuickInput: () => _showQuickInput(context),
    );

    return Focus(
      focusNode: _calFocus,
      onKeyEvent: _handleKey,
      child: LayoutBuilder(builder: (ctx, c) {
        _layoutWidth = c.maxWidth;
        final wide = c.maxWidth > 700;
        if (!wide) return calPanel;

        return Row(
          children: [
            SizedBox(width: c.maxWidth * _splitRatio, child: calPanel),
            _ResizeDivider(
              onDelta: (dx) => setState(() {
                _splitRatio =
                    (_splitRatio + dx / _layoutWidth).clamp(0.20, 0.75);
              }),
            ),
            Expanded(child: TimelineScreen(date: selected)),
          ],
        );
      }),
    );
  }
}

// ── Resizable divider ─────────────────────────────────────────────────────

class _ResizeDivider extends StatefulWidget {
  final ValueChanged<double> onDelta;
  const _ResizeDivider({required this.onDelta});

  @override
  State<_ResizeDivider> createState() => _ResizeDividerState();
}

class _ResizeDividerState extends State<_ResizeDivider> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => widget.onDelta(d.delta.dx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 8,
          color: _hovered
              ? cs.primary.withValues(alpha: 0.15)
              : Colors.transparent,
          child: Center(
            child: Container(
              width: _hovered ? 3 : 1,
              color: _hovered ? cs.primary : cs.outlineVariant,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Calendar panel ────────────────────────────────────────────────────────

class _CalendarPanel extends StatelessWidget {
  final DateTime month;
  final DateTime selected;
  final AsyncValue<List<TimeEntry>> entries;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback onOpenFull;
  final VoidCallback onPrevMonth;
  final VoidCallback onNextMonth;
  final VoidCallback onToday;
  final VoidCallback onQuickInput;

  const _CalendarPanel({
    required this.month,
    required this.selected,
    required this.entries,
    required this.onSelectDate,
    required this.onOpenFull,
    required this.onPrevMonth,
    required this.onNextMonth,
    required this.onToday,
    required this.onQuickInput,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Month nav
        Container(
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outlineVariant))),
          child: Row(
            children: [
              IconButton(
                  icon: const Icon(Icons.chevron_left), onPressed: onPrevMonth),
              Expanded(
                child: Text(
                  DateFormat('yyyy年M月', 'ja').format(month),
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                  icon: const Icon(Icons.today),
                  tooltip: '今日',
                  onPressed: onToday),
              IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: onNextMonth),
            ],
          ),
        ),
        // Quick input button
        InkWell(
          onTap: onQuickInput,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: cs.secondaryContainer.withValues(alpha: 0.5),
              border:
                  Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt, size: 15, color: cs.secondary),
                const SizedBox(width: 6),
                Text(
                  '予定をかんたん入力  （例: 13:00- 会議 / 6/9 有給）',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSecondaryContainer,
                      ),
                ),
              ],
            ),
          ),
        ),
        // Day headers
        _DayHeader(),
        // Grid
        Expanded(
          child: entries.when(
            data: (list) => _buildGrid(context, list),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('エラー: $e')),
          ),
        ),
      ],
    );
  }

  Widget _buildGrid(BuildContext context, List<TimeEntry> all) {
    final byDay = <int, List<TimeEntry>>{};
    for (final e in all) {
      byDay.putIfAbsent(e.startTime.day, () => []).add(e);
    }
    final firstDay = DateTime(month.year, month.month);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final startOffset = (firstDay.weekday - 1) % 7;
    final weeks = ((startOffset + daysInMonth) / 7).ceil();

    return LayoutBuilder(builder: (context, c) {
      final cellH = (c.maxHeight / weeks).clamp(58.0, 130.0);
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(3, 0, 3, 3),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisSpacing: 3,
          crossAxisSpacing: 3,
          mainAxisExtent: cellH,
        ),
        itemCount: weeks * 7,
        itemBuilder: (context, i) {
          final dayNum = i - startOffset + 1;
          if (dayNum < 1 || dayNum > daysInMonth) return const SizedBox();
          final date = DateTime(month.year, month.month, dayNum);
          return _DayCell(
            date: date,
            entries: byDay[dayNum] ?? [],
            isSelected: date.year == selected.year &&
                date.month == selected.month &&
                date.day == selected.day,
            onTap: () => onSelectDate(date),
            onDoubleTap: () {
              onSelectDate(date);
              onOpenFull();
            },
          );
        },
      );
    });
  }
}

// ── Day-of-week header ────────────────────────────────────────────────────

class _DayHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const labels = ['月', '火', '水', '木', '金', '土', '日'];
    return Row(
      children: labels.asMap().entries.map((e) {
        final isSat = e.key == 5;
        final isSun = e.key == 6;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Text(
              e.value,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: isSun
                        ? Colors.red.shade400
                        : isSat
                            ? Colors.blue.shade400
                            : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ── Day cell ─────────────────────────────────────────────────────────────

class _DayCell extends StatelessWidget {
  final DateTime date;
  final List<TimeEntry> entries;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  const _DayCell({
    required this.date,
    required this.entries,
    required this.isSelected,
    required this.onTap,
    required this.onDoubleTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final isSat = date.weekday == DateTime.saturday;
    final isSun = date.weekday == DateTime.sunday;
    final holidayName = getHolidayName(date);
    final isHoliday = holidayName != null;
    final redDay = isSun || isHoliday;

    final allDay = entries.where((e) => e.isAllDay).toList();
    final timed = entries.where((e) => !e.isAllDay).toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final shown = [...allDay, ...timed].take(4).toList();
    final overflow = entries.length - shown.length;

    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        decoration: BoxDecoration(
          color: isToday
              ? cs.primaryContainer.withValues(alpha: 0.22)
              : isHoliday
                  ? Colors.red.withValues(alpha: 0.04)
                  : cs.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isSelected
                ? cs.primary
                : isToday
                    ? cs.primary.withValues(alpha: 0.45)
                    : cs.outlineVariant.withValues(alpha: 0.4),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: isToday
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                                color: cs.primary, shape: BoxShape.circle),
                            child: Center(
                              child: Text('${date.day}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                          color: cs.onPrimary,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11)),
                            ),
                          )
                        : Center(
                            child: Text('${date.day}',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                        color: redDay
                                            ? Colors.red.shade400
                                            : isSat
                                                ? Colors.blue.shade400
                                                : cs.onSurface,
                                        fontWeight: FontWeight.w500,
                                        fontSize: 11)),
                          ),
                  ),
                  if (holidayName != null) ...[
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(holidayName,
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                  color: Colors.red.shade400,
                                  fontSize: 8,
                                  height: 1.1),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1),
                    ),
                  ],
                ],
              ),
            ),
            ...shown.map((e) => _EntryRow(entry: e)),
            if (overflow > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text('+$overflow',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 9, color: cs.onSurfaceVariant)),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Entry row ─────────────────────────────────────────────────────────────

class _EntryRow extends StatelessWidget {
  final TimeEntry entry;
  const _EntryRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final cat = findCategory(entry.categoryId);
    final parent =
        cat?.parentId != null ? findCategory(cat!.parentId!) : null;
    final color = cat?.color ?? Colors.grey;

    if (entry.isAllDay) {
      final label = entry.note.isNotEmpty ? entry.note : cat?.name ?? '';
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(children: [
            Icon(Icons.event, size: 8, color: color),
            const SizedBox(width: 2),
            Expanded(
              child: Text(label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 9,
                      color: color,
                      fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
        ),
      );
    }

    final label =
        parent != null ? '${cat!.name}（${parent.name}）' : cat?.name ?? '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      child: Row(children: [
        Container(
          width: 3,
          height: 11,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(1.5)),
        ),
        const SizedBox(width: 3),
        Expanded(
          child: Text(label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 9,
                  color: Theme.of(context).colorScheme.onSurface,
                  height: 1.2),
              overflow: TextOverflow.ellipsis),
        ),
      ]),
    );
  }
}

// ── Quick entry sheet ─────────────────────────────────────────────────────

class _QuickEntrySheet extends StatefulWidget {
  final String userId;
  final DateTime selectedDate;

  const _QuickEntrySheet(
      {required this.userId, required this.selectedDate});

  @override
  State<_QuickEntrySheet> createState() => _QuickEntrySheetState();
}

class _QuickEntrySheetState extends State<_QuickEntrySheet> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  _Parsed? _preview;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onChanged);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onChanged);
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged() {
    setState(() => _preview = _parseQuickEntry(_ctrl.text, widget.selectedDate));
  }

  Future<void> _save() async {
    final p = _preview;
    if (p == null || _saving) return;
    setState(() => _saving = true);
    try {
      final entry = TimeEntry(
        userId: widget.userId,
        startTime: p.startTime,
        endTime: p.endTime,
        categoryId: p.categoryId,
        note: p.note,
        isAllDay: p.isAllDay,
      );
      await addEntry(widget.userId, entry);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存に失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = _preview;

    return Focus(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.enter && p != null) {
          _save();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 10),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                    color: cs.outlineVariant,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(Icons.bolt, color: cs.secondary),
                  const SizedBox(width: 8),
                  Text('予定をかんたん入力',
                      style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                decoration: InputDecoration(
                  hintText: '例: 13:00- 会議　/ 6/9 14:00 30分 仕事　/ 有給',
                  hintStyle: TextStyle(
                      color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                      fontSize: 13),
                  border: const OutlineInputBorder(),
                  suffixIcon: _ctrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => _ctrl.clear(),
                        )
                      : null,
                ),
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
              ),
            ),
            // Preview
            AnimatedSize(
              duration: const Duration(milliseconds: 150),
              child: p != null
                  ? _PreviewCard(parsed: p)
                  : _HintCard(),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('キャンセル'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: p != null && !_saving ? _save : null,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('追加'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  final _Parsed parsed;
  const _PreviewCard({required this.parsed});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cat = findCategory(parsed.categoryId);
    final parent =
        cat?.parentId != null ? findCategory(cat!.parentId!) : null;
    final catLabel =
        parent != null ? '${cat!.name}（${parent.name}）' : cat?.name ?? '';
    final color = cat?.color ?? cs.primary;

    final dateFmt = DateFormat('M/d(E)', 'ja').format(parsed.startTime);
    final timeStr = parsed.isAllDay
        ? '終日'
        : '${DateFormat('HH:mm').format(parsed.startTime)} 〜 ${DateFormat('HH:mm').format(parsed.endTime)}';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$dateFmt　$timeStr',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Row(children: [
                  Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                          color: color, shape: BoxShape.circle)),
                  Text(catLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: color,
                            fontWeight: FontWeight.w600,
                          )),
                  if (parsed.note.isNotEmpty) ...[
                    Text('　',
                        style: Theme.of(context).textTheme.labelSmall),
                    Text(parsed.note,
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('入力例',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.bold,
                  )),
          const SizedBox(height: 4),
          for (final hint in const [
            '13:00- 会議',
            '14:00-15:30 仕事',
            '6/9 13:00 30分 会議',
            '明日 10:00 1時間 ミーティング',
            '有給',
            '誕生日',
          ])
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('・$hint',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                        fontFamily: 'monospace',
                      )),
            ),
        ],
      ),
    );
  }
}
