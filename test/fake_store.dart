import 'package:numberinbox_calendar/numberinbox_calendar.dart';

/// Events in memory.
class FakeStore implements CalendarStore {
  final entries = <CalendarEntry>[];
  final ranges = <(DateTime, DateTime)>[];
  bool fails = false;

  final taskList = <CalendarTask>[];
  int _made = 0;

  @override
  Future<List<CalendarTask>> tasks() async {
    if (fails) throw const CalendarFailure('http 500');
    return [...taskList];
  }

  @override
  Future<void> addTask({
    required String title,
    required String notes,
    required TaskDue? due,
    required Duration? reminder,
    String? link,
  }) async {
    if (fails) throw const CalendarFailure('overQuota');
    taskList.add(
      CalendarTask(
        id: 'task${_made++}',
        title: title,
        notes: notes,
        due: due,
        done: false,
        reminder: reminder,
        link: link,
      ),
    );
  }

  @override
  Future<void> updateTask(
    String id, {
    String? title,
    String? notes,
    ({TaskDue? value})? due,
    ({Duration? offset})? reminder,
    bool? done,
  }) async {
    if (fails) throw const CalendarFailure('forbidden');
    final at = taskList.indexWhere((task) => task.id == id);
    final old = taskList[at];
    taskList[at] = CalendarTask(
      id: id,
      title: title ?? old.title,
      notes: notes ?? old.notes,
      due: due == null ? old.due : due.value,
      done: done ?? old.done,
      reminder: reminder == null ? old.reminder : reminder.offset,
      link: old.link,
    );
  }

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
    required Duration? reminder,
    List<String> guests = const [],
  }) async {
    if (fails) throw const CalendarFailure('overQuota');
    invited.add(guests);
    entries.add(
      entry(
        title,
        start,
        end,
        allDay: allDay,
        notes: notes,
        reminder: reminder,
      ),
    );
  }

  /// The reminder of each change that asked for one.
  final reminders = <(String, Duration?)>[];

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

  /// The guests of each new event, and of each change to them.
  final invited = <List<String>>[];
  final guestChanges =
      <(String, ({List<String> added, List<String> removed}))>[];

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
    ({Duration? offset})? reminder,
    ({List<String> added, List<String> removed})? guests,
  }) async {
    await _change();
    if (guests != null) guestChanges.add((seriesId, guests));
    if (reminder != null) reminders.add((seriesId, reminder.offset));
    updates.add((seriesId, title, notes, times));
  }

  @override
  Future<void> delete(String seriesId) async {
    if (!fails) taskList.removeWhere((task) => task.id == seriesId);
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
  List<Guest> guests = const [],
  bool cancelled = false,
  Duration? reminder,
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
  hasGuests: hasGuests || guests.isNotEmpty,
  guests: guests,
  cancelled: cancelled,
  reminder: reminder,
);
