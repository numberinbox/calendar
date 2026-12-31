import 'package:flutter/material.dart';
import 'package:numberinbox_calendar/src/calendar_event.dart';
import 'package:numberinbox_calendar/src/calendar_store.dart';
import 'package:numberinbox_calendar/src/calendar_task.dart';
import 'package:numberinbox_calendar/src/reminder.dart';

/// The tasks by when they are due, the done ones folded away.
class TaskList extends StatelessWidget {
  const TaskList({
    super.key,
    required this.tasks,
    required this.now,
    required this.onOpen,
    required this.onDone,
  });

  final List<CalendarTask> tasks;
  final DateTime now;
  final ValueChanged<CalendarTask> onOpen;
  final void Function(CalendarTask task, bool done) onDone;

  static const _names = {
    TaskGroup.overdue: 'Overdue',
    TaskGroup.today: 'Today',
    TaskGroup.later: 'Later',
    TaskGroup.noDate: 'No date',
    TaskGroup.done: 'Done',
  };

  Widget _row(BuildContext context, CalendarTask task) {
    final due = asEntry(task);
    return ListTile(
      leading: Checkbox(
        value: task.done,
        onChanged: (done) => onDone(task, done ?? false),
      ),
      title: Text(
        task.title.isEmpty ? '(No title)' : task.title,
        style: task.done
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: due == null ? null : Text(describeTime(context, due)),
      onTap: () => onOpen(task),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = groupTasks(tasks, now: now);
    final done = groups.remove(TaskGroup.done);
    return ListView(
      // The last row can be scrolled clear of the button.
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final MapEntry(key: group, value: list) in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              _names[group]!,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final task in list) _row(context, task),
        ],
        if (done != null)
          ExpansionTile(
            title: Text('${_names[TaskGroup.done]} (${done.length})'),
            shape: const Border(),
            children: [for (final task in done) _row(context, task)],
          ),
      ],
    );
  }
}

/// Saves a new task, or changes to [task]. Closes with true when the server
/// holds something new.
class TaskFormPage extends StatefulWidget {
  const TaskFormPage({
    super.key,
    required this.store,
    required this.now,
    this.task,
    this.draft,
    this.openLink,
  });

  final CalendarStore store;
  final DateTime now;

  /// Fills in a new task.
  final TaskDraft? draft;

  /// Opens what a task came from; false when it is gone. Throws
  /// [CalendarFailure] when it cannot tell.
  final Future<bool> Function(String link)? openLink;

  /// The task being changed; null for a new one.
  final CalendarTask? task;

