import 'package:numberinbox_calendar/src/calendar_task.dart';

/// Where the events and tasks of one signed-in account are kept. The host app provides it.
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
    required Duration? reminder,
    List<String> guests = const [],
  });

  /// Changes what is given and leaves the rest.
  Future<void> update(
    String seriesId, {
    String? title,
    String? notes,
    ({DateTime start, DateTime end, bool allDay})? times,
    ({Duration? offset})? reminder,
    ({List<String> added, List<String> removed})? guests,
  });

  /// Every task, done or not.
  Future<List<CalendarTask>> tasks();

  Future<void> addTask({
    required String title,
    required String notes,
    required TaskDue? due,
    required Duration? reminder,
    String? link,
  });

  /// Changes what is given and leaves the rest.
  Future<void> updateTask(
    String id, {
    String? title,
    String? notes,
    ({TaskDue? value})? due,
    ({Duration? offset})? reminder,
    bool? done,
  });

  /// Removes an event or a task. Guests or the organizer of an event are told.
  Future<void> delete(String seriesId);

  /// My answer to someone else's meeting: `accepted`, `tentative` or `declined`.
  Future<void> answer(String seriesId, String status);
}

/// [reason] is written to the log, so it must hold nothing private.
class CalendarFailure implements Exception {
  const CalendarFailure(this.reason);

  final String reason;

  @override
  String toString() => 'CalendarFailure($reason)';
}

/// Someone invited to my event, by phone number. [number] is the whole address
/// of someone who has none here.
class Guest {
  const Guest(this.number, {this.answer});

  final String number;

  /// `accepted`, `tentative`, `declined`, or `needs-action`.
  final String? answer;

  @override
  bool operator ==(Object other) =>
      other is Guest && other.number == number && other.answer == answer;

  @override
  int get hashCode => Object.hash(number, answer);

  @override
  String toString() => 'Guest($number, $answer)';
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
    required this.seriesId,
    this.mine = false,
    this.answer,
    this.hasGuests = false,
    this.guests = const [],
    this.cancelled = false,
    this.reminder,
    this.task,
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

  /// What a change addresses: the whole series of a repeat, else [id].
  final String seriesId;

  /// Made in this account, so it can be changed.
  final bool mine;

  /// My answer, when I am a guest of someone else's meeting.
  final String? answer;

  /// Others hear about a change or a removal.
  final bool hasGuests;

  /// Who is invited, on an event of mine.
  final List<Guest> guests;
  final bool cancelled;

  /// When to remind, counted from [start]: negative is before it. An all-day
  /// event starts at midnight here.
  final Duration? reminder;

  /// The task this is, when it is not an event.
  final CalendarTask? task;
}
