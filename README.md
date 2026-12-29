# NumberInbox calendar

The calendar screens of NumberInbox: upcoming events, a month view, event
details and the form for a new event. [kalender](https://pub.dev/packages/kalender)
draws the views.

The host app passes `CalendarApp` a theme and a `CalendarStore`, which loads and
saves the events. This package knows nothing of servers or sign-in. The superapp
includes it as a submodule.

With Flutter 3.47.9:

```bash
flutter test
```
