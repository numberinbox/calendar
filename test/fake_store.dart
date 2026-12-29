import 'package:numberinbox_calendar/numberinbox_calendar.dart';

/// Events in memory.
class FakeStore implements CalendarStore {
  final entries = <CalendarEntry>[];
  final ranges = <(DateTime, DateTime)>[];
  bool fails = false;

  @override
  Future<List<CalendarEntry>> events({
    required DateTime from,
    required DateTime to,
  }) async {
    ranges.add((from, to));
    if (fails) throw const CalendarFailure('http 500');
    return [...entries];
  }

  @override
  Future<void> add({
    required String title,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    required String notes,
  }) async {
    if (fails) throw const CalendarFailure('overQuota');
    entries.add(entry(title, start, end, allDay: allDay, notes: notes));
  }
}

CalendarEntry entry(
  String title,
  DateTime start,
  DateTime end, {
  bool allDay = false,
  String notes = '',
  String location = '',
}) => CalendarEntry(
  id: title,
  title: title,
  notes: notes,
  location: location,
  start: start,
  end: end,
  allDay: allDay,
  repeats: false,
);
