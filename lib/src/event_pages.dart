import 'package:flutter/material.dart';
import 'package:numberinbox_calendar/src/calendar_event.dart';
import 'package:numberinbox_calendar/src/calendar_store.dart';
import 'package:numberinbox_calendar/src/guest_picker.dart';
import 'package:numberinbox_calendar/src/phone_book.dart';
import 'package:numberinbox_calendar/src/reminder.dart';

class EventDetailsPage extends StatefulWidget {
  const EventDetailsPage({
    super.key,
    required this.event,
    required this.store,
    required this.onChanged,
    this.phoneBook,
  });

  final PhoneBook? phoneBook;
  final AppEvent event;
  final CalendarStore store;

  /// Called after the event changed on the server.
  final VoidCallback onChanged;

  @override
  State<EventDetailsPage> createState() => _EventDetailsPageState();
}

class _EventDetailsPageState extends State<EventDetailsPage> {
  late String? _answer = widget.event.entry.answer;
  late Duration? _reminder = widget.event.entry.reminder;
  bool _busy = false;
  String? _problem;

  Map<String, String> _names = const {};

  CalendarEntry get _entry => widget.event.entry;

  @override
  void initState() {
    super.initState();
    final book = widget.phoneBook;
    if (book != null && _entry.guests.isNotEmpty) {
      book.names().then((names) {
        if (mounted) setState(() => _names = names);
      });
    }
  }

  static String _answerOf(Guest guest) => switch (guest.answer) {
    'accepted' => 'Yes',
    'tentative' => 'Maybe',
    'declined' => 'No',
    _ => 'No answer yet',
  };

  Future<void> _edit() async {
    final entry = _entry;
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => EventFormPage(
          now: entry.start.toLocal(),
          entry: entry,
          phoneBook: widget.phoneBook,
          save:
              ({
                required title,
                required start,
                required end,
                required allDay,
                required notes,
                required reminder,
                required guests,
              }) async {
                final renamed = title != entry.title.trim() ? title : null;
                final renoted = notes != entry.notes.trim() ? notes : null;
                final times =
                    entry.repeats || _sameTimes(entry, start, end, allDay)
                    ? null
                    : (start: start, end: end, allDay: allDay);
                final reminded = reminder != entry.reminder
                    ? (offset: reminder)
                    : null;
                final before = [for (final guest in entry.guests) guest.number];
                final added = [...guests.where((g) => !before.contains(g))];
                final removed = [...before.where((g) => !guests.contains(g))];
                final invited = added.isEmpty && removed.isEmpty
                    ? null
                    : (added: added, removed: removed);
                if (renamed == null &&
                    renoted == null &&
                    times == null &&
                    reminded == null &&
                    invited == null) {
                  return;
                }
                await widget.store.update(
                  entry.seriesId,
                  title: renamed,
                  notes: renoted,
                  times: times,
                  reminder: reminded,
                  guests: invited,
                );
                widget.onChanged();
              },
        ),
      ),
    );
    if (saved == true && mounted) Navigator.of(context).pop();
  }

  static bool _sameTimes(
    CalendarEntry entry,
    DateTime start,
    DateTime end,
    bool allDay,
  ) {
    if (allDay != entry.allDay) return false;
    return allDay
        ? DateUtils.isSameDay(start, entry.start) &&
              DateUtils.isSameDay(end, entry.end)
        : start.isAtSameMomentAs(entry.start) &&
              end.isAtSameMomentAs(entry.end);
  }

  /// Runs one change at a time. False when the server did not take it.
  Future<bool> _send(Future<void> Function() change, String problem) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await change();
      widget.onChanged();
      if (mounted) setState(() => _busy = false);
      return true;
    } on CalendarFailure catch (error) {
      debugPrint('Calendar: change failed: $error');
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = problem;
        });
      }
      return false;
    }
  }

  Future<void> _remind(Duration? offset) async {
    final before = _reminder;
    setState(() => _reminder = offset);
    final saved = await _send(
      () => widget.store.update(_entry.seriesId, reminder: (offset: offset)),
      "Couldn't save the reminder. Try again.",
    );
    if (!saved && mounted) setState(() => _reminder = before);
  }

  Future<void> _respond(String answer) async {
    final before = _answer;
    setState(() => _answer = answer);
    final sent = await _send(
      () => widget.store.answer(_entry.seriesId, answer),
      "Couldn't send your answer. Try again.",
    );
    if (!mounted) return;
    if (!sent) {
      setState(() => _answer = before);
    } else if (!_entry.allDay &&
        _reminder == null &&
        _attending(answer) &&
        !_attending(before)) {
      // The store sets one with this answer.
      setState(() => _reminder = defaultReminder);
    }
  }

  static bool _attending(String? answer) =>
      answer == 'accepted' || answer == 'tentative';

  Future<void> _remove() async {
    final entry = _entry;
    final verb = entry.mine ? 'Delete' : 'Remove';
    final what = entry.mine ? 'event' : 'meeting';
    final organizerHears =
        !entry.cancelled && _answer != null && _answer != 'declined';
    final told = entry.mine
        ? (entry.hasGuests ? 'Guests will be told it is cancelled.' : null)
        : (organizerHears ? 'The organizer will be told you declined.' : null);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          entry.repeats
              ? '$verb all repeats of this $what?'
              : '$verb this $what?',
        ),
        content: told == null ? null : Text(told),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Removing an unanswered meeting tells its organizer nothing by itself.
    final unanswered = organizerHears && _answer == 'needs-action';
    final removed = await _send(() async {
      if (unanswered) {
        await widget.store.answer(entry.seriesId, 'declined');
      }
      await widget.store.delete(entry.seriesId);
    }, "Couldn't remove the event. Try again.");
    if (removed && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final why = entry.cancelled
        ? 'Cancelled'
        : _answer == 'declined'
        ? 'Declined'
        : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Event'),
        actions: [
          if (entry.mine) ...[
            IconButton(
              tooltip: 'Edit',
              onPressed: _busy ? null : _edit,
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: _busy ? null : _remove,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.event.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              decoration: why == null ? null : TextDecoration.lineThrough,
            ),
          ),
          if (why != null) Text(why),
          const SizedBox(height: 8),
          Text(describeTime(context, entry)),
          if (entry.repeats) const Text('Repeats'),
          if (entry.mine && entry.reminder != null)
            Text(
              'Reminder: '
              '${describeReminder(context, entry.reminder, allDay: entry.allDay)}',
            ),
          if (entry.location.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(entry.location),
          ],
          if (entry.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(entry.notes),
          ],
          if (entry.guests.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Guests', style: Theme.of(context).textTheme.titleSmall),
            for (final guest in entry.guests)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: _GuestName(guest.number, _names),
                subtitle: Text(_answerOf(guest)),
              ),
          ],
          if (!entry.mine) ...[
            const SizedBox(height: 24),
            if (_answer != null && !entry.cancelled) ...[
              const Text('Attending?'),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                emptySelectionAllowed: true,
                segments: const [
                  ButtonSegment(value: 'accepted', label: WholeWord('Yes')),
                  ButtonSegment(value: 'tentative', label: WholeWord('Maybe')),
                  ButtonSegment(value: 'declined', label: WholeWord('No')),
                ],
                selected: {
                  if (const [
                    'accepted',
                    'tentative',
                    'declined',
                  ].contains(_answer))
                    _answer!,
                },
                onSelectionChanged: _busy
                    ? null
                    : (selected) {
                        // Tapping the answer already given clears it.
                        if (selected.isNotEmpty) _respond(selected.single);
                      },
              ),
              const SizedBox(height: 8),
            ],
            if (!entry.cancelled) ...[
              ReminderPicker(
                value: _reminder,
                allDay: entry.allDay,
                onChanged: _busy ? null : _remind,
              ),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _busy ? null : _remove,
                child: const Text('Remove'),
              ),
            ),
          ],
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

