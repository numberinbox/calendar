import 'package:numberinbox_calendar/src/calendar_store.dart';
import 'package:numberinbox_calendar/src/calendar_task.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

/// Sends method calls to the mail server's calendar as one login, and returns
/// their results in order. The host adds the account and the login. Throws
/// [CalendarFailure].
typedef JmapCalls = Future<List<Map<String, dynamic>>> Function(
  List<(String, Map<String, Object?>)> calls,
);

/// The events of one signed-in mailbox on the mail server, over JMAP.
class JmapCalendarStore implements CalendarStore {
  const JmapCalendarStore({
    required this.calls,
    required this.address,
    required this.answerMeeting,
  });

  final JmapCalls calls;

  /// The signed-in mailbox.
  final Future<String> Function() address;

  /// Answering is shared with invitation emails, so the host does it.
  final Future<void> Function(String seriesId, String status) answerMeeting;

  @override
  Future<List<CalendarEntry>> events({
    required DateTime from,
    required DateTime to,
  }) async {
    final mailbox = await address();
    final responses = await calls([
      (
        'CalendarEvent/query',
        {
          'filter': {'after': _local(from), 'before': _local(to)},
          'expandRecurrences': true,
          'timeZone': 'Etc/UTC',
        },
      ),
      (
        'CalendarEvent/get',
        {
          '#ids': {
            'resultOf': '0',
            'name': 'CalendarEvent/query',
            'path': '/ids',
          },
          'properties': [
            '@type', 'id', 'title', 'description', 'locations', 'utcStart', //
            'utcEnd', 'showWithoutTime', 'baseEventId', 'isOrigin',
            'participants', 'organizerCalendarAddress', 'status', 'alerts',
          ],
          'timeZone': 'Etc/UTC',
        },
      ),
    ]);
    return [
      for (final event in responses.last['list'] as List)
        // Tasks share the calendar and have no start time.
        if ((event as Map)['@type'] != 'Task') _entry(event.cast(), mailbox),
    ];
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
    final when = _when(start, end, allDay)
      ..removeWhere((_, value) => value == null || value == false);
    final invitation = guests.isEmpty
        ? null
        : _invitation(await address(), guests);
    await _set(
      create: {
        ...?invitation,
        '@type': 'Event',
        'calendarIds': {await _defaultCalendar(): true},
        'title': title,
        if (notes.isNotEmpty) 'description': notes,
        if (reminder != null) 'alerts': _alerts(reminder),
        ...when,
      },
    );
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
    final patch = {
      'title': ?title,
      'description': ?notes,
      if (times != null) ..._when(times.start, times.end, times.allDay),
      if (reminder != null)
        'alerts': reminder.offset == null ? null : _alerts(reminder.offset!),
      if (guests != null) ...await _guestChanges(seriesId, guests),
    };
    if (patch.isNotEmpty) await _set(update: {seriesId: patch});
  }

  /// What invites and uninvites. One change for each guest, so the others keep
  /// their answers.
  Future<Map<String, Object?>> _guestChanges(
    String seriesId,
    ({List<String> added, List<String> removed}) guests,
  ) async {
    final mailbox = await address();
    final responses = await calls([
      (
        'CalendarEvent/get',
        {
          'ids': [seriesId],
          'properties': ['id', 'participants'],
        },
      ),
    ]);
    final event = (responses.single['list'] as List).firstOrNull as Map?;
    if (event == null) throw const CalendarFailure('notFound');
    final participants = event['participants'];
    if (participants is! Map || participants.isEmpty) {
      return _invitation(mailbox, guests.added);
    }
    return {
      for (final number in guests.removed)
        if (_participant(participants, _addressOf(number, mailbox))
            case final key?)
          'participants/${_pointer(key)}': null,
      for (final number in _others(guests.added, mailbox))
        if (_participant(participants, _addressOf(number, mailbox)) == null)
          'participants/${_guestKey(number)}': _guest(
            _addressOf(number, mailbox),
          ),
    };
  }

  /// A key as a part of a patch's path.
  static String _pointer(String key) =>
      key.replaceAll('~', '~0').replaceAll('/', '~1');