  @override
  State<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends State<TaskFormPage> {
  late final _title = TextEditingController(
    text: widget.task?.title ?? widget.draft?.title,
  );
  late final _notes = TextEditingController(text: widget.task?.notes);

  /// The date and the time of day here, each apart: a task may have no time.
  late DateTime? _date = switch (widget.task?.due) {
    null => null,
    final due when due.allDay => DateTime(
      due.at.year,
      due.at.month,
      due.at.day,
    ),
    final due => DateUtils.dateOnly(due.at.toLocal()),
  };
  late TimeOfDay? _time = switch (widget.task?.due) {
    final due? when !due.allDay => TimeOfDay.fromDateTime(due.at.toLocal()),
    _ => null,
  };

  // Kept apart: the choices for a date and for a time differ.
  late Duration? _timedReminder = _time == null ? null : widget.task?.reminder;
  late Duration? _dayReminder = _time == null ? widget.task?.reminder : null;
  bool _saving = false;
  String? _problem;

  /// Why the link did not open, said on the link itself.
  String? _linkProblem;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  TaskDue? get _due {
    final date = _date;
    if (date == null) return null;
    final time = _time;
    if (time == null) {
      return (at: DateTime.utc(date.year, date.month, date.day), allDay: true);
    }
    return (
      at: DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ).toUtc(),
      allDay: false,
    );
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? DateUtils.dateOnly(widget.now),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime:
          _time ?? TimeOfDay(hour: (widget.now.hour + 1) % 24, minute: 0),
    );
    if (time != null && mounted) setState(() => _time = time);
  }

  /// Runs one change, then closes. Stays, saying so, when the server refuses.
  Future<void> _send(Future<void> Function() change, String problem) async {
    setState(() {
      _saving = true;
      _problem = null;
    });
    try {
      await change();
      if (mounted) Navigator.of(context).pop(true);
    } on CalendarFailure catch (error) {
      debugPrint('Calendar: saving a task failed: $error');
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = problem;
        });
      }
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _problem = 'Add a title.');
      return;
    }
    final notes = _notes.text.trim();
    final due = _due;
    final reminder = due == null
        ? null
        : due.allDay
        ? _dayReminder
        : _timedReminder;
    final old = widget.task;
    await _send(() async {
      if (old == null) {
        await widget.store.addTask(
          title: title,
          notes: notes,
          due: due,
          reminder: reminder,
          link: widget.draft?.link,
        );
        return;
      }
      // Only what changed, so what other apps set stays.
      await widget.store.updateTask(
        old.id,
        title: title == old.title.trim() ? null : title,
        notes: notes == old.notes.trim() ? null : notes,
        due: due == old.due ? null : (value: due),
        reminder: reminder == old.reminder ? null : (offset: reminder),
      );
    }, "Couldn't save the task. Try again.");
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: const Text('Delete this task?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _send(
      () => widget.store.delete(widget.task!.id),
      "Couldn't delete the task. Try again.",
    );
  }

  Future<void> _open(String link, String gone) async {
    setState(() => _linkProblem = null);
    try {
      if (await widget.openLink!(link)) return;
      if (mounted) setState(() => _linkProblem = gone);
    } on CalendarFailure catch (error) {
      debugPrint('Calendar: opening a link failed: $error');
      if (mounted) {
        setState(() => _linkProblem = "Couldn't open it. Try again.");
      }
    }
  }

  /// Where the task came from.
  Widget _source(String link) {
    final (icon, label, gone) = link.startsWith('matrix:')
        ? (
            Icons.chat_bubble_outline,
            'Open chat message',
            'This message is no longer there.',
          )
        : (Icons.mail_outline, 'Open email', 'This email is no longer there.');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      subtitle: switch (_linkProblem) {
        final problem? => Text(
          problem,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        null => null,
      },
      onTap: () => _open(link, gone),
    );
  }

  /// A value that can be picked and taken off again.
  Widget _picked(
    String value,
    VoidCallback pick,
    String remove,
    VoidCallback onRemove,
  ) => Row(
    children: [
      Flexible(
        child: TextButton(onPressed: pick, child: Text(value)),
      ),
      IconButton(
        tooltip: remove,
        onPressed: onRemove,
        icon: const Icon(Icons.close),
      ),
    ],
  );

  Widget _add(String label, VoidCallback pick) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton(onPressed: pick, child: Text(label)),
  );

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final date = _date;
    final time = _time;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.task == null ? 'New task' : 'Edit task'),
        actions: [
          if (widget.task != null)
            IconButton(
              tooltip: 'Delete',
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          if (date == null)
            _add('Add date', _pickDate)
          else ...[
            _picked(
              words.formatMediumDate(date),
              _pickDate,
              'Remove date',
              () => setState(() {
                _date = null;
                _time = null;
              }),
            ),
            if (time == null)
              _add('Add time', _pickTime)
            else
              _picked(
                words.formatTimeOfDay(
                  time,
                  alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                    context,
                  ),
                ),
                _pickTime,
                'Remove time',
                () => setState(() => _time = null),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ReminderPicker(
                value: time == null ? _dayReminder : _timedReminder,
                allDay: time == null,
                task: true,
                onChanged: (value) => setState(
                  () => time == null
                      ? _dayReminder = value
                      : _timedReminder = value,
                ),
              ),
            ),
          ],
          TextField(
            controller: _notes,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'Notes'),
          ),
          if (widget.task?.link case final link? when widget.openLink != null)
            _source(link),
          if (_problem case final problem?)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                problem,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
