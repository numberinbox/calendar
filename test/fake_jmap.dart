import 'package:numberinbox_calendar/numberinbox_calendar.dart';

const me = '+12125550132@numberinbox.test';
const organizer = '+12125550131@numberinbox.test';

/// A mail server that answers each method from [replies] and records calls.
class FakeJmap {
  FakeJmap(this.replies);

  final Map<String, Object? Function(Map<String, Object?> args)> replies;
  final calls = <(String, Map<String, Object?>)>[];
  final answered = <(String, String)>[];

  late final store = JmapCalendarStore(
    calls: (sent) async => [
      for (final (method, args) in sent)
        () {
          calls.add((method, args));
          return (replies[method]!(args) as Map).cast<String, dynamic>();
        }(),
    ],
    address: () async => me,
    answerMeeting: (id, status) async => answered.add((id, status)),
  );

  /// What the last call sent.
  dynamic get sent => calls.last.$2;
}

/// A server holding [events].
FakeJmap listing(List<Map<String, Object?>> events) => FakeJmap({
  'CalendarEvent/query': (_) => {
    'ids': [for (final event in events) event['id']],
  },
  'CalendarEvent/get': (_) => {'list': events},
});

Map<String, Object?> calendars(Map<String, Object?> _) => {
  'list': [
    {'id': 'x', 'isDefault': false},
    {'id': 'b', 'isDefault': true},
  ],
};

FakeJmap adding() => FakeJmap({
  'Calendar/get': calendars,
  'CalendarEvent/set': (_) => {
    'created': {
      'new': {'id': 'e'},
    },
  },
});

FakeJmap updating() => FakeJmap({
  'CalendarEvent/set': (_) => {
    'updated': {'e': null},
  },
});

Map<String, Object?> alert(String offset, {String relativeTo = 'start'}) => {
  '@type': 'Alert',
  'trigger': {
    '@type': 'OffsetTrigger',
    'offset': offset,
    'relativeTo': relativeTo,
  },
  'action': 'display',
};