/// Saves a new event, or changes to [entry], and closes with true.
class EventFormPage extends StatefulWidget {
  const EventFormPage({
    super.key,
    required this.save,
    required this.now,
    this.entry,
    this.phoneBook,
  });

  /// Without it there are no guests to choose.
  final PhoneBook? phoneBook;

  /// The event being changed; null for a new one.
  final CalendarEntry? entry;

  final Future<void> Function({
    required String title,
    required DateTime start,
    required DateTime end,
    required bool allDay,
    required String notes,
    required Duration? reminder,
    required List<String> guests,
  })
  save;
  final DateTime now;

  @override
  State<EventFormPage> createState() => _EventFormPageState();
}

class _EventFormPageState extends State<EventFormPage> {
  late final _title = TextEditingController(text: widget.entry?.title);
  late final _notes = TextEditingController(text: widget.entry?.notes);
  late DateTime _start;
  late DateTime _end;
  late bool _allDay = widget.entry?.allDay ?? false;
  bool _saving = false;
  String? _problem;

  /// Invited, by number.
  late final _guests = [for (final guest in _invited) guest.number];
  Map<String, String> _names = const {};

  List<Guest> get _invited => widget.entry?.guests ?? const [];

  Future<void> _addGuest() async {
    final number = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => GuestPicker(phoneBook: widget.phoneBook!),
      ),
    );
    if (number == null || !mounted) return;
    setState(() {
      if (!_guests.contains(number)) _guests.add(number);
    });
    await _loadNames();
  }

  Future<void> _loadNames() async {
    final names = await widget.phoneBook!.names();
    if (mounted) setState(() => _names = names);
  }

  // Kept apart, so turning All day off and on loses neither.
  late Duration? _timedReminder = switch (widget.entry) {
    final entry? when !entry.allDay => entry.reminder,
    _ => defaultReminder,
  };
  late Duration? _dayReminder = switch (widget.entry) {
    final entry? when entry.allDay => entry.reminder,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    if (_guests.isNotEmpty && widget.phoneBook != null) _loadNames();
    final entry = widget.entry;
    if (entry == null) {
      final now = widget.now;
      _start = DateTime(now.year, now.month, now.day, now.hour + 1);
      _end = _start.add(const Duration(hours: 1));
    } else if (entry.allDay) {
      // Its dates, the last day and not the one after, with times to hand if
      // it stops lasting all day.
      final start = entry.start;
      final end = entry.end;
      _start = DateTime(start.year, start.month, start.day, 9);
      _end = DateTime(end.year, end.month, end.day - 1, 10);
    } else {
      _start = entry.start.toLocal();
      _end = entry.end.toLocal();
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate(DateTime current, ValueChanged<DateTime> set) async {
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    set(
      DateTime(date.year, date.month, date.day, current.hour, current.minute),
    );
  }

  Future<void> _pickTime(DateTime current, ValueChanged<DateTime> set) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    set(
      DateTime(
        current.year,
        current.month,
        current.day,
        time.hour,
        time.minute,
      ),
    );
  }

  /// Moving the start keeps the length.
  void _setStart(DateTime start) => setState(() {
    final length = _end.difference(_start);
    _start = start;
    _end = start.add(length);
  });

  void _setEnd(DateTime end) => setState(() => _end = end);

  Future<void> _save() async {
    // In the form the end is the last day; an event ends the day after it.
    final end = _allDay ? DateTime(_end.year, _end.month, _end.day + 1) : _end;
    final start = _allDay
        ? DateTime(_start.year, _start.month, _start.day)
        : _start;
    final problem = _title.text.trim().isEmpty
        ? 'Add a title.'
        : !end.isAfter(start)
        ? 'The end must be after the start.'
        : null;
    setState(() {
      _problem = problem;
      _saving = problem == null;
    });
    if (problem != null) return;
    try {
      await widget.save(
        title: _title.text.trim(),
        start: start,
        end: end,
        allDay: _allDay,
        notes: _notes.text.trim(),
        reminder: _allDay ? _dayReminder : _timedReminder,
        guests: _guests,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on CalendarFailure catch (error) {
      debugPrint('Calendar: saving failed: $error');
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = "Couldn't save the event. Try again.";
        });
      }
    }
  }

  Widget _when(String label, DateTime value, ValueChanged<DateTime> set) {
    final words = MaterialLocalizations.of(context);
    // What does not fit beside the label goes under it, with large text.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 56),
          child: Text(label),
        ),
        TextButton(
          onPressed: () => _pickDate(value, set),
          child: Text(words.formatMediumDate(value)),
        ),
        if (!_allDay)
          TextButton(
            onPressed: () => _pickTime(value, set),
            child: Text(
              words.formatTimeOfDay(
                TimeOfDay.fromDateTime(value),
                alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                  context,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.entry == null ? 'New event' : 'Edit event'),
      actions: [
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
        if (widget.entry?.repeats ?? false)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              "The dates and times of a repeating event can't be changed here.",
            ),
          )
        else ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('All day'),
            value: _allDay,
            onChanged: (value) => setState(() => _allDay = value),
          ),
          _when('Start', _start, _setStart),
          _when('End', _end, _setEnd),
        ],
        if (widget.phoneBook != null) ...[
          const SizedBox(height: 8),
          Text('Guests', style: Theme.of(context).textTheme.titleSmall),
          for (final number in _guests)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: _GuestName(number, _names),
              trailing: IconButton(
                tooltip: 'Remove ${_names[number] ?? number}',
                onPressed: () => setState(() => _guests.remove(number)),
                icon: const Icon(Icons.close),
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _addGuest,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Add guests'),
            ),
          ),
        ],
        if (widget.entry?.hasGuests ?? false)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text('Guests will be told of the change.'),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ReminderPicker(
            value: _allDay ? _dayReminder : _timedReminder,
            allDay: _allDay,
            onChanged: (value) => setState(
              () => _allDay ? _dayReminder = value : _timedReminder = value,
            ),
          ),
        ),
        TextField(
          controller: _notes,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(labelText: 'Notes'),
        ),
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

/// A guest by contact name, or by a number kept in one piece.
class _GuestName extends StatelessWidget {
  const _GuestName(this.number, this.names);

  final String number;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) => switch (names[number]) {
    final name? => Text(name),
    null => Align(
      alignment: AlignmentDirectional.centerStart,
      child: WholeWord(number),
    ),
  };
}

/// A word for a narrow button: smaller rather than broken in two.
class WholeWord extends StatelessWidget {
  const WholeWord(this.word, {super.key});

  final String word;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(word, maxLines: 1, softWrap: false),
  );
}
