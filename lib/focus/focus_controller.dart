import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import '../platform/windows_bridge.dart';

enum FocusPhase { idle, focus, breakTime }

class AppAlert {
  const AppAlert({
    required this.message,
    required this.at,
    this.delivered = false,
  });

  final String message;
  final DateTime at;
  final bool delivered;
}

/// Manages the persisted focus/break state machine using the awake clock so
/// Windows sleep and hibernation never consume remaining time.
class FocusController extends ChangeNotifier {
  FocusController({
    required this.bridge,
    required this.save,
    DateTime Function()? wallClock,
    this.checkpointInterval = const Duration(seconds: 10),
  }) : _wallClock = wallClock ?? DateTime.now;

  final DesktopBridge bridge;
  final Future<void> Function(String command, Fields fields) save;
  final DateTime Function() _wallClock;
  final Duration checkpointInterval;

  int? _cycleId;
  FocusPhase _phase = FocusPhase.idle;
  int _remainingSeconds = 0;
  int _plannedSeconds = 0;
  int _phaseStartAwakeUs = 0;
  int _lastPersistedAwakeUs = 0;
  int _phaseBaseRemainingSeconds = 0;
  String _label = '';
  int? _pathId;
  int? _goalId;
  int? _taskId;
  bool _windowVisible = true;
  bool _transitioning = false;
  bool _notificationsAvailable = true;
  String? _recoveryNotice;
  String? _lastToast;
  DateTime? _lastToastAt;
  final List<AppAlert> _alerts = [];

  Timer? _uiTick;
  Timer? _phaseTimer;
  Timer? _checkpointTimer;
  bool _disposed = false;

  FocusPhase get phase => _phase;
  bool get isActive => _phase != FocusPhase.idle;
  bool get isFocusing => _phase == FocusPhase.focus;
  bool get isBreak => _phase == FocusPhase.breakTime;
  int? get cycleId => _cycleId;
  int get remainingSeconds => _remainingSeconds;
  int get plannedSeconds => _plannedSeconds;
  String get label => _label;
  int? get pathId => _pathId;
  int? get goalId => _goalId;
  int? get taskId => _taskId;
  bool get windowVisible => _windowVisible;
  bool get notificationsAvailable => _notificationsAvailable;
  String? get recoveryNotice => _recoveryNotice;
  String? get lastToast => _lastToast;
  List<AppAlert> get alerts => List.unmodifiable(_alerts);

