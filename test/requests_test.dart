import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'fake_jmap.dart';

/// Holds the app to requests.json, which the backend's check sends to a real
/// mail server.
void main() {
  test('the app sends what the backend is checked with', () async {
    Map<String, Object?>? held;
    final server = FakeJmap({
      'Calendar/get': (_) => {
        'list': [
          {'id': 'b', 'name': 'Calendar', 'isDefault': true},
          {'id': 't', 'name': 'Tasks', 'isDefault': false},
        ],
      },
      'CalendarEvent/query': (_) => {'ids': []},
      // A change of guests reads the event first.
      'CalendarEvent/get': (_) => {
        'list': [?held],
      },
      'CalendarEvent/set': (_) => <String, Object?>{},
    });
    final store = server.store;

    Future<Object?> created(Future<void> Function() add) async {
      await add();
      final event = server.sent['create']['new'] as Map;
      return {...event}..remove('calendarIds');
    }

    Future<Object?> patch(Future<void> Function() change) async {
      await change();
      return server.sent['update']['e'];
    }

    await store.events(from: DateTime.utc(2030), to: DateTime.utc(2030, 2));
    final eventProperties = server.sent['properties'];
    await store.tasks();
    final taskProperties = server.sent['properties'];

    Future<Object?> addedWithGuests() => created(
      () => store.add(
        title: 'title',
        start: DateTime.utc(2030, 1, 1, 10),
        end: DateTime.utc(2030, 1, 1, 11),
        allDay: false,
        notes: '',
        reminder: null,
        guests: ['+12125550133'],
      ),
    );

    final sent = {
      'eventProperties': eventProperties,
      'addEvent': await created(
        () => store.add(
          title: 'title',
          start: DateTime.utc(2030, 1, 1, 10),
          end: DateTime.utc(2030, 1, 1, 11),
          allDay: false,
          notes: 'notes',
          reminder: const Duration(minutes: -10),
        ),
      ),
      'addAllDayEvent': await created(
        () => store.add(
          title: 'title',
          start: DateTime(2030, 1, 2),
          end: DateTime(2030, 1, 3),
          allDay: true,
          notes: '',
          reminder: const Duration(hours: 9),
        ),
      ),
      'changeTitleAndNotes': await patch(
        () => store.update('e', title: 'title', notes: ''),
      ),
      'changeToAllDay': await patch(
        () => store.update(
          'e',
          times: (
            start: DateTime(2030, 1, 3),
            end: DateTime(2030, 1, 4),
            allDay: true,
          ),
        ),
      ),
      'changeToTimed': await patch(
        () => store.update(
          'e',
          times: (
            start: DateTime.utc(2030, 1, 3, 10),
            end: DateTime.utc(2030, 1, 3, 10, 30),
            allDay: false,
          ),
        ),
      ),
      'changeReminder': await patch(
        () => store.update('e', reminder: (offset: const Duration(hours: -1))),
      ),
      'removeReminder': await patch(
        () => store.update('e', reminder: (offset: null)),
      ),
      'addEventWithGuests': await addedWithGuests(),
      'addFirstGuests': await () {
        held = {'id': 'e'};
        return patch(
          () =>
              store.update('e', guests: (added: ['+12125550133'], removed: [])),
        );
      }(),
      'changeGuests': await () {
        held = {
          'id': 'e',
          'participants': {
            'me': {'calendarAddress': 'mailto:$me'},
            'g12125550133': {
              'calendarAddress': 'mailto:+12125550133@numberinbox.test',
            },
          },
        };
        return patch(
          () => store.update(
            'e',
            guests: (added: ['+12125550134'], removed: ['+12125550133']),
          ),
        );
      }(),
      'taskProperties': taskProperties,
      'addTask': await created(
        () => store.addTask(
          title: 'title',
          notes: '',
          due: (at: DateTime.utc(2030, 1, 5, 9), allDay: false),
          reminder: const Duration(minutes: -10),
        ),
      ),
      'addLinkedTask': await created(
        () => store.addTask(
          title: 'title',
          notes: '',
          due: null,
          reminder: null,
          link: 'matrix:roomid/room:numberinbox.com/e/event',
        ),
      ),
      'addTaskForDate': await created(
        () => store.addTask(
          title: 'title',
          notes: '',
          due: (at: DateTime(2030, 1, 5), allDay: true),
          reminder: null,
        ),
      ),
      'addTaskWithoutDate': await created(
        () =>
            store.addTask(title: 'title', notes: '', due: null, reminder: null),
      ),
      'finishTask': await patch(() => store.updateTask('e', done: true)),
      'reopenTask': await patch(() => store.updateTask('e', done: false)),
    };

    final shared = jsonDecode(
      File('test/requests.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(sent, shared..remove('_about'));
  });
}
