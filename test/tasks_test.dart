import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_jmap.dart';

const _withTasks = {
  'list': [
    {'id': 'b', 'name': 'Calendar', 'isDefault': true},
    {'id': 't', 'name': 'Tasks', 'isDefault': false},
  ],
};

/// A server whose Tasks calendar holds [tasks].
FakeJmap holding(List<Map<String, Object?>> tasks) => FakeJmap({
  'Calendar/get': (_) => _withTasks,
  'CalendarEvent/query': (_) => {
    'ids': [for (final task in tasks) task['id']],
  },
  'CalendarEvent/get': (_) => {'list': tasks},
});

FakeJmap changing({Object? calendarList = _withTasks}) => FakeJmap({
  'Calendar/get': (_) => calendarList,
  'Calendar/set': (_) => {
    'created': {
      'new': {'id': 'n'},
    },
  },
  'CalendarEvent/set': (args) => {
    if (args.containsKey('create'))
      'created': {
        'new': {'id': 'e'},
      }
    else
      'updated': {'e': null},
  },
});

CalendarTask task(
  String title, {
  DateTime? due,
  bool allDay = false,
  bool done = false,
}) => CalendarTask(
  id: title,
  title: title,
  notes: '',
  due: due == null ? null : (at: due, allDay: allDay),
  done: done,
);

