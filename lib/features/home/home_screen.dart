import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/auth_provider.dart';
import '../../providers/entries_provider.dart';
import '../../providers/settings_provider.dart';
import '../calendar/calendar_screen.dart';
import '../reports/report_screen.dart';
import '../timeline/add_entry_sheet.dart' show AddEntrySheet;
import '../timeline/timeline_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // ── Global keyboard shortcuts ─────────────────────────────────────────────
  // Uses HardwareKeyboard.addHandler so shortcuts work regardless of focus.

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_globalKeyHandler);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_globalKeyHandler);
    super.dispose();
  }

  bool _globalKeyHandler(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;

    // Alt+1..4 → switch tab
    if (isAlt && !isShift) {
      final tabKeys = {
        LogicalKeyboardKey.digit1: 0,
        LogicalKeyboardKey.digit2: 1,
        LogicalKeyboardKey.digit3: 2,
        LogicalKeyboardKey.digit4: 3,
        LogicalKeyboardKey.numpad1: 0,
        LogicalKeyboardKey.numpad2: 1,
        LogicalKeyboardKey.numpad3: 2,
        LogicalKeyboardKey.numpad4: 3,
      };
      final tab = tabKeys[key];
      if (tab != null && mounted) {
        ref.read(selectedTabProvider.notifier).select(tab);
        return true;
      }
    }

    // Alt+N → new entry for selected date
    if (isAlt && !isShift && key == LogicalKeyboardKey.keyN && mounted) {
      _openNewEntry();
      return true;
    }

    return false;
  }

  void _openNewEntry() {
    if (!mounted) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final date = ref.read(selectedDateProvider);
    final now = DateTime.now();
    final isToday = date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
    // Round down to nearest 15-min slot
    final start = isToday
        ? DateTime(now.year, now.month, now.day, now.hour,
            (now.minute ~/ 15) * 15)
        : DateTime(date.year, date.month, date.day, 9, 0);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddEntrySheet(
        userId: user.uid,
        initialStart: start,
        initialEnd: start.add(const Duration(minutes: 30)),
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final date = ref.watch(selectedDateProvider);
    final tabIndex = ref.watch(selectedTabProvider);

    return Scaffold(
        body: IndexedStack(
          index: tabIndex,
          children: [
            TimelineScreen(date: date),
            const CalendarScreen(),
            const ReportScreen(),
            _SettingsTab(),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabIndex,
          onDestinationSelected: (i) =>
              ref.read(selectedTabProvider.notifier).select(i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.view_timeline_outlined),
              selectedIcon: Icon(Icons.view_timeline),
              label: 'タイムライン',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month),
              label: 'カレンダー',
            ),
            NavigationDestination(
              icon: Icon(Icons.bar_chart_outlined),
              selectedIcon: Icon(Icons.bar_chart),
              label: 'レポート',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: '設定',
            ),
          ],
        ),
    );
  }
}

// ── Settings tab ──────────────────────────────────────────────────────────

class _SettingsTab extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.read(currentUserProvider);
    final range = ref.watch(overviewRangeProvider);
    final hours = List.generate(25, (i) => i);

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(user?.email ?? ''),
            subtitle: const Text('ログイン中'),
          ),
          const Divider(),
          const ListTile(
            dense: true,
            title: Text('全体表示の時間範囲',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text('開始'),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: range.startHour,
                  items: hours
                      .where((h) => h < range.endHour)
                      .map((h) =>
                          DropdownMenuItem(value: h, child: Text('$h:00')))
                      .toList(),
                  onChanged: (h) {
                    if (h != null) {
                      ref.read(overviewRangeProvider.notifier).setStart(h);
                    }
                  },
                ),
                const SizedBox(width: 24),
                const Text('終了'),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: range.endHour,
                  items: hours
                      .where((h) => h > range.startHour)
                      .map((h) =>
                          DropdownMenuItem(value: h, child: Text('$h:00')))
                      .toList(),
                  onChanged: (h) {
                    if (h != null) {
                      ref.read(overviewRangeProvider.notifier).setEnd(h);
                    }
                  },
                ),
              ],
            ),
          ),
          const Divider(),
          // Keyboard shortcuts reference
          const ListTile(
            dense: true,
            title: Text('キーボードショートカット',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ...[
            ('Alt + 1', 'タイムライン'),
            ('Alt + 2', 'カレンダー'),
            ('Alt + 3', 'レポート'),
            ('Alt + 4', '設定'),
            ('Alt + N', '新規エントリ'),
            ('Alt + Shift + N', 'かんたん入力（カレンダー画面）'),
            ('Ctrl + Z', 'アンドゥ（タイムライン）'),
            ('Delete / BS', '選択エントリを削除（タイムライン）'),
            ('↑↓←→', 'カレンダー日付移動'),
          ].map(
            (e) => Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
              child: Row(children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Text(e.$1,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(fontFamily: 'monospace')),
                ),
                const SizedBox(width: 12),
                Text(e.$2,
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('サインアウト'),
            onTap: signOut,
          ),
        ],
      ),
    );
  }
}
