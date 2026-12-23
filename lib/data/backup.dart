import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'external_api.dart';
import 'hash.dart';
import 'workspace.dart';

class BackupMetadata {
  const BackupMetadata({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    required this.createdAt,
    required this.schemaVersion,
    required this.workspaceGeneration,
  });

  final String path;
  final String fileName;
  final int sizeBytes;
  final DateTime createdAt;
  final int schemaVersion;
  final String workspaceGeneration;
}

class RestoreResult {
  const RestoreResult({
    required this.preRestoreBackupPath,
    required this.newGeneration,
    required this.migratedFromVersion,
  });

  final String preRestoreBackupPath;
  final String newGeneration;
  final int migratedFromVersion;
}

/// Manages verified `VACUUM INTO` backups, exports, safe exclusive-lock restore,
/// and crash-safe pending-restore marker recovery.
class BackupService {
  static String markerPath(String workspacePath) =>
      '${File(workspacePath).absolute.path}.pending-restore.json';

  static String lockPath(String workspacePath) =>
      '${File(workspacePath).absolute.path}.lock';

  static String _stamp(DateTime time) => time
      .toUtc()
      .toIso8601String()
      .replaceAll(':', '')
      .replaceAll('.', '-');

  /// Validates that [filePath] is a readable, intact Frodigy SQLite snapshot
  /// compatible with [maxSchemaVersion].
  static BackupMetadata validateBackupFile(
    String filePath, {
    int maxSchemaVersion = Workspace.schemaVersion,
  }) {
    final file = File(filePath).absolute;
    if (!file.existsSync()) {
      throw WorkspaceError('Backup file not found: ${file.path}');
    }
    final stat = file.statSync();
    if (stat.size == 0) {
      throw const WorkspaceError('The selected backup file is empty or corrupt.');
    }
    Database? db;
    try {
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      final appId = db.select('PRAGMA application_id').single.values.single;
      if (appId != Workspace.applicationId) {
        throw const WorkspaceError(
          'This file is not a valid Frodigy backup database.',
        );
      }
      final version = db.userVersion;
      if (version < 1) {
        throw const WorkspaceError(
          'This backup does not contain a recognized Frodigy schema.',
        );
      }
      if (version > maxSchemaVersion) {
        throw WorkspaceError(
          'This backup uses a newer schema (v$version) than this version of Frodigy supports (v$maxSchemaVersion). Update Frodigy before restoring it.',
        );
      }
      final integrity = db
          .select('PRAGMA integrity_check')
          .map((row) => row.values.single)
          .toList();
      if (integrity.length != 1 || integrity.single != 'ok') {
        throw WorkspaceError(
          'Backup integrity check failed: ${integrity.join(', ')}',
        );
      }
      final fkIssues = db.select('PRAGMA foreign_key_check');
      if (fkIssues.isNotEmpty) {
        throw WorkspaceError(
          'Backup failed foreign-key verification (${fkIssues.length} issue(s)).',
        );
      }
      var generation = '';
      if (version >= 4) {
        final rows = db.select(
          'SELECT workspace_generation FROM settings WHERE id = 1',
        );
        if (rows.isNotEmpty) {
          generation = (rows.single['workspace_generation'] as String?) ?? '';
        }
      }
      return BackupMetadata(
        path: file.path,
        fileName: file.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
        sizeBytes: stat.size,
        createdAt: stat.modified,
        schemaVersion: version,
        workspaceGeneration: generation,
      );
    } on WorkspaceError {
      rethrow;
    } on SqliteException catch (error) {
      throw WorkspaceError(
        'This file is corrupt or not a readable SQLite database: ${error.message}',
      );
    } finally {
      db?.close();
    }
  }