  String get formattedRemaining {
    final safe = _remainingSeconds.clamp(0, 99999);
    final minutes = safe ~/ 60;
    final seconds = safe % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  void clearRecoveryNotice() {
    if (_recoveryNotice == null) return;
    _recoveryNotice = null;
    notifyListeners();
  }

  void clearToast() {
    if (_lastToast == null) return;
    _lastToast = null;
    _lastToastAt = null;
    notifyListeners();
  }

  void clearAlerts() {
    _alerts.clear();
    notifyListeners();
  }

  void _emitToast(String message) {
    _lastToast = message;
    _lastToastAt = _wallClock();
    notifyListeners();
  }

  void setRecoveredCycles(List<Fields> recovered) {
    if (recovered.isEmpty) return;
    final last = recovered.last;
    if (last.text('focus_outcome') == 'interrupted') {
      _recoveryNotice = 'Focus interrupted. Partial recorded time saved.';
    } else if (last.text('break_outcome') == 'interrupted') {
      _recoveryNotice = 'Focus saved. Break interrupted.';
    }
    _alerts.insert(
      0,
      AppAlert(message: _recoveryNotice ?? 'Session recovered.', at: _wallClock()),
    );
    notifyListeners();
  }

  void setWindowVisible(bool visible) {
    if (_windowVisible == visible) return;
    _windowVisible = visible;
    if (visible) {
      unawaited(refreshFromAwakeClock());
      _ensureUiTicker();
    } else {
      _uiTick?.cancel();
      _uiTick = null;
    }
  }

  Future<void> start({
    int? pathId,
    int? goalId,
    int? taskId,
    String? label,
    required WorkspaceSnapshot snapshot,
  }) async {
    if (isActive) return;
    await save('startFocus', {
      'path_id': pathId,
      'goal_id': goalId,
      'task_id': taskId,
      'label': label ?? '',
    });
    final settings = snapshot.settings;
    // Wait: the caller passes the pre-start snapshot; pull settings safely.
    final focusMinutes = settings.number('focus_minutes');
    _activateFromFields({
      'id': null,
      'path_id': pathId,
      'goal_id': goalId,
      'task_id': taskId,
      'label': label ?? '',
      'status': 'focus',
      'planned_focus_minutes': focusMinutes,
      'focus_remaining_seconds': focusMinutes * 60,
    });
  }

  /// Syncs the active cycle metadata after `save` refreshes the snapshot.
  Future<void> syncFromSnapshot(WorkspaceSnapshot snapshot) async {
    final active = snapshot.activeFocus;
    if (active == null) {
      if (_phase != FocusPhase.idle && !_transitioning) {
        _resetToIdle();
        notifyListeners();
      }
      return;
    }
    final status = active.text('status');
    final nextPhase = status == 'focus' ? FocusPhase.focus : FocusPhase.breakTime;
    final id = active.number('id');
    if (_cycleId == id && _phase == nextPhase) return;
    final awakeUs = await bridge.awakeMicroseconds();
    if (_disposed) return;
    _cycleId = id;
    _phase = nextPhase;
    _label = active.text('label');
    _pathId = active.optionalNumber('path_id');
    _goalId = active.optionalNumber('goal_id');
    _taskId = active.optionalNumber('task_id');
    _plannedSeconds =
        (nextPhase == FocusPhase.focus
            ? active.number('planned_focus_minutes')
            : active.number('planned_break_minutes')) *
        60;
    _phaseBaseRemainingSeconds = nextPhase == FocusPhase.focus
        ? active.number('focus_remaining_seconds')
        : active.number('break_remaining_seconds');
    _remainingSeconds = _phaseBaseRemainingSeconds;
    _phaseStartAwakeUs = awakeUs;
    _lastPersistedAwakeUs = awakeUs;
    _scheduleTimers();
    notifyListeners();
  }

  void _activateFromFields(Fields fields) {
    _phase = FocusPhase.focus;
    _plannedSeconds = fields.number('planned_focus_minutes') * 60;
    _remainingSeconds = _plannedSeconds;
    _phaseBaseRemainingSeconds = _plannedSeconds;
    _label = fields.text('label');
    _pathId = fields.optionalNumber('path_id');
    _goalId = fields.optionalNumber('goal_id');
    _taskId = fields.optionalNumber('task_id');
    _emitToast('Focus started');
  }

  Future<void> _notify(String message) async {
    final delivered = await bridge.showNotification(message);
    if (!delivered) _notificationsAvailable = false;
    _alerts.insert(
      0,
      AppAlert(message: message, at: _wallClock(), delivered: delivered),
    );
    if (_alerts.length > 20) _alerts.removeLast();
    _emitToast(message);
  }

  Future<int> _pendingDeltaSeconds(int nowAwakeUs) async {
    final elapsedUs = (nowAwakeUs - _lastPersistedAwakeUs).clamp(0, 1 << 60);
    return elapsedUs ~/ 1000000;
  }

  Future<void> refreshFromAwakeClock() async {
    if (!isActive || _transitioning || _disposed) return;
    final awakeUs = await bridge.awakeMicroseconds();
    if (_disposed || !isActive || _transitioning) return;
    final elapsedSeconds =
        ((awakeUs - _phaseStartAwakeUs).clamp(0, 1 << 60)) ~/ 1000000;
    final remaining = (_phaseBaseRemainingSeconds - elapsedSeconds).clamp(
      0,
      _plannedSeconds,
    );
    if (remaining != _remainingSeconds) {
      _remainingSeconds = remaining;
      notifyListeners();
    }
    if (remaining == 0) {
      await _finishCurrentPhase(awakeUs);
    } else {
      _schedulePhaseTimer();
    }
  }

  Future<void> handleSuspend() async {
    _uiTick?.cancel();
    _uiTick = null;
    _phaseTimer?.cancel();
    _phaseTimer = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    await checkpointNow();
  }

  Future<void> handleResume() async {
    if (!isActive || _disposed) return;
    await refreshFromAwakeClock();
    _ensureCheckpointTimer();
    if (_windowVisible) _ensureUiTicker();
  }

  Future<void> checkpointNow() async {
    final id = _cycleId;
    if (id == null || !isActive || _transitioning) return;
    final awakeUs = await bridge.awakeMicroseconds();
    final delta = await _pendingDeltaSeconds(awakeUs);
    if (delta <= 0) return;
    final totalElapsed =
        ((awakeUs - _phaseStartAwakeUs).clamp(0, 1 << 60)) ~/ 1000000;
    final remaining = (_phaseBaseRemainingSeconds - totalElapsed).clamp(
      0,
      _plannedSeconds,
    );
    _lastPersistedAwakeUs = awakeUs;
    try {
      await save('checkpointFocus', {
        'id': id,
        if (_phase == FocusPhase.focus) ...{
          'focus_delta_seconds': delta,
          'focus_remaining_seconds': remaining,
        } else ...{
          'break_delta_seconds': delta,
          'break_remaining_seconds': remaining,
        },
        'local_day': localDay(_wallClock()),
      });
    } catch (_) {
      // Keep running; next checkpoint or recovery will persist committed state.
    }
  }

  Future<void> _finishCurrentPhase(int awakeUs) async {
    if (_transitioning || !isActive) return;
    final id = _cycleId;
    if (id == null) return;
    _transitioning = true;
    _cancelTimers();
    try {
      final delta = await _pendingDeltaSeconds(awakeUs);
      if (_phase == FocusPhase.focus) {
        await save('completeFocusPhase', {
          'id': id,
          'focus_delta_seconds': delta,
          'local_day': localDay(_wallClock()),
        });
        await _notify('Focus complete. Break started.');
      } else if (_phase == FocusPhase.breakTime) {
        await save('completeBreakPhase', {
          'id': id,
          'break_delta_seconds': delta,
        });
        _resetToIdle();
        await _notify('Break complete.');
      }
    } finally {
      _transitioning = false;
      notifyListeners();
    }
  }

  Future<void> cancelCurrent() async {
    final id = _cycleId;
    if (id == null || !isActive) return;
    _cancelTimers();
    final awakeUs = await bridge.awakeMicroseconds();
    final delta = await _pendingDeltaSeconds(awakeUs);
    if (_phase == FocusPhase.focus) {
      await save('cancelFocus', {
        'id': id,
        'focus_delta_seconds': delta,
        'local_day': localDay(_wallClock()),
      });
      _resetToIdle();
      _emitToast('Focus canceled');
    } else {
      await save('cancelBreak', {
        'id': id,
        'break_delta_seconds': delta,
      });
      _resetToIdle();
      _emitToast('Break ended. Focus session remains saved.');
    }
  }

  Future<void> interruptForExit() async {
    final id = _cycleId;
    if (id == null || !isActive) return;
    _cancelTimers();
    final awakeUs = await bridge.awakeMicroseconds();
    final delta = await _pendingDeltaSeconds(awakeUs);
    await save('interruptActiveFocus', {
      'id': id,
      if (_phase == FocusPhase.focus)
        'focus_delta_seconds': delta
      else
        'break_delta_seconds': delta,
      'local_day': localDay(_wallClock()),
    });
    _resetToIdle();
    notifyListeners();
  }

  /// Evaluates due task and recurring goal reminders with deduplication and
  /// generic privacy-preserving notification text.
  Future<void> evaluateReminders(WorkspaceSnapshot snapshot) async {
    if (snapshot.settings.number('reminders_enabled') != 1) return;
    final now = _wallClock();
    final today = localDay(now);
    final currentHhMm =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final delivered = {
      for (final row in snapshot.deliveredReminders)
        (
          row.text('item_kind'),
          row.number('item_id'),
          row.text('occurrence'),
          row.text('scheduled_for'),
        ),
    };
    for (final task in snapshot.tasks) {
      if (task['completed_day'] != null) continue;
      final reminderAt = task.text('reminder_at');
      if (reminderAt.isEmpty) continue;
      final parsed = DateTime.tryParse(reminderAt);
      if (parsed == null || parsed.isAfter(now)) continue;
      final key = ('task', task.number('id'), '', reminderAt);
      if (delivered.contains(key)) continue;
      await save('recordReminderDelivery', {
        'item_kind': 'task',
        'item_id': task.number('id'),
        'occurrence': '',
        'scheduled_for': reminderAt,
      });
      await _notify('A task reminder is due.');
    }
    for (final goal in snapshot.goals) {
      if (goal['kind'] != 'recurring' || goal['occurrence_completed'] == true) {
        continue;
      }
      final occurrence = goal.text('occurrence');
      final time = goal.text('reminder_time');
      if (occurrence.isEmpty || time.isEmpty) continue;
      if (time.compareTo(currentHhMm) > 0) continue;
      final scheduledFor = '${today}T$time';
      final key = ('recurring', goal.number('id'), occurrence, scheduledFor);
      if (delivered.contains(key)) continue;
      await save('recordReminderDelivery', {
        'item_kind': 'recurring',
        'item_id': goal.number('id'),
        'occurrence': occurrence,
        'scheduled_for': scheduledFor,
      });
      await _notify('A recurring goal reminder is due.');
    }
  }

  void _scheduleTimers() {
    _cancelTimers();
    _schedulePhaseTimer();
    _ensureCheckpointTimer();
    if (_windowVisible) _ensureUiTicker();
  }

  void _schedulePhaseTimer() {
    _phaseTimer?.cancel();
    if (!isActive || _remainingSeconds <= 0) return;
    _phaseTimer = Timer(
      Duration(seconds: _remainingSeconds),
      () => unawaited(refreshFromAwakeClock()),
    );
  }

  void _ensureCheckpointTimer() {
    _checkpointTimer?.cancel();
    if (_phase != FocusPhase.focus) return;
    _checkpointTimer = Timer.periodic(
      checkpointInterval,
      (_) => unawaited(checkpointNow()),
    );
  }

  void _ensureUiTicker() {
    _uiTick?.cancel();
    if (!isActive || !_windowVisible) return;
    _uiTick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(refreshFromAwakeClock()),
    );
  }

  void _cancelTimers() {
    _uiTick?.cancel();
    _uiTick = null;
    _phaseTimer?.cancel();
    _phaseTimer = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
  }

  void _resetToIdle() {
    _cancelTimers();
    _cycleId = null;
    _phase = FocusPhase.idle;
    _remainingSeconds = 0;
    _plannedSeconds = 0;
    _phaseBaseRemainingSeconds = 0;
    _label = '';
    _pathId = null;
    _goalId = null;
    _taskId = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    super.dispose();
  }

  /// Helper to avoid stale toast display after 3 seconds.
  bool get hasFreshToast {
    final at = _lastToastAt;
    if (_lastToast == null || at == null) return false;
    return _wallClock().difference(at) < const Duration(seconds: 4);
  }
}
