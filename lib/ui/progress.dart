import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import 'design.dart';
import 'tasks.dart' show options;

enum _DateRange {
  month('Last 30 days', 30),
  halfYear('Last 6 months', 182),
  year('Last 12 months', 365),
  all('All time', null);

  const _DateRange(this.label, this.days);
  final String label;
  final int? days;
}

String formatDurationSeconds(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  if (hours > 0) return '${hours}h ${minutes}m';
  if (minutes > 0) return '${minutes}m';
  return '${safe}s';
}

Color heatmapColor(int count) {
  if (count <= 0) return FrodigyColors.heatmap0;
  if (count == 1) return FrodigyColors.heatmap1;
  if (count <= 3) return FrodigyColors.heatmap2;
  if (count <= 6) return FrodigyColors.heatmap3;
  return FrodigyColors.heatmap4;
}

class ProgressPage extends StatefulWidget {
  const ProgressPage({
    super.key,
    required this.data,
    required this.now,
    this.initialFocusSection = false,
  });

  final WorkspaceSnapshot data;
  final DateTime now;
  final bool initialFocusSection;

  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  int _pathFilter = 0; // 0 = All paths
  _DateRange _range = _DateRange.halfYear;
  String? _selectedDay;
  String? _focusedHeatmapDay;
  bool _showInterrupted = false;
  final _heatmapScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _focusedHeatmapDay = localDay(widget.now);
    _showInterrupted = widget.initialFocusSection;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_heatmapScroll.hasClients) {
        _heatmapScroll.jumpTo(_heatmapScroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _heatmapScroll.dispose();
    super.dispose();
  }

  bool _inRange(String day) {
    if (day.isEmpty) return false;
    final days = _range.days;
    if (days == null) return true;
    final cutoff = localDay(
      calendarDay(localDay(widget.now)).subtract(Duration(days: days - 1)),
    );
    return day.compareTo(cutoff) >= 0 && day.compareTo(localDay(widget.now)) <= 0;
  }

  bool _matchesPath(Object? pathId) =>
      _pathFilter == 0 || pathId == _pathFilter;

  void _resetFilters() => setState(() {
    _pathFilter = 0;
    _range = _DateRange.halfYear;
    _selectedDay = null;
    _showInterrupted = false;
  });

  int _currentStreak(Set<String> activeDays) {
    var streak = 0;
    var cursor = calendarDay(localDay(widget.now));
    if (!activeDays.contains(localDay(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while (activeDays.contains(localDay(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  Widget _metricTile(
    BuildContext context, {
    required String label,
    required String value,
    required String detail,
    Color? valueColor,
  }) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          value,
          style: heading(28, 34, tracking: -.3).copyWith(
            fontFamily: 'Space Mono',
            fontFamilyFallback: const ['Consolas'],
            fontWeight: FontWeight.w700,
            color: valueColor ?? FrodigyColors.text,
          ),
        ),
        const SizedBox(height: 2),
        Text(detail, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final today = localDay(widget.now);
    final pathNames = options(widget.data.paths);

    // Filter activities by path (used for 52-week heatmap regardless of shorter dropdown).
    final pathActivities = widget.data.activity
        .where((row) => _matchesPath(row['path_id']))
        .toList();
    final heatmapCounts = <String, int>{};
    for (final row in pathActivities) {
      final day = row.text('local_day');
      heatmapCounts[day] = (heatmapCounts[day] ?? 0) + 1;
    }

    // Filtered activities for summary tiles & accomplishment feed.
    final rangeActivities = pathActivities
        .where((row) => _inRange(row.text('local_day')))
        .toList();
    final visibleActivities = _selectedDay == null
        ? rangeActivities
        : rangeActivities
              .where((row) => row.text('local_day') == _selectedDay)
              .toList();

    // Focus cycle metrics (completed vs interrupted/canceled kept separate!).
    final cyclesById = {
      for (final cycle in widget.data.focusCycles) cycle.number('id'): cycle,
    };
    final completedCycleIds = {
      for (final cycle in widget.data.focusCycles)
        if (cycle.text('focus_outcome') == 'completed' &&
            _matchesPath(cycle['path_id']))
          cycle.number('id'),
    };
    final interruptedCycleIds = {
      for (final cycle in widget.data.focusCycles)
        if ((cycle.text('focus_outcome') == 'interrupted' ||
                cycle.text('focus_outcome') == 'canceled') &&
            _matchesPath(cycle['path_id']))
          cycle.number('id'),
    };

    var todayFocusSeconds = 0;
    var totalFocusSeconds = 0;
    var interruptedFocusSeconds = 0;
    final weeklyByDay = <String, int>{};
    final focusByPath = <int?, int>{};

    final todayDate = calendarDay(today);
    final weekDays = [
      for (var offset = 6; offset >= 0; offset--)
        localDay(todayDate.subtract(Duration(days: offset))),
    ];
    final weekSet = weekDays.toSet();

    for (final slice in widget.data.focusDailySeconds) {
      final cycleId = slice.number('cycle_id');
      final day = slice.text('local_day');
      final seconds = slice.number('seconds');
      if (completedCycleIds.contains(cycleId)) {
        if (day == today) todayFocusSeconds += seconds;
        if (_inRange(day) && (_selectedDay == null || day == _selectedDay)) {
          totalFocusSeconds += seconds;
          final pathId = cyclesById[cycleId]?.optionalNumber('path_id');
          focusByPath[pathId] = (focusByPath[pathId] ?? 0) + seconds;
        }
        if (weekSet.contains(day)) {
          weeklyByDay[day] = (weeklyByDay[day] ?? 0) + seconds;
        }
      } else if (interruptedCycleIds.contains(cycleId)) {
        if (_inRange(day) && (_selectedDay == null || day == _selectedDay)) {
          interruptedFocusSeconds += seconds;
        }
      }
    }

    final todayFocusCount = pathActivities
        .where(
          (row) => row.text('kind') == 'focus' && row.text('local_day') == today,
        )
        .length;
    final completedFocusCount = visibleActivities
        .where((row) => row.text('kind') == 'focus')
        .length;
    final taskCount = visibleActivities
        .where((row) => row.text('kind') == 'task')
        .length;
    final milestoneCount = visibleActivities
        .where((row) => row.text('kind') == 'milestone')
        .length;
    final goalCount = visibleActivities
        .where(
          (row) =>
              row.text('kind') == 'goal' || row.text('kind') == 'recurring',
        )
        .length;
    final activeDays = {
      for (final row in rangeActivities) row.text('local_day'),
    };
    final streak = _currentStreak({
      for (final row in pathActivities) row.text('local_day'),
    });

    final interruptedRecords = widget.data.focusCycles
        .where(
          (cycle) =>
              _matchesPath(cycle['path_id']) &&
              (cycle.text('focus_outcome') == 'interrupted' ||
                  cycle.text('focus_outcome') == 'canceled' ||
                  cycle.text('break_outcome') == 'interrupted' ||
                  cycle.text('break_outcome') == 'canceled'),
        )
        .where((cycle) {
          final day = cycle.text('focus_local_day').isNotEmpty
              ? cycle.text('focus_local_day')
              : cycle.text('started_at').length >= 10
              ? cycle.text('started_at').substring(0, 10)
              : '';
          return _inRange(day) && (_selectedDay == null || day == _selectedDay);
        })
        .toList();

    final hasActiveFilter =
        _pathFilter != 0 ||
        _range != _DateRange.halfYear ||
        _selectedDay != null;

    return LayoutBuilder(
      builder: (context, space) {
        final metricCols = space.maxWidth >= 960
            ? 4
            : space.maxWidth >= 520
            ? 2
            : 1;
        final metricWidth = (space.maxWidth - 16 * (metricCols - 1)) / metricCols;
        final splitBottom = space.maxWidth >= 920;

        final weeklyTrend = _WeeklyFocusTrend(
          weekDays: weekDays,
          weeklyByDay: weeklyByDay,
          focusByPath: focusByPath,
          pathNames: pathNames,
          today: today,
        );
        final history = _AccomplishmentHistory(
          activities: visibleActivities,
          interruptedRecords: interruptedRecords,
          showInterrupted: _showInterrupted,
          onToggleInterrupted: () =>
              setState(() => _showInterrupted = !_showInterrupted),
          pathNames: pathNames,
          hasActiveFilter: hasActiveFilter,
          onResetFilters: _resetFilters,
          today: today,
          birthDay: widget.data.profile.text('birth_day'),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Progress & Statistics',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('All paths'),
                      selected: _pathFilter == 0,
                      onSelected: (_) => setState(() => _pathFilter = 0),
                    ),
                    for (final path in widget.data.paths)
                      ChoiceChip(
                        label: Text(path.text('title')),
                        selected: _pathFilter == path.number('id'),
                        onSelected: (_) =>
                            setState(() => _pathFilter = path.number('id')),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 170,
                      child: DropdownButtonFormField<_DateRange>(
                        initialValue: _range,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Date range',
                        ),
                        items: [
                          for (final range in _DateRange.values)
                            DropdownMenuItem(
                              value: range,
                              child: Text(range.label),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => _range = value);
                        },
                      ),
                    ),
                    if (_selectedDay != null)
                      InputChip(
                        label: Text(_selectedDay!, style: mono),
                        onDeleted: () => setState(() => _selectedDay = null),
                      ),
                    if (hasActiveFilter)
                      TextButton(
                        onPressed: _resetFilters,
                        child: const Text('Reset filters'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: metricWidth,
                  child: _metricTile(
                    context,
                    label: "Today's focus",
                    value: formatDurationSeconds(todayFocusSeconds),
                    detail:
                        '$todayFocusCount completed focus session${todayFocusCount == 1 ? '' : 's'}',
                    valueColor: FrodigyColors.primary,
                  ),
                ),
                SizedBox(
                  width: metricWidth,
                  child: _metricTile(
                    context,
                    label: 'Completed focus',
                    value: formatDurationSeconds(totalFocusSeconds),
                    detail:
                        '$completedFocusCount completed session${completedFocusCount == 1 ? '' : 's'}',
                  ),
                ),
                SizedBox(
                  width: metricWidth,
                  child: _metricTile(
                    context,
                    label: 'Tasks and milestones',
                    value: '$taskCount / $milestoneCount',
                    detail:
                        '$goalCount goal or recurring completion${goalCount == 1 ? '' : 's'}',
                    valueColor: FrodigyColors.success,
                  ),
                ),
                SizedBox(
                  width: metricWidth,
                  child: _metricTile(
                    context,
                    label: 'Active learning days',
                    value: '${activeDays.length}',
                    detail: '${streak}d current streak',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            RowSurface(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.pause_circle_outline,
                          size: 16,
                          color: FrodigyColors.warning,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Interrupted focus · ${formatDurationSeconds(interruptedFocusSeconds)} '
                          '(tracked separately; excluded from completed focus and heatmap)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () =>
                          setState(() => _showInterrupted = !_showInterrupted),
                      child: Text(
                        _showInterrupted
                            ? 'Hide interrupted (${interruptedRecords.length})'
                            : 'View interrupted (${interruptedRecords.length})',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _ActivityHeatmap(
              today: today,
              counts: heatmapCounts,
              selectedDay: _selectedDay,
              focusedDay: _focusedHeatmapDay ?? today,
              scrollController: _heatmapScroll,
              onFocusDay: (day) => setState(() => _focusedHeatmapDay = day),
              onSelectDay: (day) => setState(() {
                _selectedDay = _selectedDay == day ? null : day;
                _focusedHeatmapDay = day;
              }),
            ),
            const SizedBox(height: 16),
            if (splitBottom)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: weeklyTrend),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: history),
                ],
              )
            else ...[
              weeklyTrend,
              const SizedBox(height: 16),
              history,
            ],
          ],
        );
      },
    );
  }
}

class _ActivityHeatmap extends StatelessWidget {
  const _ActivityHeatmap({
    required this.today,
    required this.counts,
    required this.selectedDay,
    required this.focusedDay,
    required this.scrollController,
    required this.onFocusDay,
    required this.onSelectDay,
  });

  final String today;
  final Map<String, int> counts;
  final String? selectedDay;
  final String focusedDay;
  final ScrollController scrollController;
  final ValueChanged<String> onFocusDay;
  final ValueChanged<String> onSelectDay;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static const _weekdayLabels = ['Mon', '', 'Wed', '', 'Fri', '', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final todayDate = calendarDay(today);
    final endOfWeek = todayDate.add(Duration(days: 7 - todayDate.weekday));
    final start = endOfWeek.subtract(const Duration(days: 52 * 7 - 1));
    final weeks = [
      for (var w = 0; w < 52; w++)
        [
          for (var d = 0; d < 7; d++)
            start.add(Duration(days: w * 7 + d)),
        ],
    ];
    final totalEvents = counts.entries
        .where((e) => e.key.compareTo(localDay(start)) >= 0 && e.key.compareTo(today) <= 0)
        .fold<int>(0, (sum, e) => sum + e.value);
    final readoutDay = selectedDay ?? focusedDay;
    final readoutCount = counts[readoutDay] ?? 0;

    void moveBy(int deltaDays) {
      final current = calendarDay(focusedDay);
      final target = current.add(Duration(days: deltaDays));
      if (target.isBefore(start) || target.isAfter(todayDate)) return;
      onFocusDay(localDay(target));
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const PanelHeading('Consistency heatmap'),
                  Text(
                    '$totalEvents learning activit${totalEvents == 1 ? 'y' : 'ies'} across the last 52 weeks',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Less', style: TextStyle(fontSize: 12, color: FrodigyColors.heatmapLabel)),
                  for (final level in [0, 1, 2, 4, 7])
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: heatmapColor(level),
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(color: FrodigyColors.heatmapBorder),
                      ),
                    ),
                  const Text('More', style: TextStyle(fontSize: 12, color: FrodigyColors.heatmapLabel)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: FrodigyColors.heatmapSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: FrodigyColors.heatmapBorder),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                      moveBy(-7),
                  const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                      moveBy(7),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      moveBy(-1),
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      moveBy(1),
                  const SingleActivator(LogicalKeyboardKey.enter): () =>
                      onSelectDay(focusedDay),
                  const SingleActivator(LogicalKeyboardKey.space): () =>
                      onSelectDay(focusedDay),
                },
                child: Focus(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const SizedBox(height: 20),
                          for (final label in _weekdayLabels)
                            SizedBox(
                              height: 24,
                              width: 30,
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                  label,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: FrodigyColors.heatmapLabel,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollController,
                          scrollDirection: Axis.horizontal,
                          child: Builder(
                            builder: (context) {
                              final groups = <(String, int, List<List<DateTime>>)>[];
                              for (final week in weeks) {
                                final monthKey =
                                    '${week.first.year}-${week.first.month}';
                                if (groups.isEmpty ||
                                    groups.last.$1 != monthKey) {
                                  groups.add((monthKey, week.first.month, [week]));
                                } else {
                                  groups.last.$3.add(week);
                                }
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final (_, monthIndex, monthWeeks)
                                      in groups)
                                    Container(
                                      margin: const EdgeInsets.only(right: 6),
                                      padding: const EdgeInsets.fromLTRB(
                                        6,
                                        4,
                                        6,
                                        4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: FrodigyColors.canvas,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: FrodigyColors.heatmapBorder
                                              .withValues(alpha: 0.55),
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          SizedBox(
                                            height: 16,
                                            width: monthWeeks.length * 24.0,
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    _months[monthIndex - 1],
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color:
                                                          monthIndex ==
                                                              todayDate.month
                                                          ? FrodigyColors
                                                                .success
                                                          : FrodigyColors
                                                                .heatmapLabel,
                                                    ),
                                                    overflow: TextOverflow.clip,
                                                    softWrap: false,
                                                  ),
                                                ),
                                                if (monthWeeks.length >= 2)
                                                  Text(
                                                    '${monthWeeks.length}w',
                                                    style: const TextStyle(
                                                      fontSize: 9,
                                                      color: FrodigyColors
                                                          .heatmapLabel,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          for (var dayRow = 0;
                                              dayRow < 7;
                                              dayRow++)
                                            Row(
                                              children: [
                                                for (final week in monthWeeks)
                                                  _tile(
                                                    week[dayRow],
                                                    todayDate,
                                                  ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  '$readoutDay · $readoutCount event${readoutCount == 1 ? '' : 's'}'
                  '${selectedDay == readoutDay ? ' (filtered)' : ''}',
                  style: mono.copyWith(color: FrodigyColors.muted),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: calendarDay(readoutDay),
                    firstDate: start,
                    lastDate: todayDate,
                  );
                  if (picked != null) onSelectDay(localDay(picked));
                },
                icon: const Icon(Icons.calendar_today_outlined, size: 15),
                label: const Text('Select day'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(DateTime date, DateTime todayDate) {
    final day = localDay(date);
    final isFuture = date.isAfter(todayDate);
    if (isFuture) {
      return const SizedBox(width: 24, height: 24);
    }
    final count = counts[day] ?? 0;
    final selected = selectedDay == day;
    final focused = focusedDay == day;
    return Tooltip(
      message: '$day · $count event${count == 1 ? '' : 's'}',
      child: InkWell(
        onTap: () => onSelectDay(day),
        onHover: (hovering) {
          if (hovering) onFocusDay(day);
        },
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: heatmapColor(count),
                borderRadius: BorderRadius.circular(2),
                border: Border.all(
                  color: selected
                      ? FrodigyColors.primary
                      : focused
                      ? FrodigyColors.text
                      : Colors.transparent,
                  width: selected ? 2 : 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeeklyFocusTrend extends StatelessWidget {
  const _WeeklyFocusTrend({
    required this.weekDays,
    required this.weeklyByDay,
    required this.focusByPath,
    required this.pathNames,
    required this.today,
  });

  final List<String> weekDays;
  final Map<String, int> weeklyByDay;
  final Map<int?, int> focusByPath;
  final Map<int, String> pathNames;
  final String today;

  static const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final weekTotal = weeklyByDay.values.fold<int>(0, (sum, v) => sum + v);
    final maxSeconds = weeklyByDay.values.fold<int>(
      1800,
      (best, value) => value > best ? value : best,
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            'Weekly focus trend',
            action: Text(
              '${formatDurationSeconds(weekTotal)} this week',
              style: mono.copyWith(color: FrodigyColors.primary),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 164,
            child: Stack(
              children: [
                Positioned.fill(
                  top: 20,
                  bottom: 22,
                  child: CustomPaint(
                    painter: const _DashedGridPainter(),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final day in weekDays) ...[
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                (weeklyByDay[day] ?? 0) > 0
                                    ? formatDurationSeconds(weeklyByDay[day]!)
                                    : '0m',
                                style: mono.copyWith(
                                  fontSize: 11,
                                  color: day == today
                                      ? FrodigyColors.success
                                      : FrodigyColors.muted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height:
                                    ((weeklyByDay[day] ?? 0) /
                                            maxSeconds *
                                            110)
                                        .clamp(4, 110),
                                decoration: BoxDecoration(
                                  color: day == today
                                      ? FrodigyColors.success
                                      : (weeklyByDay[day] ?? 0) > 0
                                      ? FrodigyColors.primaryContainer
                                      : FrodigyColors.raised,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                day == today
                                    ? 'Today'
                                    : _shortDays[calendarDay(day).weekday - 1],
                                style: TextStyle(
                                  fontSize: 11,
                                  color: day == today
                                      ? FrodigyColors.success
                                      : FrodigyColors.quiet,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (focusByPath.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                for (final entry in focusByPath.entries)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.key == null
                            ? 'Standalone'
                            : (pathNames[entry.key!] ?? 'Path ${entry.key}'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        formatDurationSeconds(entry.value),
                        style: mono.copyWith(color: FrodigyColors.primary),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DashedGridPainter extends CustomPainter {
  const _DashedGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = FrodigyColors.border.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    const dashWidth = 4.0;
    const gapWidth = 4.0;
    for (final fraction in const [0.0, 0.5, 1.0]) {
      final y = size.height * fraction;
      var x = 0.0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset((x + dashWidth).clamp(0, size.width), y),
          paint,
        );
        x += dashWidth + gapWidth;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AccomplishmentHistory extends StatelessWidget {
  const _AccomplishmentHistory({
    required this.activities,
    required this.interruptedRecords,
    required this.showInterrupted,
    required this.onToggleInterrupted,
    required this.pathNames,
    required this.hasActiveFilter,
    required this.onResetFilters,
    required this.today,
    required this.birthDay,
  });

  final List<Fields> activities;
  final List<Fields> interruptedRecords;
  final bool showInterrupted;
  final VoidCallback onToggleInterrupted;
  final Map<int, String> pathNames;
  final bool hasActiveFilter;
  final VoidCallback onResetFilters;
  final String today;
  final String birthDay;

  int? _lifeDay(String day) {
    if (birthDay.isEmpty || day.isEmpty) return null;
    try {
      final diff = calendarDay(day).difference(calendarDay(birthDay)).inDays;
      return diff >= 0 ? diff + 1 : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeading(
          showInterrupted ? 'Interrupted & canceled focus' : 'Accomplishment history',
          action: TextButton(
            onPressed: onToggleInterrupted,
            child: Text(showInterrupted ? 'Show accomplishments' : 'Chronological'),
          ),
        ),
        if (!showInterrupted && activities.isEmpty) ...[
          const SizedBox(height: 12),
          const Text('No activity in this period'),
          if (hasActiveFilter)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onResetFilters,
                child: const Text('Reset filters'),
              ),
            ),
        ] else if (!showInterrupted)
          for (final item in activities.take(40))
            RowSurface(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          item.text('local_day') == today
                              ? 'Today'
                              : item.text('local_day'),
                          style: mono.copyWith(
                            fontSize: 11,
                            color: FrodigyColors.primary,
                          ),
                        ),
                        if (_lifeDay(item.text('local_day')) case final life?)
                          Text(
                            'Day $life',
                            style: mono.copyWith(
                              fontSize: 11,
                              color: FrodigyColors.muted,
                            ),
                          ),
                        Text(
                          item.text('kind'),
                          style: mono.copyWith(
                            fontSize: 11,
                            color: FrodigyColors.success,
                          ),
                        ),
                        if (item['path_id'] != null)
                          Text(
                            pathNames[item['path_id']] ?? '',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(item.text('title')),
                  ],
                ),
              ),
            )
        else if (interruptedRecords.isEmpty) ...[
          const SizedBox(height: 12),
          const Text('No interrupted or canceled focus records in this period.'),
        ] else
          for (final cycle in interruptedRecords.take(40))
            RowSurface(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        Text(
                          cycle.text('focus_local_day').isNotEmpty
                              ? cycle.text('focus_local_day')
                              : cycle.text('started_at').length >= 10
                              ? cycle.text('started_at').substring(0, 10)
                              : '',
                          style: mono.copyWith(color: FrodigyColors.warning),
                        ),
                        Text(
                          'Focus: ${cycle.text('focus_outcome')} · Break: ${cycle.text('break_outcome')}',
                          style: mono.copyWith(color: FrodigyColors.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${cycle.text('label').isEmpty ? 'Focus session' : cycle.text('label')} · '
                      '${formatDurationSeconds(cycle.number('measured_focus_seconds'))} recorded',
                    ),
                  ],
                ),
              ),
            ),
      ],
    ),
  );
}
