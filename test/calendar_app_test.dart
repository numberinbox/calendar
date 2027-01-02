import 'dart:ffi' hide Size;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';
import 'package:numberinbox_calendar/src/calendar_event.dart';

import 'fake_store.dart';

/// Moves this test process to [zone], as the phone's settings would.
void useTimeZone(String zone) {
  final c = DynamicLibrary.process();
  final malloc = c
      .lookupFunction<
        Pointer<Uint8> Function(UintPtr),
        Pointer<Uint8> Function(int)
      >('malloc');
  final setenv = c
      .lookupFunction<
        Int Function(Pointer<Uint8>, Pointer<Uint8>, Int),
        int Function(Pointer<Uint8>, Pointer<Uint8>, int)
      >('setenv');
  final tzset = c.lookupFunction<Void Function(), void Function()>('tzset');
  Pointer<Uint8> text(String value) =>
      malloc(value.length + 1)
        ..asTypedList(value.length + 1).setAll(0, [...value.codeUnits, 0]);
  setenv(text('TZ'), text(zone), 1);
  tzset();
}

void main() {
  // Clocks change here on 14 March 2027.
  useTimeZone('America/New_York');

  final today = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;

  setUp(() {
    server = FakeStore();
  });

  Future<void> pump(
    WidgetTester tester, {
    bool visible = true,
    DateTime? now,
  }) async {
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: visible,
        now: () => now ?? today,
      ),
    );
    await tester.pumpAndSettle();
  }

  void lunch() => server.entries.add(
    entry(
      'Lunch',
      DateTime(2027, 1, 5, 12).toUtc(),
      DateTime(2027, 1, 5, 13).toUtc(),
      notes: 'bring cash',
      location: 'Cafe',
    ),
  );

  test('an all-day event keeps its dates in every time zone', () {
    final event = AppEvent(
      entry(
        'Holiday',
        DateTime.utc(2027, 1, 6),
        DateTime.utc(2027, 1, 8),
        allDay: true,
      ),
    );
    expect(event.isAllDay, true);
    expect(event.start.toLocal(), DateTime(2027, 1, 6));
    expect(event.end.toLocal(), DateTime(2027, 1, 8));
  });

  testWidgets('a weekly event keeps its local time when the clocks change', (
    tester,
  ) async {
    // The server repeats 10:00 in New York as two UTC times.
    for (final (title, start) in [
      ('Winter class', DateTime.utc(2027, 3, 8, 15)),
      ('Summer class', DateTime.utc(2027, 3, 15, 14)),
    ]) {
      server.entries.add(
        entry(title, start, start.add(const Duration(hours: 1)), repeats: true),
      );
    }
    await pump(tester, now: DateTime(2027, 3, 8, 8));
    expect(find.text('Mon, Mar 8, 10:00 AM – 11:00 AM'), findsOneWidget);
    expect(find.text('Mon, Mar 15, 10:00 AM – 11:00 AM'), findsOneWidget);
  });

  testWidgets('nothing is asked for until the tab is shown', (tester) async {
    await pump(tester, visible: false);
    expect(server.ranges, isEmpty);
    await pump(tester);
    expect(server.ranges, hasLength(1));
  });

  testWidgets('each return to the tab loads again', (tester) async {
    await pump(tester);
    await pump(tester, visible: false);
    lunch();
    await pump(tester);
    expect(server.ranges, hasLength(2));
    expect(find.text('Lunch'), findsOneWidget);
  });

  testWidgets('an upcoming event opens its details', (tester) async {
    lunch();
    await pump(tester);
    expect(find.text('No upcoming events'), findsNothing);
    await tester.tap(find.text('Lunch'));
    await tester.pumpAndSettle();
    expect(find.text('Cafe'), findsOneWidget);
    expect(find.text('bring cash'), findsOneWidget);
    expect(find.textContaining('12:00 PM – 1:00 PM'), findsOneWidget);
  });

  testWidgets('Calendar owns its amber theme and New event gradient', (
    tester,
  ) async {
    await pump(tester);
    final newEvent = find.byType(FloatingActionButton);
    final context = tester.element(newEvent);
    final theme = Theme.of(context);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
      'NumberInbox Calendar',
    );
    expect(theme.colorScheme.primary, const Color(0xFFA4570A));
    expect(theme.colorScheme.primaryContainer, const Color(0xFFFFF3DA));
    expect(theme.colorScheme.error, ThemeData().colorScheme.error);
    expect(theme.scaffoldBackgroundColor, ThemeData().scaffoldBackgroundColor);
    expect(theme.textSelectionTheme.cursorColor, const Color(0xFFA4570A));

    final ink = tester.widget<Ink>(
      find.descendant(of: newEvent, matching: find.byType(Ink)),
    );
    final gradient =
        (ink.decoration! as BoxDecoration).gradient! as LinearGradient;
    expect(gradient.colors, const [
      Color(0xFF86430A),
      Color(0xFFA4570A),
      Color(0xFFAB5D07),
    ]);
    for (final color in gradient.colors) {
      expect(
        1.05 / (color.computeLuminance() + 0.05),
        greaterThanOrEqualTo(4.5),
      );
    }

    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    final titleField = tester.element(find.widgetWithText(TextField, 'Title'));
    final formTheme = Theme.of(titleField);
    expect(formTheme.colorScheme.primary, const Color(0xFFA4570A));
    expect(
      formTheme.inputDecorationTheme.focusedBorder!.borderSide.color,
      const Color(0xFFA4570A),
    );
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('the create button says what it starts, beside the pencil', (
    tester,
  ) async {
    await pump(tester);
    final button = find.byType(FloatingActionButton);
    Finder inButton(Finder finder) =>
        find.descendant(of: button, matching: finder);

    Future<void> expectPencil(String label) async {
      expect(inButton(find.text(label)), findsOneWidget);
      // A pill, as Mail's is: round when the pencil is alone.
      expect(
        tester
            .widget<RawMaterialButton>(inButton(find.byType(RawMaterialButton)))
            .shape,
        const StadiumBorder(),
      );
      // The type of Mail's Compose.
      final style = DefaultTextStyle.of(
        tester.element(inButton(find.text(label))),
      ).style;
      expect((style.fontSize, style.fontWeight), (16, FontWeight.w500));
      final picture = tester.widget<SvgPicture>(
        inButton(find.byType(SvgPicture)),
      );
      final loader = picture.bytesLoader as SvgAssetLoader;
      expect(
        (loader.packageName, loader.assetName),
        ('numberinbox_calendar', 'assets/compose.svg'),
      );
      // The icon is really there to load.
      await tester.runAsync(() => loader.loadBytes(tester.element(button)));
    }

    await expectPencil('New event');
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    await expectPencil('New task');
  });

  group('scrolling leaves only the pencil, to show more of', () {
    Finder label(String text) => find.descendant(
      of: find.byType(FloatingActionButton),
      matching: find.text(text),
    );

    Future<void> scroll(WidgetTester tester, Finder from, double by) async {
      await tester.drag(from, Offset(0, by));
      await tester.pumpAndSettle();
    }

    testWidgets('the upcoming events', (tester) async {
      for (var day = 5; day < 35; day++) {
        server.entries.add(
          entry(
            'Call $day',
            DateTime(2027, 1, day, 12).toUtc(),
            DateTime(2027, 1, day, 13).toUtc(),
          ),
        );
      }
      await pump(tester);
      expect(label('New event'), findsOneWidget);

      await scroll(tester, find.text('Call 7'), -300);
      expect(label('New event'), findsNothing);
      // Still named for a long press and a screen reader.
      expect(find.byTooltip('New event'), findsOneWidget);
      expect(
        tester.getSize(find.byType(FloatingActionButton)),
        const Size(60, 60),
      );

      await scroll(tester, find.textContaining('Call').first, 2000);
      expect(label('New event'), findsOneWidget);
    });

    testWidgets('the tasks, and the name is back on another section', (
      tester,
    ) async {
      for (var i = 0; i < 30; i++) {
        server.taskList.add(
          CalendarTask(
            id: '$i',
            title: 'Task $i',
            notes: '',
            due: null,
            done: false,
          ),
        );
      }
      await pump(tester);
      await tester.tap(find.text('Tasks'));
      await tester.pumpAndSettle();

      await scroll(tester, find.byType(ListView), -300);
      expect(label('New task'), findsNothing);
      await scroll(tester, find.byType(ListView), 2000);
      expect(label('New task'), findsOneWidget);

      await scroll(tester, find.byType(ListView), -300);
      await tester.tap(find.text('Calendar'));
      await tester.pumpAndSettle();
      expect(label('New event'), findsOneWidget);
    });

    testWidgets('the month, which never scrolls', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      expect(label('New event'), findsNothing);
      expect(find.byTooltip('New event'), findsOneWidget);

      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      expect(label('New event'), findsOneWidget);
    });
  });

  testWidgets('an empty calendar says so', (tester) async {
    await pump(tester);
    expect(find.text('No upcoming events'), findsOneWidget);
  });

  testWidgets('a failure can be retried', (tester) async {
    server.fails = true;
    await pump(tester);
    expect(find.text("Couldn't load your calendar."), findsOneWidget);
    server.fails = false;
    lunch();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text("Couldn't load your calendar."), findsNothing);
  });

  testWidgets('the month shows events and loads the months it moves to', (
    tester,
  ) async {
    lunch();
    await pump(tester);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);
    expect(find.text('Wed'), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text('February 2027'), findsOneWidget);
    final (from, to) = server.ranges.last;
    expect(from.isBefore(DateTime.utc(2027, 2, 1)), true);
    expect(to.isAfter(DateTime.utc(2027, 2, 28)), true);
  });

  testWidgets('a new event needs a title, then shows in the list', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Add a title.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Review');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(server.entries.single.start, DateTime(2027, 1, 5, 9));
    expect(server.entries.single.end, DateTime(2027, 1, 5, 10));
  });

  testWidgets('an all-day event ends the day after its last', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Off');
    await tester.tap(find.text('All day'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(server.entries.single.allDay, true);
    expect(server.entries.single.start, DateTime(2027, 1, 5));
    expect(server.entries.single.end, DateTime(2027, 1, 6));
  });

  testWidgets('a refused save stays on the form', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Review');
    server.fails = true;
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't save the event. Try again."), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);
  });
}
