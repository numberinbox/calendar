/// Where the events of one signed-in account are kept. The host app provides it.
///
/// Its methods throw [CalendarFailure] when they do not succeed.
abstract interface class CalendarStore {
  /// Events between two UTC instants, with repeats as separate entries.
  Future<List<CalendarEntry>> events({
    required DateTime from,
    required DateTime to,
  });

  /// An all-day event uses only the dates of [start] and of [end], the day
  /// after its last.
  Future<void> add({
    required String title,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    required String notes,
  });
}

/// [reason] is written to the log, so it must hold nothing private.
class CalendarFailure implements Exception {
  const CalendarFailure(this.reason);

  final String reason;

  @override
  String toString() => 'CalendarFailure($reason)';
}

class CalendarEntry {
  const CalendarEntry({
    required this.id,
    required this.title,
    required this.notes,
    required this.location,
    required this.start,
    required this.end,
    required this.allDay,
    required this.repeats,
  });

  final String id;
  final String title;
  final String notes;
  final String location;

  /// UTC instants. An all-day event is dates instead: midnight UTC of its first
  /// day and of the day after its last, in every time zone.
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final bool repeats;
}
