import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import 'design.dart';
import 'record_editor.dart';
import 'tasks.dart' show options;

class LearningPathsPage extends StatefulWidget {
  const LearningPathsPage({
    super.key,
    required this.data,
    required this.save,
    this.now,
    this.openPathId,
    this.navigationRequest = 0,
  });

  final WorkspaceSnapshot data;
  final SaveRecord save;
  final DateTime? now;
  final int? openPathId;
  final int navigationRequest;

  @override
  State<LearningPathsPage> createState() => _LearningPathsPageState();
}

class _LearningPathsPageState extends State<LearningPathsPage> {
  int? _selected;
  late final _updates = ValueNotifier(widget.data);

  @override
  void didUpdateWidget(LearningPathsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.navigationRequest != oldWidget.navigationRequest) {
      _selected = widget.openPathId;
    }
    if (widget.data != oldWidget.data) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updates.value = widget.data;
      });
    }
  }

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  Future<void> _save(String command, Fields fields) async {
    try {
      await widget.save(command, fields);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  void _pathForm([Fields? path]) => editRecord(
    context,
    title: path == null ? 'New path' : 'Rename path',
    initial: path ?? {},
    fields: (_) => const [
      EditField('title', 'Path name'),
      EditField('description', 'Description'),
    ],
    save: (fields) => widget.save('savePath', fields),
  );

  void _goalForm(Fields path, String kind, [Fields? goal]) {
    final pathId = path.number('id');
    final interval =
        goal?.optionalNumber('next_interval_days') ??
        goal?.optionalNumber('interval_days');
    final unit = interval != null && interval % 7 == 0 ? 7 : 1;
    final heading = switch (kind) {
      'long' => 'long-term goal',
      'short' => 'short-term goal',
      _ => 'recurring goal',
    };
    editRecord(
      context,
      title: goal == null ? 'New $heading' : 'Edit $heading',
      initial: {
        ...?goal,
        'path_id': pathId,
        'kind': kind,
        if (kind == 'recurring') ...{
          'repeat_count': interval == null ? 1 : interval ~/ unit,
          'repeat_unit': unit,
          'anchor_day': goal?['next_anchor_day'] ?? goal?['anchor_day'],
        },
      },
      fields: (_) => [
        const EditField('title', 'Goal title'),
        if (kind == 'long')
          const EditField(
            'progress',
            'Progress without milestones (%)',
            numeric: true,
          ),
        if (kind == 'short')
          EditField(
            'parent_id',
            'Long-term goal',
            choices: options(
              widget.data.goals.where(
                (row) => row['path_id'] == pathId && row['kind'] == 'long',
              ),
              empty: 'No parent goal',
            ),
          ),
        if (kind == 'recurring') ...[
          const EditField('repeat_count', 'Repeat every', numeric: true),
          const EditField(
            'repeat_unit',
            'Interval unit',
            choices: {1: 'Days', 7: 'Weeks'},
          ),
          const EditField('anchor_day', 'Start date', hint: 'YYYY-MM-DD'),
          const EditField(
            'target_minutes',
            'Target duration (minutes)',
            numeric: true,
          ),
          const EditField('reminder_time', 'Reminder time', hint: 'HH:MM'),
        ] else
          const EditField('due_day', 'Target date', hint: 'YYYY-MM-DD'),
      ],
      save: (fields) {
        if (kind == 'recurring') {
          fields['interval_days'] =
              (fields.optionalNumber('repeat_count') ?? 0) *
              fields.number('repeat_unit');
        }
        return widget.save('saveGoal', fields);
      },
    );
  }

  Future<void> _milestoneForm(Fields path, Fields? goal, [Fields? milestone]) =>
      editRecord(
        context,
        title: milestone == null ? 'New milestone' : 'Edit milestone',
        initial: {...?milestone, 'path_id': path['id'], 'goal_id': goal?['id']},
        fields: (_) => const [EditField('title', 'Milestone title')],
        save: (fields) => widget.save('saveMilestone', fields),
      );

  Widget _milestones(Fields path, Fields? goal) {
    final rows = widget.data.milestones.where(
      (row) => row['path_id'] == path['id'] && row['goal_id'] == goal?['id'],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeading(
          goal == null ? 'Path milestones' : 'Milestones',
          action: IconButton(
            tooltip: 'Add milestone',
            onPressed: () => _milestoneForm(path, goal),
            icon: const Icon(Icons.add, size: 18),
          ),
        ),
        if (rows.isEmpty) const Text('No milestones yet.'),
        for (final row in rows)
          RowSurface(
            child: CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(row.text('title')),
              subtitle: row['completed_day'] == null
                  ? null
                  : Text('Completed ${row.text('completed_day')}'),
              value: row['completed_day'] != null,
              onChanged: row['completed_day'] != null
                  ? null
                  : (_) => _save('completeMilestone', row),
              secondary: IconButton(
                tooltip: 'Edit milestone',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () => _milestoneForm(path, goal, row),
              ),
            ),
          ),
      ],
    );
  }

  void _goalDetails(Fields path, Fields goal) {
    final id = goal.number('id');
    showDialog<void>(
      context: context,
      builder: (_) => _GoalDetails(
        id: id,
        data: _updates,
        edit: (current) => _goalForm(path, current.text('kind'), current),
        milestones: (current) => _milestones(path, current),
      ),
    );
  }

  Widget _goalGroup(
    Fields path,
    String kind,
    String title,
    Iterable<Fields> goals,
  ) {
    final parentTitles = options(widget.data.goals);
    final (icon, subtitle, iconColor) = switch (kind) {
      'long' => (Icons.flag_outlined, '1 month or longer', FrodigyColors.primary),
      'short' => (Icons.bolt_outlined, 'Under 30 days', FrodigyColors.warning),
      _ => (Icons.repeat, 'Consistency & cadence', FrodigyColors.success),
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip:
                    'Add ${title.toLowerCase().replaceFirst(RegExp(r's$'), '')}',
                onPressed: () => _goalForm(path, kind),
                icon: const Icon(Icons.add, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (goals.isEmpty) Text('No ${title.toLowerCase()} yet.'),
          for (final goal in goals)
            _goalTile(path, goal, parentTitles[goal['parent_id']]),
        ],
      ),
    );
  }

  Widget _cadenceDots(Fields goal) {
    final completedDays = widget.data.occurrences
        .where((row) => row['item_id'] == goal['id'])
        .map((row) => row.text('local_day'))
        .toSet();
    final today = calendarDay(localDay(widget.now ?? DateTime.now()));
    const dayNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final days = [
      for (var offset = 6; offset >= 0; offset--)
        today.subtract(Duration(days: offset)),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final d in days)
          Builder(
            builder: (context) {
              final key = localDay(d);
              final hit = completedDays.contains(key);
              final label = dayNames[d.weekday - 1];
              return Tooltip(
                message: hit
                    ? 'Completed on $label ($key)'
                    : 'No completion recorded on $label ($key)',
                child: Semantics(
                  label: hit
                      ? 'Completed on $label'
                      : 'No completion recorded on $label',
                  child: Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(
                      color: hit
                          ? FrodigyColors.success
                          : FrodigyColors.hover,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _goalTile(Fields path, Fields goal, String? parent) {
    final kind = goal.text('kind');
    final done = kind == 'recurring'
        ? goal['occurrence_completed'] == true
        : goal['completed_day'] != null;
    final milestones = widget.data.milestones.where(
      (item) => item['goal_id'] == goal['id'],
    );
    final finished = milestones
        .where((item) => item['completed_day'] != null)
        .length;
    final progress = milestones.isEmpty
        ? goal.number('progress') / 100
        : finished / milestones.length;
    final recent = widget.data.occurrences
        .where((row) => row['item_id'] == goal['id'])
        .firstOrNull;
    final interval = goal.optionalNumber('effective_interval_days');
    final pct = done ? 100 : (progress * 100).round();
    final cadenceLabel = interval == null
        ? null
        : interval % 7 == 0
        ? '${interval ~/ 7}w'
        : '${interval}d';
    final subtitles = [
      if (interval != null)
        interval % 7 == 0
            ? 'Every ${interval ~/ 7} week(s)'
            : 'Every $interval day(s)',
      if (goal['target_minutes'] != null)
        '${goal['target_minutes']} min target',
      if (goal['reminder_time'] != null) 'Reminder ${goal['reminder_time']}',
      if (recent != null && kind != 'recurring')
        'Last completed ${recent.text('local_day')}',
      if (kind == 'recurring' && goal['occurrence'] == null)
        'Starts ${goal.text('anchor_day')}',
      if (goal['due_day'] != null && kind != 'long')
        'Due ${goal.text('due_day')}',
      ?parent,
      if (done && kind != 'recurring') 'Completed',
    ];
    return RowSurface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: done,
            semanticLabel: 'Complete ${goal.text('title')}',
            onChanged:
                done || (kind == 'recurring' && goal['occurrence'] == null)
                ? null
                : (_) => _save('completeGoal', goal),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _goalDetails(path, goal),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            goal.text('title'),
                            style: heading(14, 20).copyWith(
                              decoration: done
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: done
                                  ? FrodigyColors.quiet
                                  : FrodigyColors.text,
                            ),
                          ),
                        ),
                        if (kind == 'long') ...[
                          const SizedBox(width: 8),
                          Text(
                            '$pct%',
                            style: mono.copyWith(
                              fontSize: 11,
                              color: done
                                  ? FrodigyColors.success
                                  : FrodigyColors.primary,
                            ),
                          ),
                        ] else if (kind == 'recurring' &&
                            cadenceLabel != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            cadenceLabel,
                            style: mono.copyWith(
                              fontSize: 11,
                              color: FrodigyColors.success,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (kind == 'long') ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: done ? 1 : progress,
                        minHeight: 6,
                        color: done
                            ? FrodigyColors.success
                            : FrodigyColors.primary,
                        backgroundColor: FrodigyColors.hover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              milestones.isEmpty
                                  ? '$pct%'
                                  : '$finished / ${milestones.length} milestones',
                              style: mono.copyWith(
                                fontSize: 11,
                                color: FrodigyColors.muted,
                              ),
                            ),
                          ),
                          if (goal['due_day'] != null)
                            Text(
                              'Due ${goal.text('due_day')}',
                              style: mono.copyWith(
                                fontSize: 11,
                                color: FrodigyColors.quiet,
                              ),
                            ),
                        ],
                      ),
                    ] else if (kind == 'recurring') ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (subtitles.isNotEmpty)
                            Text(
                              subtitles.join(' · '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          if (done)
                            Text(
                              'Completed',
                              style: mono.copyWith(
                                fontSize: 11,
                                color: FrodigyColors.success,
                              ),
                            )
                          else
                            _cadenceDots(goal),
                        ],
                      ),
                    ] else if (subtitles.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitles.join(' · '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paths = widget.data.paths;
    final active =
        paths.where((row) => row['id'] == _selected).firstOrNull ?? paths.first;
    final goals = widget.data.goals.where(
      (row) => row['path_id'] == active['id'],
    );
    final checkpoints = widget.data.milestones.where(
      (row) => row['path_id'] == active['id'],
    );
    final total = checkpoints.length;
    final completed = checkpoints
        .where((row) => row['completed_day'] != null)
        .length;
    return LayoutBuilder(
      builder: (context, width) {
        final groups = [
          _goalGroup(
            active,
            'long',
            'Long-term goals',
            goals.where((goal) => goal['kind'] == 'long'),
          ),
          _goalGroup(
            active,
            'short',
            'Short-term goals',
            goals.where((goal) => goal['kind'] == 'short'),
          ),
          _goalGroup(
            active,
            'recurring',
            'Recurring goals',
            goals.where((goal) => goal['kind'] == 'recurring'),
          ),
        ];
        final count = width.maxWidth >= 1100
            ? 3
            : width.maxWidth >= 760
            ? 2
            : 1;
        final groupWidth = (width.maxWidth - 16 * (count - 1)) / count;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (width.maxWidth >= 760)
                  for (final path in paths)
                    ChoiceChip(
                      label: Text(
                        path.text('title'),
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: active['id'] == path['id'],
                      onSelected: (_) =>
                          setState(() => _selected = path.number('id')),
                    )
                else
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<int>(
                      initialValue: active.number('id'),
                      decoration: const InputDecoration(
                        labelText: 'Learning path',
                      ),
                      isExpanded: true,
                      items: [
                        for (final path in paths)
                          DropdownMenuItem(
                            value: path.number('id'),
                            child: Text(
                              path.text('title'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() => _selected = value),
                    ),
                  ),
                OutlinedButton(
                  onPressed: () => _pathForm(active),
                  child: const Text('Rename path'),
                ),
                FilledButton.icon(
                  onPressed: _pathForm,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('New path'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Panel(
              child: Builder(
                builder: (context) {
                  final heroLeft = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              active.text('title'),
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: FrodigyColors.onSuccess,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Active Path',
                              style: mono.copyWith(
                                fontSize: 11,
                                color: FrodigyColors.success,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (active.text('description').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          active.text('description'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  );
                  final heroRight = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Path completion',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          Text(
                            total == 0
                                ? 'No milestones'
                                : '${(100 * completed / total).round()}% · $completed / $total milestones',
                            style: mono.copyWith(
                              fontSize: 11,
                              color: FrodigyColors.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: total == 0 ? 0 : completed / total,
                        minHeight: 6,
                        color: FrodigyColors.primary,
                        backgroundColor: FrodigyColors.hover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${goals.where((g) => g['kind'] == 'long').length} long-term · '
                        '${goals.where((g) => g['kind'] == 'short').length} short-term · '
                        '${goals.where((g) => g['kind'] == 'recurring').length} recurring',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  );
                  if (width.maxWidth >= 900) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(flex: 6, child: heroLeft),
                        Container(
                          width: 1,
                          height: 52,
                          margin: const EdgeInsets.symmetric(horizontal: 20),
                          color: FrodigyColors.border,
                        ),
                        Expanded(flex: 5, child: heroRight),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heroLeft,
                      const SizedBox(height: 12),
                      heroRight,
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                for (final group in groups)
                  SizedBox(width: groupWidth, child: group),
              ],
            ),
            const SizedBox(height: 16),
            Panel(child: _milestones(active, null)),
          ],
        );
      },
    );
  }
}

class _GoalDetails extends StatelessWidget {
  const _GoalDetails({
    required this.id,
    required this.data,
    required this.edit,
    required this.milestones,
  });

  final int id;
  final ValueListenable<WorkspaceSnapshot> data;
  final void Function(Fields) edit;
  final Widget Function(Fields) milestones;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: data,
    builder: (context, snapshot, _) {
      final current = snapshot.goals.firstWhere((goal) => goal['id'] == id);
      return AlertDialog(
        constraints: const BoxConstraints(maxWidth: 520),
        scrollable: true,
        title: Text(current.text('title')),
        content: SizedBox(
          width: 480,
          child: current.text('kind') == 'recurring'
              ? Text('Starts ${current.text('anchor_day')}')
              : milestones(current),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(context);
              edit(current);
            },
            child: const Text('Edit goal'),
          ),
        ],
      );
    },
  );
}