  @override
  Future<List<CalendarTask>> tasks() async {
    final home = await _tasksCalendar();
    if (home == null) return const [];
    final responses = await calls([
      (
        'CalendarEvent/query',
        {
          'filter': {'inCalendar': home},
        },
      ),
      (
        'CalendarEvent/get',
        {
          '#ids': {
            'resultOf': '0',
            'name': 'CalendarEvent/query',
            'path': '/ids',
          },
          'properties': [
            '@type', 'id', 'title', 'description', 'due', 'timeZone', //
            'showWithoutTime', 'progress', 'alerts', 'links',
          ],
        },
      ),
    ]);
    return [
      for (final task in responses.last['list'] as List)
        if ((task as Map)['@type'] == 'Task') _task(task.cast()),
    ];
  }

  @override
  Future<void> addTask({
    required String title,
    required String notes,
    required TaskDue? due,
    required Duration? reminder,
    String? link,
  }) async {
    final when = _due(due)
      ..removeWhere((_, value) => value == null || value == false);
    final home = await _tasksCalendar() ?? await _makeTasksCalendar();
    await _set(
      create: {
        '@type': 'Task',
        'calendarIds': {home: true},
        'title': title,
        if (notes.isNotEmpty) 'description': notes,
        if (reminder != null) 'alerts': _alerts(reminder, from: 'end'),
        if (link != null)
          'links': {
            // Without rel the server takes it for an attachment.
            'source': {'@type': 'Link', 'href': link, 'rel': 'describedby'},
          },
        ...when,
      },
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
    final patch = {
      'title': ?title,
      'description': ?notes,
      if (due != null) ..._due(due.value),
      if (reminder != null)
        'alerts': reminder.offset == null
            ? null
            : _alerts(reminder.offset!, from: 'end'),
      if (done != null) 'progress': done ? 'completed' : null,
    };
    if (patch.isNotEmpty) await _set(update: {id: patch});
  }

  @override
  Future<void> delete(String seriesId) => _set(destroy: [seriesId]);

  @override
  Future<void> answer(String seriesId, String status) =>
      answerMeeting(seriesId, status);

  /// Tasks have a calendar of their own: the server cannot list by type.
  static const _tasksName = 'Tasks';

  Future<List<Map>> _calendars() async {
    final responses = await calls([
      ('Calendar/get', {'ids': null}),
    ]);
    return (responses.single['list'] as List).cast<Map>();
  }

  Future<String?> _tasksCalendar() async {
    for (final calendar in await _calendars()) {
      if (calendar['name'] == _tasksName) return calendar['id'] as String;
    }
    return null;
  }

  Future<String> _makeTasksCalendar() async {
    final responses = await calls([
      (
        'Calendar/set',
        {
          'create': {
            'new': {'name': _tasksName},
          },
        },
      ),
    ]);
    final made = (responses.single['created'] as Map?)?['new'] as Map?;
    if (made == null) throw const CalendarFailure('noCalendar');
    return made['id'] as String;
  }

  Future<String> _defaultCalendar() async {
    final list = await _calendars();
    if (list.isEmpty) throw const CalendarFailure('noCalendar');
    return list.firstWhere(
          (calendar) => calendar['isDefault'] == true,
          orElse: () => list.first,
        )['id']
        as String;
  }

  /// One change to the calendar. Guests and organizers are told of it.
  Future<void> _set({
    Map<String, Object?>? create,
    Map<String, Object?>? update,
    List<String>? destroy,
  }) async {
    final responses = await calls([
      (
        'CalendarEvent/set',
        {
          if (create != null) 'create': {'new': create},
          'update': ?update,
          'destroy': ?destroy,
          'sendSchedulingMessages': true,
        },
      ),
    ]);
    for (final refused in ['notCreated', 'notUpdated', 'notDestroyed']) {
      final errors = (responses.single[refused] as Map?)?.values;
      if (errors != null && errors.isNotEmpty) {
        throw CalendarFailure('${(errors.first as Map)['type']}');
      }
    }
  }

  static CalendarEntry _entry(Map<String, dynamic> event, String mailbox) {
    final locations = (event['locations'] as Map?)?.values;
    final participants = event['participants'];
    final mine = event['isOrigin'] == true;
    final key = _participant(participants, mailbox);
    return CalendarEntry(
      id: event['id'] as String,
      title: event['title'] as String? ?? '',
      notes: event['description'] as String? ?? '',
      location: locations == null || locations.isEmpty
          ? ''
          : (locations.first as Map)['name'] as String? ?? '',
      start: DateTime.parse(event['utcStart'] as String),
      end: DateTime.parse(event['utcEnd'] as String),
      allDay: event['showWithoutTime'] == true,
      repeats: event['baseEventId'] != null,
      seriesId: event['baseEventId'] as String? ?? event['id'] as String,
      mine: mine,
      answer: mine || key == null
          ? null
          : (participants as Map)[key]['participationStatus'] as String?,
      hasGuests:
          participants is Map && participants.keys.any((other) => other != key),
      guests: [
        if (mine && participants is Map)
          for (final MapEntry(key: other, :value) in participants.entries)
            if (other != key)
              Guest(
                _numberOf((value as Map)['calendarAddress'], mailbox),
                answer: value['participationStatus'] as String?,
              ),
      ],
      cancelled: event['status'] == 'cancelled',
      reminder: _reminder(event['alerts']),
    );
  }

  static CalendarTask _task(Map<String, dynamic> task) {
    final due = task['due'] as String?;
    final allDay = task['showWithoutTime'] == true;
    return CalendarTask(
      id: task['id'] as String,
      title: task['title'] as String? ?? '',
      notes: task['description'] as String? ?? '',
      due: due == null
          ? null
          : (
              at: allDay
                  ? DateTime.parse('${due.substring(0, 10)}T00:00:00Z')
                  : _instant(due, task['timeZone'] as String?),
              allDay: allDay,
            ),
      done: task['progress'] == 'completed',
      reminder: _reminder(task['alerts'], from: 'end'),
      link: _link(task['links']),
    );
  }

  static String? _link(Object? links) {
    if (links is! Map) return null;
    for (final link in links.values) {
      final href = (link as Map)['href'];
      if (href is String && isAppLink(href)) return href;
    }
    return null;
  }

  /// The instant of [wall], a time on the clock in [zone]. Without a zone, or
  /// with one not known here, it is the phone's clock.
  static DateTime _instant(String wall, String? zone) {
    if (zone == 'Etc/UTC') return DateTime.parse('${wall}Z');
    final here = DateTime.parse(wall);
    if (zone == null) return here.toUtc();
    if (!tz.timeZoneDatabase.isInitialized) zones.initializeTimeZones();
    final location = tz.timeZoneDatabase.locations[zone];
    if (location == null) return here.toUtc();
    return DateTime.fromMillisecondsSinceEpoch(
      tz.TZDateTime(
        location,
        here.year,
        here.month,
        here.day,
        here.hour,
        here.minute,
        here.second,
      ).millisecondsSinceEpoch,
      isUtc: true,
    );
  }

  static Map<String, Object?> _due(TaskDue? due) {
    if (due == null) {
      return {'due': null, 'timeZone': null, 'showWithoutTime': false};
    }
    final at = due.allDay
        ? DateTime.utc(due.at.year, due.at.month, due.at.day)
        : due.at.toUtc();
    return {
      'due': _local(at),
      'timeZone': due.allDay ? null : 'Etc/UTC',
      'showWithoutTime': due.allDay,
    };
  }

  /// The key of [mailbox] among [participants].
  static String? _participant(Object? participants, String mailbox) {
    if (participants is! Map) return null;
    final mine = 'mailto:${mailbox.toLowerCase()}';
    for (final entry in participants.entries) {
      final participant = entry.value;
      if (participant is Map &&
          '${participant['calendarAddress']}'.toLowerCase() == mine) {
        return entry.key as String;
      }
    }
    return null;
  }

  static String _addressOf(String number, String mailbox) =>
      number.contains('@')
      ? number
      : '$number${mailbox.substring(mailbox.lastIndexOf('@'))}';

  static String _guestKey(String number) =>
      'g${number.replaceAll(RegExp('[^A-Za-z0-9]'), '')}';

  static Map<String, Object?> _guest(String address) => {
    '@type': 'Participant',
    'calendarAddress': 'mailto:$address',
    'roles': {'attendee': true},
    'participationStatus': 'needs-action',
    'expectReply': true,
  };

  /// What makes an event without guests one that [mailbox] invites [numbers] to.
  /// Empty when there is nobody but me to invite.
  static Map<String, Object?> _invitation(
    String mailbox,
    List<String> numbers,
  ) {
    final others = _others(numbers, mailbox);
    if (others.isEmpty) return {};
    return {
      'organizerCalendarAddress': 'mailto:$mailbox',
      'participants': {
        'me': {
          '@type': 'Participant',
          'calendarAddress': 'mailto:$mailbox',
          'roles': {'owner': true, 'attendee': true},
          'participationStatus': 'accepted',
        },
        for (final number in others)
          _guestKey(number): _guest(_addressOf(number, mailbox)),
      },
    };
  }

  /// [numbers] once each, without mine.
  static Iterable<String> _others(List<String> numbers, String mailbox) =>
      numbers.toSet().where(
        (number) =>
            _addressOf(number, mailbox).toLowerCase() != mailbox.toLowerCase(),
      );

  /// The phone number behind [calendarAddress], when it is one of [mailbox]'s
  /// own domain, and else the whole address.
  static String _numberOf(Object? calendarAddress, String mailbox) {
    final address = '$calendarAddress'.replaceFirst(
      RegExp('^mailto:', caseSensitive: false),
      '',
    );
    final at = address.lastIndexOf('@');
    final ours =
        at > 0 &&
        address.startsWith('+') &&
        address.substring(at).toLowerCase() ==
            mailbox.substring(mailbox.lastIndexOf('@')).toLowerCase();
    return ours ? address.substring(0, at) : address;
  }

  /// A timed event is kept in UTC; an all-day one by its dates alone.
  static Map<String, Object?> _when(DateTime start, DateTime end, bool allDay) {
    final from = allDay
        ? DateTime.utc(start.year, start.month, start.day)
        : start.toUtc();
    final to = allDay
        ? DateTime.utc(end.year, end.month, end.day)
        : end.toUtc();
    return {
      'start': _local(from),
      'timeZone': allDay ? null : 'Etc/UTC',
      'duration': _duration(to.difference(from)),
      'showWithoutTime': allDay,
    };
  }

  /// One reminder, in place of any others, counted [from] an event's start or
  /// a task's end, which is when it is due.
  static Map<String, Object?> _alerts(
    Duration offset, {
    String from = 'start',
  }) => {
    'reminder': {
      '@type': 'Alert',
      'trigger': {
        '@type': 'OffsetTrigger',
        'offset': '${offset.isNegative ? '-' : ''}${_duration(offset.abs())}',
        'relativeTo': from,
      },
      'action': 'display',
    },
  };

  /// The first reminder counted [from] that end. Other apps set other kinds.
  static Duration? _reminder(Object? alerts, {String from = 'start'}) {
    if (alerts is! Map) return null;
    for (final alert in alerts.values) {
      final trigger = (alert as Map)['trigger'];
      if (trigger is! Map || (trigger['relativeTo'] ?? 'start') != from) {
        continue;
      }
      final match = _offset.firstMatch('${trigger['offset']}');
      if (match == null) continue;
      int part(int group) => int.parse(match[group] ?? '0');
      final length = Duration(
        days: part(2) * 7 + part(3),
        hours: part(4),
        minutes: part(5),
        seconds: part(6),
      );
      return match[1] == '-' ? -length : length;
    }
    return null;
  }

  static final _offset = RegExp(
    r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
  );

  static String _local(DateTime time) =>
      time.toUtc().toIso8601String().substring(0, 19);

  static String _duration(Duration length) {
    final days = length.inDays;
    final hours = length.inHours % 24;
    final minutes = length.inMinutes % 60;
    final time =
        '${hours > 0 ? '${hours}H' : ''}${minutes > 0 ? '${minutes}M' : ''}';
    if (days == 0 && time.isEmpty) return 'PT0S';
    return 'P${days > 0 ? '${days}D' : ''}${time.isEmpty ? '' : 'T$time'}';
  }
}
