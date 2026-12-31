import 'package:flutter/material.dart';
import 'package:kalender/kalender.dart';
import 'package:numberinbox_calendar/src/calendar_brand.dart';
import 'package:numberinbox_calendar/src/calendar_event.dart';
import 'package:numberinbox_calendar/src/event_pages.dart';
import 'package:numberinbox_calendar/src/calendar_store.dart';
import 'package:numberinbox_calendar/src/reminder_keeper.dart';

/// The calendar kept in [store], with its own pages and back button.
///
/// Give it a key of its own for each account, so nothing of the last one is kept.
class CalendarApp extends StatelessWidget {
  const CalendarApp({
    super.key,
    required this.store,
    required this.theme,
    required this.visible,
    this.now = DateTime.now,
    this.reminders,
    this.openEvent,
  });

  /// Told of every change made here.
  final ReminderKeeper? reminders;

  /// The id of an event to show, from a tapped reminder; cleared once taken.
  final ValueNotifier<String?>? openEvent;

  final CalendarStore store;
  final ThemeData theme;

  /// Whether it is on screen. It loads each time it comes there.
  final bool visible;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: NumberInboxCalendarBrand.displayName,
    debugShowCheckedModeBanner: false,
    theme: NumberInboxCalendarBrand.theme(theme),
    home: _CalendarPage(
      store: store,
      visible: visible,
      now: now,
      reminders: reminders,
      openEvent: openEvent,
    ),
  );
}

class _CalendarPage extends StatefulWidget {
  const _CalendarPage({
    required this.store,
    required this.visible,
    required this.now,
    required this.reminders,
    required this.openEvent,
  });

  final CalendarStore store;
  final bool visible;
  final DateTime Function() now;
  final ReminderKeeper? reminders;
  final ValueNotifier<String?>? openEvent;

  @override
  State<_CalendarPage> createState() => _CalendarPageState();
}

enum _Mode { upcoming, month }

class _CalendarPageState extends State<_CalendarPage> {
  /// How far the upcoming list looks.
  static const _ahead = 90;

  late final DateTime _today = DateUtils.dateOnly(widget.now());
  late final _upcoming = ScheduleViewConfiguration.continuous(
    name: 'Upcoming',
    initialDateTime: _today,
    displayRange: KalenderDateTimeRange(
      start: _today,
      end: DateUtils.addDaysToDate(_today, _ahead),
    ),
  );
  late final _month = MonthViewConfiguration.singleMonth(
    name: 'Month',
    initialDateTime: _today,
    displayRange: KalenderDateTimeRange(
      start: DateTime(_today.year - 1, _today.month),
      end: DateTime(_today.year + 2, _today.month),
    ),
  );
  late final _controller = KalenderController(viewConfiguration: _upcoming);
  final _events = DefaultEventsController();

  _Mode _mode = _Mode.upcoming;
  bool _loading = false;
  bool _failed = false;
  bool _empty = false;
  int _latest = 0;

  @override
  void initState() {
    super.initState();
    _controller.visibleDateTimeRange.addListener(_pageChanged);
    widget.openEvent?.addListener(_openRequested);
    if (widget.visible) _load();
  }

