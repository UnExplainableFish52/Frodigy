import 'package:flutter/material.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import '../focus/focus_controller.dart';
import 'design.dart';
import 'progress.dart' show formatDurationSeconds;

class FocusShellButton extends StatelessWidget {
  const FocusShellButton({
    super.key,
    required this.focus,
    required this.defaultMinutes,
    required this.onStartDefault,
    required this.onOpenPanel,
  });

  final FocusController focus;
  final int defaultMinutes;
  final VoidCallback onStartDefault;
  final VoidCallback onOpenPanel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: focus,
      builder: (context, _) {
        if (!focus.isActive) {
          final idleText = '${defaultMinutes.toString().padLeft(2, '0')}:00';
          return Semantics(
            label: 'Start $defaultMinutes-minute focus',
            button: true,
            child: Tooltip(
              message: 'Start focus (Ctrl+Shift+F)',
              child: FilledButton.icon(
                onPressed: onStartDefault,
                icon: const Icon(Icons.timer_outlined, size: 16),
                label: Text(idleText, style: mono),
              ),
            ),
          );
        }
        final isBreak = focus.isBreak;
        final label = isBreak
            ? 'Break · ${focus.formattedRemaining}'
            : 'Focus · ${focus.formattedRemaining}';
        return Semantics(
          label: isBreak
              ? 'Break timer active, ${focus.formattedRemaining} remaining. Open timer.'
              : 'Focus timer active, ${focus.formattedRemaining} remaining. Open timer.',
          button: true,
          child: Tooltip(
            message: 'Open focus timer (Ctrl+Shift+F)',
            child: FilledButton.icon(
              onPressed: onOpenPanel,
              style: FilledButton.styleFrom(
                backgroundColor:
                    isBreak ? FrodigyColors.success : FrodigyColors.primary,
                foregroundColor:
                    isBreak ? FrodigyColors.onSuccess : FrodigyColors.onPrimary,
              ),
              icon: Icon(
                isBreak ? Icons.coffee_outlined : Icons.timer,
                size: 16,
              ),
              label: Text(label, style: mono),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showFocusDialog(
  BuildContext context, {
  required FocusController focus,
  required WorkspaceSnapshot data,
  required Future<void> Function({
    int? pathId,
    int? goalId,
    int? taskId,
    String? label,
  })
  onStart,
}) => showDialog<void>(
  context: context,
  builder: (context) => _FocusDialog(focus: focus, data: data, onStart: onStart),
);

class _FocusDialog extends StatefulWidget {
  const _FocusDialog({
    required this.focus,
    required this.data,
    required this.onStart,
  });

  final FocusController focus;
  final WorkspaceSnapshot data;
  final Future<void> Function({
    int? pathId,
    int? goalId,
    int? taskId,
    String? label,
  })
  onStart;

  @override
  State<_FocusDialog> createState() => _FocusDialogState();
}

class _FocusDialogState extends State<_FocusDialog> {
  bool _confirmingCancel = false;
  bool _busy = false;
  String? _error;
  int? _pathId;
  int? _taskId;
  final _labelController = TextEditingController();

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onStart(
        pathId: _pathId,
        taskId: _taskId,
        label: _labelController.text.trim(),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _cancelActive() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.focus.cancelCurrent();
      if (mounted) Navigator.pop(context);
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.focus,
      builder: (context, _) {
        final focus = widget.focus;
        final focusMinutes = widget.data.settings.number('focus_minutes');
        final breakMinutes = widget.data.settings.number('break_minutes');
        if (!focus.isActive) {
          return AlertDialog(
            title: const Text('Start focus session'),
            constraints: const BoxConstraints(maxWidth: 480),
            scrollable: true,
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Default cycle: $focusMinutes min focus · $breakMinutes min break',
                    style: mono.copyWith(color: FrodigyColors.primary),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _labelController,
                    decoration: const InputDecoration(
                      labelText: 'Session label (optional)',
                      hintText: 'What are you working on?',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _pathId ?? 0,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Learning path (optional)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 0,
                        child: Text('No path'),
                      ),
                      for (final path in widget.data.paths)
                        DropdownMenuItem(
                          value: path.number('id'),
                          child: Text(path.text('title')),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _pathId = value == 0 ? null : value;
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    initialValue: _taskId ?? 0,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Task (optional)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 0,
                        child: Text('No task'),
                      ),
                      for (final task in widget.data.tasks.where(
                        (row) => row['completed_day'] == null,
                      ))
                        DropdownMenuItem(
                          value: task.number('id'),
                          child: Text(
                            task.text('title'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _taskId = value == 0 ? null : value;
                    }),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(color: FrodigyColors.danger),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.play_arrow, size: 16),
                label: Text(_busy ? 'Starting…' : 'Start focus'),
              ),
            ],
          );
        }

        final isBreak = focus.isBreak;
        final accent =
            isBreak ? FrodigyColors.success : FrodigyColors.primary;
        final progress = focus.plannedSeconds <= 0
            ? 0.0
            : (1 - focus.remainingSeconds / focus.plannedSeconds).clamp(0.0, 1.0);
        return AlertDialog(
          title: Text(isBreak ? 'Break in progress' : 'Focus in progress'),
          constraints: const BoxConstraints(maxWidth: 460),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  focus.formattedRemaining,
                  textAlign: TextAlign.center,
                  style: heading(44, 52, tracking: -.5).copyWith(
                    fontFamily: 'Space Mono',
                    fontFamilyFallback: const ['Consolas'],
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  color: accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(height: 12),
                if (focus.label.isNotEmpty)
                  Text(
                    focus.label,
                    textAlign: TextAlign.center,
                    style: heading(16, 22),
                  ),
                Text(
                  isBreak
                      ? 'Focus phase is already saved as completed.'
                      : 'Time elapsed: ${formatDurationSeconds((focus.plannedSeconds - focus.remainingSeconds).clamp(0, focus.plannedSeconds))}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!focus.notificationsAvailable) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Windows desktop notifications appear unavailable. Phase alerts will still be recorded in-app.',
                    style: TextStyle(color: FrodigyColors.warning, fontSize: 12),
                  ),
                ],
                if (_confirmingCancel && !isBreak) ...[
                  const SizedBox(height: 12),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      color: FrodigyColors.dangerContainer,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: Text(
                        'End this unfinished focus session? Completed focus count will not change.',
                        style: TextStyle(color: FrodigyColors.onDangerContainer),
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: FrodigyColors.danger),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (!isBreak && !_confirmingCancel) ...[
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() => _confirmingCancel = true),
                child: const Text('Cancel focus'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Keep going'),
              ),
            ] else if (!isBreak && _confirmingCancel) ...[
              TextButton(
                autofocus: true,
                onPressed: _busy
                    ? null
                    : () => setState(() => _confirmingCancel = false),
                child: const Text('Keep focusing'),
              ),
              FilledButton(
                onPressed: _busy ? null : _cancelActive,
                style: FilledButton.styleFrom(
                  backgroundColor: FrodigyColors.danger,
                  foregroundColor: FrodigyColors.onDanger,
                ),
                child: Text(_busy ? 'Ending…' : 'End unfinished focus'),
              ),
            ] else ...[
              TextButton(
                onPressed: _busy ? null : _cancelActive,
                child: const Text('End break'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ],
        );
      },
    );
  }
}
