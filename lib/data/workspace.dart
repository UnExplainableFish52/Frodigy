import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'hash.dart';

typedef Fields = Map<String, Object?>;

extension FieldValues on Fields {
  int number(String key) => this[key] as int;
  int? optionalNumber(String key) => this[key] as int?;
  String text(String key) => this[key] as String? ?? '';
}

String localDay(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Calendar arithmetic stays independent of daylight saving transitions.
DateTime calendarDay(String value) {
  final parsed = DateTime.tryParse('${value}T00:00:00Z');
  if (parsed == null || localDay(parsed) != value) {
    throw const WorkspaceError('Enter a date in YYYY-MM-DD format.');
  }
  return parsed;
}

String? currentOccurrence({
  required String anchor,
  required int days,
  required String today,
}) {
  final start = calendarDay(anchor);
  final elapsed = calendarDay(today).difference(start).inDays;
  if (elapsed < 0) return null;
  return localDay(start.add(Duration(days: elapsed ~/ days * days)));
}

class WorkspaceError implements Exception {
  const WorkspaceError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Shared persistence and validation for both the desktop worker and CLI.
class Workspace {
  Workspace._(this._db, this._guard);

  static const applicationId = 0x46524447; // FRDG
  static const schemaVersion = 4;

  final Database _db;
  final RandomAccessFile _guard;

  /// Acquires a shared or exclusive file lock on `<workspacePath>.lock` with
  /// bounded retry and a user-facing [WorkspaceError] on timeout.
  static RandomAccessFile acquireFileLock(
    String workspacePath, {
    required bool exclusive,
    Duration timeout = const Duration(seconds: 2),
  }) {
    final file = File(workspacePath).absolute;
    file.parent.createSync(recursive: true);
    final guard = File('${file.path}.lock').openSync(mode: FileMode.append);
    final deadline = DateTime.now().add(timeout);
    final mode = exclusive ? FileLock.exclusive : FileLock.shared;
    while (true) {
      try {
        guard.lockSync(mode);
        return guard;
      } on FileSystemException {
        if (DateTime.now().isAfter(deadline)) {
          guard.closeSync();
          throw WorkspaceError(
            exclusive
                ? 'Another Frodigy window or CLI process is currently using the database. Close it and try again.'
                : 'The database is temporarily busy with a migration or restore. Try again shortly.',
          );
        }
        sleep(const Duration(milliseconds: 50));
      }
    }
  }

  /// Opens a workspace database for the GUI/worker, creating or migrating as needed.
  static Workspace open(String path) {
    final file = File(path).absolute;
    file.parent.createSync(recursive: true);
    var guard = acquireFileLock(file.path, exclusive: false);
    Database? connection;
    try {
      var db = connection = sqlite3.open(file.path);
      if (db.userVersion < schemaVersion) {
        connection = null;
        db.close();
        guard.closeSync();
        guard = acquireFileLock(file.path, exclusive: true);
        db = connection = sqlite3.open(file.path);
        db.execute('PRAGMA foreign_keys = ON');
        if (db.userVersion == 0) {
          _initialize(db);
        } else if (db.userVersion < schemaVersion) {
          final preAppId = db
              .select('PRAGMA application_id')
              .single
              .values
              .single;
          if (preAppId != applicationId) {
            throw const WorkspaceError(
              'This database is incompatible with this version of Frodigy.',
            );
          }
          _backupBeforeMigration(file, db);
          migrateDatabase(db);
        }
        connection = null;
        db.close();
        guard.closeSync();
        guard = acquireFileLock(file.path, exclusive: false);
        db = connection = sqlite3.open(file.path);
      }
      final appId = db.select('PRAGMA application_id').single.values.single;
      if (db.userVersion > schemaVersion) {
        throw WorkspaceError(
          'This database uses a newer schema (v${db.userVersion}) than this version of Frodigy supports (v$schemaVersion).',
        );
      }
      if (db.userVersion != schemaVersion || appId != applicationId) {
        throw const WorkspaceError(
          'This database is incompatible with this version of Frodigy.',
        );
      }
      final mode = db.select('PRAGMA journal_mode = WAL').single.values.single;
      if (mode != 'wal') {
        throw const WorkspaceError(
          'Frodigy needs a local database that supports WAL.',
        );
      }
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA busy_timeout = 250');
      return Workspace._(db, guard);
    } catch (_) {
      connection?.close();
      guard.closeSync();
      rethrow;
    }
  }

  /// Opens an existing workspace database for the companion CLI without migrating.
  static Workspace openForCli(String path) {
    final file = File(path).absolute;
    if (!file.existsSync()) {
      throw WorkspaceError(
        'No Frodigy database found at ${file.path}. Open Frodigy first to initialize it.',
      );
    }
    final marker = File('${file.path}.pending-restore.json');
    if (marker.existsSync()) {
      throw const WorkspaceError(
        'A restore recovery is pending. Open Frodigy to complete recovery before using the CLI.',
      );
    }
    final guard = acquireFileLock(
      file.path,
      exclusive: false,
      timeout: const Duration(seconds: 2),
    );
    Database? connection;
    try {
      // Re-check marker after acquiring shared lock to close the TOCTOU window.
      if (marker.existsSync()) {
        throw const WorkspaceError(
          'A restore recovery is pending. Open Frodigy to complete recovery before using the CLI.',
        );
      }
      final db = connection = sqlite3.open(file.path);
      final appId = db.select('PRAGMA application_id').single.values.single;
      if (appId != applicationId) {
        throw const WorkspaceError(
          'This database is incompatible with this version of Frodigy.',
        );
      }
      if (db.userVersion < schemaVersion) {
        throw WorkspaceError(
          'Database schema v${db.userVersion} needs to be upgraded to v$schemaVersion. Open Frodigy first to migrate safely.',
        );
      }
      if (db.userVersion > schemaVersion) {
        throw WorkspaceError(
          'Database schema v${db.userVersion} is newer than this CLI supports (v$schemaVersion). Update Frodigy.',
        );
      }
      db.execute('PRAGMA foreign_keys = ON');
      db.execute('PRAGMA busy_timeout = 2000');
      return Workspace._(db, guard);
    } catch (_) {
      connection?.close();
      guard.closeSync();
      rethrow;
    }
  }

  /// Forward-migrates an already open Frodigy database to [schemaVersion].
  static void migrateDatabase(Database db) {
    final appId = db.select('PRAGMA application_id').single.values.single;
    if (appId != applicationId) {
      throw const WorkspaceError(
        'This database is incompatible with this version of Frodigy.',
      );
    }
    if (db.userVersion > schemaVersion) {
      throw WorkspaceError(
        'Database schema v${db.userVersion} is newer than this version supports (v$schemaVersion).',
      );
    }
    if (db.userVersion == 1) _migrate1To2(db);
    if (db.userVersion == 2) _migrate2To3(db);
    if (db.userVersion == 3) _migrate3To4(db);
  }

  static void _backupBeforeMigration(File dbFile, Database db) {
    final backupsDir = Directory(
      File.fromUri(dbFile.parent.uri.resolve('backups')).path,
    )..createSync(recursive: true);
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '-');
    final targetName = 'pre-migration-v${db.userVersion}-$stamp';
    var target = File.fromUri(backupsDir.uri.resolve('$targetName.sqlite'));
    if (target.existsSync()) {
      target = File.fromUri(
        backupsDir.uri.resolve(
          '$targetName-${generateWorkspaceGeneration().substring(0, 6)}.sqlite',
        ),
      );
    }
    final staging = File('${target.path}.staging');
    if (staging.existsSync()) staging.deleteSync();
    try {
      final escaped = staging.path.replaceAll("'", "''");
      db.execute("VACUUM INTO '$escaped'");
      final check = sqlite3.open(staging.path, mode: OpenMode.readOnly);
      try {
        final integrity = check
            .select('PRAGMA integrity_check')
            .map((r) => r.values.single)
            .toList();
        if (integrity.length != 1 || integrity.single != 'ok') {
          throw const WorkspaceError(
            'Pre-migration backup failed integrity check.',
          );
        }
        final fkIssues = check.select('PRAGMA foreign_key_check');
        if (fkIssues.isNotEmpty) {
          throw const WorkspaceError(
            'Pre-migration backup failed foreign-key check.',
          );
        }
      } finally {
        check.close();
      }
      staging.renameSync(target.path);
    } catch (_) {
      if (staging.existsSync()) {
        try {
          staging.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static void _initialize(Database db) {
    if (db
        .select("SELECT 1 FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%'")
        .isNotEmpty) {
      throw const WorkspaceError(
        'The database already contains data without a Frodigy schema.',
      );
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute(_schemaV1);
      db.execute(_schemaV2Additions);
      db.execute(_schemaV4Tables);
      db.execute('UPDATE settings SET workspace_generation = ? WHERE id = 1', [
        generateWorkspaceGeneration(),
      ]);
      db.execute('PRAGMA application_id = $applicationId');
      db.userVersion = schemaVersion;
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static void _migrate1To2(Database db) {
    final appId = db.select('PRAGMA application_id').single.values.single;
    if (appId != applicationId) {
      throw const WorkspaceError(
        'This database is incompatible with this version of Frodigy.',
      );
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      db.execute('''
        CREATE TABLE activity_v2 (
          id INTEGER PRIMARY KEY,
          kind TEXT NOT NULL CHECK (kind IN ('task', 'goal', 'milestone', 'recurring', 'focus')),
          item_id INTEGER NOT NULL,
          occurrence TEXT NOT NULL DEFAULT '',
          path_id INTEGER REFERENCES paths(id),
          title TEXT NOT NULL,
          local_day TEXT NOT NULL,
          happened_at TEXT NOT NULL,
          UNIQUE (kind, item_id, occurrence)
        ) STRICT;
        INSERT INTO activity_v2 (id, kind, item_id, occurrence, path_id, title, local_day, happened_at)
          SELECT id, kind, item_id, occurrence, path_id, title, local_day, happened_at FROM activity;
        DROP TABLE activity;
        ALTER TABLE activity_v2 RENAME TO activity;
        CREATE INDEX activity_by_day ON activity(local_day, path_id);
      ''');
      db.execute(_schemaV2Tables);
      db.userVersion = 2;
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static void _migrate2To3(Database db) {
    final appId = db.select('PRAGMA application_id').single.values.single;
    if (appId != applicationId) {
      throw const WorkspaceError(
        'This database is incompatible with this version of Frodigy.',
      );
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      final hasLaunchMode = db
          .select('PRAGMA table_info(settings)')
          .any((row) => row['name'] == 'launch_mode');
      if (!hasLaunchMode) {
        db.execute(
          "ALTER TABLE settings ADD COLUMN launch_mode TEXT NOT NULL DEFAULT 'fullscreen' "
          "CHECK (launch_mode IN ('fullscreen', 'maximized'))",
        );
      }
      db.userVersion = 3;
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static void _migrate3To4(Database db) {
    final appId = db.select('PRAGMA application_id').single.values.single;
    if (appId != applicationId) {
      throw const WorkspaceError(
        'This database is incompatible with this version of Frodigy.',
      );
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      final columns = db
          .select('PRAGMA table_info(settings)')
          .map((row) => row['name'] as String)
          .toSet();
      if (!columns.contains('external_access_enabled')) {
        db.execute(
          'ALTER TABLE settings ADD COLUMN external_access_enabled INTEGER NOT NULL DEFAULT 0 '
          'CHECK (external_access_enabled IN (0, 1))',
        );
      }
      if (!columns.contains('workspace_generation')) {
        db.execute(
          "ALTER TABLE settings ADD COLUMN workspace_generation TEXT NOT NULL DEFAULT ''",
        );
      }
      final currentGen = db
          .select('SELECT workspace_generation FROM settings WHERE id = 1')
          .single['workspace_generation'] as String?;
      if (currentGen == null || currentGen.isEmpty) {
        db.execute(
          'UPDATE settings SET workspace_generation = ? WHERE id = 1',
          [generateWorkspaceGeneration()],
        );
      }
      db.execute(_schemaV4Tables);
      db.userVersion = 4;
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static const _schemaV1 = '''
    CREATE TABLE profile (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      name TEXT NOT NULL DEFAULT '',
      birth_day TEXT
    ) STRICT;
    INSERT INTO profile (id) VALUES (1);
    CREATE TABLE paths (
      id INTEGER PRIMARY KEY,
      title TEXT NOT NULL,
      description TEXT NOT NULL DEFAULT '',
      revision INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    INSERT INTO paths (title) VALUES ('Default');
    CREATE TABLE goals (
      id INTEGER PRIMARY KEY,
      path_id INTEGER NOT NULL REFERENCES paths(id),
      kind TEXT NOT NULL CHECK (kind IN ('long', 'short', 'recurring')),
      title TEXT NOT NULL,
      parent_id INTEGER REFERENCES goals(id),
      due_day TEXT,
      progress INTEGER NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100),
      interval_days INTEGER CHECK (interval_days > 0),
      anchor_day TEXT,
      next_interval_days INTEGER CHECK (next_interval_days > 0),
      next_anchor_day TEXT,
      target_minutes INTEGER CHECK (target_minutes > 0),
      reminder_time TEXT,
      completed_day TEXT,
      revision INTEGER NOT NULL DEFAULT 1,
      CHECK ((kind = 'recurring') = (interval_days IS NOT NULL AND anchor_day IS NOT NULL)),
      CHECK ((next_interval_days IS NULL) = (next_anchor_day IS NULL))
    ) STRICT;
    CREATE INDEX goal_path ON goals(path_id);
    CREATE TABLE milestones (
      id INTEGER PRIMARY KEY,
      path_id INTEGER NOT NULL REFERENCES paths(id),
      goal_id INTEGER REFERENCES goals(id),
      title TEXT NOT NULL,
      completed_day TEXT,
      revision INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    CREATE INDEX milestone_path ON milestones(path_id, goal_id);
    CREATE TABLE tasks (
      id INTEGER PRIMARY KEY,
      title TEXT NOT NULL,
      path_id INTEGER REFERENCES paths(id),
      goal_id INTEGER REFERENCES goals(id),
      milestone_id INTEGER REFERENCES milestones(id),
      due_at TEXT,
      reminder_at TEXT,
      completed_day TEXT,
      deleted_at TEXT,
      revision INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    CREATE INDEX task_active ON tasks(completed_day, due_at) WHERE deleted_at IS NULL;
    CREATE INDEX task_reminder ON tasks(reminder_at)
      WHERE deleted_at IS NULL AND completed_day IS NULL AND reminder_at IS NOT NULL;
    CREATE TABLE subtasks (
      id INTEGER PRIMARY KEY,
      task_id INTEGER NOT NULL REFERENCES tasks(id),
      title TEXT NOT NULL,
      completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1))
    ) STRICT;
    CREATE INDEX subtask_parent ON subtasks(task_id);
  ''';

  static const _schemaV2Additions = '''
    CREATE TABLE activity (
      id INTEGER PRIMARY KEY,
      kind TEXT NOT NULL CHECK (kind IN ('task', 'goal', 'milestone', 'recurring', 'focus')),
      item_id INTEGER NOT NULL,
      occurrence TEXT NOT NULL DEFAULT '',
      path_id INTEGER REFERENCES paths(id),
      title TEXT NOT NULL,
      local_day TEXT NOT NULL,
      happened_at TEXT NOT NULL,
      UNIQUE (kind, item_id, occurrence)
    ) STRICT;
    CREATE INDEX activity_by_day ON activity(local_day, path_id);
    $_schemaV2Tables
  ''';

  static const _schemaV2Tables = '''
    CREATE TABLE settings (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      focus_minutes INTEGER NOT NULL DEFAULT 25 CHECK (focus_minutes BETWEEN 1 AND 240),
      break_minutes INTEGER NOT NULL DEFAULT 5 CHECK (break_minutes BETWEEN 1 AND 120),
      close_to_tray INTEGER NOT NULL DEFAULT 0 CHECK (close_to_tray IN (0, 1)),
      reminders_enabled INTEGER NOT NULL DEFAULT 1 CHECK (reminders_enabled IN (0, 1)),
      launch_mode TEXT NOT NULL DEFAULT 'fullscreen' CHECK (launch_mode IN ('fullscreen', 'maximized')),
      external_access_enabled INTEGER NOT NULL DEFAULT 0 CHECK (external_access_enabled IN (0, 1)),
      workspace_generation TEXT NOT NULL DEFAULT ''
    ) STRICT;
    INSERT INTO settings (id) VALUES (1);
    CREATE TABLE focus_cycles (
      id INTEGER PRIMARY KEY,
      path_id INTEGER REFERENCES paths(id),
      goal_id INTEGER REFERENCES goals(id),
      task_id INTEGER REFERENCES tasks(id),
      label TEXT NOT NULL DEFAULT '',
      planned_focus_minutes INTEGER NOT NULL CHECK (planned_focus_minutes BETWEEN 1 AND 240),
      planned_break_minutes INTEGER NOT NULL CHECK (planned_break_minutes BETWEEN 1 AND 120),
      status TEXT NOT NULL CHECK (status IN ('focus', 'break', 'completed', 'canceled', 'interrupted')),
      focus_outcome TEXT NOT NULL CHECK (focus_outcome IN ('active', 'completed', 'canceled', 'interrupted')),
      break_outcome TEXT NOT NULL CHECK (break_outcome IN ('pending', 'active', 'completed', 'canceled', 'interrupted', 'skipped')),
      measured_focus_seconds INTEGER NOT NULL DEFAULT 0 CHECK (measured_focus_seconds >= 0),
      measured_break_seconds INTEGER NOT NULL DEFAULT 0 CHECK (measured_break_seconds >= 0),
      focus_remaining_seconds INTEGER NOT NULL DEFAULT 0 CHECK (focus_remaining_seconds >= 0),
      break_remaining_seconds INTEGER NOT NULL DEFAULT 0 CHECK (break_remaining_seconds >= 0),
      started_at TEXT NOT NULL,
      focus_completed_at TEXT,
      focus_local_day TEXT,
      ended_at TEXT,
      last_checkpoint_at TEXT NOT NULL,
      revision INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    CREATE UNIQUE INDEX focus_single_active ON focus_cycles ((1)) WHERE status IN ('focus', 'break');
    CREATE INDEX focus_by_started ON focus_cycles(started_at DESC, id DESC);
    CREATE TABLE focus_daily_seconds (
      cycle_id INTEGER NOT NULL REFERENCES focus_cycles(id),
      local_day TEXT NOT NULL,
      seconds INTEGER NOT NULL CHECK (seconds >= 0),
      PRIMARY KEY (cycle_id, local_day)
    ) STRICT;
    CREATE INDEX focus_daily_by_day ON focus_daily_seconds(local_day);
    CREATE TABLE journal_entries (
      id INTEGER PRIMARY KEY,
      entry_day TEXT NOT NULL,
      title TEXT NOT NULL DEFAULT '',
      body TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      revision INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    CREATE INDEX journal_by_day ON journal_entries(entry_day DESC, id DESC);
    CREATE TABLE reminder_deliveries (
      item_kind TEXT NOT NULL,
      item_id INTEGER NOT NULL,
      occurrence TEXT NOT NULL DEFAULT '',
      scheduled_for TEXT NOT NULL,
      delivered_at TEXT NOT NULL,
      PRIMARY KEY (item_kind, item_id, occurrence, scheduled_for)
    ) STRICT;
  ''';

  static const _schemaV4Tables = '''
    CREATE TABLE IF NOT EXISTS cli_receipts (
      operation_id TEXT PRIMARY KEY,
      request_hash TEXT NOT NULL,
      result_json TEXT NOT NULL,
      applied_at TEXT NOT NULL
    ) STRICT;
  ''';

  Fields snapshot(DateTime now) {
    final today = localDay(now);
    final goals = _rows('SELECT * FROM goals ORDER BY id');
    final occurrences = _rows(
      "SELECT item_id, occurrence, local_day FROM activity WHERE kind = 'recurring'"
      ' ORDER BY happened_at DESC, id DESC',
    );
    final completedOccurrences = {
      for (final row in occurrences)
        (row.number('item_id'), row.text('occurrence')),
    };
    for (final goal in goals.where((row) => row.text('kind') == 'recurring')) {
      final (anchor, interval) = _recurrence(goal, today);
      final occurrence = currentOccurrence(
        anchor: anchor,
        days: interval,
        today: today,
      );
      goal['effective_interval_days'] = interval;
      goal['occurrence'] = occurrence;
      goal['occurrence_completed'] = completedOccurrences.contains((
        goal.number('id'),
        occurrence,
      ));
    }
    final activeFocus = _rows(
      "SELECT * FROM focus_cycles WHERE status IN ('focus', 'break') ORDER BY id DESC LIMIT 1",
    );
    return {
      'profile': _rows('SELECT name, birth_day FROM profile').single,
      'settings': _rows(
        'SELECT focus_minutes, break_minutes, close_to_tray, reminders_enabled, '
        'launch_mode, external_access_enabled, workspace_generation FROM settings WHERE id = 1',
      ).single,
      'paths': _rows('SELECT * FROM paths ORDER BY id'),
      'goals': goals,
      'milestones': _rows('SELECT * FROM milestones ORDER BY id'),
      'tasks': _rows(
        'SELECT * FROM tasks WHERE deleted_at IS NULL ORDER BY id',
      ),
      'subtasks': _rows(
        'SELECT subtasks.*, tasks.revision AS task_revision '
        'FROM subtasks JOIN tasks ON task_id = tasks.id '
        'WHERE tasks.deleted_at IS NULL ORDER BY subtasks.id',
      ),
      'occurrences': occurrences,
      'today_activity': _rows(
        'SELECT kind, COUNT(*) AS total FROM activity WHERE local_day = ? GROUP BY kind',
        [today],
      ),
      'activity': _rows(
        'SELECT * FROM activity ORDER BY happened_at DESC, id DESC',
      ),
      'active_focus': activeFocus.firstOrNull,
      'focus_cycles': _rows(
        'SELECT * FROM focus_cycles ORDER BY started_at DESC, id DESC',
      ),
      'focus_daily_seconds': _rows(
        'SELECT cycle_id, local_day, seconds FROM focus_daily_seconds ORDER BY local_day DESC',
      ),
      'journal_entries': _rows(
        'SELECT * FROM journal_entries ORDER BY entry_day DESC, id DESC',
      ),
      'delivered_reminders': _rows(
        'SELECT item_kind, item_id, occurrence, scheduled_for, delivered_at '
        'FROM reminder_deliveries ORDER BY delivered_at DESC',
      ),
    };
  }

  List<Fields> taskReminders() => _rows(
    'SELECT id, reminder_at FROM tasks WHERE deleted_at IS NULL '
    'AND completed_day IS NULL AND reminder_at IS NOT NULL ORDER BY reminder_at',
  );

  List<Fields> activity() =>
      _rows('SELECT * FROM activity ORDER BY happened_at DESC, id DESC');

  List<Fields> focusCycles() =>
      _rows('SELECT * FROM focus_cycles ORDER BY started_at DESC, id DESC');

  List<Fields> journalEntries() =>
      _rows('SELECT * FROM journal_entries ORDER BY entry_day DESC, id DESC');

  /// Recovers any leftover active cycle(s) from a previous exit or crash.
  /// Returns the recovered cycles so the UI can show a concise notice.
  List<Fields> recoverActiveFocus(DateTime now) {
    final active = _rows(
      "SELECT * FROM focus_cycles WHERE status IN ('focus', 'break') ORDER BY id",
    );
    if (active.isEmpty) return const [];
    final utc = now.toUtc().toIso8601String();
    final recovered = <Fields>[];
    _db.execute('BEGIN IMMEDIATE');
    try {
      for (final cycle in active) {
        final id = cycle.number('id');
        final status = cycle.text('status');
        if (status == 'focus') {
          _db.execute(
            "UPDATE focus_cycles SET status = 'interrupted', focus_outcome = 'interrupted', "
            "break_outcome = 'skipped', ended_at = ?, last_checkpoint_at = ?, revision = revision + 1 "
            "WHERE id = ? AND status = 'focus'",
            [utc, utc, id],
          );
        } else if (status == 'break') {
          _db.execute(
            "UPDATE focus_cycles SET status = 'completed', break_outcome = 'interrupted', "
            "ended_at = ?, last_checkpoint_at = ?, revision = revision + 1 "
            "WHERE id = ? AND status = 'break'",
            [utc, utc, id],
          );
        }
        if (_db.updatedRows > 0) {
          recovered.add(
            _rows('SELECT * FROM focus_cycles WHERE id = ?', [id]).single,
          );
        }
      }
      _db.execute('COMMIT');
      return recovered;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Current SQLite `PRAGMA data_version` for detecting writes from other connections.
  int dataVersion() =>
      _db.select('PRAGMA data_version').single.values.single as int;

  /// Current `workspace_generation` token rotated on restore.
  String workspaceGeneration() =>
      _rows('SELECT workspace_generation FROM settings WHERE id = 1')
          .single
          .text('workspace_generation');

  /// Whether external CLI access is currently enabled in Settings.
  bool externalAccessEnabled() =>
      _rows('SELECT external_access_enabled FROM settings WHERE id = 1')
          .single
          .number('external_access_enabled') ==
      1;

  /// Looks up a previously applied CLI batch receipt by `operation_id`.
  Fields? findCliReceipt(String operationId) => _rows(
    'SELECT operation_id, request_hash, result_json, applied_at FROM cli_receipts WHERE operation_id = ?',
    [operationId],
  ).firstOrNull;

  /// Records a committed CLI batch receipt (call inside the active write transaction).
  void saveCliReceipt(
    String operationId,
    String requestHash,
    String resultJson,
    String appliedAt,
  ) {
    _db.execute(
      'INSERT INTO cli_receipts (operation_id, request_hash, result_json, applied_at) '
      'VALUES (?, ?, ?, ?)',
      [operationId, requestHash, resultJson, appliedAt],
    );
  }

  /// Runs [action] inside a `BEGIN IMMEDIATE` transaction.
  /// If [rollback] is true, always rolls back (used for batch dry-run preview).
  T runInTransaction<T>(T Function() action, {bool rollback = false}) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      _db.execute(rollback ? 'ROLLBACK' : 'COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Returns a row's current revision from an allowlisted table.
  int? recordRevision(String table, int id) {
    if (!const {'paths', 'goals', 'milestones', 'tasks'}.contains(table)) {
      return null;
    }
    final filter = table == 'tasks' ? ' AND deleted_at IS NULL' : '';
    final row = _rows(
      'SELECT revision FROM $table WHERE id = ?$filter',
      [id],
    ).firstOrNull;
    return row?.optionalNumber('revision');
  }

  /// Applies one command inside an already-open transaction and returns `{id, revision}`.
  Fields applyCommandUnlocked(String command, Fields fields, DateTime now) {
    switch (command) {
      case 'saveProfile':
        final name = fields.text('name').trim();
        final birth = _date(fields, 'birth_day');
        if (name.length > 80) {
          throw const WorkspaceError('Use a name of 80 characters or fewer.');
        }
        if (birth != null && birth.compareTo(localDay(now)) > 0) {
          throw const WorkspaceError(
            'Date of birth must be today or earlier.',
          );
        }
        _db.execute(
          'UPDATE profile SET name = ?, birth_day = ? WHERE id = 1',
          [name, birth],
        );
        return {'id': 1};
      case 'saveSettings':
        _saveSettings(fields);
        return {'id': 1};
      case 'savePath':
        final id = _save('paths', fields, {
          'title': _title(fields),
          'description': fields.text('description').trim(),
        });
        return {'id': id, 'revision': recordRevision('paths', id)};
      case 'saveGoal':
        final id = _saveGoal(fields, now);
        return {'id': id, 'revision': recordRevision('goals', id)};
      case 'saveMilestone':
        final path = _path(fields.optionalNumber('path_id'));
        final goal = _samePath(
          'goals',
          fields.optionalNumber('goal_id'),
          path,
        );
        final id = _save('milestones', fields, {
          'title': _title(fields),
          'path_id': path,
          'goal_id': goal?['id'],
        });
        return {'id': id, 'revision': recordRevision('milestones', id)};
      case 'saveTask':
        final id = _saveTask(fields);
        return {'id': id, 'revision': recordRevision('tasks', id)};
      case 'addSubtask':
        final task = _editable('tasks', fields);
        final taskId = task.number('id');
        _db.execute('INSERT INTO subtasks (task_id, title) VALUES (?, ?)', [
          taskId,
          _title(fields),
        ]);
        final subtaskId = _db.lastInsertRowId;
        _db.execute('UPDATE tasks SET revision = revision + 1 WHERE id = ?', [
          taskId,
        ]);
        return {
          'id': subtaskId,
          'task_id': taskId,
          'task_revision': recordRevision('tasks', taskId),
        };
      case 'completeSubtask':
        final task = _editable('tasks', {
          'id': fields['task_id'],
          'revision': fields['task_revision'],
        });
        final taskId = task.number('id');
        final subtaskId = fields.number('id');
        final exists = _rows(
          'SELECT id FROM subtasks WHERE id = ? AND task_id = ?',
          [subtaskId, taskId],
        );
        if (exists.isEmpty) {
          throw const WorkspaceError('This subtask is no longer available.');
        }
        _db.execute(
          'UPDATE subtasks SET completed = 1 WHERE id = ? AND task_id = ? AND completed = 0',
          [subtaskId, taskId],
        );
        if (_db.updatedRows > 0) {
          _db.execute(
            'UPDATE tasks SET revision = revision + 1 WHERE id = ?',
            [taskId],
          );
        }
        return {
          'id': subtaskId,
          'task_id': taskId,
          'task_revision': recordRevision('tasks', taskId),
        };
      case 'completeTask':
        _complete('tasks', 'task', fields, now);
        final taskId = fields.number('id');
        return {'id': taskId, 'revision': recordRevision('tasks', taskId)};
      case 'completeGoal':
        _complete('goals', 'goal', fields, now);
        final goalId = fields.number('id');
        return {'id': goalId, 'revision': recordRevision('goals', goalId)};
      case 'completeMilestone':
        _complete('milestones', 'milestone', fields, now);
        final milestoneId = fields.number('id');
        return {
          'id': milestoneId,
          'revision': recordRevision('milestones', milestoneId),
        };
      case 'deleteTask':
        final task = _editable('tasks', fields);
        final taskId = task.number('id');
        _db.execute(
          'UPDATE tasks SET deleted_at = ?, revision = revision + 1 WHERE id = ?',
          [now.toUtc().toIso8601String(), taskId],
        );
        return {'id': taskId};
      case 'startFocus':
        _startFocus(fields, now);
        return {'id': _db.lastInsertRowId};
      case 'checkpointFocus':
        _checkpointFocus(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'completeFocusPhase':
        _completeFocusPhase(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'completeBreakPhase':
        _completeBreakPhase(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'cancelFocus':
        _cancelFocus(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'cancelBreak':
        _cancelBreak(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'interruptActiveFocus':
        _interruptActiveFocus(fields, now);
        return {'id': fields.optionalNumber('id')};
      case 'saveJournalEntry':
        _saveJournalEntry(fields, now);
        return {'id': fields['id'] ?? _db.lastInsertRowId};
      case 'recordReminderDelivery':
        _recordReminderDelivery(fields, now);
        return {'id': fields.optionalNumber('item_id')};
      default:
        throw WorkspaceError('Unsupported workspace command $command.');
    }
  }

  void apply(String command, Fields fields, DateTime now) {
    runInTransaction(() => applyCommandUnlocked(command, fields, now));
  }

  void _saveSettings(Fields fields) {
    final current = _rows('SELECT * FROM settings WHERE id = 1').single;
    final focusMinutes =
        fields.optionalNumber('focus_minutes') ??
        current.number('focus_minutes');
    final breakMinutes =
        fields.optionalNumber('break_minutes') ??
        current.number('break_minutes');
    final closeToTray = fields.containsKey('close_to_tray')
        ? (fields['close_to_tray'] == true || fields['close_to_tray'] == 1
              ? 1
              : 0)
        : current.number('close_to_tray');
    final remindersEnabled = fields.containsKey('reminders_enabled')
        ? (fields['reminders_enabled'] == true ||
                  fields['reminders_enabled'] == 1
              ? 1
              : 0)
        : current.number('reminders_enabled');
    final launchMode = fields.containsKey('launch_mode')
        ? fields.text('launch_mode')
        : current.text('launch_mode');
    final externalAccessEnabled = fields.containsKey('external_access_enabled')
        ? (fields['external_access_enabled'] == true ||
                  fields['external_access_enabled'] == 1
              ? 1
              : 0)
        : current.number('external_access_enabled');
    if (focusMinutes < 1 || focusMinutes > 240) {
      throw const WorkspaceError('Focus length must be 1 to 240 minutes.');
    }
    if (breakMinutes < 1 || breakMinutes > 120) {
      throw const WorkspaceError('Break length must be 1 to 120 minutes.');
    }
    if (!const ['fullscreen', 'maximized'].contains(launchMode)) {
      throw const WorkspaceError('Choose either true full screen or maximized window.');
    }
    _db.execute(
      'UPDATE settings SET focus_minutes = ?, break_minutes = ?, '
      'close_to_tray = ?, reminders_enabled = ?, launch_mode = ?, '
      'external_access_enabled = ? WHERE id = 1',
      [
        focusMinutes,
        breakMinutes,
        closeToTray,
        remindersEnabled,
        launchMode,
        externalAccessEnabled,
      ],
    );
  }

  void _startFocus(Fields fields, DateTime now) {
    final existing = _rows(
      "SELECT id FROM focus_cycles WHERE status IN ('focus', 'break') LIMIT 1",
    );
    if (existing.isNotEmpty) {
      throw const WorkspaceError('A focus session is already active.');
    }
    final settings = _rows('SELECT * FROM settings WHERE id = 1').single;
    final focusMinutes =
        fields.optionalNumber('focus_minutes') ??
        settings.number('focus_minutes');
    final breakMinutes =
        fields.optionalNumber('break_minutes') ??
        settings.number('break_minutes');
    if (focusMinutes < 1 || focusMinutes > 240) {
      throw const WorkspaceError('Focus length must be 1 to 240 minutes.');
    }
    if (breakMinutes < 1 || breakMinutes > 120) {
      throw const WorkspaceError('Break length must be 1 to 120 minutes.');
    }
    final taskId = fields.optionalNumber('task_id');
    final goalId = fields.optionalNumber('goal_id');
    final task = taskId == null ? null : _existing('tasks', taskId);
    final goal = goalId == null ? null : _existing('goals', goalId);
    final pathId =
        fields.optionalNumber('path_id') ??
        task?.optionalNumber('path_id') ??
        goal?.optionalNumber('path_id');
    if (pathId != null) _existing('paths', pathId);
    if ((task != null && task['path_id'] != pathId && pathId != null) ||
        (goal != null && goal['path_id'] != pathId)) {
      throw const WorkspaceError('Choose links from the same learning path.');
    }
    final rawLabel = fields.text('label').trim();
    if (rawLabel.length > 240) {
      throw const WorkspaceError('Use a session label of 240 characters or fewer.');
    }
    final label = rawLabel.isNotEmpty
        ? rawLabel
        : task?.text('title') ?? goal?.text('title') ?? '';
    final utc = now.toUtc().toIso8601String();
    _db.execute(
      'INSERT INTO focus_cycles ('
      'path_id, goal_id, task_id, label, planned_focus_minutes, planned_break_minutes, '
      'status, focus_outcome, break_outcome, measured_focus_seconds, measured_break_seconds, '
      'focus_remaining_seconds, break_remaining_seconds, started_at, last_checkpoint_at'
      ") VALUES (?, ?, ?, ?, ?, ?, 'focus', 'active', 'pending', 0, 0, ?, ?, ?, ?)",
      [
        pathId,
        goalId ?? task?.optionalNumber('goal_id'),
        taskId,
        label,
        focusMinutes,
        breakMinutes,
        focusMinutes * 60,
        breakMinutes * 60,
        utc,
        utc,
      ],
    );
  }

  void _addFocusDailySeconds(int cycleId, String day, int deltaSeconds) {
    if (deltaSeconds <= 0) return;
    calendarDay(day);
    _db.execute(
      'INSERT INTO focus_daily_seconds (cycle_id, local_day, seconds) VALUES (?, ?, ?) '
      'ON CONFLICT(cycle_id, local_day) DO UPDATE SET seconds = seconds + excluded.seconds',
      [cycleId, day, deltaSeconds],
    );
  }

  void _checkpointFocus(Fields fields, DateTime now) {
    final id = fields.number('id');
    final rows = _rows(
      "SELECT * FROM focus_cycles WHERE id = ? AND status IN ('focus', 'break')",
      [id],
    );
    if (rows.isEmpty) return;
    final cycle = rows.single;
    final utc = now.toUtc().toIso8601String();
    final day = fields.text('local_day').isEmpty
        ? localDay(now)
        : fields.text('local_day');
    if (cycle.text('status') == 'focus') {
      final plannedSeconds = cycle.number('planned_focus_minutes') * 60;
      final measured = cycle.number('measured_focus_seconds');
      final rawDelta = fields.optionalNumber('focus_delta_seconds') ?? 0;
      final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
      final remaining =
          fields.optionalNumber('focus_remaining_seconds') ??
          (plannedSeconds - measured - delta).clamp(0, plannedSeconds);
      _db.execute(
        'UPDATE focus_cycles SET measured_focus_seconds = ?, focus_remaining_seconds = ?, '
        "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'focus'",
        [measured + delta, remaining.clamp(0, plannedSeconds), utc, id],
      );
      _addFocusDailySeconds(id, day, delta);
    } else {
      final plannedSeconds = cycle.number('planned_break_minutes') * 60;
      final measured = cycle.number('measured_break_seconds');
      final rawDelta = fields.optionalNumber('break_delta_seconds') ?? 0;
      final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
      final remaining =
          fields.optionalNumber('break_remaining_seconds') ??
          (plannedSeconds - measured - delta).clamp(0, plannedSeconds);
      _db.execute(
        'UPDATE focus_cycles SET measured_break_seconds = ?, break_remaining_seconds = ?, '
        "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'break'",
        [measured + delta, remaining.clamp(0, plannedSeconds), utc, id],
      );
    }
  }

  void _completeFocusPhase(Fields fields, DateTime now) {
    final id = fields.number('id');
    final rows = _rows(
      "SELECT * FROM focus_cycles WHERE id = ? AND status = 'focus'",
      [id],
    );
    if (rows.isEmpty) return; // Idempotent.
    final cycle = rows.single;
    final plannedSeconds = cycle.number('planned_focus_minutes') * 60;
    final breakSeconds = cycle.number('planned_break_minutes') * 60;
    final measured = cycle.number('measured_focus_seconds');
    final remainingForFull = (plannedSeconds - measured).clamp(0, plannedSeconds);
    final rawDelta = fields.optionalNumber('focus_delta_seconds') ?? remainingForFull;
    final delta = rawDelta.clamp(0, remainingForFull);
    final totalSeconds = measured + delta;
    final day = fields.text('local_day').isEmpty
        ? localDay(now)
        : fields.text('local_day');
    calendarDay(day);
    final utc = now.toUtc().toIso8601String();
    _db.execute(
      "UPDATE focus_cycles SET status = 'break', focus_outcome = 'completed', "
      "break_outcome = 'active', measured_focus_seconds = ?, focus_remaining_seconds = 0, "
      'break_remaining_seconds = ?, focus_completed_at = ?, focus_local_day = ?, '
      "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'focus'",
      [totalSeconds, breakSeconds, utc, day, utc, id],
    );
    if (_db.updatedRows == 0) return;
    _addFocusDailySeconds(id, day, delta);
    final label = cycle.text('label').isNotEmpty
        ? cycle.text('label')
        : '${cycle.number('planned_focus_minutes')}-minute focus session';
    _db.execute(
      'INSERT INTO activity (kind, item_id, occurrence, path_id, title, local_day, happened_at) '
      "VALUES ('focus', ?, '', ?, ?, ?, ?) ON CONFLICT(kind, item_id, occurrence) DO NOTHING",
      [id, cycle['path_id'], label, day, utc],
    );
  }

  void _completeBreakPhase(Fields fields, DateTime now) {
    final id = fields.number('id');
    final rows = _rows(
      "SELECT * FROM focus_cycles WHERE id = ? AND status = 'break'",
      [id],
    );
    if (rows.isEmpty) return; // Idempotent.
    final cycle = rows.single;
    final plannedSeconds = cycle.number('planned_break_minutes') * 60;
    final measured = cycle.number('measured_break_seconds');
    final remainingForFull = (plannedSeconds - measured).clamp(0, plannedSeconds);
    final rawDelta = fields.optionalNumber('break_delta_seconds') ?? remainingForFull;
    final delta = rawDelta.clamp(0, remainingForFull);
    final utc = now.toUtc().toIso8601String();
    _db.execute(
      "UPDATE focus_cycles SET status = 'completed', break_outcome = 'completed', "
      'measured_break_seconds = ?, break_remaining_seconds = 0, ended_at = ?, '
      "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'break'",
      [measured + delta, utc, utc, id],
    );
  }

  void _cancelFocus(Fields fields, DateTime now) {
    final id = fields.number('id');
    final rows = _rows(
      "SELECT * FROM focus_cycles WHERE id = ? AND status = 'focus'",
      [id],
    );
    if (rows.isEmpty) return;
    final cycle = rows.single;
    final plannedSeconds = cycle.number('planned_focus_minutes') * 60;
    final measured = cycle.number('measured_focus_seconds');
    final rawDelta = fields.optionalNumber('focus_delta_seconds') ?? 0;
    final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
    final day = fields.text('local_day').isEmpty
        ? localDay(now)
        : fields.text('local_day');
    final utc = now.toUtc().toIso8601String();
    _db.execute(
      "UPDATE focus_cycles SET status = 'canceled', focus_outcome = 'canceled', "
      "break_outcome = 'skipped', measured_focus_seconds = ?, ended_at = ?, "
      "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'focus'",
      [measured + delta, utc, utc, id],
    );
    if (_db.updatedRows > 0) _addFocusDailySeconds(id, day, delta);
  }

  void _cancelBreak(Fields fields, DateTime now) {
    final id = fields.number('id');
    final rows = _rows(
      "SELECT * FROM focus_cycles WHERE id = ? AND status = 'break'",
      [id],
    );
    if (rows.isEmpty) return;
    final cycle = rows.single;
    final plannedSeconds = cycle.number('planned_break_minutes') * 60;
    final measured = cycle.number('measured_break_seconds');
    final rawDelta = fields.optionalNumber('break_delta_seconds') ?? 0;
    final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
    final utc = now.toUtc().toIso8601String();
    _db.execute(
      "UPDATE focus_cycles SET status = 'completed', break_outcome = 'canceled', "
      'measured_break_seconds = ?, ended_at = ?, last_checkpoint_at = ?, '
      "revision = revision + 1 WHERE id = ? AND status = 'break'",
      [measured + delta, utc, utc, id],
    );
  }

  void _interruptActiveFocus(Fields fields, DateTime now) {
    final id = fields.optionalNumber('id');
    final rows = id == null
        ? _rows("SELECT * FROM focus_cycles WHERE status IN ('focus', 'break') ORDER BY id")
        : _rows(
            "SELECT * FROM focus_cycles WHERE id = ? AND status IN ('focus', 'break')",
            [id],
          );
    if (rows.isEmpty) return; // Idempotent.
    final day = fields.text('local_day').isEmpty
        ? localDay(now)
        : fields.text('local_day');
    final utc = now.toUtc().toIso8601String();
    for (final cycle in rows) {
      final cycleId = cycle.number('id');
      if (cycle.text('status') == 'focus') {
        final plannedSeconds = cycle.number('planned_focus_minutes') * 60;
        final measured = cycle.number('measured_focus_seconds');
        final rawDelta = fields.optionalNumber('focus_delta_seconds') ?? 0;
        final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
        _db.execute(
          "UPDATE focus_cycles SET status = 'interrupted', focus_outcome = 'interrupted', "
          "break_outcome = 'skipped', measured_focus_seconds = ?, ended_at = ?, "
          "last_checkpoint_at = ?, revision = revision + 1 WHERE id = ? AND status = 'focus'",
          [measured + delta, utc, utc, cycleId],
        );
        if (_db.updatedRows > 0) _addFocusDailySeconds(cycleId, day, delta);
      } else {
        final plannedSeconds = cycle.number('planned_break_minutes') * 60;
        final measured = cycle.number('measured_break_seconds');
        final rawDelta = fields.optionalNumber('break_delta_seconds') ?? 0;
        final delta = rawDelta.clamp(0, (plannedSeconds - measured).clamp(0, plannedSeconds));
        _db.execute(
          "UPDATE focus_cycles SET status = 'completed', break_outcome = 'interrupted', "
          'measured_break_seconds = ?, ended_at = ?, last_checkpoint_at = ?, '
          "revision = revision + 1 WHERE id = ? AND status = 'break'",
          [measured + delta, utc, utc, cycleId],
        );
      }
    }
  }

  void _saveJournalEntry(Fields fields, DateTime now) {
    final day = _date(fields, 'entry_day') ?? localDay(now);
    final title = fields.text('title').trim();
    final body = fields.text('body');
    if (title.length > 240) {
      throw const WorkspaceError('Enter a title of 240 characters or fewer.');
    }
    if (title.isEmpty && body.trim().isEmpty) {
      throw const WorkspaceError('Write a title or journal note before saving.');
    }
    if (body.length > 100000) {
      throw const WorkspaceError('Journal entry is too large (100,000 character limit).');
    }
    final utc = now.toUtc().toIso8601String();
    if (fields['id'] == null) {
      _db.execute(
        'INSERT INTO journal_entries (entry_day, title, body, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [day, title, body, utc, utc],
      );
      return;
    }
    final current = _editable('journal_entries', fields);
    _db.execute(
      'UPDATE journal_entries SET entry_day = ?, title = ?, body = ?, '
      'updated_at = ?, revision = revision + 1 WHERE id = ?',
      [day, title, body, utc, current.number('id')],
    );
  }

  void _recordReminderDelivery(Fields fields, DateTime now) {
    final kind = fields.text('item_kind');
    final itemId = fields.number('item_id');
    final occurrence = fields.text('occurrence');
    final scheduledFor = fields.text('scheduled_for');
    if (kind.isEmpty || scheduledFor.isEmpty) {
      throw const WorkspaceError('Reminder details are incomplete.');
    }
    _db.execute(
      'INSERT OR IGNORE INTO reminder_deliveries '
      '(item_kind, item_id, occurrence, scheduled_for, delivered_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [kind, itemId, occurrence, scheduledFor, now.toUtc().toIso8601String()],
    );
  }

  int _saveGoal(Fields fields, DateTime now) {
    final path = _path(fields.optionalNumber('path_id'));
    final kind = fields.text('kind');
    if (!const ['long', 'short', 'recurring'].contains(kind)) {
      throw const WorkspaceError('Choose a goal type.');
    }
    final existing = fields['id'] == null ? null : _editable('goals', fields);
    if (existing != null &&
        (existing.number('path_id') != path || existing.text('kind') != kind)) {
      throw const WorkspaceError('A goal keeps its original path and type.');
    }
    final parent = _samePath('goals', fields.optionalNumber('parent_id'), path);
    if (parent != null && (kind != 'short' || parent.text('kind') != 'long')) {
      throw const WorkspaceError(
        'A short-term goal can link to a long-term goal in its path.',
      );
    }
    final interval = fields.optionalNumber('interval_days');
    final minutes = fields.optionalNumber('target_minutes');
    final reminder = _time(fields.text('reminder_time'));
    final progress = fields.optionalNumber('progress') ?? 0;
    if (kind == 'recurring' &&
        (interval == null || interval < 1 || interval > 3660)) {
      throw const WorkspaceError(
        'Choose a recurrence interval between 1 and 3660 days.',
      );
    }
    if (minutes != null && (minutes < 1 || minutes > 1440)) {
      throw const WorkspaceError(
        'Choose a target duration between 1 and 1440 minutes.',
      );
    }
    if (progress < 0 || progress > 100) {
      throw const WorkspaceError('Enter progress from 0 to 100.');
    }

    var activeInterval = interval;
    String? anchor;
    int? nextInterval;
    String? nextAnchor;
    if (kind == 'recurring') {
      final today = localDay(now);
      anchor = _date(fields, 'anchor_day') ?? today;
      if (existing != null) {
        final (activeAnchor, currentInterval) = _recurrence(existing, today);
        final scheduledAnchor = existing.text('next_anchor_day');
        final scheduled = scheduledAnchor.compareTo(today) > 0;
        final current = currentOccurrence(
          anchor: activeAnchor,
          days: currentInterval,
          today: today,
        );
        if (current != null &&
            (interval != currentInterval || anchor != activeAnchor)) {
          final nextStart = localDay(
            calendarDay(current).add(Duration(days: currentInterval)),
          );
          nextAnchor = anchor.compareTo(nextStart) > 0 ? anchor : nextStart;
          if (scheduled &&
              interval == existing['next_interval_days'] &&
              anchor == scheduledAnchor) {
            nextAnchor = scheduledAnchor;
          }
          nextInterval = interval;
          anchor = activeAnchor;
          activeInterval = currentInterval;
        }
      }
    }
    return _save('goals', fields, {
      'path_id': path,
      'kind': kind,
      'title': _title(fields),
      'parent_id': parent?['id'],
      'due_day': kind == 'recurring' ? null : _date(fields, 'due_day'),
      'progress': kind == 'long' ? progress : 0,
      'interval_days': kind == 'recurring' ? activeInterval : null,
      'anchor_day': anchor,
      'next_interval_days': nextInterval,
      'next_anchor_day': nextAnchor,
      'target_minutes': kind == 'recurring' ? minutes : null,
      'reminder_time': kind == 'recurring' ? reminder : null,
    });
  }

  int _saveTask(Fields fields) {
    final goalId = fields.optionalNumber('goal_id');
    final milestoneId = fields.optionalNumber('milestone_id');
    final goal = goalId == null ? null : _existing('goals', goalId);
    final milestone = milestoneId == null
        ? null
        : _existing('milestones', milestoneId);
    final path =
        fields.optionalNumber('path_id') ??
        goal?.optionalNumber('path_id') ??
        milestone?.optionalNumber('path_id');
    if (path != null) _existing('paths', path);
    if ((goal != null && goal['path_id'] != path) ||
        (milestone != null && milestone['path_id'] != path) ||
        (goal != null && milestone != null && milestone['goal_id'] != goalId)) {
      throw const WorkspaceError('Choose links from the same path and goal.');
    }
    return _save('tasks', fields, {
      'title': _title(fields),
      'path_id': path,
      'goal_id': goalId ?? milestone?.optionalNumber('goal_id'),
      'milestone_id': milestoneId,
      'due_at': _localDateTime(fields.text('due_at')),
      'reminder_at': _localDateTime(fields.text('reminder_at')),
    });
  }

  void _complete(String table, String kind, Fields fields, DateTime now) {
    final item = _editable(table, fields);
    final today = localDay(now);
    final id = item.number('id');
    if (kind == 'goal' && item.text('kind') == 'recurring') {
      final (anchor, interval) = _recurrence(item, today);
      final occurrence = currentOccurrence(
        anchor: anchor,
        days: interval,
        today: today,
      );
      if (occurrence == null || occurrence != fields.text('occurrence')) {
        throw const WorkspaceError(
          'This occurrence has changed. Reload and try again.',
        );
      }
      _record('recurring', item, occurrence, now);
      return;
    }
    if (item['completed_day'] != null) return;
    _db.execute(
      'UPDATE $table SET completed_day = ?, revision = revision + 1 WHERE id = ?',
      [today, id],
    );
    _record(kind, item, '', now);
  }

  (String, int) _recurrence(Fields goal, String today) {
    final next = goal.text('next_anchor_day');
    if (next.isNotEmpty && next.compareTo(today) <= 0) {
      return (next, goal.number('next_interval_days'));
    }
    return (goal.text('anchor_day'), goal.number('interval_days'));
  }

  void _record(String kind, Fields item, String occurrence, DateTime now) {
    _db.execute(
      'INSERT INTO activity (kind, item_id, occurrence, path_id, title, local_day, happened_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT(kind, item_id, occurrence) DO NOTHING',
      [
        kind,
        item['id'],
        occurrence,
        item['path_id'],
        item['title'],
        localDay(now),
        now.toUtc().toIso8601String(),
      ],
    );
  }

  int _save(String table, Fields fields, Fields values) {
    if (fields['id'] == null) {
      final columns = values.keys.join(', ');
      final parameters = List.filled(values.length, '?').join(', ');
      _db.execute(
        'INSERT INTO $table ($columns) VALUES ($parameters)',
        values.values.toList(),
      );
      return _db.lastInsertRowId;
    }
    final current = _editable(table, fields);
    final id = current.number('id');
    final columns = values.keys.map((key) => '$key = ?').join(', ');
    _db.execute(
      'UPDATE $table SET $columns, revision = revision + 1 WHERE id = ?',
      [...values.values, id],
    );
    return id;
  }

  Fields _editable(String table, Fields fields) {
    final row = _existing(table, fields.number('id'));
    if (row['revision'] != fields['revision']) {
      throw const WorkspaceError(
        'This record changed. Reload it before saving.',
      );
    }
    return row;
  }

  Fields _existing(String table, int id) {
    final filter = table == 'tasks' ? ' AND deleted_at IS NULL' : '';
    final rows = _rows('SELECT * FROM $table WHERE id = ?$filter', [id]);
    if (rows.isEmpty) {
      throw const WorkspaceError('This record is no longer available.');
    }
    return rows.single;
  }

  int _path(int? id) {
    if (id == null) throw const WorkspaceError('Choose a learning path.');
    return _existing('paths', id).number('id');
  }

  Fields? _samePath(String table, int? id, int path) {
    if (id == null) return null;
    final row = _existing(table, id);
    if (row['path_id'] != path) {
      throw const WorkspaceError('Choose a record in this learning path.');
    }
    return row;
  }

  String _title(Fields fields) {
    final value = fields.text('title').trim();
    if (value.isEmpty || value.length > 240) {
      throw const WorkspaceError('Enter a title from 1 to 240 characters.');
    }
    return value;
  }

  String? _date(Fields fields, String name) {
    final value = fields.text(name).trim();
    if (value.isEmpty) return null;
    calendarDay(value);
    return value;
  }

  String? _time(String raw) {
    final time = raw.trim();
    if (time.isEmpty) return null;
    if (!RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(time)) {
      throw const WorkspaceError('Enter a time in HH:MM format.');
    }
    return time;
  }

  String? _localDateTime(String raw) {
    final parts = raw.trim().split(RegExp(r'[T ]'));
    if (parts.singleOrNull == '') return null;
    if (parts.length != 2 || _time(parts[1]) == null) {
      throw const WorkspaceError(
        'Enter a date and time in YYYY-MM-DD HH:MM format.',
      );
    }
    calendarDay(parts[0]);
    return '${parts[0]}T${parts[1]}';
  }

  List<Fields> _rows(String sql, [List<Object?> arguments = const []]) =>
      _db.select(sql, arguments).map(Fields.of).toList();

  void close() {
    try {
      _db.close();
    } finally {
      _guard.closeSync();
    }
  }
}
