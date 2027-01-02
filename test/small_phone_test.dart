import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_store.dart';

void main() {
  final today = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;

  setUp(() => server = FakeStore());

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    // The smallest iPhone the app runs on.
    tester.view.physicalSize = const Size(750, 1334);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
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

  int lines(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    return paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        )
        .map((box) => box.top)
        .toSet()
        .length;
  }

  testWidgets('with the largest text, the button and its name fit', (
    tester,
  ) async {
    await pump(tester, textScale: 3.1);

    final button = tester.getRect(find.byType(FloatingActionButton));
    expect(button.left, greaterThanOrEqualTo(16));
    expect(button.right, 375 - 16);
    expect(button.height, closeTo(60, 0.01));
    expect(lines(tester, 'New event'), 1);
    final name = tester.getRect(find.text('New event'));
    expect(name.top, greaterThanOrEqualTo(button.top));
    expect(name.bottom, lessThanOrEqualTo(button.bottom));
  });

  testWidgets('the form tells the time as the phone does', (tester) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    await pump(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.textContaining('AM'), findsNothing);
    expect(find.text('09:00'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
  });

  testWidgets('with the largest text, Start and End stay whole', (
    tester,
  ) async {
    await pump(tester, textScale: 3.1);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    for (final label in ['Start', 'End']) {
      await tester.scrollUntilVisible(
        find.text(label),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(lines(tester, label), 1, reason: label);
    }
  });

  testWidgets('with the largest text, the task screens fit', (tester) async {
    server.taskList.add(
      CalendarTask(
        id: 'long',
        title: 'Collect the parcel from the post office before it goes back',
        notes: '',
        due: (at: DateTime.utc(2027, 1, 5, 17, 30), allDay: false),
        done: false,
      ),
    );
    await pump(tester, textScale: 3.1);
    for (final label in ['Calendar', 'Tasks']) {
      expect(lines(tester, label), 1, reason: label);
    }
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    // The row is taller than the screen, so its middle is out of sight.
    await tester.tapAt(
      tester.getTopLeft(find.textContaining('Collect')) + const Offset(8, 8),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit task'), findsOneWidget);
    // An overflow would have failed the test by now.
  });

  testWidgets('with the largest text, Upcoming and Month stay whole', (
    tester,
  ) async {
    await pump(tester, textScale: 3.1);

    for (final label in ['Upcoming', 'Month']) {
      expect(lines(tester, label), 1, reason: label);
    }
  });

  testWidgets('with the largest text, the answers stay whole', (tester) async {
    server.entries.add(
      entry(
        'Sync',
        DateTime(2027, 1, 5, 12).toUtc(),
        DateTime(2027, 1, 5, 13).toUtc(),
        mine: false,
        answer: 'accepted',
      ),
    );
    await pump(tester, textScale: 3.1);
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();

    for (final label in ['Yes', 'Maybe', 'No']) {
      await tester.scrollUntilVisible(
        find.text(label),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(lines(tester, label), 1, reason: label);
    }
  });

  testWidgets('with the largest text, a reminder can be chosen', (
    tester,
  ) async {
    await pump(tester, textScale: 3.1);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final picker = find.byType(DropdownButton<Duration?>);
    await tester.scrollUntilVisible(
      picker,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(picker);
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('5 minutes before').last);
    await tester.pumpAndSettle();
    // An overflow would have failed the test by now.
    expect(find.text('5 minutes before'), findsOneWidget);
  });

  testWidgets('with the largest text, a failed load fits and can be retried', (
    tester,
  ) async {
    // The test font is about twice as wide as a real one.
    final font = File(
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    ).readAsBytesSync();
    await tester.runAsync(
      (FontLoader(
        'Roboto',
      )..addFont(Future.value(font.buffer.asByteData()))).load,
    );
    server.fails = true;
    await pump(tester, textScale: 3.1);
    expect(tester.takeException(), isNull);
    expect(lines(tester, "Couldn't load your calendar."), lessThan(4));

    server.fails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No upcoming events'), findsOneWidget);
  });
}
