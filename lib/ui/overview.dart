import 'package:flutter/material.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import 'design.dart';
import 'progress.dart' show formatDurationSeconds;
import 'record_editor.dart';
import 'tasks.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.data,
    required this.now,
    required this.save,
    required this.openTask,
    required this.openPaths,
    required this.openSettings,
    this.openProgress,
    this.startFocus,
  });

  final WorkspaceSnapshot data;
  final DateTime now;
  final SaveRecord save;
  final ValueChanged<int> openTask;
  final VoidCallback openPaths;
  final VoidCallback openSettings;
  final VoidCallback? openProgress;
  final void Function({int? pathId, int? goalId, int? taskId, String? label})?
  startFocus;

  Future<void> _complete(
    BuildContext context,
    String action,
    Fields item,
  ) async {
    try {
      await save(action, item);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = localDay(now);
    final localizations = MaterialLocalizations.of(context);
    final name = data.profile.text('name');
    final birthday = data.profile.text('birth_day');
    final lifeDay = birthday.isEmpty
        ? null
        : calendarDay(today).difference(calendarDay(birthday)).inDays + 1;
    final date = localizations.formatFullDate(now);
    final time = localizations.formatTimeOfDay(TimeOfDay.fromDateTime(now));
    final pathNames = options(data.paths);
    final commitments = data.goals
        .where(
          (goal) => goal['kind'] == 'recurring' && goal['occurrence'] != null,
        )
        .toList();
    final commitmentCount = commitments
        .where((goal) => goal['occurrence_completed'] == true)
        .length;
    final due = data.tasks.where((task) {
      final deadline = task.text('due_at');
      final completed = task.text('completed_day');
      return deadline.isNotEmpty &&
          deadline.substring(0, 10).compareTo(today) <= 0 &&
          (completed.isEmpty || completed == today);
    }).toList();
    final dueDone = due.where((task) => task['completed_day'] == today).length;
    final dailyTotal = commitments.length + due.length;
    final dailyDone = commitmentCount + dueDone;
    final open =
        data.tasks.where((task) => task['completed_day'] == null).toList()
          ..sort((left, right) {
            final leftDue = left.text('due_at');
            final rightDue = right.text('due_at');
            final comparison = (leftDue.isEmpty ? '9999' : leftDue).compareTo(
              rightDue.isEmpty ? '9999' : rightDue,
            );
            return comparison == 0
                ? left.number('id').compareTo(right.number('id'))
                : comparison;
          });
    final dueTask = open
        .where(
          (task) => overdue(task, now) || task.text('due_at').startsWith(today),
        )
        .firstOrNull;
    final nextCommitment = commitments
        .where((goal) => goal['occurrence_completed'] != true)
        .firstOrNull;
    final nextTask =
        dueTask ?? (nextCommitment == null ? open.firstOrNull : null);
    final completedKinds = {
      for (final row in data.todayActivity)
        row.text('kind'): row.number('total'),
    };
    final completedCycleIds = {
      for (final cycle in data.focusCycles)
        if (cycle.text('focus_outcome') == 'completed') cycle.number('id'),
    };
    final todayFocusSeconds = data.focusDailySeconds
        .where(
          (row) =>
              row.text('local_day') == today &&
              completedCycleIds.contains(row.number('cycle_id')),
        )
        .fold<int>(0, (sum, row) => sum + row.number('seconds'));
    final todaySessions = completedKinds['focus'] ?? 0;
    final todayTotalActivities = completedKinds.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );
    final focusMinutes = data.settings.number('focus_minutes');
    final breakMinutes = data.settings.number('break_minutes');

    final greeting = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                name.isEmpty ? 'Welcome to Frodigy' : 'Greetings, $name',
                style: MediaQuery.sizeOf(context).width < 808
                    ? heading(28, 34, tracking: -.25)
                    : heading(36, 42, tracking: -.5),
              ),
            ),
            if (lifeDay != null)
              Chip(
                avatar: const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: FrodigyColors.primary,
                ),
                label: Text(
                  'Day $lifeDay',
                  style: mono.copyWith(color: FrodigyColors.primary),
                ),
                backgroundColor: FrodigyColors.raised,
                side: const BorderSide(color: FrodigyColors.border),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '$date · $time · Prodigy Level of Productivity',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (name.isEmpty && birthday.isEmpty)
          TextButton(
            onPressed: openSettings,
            child: const Text('Set up profile'),
          ),
      ],
    );
    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Daily completion')),
            if (dailyTotal > 0)
              Text(
                '$dailyDone / $dailyTotal completed (${(100 * dailyDone / dailyTotal).round()}%)',
                style: mono.copyWith(color: FrodigyColors.success),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (dailyTotal == 0)
          const Text('Nothing due today', style: mono)
        else ...[
          LinearProgressIndicator(
            value: dailyDone / dailyTotal,
            minHeight: 8,
            color: FrodigyColors.success,
            backgroundColor: FrodigyColors.hover,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '${commitments.length} commitments · ${open.length} pending tasks',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                '${formatDurationSeconds(todayFocusSeconds)} focused today',
                style: mono.copyWith(color: FrodigyColors.muted),
              ),
            ],
          ),
        ],
      ],
    );
    final checklist = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelHeading(
                'Today’s commitments',
                action: Text(
                  '$commitmentCount / ${commitments.length}',
                  style: mono,
                ),
              ),
              if (commitments.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No recurring commitments due.'),
                ),
              for (final goal in commitments)
                RowSurface(
                  child: CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            goal.text('title'),
                            style: goal['occurrence_completed'] == true
                                ? const TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    color: FrodigyColors.quiet,
                                  )
                                : null,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if ((pathNames[goal['path_id']] ?? '').isNotEmpty)
                          Flexible(
                            fit: FlexFit.loose,
                            child: StatusPill(
                              label: pathNames[goal['path_id']]!,
                              foreground: FrodigyColors.muted,
                              background: FrodigyColors.raised,
                              border: FrodigyColors.border,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Text(
                          goal['occurrence_completed'] == true
                              ? 'Done'
                              : (goal.optionalNumber('effective_interval_days') ==
                                        null
                                    ? ''
                                    : goal.number('effective_interval_days') %
                                              7 ==
                                          0
                                    ? '${goal.number('effective_interval_days') ~/ 7}w'
                                    : '${goal.number('effective_interval_days')}d'),
                          style: mono.copyWith(
                            fontSize: 11,
                            color: FrodigyColors.success,
                          ),
                        ),
                      ],
                    ),
                    value: goal['occurrence_completed'] == true,
                    onChanged: goal['occurrence_completed'] == true
                        ? null
                        : (_) => _complete(context, 'completeGoal', goal),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelHeading(
                'Pending tasks',
                action: Text('${open.length} open', style: mono),
              ),
              const SizedBox(height: 8),
              QuickTaskField(save: save),
              if (open.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No pending tasks.'),
                ),
              for (final task in open)
                TaskRow(
                  task: task,
                  now: now,
                  path: pathNames[task['path_id']] ?? '',
                  onDetails: () => openTask(task.number('id')),
                  onComplete: () => _complete(context, 'completeTask', task),
                ),
            ],
          ),
        ),
      ],
    );
    final indicators = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nextTask != null || nextCommitment != null) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Suggested next priority',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: FrodigyColors.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.bolt_outlined,
                      size: 18,
                      color: FrodigyColors.primary,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (nextTask ?? nextCommitment!).text('title'),
                  style: heading(16, 22),
                ),
                const SizedBox(height: 4),
                Text(
                  nextTask != null
                      ? (dueStatus(nextTask, now).isEmpty
                            ? 'Pending task'
                            : dueStatus(nextTask, now))
                      : 'Recurring commitment',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${focusMinutes}m focus · ${breakMinutes}m break',
                      style: mono.copyWith(color: FrodigyColors.quiet),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (startFocus != null)
                          FilledButton.icon(
                            onPressed: () => startFocus!(
                              pathId: (nextTask ?? nextCommitment)
                                  ?.optionalNumber('path_id'),
                              taskId: nextTask?.optionalNumber('id'),
                              goalId: nextTask == null
                                  ? nextCommitment?.optionalNumber('id')
                                  : null,
                              label: (nextTask ?? nextCommitment!).text('title'),
                            ),
                            icon: const Icon(Icons.play_arrow, size: 16),
                            label: Text('Start ${focusMinutes}m focus'),
                          ),
                        OutlinedButton(
                          onPressed: nextTask == null
                              ? openPaths
                              : () => openTask(nextTask.number('id')),
                          child: Text(
                            nextTask == null ? 'View paths' : 'Open task',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PanelHeading(
                'Today’s progress',
                action: openProgress == null
                    ? null
                    : TextButton(
                        onPressed: openProgress,
                        child: const Text('View progress'),
                      ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (index, tile) in [
                    (
                      'Focus time',
                      formatDurationSeconds(todayFocusSeconds),
                      FrodigyColors.text,
                    ),
                    ('Sessions', '$todaySessions', FrodigyColors.text),
                    (
                      'Activities',
                      '$todayTotalActivities',
                      FrodigyColors.success,
                    ),
                  ].indexed)
                    Expanded(
                      child: Container(
                        margin: EdgeInsets.only(right: index == 2 ? 0 : 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: FrodigyColors.row,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tile.$1,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tile.$2,
                              style: mono.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: tile.$3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (data.paths.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Active learning paths',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                for (final path in data.paths.take(3)) ...[
                  Builder(
                    builder: (context) {
                      final ms = data.milestones.where(
                        (m) => m['path_id'] == path['id'],
                      );
                      final done = ms
                          .where((m) => m['completed_day'] != null)
                          .length;
                      final ratio = ms.isEmpty ? 0.0 : done / ms.length;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    path.text('title'),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  ms.isEmpty
                                      ? '0%'
                                      : '${(ratio * 100).round()}%',
                                  style: mono.copyWith(
                                    color: FrodigyColors.muted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: ratio,
                              minHeight: 5,
                              color: ratio >= 0.8
                                  ? FrodigyColors.success
                                  : FrodigyColors.primary,
                              backgroundColor: FrodigyColors.hover,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        const DecoratedBox(
          decoration: BoxDecoration(
            color: FrodigyColors.panel,
            borderRadius: BorderRadius.all(Radius.circular(8)),
            border: Border.fromBorderSide(
              BorderSide(color: FrodigyColors.border),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text('Ctrl+K Command', style: mono),
                Text('Ctrl+N New task', style: mono),
                Text('Ctrl+Shift+F Focus', style: mono),
              ],
            ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, space) {
        final split =
            space.maxWidth >= 900 &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              child: split
                  ? Row(
                      children: [
                        Expanded(flex: 7, child: greeting),
                        const SizedBox(width: 24),
                        Expanded(flex: 5, child: progress),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        greeting,
                        const SizedBox(height: 12),
                        progress,
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            if (split)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: checklist),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: indicators),
                ],
              )
            else ...[
              checklist,
              const SizedBox(height: 16),
              indicators,
            ],
          ],
        );
      },
    );
  }
}