void main() {
  group('listing', () {
    test('reads the tasks of the Tasks calendar alone', () async {
      final server = holding([
        {
          '@type': 'Task',
          'id': '1',
          'title': 'Timed',
          'description': 'notes',
          'due': '2027-01-05T09:00:00',
          'timeZone': 'Etc/UTC',
          'alerts': {'reminder': alert('-PT10M', relativeTo: 'end')},
        },
        {
          '@type': 'Task',
          'id': '2',
          'title': 'Dated',
          'due': '2027-01-06T00:00:00',
          'showWithoutTime': true,
          'progress': 'completed',
          'alerts': {'reminder': alert('PT9H', relativeTo: 'end')},
        },
        {'@type': 'Task', 'id': '3'},
        {'@type': 'Event', 'id': '4', 'title': 'Not a task'},
      ]);

      final tasks = await server.store.tasks();

      expect(server.calls[1].$2['filter'], {'inCalendar': 't'});
      expect(tasks.map((t) => t.title), ['Timed', 'Dated', '']);
      final [timed, dated, bare] = tasks;
      expect(timed.due, (at: DateTime.utc(2027, 1, 5, 9), allDay: false));
      expect(
        (timed.notes, timed.done, timed.reminder),
        ('notes', false, const Duration(minutes: -10)),
      );
      expect(dated.due, (at: DateTime.utc(2027, 1, 6), allDay: true));
      expect((dated.done, dated.reminder), (true, const Duration(hours: 9)));
      expect((bare.due, bare.done, bare.reminder), (null, false, null));
    });

    test('finds none, and makes no calendar, before the first task', () async {
      final server = FakeJmap({'Calendar/get': calendars});
      expect(await server.store.tasks(), isEmpty);
      expect(server.calls.map((call) => call.$1), ['Calendar/get']);
    });

    test('reads a due time set in another time zone, or in none', () async {
      final server = holding([
        {
          '@type': 'Task',
          'id': '1',
          'due': '2027-01-05T09:00:00',
          'timeZone': 'Asia/Bangkok',
        },
        {'@type': 'Task', 'id': '2', 'due': '2027-01-05T09:00:00'},
        {
          '@type': 'Task',
          'id': '3',
          'due': '2027-01-05T09:00:00',
          'timeZone': 'Nowhere/Unknown',
        },
      ]);

      final due = [for (final task in await server.store.tasks()) task.due!.at];

      // Without a zone, or with one not known here, it is the phone's clock.
      final here = DateTime(2027, 1, 5, 9).toUtc();
      expect(due, [DateTime.utc(2027, 1, 5, 2), here, here]);
    });
  });

  group('adding', () {
    Future<Map> added(
      FakeJmap server, {
      ({DateTime at, bool allDay})? due,
      Duration? reminder,
      String notes = '',
    }) async {
      await server.store.addTask(
        title: 'Buy milk',
        notes: notes,
        due: due,
        reminder: reminder,
      );
      return server.sent['create']['new'] as Map;
    }

    test('a task without a date goes to the Tasks calendar', () async {
      final server = changing();
      expect(await added(server), {
        '@type': 'Task',
        'calendarIds': {'t': true},
        'title': 'Buy milk',
      });
      expect(server.calls.map((call) => call.$1), [
        'Calendar/get',
        'CalendarEvent/set',
      ]);
    });

    test('the first task makes the Tasks calendar', () async {
      final server = changing(
        calendarList: {
          'list': [
            {'id': 'b', 'name': 'Calendar', 'isDefault': true},
          ],
        },
      );
      expect((await added(server))['calendarIds'], {'n': true});
      expect(server.calls[1].$1, 'Calendar/set');
      expect(server.calls[1].$2['create'], {
        'new': {'name': 'Tasks'},
      });
    });

    test('with a time, a reminder and notes', () async {
      final created = await added(
        changing(),
        due: (at: DateTime.utc(2027, 1, 5, 9, 30), allDay: false),
        reminder: const Duration(minutes: -10),
        notes: 'two litres',
      );
      expect(created['due'], '2027-01-05T09:30:00');
      expect(created['timeZone'], 'Etc/UTC');
      expect(created['description'], 'two litres');
      expect(created['alerts'], {
        'reminder': alert('-PT10M', relativeTo: 'end'),
      });
      expect(created, isNot(contains('showWithoutTime')));
    });

    test('for a date alone, without a time zone', () async {
      final created = await added(
        changing(),
        due: (at: DateTime(2027, 1, 5), allDay: true),
      );
      expect(created['due'], '2027-01-05T00:00:00');
      expect(created['showWithoutTime'], true);
      expect(created, isNot(contains('timeZone')));
    });
  });

  group('changing', () {
    test('sends only what changed', () async {
      final server = changing();
      Object? patch() => server.sent['update']['e'];

      await server.store.updateTask('e', title: 'x', notes: '');
      expect(patch(), {'title': 'x', 'description': ''});
      await server.store.updateTask('e', done: true);
      expect(patch(), {'progress': 'completed'});
      await server.store.updateTask('e', done: false);
      expect(patch(), {'progress': null});
      await server.store.updateTask('e', reminder: (offset: null));
      expect(patch(), {'alerts': null});
    });

    test('moves or removes the due date', () async {
      final server = changing();
      await server.store.updateTask(
        'e',
        due: (value: (at: DateTime(2027, 1, 7), allDay: true)),
      );
      expect(server.sent['update']['e'], {
        'due': '2027-01-07T00:00:00',
        'timeZone': null,
        'showWithoutTime': true,
      });
      await server.store.updateTask('e', due: (value: null));
      expect(server.sent['update']['e'], {
        'due': null,
        'timeZone': null,
        'showWithoutTime': false,
      });
    });

    test('asks for nothing when nothing changed', () async {
      final server = changing();
      await server.store.updateTask('e');
      expect(server.calls, isEmpty);
    });
  });

  group('groups', () {
    final now = DateTime(2027, 1, 5, 12);
    DateTime day(int d) => DateTime.utc(2027, 1, d);

    Map<TaskGroup, List<String>> grouped(List<CalendarTask> tasks) => {
      for (final MapEntry(:key, :value) in groupTasks(tasks, now: now).entries)
        key: [for (final task in value) task.title],
    };

    test('a time that has passed is overdue, a date only after its day', () {
      expect(
        grouped([
          task('past time', due: DateTime(2027, 1, 5, 11).toUtc()),
          task('later today', due: DateTime(2027, 1, 5, 13).toUtc()),
          task('today', due: day(5), allDay: true),
          task('yesterday', due: day(4), allDay: true),
          task('tomorrow', due: day(6), allDay: true),
          task('some day'),
          task('finished', due: day(4), allDay: true, done: true),
        ]),
        {
          TaskGroup.overdue: ['yesterday', 'past time'],
          TaskGroup.today: ['today', 'later today'],
          TaskGroup.later: ['tomorrow'],
          TaskGroup.noDate: ['some day'],
          TaskGroup.done: ['finished'],
        },
      );
    });

    test('are listed in order, soonest first, and only when not empty', () {
      final groups = grouped([
        task('b', due: day(9), allDay: true),
        task('a', due: day(7), allDay: true),
        task('z'),
        task('c'),
      ]);
      expect(groups.keys, [TaskGroup.later, TaskGroup.noDate]);
      expect(groups[TaskGroup.later], ['a', 'b']);
      expect(groups[TaskGroup.noDate], ['c', 'z']);
    });
  });
}
