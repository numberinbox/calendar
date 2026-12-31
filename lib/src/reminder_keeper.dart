import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:numberinbox_calendar/src/calendar_store.dart';
import 'package:numberinbox_calendar/src/calendar_task.dart';
import 'package:numberinbox_calendar/src/reminder_plan.dart';
import 'package:timezone/timezone.dart' as tz;

/// What the phone does for reminders.
abstract interface class ReminderDevice {
  /// Ids of the notifications waiting to be shown, anyone's.
  Future<List<int>> pending();
  Future<void> cancel(int id);
  Future<void> schedule(PlannedReminder reminder);

  /// Asks to be allowed to ring on the minute, where that needs asking.
  Future<void> askForExactTiming();
}

/// Keeps the phone's scheduled reminders in step with the calendar.
class ReminderKeeper {
  ReminderKeeper(this.device, {this.now = DateTime.now});

  final ReminderDevice device;
  final DateTime Function() now;

  Future<void> _last = Future.value();

  /// Counts sign-outs, so a refresh begun before one schedules nothing.
  int _cleared = 0;
  bool _asked = false;

  /// Schedules anew from [store]. With [ask], after a reminder was chosen, it
  /// may ask for exact timing.
  Future<void> refresh(CalendarStore store, {bool ask = false}) {
    final cleared = _cleared;
    return _queue(() async {
      final from = now();
      // A day more on each side: all-day events are UTC days, and a reminder
      // can come a day before its event.
      final entries = await store.events(
        from: from.subtract(const Duration(days: 1)).toUtc(),
        to: from.add(const Duration(days: 32)).toUtc(),
      );
      final tasks = await store.tasks();
      if (cleared != _cleared) return;
      final plan = planReminders(
        [...entries, ...tasks.map(asEntry).nonNulls],
        now: now(),
        use24HourClock: PlatformDispatcher.instance.alwaysUse24HourFormat,
      );
      await _removeAll();
      for (final reminder in plan) {
        if (cleared != _cleared) return;
        await device.schedule(reminder);
      }
      if (ask && plan.isNotEmpty && !_asked) {
        _asked = true;
        await device.askForExactTiming();
      }
    });
  }

  /// Removes every reminder, for a sign-out.
  Future<void> clear() {
    _cleared++;
    return _queue(_removeAll);
  }

  Future<void> _removeAll() async {
    for (final id in await device.pending()) {
      if (isReminderId(id)) await device.cancel(id);
    }
  }

  /// One at a time. A failure leaves the reminders as they are.
  Future<void> _queue(Future<void> Function() work) =>
      _last = _last.then((_) async {
        try {
          await work();
        } catch (error) {
          // A CalendarFailure carries only a reason; anything else, its type.
          debugPrint(
            'Calendar: reminders failed: '
            '${error is CalendarFailure ? error : error.runtimeType}',
          );
        }
      });
}

/// The key of the event's id in a reminder's payload.
const reminderPayloadKey = 'calendar_event';

/// The event a tapped notification is about, if it is a reminder.
String? reminderEventId(String? payload) {
  if (payload == null) return null;
  try {
    final data = jsonDecode(payload);
    return data is Map ? data[reminderPayloadKey] as String? : null;
  } on FormatException {
    return null;
  }
}

/// Reminders through the notification library the whole app uses.
class PluginReminderDevice implements ReminderDevice {
  PluginReminderDevice({required this.icon});

  /// The Android small icon's resource name.
  final String icon;

  final _plugin = FlutterLocalNotificationsPlugin();

  @override
  Future<List<int>> pending() async => [
    for (final request in await _plugin.pendingNotificationRequests())
      request.id,
  ];

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);

  @override
  Future<void> schedule(PlannedReminder reminder) async {
    Future<void> at(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      reminder.id,
      reminder.title,
      reminder.body,
      tz.TZDateTime.from(reminder.at, tz.UTC),
      NotificationDetails(
        android: AndroidNotificationDetails(
          'Reminders',
          'Reminders',
          icon: icon,
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.event,
          visibility: NotificationVisibility.private,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      androidScheduleMode: mode,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: jsonEncode({reminderPayloadKey: reminder.eventId}),
    );

    try {
      await at(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException catch (error) {
      // Android may refuse exact timing: it then rings some minutes late.
      if (error.code != 'exact_alarms_not_permitted') rethrow;
      await at(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  @override
  Future<void> askForExactTiming() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    if (await android.canScheduleExactNotifications() ?? true) return;
    await android.requestExactAlarmsPermission();
  }
}
