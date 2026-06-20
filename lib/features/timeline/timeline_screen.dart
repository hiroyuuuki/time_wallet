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
import 'add_entry_sheet.dart' show AddEntrySheet, showConfirmDialog;

// ── View mode ─────────────────────────────────────────────────────────────

enum _ViewMode { day, threeDays, week }

// ── Undo ──────────────────────────────────────────────────────────────────

sealed class _Undo {}

final class _UndoDelete extends _Undo {
  final TimeEntry entry;
  _UndoDelete(this.entry);
}

final class _UndoUpdate extends _Undo {
  final TimeEntry before;
  _UndoUpdate(this.before);
}

// ── TimelineScreen ────────────────────────────────────────────────────────

class TimelineScreen extends ConsumerStatefulWidget {
  final DateTime date;
  const TimelineScreen({super.key, required this.date});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  late ScrollController _scrollController;
  bool _isOverviewMode = false;
  String? _selectedEntryId;
  final _undoStack = <_Undo>[];
  _ViewMode _viewMode = _ViewMode.day;

  // Drag state
  bool _isDragging = false;
  TimeEntry? _draggingEntry;
  TimeEntry? _dragOriginal;
  double _dragAcc = 0.0;
  double _currentSlotH = 44.0;

  static const double detailSlotH = 44.0;
  static const double labelWidth = 52.0;
  static const double handleH = 14.0;

  double _calcInitialOffset() {
    final now = DateTime.now();
    if (!_isSameDay(widget.date, now)) return 0;
    final m = now.hour * 60 + now.minute;
    return ((m / 15) * detailSlotH - 200).clamp(0.0, double.infinity);
  }

  @override
  void initState() {
    super.initState();
    _scrollController =
        ScrollController(initialScrollOffset: _calcInitialOffset());
  }

