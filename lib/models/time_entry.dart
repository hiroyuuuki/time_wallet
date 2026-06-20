import 'package:cloud_firestore/cloud_firestore.dart';

class TimeEntry {
  final String? id;
  final String userId;
  final DateTime startTime;
  final DateTime endTime;
  final String categoryId;
  final List<String> tags;
  final String note;
  final bool isAllDay;

  const TimeEntry({
    this.id,
    required this.userId,
    required this.startTime,
    required this.endTime,
    required this.categoryId,
    this.tags = const [],
    this.note = '',
    this.isAllDay = false,
  });

  Duration get duration => endTime.difference(startTime);
  int get durationMinutes => duration.inMinutes;

  String get durationLabel {
    if (isAllDay) return '終日';
    final h = duration.inHours;
    final m = duration.inMinutes % 60;
    if (h == 0) return '$m分';
    if (m == 0) return '$h時間';
    return '$h時間$m分';
  }

  Map<String, dynamic> toFirestore() => {
        'userId': userId,
        'startTime': Timestamp.fromDate(startTime),
        'endTime': Timestamp.fromDate(endTime),
        'categoryId': categoryId,
        'tags': tags,
        'note': note,
        'isAllDay': isAllDay,
        'createdAt': FieldValue.serverTimestamp(),
      };

  static TimeEntry fromFirestore(String id, Map<String, dynamic> data) =>
      TimeEntry(
        id: id,
        userId: data['userId'] as String? ?? '',
        startTime: (data['startTime'] as Timestamp).toDate(),
        endTime: (data['endTime'] as Timestamp).toDate(),
        categoryId: data['categoryId'] as String? ?? '',
        tags: List<String>.from(data['tags'] as List? ?? []),
        note: data['note'] as String? ?? '',
        isAllDay: data['isAllDay'] as bool? ?? false,
      );

  TimeEntry copyWith({
    String? id,
    String? userId,
    DateTime? startTime,
    DateTime? endTime,
    String? categoryId,
    List<String>? tags,
    String? note,
    bool? isAllDay,
  }) =>
      TimeEntry(
        id: id ?? this.id,
        userId: userId ?? this.userId,
        startTime: startTime ?? this.startTime,
        endTime: endTime ?? this.endTime,
        categoryId: categoryId ?? this.categoryId,
        tags: tags ?? this.tags,
        note: note ?? this.note,
        isAllDay: isAllDay ?? this.isAllDay,
      );
}

DateTime roundTo15Minutes(DateTime dt) {
  final totalMinutes = dt.hour * 60 + dt.minute;
  final rounded = (totalMinutes / 15).round() * 15;
  final h = (rounded ~/ 60) % 24;
  final m = rounded % 60;
  return DateTime(dt.year, dt.month, dt.day, h, m);
}
