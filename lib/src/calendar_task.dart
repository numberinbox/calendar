import 'package:numberinbox_calendar/src/calendar_store.dart';

/// When a task is due: a UTC instant, or for a date alone midnight UTC of it.
typedef TaskDue = ({DateTime at, bool allDay});

/// A task not saved yet, made from an email or a chat message.
typedef TaskDraft = ({String title, String link});

/// Whether [link] names an email or a chat message of this app. A task can be
/// given any link elsewhere; no other is ever opened.
bool isAppLink(String link) =>
    link.startsWith('numberinbox:email/') || link.startsWith('matrix:roomid/');

class CalendarTask {
  const CalendarTask({
    required this.id,
    required this.title,
    required this.notes,
    required this.due,
    required this.done,
    this.reminder,
    this.link,
  });

  final String id;
  final String title;
  final String notes;
  final TaskDue? due;
  final bool done;

  /// When to remind, counted from [due]: negative is before it. A date alone
  /// counts from its midnight here.
  final Duration? reminder;

  /// The email or chat message it came from.
  final String? link;
}

/// How a dated task stands in the calendar and reminds; null without a date.
CalendarEntry? asEntry(CalendarTask task) {
  final due = task.due;
  if (due == null) return null;
  return CalendarEntry(
    id: task.id,
    title: task.title,
    notes: task.notes,
    location: '',
    start: due.at,
    end: due.at.add(
      due.allDay ? const Duration(days: 1) : const Duration(minutes: 30),
    ),
    allDay: due.allDay,
    repeats: false,
    seriesId: task.id,
    reminder: task.done ? null : task.reminder,
    task: task,
  );
}

/// Where a task is listed, in the order shown.
enum TaskGroup { overdue, today, later, noDate, done }

/// [tasks] by group, soonest first; groups without any are left out.
Map<TaskGroup, List<CalendarTask>> groupTasks(
  Iterable<CalendarTask> tasks, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final groups = {
    for (final group in TaskGroup.values) group: <CalendarTask>[],
  };
  // A date as it is, or the time on the clock here.
  DateTime? when(CalendarTask task) {
    final due = task.due;
    if (due == null) return null;
    return due.allDay
        ? DateTime(due.at.year, due.at.month, due.at.day)
        : due.at.toLocal();
  }

  TaskGroup groupOf(CalendarTask task) {
    if (task.done) return TaskGroup.done;
    final at = when(task);
    if (at == null) return TaskGroup.noDate;
    if (at.isBefore(task.due!.allDay ? today : now)) return TaskGroup.overdue;
    final day = DateTime(at.year, at.month, at.day);
    return day == today ? TaskGroup.today : TaskGroup.later;
  }

  for (final task in tasks) {
    groups[groupOf(task)]!.add(task);
  }
  final last = DateTime(9999);
  for (final list in groups.values) {
    list.sort((a, b) {
      final byTime = (when(a) ?? last).compareTo(when(b) ?? last);
      return byTime != 0 ? byTime : a.title.compareTo(b.title);
    });
  }
  return groups..removeWhere((_, list) => list.isEmpty);
}
