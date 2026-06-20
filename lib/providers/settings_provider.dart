import 'package:flutter_riverpod/flutter_riverpod.dart';

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void select(int i) => state = i;
}

final selectedTabProvider =
    NotifierProvider<SelectedTabNotifier, int>(SelectedTabNotifier.new);

class OverviewRange {
  final int startHour;
  final int endHour;
  const OverviewRange({this.startHour = 8, this.endHour = 20});
}

class OverviewRangeNotifier extends Notifier<OverviewRange> {
  @override
  OverviewRange build() => const OverviewRange();
  void setStart(int h) =>
      state = OverviewRange(startHour: h, endHour: state.endHour);
  void setEnd(int h) =>
      state = OverviewRange(startHour: state.startHour, endHour: h);
}

final overviewRangeProvider =
    NotifierProvider<OverviewRangeNotifier, OverviewRange>(
        OverviewRangeNotifier.new);
