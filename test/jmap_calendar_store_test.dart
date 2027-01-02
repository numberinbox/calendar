import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_jmap.dart';

Map<String, Object?> event(String id, [Map<String, Object?> more = const {}]) =>
    {
      'id': id,
      'utcStart': '2027-01-05T03:00:00Z',
      'utcEnd': '2027-01-05T04:00:00Z',
      ...more,
    };

Map<String, Object?> saved(String offset) => {'reminder': alert(offset)};

Future<List<CalendarEntry>> list(FakeJmap server) =>
    server.store.events(from: DateTime.utc(2027), to: DateTime.utc(2028));

Matcher failure(String reason) =>
    throwsA(isA<CalendarFailure>().having((e) => e.reason, 'reason', reason));

void main() {
  test('lists events in a range, repeats expanded', () async {
    final server = listing([
      {
        'id': '1',
        'title': 'Call',
        'description': 'notes',
        'locations': {
          '1': {'name': 'Room 1'},
        },
        'utcStart': '2027-01-05T03:00:00Z',
        'utcEnd': '2027-01-05T04:00:00Z',
        'baseEventId': 'd',
      },
      {
        'id': '2',
        'showWithoutTime': true,
        'utcStart': '2027-01-06T00:00:00Z',
        'utcEnd': '2027-01-08T00:00:00Z',
      },
    ]);

    final events = await server.store.events(
      from: DateTime.utc(2027, 1, 1),
      to: DateTime.utc(2027, 2, 1),
    );

    final query = server.calls.first.$2;
    expect(query['expandRecurrences'], true);
    expect(query['filter'], {
      'after': '2027-01-01T00:00:00',
      'before': '2027-02-01T00:00:00',
    });
    expect(query['timeZone'], 'Etc/UTC');

    final call = events.first;
    expect(
      (call.title, call.notes, call.location),
      ('Call', 'notes', 'Room 1'),
    );
    expect(
      (call.start, call.end, call.allDay, call.repeats),
      (DateTime.utc(2027, 1, 5, 3), DateTime.utc(2027, 1, 5, 4), false, true),
    );
    final days = events.last;
    expect(
      (days.title, days.start, days.end, days.allDay, days.repeats),
      ('', DateTime.utc(2027, 1, 6), DateTime.utc(2027, 1, 8), true, false),
    );
  });

  test('leaves tasks out of the events', () async {
    final server = listing([
      {
        '@type': 'Task',
        'id': '1',
        'title': 'Buy milk',
        'due': '2027-01-05T10:00:00',
      },
      event('2', {'@type': 'Event', 'title': 'Call'}),
    ]);

    expect((await list(server)).map((e) => e.title), ['Call']);
    expect(server.sent['properties'], contains('@type'));
  });

  group('reminders', () {
    Future<Duration?> read(Object? alerts) async {
      final server = listing([
        event('1', {'alerts': alerts}),
      ]);
      final entry = (await list(server)).single;
      expect(server.sent['properties'], contains('alerts'));
      return entry.reminder;
    }

    test('are read as the time from the start', () async {
      for (final (offset, expected) in [
        ('-PT10M', const Duration(minutes: -10)),
        ('PT0S', Duration.zero),
        ('PT9H', const Duration(hours: 9)),
        ('-P1D', const Duration(days: -1)),
        ('-P1DT2H30M', -const Duration(days: 1, hours: 2, minutes: 30)),
        ('-P1W', const Duration(days: -7)),
      ]) {
        expect(await read({'a': alert(offset)}), expected, reason: offset);
      }
    });

    test('that cannot be shown are passed over', () async {
      expect(await read(null), isNull);
      expect(
        await read({
          'a': alert('-PT5M', relativeTo: 'end'),
          'b': {
            'trigger': {
              '@type': 'AbsoluteTrigger',
              'when': '2027-01-05T00:00:00Z',
            },
          },
          'c': alert('nonsense'),
        }),
        isNull,
      );
      expect(
        await read({
          'a': alert('-PT5M', relativeTo: 'end'),
          'b': alert('-PT30M'),
        }),
        const Duration(minutes: -30),
      );
    });

    test('are saved with a new event', () async {
      for (final (reminder, expected) in [
        (const Duration(minutes: -10), saved('-PT10M')),
        (Duration.zero, saved('PT0S')),
        (const Duration(hours: 9), saved('PT9H')),
        (null, null),
      ]) {
        final server = adding();
        await server.store.add(
          title: 't',
          start: DateTime.utc(2027),
          end: DateTime.utc(2027, 1, 1, 1),
          allDay: false,
          notes: '',
          reminder: reminder,
        );
        expect(server.sent['create']['new']['alerts'], expected);
      }
    });

    test('change or go only when asked', () async {
      final server = updating();
      Object? patch() => server.sent['update']['e'];

      await server.store.update('e', title: 'x');
      expect(patch(), {'title': 'x'});
      await server.store.update(
        'e',
        reminder: (offset: const Duration(hours: -1)),
      );
      expect(patch(), {'alerts': saved('-PT1H')});
      await server.store.update('e', reminder: (offset: null));
      expect(patch(), {'alerts': null});
    });
  });

  test('adds a timed event in UTC to the default calendar', () async {
    final server = adding();

    await server.store.add(
      title: 'Lunch',
      start: DateTime.utc(2027, 1, 5, 5),
      end: DateTime.utc(2027, 1, 6, 6, 30),
      allDay: false,
      notes: 'bring cash',
      reminder: null,
    );

    expect(server.sent['create']['new'], {
      '@type': 'Event',
      'calendarIds': {'b': true},
      'title': 'Lunch',
      'description': 'bring cash',
      'start': '2027-01-05T05:00:00',
      'timeZone': 'Etc/UTC',
      'duration': 'P1DT1H30M',
    });
  });

  test('adds an all-day event without a time zone', () async {
    final server = adding();

    await server.store.add(
      title: 'Holiday',
      start: DateTime(2027, 1, 6),
      end: DateTime(2027, 1, 8),
      allDay: true,
      notes: '',
      reminder: null,
    );

    expect(server.sent['create']['new'], {
      '@type': 'Event',
      'calendarIds': {'b': true},
      'title': 'Holiday',
      'start': '2027-01-06T00:00:00',
      'duration': 'P2D',
      'showWithoutTime': true,
    });
  });

  group('changing an event', () {
    test('sends only what changed, and tells the others', () async {
      final server = updating();
      await server.store.update('e', title: 'Dinner');
      expect(server.sent['update']['e'], {'title': 'Dinner'});
      expect(server.sent['sendSchedulingMessages'], true);
    });

    test('empties the notes', () async {
      final server = updating();
      await server.store.update('e', notes: '');
      expect(server.sent['update']['e'], {'description': ''});
    });

    test('sends new times in UTC', () async {
      final server = updating();
      await server.store.update(
        'e',
        times: (
          start: DateTime.utc(2027, 1, 5, 9),
          end: DateTime.utc(2027, 1, 5, 9, 30),
          allDay: false,
        ),
      );
      expect(server.sent['update']['e'], {
        'start': '2027-01-05T09:00:00',
        'timeZone': 'Etc/UTC',
        'duration': 'PT30M',
        'showWithoutTime': false,
      });
    });

    test('makes it last all day, without a time zone', () async {
      final server = updating();
      await server.store.update(
        'e',
        times: (
          start: DateTime(2027, 1, 5),
          end: DateTime(2027, 1, 7),
          allDay: true,
        ),
      );
      expect(server.sent['update']['e'], {
        'start': '2027-01-05T00:00:00',
        'timeZone': null,
        'duration': 'P2D',
        'showWithoutTime': true,
      });
    });

    test('asks for nothing when nothing changed', () async {
      final server = updating();
      await server.store.update('e');
      expect(server.calls, isEmpty);
    });
  });

  test('removes an event and tells the others', () async {
    final server = FakeJmap({
      'CalendarEvent/set': (_) => {
        'destroyed': ['base'],
      },
    });
    await server.store.delete('base');
    expect(server.sent['destroy'], ['base']);
    expect(server.sent['sendSchedulingMessages'], true);
  });

  test('a refused change is a failure', () async {
    final server = FakeJmap({
      'Calendar/get': calendars,
      'CalendarEvent/set': (args) => {
        for (final (asked, refused) in [
          ('create', 'notCreated'),
          ('update', 'notUpdated'),
          ('destroy', 'notDestroyed'),
        ])
          if (args.containsKey(asked))
            refused: {
              'e': {'type': 'forbidden'},
            },
      },
    });
    for (final change in [
      () => server.store.add(
        title: 't',
        start: DateTime.utc(2027),
        end: DateTime.utc(2027, 1, 1, 1),
        allDay: false,
        notes: '',
        reminder: null,
      ),
      () => server.store.update('e', title: 'x'),
      () => server.store.delete('e'),
    ]) {
      await expectLater(change(), failure('forbidden'));
    }
  });

  test('without a calendar there is nowhere to add', () async {
    final server = FakeJmap({
      'Calendar/get': (_) => {'list': <Object>[]},
    });
    await expectLater(
      server.store.add(
        title: 't',
        start: DateTime.utc(2027),
        end: DateTime.utc(2027, 1, 1, 1),
        allDay: false,
        notes: '',
        reminder: null,
      ),
      failure('noCalendar'),
    );
  });

  test(
    'my event lists who is invited, without me, and their answers',
    () async {
      Map<String, Object?> who(String address, String answer) => {
        'calendarAddress': 'mailto:$address',
        'participationStatus': answer,
      };
      Future<CalendarEntry> read({required bool mine}) async => (await listing([
        {
          'id': 'e',
          'utcStart': '2030-01-01T10:00:00Z',
          'utcEnd': '2030-01-01T11:00:00Z',
          'isOrigin': mine,
          'participants': {
            'a': who(me.toUpperCase(), 'accepted'),
            'b': who('+12125550133@numberinbox.test', 'tentative'),
            'c': who('dana@example.com', 'needs-action'),
          },
        },
      ]).store.events(from: DateTime(2030), to: DateTime(2031))).single;

      expect((await read(mine: true)).guests, const [
        Guest('+12125550133', answer: 'tentative'),
        Guest('dana@example.com', answer: 'needs-action'),
      ]);
      // Someone else's meeting is not mine to list.
      expect((await read(mine: false)).guests, isEmpty);
    },
  );

  test('a new event with guests names me organizer and invites them', () async {
    final server = adding();
    await server.store.add(
      title: 'Lunch',
      start: DateTime.utc(2030, 1, 1, 10),
      end: DateTime.utc(2030, 1, 1, 11),
      allDay: false,
      notes: '',
      reminder: null,
      guests: ['+12125550133'],
    );

    final event = server.sent['create']['new'] as Map;
    expect(event['organizerCalendarAddress'], 'mailto:$me');
    expect(event['participants'], {
      'me': {
        '@type': 'Participant',
        'calendarAddress': 'mailto:$me',
        'roles': {'owner': true, 'attendee': true},
        'participationStatus': 'accepted',
      },
      'g12125550133': {
        '@type': 'Participant',
        'calendarAddress': 'mailto:+12125550133@numberinbox.test',
        'roles': {'attendee': true},
        'participationStatus': 'needs-action',
        'expectReply': true,
      },
    });
    expect(server.sent['sendSchedulingMessages'], true);
  });

  /// A server holding one event with [participants].
  FakeJmap holding(Map<String, Object?>? participants) => FakeJmap({
    'CalendarEvent/get': (_) => {
      'list': [
        {
          'id': 'e',
          'participants': ?participants,
          if (participants != null) 'organizerCalendarAddress': 'mailto:$me',
        },
      ],
    },
    'CalendarEvent/set': (_) => {
      'updated': {'e': null},
    },
  });

  Map<String, Object?> invited(String address) => {
    'calendarAddress': 'mailto:$address',
  };

  test('the first guests of an event make me its organizer', () async {
    final server = holding(null);
    await server.store.update(
      'e',
      guests: (added: ['+12125550133'], removed: []),
    );

    final patch = server.sent['update']['e'] as Map;
    expect(patch.keys, ['organizerCalendarAddress', 'participants']);
    expect(patch['organizerCalendarAddress'], 'mailto:$me');
    expect((patch['participants'] as Map).keys, ['me', 'g12125550133']);
  });

  test('a change of guests touches only those guests', () async {
    final server = holding({
      'me': invited(me),
      'a/b': invited('+12125550133@numberinbox.test'),
      'c': invited('+12125550134@numberinbox.test'),
    });
    await server.store.update(
      'e',
      guests: (added: ['+12125550135'], removed: ['+12125550133']),
    );

    final patch = server.sent['update']['e'] as Map;
    expect(patch.keys, ['participants/a~1b', 'participants/g12125550135']);
    expect(patch['participants/a~1b'], isNull);
    expect(
      (patch['participants/g12125550135'] as Map)['calendarAddress'],
      'mailto:+12125550135@numberinbox.test',
    );
  });

  test('nobody is invited twice, and I am not a guest of my own', () async {
    const mine = '+12125550132';
    final server = adding();
    await server.store.add(
      title: 'Lunch',
      start: DateTime.utc(2030, 1, 1, 10),
      end: DateTime.utc(2030, 1, 1, 11),
      allDay: false,
      notes: '',
      reminder: null,
      guests: [mine],
    );
    final event = server.sent['create']['new'] as Map;
    expect(event, isNot(contains('participants')));

    // Already invited: nothing left to send, so nothing is sent.
    final held = holding({
      'me': invited(me),
      'x': invited('+12125550133@numberinbox.test'),
    });
    await held.store.update(
      'e',
      guests: (added: ['+12125550133', mine], removed: []),
    );
    expect(held.calls.map((call) => call.$1), ['CalendarEvent/get']);
  });

  test('an answer goes to the host', () async {
    final server = FakeJmap({});
    await server.store.answer('base', 'declined');
    expect(server.answered, [('base', 'declined')]);
  });

  group('events say what can be done with them', () {
    Future<CalendarEntry> one(Map<String, Object?> more) async {
      final server = listing([event('1', more)]);
      final entry = (await list(server)).single;
      expect(
        server.sent['properties'],
        containsAll([
          'isOrigin',
          'participants',
          'organizerCalendarAddress',
          'status',
        ]),
      );
      return entry;
    }

    Map<String, Object?> guests(String mine) => {
      'o': {
        'calendarAddress': 'mailto:$organizer',
        'participationStatus': 'accepted',
      },
      'g': {
        'calendarAddress': 'mailto:${me.toUpperCase()}',
        'participationStatus': mine,
      },
    };

    test('my own event, by the id of its series', () async {
      final entry = await one({'isOrigin': true, 'baseEventId': 'base'});
      expect(
        (
          entry.seriesId,
          entry.mine,
          entry.answer,
          entry.hasGuests,
          entry.cancelled,
        ),
        ('base', true, null, false, false),
      );
    });

    test("someone else's meeting, with my answer", () async {
      final entry = await one({
        'isOrigin': false,
        'participants': guests('declined'),
      });
      expect(
        (entry.seriesId, entry.mine, entry.answer, entry.hasGuests),
        ('1', false, 'declined', true),
      );
    });

    test('my meeting has guests and no answer of mine', () async {
      final entry = await one({
        'isOrigin': true,
        'participants': guests('accepted'),
      });
      expect((entry.mine, entry.answer, entry.hasGuests), (true, null, true));
    });

    test('a cancelled meeting', () async {
      expect((await one({'status': 'cancelled'})).cancelled, true);
    });

    test('an event that does not say it is mine cannot be changed', () async {
      expect((await one({})).mine, false);
    });
  });
}
