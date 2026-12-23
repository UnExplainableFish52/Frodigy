import 'dart:io';
import 'dart:isolate';

import 'backup.dart';
import 'workspace.dart';

String defaultWorkspacePath() {
  final appData = Platform.environment['LOCALAPPDATA'];
  if (appData == null || appData.isEmpty) {
    throw const WorkspaceError('Windows could not locate Local AppData.');
  }
  return File.fromUri(
    Directory(appData).uri.resolve('Frodigy/frodigy.sqlite'),
  ).path;
}

class WorkspaceSnapshot {
  const WorkspaceSnapshot(this._data);

  final Fields _data;

  Fields get profile => (_data['profile'] as Fields?) ?? const {};
  Fields get settings =>
      (_data['settings'] as Fields?) ??
      const {
        'focus_minutes': 25,
        'break_minutes': 5,
        'close_to_tray': 0,
        'reminders_enabled': 1,
        'launch_mode': 'fullscreen',
        'external_access_enabled': 0,
        'workspace_generation': '',
      };
  List<Fields> get paths => _list('paths');
  List<Fields> get goals => _list('goals');
  List<Fields> get milestones => _list('milestones');
  List<Fields> get tasks => _list('tasks');
  List<Fields> get subtasks => _list('subtasks');
  List<Fields> get occurrences => _list('occurrences');
  List<Fields> get todayActivity => _list('today_activity');
  List<Fields> get activity => _list('activity');
  Fields? get activeFocus => _data['active_focus'] as Fields?;
  List<Fields> get focusCycles => _list('focus_cycles');
  List<Fields> get focusDailySeconds => _list('focus_daily_seconds');
  List<Fields> get journalEntries => _list('journal_entries');
  List<Fields> get deliveredReminders => _list('delivered_reminders');

  List<Fields> _list(String key) =>
      ((_data[key] as List?) ?? const []).cast<Fields>();
}

class WorkspaceWorker {
  WorkspaceWorker._(this._port, this.pendingRecoveryNotice);

  final SendPort _port;
  final String? pendingRecoveryNotice;

  static Future<WorkspaceWorker> open(String path) async {
    final ready = ReceivePort();
    try {
      await Isolate.spawn(_serve, (path, ready.sendPort));
      final result = await ready.first;
      if (result is (SendPort, String?)) {
        return WorkspaceWorker._(result.$1, result.$2);
      }
      throw WorkspaceError(result as String);
    } finally {
      ready.close();
    }
  }

  Future<WorkspaceSnapshot> snapshot(DateTime now) async =>
      WorkspaceSnapshot(await _call('snapshot', const {}, now) as Fields);

  /// Returns a fresh snapshot only if `PRAGMA data_version` changed on the
  /// worker connection (e.g. due to an external CLI write).
  Future<WorkspaceSnapshot?> refreshIfChanged(DateTime now) async {
    final result = await _call('refreshIfChanged', const {}, now);
    if (result == null) return null;
    return WorkspaceSnapshot(result as Fields);
  }

  Future<int> dataVersion() async =>
      await _call('dataVersion', const {}, DateTime.now()) as int;

  Future<WorkspaceSnapshot> apply(
    String command,
    Fields fields,
    DateTime now,
  ) async => WorkspaceSnapshot(await _call(command, fields, now) as Fields);

  Future<(WorkspaceSnapshot, List<Fields>)> recoverActiveFocus(
    DateTime now,
  ) async {
    final (snapshot, recovered) =
        await _call('recoverActiveFocus', const {}, now)
            as (Fields, List<Fields>);
    return (WorkspaceSnapshot(snapshot), recovered);
  }

  Future<void> close() async => _call('close', const {}, DateTime.now());

  Future<Object?> _call(String command, Fields fields, DateTime now) async {
    final response = ReceivePort();
    try {
      _port.send((command, fields, now, response.sendPort));
      final (value, error) = await response.first as (Object?, String?);
      if (error != null) throw WorkspaceError(error);
      return value;
    } finally {
      response.close();
    }
  }
}

void _serve((String, SendPort) args) {
  final (path, ready) = args;
  final Workspace store;
  String? recoveryNotice;
  try {
    recoveryNotice = BackupService.resolvePendingRestore(path);
    store = Workspace.open(path);
  } catch (error) {
    ready.send(error.toString());
    return;
  }
  var lastDataVersion = store.dataVersion();
  final requests = ReceivePort();
  ready.send((requests.sendPort, recoveryNotice));
  requests.listen((message) {
    final (command, fields, now, response) =
        message as (String, Fields, DateTime, SendPort);
    try {
      if (command == 'close') {
        requests.close();
        store.close();
        response.send((null, null));
        return;
      }
      if (command == 'dataVersion') {
        response.send((store.dataVersion(), null));
        return;
      }
      if (command == 'refreshIfChanged') {
        final current = store.dataVersion();
        if (current == lastDataVersion) {
          response.send((null, null));
          return;
        }
        lastDataVersion = current;
        response.send((store.snapshot(now), null));
        return;
      }
      if (command == 'recoverActiveFocus') {
        final recovered = store.recoverActiveFocus(now);
        lastDataVersion = store.dataVersion();
        response.send(((store.snapshot(now), recovered), null));
        return;
      }
      if (command != 'snapshot') store.apply(command, fields, now);
      lastDataVersion = store.dataVersion();
      response.send((store.snapshot(now), null));
    } catch (error) {
      response.send((null, error.toString()));
    }
  });
}
