import 'package:flutter/material.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import 'design.dart';
import 'record_editor.dart';

Map<int, String> options(Iterable<Fields> rows, {String? empty}) => {
  0: ?empty,
  for (final row in rows) row.number('id'): row.text('title'),
};

Future<void> editTask(
  BuildContext context,
  WorkspaceSnapshot data,
  SaveRecord save, [
  Fields? task,
]) => editRecord(
  context,
  title: task == null ? 'New task' : 'Edit task',
  initial: task ?? {},
  fields: (record) {
    final path = record.optionalNumber('path_id');
    final goal = record.optionalNumber('goal_id');
    return [
      const EditField('title', 'Task title'),
      EditField(
        'path_id',
        'Learning path',
        choices: options(data.paths, empty: 'Standalone'),
        clears: const ['goal_id', 'milestone_id'],
      ),
      if (path != null)
        EditField(
          'goal_id',
          'Goal',
          choices: options(
            data.goals.where((row) => row['path_id'] == path),
            empty: 'No goal',
          ),
          clears: const ['milestone_id'],
        ),
      if (path != null)
        EditField(
          'milestone_id',
          'Milestone',
          choices: options(
            data.milestones.where(
              (row) =>
                  row['path_id'] == path &&
                  (goal == null || row['goal_id'] == goal),
            ),
            empty: 'No milestone',
          ),
        ),
      const EditField('due_at', 'Deadline', hint: 'YYYY-MM-DD HH:MM'),
      const EditField('reminder_at', 'Reminder', hint: 'YYYY-MM-DD HH:MM'),
    ];
  },
  save: (fields) => save('saveTask', fields),
);

bool overdue(Fields task, DateTime now) {
  final due = DateTime.tryParse(task.text('due_at'));
  return task['completed_day'] == null && due != null && due.isBefore(now);
}

String dueStatus(Fields task, DateTime now) {
  if (task['completed_day'] != null) return 'Completed';
  if (overdue(task, now)) return 'Overdue';
  final due = task.text('due_at');
  if (due.startsWith(localDay(now))) return 'Due today';
  final tomorrow = localDay(calendarDay(localDay(now)).add(const Duration(days: 1)));
  if (due.startsWith(tomorrow)) return 'Tomorrow';
  return due.isEmpty ? '' : due.replaceAll('T', ' · ');
}

/// Compact pill badge used for learning paths and due-date indicators.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    this.border,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
      border: border == null ? null : Border.all(color: border!),
    ),
    child: Text(
      label,
      style: mono.copyWith(fontSize: 11, color: foreground),
      overflow: TextOverflow.ellipsis,
    ),
  );
}

class QuickTaskField extends StatefulWidget {
  const QuickTaskField({super.key, required this.save});

  final SaveRecord save;

  @override
  State<QuickTaskField> createState() => _QuickTaskFieldState();
}

class _QuickTaskFieldState extends State<QuickTaskField> {
  final _title = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save('saveTask', {'title': _title.text});
      if (mounted) _title.clear();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: TextField(
          controller: _title,
          readOnly: _saving,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            labelText: 'Quick add a task',
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
      ),
      const SizedBox(width: 8),
      OutlinedButton(
        onPressed: _saving ? null : _add,
        child: const Text('Add task'),
      ),
    ],
  );
}

