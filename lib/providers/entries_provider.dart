import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/time_entry.dart';
import 'auth_provider.dart';

class SelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => DateTime.now();
  void set(DateTime date) => state = date;
}

final selectedDateProvider =
    NotifierProvider<SelectedDateNotifier, DateTime>(SelectedDateNotifier.new);

final entriesForDateProvider =
    StreamProvider.family<List<TimeEntry>, DateTime>((ref, date) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value([]);

  final start = DateTime(date.year, date.month, date.day);
  final end = start.add(const Duration(days: 1));

  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('entries')
      .where('startTime', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .where('startTime', isLessThan: Timestamp.fromDate(end))
      .orderBy('startTime')
      .snapshots()
      .map((snap) => snap.docs
          .map((d) => TimeEntry.fromFirestore(d.id, d.data()))
          .toList());
});

Future<void> addEntry(String userId, TimeEntry entry) async {
  await FirebaseFirestore.instance
      .collection('users')
      .doc(userId)
      .collection('entries')
      .add(entry.toFirestore());
}

Future<void> updateEntry(String userId, TimeEntry entry) async {
  await FirebaseFirestore.instance
      .collection('users')
      .doc(userId)
      .collection('entries')
      .doc(entry.id)
      .update(entry.toFirestore());
}

final entriesForMonthProvider =
    StreamProvider.family<List<TimeEntry>, DateTime>((ref, month) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value([]);

  final start = DateTime(month.year, month.month);
  final end = DateTime(month.year, month.month + 1);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('entries')
      .where('startTime', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .where('startTime', isLessThan: Timestamp.fromDate(end))
      .orderBy('startTime')
      .snapshots()
      .map((snap) => snap.docs
          .map((d) => TimeEntry.fromFirestore(d.id, d.data()))
          .toList());
});

final entriesForRangeProvider =
    StreamProvider.family<List<TimeEntry>, (DateTime, DateTime)>((ref, range) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value([]);
  final (start, end) = range;
  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('entries')
      .where('startTime', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .where('startTime', isLessThan: Timestamp.fromDate(end))
      .orderBy('startTime')
      .snapshots()
      .map((snap) =>
          snap.docs.map((d) => TimeEntry.fromFirestore(d.id, d.data())).toList());
});

Future<void> deleteEntry(String userId, String entryId) async {
  await FirebaseFirestore.instance
      .collection('users')
      .doc(userId)
      .collection('entries')
      .doc(entryId)
      .delete();
}
