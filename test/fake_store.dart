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

  final updates =
      <
        (
          String,
          String?,
          String?,
          ({DateTime start, DateTime end, bool allDay})?,
        )
      >[];
  final deleted = <String>[];
  final answers = <(String, String)>[];

  /// When set, changes wait for it.
  Future<void>? wait;

  Future<void> _change() async {
    await wait;
    if (fails) throw const CalendarFailure('forbidden');
  }

  @override
  Future<void> update(
    String seriesId, {
    String? title,
    String? notes,
    ({DateTime start, DateTime end, bool allDay})? times,
  }) async {
    await _change();
    updates.add((seriesId, title, notes, times));
  }

  @override
  Future<void> delete(String seriesId) async {
    await _change();
    deleted.add(seriesId);
    entries.removeWhere((e) => e.seriesId == seriesId);
  }

  @override
  Future<void> answer(String seriesId, String status) async {
    await _change();
    answers.add((seriesId, status));
  }
}

CalendarEntry entry(
  String title,
  DateTime start,
  DateTime end, {
  bool allDay = false,
  String notes = '',
  String location = '',
  bool repeats = false,
  bool mine = true,
  String? answer,
  bool hasGuests = false,
  bool cancelled = false,
}) => CalendarEntry(
  id: title,
  title: title,
  notes: notes,
  location: location,
  start: start,
  end: end,
  allDay: allDay,
  repeats: repeats,
  seriesId: title,
  mine: mine,
  answer: answer,
  hasGuests: hasGuests,
  cancelled: cancelled,
);
