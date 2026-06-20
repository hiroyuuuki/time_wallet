import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/category.dart';
import '../../models/time_entry.dart';
import '../../providers/entries_provider.dart';

/// Confirmation dialog where Enter/Space activates the confirm button
/// and Escape activates cancel.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      // No autofocus on the outer Focus — that would steal focus from FilledButton.
      // onKeyEvent still fires for descendants (Escape handling).
      return Focus(
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.pop(ctx, false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: AlertDialog(
          title: Text(title),
          content: message != null ? Text(message) : null,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              autofocus: true,
              style: destructive
                  ? FilledButton.styleFrom(backgroundColor: cs.error)
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

String? _suggestCategory(DateTime time) {
  final isWeekend =
      time.weekday == DateTime.saturday || time.weekday == DateTime.sunday;
  final h = time.hour;
  if (h >= 23 || h < 6) return 'life_sleep';
  if (isWeekend) {
    if (h >= 7 && h < 9) return 'life_meals';
    if (h >= 12 && h < 13) return 'life_meals';
    if (h >= 19 && h < 21) return 'life_meals';
    return 'hobby';
  } else {
    if (h >= 7 && h < 8) return 'life_commute';
    if (h >= 8 && h < 12) return 'work';
    if (h >= 12 && h < 13) return 'life_meals';
    if (h >= 13 && h < 18) return 'work';
    if (h >= 18 && h < 19) return 'life_commute';
    if (h >= 19 && h < 21) return 'life_meals';
    return 'break_rest';
  }
}

class AddEntrySheet extends StatefulWidget {
  final String userId;
  final DateTime initialStart;
  final DateTime initialEnd;
  final TimeEntry? existingEntry;

  const AddEntrySheet({
    super.key,
    required this.userId,
    required this.initialStart,
    required this.initialEnd,
    this.existingEntry,
  });

  @override
  State<AddEntrySheet> createState() => _AddEntrySheetState();
}

class _AddEntrySheetState extends State<AddEntrySheet> {
  late DateTime _start;
  late DateTime _end;
  String? _selectedCategoryId;
  final _noteController = TextEditingController();
  final _noteFocusNode = FocusNode();
  bool _saving = false;
  bool _isAllDay = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existingEntry;
    _start = e?.startTime ?? roundTo15Minutes(widget.initialStart);
    _end = e?.endTime ?? roundTo15Minutes(widget.initialEnd);
    _selectedCategoryId = e?.categoryId ?? _suggestCategory(_start);
    _noteController.text = e?.note ?? '';
    _isAllDay = e?.isAllDay ?? false;
  }

  @override
  void dispose() {
    _noteController.dispose();
    _noteFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    // Enter anywhere except the note field → save
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        !_noteFocusNode.hasFocus) {
      if (_selectedCategoryId != null && !_saving) {
        _save();
        return KeyEventResult.handled;
      }
    }

    // Escape → close sheet
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }

    // Delete/Backspace → delete existing entry
    if ((event.logicalKey == LogicalKeyboardKey.delete ||
            event.logicalKey == LogicalKeyboardKey.backspace) &&
        widget.existingEntry != null &&
        !_noteFocusNode.hasFocus) {
      _delete();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  String _durationLabel() {
    final d = _end.difference(_start);
    if (d.inMinutes <= 0) return '00時間00分';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return '${h.toString().padLeft(2, '0')}時間${m.toString().padLeft(2, '0')}分';
  }

  String? _selectedLabel() {
    if (_selectedCategoryId == null) return null;
    final cat = findCategory(_selectedCategoryId!);
    if (cat == null) return null;
    if (cat.parentId == null) return cat.name;
    final parent = findCategory(cat.parentId!);
    return parent != null ? '${cat.name}（${parent.name}）' : cat.name;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isEditing = widget.existingEntry != null;

    return Focus(
      onKeyEvent: _handleKey,
      child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isEditing ? '時間を編集' : '時間を記録',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (isEditing)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    color: cs.error,
                    onPressed: _delete,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // All-day toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.event, size: 18),
                const SizedBox(width: 8),
                const Text('終日'),
                const SizedBox(width: 8),
                Switch(
                  value: _isAllDay,
                  onChanged: (v) => setState(() => _isAllDay = v),
                ),
                if (_isAllDay) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_start.month}/${_start.day}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!_isAllDay) ...[
          const SizedBox(height: 8),
          // Time row: [開始] → [終了]  [00時間00分▾]
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: _TimeButton(
                    label: '開始',
                    time: _start,
                    autofocus: true,
                    onChanged: (t) => setState(() {
                      _start = t;
                      if (!_end.isAfter(_start)) {
                        _end = _start.add(const Duration(minutes: 15));
                      }
                    }),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward, size: 20),
                ),
                Expanded(
                  child: _TimeButton(
                    label: '終了',
                    time: _end,
                    onChanged: (t) => setState(() => _end = t),
                  ),
                ),
                const SizedBox(width: 8),
                _DurationButton(
                  label: _durationLabel(),
                  onTap: () => _pickDuration(context),
                ),
              ],
            ),
          ),
          ], // end if (!_isAllDay)
          const SizedBox(height: 8),
          // For all-day: title (note) field appears prominently
          if (_isAllDay)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _noteController,
                focusNode: _noteFocusNode,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'タイトル（旅行、有給、誕生日など）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                textInputAction: TextInputAction.done,
              ),
            ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('カテゴリ', style: Theme.of(context).textTheme.labelLarge),
                if (_selectedLabel() != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    '→ ${_selectedLabel()!}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: cs.primary,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          _buildCategorySelector(),
          const SizedBox(height: 8),
          if (!_isAllDay)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _noteController,
                focusNode: _noteFocusNode,
                decoration: const InputDecoration(
                  labelText: 'メモ（任意）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                maxLines: 2,
              ),
            ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton(
              onPressed: _canSave() && !_saving ? _save : null,
              style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48)),
              child: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('保存'),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    ));
  }

  Widget _buildCategorySelector() {
    final parents = kDefaultCategories.where((c) => c.isParent).toList();
    final selectedCat = _selectedCategoryId != null
        ? findCategory(_selectedCategoryId!)
        : null;
    final selectedParentId = selectedCat?.isParent == true
        ? selectedCat!.id
        : selectedCat?.parentId;

    return SizedBox(
      height: 180,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: parents.length,
        itemBuilder: (context, i) {
          final parent = parents[i];
          final children =
              kDefaultCategories.where((c) => c.parentId == parent.id).toList();
          // Parent is "dimly selected" when its child is selected
          final parentActive = parent.id == selectedParentId;
          final parentExactlySelected = _selectedCategoryId == parent.id;

          return Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CategoryChip(
                  category: parent,
                  selected: parentExactlySelected,
                  dimActive: parentActive && !parentExactlySelected,
                  onTap: () => setState(() => _selectedCategoryId = parent.id),
                ),
                ...children.map(
                  (child) => Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: _CategoryChip(
                      category: child,
                      selected: _selectedCategoryId == child.id,
                      onTap: () => setState(() => _selectedCategoryId = child.id),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickDuration(BuildContext context) async {
    final d = _end.difference(_start);
    final initH = d.inMinutes > 0 ? d.inHours : 0;
    final initM = d.inMinutes > 0 ? d.inMinutes % 60 : 30;

    final result = await showDialog<Duration>(
      context: context,
      builder: (_) => _DurationDialog(hours: initH, minutes: initM),
    );
    if (result != null && mounted) {
      setState(() {
        _end = _start.add(result);
      });
    }
  }

  bool _canSave() {
    if (_selectedCategoryId == null) return false;
    if (_isAllDay && _noteController.text.trim().isEmpty) return false;
    return true;
  }

  Future<void> _save() async {
    if (!_canSave()) return;
    setState(() => _saving = true);
    // For all-day events: store as midnight→midnight of the day
    final dayStart = DateTime(_start.year, _start.month, _start.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    try {
      final entry = TimeEntry(
        id: widget.existingEntry?.id,
        userId: widget.userId,
        startTime: _isAllDay ? dayStart : _start,
        endTime: _isAllDay ? dayEnd : _end,
        categoryId: _selectedCategoryId!,
        note: _noteController.text.trim(),
        isAllDay: _isAllDay,
      );
      if (widget.existingEntry != null) {
        await updateEntry(widget.userId, entry);
      } else {
        await addEntry(widget.userId, entry);
      }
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

  Future<void> _delete() async {
    final entry = widget.existingEntry;
    if (entry?.id == null) return;
    final confirm = await showConfirmDialog(
      context,
      title: '削除の確認',
      message: 'このエントリを削除しますか？',
      confirmLabel: '削除',
      destructive: true,
    );
    if (confirm && mounted) {
      await deleteEntry(widget.userId, entry!.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }
}

// ── Duration Button ──

class _DurationButton extends StatefulWidget {
  final String label;
  final VoidCallback onTap;

  const _DurationButton({required this.label, required this.onTap});

  @override
  State<_DurationButton> createState() => _DurationButtonState();
}

class _DurationButtonState extends State<_DurationButton> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final focused = _focus.hasFocus;
    return Tooltip(
      message: 'Enter / Space で時間設定',
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.space) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: () {
            _focus.requestFocus();
            widget.onTap();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: focused ? cs.primaryContainer : cs.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: focused ? cs.primary : cs.secondary.withValues(alpha: 0.4),
                width: focused ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: focused ? cs.primary : cs.onSecondaryContainer,
                        )),
                const SizedBox(width: 3),
                Icon(Icons.edit_outlined,
                    size: 11,
                    color: focused
                        ? cs.primary.withValues(alpha: 0.7)
                        : cs.onSecondaryContainer.withValues(alpha: 0.6)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Duration Dialog ──

class _DurationDialog extends StatefulWidget {
  final int hours;
  final int minutes;
  const _DurationDialog({required this.hours, required this.minutes});

  @override
  State<_DurationDialog> createState() => _DurationDialogState();
}

class _DurationDialogState extends State<_DurationDialog> {
  late int _h;
  late int _m;
  final _hFocus = FocusNode();
  final _mFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _h = widget.hours;
    _m = widget.minutes;
    _hFocus.addListener(_rebuild);
    _mFocus.addListener(_rebuild);
    WidgetsBinding.instance.addPostFrameCallback(
        (_) { if (mounted) _hFocus.requestFocus(); });
  }

  void _rebuild() => setState(() {});

  @override
  void dispose() {
    _hFocus.removeListener(_rebuild);
    _mFocus.removeListener(_rebuild);
    _hFocus.dispose();
    _mFocus.dispose();
    super.dispose();
  }

  void _adjustH(int delta) => setState(() => _h = (_h + delta).clamp(0, 23));

  // Minutes wrap into hours: 45+15 → next hour, 0-15 → prev hour:45
  void _adjustM(int delta) {
    final slot = _m ~/ 15 + delta;
    if (slot > 3) {
      if (_h < 23) setState(() { _h += 1; _m = 0; });
    } else if (slot < 0) {
      if (_h > 0) setState(() { _h -= 1; _m = 45; });
    } else {
      setState(() => _m = slot * 15);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter:
        if (_h > 0 || _m > 0) {
          Navigator.pop(context, Duration(hours: _h, minutes: _m));
          return KeyEventResult.handled;
        }
      case LogicalKeyboardKey.escape:
      case LogicalKeyboardKey.delete:
        Navigator.pop(context);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.tab:
        (_hFocus.hasFocus ? _mFocus : _hFocus).requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _hFocus.hasFocus ? _adjustH(1) : _adjustM(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _hFocus.hasFocus ? _adjustH(-1) : _adjustM(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        _hFocus.requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        _mFocus.requestFocus();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _confirm() {
    if (_h > 0 || _m > 0) {
      Navigator.pop(context, Duration(hours: _h, minutes: _m));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _onKey,
      child: AlertDialog(
        title: const Text('時間を設定'),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Spinner(
              value: _h,
              label: '時間',
              focusNode: _hFocus,
              onUp: () => _adjustH(1),
              onDown: () => _adjustH(-1),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Text(':',
                  style: Theme.of(context).textTheme.headlineMedium),
            ),
            _Spinner(
              value: _m,
              label: '分',
              focusNode: _mFocus,
              onUp: () => _adjustM(1),
              onDown: () => _adjustM(-1),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル')),
          FilledButton(
            onPressed: (_h == 0 && _m == 0) ? null : _confirm,
            child: const Text('確定'),
          ),
        ],
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  final int value;
  final String label;
  final FocusNode focusNode;
  final VoidCallback onUp;
  final VoidCallback onDown;

  const _Spinner({
    required this.value,
    required this.label,
    required this.focusNode,
    required this.onUp,
    required this.onDown,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final focused = focusNode.hasFocus;
    return Focus(
      focusNode: focusNode,
      child: GestureDetector(
        onTap: focusNode.requestFocus,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.expand_less),
              color: focused ? cs.primary : null,
              onPressed: onUp,
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: focused ? cs.primaryContainer : cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                value.toString().padLeft(2, '0'),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: focused ? cs.primary : cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            Text(label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: focused ? cs.primary : cs.onSurfaceVariant,
                    )),
            IconButton(
              icon: const Icon(Icons.expand_more),
              color: focused ? cs.primary : null,
              onPressed: onDown,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Time Button ──

class _TimeButton extends StatefulWidget {
  final String label;
  final DateTime time;
  final ValueChanged<DateTime> onChanged;
  final bool autofocus;

  const _TimeButton({
    required this.label,
    required this.time,
    required this.onChanged,
    this.autofocus = false,
  });

  @override
  State<_TimeButton> createState() => _TimeButtonState();
}

class _TimeButtonState extends State<_TimeButton> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _adjust(int minutes) {
    final adjusted = widget.time.add(Duration(minutes: minutes));
    widget.onChanged(roundTo15Minutes(adjusted));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final focused = _focusNode.hasFocus;

    return Tooltip(
      message: 'クリックで時刻選択 ／ フォーカス後↑↓で15分調整',
      child: Focus(
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              _adjust(15);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
              _adjust(-15);
              return KeyEventResult.handled;
            }
          }
          if (event is KeyDownEvent) {
            if (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space) {
              _pick(context);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: () {
            _focusNode.requestFocus();
            _pick(context);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(
                color: focused ? cs.primary : cs.outline,
                width: focused ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(8),
              color:
                  focused ? cs.primaryContainer.withValues(alpha: 0.3) : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: focused ? cs.primary : cs.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  DateFormat('HH:mm').format(widget.time),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: focused ? cs.primary : null,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(widget.time),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null && context.mounted) {
      final t = DateTime(widget.time.year, widget.time.month, widget.time.day,
          picked.hour, picked.minute);
      widget.onChanged(roundTo15Minutes(t));
    }
  }
}

// ── Category Chip ──

class _CategoryChip extends StatelessWidget {
  final Category category;
  final bool selected;
  final bool dimActive;
  final VoidCallback onTap;

  const _CategoryChip({
    required this.category,
    required this.selected,
    required this.onTap,
    this.dimActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = category.color;
    Color bg;
    Color fg;
    Color border;
    if (selected) {
      bg = color;
      fg = Colors.white;
      border = color;
    } else if (dimActive) {
      bg = color.withValues(alpha: 0.18);
      fg = color;
      border = color.withValues(alpha: 0.6);
    } else {
      bg = color.withValues(alpha: 0.08);
      fg = color;
      border = color.withValues(alpha: 0.35);
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border, width: selected ? 0 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(category.icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(
              category.name,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight:
                        selected ? FontWeight.bold : FontWeight.normal,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
