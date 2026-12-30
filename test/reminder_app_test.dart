import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_store.dart';
import 'reminder_plan_test.dart' show FakeDevice;

void main() {
  final today = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;
  late FakeDevice device;
  late ValueNotifier<String?> open;

  setUp(() {
    server = FakeStore();
    device = FakeDevice();
    open = ValueNotifier(null);
  });

  Future<void> pump(WidgetTester tester, {bool visible = true}) async {
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: visible,
        now: () => today,
        reminders: ReminderKeeper(device, now: () => today),
        openEvent: open,
      ),
    );
    await tester.pumpAndSettle();
  }

  void put(String title) => server.entries.add(
    entry(
      title,
      DateTime(2027, 1, 5, 12).toUtc(),
      DateTime(2027, 1, 5, 13).toUtc(),
      location: 'Room $title',
      reminder: const Duration(minutes: -10),
    ),
  );

  testWidgets('a new event gets its reminder scheduled', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'New');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(device.scheduled.values.map((r) => r.title), ['New']);
    expect(device.asked, 1);
  });

  testWidgets('the chosen reminder is not cut off', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    final text = tester.renderObject<RenderBox>(
      find.text('10 minutes before').hitTestable(),
    );
    // A line of text squeezed into less than its height is cut.
    expect(
      text.size.height,
      greaterThanOrEqualTo(text.getMinIntrinsicHeight(text.size.width)),
    );
  });

  testWidgets('a deleted event loses its reminder', (tester) async {
    put('A');
    await pump(tester);
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(device.scheduled, isEmpty);
  });

  testWidgets('a tapped reminder opens its event', (tester) async {
    put('A');
    put('B');
    await pump(tester);
    open.value = 'B';
    await tester.pumpAndSettle();
    expect(find.text('Room B'), findsOneWidget);
    expect(open.value, isNull);
    // Another tap replaces the page that is open.
    open.value = 'A';
    await tester.pumpAndSettle();
    expect(find.text('Room A'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Upcoming'), findsOneWidget);
  });

  testWidgets('one tapped before the calendar was built opens too', (
    tester,
  ) async {
    put('A');
    open.value = 'A';
    await pump(tester);
    expect(find.text('Room A'), findsOneWidget);
  });

  testWidgets('one tapped while away from the month view opens', (
    tester,
  ) async {
    put('A');
    await pump(tester);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    await pump(tester, visible: false);
    open.value = 'A';
    await pump(tester);
    expect(find.text('Room A'), findsOneWidget);
  });

  testWidgets('one for an event that is gone opens nothing', (tester) async {
    await pump(tester);
    open.value = 'gone';
    await tester.pumpAndSettle();
    expect(find.text('No upcoming events'), findsOneWidget);
    expect(open.value, isNull);
  });
}
