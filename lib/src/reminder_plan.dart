// The planner is adapted from Taskwise's shared/lib/src/logic/reminder_schedule.dart
// at commit c19a978, without its repeats (the server lists each one), lists and
// snoozes. https://github.com/Krkr8/taskwise
//
// MIT License, Copyright (c) 2026 Krkr8
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

import 'package:flutter/material.dart';
import 'package:numberinbox_calendar/src/calendar_store.dart';

/// One notification the phone should show.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.eventId,
    required this.title,
    required this.body,
    required this.at,
  });

  final int id;
  final String eventId;
  final String title;
  final String body;

  /// A UTC instant.
  final DateTime at;
}

/// Reminders have notification ids of their own, from here to the last one.
const _firstId = 0x70000000;

bool isReminderId(int id) => id >= _firstId;

/// The reminders of [entries] still to come, soonest first. iOS keeps at most 64
/// pending, so only [limit] are returned.
List<PlannedReminder> planReminders(
  Iterable<CalendarEntry> entries, {
  required DateTime now,
  Duration horizon = const Duration(days: 30),
  int limit = 50,
  bool use24HourClock = false,
}) {
  final until = now.add(horizon);
  final plan = <PlannedReminder>[];
  for (final entry in entries) {
    final offset = entry.reminder;
    if (offset == null || entry.cancelled || entry.answer == 'declined') {
      continue;
    }
    final start = entry.start;
    // An all-day event is a date: its reminder is a time on the clock here,
    // which stays the same across a change of clocks.
    final at = entry.allDay
        ? DateTime(start.year, start.month, start.day, 0, offset.inMinutes)
        : start.add(offset).toLocal();
    if (!at.isAfter(now) || at.isAfter(until)) continue;
    plan.add(
      PlannedReminder(
        id: _stableId(entry.id),
        eventId: entry.id,
        title: entry.title.isEmpty ? '(No title)' : entry.title,
        body: [
          if (entry.task != null) 'Task',
          if (!entry.allDay)
            const DefaultMaterialLocalizations().formatTimeOfDay(
              TimeOfDay.fromDateTime(start.toLocal()),
              alwaysUse24HourFormat: use24HourClock,
            )
          else if (entry.task == null)
            'All day',
          if (entry.location.isNotEmpty) entry.location,
        ].join(' · '),
        at: at.toUtc(),
      ),
    );
  }
  plan.sort((a, b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
  return plan.length <= limit ? plan : plan.sublist(0, limit);
}

/// FNV-1a, the same on every run, unlike [String.hashCode].
int _stableId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return _firstId + (hash & 0x0FFFFFFF);
}
