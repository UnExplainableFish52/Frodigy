import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frodigy/data/backup.dart';
import 'package:frodigy/data/workspace.dart';
import 'package:frodigy/data/workspace_worker.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory dir;
  late String dbPath;
  late String backupsDir;

  setUp(() {
    final root = Directory('.dart_tool/workspace-tests')
      ..createSync(recursive: true);
    dir = root.createTempSync('backup-');
    dbPath = File.fromUri(dir.uri.resolve('frodigy.sqlite')).path;
    backupsDir = File.fromUri(dir.uri.resolve('backups')).path;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('Backup creates verified snapshot and exports cleanly', () {
    final now = DateTime(2026, 12, 22, 12);
    final store = Workspace.open(dbPath);
    try {
      store.apply('saveTask', {'title': 'Backup test task'}, now);
    } finally {
      store.close();
    }

    final meta = BackupService.createBackup(
      dbPath,
      backupsDir: backupsDir,
      now: now,
    );
    expect(File(meta.path).existsSync(), true);
    expect(meta.schemaVersion, Workspace.schemaVersion);
    expect(meta.workspaceGeneration, isNotEmpty);

    final exportDest = File.fromUri(dir.uri.resolve('exported/copy.sqlite')).path;
    BackupService.exportBackup(meta.path, exportDest);
    final validated = BackupService.validateBackupFile(exportDest);
    expect(validated.schemaVersion, Workspace.schemaVersion);

    final list = BackupService.listBackups(dbPath, backupsDir: backupsDir);
    expect(list.single.path, meta.path);
  });

  test('Rejects incompatible newer-schema and corrupt backup files safely', () {
    final now = DateTime(2026, 12, 22, 12);
    final store = Workspace.open(dbPath);
    try {
      store.apply('saveTask', {'title': 'Keep me safe'}, now);
    } finally {
      store.close();
    }

    // Newer schema backup.
    final newerPath = File.fromUri(dir.uri.resolve('newer.sqlite')).path;
    final newerDb = sqlite3.open(newerPath);
    newerDb.execute('PRAGMA application_id = ${Workspace.applicationId}');
    newerDb.userVersion = Workspace.schemaVersion + 10;
    newerDb.close();
    expect(
      () => BackupService.validateBackupFile(newerPath),
      throwsA(isA<WorkspaceError>()),
    );

    // Corrupt non-SQLite file.
    final corruptPath = File.fromUri(dir.uri.resolve('corrupt.sqlite')).path;
    File(corruptPath).writeAsStringSync('not a valid sqlite database file');
    expect(
      () => BackupService.validateBackupFile(corruptPath),
      throwsA(isA<WorkspaceError>()),
    );

    final verify = Workspace.open(dbPath);
    try {
      expect((verify.snapshot(now)['tasks'] as List).single['title'], 'Keep me safe');
    } finally {
      verify.close();
    }
  });

  test('Restore enforces exclusive lock, rotates generation, and disables external access', () async {
    final now = DateTime(2026, 12, 22, 12);
    final store = Workspace.open(dbPath);
    late String originalGen;
    try {
      store.apply('saveSettings', {'external_access_enabled': 1}, now);
      store.apply('saveTask', {'title': 'Before backup'}, now);
      originalGen = store.workspaceGeneration();
    } finally {
      store.close();
    }

    final backup = BackupService.createBackup(
      dbPath,
      backupsDir: backupsDir,
      now: now,
    );

    // Add another task after the backup.
    final store2 = Workspace.open(dbPath);
    try {
      store2.apply('saveTask', {'title': 'After backup'}, now);
    } finally {
      store2.close();
    }

    // Simulate an open CLI connection holding a shared lock.
    final openCli = Workspace.openForCli(dbPath);
    try {
      await expectLater(
        BackupService.restoreBackup(
          workspacePath: dbPath,
          backupPath: backup.path,
          backupsDir: backupsDir,
          now: now,
          lockTimeout: const Duration(milliseconds: 250),
        ),
        throwsA(isA<WorkspaceError>()),
      );
    } finally {
      openCli.close();
    }

    // Now restore succeeds cleanly.
    final result = await BackupService.restoreBackup(
      workspacePath: dbPath,
      backupPath: backup.path,
      backupsDir: backupsDir,
      now: now.add(const Duration(seconds: 5)),
    );
    expect(result.newGeneration, isNot(originalGen));
    expect(File(result.preRestoreBackupPath).existsSync(), true);

    final restored = Workspace.open(dbPath);
    try {
      expect(restored.externalAccessEnabled(), false);
      expect(restored.workspaceGeneration(), result.newGeneration);
      final titles = (restored.snapshot(now)['tasks'] as List<Fields>)
          .map((t) => t.text('title'))
          .toList();
      expect(titles, ['Before backup']);
    } finally {
      restored.close();
    }

    // Pre-restore snapshot preserved the post-backup task!
    final preRestore = Workspace.open(result.preRestoreBackupPath);
    try {
      expect((preRestore.snapshot(now)['tasks'] as List), hasLength(2));
    } finally {
      preRestore.close();
    }
  });

  test('Pending-restore marker recovery recovers safely from pre-restore snapshot', () {
    final now = DateTime(2026, 12, 22, 12);
    final store = Workspace.open(dbPath);
    try {
      store.apply('saveTask', {'title': 'Safe snapshot task'}, now);
    } finally {
      store.close();
    }
    final safety = BackupService.createBackup(
      dbPath,
      backupsDir: backupsDir,
      now: now,
      prefix: 'pre-restore',
    );

    // Simulate crash leaving live DB missing/corrupt and marker present.
    File(dbPath).writeAsStringSync('corrupted mid-replace');
    File(BackupService.markerPath(dbPath)).writeAsStringSync(
      jsonEncode({
        'stage': 'replacing',
        'pre_restore_backup': safety.path,
        'staged_restore': '',
        'started_at': now.toUtc().toIso8601String(),
      }),
    );

    final notice = BackupService.resolvePendingRestore(dbPath);
    expect(notice, isNotNull);
    expect(File(BackupService.markerPath(dbPath)).existsSync(), false);

    final recovered = Workspace.open(dbPath);
    try {
      expect(
        (recovered.snapshot(now)['tasks'] as List<Fields>).single['title'],
        'Safe snapshot task',
      );
    } finally {
      recovered.close();
    }
  });

  test('Migrating an existing v1 database creates a verified pre-migration backup', () {
    final raw = sqlite3.open(dbPath);
    raw.execute('''
      CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id = 1), name TEXT NOT NULL DEFAULT '', birth_day TEXT) STRICT;
      INSERT INTO profile (id, name) VALUES (1, 'Loki');
      CREATE TABLE paths (id INTEGER PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', revision INTEGER NOT NULL DEFAULT 1) STRICT;
      INSERT INTO paths (title) VALUES ('Default');
      CREATE TABLE goals (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), kind TEXT NOT NULL CHECK (kind IN ('long', 'short', 'recurring')), title TEXT NOT NULL, parent_id INTEGER REFERENCES goals(id), due_day TEXT, progress INTEGER NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100), interval_days INTEGER CHECK (interval_days > 0), anchor_day TEXT, next_interval_days INTEGER CHECK (next_interval_days > 0), next_anchor_day TEXT, target_minutes INTEGER CHECK (target_minutes > 0), reminder_time TEXT, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1, CHECK ((kind = 'recurring') = (interval_days IS NOT NULL AND anchor_day IS NOT NULL)), CHECK ((next_interval_days IS NULL) = (next_anchor_day IS NULL))) STRICT;
      CREATE TABLE milestones (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), title TEXT NOT NULL, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT NOT NULL, path_id INTEGER REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), milestone_id INTEGER REFERENCES milestones(id), due_at TEXT, reminder_at TEXT, completed_day TEXT, deleted_at TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      CREATE TABLE subtasks (id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES tasks(id), title TEXT NOT NULL, completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1))) STRICT;
      CREATE TABLE activity (id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('task', 'goal', 'milestone', 'recurring')), item_id INTEGER NOT NULL, occurrence TEXT NOT NULL DEFAULT '', path_id INTEGER REFERENCES paths(id), title TEXT NOT NULL, local_day TEXT NOT NULL, happened_at TEXT NOT NULL, UNIQUE (kind, item_id, occurrence)) STRICT;
      PRAGMA application_id = ${Workspace.applicationId};
      PRAGMA user_version = 1;
    ''');
    raw.close();

    final upgraded = Workspace.open(dbPath);
    try {
      expect(upgraded.workspaceGeneration(), isNotEmpty);
      expect(upgraded.externalAccessEnabled(), false);
    } finally {
      upgraded.close();
    }
    final backups = BackupService.listBackups(dbPath, backupsDir: backupsDir);
    expect(backups, hasLength(1));
    expect(backups.single.fileName, startsWith('pre-migration-v1-'));
  });

  test('Live WAL backup captures active worker writes; restore rejects self, handles collisions, and migrates v1', () async {
    final now = DateTime(2026, 12, 22, 12);

    // 1. Live WAL backup while WorkspaceWorker holds the DB open.
    final worker = await WorkspaceWorker.open(dbPath);
    late BackupMetadata liveBackup;
    try {
      await worker.apply('saveTask', {'title': 'Live WAL task'}, now);
      liveBackup = BackupService.createBackup(
        dbPath,
        backupsDir: backupsDir,
        now: now,
      );
      final openedBackup = Workspace.open(liveBackup.path);
      try {
        expect(
          (openedBackup.snapshot(now)['tasks'] as List<Fields>).single['title'],
          'Live WAL task',
        );
      } finally {
        openedBackup.close();
      }
    } finally {
      await worker.close();
    }

    // 2. exportBackup to same path is a safe no-op.
    BackupService.exportBackup(liveBackup.path, liveBackup.path);
    expect(File(liveBackup.path).existsSync(), true);

    // 3. restoreBackup rejects restoring the live DB onto itself.
    await expectLater(
      BackupService.restoreBackup(
        workspacePath: dbPath,
        backupPath: dbPath,
        backupsDir: backupsDir,
        now: now,
      ),
      throwsA(isA<WorkspaceError>()),
    );

    // 4. Same-second double restore does not collide on pre-restore snapshot filename.
    final r1 = await BackupService.restoreBackup(
      workspacePath: dbPath,
      backupPath: liveBackup.path,
      backupsDir: backupsDir,
      now: now,
    );
    final r2 = await BackupService.restoreBackup(
      workspacePath: dbPath,
      backupPath: liveBackup.path,
      backupsDir: backupsDir,
      now: now,
    );
    expect(r1.preRestoreBackupPath, isNot(r2.preRestoreBackupPath));
    expect(File(r1.preRestoreBackupPath).existsSync(), true);
    expect(File(r2.preRestoreBackupPath).existsSync(), true);

    // 5. Restoring a v1 backup migrates cleanly to v4, rotates generation, and disables external access.
    final v1Path = File.fromUri(dir.uri.resolve('legacy-v1.sqlite')).path;
    final raw = sqlite3.open(v1Path);
    raw.execute('''
      CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id = 1), name TEXT NOT NULL DEFAULT '', birth_day TEXT) STRICT;
      INSERT INTO profile (id, name) VALUES (1, 'LegacyUser');
      CREATE TABLE paths (id INTEGER PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', revision INTEGER NOT NULL DEFAULT 1) STRICT;
      INSERT INTO paths (title) VALUES ('Default');
      CREATE TABLE goals (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), kind TEXT NOT NULL CHECK (kind IN ('long', 'short', 'recurring')), title TEXT NOT NULL, parent_id INTEGER REFERENCES goals(id), due_day TEXT, progress INTEGER NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100), interval_days INTEGER CHECK (interval_days > 0), anchor_day TEXT, next_interval_days INTEGER CHECK (next_interval_days > 0), next_anchor_day TEXT, target_minutes INTEGER CHECK (target_minutes > 0), reminder_time TEXT, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1, CHECK ((kind = 'recurring') = (interval_days IS NOT NULL AND anchor_day IS NOT NULL)), CHECK ((next_interval_days IS NULL) = (next_anchor_day IS NULL))) STRICT;
      CREATE TABLE milestones (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), title TEXT NOT NULL, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT NOT NULL, path_id INTEGER REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), milestone_id INTEGER REFERENCES milestones(id), due_at TEXT, reminder_at TEXT, completed_day TEXT, deleted_at TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      INSERT INTO tasks (title) VALUES ('Legacy v1 task');
      CREATE TABLE subtasks (id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES tasks(id), title TEXT NOT NULL, completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1))) STRICT;
      CREATE TABLE activity (id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('task', 'goal', 'milestone', 'recurring')), item_id INTEGER NOT NULL, occurrence TEXT NOT NULL DEFAULT '', path_id INTEGER REFERENCES paths(id), title TEXT NOT NULL, local_day TEXT NOT NULL, happened_at TEXT NOT NULL, UNIQUE (kind, item_id, occurrence)) STRICT;
      PRAGMA application_id = ${Workspace.applicationId};
      PRAGMA user_version = 1;
    ''');
    raw.close();

    final migratedResult = await BackupService.restoreBackup(
      workspacePath: dbPath,
      backupPath: v1Path,
      backupsDir: backupsDir,
      now: now.add(const Duration(seconds: 2)),
    );
    expect(migratedResult.migratedFromVersion, 1);
    final reopened = Workspace.open(dbPath);
    try {
      expect(reopened.externalAccessEnabled(), false);
      expect(reopened.workspaceGeneration(), migratedResult.newGeneration);
      expect(
        (reopened.snapshot(now)['tasks'] as List<Fields>).single['title'],
        'Legacy v1 task',
      );
    } finally {
      reopened.close();
    }
  });
}
