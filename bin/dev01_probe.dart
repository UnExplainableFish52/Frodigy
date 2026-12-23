import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../tool/dev01/storage_probe.dart';

void main(List<String> args) {
  if (args.length != 2 || !['update', 'busy', 'exclusive'].contains(args[1])) {
    stderr.writeln('Usage: dev01_probe <disposable probe directory> <action>');
    exitCode = 64;
    return;
  }
  try {
    final result = _run(args[0], args[1]);
    stdout.writeln(jsonEncode(result));
  } catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}

Map<String, Object> _run(String directory, String action) {
  final guardFile = File(probePath(directory, 'probe.lock'));
  final databasePath = probePath(directory, 'probe.sqlite');
  if (!guardFile.existsSync() || !File(databasePath).existsSync()) {
    throw StateError('Run the Flutter probe to create the disposable files.');
  }
  final guard = guardFile.openSync(mode: FileMode.append);
  try {
    if (action == 'exclusive') {
      try {
        guard.lockSync(FileLock.exclusive);
        return {'blocked': false};
      } on FileSystemException catch (error) {
        // ERROR_LOCK_VIOLATION is the expected Win32 contention result.
        if (error.osError?.errorCode != 33) rethrow;
        return {'blocked': true};
      }
    }

    guard.lockSync(FileLock.shared);
    final database = sqlite3.open(databasePath, mode: OpenMode.readWrite);
    try {
      database.execute('PRAGMA busy_timeout = 150');
      final version = checkedSqliteVersion(database);
      final before = probeValue(database);
      var blocked = false;
      try {
        database.execute('UPDATE dev01_probe SET value = ? WHERE id = 1', [
          'from CLI',
        ]);
      } on SqliteException catch (error) {
        if (action != 'busy' || error.resultCode != 5) rethrow;
        blocked = true;
      }
      return {'version': version, 'read': before, 'blocked': blocked};
    } finally {
      database.close();
    }
  } finally {
    guard.closeSync();
  }
}
