import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_store.dart';

/// Notifications in memory.
class FakeDevice implements ReminderDevice {
  final scheduled = <int, PlannedReminder>{};

  /// Ids of scheduled notifications that are not reminders.
  final others = <int>{};
  int asked = 0;

  @override
  Future<List<int>> pending() async => [...others, ...scheduled.keys];

  @override
  Future<void> cancel(int id) async {
    others.remove(id);
    scheduled.remove(id);
  }

  @override
  Future<void> schedule(PlannedReminder reminder) async =>
      scheduled[reminder.id] = reminder;

  @override
  Future<void> askForExactTiming() async => asked++;
}

void main() {
  final now = DateTime(2027, 1, 5, 8, 30);
  const tenBefore = Duration(minutes: -10);

  CalendarEntry at(
    String title,
    DateTime start, {
    Duration? reminder = tenBefore,
    String? answer,
    bool cancelled = false,
    String location = '',
  }) => entry(
    title,
    start.toUtc(),
    start.add(const Duration(hours: 1)).toUtc(),
    reminder: reminder,
    answer: answer,
    cancelled: cancelled,
    location: location,
  );

  CalendarEntry allDay(String title, DateTime day, Duration reminder) => entry(
    title,
    day,
    day.add(const Duration(days: 1)),
    allDay: true,
    reminder: reminder,
  );

  group('planning', () {
    List<String> names(List<PlannedReminder> plan) => [
      for (final reminder in plan) reminder.title,
    ];

    test('counts back from the start, soonest first', () {
      final plan = planReminders([
        at('later', DateTime(2027, 1, 6, 9), location: 'Room 1'),
        at('soon', DateTime(2027, 1, 5, 12)),
      ], now: now);
      expect(names(plan), ['soon', 'later']);
      expect(plan.first.at, DateTime(2027, 1, 5, 11, 50).toUtc());
      expect(plan.first.body, '12:00 PM');
      expect(plan.last.body, '9:00 AM · Room 1');
    });

    test('writes the time as the phone\'s clock does', () {
      final plan = planReminders(
        [at('a', DateTime(2027, 1, 5, 15, 30))],
        now: now,
        use24HourClock: true,
      );
      expect(plan.single.body, '15:30');
    });

    test('an all-day event counts from its local midnight', () {
      final plan = planReminders([
        allDay(
          'on the day',
          DateTime.utc(2027, 1, 8),
          const Duration(hours: 9),
        ),
        allDay('before', DateTime.utc(2027, 1, 10), const Duration(hours: -15)),
      ], now: now);
      expect(plan.first.at, DateTime(2027, 1, 8, 9).toUtc());
      expect(plan.first.body, 'All day');
      expect(plan.last.at, DateTime(2027, 1, 9, 9).toUtc());
    });

    test('leaves out what should not ring', () {
      final soon = DateTime(2027, 1, 5, 12);
      expect(
        names(
          planReminders([
            at('none', soon, reminder: null),
            at('declined', soon, answer: 'declined'),
            at('cancelled', soon, cancelled: true),
            at('passed', DateTime(2027, 1, 5, 8, 35)),
            at('too far', DateTime(2027, 2, 6)),
            at('maybe', soon, answer: 'tentative'),
          ], now: now),
        ),
        ['maybe'],
      );
    });

    test('keeps the fifty soonest', () {
      final plan = planReminders([
        for (var i = 60; i > 0; i--) at('$i', now.add(Duration(hours: i))),
      ], now: now);
      expect(plan, hasLength(50));
      expect(plan.first.title, '1');
      expect(plan.last.title, '50');
    });

    test('gives each event a lasting id of its own, in the reminder range', () {
      List<int> ids() => [
        for (final reminder in planReminders([
          at('a', DateTime(2027, 1, 5, 12)),
          at('b', DateTime(2027, 1, 5, 12)),
        ], now: now))
          reminder.id,
      ];
      expect(ids(), ids());
      expect(ids().toSet(), hasLength(2));
      expect(ids().every(isReminderId), isTrue);
      expect(isReminderId(42), isFalse);
    });
  });

  group('keeping', () {
    late FakeStore server;
    late FakeDevice device;
    late ReminderKeeper keeper;

    setUp(() {
      server = FakeStore()..entries.add(at('a', DateTime(2027, 1, 5, 12)));
      device = FakeDevice()..others.add(7);
      keeper = ReminderKeeper(device, now: () => now);
    });

    List<String> titles() => [
      for (final reminder in device.scheduled.values) reminder.title,
    ];

    test('schedules what is ahead, and only that', () async {
      await keeper.refresh(server);
      expect(titles(), ['a']);
      expect(server.ranges.single.$1.isBefore(now.toUtc()), isTrue);
      expect(
        server.ranges.single.$2.isAfter(
          now.add(const Duration(days: 30)).toUtc(),
        ),
        isTrue,
      );
      server.entries
        ..clear()
        ..add(at('b', DateTime(2027, 1, 6, 12)));
      await keeper.refresh(server);
      expect(titles(), ['b']);
      expect(device.others, {7});
    });

    test('keeps the old ones when the server cannot be asked', () async {
      await keeper.refresh(server);
      server.fails = true;
      await keeper.refresh(server);
      expect(titles(), ['a']);
    });

    test('clears its own and no other', () async {
      await keeper.refresh(server);
      await keeper.clear();
      expect(device.scheduled, isEmpty);
      expect(device.others, {7});
    });

    test('a sign-out wins over a refresh still under way', () async {
      final refresh = keeper.refresh(server);
      await keeper.clear();
      await refresh;
      expect(device.scheduled, isEmpty);
    });

    test('asks for exact timing once, when a reminder was just set', () async {
      await keeper.refresh(server);
      expect(device.asked, 0);
      await keeper.refresh(server, ask: true);
      await keeper.refresh(server, ask: true);
      expect(device.asked, 1);
    });
  });

  group('Android', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    /// Schedules one reminder on a phone that refuses exact timing with
    /// [refusal], and returns the timings asked for.
    Future<List<Object?>> schedule({String? refusal}) async {
      final asked = <Object?>[];
      messenger.setMockMethodCallHandler(plugin, (call) async {
        final mode = call.arguments['platformSpecifics']['scheduleMode'];
        asked.add(mode);
        if (refusal != null && mode == 'exactAllowWhileIdle') {
          throw PlatformException(code: refusal);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(plugin, null));
      try {
        await PluginReminderDevice(icon: 'icon').schedule(
          PlannedReminder(
            id: 1,
            eventId: 'Lunch',
            title: 'Lunch',
            body: '',
            at: DateTime.now().toUtc().add(const Duration(hours: 1)),
          ),
        );
      } on PlatformException catch (error) {
        asked.add(error.code);
      }
      return asked;
    }

    test('rings on the minute', () async {
      expect(await schedule(), ['exactAllowWhileIdle']);
    });

    test('rings about then when exact timing is refused', () async {
      expect(await schedule(refusal: 'exact_alarms_not_permitted'), [
        'exactAllowWhileIdle',
        'inexactAllowWhileIdle',
      ]);
    });

    test('any other error is reported, not tried again', () async {
      expect(await schedule(refusal: 'invalid_icon'), [
        'exactAllowWhileIdle',
        'invalid_icon',
      ]);
    });
  });
}
