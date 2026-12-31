import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_store.dart';
import 'reminder_plan_test.dart' show FakeDevice;

void main() {
  final now = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;
  late FakeDevice device;
  late ValueNotifier<String?> open;

  setUp(() {
    server = FakeStore();
    device = FakeDevice();
    open = ValueNotifier(null);
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: true,
        now: () => now,
        reminders: ReminderKeeper(device, now: () => now),
        openEvent: open,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> showTasks(WidgetTester tester) async {
    await pump(tester);
    await tap(tester, find.text('Tasks'));
  }

  void put(
    String title, {
    DateTime? due,
    bool allDay = false,
    bool done = false,
    Duration? reminder,
  }) => server.taskList.add(
    CalendarTask(
      id: title,
      title: title,
      notes: '',
      due: due == null ? null : (at: due, allDay: allDay),
      done: done,
      reminder: reminder,
    ),
  );

  DateTime day(int d) => DateTime.utc(2027, 1, d);
  CalendarTask only() => server.taskList.single;

  testWidgets('lists tasks by when they are due, done ones folded away', (
    tester,
  ) async {
    put('late', due: day(4), allDay: true);
    put('now', due: day(5), allDay: true);
    put('soon', due: day(7), allDay: true);
    put('whenever');
    put('finished', done: true);
    await showTasks(tester);

    final order = [
      'Overdue',
      'late',
      'Today',
      'now',
      'Later',
      'soon',
      'No date',
      'whenever',
      'Done (1)',
    ];
    final tops = [for (final text in order) tester.getTopLeft(find.text(text))];
    expect([
      for (final top in tops) top.dy,
    ], [for (final top in tops) top.dy]..sort());
    expect(find.text('finished'), findsNothing);
    await tap(tester, find.text('Done (1)'));
    expect(find.text('finished'), findsOneWidget);
  });

  testWidgets('says when there is nothing to do', (tester) async {
    await showTasks(tester);
    expect(find.text('No tasks'), findsOneWidget);
  });

  testWidgets('a new task needs only a title', (tester) async {
    await showTasks(tester);
    await tap(tester, find.byTooltip('New task'));
    await tap(tester, find.text('Save'));
    expect(find.text('Add a title.'), findsOneWidget);
    // A reminder is counted from the due date, so there is none to choose.
    expect(find.text('Reminder'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Buy milk');
    await tap(tester, find.text('Save'));

    expect(
      (only().title, only().due, only().reminder),
      ('Buy milk', null, null),
    );
    expect(find.text('Buy milk'), findsOneWidget);
    expect(find.text('No date'), findsOneWidget);
  });

  testWidgets('a date, then a time and a reminder', (tester) async {
    await showTasks(tester);
    await tap(tester, find.byTooltip('New task'));
    await tester.enterText(find.byType(TextField).first, 'Call');
    await tap(tester, find.text('Add date'));
    await tap(tester, find.text('OK'));
    // Nothing reminds unless chosen.
    expect(find.text('None'), findsOneWidget);
    await tap(tester, find.text('Add time'));
    await tap(tester, find.text('OK'));
    await tap(tester, find.text('None'));
    await tap(tester, find.text('10 minutes before').last);
    await tap(tester, find.text('Save'));

    expect(only().due, (at: DateTime(2027, 1, 5, 9).toUtc(), allDay: false));
    expect(only().reminder, const Duration(minutes: -10));
    expect(device.scheduled.values.map((r) => (r.title, r.at)), [
      ('Call', DateTime(2027, 1, 5, 8, 50).toUtc()),
    ]);
  });

  testWidgets('ticking finishes a task and takes its reminder', (tester) async {
    put('Call', due: DateTime(2027, 1, 5, 12).toUtc(), reminder: Duration.zero);
    await showTasks(tester);

    await tap(tester, find.byType(Checkbox));

    expect(only().done, true);
    expect(device.scheduled, isEmpty);
    await tap(tester, find.text('Done (1)'));
    await tap(tester, find.byType(Checkbox));
    expect(only().done, false);
    expect(device.scheduled, hasLength(1));
  });

  testWidgets('changes a task and takes its date off', (tester) async {
    put('Call', due: day(7), allDay: true, reminder: const Duration(hours: 9));
    await showTasks(tester);
    await tap(tester, find.text('Call'));
    await tester.enterText(find.byType(TextField).first, 'Call back');
    await tap(tester, find.byTooltip('Remove date'));
    await tap(tester, find.text('Save'));

    expect(
      (only().title, only().due, only().reminder),
      ('Call back', null, null),
    );
  });

  testWidgets('deletes a task after asking', (tester) async {
    put('Call');
    await showTasks(tester);
    await tap(tester, find.text('Call'));
    await tap(tester, find.byTooltip('Delete'));
    await tap(tester, find.text('Delete'));

    expect(server.taskList, isEmpty);
    expect(find.text('No tasks'), findsOneWidget);
  });

  testWidgets('says what did not reach the server', (tester) async {
    put('Call');
    await showTasks(tester);
    server.fails = true;

    await tap(tester, find.byType(Checkbox));
    expect(find.text("Couldn't save the task. Try again."), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, false);

    await tap(tester, find.text('Call'));
    await tester.enterText(find.byType(TextField).first, 'Other');
    await tap(tester, find.text('Save'));
    expect(find.text("Couldn't save the task. Try again."), findsOneWidget);
  });

  testWidgets('says when tasks cannot be loaded, and tries again', (
    tester,
  ) async {
    put('Call');
    await pump(tester);
    server.fails = true;
    await tap(tester, find.text('Tasks'));
    expect(find.text("Couldn't load your tasks."), findsOneWidget);

    server.fails = false;
    await tap(tester, find.text('Try again'));
    expect(find.text('Call'), findsOneWidget);
  });

  testWidgets('a task with a date is on that day in Calendar', (tester) async {
    put('Pay rent', due: day(7), allDay: true);
    put('whenever');
    await pump(tester);

    expect(find.text('whenever'), findsNothing);
    // The box before the title is part of its text.
    await tap(tester, find.textContaining('Pay rent'));
    expect(find.text('Edit task'), findsOneWidget);
  });

  testWidgets('a tapped reminder shows its task', (tester) async {
    put('Call', due: DateTime(2027, 1, 5, 12).toUtc());
    await pump(tester);
    open.value = 'Call';
    await tester.pumpAndSettle();

    expect(find.text('Edit task'), findsOneWidget);
    expect(open.value, isNull);
  });
}
