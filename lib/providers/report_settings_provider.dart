import 'package:flutter_riverpod/flutter_riverpod.dart';

enum MonthlyPeriodType { calendar, weekly }

class ReportSettings {
  final int yearStartMonth;
  final int yearStartDay;
  final MonthlyPeriodType monthlyPeriodType;

  const ReportSettings({
    this.yearStartMonth = 1,
    this.yearStartDay = 1,
    this.monthlyPeriodType = MonthlyPeriodType.calendar,
  });

  ReportSettings copyWith({
    int? yearStartMonth,
    int? yearStartDay,
    MonthlyPeriodType? monthlyPeriodType,
  }) =>
      ReportSettings(
        yearStartMonth: yearStartMonth ?? this.yearStartMonth,
        yearStartDay: yearStartDay ?? this.yearStartDay,
        monthlyPeriodType: monthlyPeriodType ?? this.monthlyPeriodType,
      );
}

class ReportSettingsNotifier extends Notifier<ReportSettings> {
  @override
  ReportSettings build() => const ReportSettings();

  void setYearStart(int month, int day) =>
      state = state.copyWith(yearStartMonth: month, yearStartDay: day);

  void setMonthlyPeriodType(MonthlyPeriodType t) =>
      state = state.copyWith(monthlyPeriodType: t);
}

final reportSettingsProvider =
    NotifierProvider<ReportSettingsNotifier, ReportSettings>(
        ReportSettingsNotifier.new);
