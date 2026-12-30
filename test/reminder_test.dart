import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_store.dart';

void main() {
  final today = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;

  setUp(() => server = FakeStore());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: true,
        now: () => today,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// An event at noon today.
  void put({
    bool mine = true,
    bool allDay = false,
    bool cancelled = false,
    String? answer,
    Duration? reminder,
  }) => server.entries.add(
    entry(
      'Sync',
      allDay ? DateTime.utc(2027, 1, 6) : DateTime(2027, 1, 5, 12).toUtc(),
      allDay ? DateTime.utc(2027, 1, 7) : DateTime(2027, 1, 5, 13).toUtc(),
      mine: mine,
      allDay: allDay,
      cancelled: cancelled,
      answer: answer,
      reminder: reminder,
    ),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) =>
      tap(tester, find.text('Sync').first);

  Future<void> choose(WidgetTester tester, String label) async {
    await tap(tester, find.byType(DropdownButton<Duration?>));
    await tap(tester, find.text(label).last);
  }

  Future<Duration?> added(
    WidgetTester tester, [
    Future<void> Function()? change,
  ]) async {
    await pump(tester);
    await tap(tester, find.byTooltip('New event'));
    await tester.enterText(find.byType(TextField).first, 'New');
    await change?.call();
    await tap(tester, find.text('Save'));
    return server.entries.single.reminder;
  }

  testWidgets('a new event reminds ten minutes before', (tester) async {
    expect(await added(tester), const Duration(minutes: -10));
  });

  for (final (label, offset) in [
    ('None', null),
    ('At the start', Duration.zero),
    ('5 minutes before', const Duration(minutes: -5)),
    ('30 minutes before', const Duration(minutes: -30)),
    ('1 hour before', const Duration(hours: -1)),
    ('1 day before', const Duration(days: -1)),
  ]) {
    testWidgets('a new event can be saved with "$label"', (tester) async {
      expect(await added(tester, () => choose(tester, label)), offset);
    });
  }

  testWidgets('an all-day event starts with none', (tester) async {
    expect(
      await added(tester, () => tap(tester, find.text('All day'))),
      isNull,
    );
  });

  for (final (label, offset) in [
    ('On the day at 9:00 AM', const Duration(hours: 9)),
    ('The day before at 9:00 AM', const Duration(hours: -15)),
  ]) {
    testWidgets('an all-day event can remind "$label"', (tester) async {
      expect(
        await added(tester, () async {
          await tap(tester, find.text('All day'));
          await choose(tester, label);
        }),
        offset,
      );
    });
  }

  testWidgets("turning All day off again brings the timed one back", (
    tester,
  ) async {
    expect(
      await added(tester, () async {
        await choose(tester, '1 hour before');
        await tap(tester, find.text('All day'));
        await tap(tester, find.text('All day'));
      }),
      const Duration(hours: -1),
    );
  });

  group('changing an event', () {
    Future<void> edit(WidgetTester tester) async {
      await pump(tester);
      await open(tester);
      await tap(tester, find.byTooltip('Edit'));
    }

    testWidgets('sends the reminder only when it changed', (tester) async {
      put(reminder: const Duration(minutes: -15));
      await edit(tester);
      // One set elsewhere, which is not among the usual ones.
      expect(find.text('15 minutes before'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Renamed');
      await tap(tester, find.text('Save'));
      expect(server.updates.single.$2, 'Renamed');
      expect(server.reminders, isEmpty);
    });

    testWidgets('can change it, and take it off', (tester) async {
      put(reminder: const Duration(minutes: -10));
      await edit(tester);
      await choose(tester, 'None');
      await tap(tester, find.text('Save'));
      expect(server.reminders, [('Sync', null)]);
    });

    testWidgets('to all day drops a reminder made for a time', (tester) async {
      put(reminder: const Duration(minutes: -10));
      await edit(tester);
      await tap(tester, find.text('All day'));
      await tap(tester, find.text('Save'));
      expect(server.reminders, [('Sync', null)]);
    });

    testWidgets('shows the reminder on the event', (tester) async {
      put(reminder: const Duration(hours: -2));
      await pump(tester);
      await open(tester);
      expect(find.text('Reminder: 2 hours before'), findsOneWidget);
    });
  });

  group("someone else's meeting", () {
    testWidgets('has a reminder of my own to choose', (tester) async {
      put(mine: false, answer: 'accepted');
      await pump(tester);
      await open(tester);
      await choose(tester, '30 minutes before');
      expect(server.reminders, [('Sync', const Duration(minutes: -30))]);
      expect(server.updates.single, ('Sync', null, null, null));
      expect(find.text('30 minutes before'), findsOneWidget);
    });

    testWidgets('keeps the old one when saving fails', (tester) async {
      put(mine: false, answer: 'accepted');
      await pump(tester);
      await open(tester);
      server.fails = true;
      await choose(tester, '30 minutes before');
      expect(find.text('None'), findsOneWidget);
      expect(
        find.text("Couldn't save the reminder. Try again."),
        findsOneWidget,
      );
    });

    testWidgets('shows the one that saying Yes sets', (tester) async {
      put(mine: false, answer: 'needs-action');
      await pump(tester);
      await open(tester);
      await tap(tester, find.text('Yes'));
      expect(find.text('10 minutes before'), findsOneWidget);
    });

    testWidgets('that is cancelled offers none', (tester) async {
      put(mine: false, cancelled: true);
      await pump(tester);
      await open(tester);
      expect(find.byType(DropdownButton<Duration?>), findsNothing);
    });
  });
}