  @override
  void didUpdateWidget(_CalendarPage old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) {
      widget.openEvent?.value == null ? _load() : _switch(_Mode.upcoming);
    }
  }

  @override
  void dispose() {
    _controller.visibleDateTimeRange.removeListener(_pageChanged);
    widget.openEvent?.removeListener(_openRequested);
    _controller.dispose();
    _events.dispose();
    super.dispose();
  }

  void _pageChanged() {
    // The list covers its whole range at once.
    if (_mode != _Mode.month || !widget.visible) return;
    // It can report while the views are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final request = ++_latest;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final shown = _mode == _Mode.month
        ? _controller.visibleDateTimeRange.value
        : _upcoming.dateTimeRange;
    try {
      // A day more on each side: all-day events are stored as UTC days.
      final entries = await widget.store.events(
        from: DateUtils.addDaysToDate(shown.start, -1).toUtc(),
        to: DateUtils.addDaysToDate(shown.end, 1).toUtc(),
      );
      if (!mounted || request != _latest) return;
      _events.clearEvents();
      _events.addEvents([for (final entry in entries) AppEvent(entry)]);
      setState(() {
        _loading = false;
        _empty = entries.isEmpty;
      });
      _show(entries);
    } catch (error) {
      // A CalendarFailure carries only a reason; anything else, its type.
      debugPrint(
        'Calendar: loading failed: '
        '${error is CalendarFailure ? error : error.runtimeType}',
      );
      if (!mounted || request != _latest) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  /// Loads the list, which holds every event that can be reminding.
  void _openRequested() {
    if (widget.openEvent?.value == null || !widget.visible) return;
    _switch(_Mode.upcoming);
  }

  void _show(List<CalendarEntry> loaded) {
    final id = widget.openEvent?.value;
    if (id == null || _mode != _Mode.upcoming) return;
    widget.openEvent!.value = null;
    for (final entry in loaded) {
      if (entry.id != id) continue;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _open(AppEvent(entry));
      return;
    }
  }

  void _switch(_Mode mode) {
    setState(() => _mode = mode);
    _controller.viewConfiguration = mode == _Mode.month ? _month : _upcoming;
    _load();
  }

  void _open(KalenderEvent event) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EventDetailsPage(
        event: event as AppEvent,
        store: widget.store,
        onChanged: () {
          _remind();
          if (mounted) _load();
        },
      ),
    ),
  );

  Future<void> _add() async {
    final added = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) =>
            EventFormPage(now: widget.now(), save: widget.store.add),
      ),
    );
    if (added != true) return;
    _remind();
    if (mounted) await _load();
  }

  void _remind() => widget.reminders?.refresh(widget.store, ask: true);

  Widget _tile(BuildContext context, KalenderEvent event, {bool time = false}) {
    final colors = Theme.of(context).colorScheme;
    final shown = event as AppEvent;
    final gone = shown.notAttending;
    final style = TextStyle(
      color: gone == null ? colors.onPrimaryContainer : colors.onSurfaceVariant,
      decoration: gone == null ? null : TextDecoration.lineThrough,
    );
    final tile = Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: time ? 6 : 0),
      decoration: BoxDecoration(
        color: gone == null
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            shown.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(fontSize: time ? 15 : 11),
          ),
          if (time)
            Text(
              describeTime(context, shown.entry),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(fontSize: 12),
            ),
        ],
      ),
    );
    return gone == null ? tile : Semantics(label: gone, child: tile);
  }

  Widget _monthTitle() => ValueListenableBuilder(
    valueListenable: _controller.visibleDateTimeRange,
    builder: (context, range, _) => Row(
      children: [
        IconButton(
          tooltip: 'Previous month',
          onPressed: _controller.animateToPreviousPage,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            MaterialLocalizations.of(context).formatMonthYear(
              // The first weeks shown can belong to the month before.
              DateUtils.addDaysToDate(range.start, 15),
            ),
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          tooltip: 'Next month',
          onPressed: _controller.animateToNextPage,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Calendar'),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(4),
        child: SizedBox(
          height: 4,
          child: _loading ? const LinearProgressIndicator() : null,
        ),
      ),
    ),
    floatingActionButton: FloatingActionButton(
      tooltip: 'New event',
      onPressed: _add,
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        width: 56,
        height: 56,
        decoration: const BoxDecoration(
          gradient: NumberInboxCalendarBrand.newEventGradient,
        ),
        child: const Center(child: Icon(Icons.add)),
      ),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: SegmentedButton<_Mode>(
            segments: const [
              ButtonSegment(
                value: _Mode.upcoming,
                label: WholeWord('Upcoming'),
              ),
              ButtonSegment(value: _Mode.month, label: WholeWord('Month')),
            ],
            selected: {_mode},
            onSelectionChanged: (selected) => _switch(selected.single),
          ),
        ),
        if (_mode == _Mode.month) _monthTitle(),
        if (_failed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // The button goes below the message when both do not fit.
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                Text(
                  "Couldn't load your calendar.",
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ],
            ),
          ),
        if (_mode == _Mode.upcoming && _empty && !_loading && !_failed)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No upcoming events'),
          ),
        Expanded(
          child: KalenderView(
            eventsController: _events,
            kalenderController: _controller,
            // Events are changed by their forms only.
            interaction: KalenderInteraction(
              allowResizing: false,
              allowRescheduling: false,
              allowEventCreation: false,
            ),
            callbacks: KalenderCallbacks(onEventTapped: _open),
            components: KalenderComponents(
              monthComponents: MonthComponents(
                headerComponents: MonthHeaderComponents(
                  // Full day names wrap on a phone.
                  weekDayHeaderStringBuilder: (context, date) => const [
                    'Mon',
                    'Tue',
                    'Wed',
                    'Thu',
                    'Fri',
                    'Sat',
                    'Sun',
                  ][date.weekday - 1],
                ),
              ),
            ),
            views: [
              MonthViewParts(
                body: MonthBody(
                  tileComponents: TileComponents(
                    tileBuilder: (context, event, _) => _tile(context, event),
                  ),
                ),
              ),
              ScheduleViewParts(
                body: ScheduleBody(
                  configuration: ScheduleBodyConfiguration(
                    emptyDay: EmptyDayBehavior.hide,
                  ),
                  tileComponents: ScheduleTileComponents(
                    tileBuilder: (context, event, _) =>
                        _tile(context, event, time: true),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