  /// Creates a verified standalone snapshot using `VACUUM INTO` via a staging file.
  static BackupMetadata createBackup(
    String workspacePath, {
    String? backupsDir,
    DateTime? now,
    String prefix = 'frodigy-backup',
  }) {
    final source = File(workspacePath).absolute;
    if (!source.existsSync()) {
      throw WorkspaceError('No workspace database found at ${source.path}.');
    }
    final dir = Directory(backupsDir ?? defaultBackupsDir(source.path))
      ..createSync(recursive: true);
    final timestamp = _stamp(now ?? DateTime.now());
    final finalFile = File.fromUri(
      dir.uri.resolve('$prefix-$timestamp.sqlite'),
    );
    final stagingFile = File('${finalFile.path}.staging');
    if (stagingFile.existsSync()) stagingFile.deleteSync();

    final guard = Workspace.acquireFileLock(
      source.path,
      exclusive: false,
      timeout: const Duration(seconds: 2),
    );
    Database? db;
    try {
      db = sqlite3.open(source.path, mode: OpenMode.readOnly);
      final escaped = stagingFile.path.replaceAll("'", "''");
      db.execute("VACUUM INTO '$escaped'");
      db.close();
      db = null;

      validateBackupFile(stagingFile.path);
      if (finalFile.existsSync()) {
        final unique = File.fromUri(
          dir.uri.resolve(
            '$prefix-$timestamp-${generateWorkspaceGeneration().substring(0, 6)}.sqlite',
          ),
        );
        stagingFile.renameSync(unique.path);
        return validateBackupFile(unique.path);
      }
      stagingFile.renameSync(finalFile.path);
      return validateBackupFile(finalFile.path);
    } catch (_) {
      db?.close();
      if (stagingFile.existsSync()) {
        try {
          stagingFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    } finally {
      guard.closeSync();
    }
  }

  /// Exports a verified backup copy atomically to [destinationPath].
  static void exportBackup(String backupPath, String destinationPath) {
    final source = File(backupPath).absolute;
    validateBackupFile(source.path);
    final destination = File(destinationPath).absolute;
    if (destination.path.toLowerCase() == source.path.toLowerCase()) {
      return;
    }
    destination.parent.createSync(recursive: true);
    final staging = File('${destination.path}.staging');
    if (staging.existsSync()) staging.deleteSync();
    try {
      source.copySync(staging.path);
      validateBackupFile(staging.path);
      if (destination.existsSync()) destination.deleteSync();
      staging.renameSync(destination.path);
    } catch (_) {
      if (staging.existsSync()) {
        try {
          staging.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Lists valid backups in [backupsDir] (newest first).
  static List<BackupMetadata> listBackups(
    String workspacePath, {
    String? backupsDir,
  }) {
    final dir = Directory(backupsDir ?? defaultBackupsDir(workspacePath));
    if (!dir.existsSync()) return const [];
    final items = <BackupMetadata>[];
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!name.endsWith('.sqlite') || name.endsWith('.staging.sqlite')) {
        continue;
      }
      try {
        items.add(validateBackupFile(entity.path));
      } catch (_) {
        // Ignore unreadable/partial files in listing.
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  /// Resolves any leftover pending-restore marker before opening normal writes.
  /// Returns a user-facing notice when recovery work was performed, else null.
  static String? resolvePendingRestore(String workspacePath) {
    final live = File(workspacePath).absolute;
    final marker = File(markerPath(live.path));
    if (!marker.existsSync()) return null;

    final guard = Workspace.acquireFileLock(
      live.path,
      exclusive: true,
      timeout: const Duration(seconds: 2),
    );
    try {
      if (!marker.existsSync()) return null;
      final data = jsonDecode(marker.readAsStringSync()) as Map<String, Object?>;
      final stage = data['stage'] as String? ?? 'replacing';
      final preRestorePath = data['pre_restore_backup'] as String? ?? '';
      final stagedPath = data['staged_restore'] as String? ?? '';

      final liveValid = _isValid(live.path);
      if (stage == 'replaced' && liveValid) {
        marker.deleteSync();
        _tryDelete('${live.path}.restore-old.sqlite');
        return 'Completed cleanup from the previous backup restore.';
      }

      if (stagedPath.isNotEmpty && _isValid(stagedPath)) {
        _replaceFileWithSidecars(live, File(stagedPath));
        _rotateGenerationAndDisableAccess(live.path);
        marker.deleteSync();
        _tryDelete('${live.path}.restore-old.sqlite');
        return 'Recovered and completed the pending backup restore. External access is disabled until re-enabled.';
      }

      if (preRestorePath.isNotEmpty && _isValid(preRestorePath)) {
        _replaceFileWithSidecars(live, File(preRestorePath));
        marker.deleteSync();
        _tryDelete('${live.path}.restore-old.sqlite');
        return 'Recovered your previous workspace from the pre-restore safety snapshot after an interrupted restore.';
      }

      if (liveValid) {
        marker.deleteSync();
        return 'Cleared a stale restore marker; your live workspace is intact.';
      }

      throw const WorkspaceError(
        'A previous restore was interrupted and no valid recovery snapshot was found.',
      );
    } on WorkspaceError {
      rethrow;
    } catch (error) {
      throw WorkspaceError('Could not complete pending restore recovery: $error');
    } finally {
      guard.closeSync();
    }
  }

  /// Safely restores [backupPath] into [workspacePath] under an exclusive lock.
  ///
  /// 1. Validates compatibility & integrity of [backupPath].
  /// 2. Stages and forward-migrates a copy (verifying integrity again).
  /// 3. Invokes [closeLiveConnections] to release GUI worker handles.
  /// 4. Acquires an exclusive `.lock` (fails cleanly if another CLI/process holds it).
  /// 5. Creates a verified pre-restore snapshot.
  /// 6. Checkpoints & closes live DB, writes pending-restore marker, replaces DB.
  /// 7. Rotates `workspace_generation` and resets `external_access_enabled = 0`.
  /// 8. Clears marker on success (or rolls back on failure).
  static Future<RestoreResult> restoreBackup({
    required String workspacePath,
    required String backupPath,
    String? backupsDir,
    DateTime? now,
    Future<void> Function()? closeLiveConnections,
    Duration lockTimeout = const Duration(seconds: 2),
  }) async {
    final live = File(workspacePath).absolute;
    final backupSource = File(backupPath).absolute;
    if (backupSource.path.toLowerCase() == live.path.toLowerCase()) {
      throw const WorkspaceError(
        'Choose a backup snapshot file instead of the live workspace database.',
      );
    }
    final backupMeta = validateBackupFile(backupSource.path);
    final resolvedBackupsDir = backupsDir ?? defaultBackupsDir(live.path);
    Directory(resolvedBackupsDir).createSync(recursive: true);

    final staged = File('${live.path}.restore-staging.sqlite');
    final oldCopy = File('${live.path}.restore-old.sqlite');
    final marker = File(markerPath(live.path));
    if (staged.existsSync()) staged.deleteSync();

    // Stage and migrate outside the live file so failures leave live DB untouched.
    try {
      File(backupMeta.path).copySync(staged.path);
      final stagedDb = sqlite3.open(staged.path);
      try {
        stagedDb.execute('PRAGMA foreign_keys = ON');
        if (stagedDb.userVersion < Workspace.schemaVersion) {
          Workspace.migrateDatabase(stagedDb);
        }
        stagedDb.select('PRAGMA wal_checkpoint(TRUNCATE)');
      } finally {
        stagedDb.close();
      }
      _deleteSidecars(staged.path);
      validateBackupFile(staged.path);
    } catch (_) {
      _tryDelete(staged.path);
      _deleteSidecars(staged.path);
      rethrow;
    }

    await closeLiveConnections?.call();

    final guard = Workspace.acquireFileLock(
      live.path,
      exclusive: true,
      timeout: lockTimeout,
    );
    var movedLiveAside = false;
    var preRestorePath = '';
    try {
      if (live.existsSync()) {
        // Checkpoint and create a verified pre-restore snapshot inside the exclusive lock.
        final liveDb = sqlite3.open(live.path);
        try {
          liveDb.select('PRAGMA wal_checkpoint(TRUNCATE)');
          final stamp = _stamp(now ?? DateTime.now());
          var preTarget = File.fromUri(
            Directory(resolvedBackupsDir).uri.resolve(
              'pre-restore-$stamp.sqlite',
            ),
          );
          if (preTarget.existsSync()) {
            preTarget = File.fromUri(
              Directory(resolvedBackupsDir).uri.resolve(
                'pre-restore-$stamp-${generateWorkspaceGeneration().substring(0, 6)}.sqlite',
              ),
            );
          }
          final preStaging = File('${preTarget.path}.staging');
          if (preStaging.existsSync()) preStaging.deleteSync();
          final escaped = preStaging.path.replaceAll("'", "''");
          liveDb.execute("VACUUM INTO '$escaped'");
          liveDb.close();
          validateBackupFile(preStaging.path);
          preStaging.renameSync(preTarget.path);
          preRestorePath = preTarget.path;
        } catch (_) {
          try {
            liveDb.close();
          } catch (_) {}
          rethrow;
        }
      }

      // Record pending-restore marker before touching the live DB file.
      marker.writeAsStringSync(
        jsonEncode({
          'stage': 'replacing',
          'pre_restore_backup': preRestorePath,
          'staged_restore': staged.path,
          'started_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
        }),
      );

      _tryDelete(oldCopy.path);
      if (live.existsSync()) {
        live.renameSync(oldCopy.path);
        movedLiveAside = true;
      }
      _deleteSidecars(live.path);
      staged.renameSync(live.path);

      final newGeneration = _rotateGenerationAndDisableAccess(live.path);

      marker.writeAsStringSync(
        jsonEncode({
          'stage': 'replaced',
          'pre_restore_backup': preRestorePath,
          'staged_restore': '',
          'completed_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
        }),
      );

      _tryDelete(oldCopy.path);
      _tryDelete(marker.path);

      return RestoreResult(
        preRestoreBackupPath: preRestorePath,
        newGeneration: newGeneration,
        migratedFromVersion: backupMeta.schemaVersion,
      );
    } catch (error) {
      if (movedLiveAside && oldCopy.existsSync()) {
        try {
          _tryDelete(live.path);
          _deleteSidecars(live.path);
          oldCopy.renameSync(live.path);
          _tryDelete(marker.path);
        } catch (_) {
          // Leave marker in place so next startup recovers from pre_restore_backup.
        }
      } else {
        _tryDelete(marker.path);
      }
      _tryDelete(staged.path);
      _deleteSidecars(staged.path);
      if (error is WorkspaceError) rethrow;
      throw WorkspaceError('Backup restore failed safely: $error');
    } finally {
      guard.closeSync();
    }
  }

  static String _rotateGenerationAndDisableAccess(String dbPath) {
    final newGeneration = generateWorkspaceGeneration();
    final db = sqlite3.open(dbPath);
    try {
      db.execute('PRAGMA foreign_keys = ON');
      if (db.userVersion < Workspace.schemaVersion) {
        Workspace.migrateDatabase(db);
      }
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('BEGIN IMMEDIATE');
      db.execute(
        'UPDATE settings SET workspace_generation = ?, external_access_enabled = 0 WHERE id = 1',
        [newGeneration],
      );
      db.execute('COMMIT');
      db.select('PRAGMA wal_checkpoint(TRUNCATE)');
      return newGeneration;
    } catch (_) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
      rethrow;
    } finally {
      db.close();
    }
  }

  static bool _isValid(String path) {
    try {
      validateBackupFile(path);
      return true;
    } catch (_) {
      return false;
    }
  }

  static void _replaceFileWithSidecars(File target, File replacement) {
    final temp = File('${target.path}.recovery-staging.sqlite');
    final oldCopy = File('${target.path}.restore-old.sqlite');
    _tryDelete(temp.path);
    _deleteSidecars(temp.path);
    var movedAside = false;
    try {
      replacement.copySync(temp.path);
      validateBackupFile(temp.path);
      _tryDelete(oldCopy.path);
      if (target.existsSync()) {
        target.renameSync(oldCopy.path);
        movedAside = true;
      }
      _deleteSidecars(target.path);
      temp.renameSync(target.path);
      _tryDelete(oldCopy.path);
      if (replacement.path.endsWith('.restore-staging.sqlite')) {
        _tryDelete(replacement.path);
      }
    } catch (_) {
      _tryDelete(temp.path);
      if (movedAside && oldCopy.existsSync() && !target.existsSync()) {
        try {
          oldCopy.renameSync(target.path);
        } catch (_) {}
      }
      rethrow;
    }
  }

  static void _deleteSidecars(String dbPath) {
    _tryDelete('$dbPath-wal');
    _tryDelete('$dbPath-shm');
  }

  static void _tryDelete(String path) {
    final file = File(path);
    if (!file.existsSync()) return;
    try {
      file.deleteSync();
    } catch (_) {}
  }
}
