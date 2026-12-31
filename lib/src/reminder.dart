import 'package:flutter/material.dart';

/// What a new timed event reminds with.
const defaultReminder = Duration(minutes: -10);

/// The reminders offered, counted from the start of the event.
List<Duration?> reminderChoices({required bool allDay}) => allDay
    ? const [null, Duration(hours: 9), Duration(hours: -15)]
    : const [
        null,
        Duration.zero,
        Duration(minutes: -5),
        Duration(minutes: -10),
        Duration(minutes: -30),
        Duration(hours: -1),
        Duration(days: -1),
      ];

String describeReminder(
  BuildContext context,
  Duration? offset, {
  required bool allDay,
  bool task = false,
}) {
  if (offset == null) return 'None';
  if (allDay &&
      offset > const Duration(days: -1) &&
      offset < const Duration(days: 1)) {
    // Counted from midnight.
    final time = TimeOfDay.fromDateTime(DateTime(2000, 1, 2).add(offset));
    final words = MaterialLocalizations.of(context).formatTimeOfDay(
      time,
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${offset.isNegative ? 'The day before' : 'On the day'} at $words';
  }
  if (offset == Duration.zero) return task ? 'When it is due' : 'At the start';
  final length = offset.abs();
  final (count, unit) = length.inMinutes % (24 * 60) == 0
      ? (length.inDays, 'day')
      : length.inMinutes % 60 == 0
      ? (length.inHours, 'hour')
      : (length.inMinutes, 'minute');
  final side = offset.isNegative ? 'before' : 'after';
  return '$count $unit${count == 1 ? '' : 's'} $side';
}

class ReminderPicker extends StatelessWidget {
  const ReminderPicker({
    super.key,
    required this.value,
    required this.allDay,
    required this.onChanged,
    this.task = false,
  });

  /// Counted from when a task is due, not from an event's start.
  final bool task;

  final Duration? value;
  final bool allDay;

  /// Null while a change is being saved.
  final ValueChanged<Duration?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = reminderChoices(allDay: allDay);
    // One set by another app stays on offer.
    final offered = [...choices, if (!choices.contains(value)) value];
    return InputDecorator(
      decoration: const InputDecoration(labelText: 'Reminder'),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<Duration?>(
          value: value,
          isDense: true,
          isExpanded: true,
          // Large text needs taller rows.
          itemHeight: null,
          onChanged: onChanged,
          // Without the rows' padding, which the one-line field would cut.
          selectedItemBuilder: (context) => [
            for (final offset in offered)
              Text(
                describeReminder(context, offset, allDay: allDay, task: task),
              ),
          ],
          items: [
            for (final offset in offered)
              DropdownMenuItem(
                value: offset,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    describeReminder(
                      context,
                      offset,
                      allDay: allDay,
                      task: task,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
