import 'dart:async';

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

  /// An event at noon today, as [entry] describes it.
  void put(
    String title, {
    bool mine = true,
    String? answer,
    bool hasGuests = false,
    bool cancelled = false,
    bool repeats = false,
    bool allDay = false,
    String notes = '',
  }) => server.entries.add(
    entry(
      title,
      allDay ? DateTime.utc(2027, 1, 6) : DateTime(2027, 1, 5, 12).toUtc(),
      allDay ? DateTime.utc(2027, 1, 8) : DateTime(2027, 1, 5, 13).toUtc(),
      mine: mine,
      answer: answer,
      hasGuests: hasGuests,
      cancelled: cancelled,
      repeats: repeats,
      allDay: allDay,
      notes: notes,
    ),
  );

  Future<void> open(WidgetTester tester, String title) async {
    // A longer event is listed on each of its days.
    await tester.tap(find.text(title).first);
    await tester.pumpAndSettle();
  }

  TextDecoration? decoration(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text).last).style?.decoration;

  group('a meeting I will not attend', () {
    for (final (word, declined, cancelled) in [
      ('Declined', true, false),
      ('Cancelled', false, true),
    ]) {
      testWidgets('$word is crossed out and said so', (tester) async {
        final semantics = tester.ensureSemantics();
        put(
          'Sync',
          mine: false,
          answer: declined ? 'declined' : 'accepted',
          cancelled: cancelled,
        );
        await pump(tester);
        expect(decoration(tester, 'Sync'), TextDecoration.lineThrough);
        expect(find.bySemanticsLabel(RegExp(word)), findsOneWidget);
        await tester.tap(find.text('Month'));
        await tester.pumpAndSettle();
        expect(decoration(tester, 'Sync'), TextDecoration.lineThrough);
        await open(tester, 'Sync');
        expect(find.text(word), findsOneWidget);
        expect(decoration(tester, 'Sync'), TextDecoration.lineThrough);
        semantics.dispose();
      });
    }

    testWidgets('one I accepted, or might attend, looks normal', (
      tester,
    ) async {
      put('Yes', mine: false, answer: 'accepted');
      put('Perhaps', mine: false, answer: 'tentative');
      await pump(tester);
      expect(decoration(tester, 'Yes'), isNot(TextDecoration.lineThrough));
      expect(decoration(tester, 'Perhaps'), isNot(TextDecoration.lineThrough));
    });
  });

  Future<void> edit(WidgetTester tester, String title) async {
    await pump(tester);
    await open(tester, title);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  final titleField = find.widgetWithText(TextField, 'Title');

  group('editing my event', () {
    testWidgets('the form is filled in and sends only what changed', (
      tester,
    ) async {
      put('Lunch', notes: 'bring cash');
      await edit(tester, 'Lunch');
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('bring cash'), findsOneWidget);
      expect(find.text('12:00 PM'), findsOneWidget);
      await tester.enterText(titleField, 'Dinner');
      await save(tester);
      expect(server.updates, [('Lunch', 'Dinner', null, null)]);
      // Back on the calendar, which loaded again.
      expect(find.byTooltip('New event'), findsOneWidget);
      expect(server.ranges, hasLength(2));
    });

    testWidgets('a new time is sent with the old length', (tester) async {
      put('Lunch');
      await edit(tester, 'Lunch');
      await tester.tap(find.text('12:00 PM'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(TimePickerDialog),
              matching: find.byType(TextField),
            )
            .first,
        '2',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await save(tester);
      expect(server.updates.single.$4, (
        start: DateTime(2027, 1, 5, 14),
        end: DateTime(2027, 1, 5, 15),
        allDay: false,
      ));
    });

    testWidgets('nothing changed sends nothing', (tester) async {
      put('Lunch', notes: 'bring cash ');
      await edit(tester, 'Lunch');
      await save(tester);
      expect(server.updates, isEmpty);
      expect(find.byTooltip('New event'), findsOneWidget);
    });

    testWidgets('it needs a title, and a failure keeps what was typed', (
      tester,
    ) async {
      put('Lunch');
      await edit(tester, 'Lunch');
      await tester.enterText(titleField, ' ');
      await save(tester);
      expect(find.text('Add a title.'), findsOneWidget);
      server.fails = true;
      await tester.enterText(titleField, 'Dinner');
      await save(tester);
      expect(find.text("Couldn't save the event. Try again."), findsOneWidget);
      expect(find.text('Dinner'), findsOneWidget);
    });

    testWidgets('an all-day event shows its last day', (tester) async {
      put('Offsite', allDay: true);
      await edit(tester, 'Offsite');
      expect(find.text('Wed, Jan 6'), findsOneWidget);
      expect(find.text('Thu, Jan 7'), findsOneWidget);
      await save(tester);
      expect(server.updates, isEmpty);
    });

    testWidgets('an all-day event can be given times', (tester) async {
      put('Offsite', allDay: true);
      await edit(tester, 'Offsite');
      await tester.tap(find.text('All day'));
      await save(tester);
      expect(server.updates.single.$4, (
        start: DateTime(2027, 1, 6, 9),
        end: DateTime(2027, 1, 7, 10),
        allDay: false,
      ));
    });

    testWidgets('a repeating event keeps its dates, and says why', (
      tester,
    ) async {
      put('Weekly', repeats: true);
      await edit(tester, 'Weekly');
      expect(find.text('All day'), findsNothing);
      expect(find.text('Start'), findsNothing);
      expect(find.textContaining("can't be changed here"), findsOneWidget);
      await tester.enterText(titleField, 'Sync');
      await save(tester);
      expect(server.updates, [('Weekly', 'Sync', null, null)]);
    });

    testWidgets('with guests, the form says they will hear', (tester) async {
      put('Review', hasGuests: true);
      await edit(tester, 'Review');
      expect(find.text('Guests will be told of the change.'), findsOneWidget);
    });
  });

  Future<void> show(WidgetTester tester, String title) async {
    await pump(tester);
    await open(tester, title);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final inDialog = find.byType(AlertDialog);
  Finder button(String text) => find.widgetWithText(TextButton, text);

  group('deleting my event', () {
    testWidgets('asks first, and cancelling keeps it', (tester) async {
      put('Lunch');
      await show(tester, 'Lunch');
      await tap(tester, find.byTooltip('Delete'));
      expect(find.text('Delete this event?'), findsOneWidget);
      expect(find.textContaining('Guests'), findsNothing);
      await tap(tester, button('Cancel'));
      expect(server.deleted, isEmpty);
      expect(find.byTooltip('Delete'), findsOneWidget);
    });

    testWidgets('confirming removes it and goes back', (tester) async {
      put('Lunch');
      await show(tester, 'Lunch');
      await tap(tester, find.byTooltip('Delete'));
      await tap(tester, button('Delete'));
      expect(server.deleted, ['Lunch']);
      expect(find.text('Lunch'), findsNothing);
      expect(find.byTooltip('New event'), findsOneWidget);
    });

    testWidgets('says that repeats go, and that guests are told', (
      tester,
    ) async {
      put('Weekly', repeats: true, hasGuests: true);
      await show(tester, 'Weekly');
      await tap(tester, find.byTooltip('Delete'));
      expect(find.text('Delete all repeats of this event?'), findsOneWidget);
      expect(find.text('Guests will be told it is cancelled.'), findsOneWidget);
    });

    testWidgets('a failure stays on the page', (tester) async {
      put('Lunch');
      await show(tester, 'Lunch');
      server.fails = true;
      await tap(tester, find.byTooltip('Delete'));
      await tap(tester, button('Delete'));
      expect(
        find.text("Couldn't remove the event. Try again."),
        findsOneWidget,
      );
      expect(find.byTooltip('Delete'), findsOneWidget);
    });
  });

  group("someone else's meeting", () {
    Set<String> marked(WidgetTester tester) => tester
        .widget<SegmentedButton<String>>(find.byType(SegmentedButton<String>))
        .selected;

    testWidgets('cannot be edited, and shows my answer', (tester) async {
      put('Sync', mine: false, answer: 'tentative', hasGuests: true);
      await show(tester, 'Sync');
      expect(find.byTooltip('Edit'), findsNothing);
      expect(find.byTooltip('Delete'), findsNothing);
      expect(marked(tester), {'tentative'});
    });

    testWidgets('an unanswered one has nothing marked', (tester) async {
      put('Sync', mine: false, answer: 'needs-action', hasGuests: true);
      await show(tester, 'Sync');
      expect(marked(tester), <String>{});
    });

    testWidgets('a new answer is saved and shown', (tester) async {
      put('Sync', mine: false, answer: 'accepted', hasGuests: true);
      await show(tester, 'Sync');
      await tap(tester, find.text('No'));
      expect(server.answers, [('Sync', 'declined')]);
      expect(marked(tester), {'declined'});
      expect(find.text('Declined'), findsOneWidget);
      expect(server.ranges, hasLength(2));
    });

    testWidgets('a failed answer puts the old one back', (tester) async {
      put('Sync', mine: false, answer: 'accepted', hasGuests: true);
      await show(tester, 'Sync');
      server.fails = true;
      await tap(tester, find.text('No'));
      expect(marked(tester), {'accepted'});
      expect(
        find.text("Couldn't send your answer. Try again."),
        findsOneWidget,
      );
    });

    testWidgets('removing it says the organizer hears I declined', (
      tester,
    ) async {
      put('Sync', mine: false, answer: 'accepted', hasGuests: true);
      await show(tester, 'Sync');
      await tap(tester, button('Remove'));
      expect(find.text('Remove this meeting?'), findsOneWidget);
      expect(
        find.text('The organizer will be told you declined.'),
        findsOneWidget,
      );
      await tap(
        tester,
        find.descendant(of: inDialog, matching: button('Remove')),
      );
      expect(server.deleted, ['Sync']);
      expect(find.byTooltip('New event'), findsOneWidget);
    });

    testWidgets('removing an unanswered one answers No first', (tester) async {
      // The server tells the organizer nothing when such a meeting is removed.
      put('Sync', mine: false, answer: 'needs-action', hasGuests: true);
      await show(tester, 'Sync');
      await tap(tester, button('Remove'));
      expect(
        find.text('The organizer will be told you declined.'),
        findsOneWidget,
      );
      await tap(
        tester,
        find.descendant(of: inDialog, matching: button('Remove')),
      );
      expect(server.answers, [('Sync', 'declined')]);
      expect(server.deleted, ['Sync']);
    });

    for (final (name, answer, cancelled) in [
      ('one I declined', 'declined', false),
      ('a cancelled one', 'accepted', true),
      ('one I am not a guest of', null, false),
    ]) {
      testWidgets('removing $name tells nobody', (tester) async {
        put('Sync', mine: false, answer: answer, cancelled: cancelled);
        await show(tester, 'Sync');
        await tap(tester, button('Remove'));
        expect(inDialog, findsOneWidget);
        expect(find.textContaining('organizer'), findsNothing);
      });
    }

    testWidgets('a cancelled one, or one without me, offers only removal', (
      tester,
    ) async {
      put('Sync', mine: false, answer: 'accepted', cancelled: true);
      put('Talk', mine: false);
      await pump(tester);
      for (final title in ['Sync', 'Talk']) {
        await open(tester, title);
        expect(find.byType(SegmentedButton<String>), findsNothing);
        expect(button('Remove'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('nothing can be tapped twice while it is being sent', (
    tester,
  ) async {
    final done = Completer<void>();
    put('Sync', mine: false, answer: 'accepted', hasGuests: true);
    await show(tester, 'Sync');
    server.wait = done.future;
    await tester.tap(find.text('No'));
    await tester.pump();
    await tester.tap(find.text('Maybe'));
    await tester.tap(button('Remove'));
    await tester.pump();
    expect(inDialog, findsNothing);
    done.complete();
    await tester.pumpAndSettle();
    expect(server.answers, [('Sync', 'declined')]);
  });
}
