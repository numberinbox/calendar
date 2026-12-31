import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

import 'fake_jmap.dart';
import 'fake_store.dart';

const mail = 'numberinbox:email/abc?at=2027-01-05T08%3A00%3A00Z';
const chat = 'matrix:roomid/room:numberinbox.com/e/event';

void main() {
  group('on the server', () {
    FakeJmap addingTask() => FakeJmap({
      'Calendar/get': (_) => {
        'list': [
          {'id': 't', 'name': 'Tasks'},
        ],
      },
      'CalendarEvent/set': (_) => <String, Object?>{},
    });

    Future<Map> added(String? link) async {
      final server = addingTask();
      await server.store.addTask(
        title: 'Reply',
        notes: '',
        due: null,
        reminder: null,
        link: link,
      );
      return server.sent['create']['new'] as Map;
    }

    test('a task keeps the link to where it came from', () async {
      expect((await added(mail))['links'], {
        'source': {'@type': 'Link', 'href': mail, 'rel': 'describedby'},
      });
      expect(await added(null), isNot(contains('links')));
    });

    test('reads back only links the app can open', () async {
      Map<String, Object?> task(String id, String? href) => {
        '@type': 'Task',
        'id': id,
        'title': id,
        if (href != null)
          'links': {
            'other': {'@type': 'Link', 'href': href},
          },
      };
      final server = FakeJmap({
        'Calendar/get': (_) => {
          'list': [
            {'id': 't', 'name': 'Tasks'},
          ],
        },
        'CalendarEvent/query': (_) => {'ids': []},
        'CalendarEvent/get': (_) => {
          'list': [
            task('mail', mail),
            task('chat', chat),
            task('web', 'https://example.com/'),
            task('none', null),
          ],
        },
      });

      final links = [for (final t in await server.store.tasks()) t.link];

      expect(links, [mail, chat, null, null]);
      expect(server.sent['properties'], contains('links'));
    });
  });

  group('in the app', () {
    late FakeStore server;
    late ValueNotifier<TaskDraft?> draft;
    late int closed;
    late List<String> opened;
    late Future<bool> Function(String) answer;

    setUp(() {
      server = FakeStore();
      draft = ValueNotifier(null);
      closed = 0;
      opened = [];
      answer = (_) async => true;
    });

    Widget app({bool visible = true, bool links = true}) => CalendarApp(
      store: server,
      theme: ThemeData(),
      visible: visible,
      now: () => DateTime(2027, 1, 5, 8, 30),
      newTask: draft,
      onDraftClosed: () => closed++,
      openLink: links
          ? (link) {
              opened.add(link);
              return answer(link);
            }
          : null,
    );

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> pump(WidgetTester tester, {bool visible = true}) async {
      await tester.pumpWidget(app(visible: visible));
      await tester.pumpAndSettle();
    }

    String title(WidgetTester tester) => tester
        .widget<TextField>(find.widgetWithText(TextField, 'Title'))
        .controller!
        .text;

    testWidgets('a draft fills in a new task, saved only by Save', (
      tester,
    ) async {
      await pump(tester);
      draft.value = (title: 'Lunch on Friday?', link: chat);
      await tester.pumpAndSettle();

      expect(find.text('New task'), findsOneWidget);
      expect(title(tester), 'Lunch on Friday?');
      expect(server.taskList, isEmpty);
      expect(draft.value, isNull);
      expect(closed, 0);

      await tap(tester, find.text('Save'));

      expect(server.taskList.single.title, 'Lunch on Friday?');
      expect(server.taskList.single.link, chat);
      expect(closed, 1);
    });

    testWidgets('leaving a drafted task saves nothing', (tester) async {
      await pump(tester);
      draft.value = (title: 'Invoice', link: mail);
      await tester.pumpAndSettle();

      await tap(tester, find.byType(BackButton));

      expect(server.taskList, isEmpty);
      expect(closed, 1);
    });

    testWidgets('a draft made elsewhere opens when Calendar comes up', (
      tester,
    ) async {
      await pump(tester, visible: false);
      draft.value = (title: 'Invoice', link: mail);
      await tester.pumpAndSettle();
      expect(find.text('New task'), findsNothing);

      await pump(tester);

      expect(title(tester), 'Invoice');
    });

    testWidgets('a draft from before the app was built opens', (tester) async {
      draft.value = (title: 'Invoice', link: mail);

      await pump(tester);

      expect(title(tester), 'Invoice');
    });

    Future<void> editTask(WidgetTester tester, String? link) async {
      server.taskList.add(
        CalendarTask(
          id: 'a',
          title: 'Reply',
          notes: '',
          due: null,
          done: false,
          link: link,
        ),
      );
      await pump(tester);
      await tap(tester, find.text('Tasks'));
      await tap(tester, find.text('Reply'));
    }

    for (final (link, action, gone) in [
      (mail, 'Open email', 'This email is no longer there.'),
      (chat, 'Open chat message', 'This message is no longer there.'),
    ]) {
      testWidgets('$action opens what the task came from', (tester) async {
        await editTask(tester, link);

        await tap(tester, find.text(action));

        expect(opened, [link]);
        expect(find.text(gone), findsNothing);
      });

      testWidgets('$action says when it is gone', (tester) async {
        answer = (_) async => false;
        await editTask(tester, link);

        await tap(tester, find.text(action));

        expect(find.text(gone), findsOneWidget);
      });
    }

    testWidgets('a failed lookup can be tried again', (tester) async {
      answer = (_) async => throw const CalendarFailure('network');
      await editTask(tester, mail);

      await tap(tester, find.text('Open email'));

      expect(find.text("Couldn't open it. Try again."), findsOneWidget);
      answer = (_) async => true;
      await tap(tester, find.text('Open email'));
      expect(find.text("Couldn't open it. Try again."), findsNothing);
    });

    testWidgets('a task without a link offers nothing to open', (tester) async {
      await editTask(tester, null);

      expect(find.text('Open email'), findsNothing);
      expect(find.text('Open chat message'), findsNothing);
    });
  });
}
