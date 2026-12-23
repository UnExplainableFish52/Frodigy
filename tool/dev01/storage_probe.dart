import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

String probePath(String directory, String name) =>
    '$directory${Platform.pathSeparator}$name';

String checkedSqliteVersion(Database database) {
  final row = database.select('SELECT sqlite_version() AS version').single;
  final version = row['version'] as String;
  final [major, minor, patch] = version.split('.').map(int.parse).toList();
  final versionNumber = major * 1000000 + minor * 1000 + patch;
  if (versionNumber < 3051003) {
    throw StateError(
      'SQLite $version loaded. DEV-01 requires 3.51.3 or newer.',
    );
  }
  return version;
}

String probeValue(Database database) {
  final row = database
      .select('SELECT value FROM dev01_probe WHERE id = 1')
      .single;
  return row['value'] as String;
}

Future<List<String>> runStorageProbe(String cli, String scratch) async {
  final root = Directory(scratch)..createSync(recursive: true);
  final directory = root.createTempSync('sqlite-');
  try {
    final database = sqlite3.open(probePath(directory.path, 'probe.sqlite'));
    try {
      return await _checkRoundTrip(database, cli, directory.path);
    } finally {
      database.close();
    }
  } finally {
    // The only directory removed is the one this invocation just created.
    directory.deleteSync(recursive: true);
  }
}

Future<List<String>> _checkRoundTrip(
  Database database,
  String cli,
  String directory,
) async {
  Future<Map<String, dynamic>> runCli(String action) async {
    final result = await Process.run(cli, [directory, action]);
    if (result.exitCode != 0) {
      throw StateError(
        'CLI $action exited with ${result.exitCode}. ${result.stderr}',
      );
    }
    return jsonDecode(result.stdout as String) as Map<String, dynamic>;
  }

  final appVersion = checkedSqliteVersion(database);
  final mode = database
      .select('PRAGMA journal_mode = WAL')
      .single
      .values
      .single;
  if (mode != 'wal') {
    throw StateError('Expected WAL mode. SQLite selected $mode.');
  }
  database.execute(
    'CREATE TABLE dev01_probe (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
  );
  database.execute('INSERT INTO dev01_probe VALUES (1, ?)', ['from app']);
  final guard = File(
    probePath(directory, 'probe.lock'),
  ).openSync(mode: FileMode.append);
  String cliVersion;
  try {
    guard.lockSync(FileLock.shared);
    final update = await runCli('update');
    cliVersion = update['version'] as String;
    if (update['read'] != 'from app' || probeValue(database) != 'from CLI') {
      throw StateError('The app and CLI did not see each other’s writes.');
    }
    if ((await runCli('exclusive'))['blocked'] != true) {
      throw StateError('The exclusive guard did not block a separate process.');
    }
    database.execute('BEGIN IMMEDIATE');
    try {
      database.execute('UPDATE dev01_probe SET value = ? WHERE id = 1', [
        'uncommitted',
      ]);
      final contention = await runCli('busy');
      if (contention['read'] != 'from CLI' || contention['blocked'] != true) {
        throw StateError(
          'WAL reader or writer contention behaved unexpectedly.',
        );
      }
    } finally {
      database.execute('ROLLBACK');
    }
    if ((await runCli('update'))['read'] != 'from CLI') {
      throw StateError('The CLI could not write again after rollback.');
    }
  } finally {
    guard.closeSync();
  }
  if ((await runCli('exclusive'))['blocked'] != false) {
    throw StateError('The exclusive guard stayed blocked after release.');
  }
  return [
    'Packaged Flutter SQLite $appVersion',
    'Packaged CLI SQLite $cliVersion',
    'WAL round trip and isolated read passed',
    'Concurrent writer rejected and retry passed',
    'Shared and exclusive guard checks passed',
  ];
}
