import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_phone_book.dart';
import 'fake_store.dart';

void main() {
  final today = DateTime(2027, 1, 5, 8, 30);
  late FakeStore server;
  late FakePhoneBook phone;

  setUp(() {
    server = FakeStore();
    phone = FakePhoneBook();
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> newEvent(WidgetTester tester) async {
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: true,
        now: () => today,
        phoneBook: phone,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byType(FloatingActionButton));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Lunch');
  }

  testWidgets('a contact is invited, and shown by name', (tester) async {
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tap(tester, find.text('Dana'));

    expect(find.text('Guests'), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
    expect(find.textContaining('@'), findsNothing);

    await tap(tester, find.text('Save'));
    expect(server.invited, [
      ['+12125550133'],
    ]);
  });

  testWidgets('a number can be typed, and one without a country asks', (
    tester,
  ) async {
    await newEvent(tester);
    Future<void> type(String number) async {
      await tap(tester, find.text('Add guests'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Name or number'),
        number,
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byIcon(Icons.dialpad));
    }

    await type('+44 7400 123456');
    await type('212 555 0199');
    phone.gaveUp = true;
    await type('212 555 0100');
    // Given up on the country: still on the picker, with nobody added.
    await tap(tester, find.byType(BackButton));
    await tap(tester, find.text('Save'));

    expect(server.invited, [
      ['+447400123456', '+12125550199'],
    ]);
  });

  testWidgets('with contacts refused, a number can still be typed', (
    tester,
  ) async {
    phone.saved = const [];
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Name or number'),
      '+12125550133',
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byIcon(Icons.dialpad));
    expect(find.text('+12125550133'), findsOneWidget);
  });

  testWidgets('a guest is listed once, and can be removed', (tester) async {
    await newEvent(tester);
    for (var i = 0; i < 2; i++) {
      await tap(tester, find.text('Add guests'));
      await tap(tester, find.text('Dana'));
    }
    expect(find.text('Dana'), findsOneWidget);

    await tap(tester, find.byTooltip('Remove Dana'));
    expect(find.text('Dana'), findsNothing);
    await tap(tester, find.text('Save'));
    expect(server.invited, [<String>[]]);
  });

  group('editing', () {
    Future<void> edit(WidgetTester tester) async {
      server.entries.add(
        entry(
          'Review',
          DateTime(2027, 1, 5, 10).toUtc(),
          DateTime(2027, 1, 5, 11).toUtc(),
          guests: const [
            Guest('+12125550133', answer: 'accepted'),
            Guest('+12125550188', answer: 'needs-action'),
          ],
        ),
      );
      await tester.pumpWidget(
        CalendarApp(
          store: server,
          theme: ThemeData(),
          visible: true,
          now: () => today,
          phoneBook: phone,
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Review'));
      await tap(tester, find.byTooltip('Edit'));
    }

    testWidgets('sends only who was added or removed', (tester) async {
      await edit(tester);
      await tap(tester, find.byTooltip('Remove Dana'));
      await tap(tester, find.text('Add guests'));
      await tap(tester, find.text('Alex'));
      await tap(tester, find.text('Save'));

      final (id, change) = server.guestChanges.single;
      expect(id, 'Review');
      expect(change.added, ['+12125550134']);
      expect(change.removed, ['+12125550133']);
    });

    testWidgets('with nothing changed sends nothing', (tester) async {
      await edit(tester);
      await tap(tester, find.text('Save'));
      expect(server.guestChanges, isEmpty);
      expect(server.updates, isEmpty);
    });
  });

  testWidgets('when saving fails, the chosen guests are still there', (
    tester,
  ) async {
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tap(tester, find.text('Dana'));
    server.fails = true;
    await tap(tester, find.text('Save'));

    expect(find.text("Couldn't save the event. Try again."), findsOneWidget);
    expect(find.text('Dana'), findsOneWidget);
  });

  testWidgets('my event says who is coming', (tester) async {
    server.entries.add(
      entry(
        'Review',
        DateTime(2027, 1, 5, 10).toUtc(),
        DateTime(2027, 1, 5, 11).toUtc(),
        guests: const [
          Guest('+12125550133', answer: 'accepted'),
          Guest('+12125550188', answer: 'tentative'),
          Guest('+12125550189', answer: 'declined'),
          Guest('+12125550190', answer: 'needs-action'),
        ],
      ),
    );
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: true,
        now: () => today,
        phoneBook: phone,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Review'));

    for (final (who, answer) in [
      ('Dana', 'Yes'),
      ('+12125550188', 'Maybe'),
      ('+12125550189', 'No'),
      ('+12125550190', 'No answer yet'),
    ]) {
      final row = find.ancestor(
        of: find.text(who),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: row, matching: find.text(answer)),
        findsOneWidget,
        reason: who,
      );
    }
  });

  testWidgets('a contact saved without a country is still shown by name', (
    tester,
  ) async {
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tap(tester, find.text('Alex'));

    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('+12125550134'), findsNothing);
  });

  testWidgets('a typed number that is a contact is offered by name', (
    tester,
  ) async {
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Name or number'),
      '+12125550133',
    );
    await tester.pumpAndSettle();

    expect(find.text('Invite Dana'), findsOneWidget);
  });

  testWidgets('the country question says whose number it is', (tester) async {
    await newEvent(tester);
    await tap(tester, find.text('Add guests'));
    await tap(tester, find.text('Alex'));

    expect(phone.asked, ['Alex']);
  });

  testWidgets('a chosen country still names the guest on the event', (
    tester,
  ) async {
    phone.chosen['212 555 0134'] = '+12125550134';
    server.entries.add(
      entry(
        'Review',
        DateTime(2027, 1, 5, 10).toUtc(),
        DateTime(2027, 1, 5, 11).toUtc(),
        guests: const [Guest('+12125550134', answer: 'accepted')],
      ),
    );
    await tester.pumpWidget(
      CalendarApp(
        store: server,
        theme: ThemeData(),
        visible: true,
        now: () => today,
        phoneBook: phone,
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Review'));

    expect(find.text('Alex'), findsOneWidget);
  });
}