  @override
  void didUpdateWidget(TimelineScreen old) {
    super.didUpdateWidget(old);
    if (old.date != widget.date && _scrollController.hasClients) {
      _scrollController.jumpTo(_calcInitialOffset());
      setState(() => _selectedEntryId = null);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  // ── Keyboard ──────────────────────────────────────────────────────────────

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyZ &&
        HardwareKeyboard.instance.isControlPressed) {
      _undo();
      return KeyEventResult.handled;
    }
    if ((event.logicalKey == LogicalKeyboardKey.delete ||
            event.logicalKey == LogicalKeyboardKey.backspace) &&
        _selectedEntryId != null) {
      _deleteSelected();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _deleteSelected() async {
    final id = _selectedEntryId;
    if (id == null) return;
    final entry =
        (ref.read(entriesForDateProvider(widget.date)).asData?.value ?? [])
            .where((e) => e.id == id)
            .firstOrNull;
    if (entry == null) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    final confirm = await showConfirmDialog(
      context,
      title: '削除の確認',
      message: 'このエントリを削除しますか？',
      confirmLabel: '削除',
      destructive: true,
    );
    if (!confirm || !mounted) return;

    _undoStack.add(_UndoDelete(entry));
    setState(() => _selectedEntryId = null);
    await deleteEntry(user.uid, id);
  }

  Future<void> _undo() async {
    if (_undoStack.isEmpty) return;
    final action = _undoStack.removeLast();
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    if (action is _UndoDelete) {
      await addEntry(user.uid, action.entry.copyWith(id: null));
    } else if (action is _UndoUpdate) {
      await updateEntry(user.uid, action.before);
    }
  }

  // ── Drag ─────────────────────────────────────────────────────────────────

  void _startDrag(TimeEntry entry) {
    _draggingEntry = entry;
    _dragOriginal = entry;
    _dragAcc = 0.0;
    setState(() => _isDragging = true);
  }

  Future<void> _moveDrag(double dy, bool isStartHandle) async {
    if (_draggingEntry == null) return;
    _dragAcc += dy;
    final slots = (_dragAcc / _currentSlotH).truncate();
    if (slots == 0) return;
    _dragAcc -= slots * _currentSlotH;
    final minutes = slots * 15;
    final e = _draggingEntry!;
    final TimeEntry updated;
    if (isStartHandle) {
      final ns = e.startTime.add(Duration(minutes: minutes));
      if (!ns.isBefore(e.endTime.subtract(const Duration(minutes: 15)))) {
        return;
      }
      updated = e.copyWith(startTime: ns);
    } else {
      final ne = e.endTime.add(Duration(minutes: minutes));
      if (!ne.isAfter(e.startTime.add(const Duration(minutes: 15)))) return;
      updated = e.copyWith(endTime: ne);
    }
    _draggingEntry = updated;
    final user = ref.read(currentUserProvider);
    if (user != null) await updateEntry(user.uid, updated);
  }

  void _endDrag() {
    if (_dragOriginal != null &&
        _draggingEntry != null &&
        (_dragOriginal!.startTime != _draggingEntry!.startTime ||
            _dragOriginal!.endTime != _draggingEntry!.endTime)) {
      _undoStack.add(_UndoUpdate(_dragOriginal!));
    }
    setState(() {
      _isDragging = false;
      _draggingEntry = null;
      _dragOriginal = null;
    });
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  List<DateTime> _computeDates() {
    final d = DateTime(widget.date.year, widget.date.month, widget.date.day);
    switch (_viewMode) {
      case _ViewMode.day:
        return [d];
      case _ViewMode.threeDays:
        return List.generate(3, (i) => d.add(Duration(days: i)));
      case _ViewMode.week:
        final mon = d.subtract(Duration(days: d.weekday - 1));
        return List.generate(7, (i) => mon.add(Duration(days: i)));
    }
  }

  int get _navStep =>
      _viewMode == _ViewMode.week
          ? 7
          : _viewMode == _ViewMode.threeDays
              ? 3
              : 1;

  String _buildTitle(List<DateTime> dates) {
    if (dates.length == 1) {
      return DateFormat('M月d日(E)', 'ja').format(dates.first);
    }
    final f = dates.first;
    final l = dates.last;
    if (f.month == l.month) {
      return '${DateFormat('M月d日', 'ja').format(f)}〜${DateFormat('d日(E)', 'ja').format(l)}';
    }
    return '${DateFormat('M/d', 'ja').format(f)}〜${DateFormat('M/d(E)', 'ja').format(l)}';
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(entriesForDateProvider(widget.date));
    final now = DateTime.now();
    final isToday = _isSameDay(widget.date, now);
    final dates = _computeDates();

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Scaffold(
        appBar: _buildAppBar(context, dates, isToday),
        body: GestureDetector(
          onTap: () => setState(() => _selectedEntryId = null),
          behavior: HitTestBehavior.translucent,
          child: _viewMode == _ViewMode.day
              ? entries.when(
                  data: (list) => _buildTimeline(context, list, now, isToday),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('エラー: $e')),
                )
              : _MultiDayGrid(
                  dates: dates,
                  onOpenSheet: _openSheet,
                ),
        ),
      ),
    );
  }

  AppBar _buildAppBar(
      BuildContext context, List<DateTime> dates, bool isToday) {
    return AppBar(
      automaticallyImplyLeading: false,
      leading: IconButton(
        icon: const Icon(Icons.chevron_left),
        onPressed: () => ref
            .read(selectedDateProvider.notifier)
            .set(widget.date.subtract(Duration(days: _navStep))),
      ),
      title: Text(_buildTitle(dates),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      actions: [
        if (!isToday && _viewMode == _ViewMode.day)
          TextButton(
            onPressed: () =>
                ref.read(selectedDateProvider.notifier).set(DateTime.now()),
            child: const Text('今日'),
          ),
        // View mode segmented button
        SegmentedButton<_ViewMode>(
          segments: const [
            ButtonSegment(value: _ViewMode.day, label: Text('1日')),
            ButtonSegment(value: _ViewMode.threeDays, label: Text('3日')),
            ButtonSegment(value: _ViewMode.week, label: Text('週')),
          ],
          selected: {_viewMode},
          onSelectionChanged: (s) => setState(() => _viewMode = s.first),
          style: SegmentedButton.styleFrom(
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: const TextStyle(fontSize: 11),
            visualDensity: VisualDensity.compact,
          ),
        ),
        const SizedBox(width: 4),
        if (_viewMode == _ViewMode.day)
          IconButton(
            icon: Icon(_isOverviewMode
                ? Icons.zoom_in_outlined
                : Icons.zoom_out_map_outlined),
            tooltip: _isOverviewMode ? '詳細表示' : '全体表示',
            onPressed: () =>
                setState(() => _isOverviewMode = !_isOverviewMode),
          ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          onPressed: () => ref
              .read(selectedDateProvider.notifier)
              .set(widget.date.add(Duration(days: _navStep))),
        ),
      ],
    );
  }

  // ── Single-day view (existing logic) ─────────────────────────────────────

  Widget _buildTimeline(BuildContext context, List<TimeEntry> list,
      DateTime now, bool isToday) {
    if (_isOverviewMode) {
      final range = ref.read(overviewRangeProvider);
      final s = range.startHour * 4;
      final e = range.endHour * 4;
      return LayoutBuilder(builder: (ctx, c) {
        _currentSlotH = c.maxHeight / (e - s);
        return _buildContent(
            ctx, list, now, isToday, _currentSlotH, true, s, e);
      });
    }
    _currentSlotH = detailSlotH;
    return _buildContent(
        context, list, now, isToday, detailSlotH, false, 0, 96);
  }

  Widget _buildContent(
    BuildContext context,
    List<TimeEntry> entries,
    DateTime now,
    bool isToday,
    double slotH,
    bool overview,
    int startSlot,
    int endSlot,
  ) {
    final allDay = entries.where((e) => e.isAllDay).toList();
    final timed = entries.where((e) => !e.isAllDay).toList();
    final dayStart =
        DateTime(widget.date.year, widget.date.month, widget.date.day);
    return Column(
      children: [
        if (allDay.isNotEmpty) _buildAllDayBanner(context, allDay),
        Expanded(
          child: Stack(
            children: [
              ListView.builder(
                controller: overview ? null : _scrollController,
                physics: (_isDragging || overview)
                    ? const NeverScrollableScrollPhysics()
                    : null,
                itemCount: overview ? (endSlot - startSlot) : 96,
                itemBuilder: (ctx, i) {
                  final idx = overview ? startSlot + i : i;
                  final ss = dayStart.add(Duration(minutes: idx * 15));
                  final se = ss.add(const Duration(minutes: 15));
                  final entry = timed
                      .where((e) =>
                          e.startTime.isBefore(se) && e.endTime.isAfter(ss))
                      .firstOrNull;
                  final isStart = entry != null &&
                      !entry.startTime.isBefore(ss) &&
                      entry.startTime.isBefore(se);
                  final isEnd = entry != null &&
                      entry.endTime.isAfter(ss) &&
                      !entry.endTime.isAfter(se);
                  return _buildSlot(
                      ctx, ss, se, entry, isStart, isEnd, slotH, overview);
                },
              ),
              if (isToday) _buildNowLine(now, slotH, startSlot),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAllDayBanner(BuildContext context, List<TimeEntry> allDay) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: allDay.map((e) {
          final cat = findCategory(e.categoryId);
          final color = cat?.color ?? Colors.grey;
          return GestureDetector(
            onDoubleTap: () => _openSheet(context, e.startTime, e),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.event, size: 12, color: color),
                  const SizedBox(width: 4),
                  Text(
                    e.note.isNotEmpty ? e.note : cat?.name ?? '',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: color, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSlot(
    BuildContext context,
    DateTime ss,
    DateTime se,
    TimeEntry? entry,
    bool isStart,
    bool isEnd,
    double slotH,
    bool overview,
  ) {
    final cs = Theme.of(context).colorScheme;
    final isHour = ss.minute == 0;
    final isHalf = ss.minute == 30;
    final op = isHour ? 1.0 : isHalf ? 0.55 : 0.35;
    final label =
        isHour ? '${ss.hour}:00' : ':${ss.minute.toString().padLeft(2, '0')}';

    return SizedBox(
      height: slotH,
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: (!overview || isHour)
                ? Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Opacity(
                      opacity: op,
                      child: Text(label,
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontSize: overview ? 7 : null,
                              )),
                    ),
                  )
                : null,
          ),
          Container(
            width: 1,
            height: double.infinity,
            color:
                cs.outlineVariant.withValues(alpha: isHour ? 0.8 : op * 0.5),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: entry != null
                ? _buildEntry(context, entry, isStart, isEnd, overview)
                : InkWell(
                    onTap: () => _openSheet(context, ss, null),
                    child: const SizedBox.expand(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntry(
    BuildContext context,
    TimeEntry entry,
    bool isStart,
    bool isEnd,
    bool overview,
  ) {
    final cat = findCategory(entry.categoryId);
    final parent =
        cat?.parentId != null ? findCategory(cat!.parentId!) : null;
    final color = cat?.color ?? Colors.grey;
    final selected = entry.id == _selectedEntryId;

    final box = Container(
      margin: const EdgeInsets.only(right: 8, top: 0.5, bottom: 0.5),
      padding: isStart && !overview
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
          : null,
      decoration: BoxDecoration(
        color: color.withValues(alpha: selected ? 0.22 : 0.12),
        border: Border(
          left:
              BorderSide(color: color, width: selected ? 4 : (overview ? 1.5 : 3)),
        ),
        borderRadius: isStart
            ? const BorderRadius.only(topRight: Radius.circular(4))
            : null,
      ),
      child: !isStart || overview
          ? null
          : Row(children: [
              if (cat != null) ...[
                Icon(cat.icon, size: 13, color: color),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  parent != null
                      ? '${cat!.name}（${parent.name}）'
                      : cat?.name ?? '',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: color, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(entry.durationLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: color.withValues(alpha: 0.8))),
            ]),
    );

    if (overview) {
      return GestureDetector(
        onTap: () => _openSheet(context, entry.startTime, entry),
        child: box,
      );
    }

    final core = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () =>
          setState(() => _selectedEntryId = selected ? null : entry.id),
      onDoubleTap: () => _openSheet(context, entry.startTime, entry),
      child: box,
    );

    if (!selected) return core;

    return Stack(children: [
      core,
      if (isStart)
        Positioned(
          top: 0,
          left: 0,
          right: 8,
          height: handleH,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _startDrag(entry),
            onPointerMove: (e) => _moveDrag(e.delta.dy, true),
            onPointerUp: (_) => _endDrag(),
            child: Container(
              color: color.withValues(alpha: 0.35),
              child: Center(
                  child: Icon(Icons.drag_handle, size: 10, color: color)),
            ),
          ),
        ),
      if (isEnd)
        Positioned(
          bottom: 0,
          left: 0,
          right: 8,
          height: handleH,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _startDrag(entry),
            onPointerMove: (e) => _moveDrag(e.delta.dy, false),
            onPointerUp: (_) => _endDrag(),
            child: Container(
              color: color.withValues(alpha: 0.35),
              child: Center(
                  child: Icon(Icons.drag_handle, size: 10, color: color)),
            ),
          ),
        ),
    ]);
  }

  Widget _buildNowLine(DateTime now, double slotH, int startSlot) {
    final top = ((now.hour * 60 + now.minute) / 15 - startSlot) * slotH;
    if (top < 0) return const SizedBox();
    return Positioned(
      top: top,
      left: labelWidth,
      right: 0,
      child: Row(children: [
        Container(
            width: 10,
            height: 10,
            decoration: const BoxDecoration(
                color: Colors.red, shape: BoxShape.circle)),
        Expanded(child: Container(height: 2, color: Colors.red)),
      ]),
    );
  }

  void _openSheet(BuildContext context, DateTime start, TimeEntry? existing) {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddEntrySheet(
        userId: user.uid,
        initialStart: start,
        initialEnd: start.add(const Duration(minutes: 30)),
        existingEntry: existing,
      ),
    );
  }
}

// ── Multi-day grid ────────────────────────────────────────────────────────

class _MultiDayGrid extends ConsumerStatefulWidget {
  final List<DateTime> dates;
  final void Function(BuildContext, DateTime, TimeEntry?) onOpenSheet;

  const _MultiDayGrid({required this.dates, required this.onOpenSheet});

  @override
  ConsumerState<_MultiDayGrid> createState() => _MultiDayGridState();
}

class _MultiDayGridState extends ConsumerState<_MultiDayGrid> {
  late final ScrollController _scrollCtrl;

  static const double slotH = 16.0;
  static const double labelW = 48.0;
  static const int totalSlots = 96; // 24h × 4 slots/h
  static const double totalH = totalSlots * slotH;

  @override
  void initState() {
    super.initState();
    final startHour = ref.read(overviewRangeProvider).startHour;
    _scrollCtrl = ScrollController(
        initialScrollOffset:
            (startHour * 4 * slotH - 32).clamp(0.0, double.infinity));
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  @override
  Widget build(BuildContext context) {
    final start = widget.dates.first;
    final end = widget.dates.last.add(const Duration(days: 1));
    final allEntries = ref.watch(entriesForRangeProvider((start, end)));
    final now = DateTime.now();

    return allEntries.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('エラー: $e')),
      data: (entries) => _build(context, entries, now),
    );
  }

  Widget _build(
      BuildContext context, List<TimeEntry> allEntries, DateTime now) {
    final byDay = <String, List<TimeEntry>>{
      for (final d in widget.dates) _dayKey(d): [],
    };
    for (final e in allEntries) {
      final k = _dayKey(e.startTime);
      byDay[k]?.add(e);
    }

    return LayoutBuilder(builder: (ctx, c) {
      final colW = (c.maxWidth - labelW) / widget.dates.length;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Day headers (static, not scrollable)
          _DayHeaders(
              dates: widget.dates, colW: colW, labelW: labelW, now: now),
          Divider(
              height: 1,
              color: Theme.of(context)
                  .colorScheme
                  .outlineVariant
                  .withValues(alpha: 0.5)),
          // Time grid + entries
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              child: SizedBox(
                height: totalH,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Time labels
                    SizedBox(
                        width: labelW,
                        height: totalH,
                        child: _TimeLabelsCol(slotH: slotH)),
                    // Day columns
                    ...widget.dates.map((d) {
                      final entries = byDay[_dayKey(d)] ?? [];
                      return _DayColumn(
                        date: d,
                        width: colW,
                        entries: entries,
                        slotH: slotH,
                        now: now,
                        onOpenSheet: (start, entry) =>
                            widget.onOpenSheet(context, start, entry),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

// ── Day headers row ───────────────────────────────────────────────────────

class _DayHeaders extends StatelessWidget {
  final List<DateTime> dates;
  final double colW, labelW;
  final DateTime now;

  const _DayHeaders(
      {required this.dates,
      required this.colW,
      required this.labelW,
      required this.now});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(width: labelW),
        ...dates.map((d) {
          final isToday = d.year == now.year &&
              d.month == now.month &&
              d.day == now.day;
          final isSat = d.weekday == DateTime.saturday;
          final isSun = d.weekday == DateTime.sunday;
          final holiday = getHolidayName(d);
          final dayColor = (isSun || holiday != null)
              ? Colors.red.shade400
              : isSat
                  ? Colors.blue.shade400
                  : cs.onSurface;

          return Container(
            width: colW,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: isToday
                  ? cs.primaryContainer.withValues(alpha: 0.25)
                  : null,
              border: Border(
                  left: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.4))),
            ),
            child: Column(
              children: [
                Text(
                  DateFormat('E', 'ja').format(d),
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: dayColor, fontSize: 10),
                ),
                const SizedBox(height: 2),
                isToday
                    ? Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                            color: cs.primary, shape: BoxShape.circle),
                        child: Center(
                          child: Text('${d.day}',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                      color: cs.onPrimary,
                                      fontWeight: FontWeight.bold)),
                        ),
                      )
                    : Text('${d.day}',
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(
                                color: dayColor,
                                fontWeight: FontWeight.w600)),
                if (holiday != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(holiday,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Colors.red.shade400,
                            fontSize: 8,
                            height: 1.2),
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center),
                  ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

// ── Time labels column ────────────────────────────────────────────────────

class _TimeLabelsCol extends StatelessWidget {
  final double slotH;
  const _TimeLabelsCol({required this.slotH});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const totalH = _MultiDayGridState.totalH;

    return Container(
      height: totalH,
      decoration: BoxDecoration(
        border: Border(
            right: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Stack(
        children: [
          for (int h = 0; h <= 23; h++)
            Positioned(
              top: h * 4 * slotH - 7,
              left: 0,
              right: 4,
              child: Text(
                '$h:00',
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontSize: 9,
                    height: 1),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Single day column ─────────────────────────────────────────────────────

class _DayColumn extends StatelessWidget {
  final DateTime date;
  final double width;
  final List<TimeEntry> entries;
  final double slotH;
  final DateTime now;
  final void Function(DateTime, TimeEntry?) onOpenSheet;

  const _DayColumn({
    required this.date,
    required this.width,
    required this.entries,
    required this.slotH,
    required this.now,
    required this.onOpenSheet,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    const totalH = _MultiDayGridState.totalH;
    const totalSlots = _MultiDayGridState.totalSlots;

    final timed = entries.where((e) => !e.isAllDay).toList();
    final allDay = entries.where((e) => e.isAllDay).toList();

    return SizedBox(
      width: width,
      height: totalH,
      child: Stack(
        children: [
          // Grid background
          Positioned.fill(
            child: CustomPaint(
              painter: _GridPainter(
                  cs: cs, slotH: slotH, isToday: isToday, slots: totalSlots),
            ),
          ),
          // Now line
          if (isToday)
            Positioned(
              top: (now.hour * 60 + now.minute) / 15 * slotH,
              left: 0,
              right: 0,
              child: Row(children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                      color: Colors.red, shape: BoxShape.circle),
                ),
                Expanded(
                    child: Container(height: 2, color: Colors.red)),
              ]),
            ),
          // Timed entries
          ...timed.map((e) => _buildEntryBlock(context, e, width)),
          // All-day chips at top
          if (allDay.isNotEmpty)
            Positioned(
              top: 2,
              left: 2,
              right: 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: allDay.map((e) {
                  final cat = findCategory(e.categoryId);
                  final color = cat?.color ?? Colors.grey;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 2),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(3),
                      border:
                          Border.all(color: color.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      e.note.isNotEmpty ? e.note : cat?.name ?? '終日',
                      style: TextStyle(
                          fontSize: 8,
                          color: color,
                          fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
              ),
            ),
          // Tap to add (transparent overlay)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (d) {
                final slot = (d.localPosition.dy / slotH).floor();
                final start = date.add(Duration(minutes: slot * 15));
                onOpenSheet(start, null);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryBlock(
      BuildContext context, TimeEntry e, double colW) {
    final cat = findCategory(e.categoryId);
    final color = cat?.color ?? Colors.grey;
    final startMin = e.startTime.hour * 60 + e.startTime.minute;
    final durMin = e.durationMinutes.clamp(15, 24 * 60);
    final top = startMin / 15 * slotH;
    const maxH = _MultiDayGridState.totalH;
    final height = (durMin / 15 * slotH).clamp(slotH, maxH - top);
    final showText = height >= slotH * 2 && colW > 30;

    return Positioned(
      top: top,
      left: 1,
      right: 2,
      height: height,
      child: GestureDetector(
        onTap: () => onOpenSheet(e.startTime, e),
        child: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            border: Border(left: BorderSide(color: color, width: 3)),
            borderRadius:
                const BorderRadius.only(topRight: Radius.circular(3)),
          ),
          padding: const EdgeInsets.only(left: 4, top: 1),
          child: showText
              ? Text(
                  cat?.name ?? '',
                  style: TextStyle(
                    fontSize: colW > 80 ? 10.0 : 8.5,
                    color: color,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: height >= slotH * 4 ? 2 : 1,
                )
              : null,
        ),
      ),
    );
  }
}

// ── Grid background painter ───────────────────────────────────────────────

class _GridPainter extends CustomPainter {
  final ColorScheme cs;
  final double slotH;
  final bool isToday;
  final int slots;

  const _GridPainter(
      {required this.cs,
      required this.slotH,
      required this.isToday,
      required this.slots});

  @override
  void paint(Canvas canvas, Size size) {
    if (isToday) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = cs.primary.withValues(alpha: 0.03),
      );
    }

    final hourPaint = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final halfPaint = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.25)
      ..strokeWidth = 0.5;
    final borderPaint = Paint()
      ..color = cs.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 1;

    // Left border
    canvas.drawLine(Offset.zero, Offset(0, size.height), borderPaint);

    // Horizontal grid lines
    for (int s = 0; s <= slots; s++) {
      final y = s * slotH;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        s % 4 == 0 ? hourPaint : halfPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.isToday != isToday || old.slotH != slotH || old.cs != old.cs;
}