class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.task,
    required this.now,
    required this.path,
    required this.onDetails,
    required this.onComplete,
    this.selected = false,
    this.focusNode,
  });

  final Fields task;
  final DateTime now;
  final String path;
  final VoidCallback onDetails;
  final VoidCallback onComplete;
  final bool selected;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final title = task.text('title');
    final done = task['completed_day'] != null;
    final isOverdue = overdue(task, now);
    final status = dueStatus(task, now);
    final (dueFg, dueBg) = switch (status) {
      'Completed' => (FrodigyColors.success, FrodigyColors.onSuccess),
      'Overdue' => (FrodigyColors.danger, FrodigyColors.dangerContainer),
      'Due today' => (FrodigyColors.primary, FrodigyColors.onPrimary),
      'Tomorrow' => (FrodigyColors.warning, FrodigyColors.onWarning),
      _ => (FrodigyColors.muted, Colors.transparent),
    };
    return RowSurface(
      selected: selected,
      child: Row(
        children: [
          Checkbox(
            semanticLabel: done ? '$title completed' : 'Complete $title',
            value: done,
            onChanged: done ? null : (_) => onComplete(),
          ),
          Expanded(
            child: InkWell(
              focusNode: focusNode,
              borderRadius: BorderRadius.circular(8),
              focusColor: FrodigyColors.hover,
              onTap: onDetails,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: done
                            ? const TextStyle(
                                decoration: TextDecoration.lineThrough,
                                color: FrodigyColors.quiet,
                              )
                            : null,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      fit: FlexFit.loose,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (task['reminder_at'] != null && !done)
                            const Tooltip(
                              message: 'Reminder set',
                              child: Icon(
                                Icons.notifications_active_outlined,
                                size: 15,
                                color: FrodigyColors.warning,
                              ),
                            ),
                          if (path.isNotEmpty)
                            StatusPill(
                              label: path,
                              foreground: FrodigyColors.muted,
                              background: FrodigyColors.raised,
                              border: FrodigyColors.border,
                            ),
                          if (status.isNotEmpty)
                            (isOverdue ||
                                    status == 'Due today' ||
                                    status == 'Tomorrow' ||
                                    done)
                                ? StatusPill(
                                    label: status,
                                    foreground: dueFg,
                                    background: dueBg,
                                  )
                                : Text(
                                    status,
                                    style: mono.copyWith(
                                      fontSize: 11,
                                      color: FrodigyColors.muted,
                                    ),
                                  ),
                          const Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: FrodigyColors.quiet,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _TaskFilter {
  all('All'),
  overdue('Overdue'),
  upcoming('Upcoming'),
  completed('Completed');

  const _TaskFilter(this.label);
  final String label;
}

class TasksPage extends StatefulWidget {
  const TasksPage({
    super.key,
    required this.data,
    required this.now,
    required this.save,
    this.openTaskId,
    this.navigationRequest = 0,
    this.startFocusOnTask,
  });

  final WorkspaceSnapshot data;
  final DateTime now;
  final SaveRecord save;
  final int? openTaskId;
  final int navigationRequest;
  final void Function(Fields task)? startFocusOnTask;

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final _heading = FocusNode();
  final _rows = <int, FocusNode>{};
  final _searchInput = TextEditingController();
  final _pathControl = GlobalKey<FormFieldState<int>>();
  _TaskFilter _filter = _TaskFilter.all;
  int _path = 0;
  String _search = '';
  int? _selected;
  bool _detail = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.openTaskId;
    _detail = _selected != null;
  }

  @override
  void didUpdateWidget(TasksPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.navigationRequest != oldWidget.navigationRequest &&
        widget.openTaskId != null) {
      _selected = widget.openTaskId;
      _detail = true;
      _filter = _TaskFilter.all;
      _path = 0;
      _search = '';
      _searchInput.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pathControl.currentState?.didChange(0);
      });
    }
  }

  @override
  void dispose() {
    _heading.dispose();
    _searchInput.dispose();
    for (final node in _rows.values) {
      node.dispose();
    }
    super.dispose();
  }

  List<Fields> get _visible => widget.data.tasks.where((task) {
    if (_path != 0 && task['path_id'] != _path) return false;
    if (!task.text('title').toLowerCase().contains(_search)) return false;
    final done = task['completed_day'] != null;
    final isOverdue = overdue(task, widget.now);
    return switch (_filter) {
      _TaskFilter.all => true,
      _TaskFilter.overdue => isOverdue,
      _TaskFilter.upcoming => !done && !isOverdue,
      _TaskFilter.completed => done,
    };
  }).toList();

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

  void _focusList(int? next) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (_rows[next] ?? _heading).requestFocus();
    });
  }

  Future<void> _delete(Fields task) async {
    final visible = _visible;
    final index = visible.indexWhere((row) => row['id'] == task['id']);
    final next = index >= 0
        ? (visible.elementAtOrNull(index + 1) ??
                  (index > 0 ? visible[index - 1] : null))
              ?.number('id')
        : null;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _DeleteTaskDialog(
        task: task,
        delete: () => widget.save('deleteTask', task),
      ),
    );
    if (deleted != true || !mounted) return;
    setState(() {
      _selected = next;
      _detail = false;
    });
    _focusList(next);
  }

  Widget _list(BuildContext context) {
    final scoped = widget.data.tasks.where((task) {
      if (_path != 0 && task['path_id'] != _path) return false;
      if (!task.text('title').toLowerCase().contains(_search)) return false;
      return true;
    }).toList();
    final allCount = scoped.length;
    final overdueCount = scoped
        .where((task) => overdue(task, widget.now))
        .length;
    final visible = _visible;
    final pathNames = options(widget.data.paths);
    final overdueRows = visible.where((task) => overdue(task, widget.now));
    final pendingRows = visible.where(
      (task) => task['completed_day'] == null && !overdue(task, widget.now),
    );
    final completedRows = visible.where(
      (task) => task['completed_day'] != null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          focusNode: _heading,
          child: Semantics(
            header: true,
            child: Text(
              'Tasks',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final filter in _TaskFilter.values)
              ChoiceChip(
                label: Text(
                  switch (filter) {
                    _TaskFilter.all => 'All ($allCount)',
                    _TaskFilter.overdue => 'Overdue ($overdueCount)',
                    _ => filter.label,
                  },
                ),
                selected: filter == _filter,
                onSelected: (_) => setState(() => _filter = filter),
              ),
            SizedBox(
              width: 190,
              child: TextField(
                controller: _searchInput,
                decoration: const InputDecoration(labelText: 'Filter tasks'),
                onChanged: (value) =>
                    setState(() => _search = value.toLowerCase().trim()),
              ),
            ),
            SizedBox(
              width: 188,
              child: DropdownButtonFormField<int>(
                key: _pathControl,
                initialValue: _path,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Learning path'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('All paths')),
                  for (final path in widget.data.paths)
                    DropdownMenuItem(
                      value: path.number('id'),
                      child: Text(
                        path.text('title'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _path = value ?? 0),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(child: QuickTaskField(save: widget.save)),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Panel(
              child: widget.data.tasks.isEmpty
                  ? const Text('No tasks yet. Add a task to get started.')
                  : Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        const Text('No tasks match these filters.'),
                        TextButton(
                          onPressed: () {
                            _searchInput.clear();
                            _pathControl.currentState?.didChange(0);
                            setState(() {
                              _filter = _TaskFilter.all;
                              _path = 0;
                              _search = '';
                            });
                          },
                          child: const Text('Clear filters'),
                        ),
                      ],
                    ),
            ),
          ),
        for (final (label, rows, accent) in [
          ('Overdue', overdueRows.toList(), FrodigyColors.danger),
          ('Pending', pendingRows.toList(), FrodigyColors.text),
          ('Completed', completedRows.toList(), FrodigyColors.success),
        ])
          if (rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (label == 'Overdue') ...[
                          const Icon(
                            Icons.warning_amber_outlined,
                            size: 18,
                            color: FrodigyColors.danger,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              label,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(color: accent),
                            ),
                          ),
                        ),
                        Text(
                          '${rows.length}',
                          style: mono.copyWith(color: FrodigyColors.quiet),
                        ),
                      ],
                    ),
                    for (final row in rows)
                      TaskRow(
                        task: row,
                        now: widget.now,
                        path: pathNames[row['path_id']] ?? '',
                        focusNode: _rows.putIfAbsent(
                          row.number('id'),
                          FocusNode.new,
                        ),
                        selected: _selected == row['id'],
                        onDetails: () => setState(() {
                          _selected = row.number('id');
                          _detail = true;
                        }),
                        onComplete: () => _save('completeTask', row),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _details(Fields task, {required bool compact}) {
    final data = widget.data;
    final subtasks = data.subtasks.where((row) => row['task_id'] == task['id']);
    final path = options(data.paths)[task['path_id']];
    final goal = options(data.goals)[task['goal_id']];
    final milestone = options(data.milestones)[task['milestone_id']];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  setState(() => _detail = false);
                  _focusList(_selected);
                },
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('Back to tasks'),
              ),
            ),
          Text(
            'Selected Task',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: FrodigyColors.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
          PanelHeading(
            task.text('title'),
            action: IconButton(
              onPressed: () => _delete(task),
              icon: const Icon(Icons.delete_outline, size: 18),
              tooltip: 'Delete task',
            ),
          ),
          if (path != null) _detailLine('Learning path', path),
          if (goal != null) _detailLine('Goal', goal),
          if (milestone != null) _detailLine('Milestone', milestone),
          if (task['due_at'] != null)
            _detailLine(
              'Deadline',
              task.text('due_at').replaceAll('T', ' · '),
              valueColor: overdue(task, widget.now)
                  ? FrodigyColors.danger
                  : FrodigyColors.primary,
            ),
          if (task['reminder_at'] != null)
            _detailLine(
              'Reminder',
              task.text('reminder_at').replaceAll('T', ' · '),
              valueColor: FrodigyColors.warning,
            ),
          if (task['completed_day'] != null)
            _detailLine(
              'Completed',
              task.text('completed_day'),
              valueColor: FrodigyColors.success,
            ),
          const SizedBox(height: 12),
          PanelHeading(
            'Subtasks',
            action: IconButton(
              tooltip: 'Add subtask',
              onPressed: () => editRecord(
                context,
                title: 'New subtask',
                initial: {'id': task['id'], 'revision': task['revision']},
                fields: (_) => const [EditField('title', 'Subtask title')],
                save: (fields) => widget.save('addSubtask', fields),
              ),
              icon: const Icon(Icons.add, size: 18),
            ),
          ),
          if (subtasks.isEmpty) const Text('No subtasks yet.'),
          for (final subtask in subtasks)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                subtask.text('title'),
                style: subtask['completed'] == 1
                    ? const TextStyle(
                        decoration: TextDecoration.lineThrough,
                        color: FrodigyColors.quiet,
                      )
                    : null,
              ),
              value: subtask['completed'] == 1,
              onChanged: subtask['completed'] == 1
                  ? null
                  : (_) => _save('completeSubtask', subtask),
            ),
          const SizedBox(height: 12),
          if (widget.startFocusOnTask != null && task['completed_day'] == null)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => widget.startFocusOnTask!(task),
                icon: const Icon(Icons.play_arrow, size: 16),
                label: Text(
                  'Start ${widget.data.settings.number('focus_minutes')}m focus on task',
                ),
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => editTask(context, data, widget.save, task),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit task'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailLine(String label, String value, {Color? valueColor}) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: FrodigyColors.border, width: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: FrodigyColors.muted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: (valueColor == null ? null : mono.copyWith(color: valueColor)),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final task = widget.data.tasks
          .where((row) => row['id'] == _selected)
          .firstOrNull;
      if (space.maxWidth < 756) {
        return _detail && task != null
            ? _details(task, compact: true)
            : _list(context);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 8, child: _list(context)),
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 300, maxWidth: 400),
            child: SizedBox(
              width: (space.maxWidth - 16) / 3,
              child: task == null
                  ? const Panel(
                      child: Text('Select a task to see its details.'),
                    )
                  : _details(task, compact: false),
            ),
          ),
        ],
      );
    },
  );
}

class _DeleteTaskDialog extends StatefulWidget {
  const _DeleteTaskDialog({required this.task, required this.delete});

  final Fields task;
  final Future<void> Function() delete;

  @override
  State<_DeleteTaskDialog> createState() => _DeleteTaskDialogState();
}

class _DeleteTaskDialogState extends State<_DeleteTaskDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.delete();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('Delete task?'),
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 520),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '“${widget.task.text('title')}” and its subtasks will leave the task list. Past activity will remain in history.',
          ),
          if (widget.task['reminder_at'] != null)
            const Text('Its pending reminder will be canceled.'),
          if (_error case final message?) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: const TextStyle(color: FrodigyColors.danger),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _delete,
          style: FilledButton.styleFrom(
            backgroundColor: FrodigyColors.danger,
            foregroundColor: FrodigyColors.onDanger,
          ),
          child: Text(_busy ? 'Deleting…' : 'Delete task'),
        ),
      ],
    ),
  );
}
