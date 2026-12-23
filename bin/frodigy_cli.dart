import 'dart:convert';
import 'dart:io';

import 'package:frodigy/data/external_api.dart';
import 'package:frodigy/data/workspace.dart';
import 'package:frodigy/data/workspace_worker.dart';
import 'package:sqlite3/sqlite3.dart';

const _cliVersion = '1.0.0';

void _emit(Map<String, Object?> payload) {
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(payload));
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first == '--help' || args.first == '-h' || args.first == 'help') {
    _emit({
      'ok': true,
      'cli': 'frodigy_cli',
      'version': _cliVersion,
      'schema_version': Workspace.schemaVersion,
      'sqlite_version': sqlite3.version.libVersion,
      'usage': [
        'frodigy_cli version',
        'frodigy_cli read <status|paths|goals|milestones|tasks|recurring|progress> [--db <path>] [filters]',
        'frodigy_cli validate [--db <path>] [--file <batch.json>]',
        'frodigy_cli preview [--db <path>] [--file <batch.json>]',
        'frodigy_cli apply [--db <path>] [--file <batch.json>]',
        'frodigy_cli docs [--db <path>] [--out <dir>]',
      ],
    });
    return;
  }

  final command = args.first;
  final Map<String, String> options;
  final List<String> positional;
  try {
    final parsed = _parseOptions(args.sublist(1));
    options = parsed.$1;
    positional = parsed.$2;
  } on FormatException catch (error) {
    _emit({
      'ok': false,
      'error': {'code': 'invalid_arguments', 'message': error.message},
    });
    exitCode = 1;
    return;
  }

  if (command == 'version') {
    _emit({
      'ok': true,
      'cli': 'frodigy_cli',
      'version': _cliVersion,
      'schema_version': Workspace.schemaVersion,
      'batch_version': ExternalApi.batchVersion,
      'sqlite_version': sqlite3.version.libVersion,
    });
    return;
  }

  String dbPath;
  try {
    dbPath = options['db'] ?? defaultWorkspacePath();
  } catch (error) {
    _emit({
      'ok': false,
      'error': {'code': 'workspace_not_found', 'message': error.toString()},
    });
    exitCode = 2;
    return;
  }

  if (command == 'docs') {
    try {
      final outDir = options['out'] ?? defaultAgentWorkspaceDir();
      final files = AgentDocs.ensure(
        outDir,
        workspacePath: File(dbPath).absolute.path,
        cliExecutable: File(Platform.resolvedExecutable).path,
      );
      _emit({'ok': true, 'command': 'docs', 'directory': outDir, 'files': files});
    } catch (error) {
      _emit({
        'ok': false,
        'error': {'code': 'docs_error', 'message': error.toString()},
      });
      exitCode = 1;
    }
    return;
  }

  Workspace? store;
  try {
    store = Workspace.openForCli(dbPath);
    final api = ExternalApi(store);
    switch (command) {
      case 'read':
        if (positional.isEmpty) {
          _emit({
            'ok': false,
            'error': {
              'code': 'missing_resource',
              'message': 'Specify a resource: status, paths, goals, milestones, tasks, recurring, or progress.',
            },
          });
          exitCode = 1;
          return;
        }
        final filters = <String, Object?>{
          if (options.containsKey('id')) 'id': options['id'],
          if (options.containsKey('path-id')) 'path_id': options['path-id'],
          if (options.containsKey('goal-id')) 'goal_id': options['goal-id'],
          if (options.containsKey('milestone-id'))
            'milestone_id': options['milestone-id'],
          if (options.containsKey('kind')) 'kind': options['kind'],
          if (options.containsKey('completed')) 'completed': options['completed'],
          if (options.containsKey('overdue')) 'overdue': options['overdue'],
          if (options.containsKey('query')) 'query': options['query'],
          if (options.containsKey('from')) 'from': options['from'],
          if (options.containsKey('to')) 'to': options['to'],
        };
        _emit(api.read(positional.first, filters: filters));
      case 'validate':
      case 'preview':
        final payload = await _readBatchPayload(options['file']);
        _emit(api.previewJson(payload));
      case 'apply':
        final payload = await _readBatchPayload(options['file']);
        _emit(api.applyJson(payload));
      default:
        _emit({
          'ok': false,
          'error': {
            'code': 'unknown_command',
            'message': 'Unknown CLI command "$command". Run with --help for usage.',
          },
        });
        exitCode = 1;
    }
  } on ExternalApiError catch (error) {
    _emit(error.toJson());
    exitCode = 2;
  } on WorkspaceError catch (error) {
    _emit({
      'ok': false,
      'error': {'code': 'incompatible_database', 'message': error.message},
    });
    exitCode = 2;
  } catch (error) {
    _emit({
      'ok': false,
      'error': {'code': 'internal_error', 'message': error.toString()},
    });
    exitCode = 1;
  } finally {
    store?.close();
  }
}

Future<String> _readBatchPayload(String? filePath) async {
  if (filePath != null && filePath.isNotEmpty) {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw ExternalApiError('file_not_found', 'Batch file not found: $filePath');
    }
    final length = file.lengthSync();
    if (length > ExternalApi.maxPayloadBytes) {
      throw const ExternalApiError(
        'payload_too_large',
        'Batch JSON exceeds the 256 KB limit.',
      );
    }
    try {
      return utf8.decode(file.readAsBytesSync());
    } on FormatException catch (error) {
      throw ExternalApiError('invalid_json', 'Batch file is not valid UTF-8: ${error.message}');
    } on FileSystemException catch (error) {
      throw ExternalApiError('file_read_error', 'Could not read batch file: ${error.message}');
    }
  }
  final bytes = <int>[];
  await for (final chunk in stdin) {
    bytes.addAll(chunk);
    if (bytes.length > ExternalApi.maxPayloadBytes) {
      throw const ExternalApiError(
        'payload_too_large',
        'Batch JSON exceeds the 256 KB limit.',
      );
    }
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException catch (error) {
    throw ExternalApiError('invalid_json', 'Batch input is not valid UTF-8: ${error.message}');
  }
  if (text.trim().isEmpty) {
    throw const ExternalApiError(
      'invalid_batch',
      'No batch JSON provided on stdin or via --file.',
    );
  }
  return text;
}

const _knownValueOptions = {
  'db',
  'file',
  'out',
  'id',
  'path-id',
  'goal-id',
  'milestone-id',
  'kind',
  'completed',
  'overdue',
  'query',
  'from',
  'to',
};

(Map<String, String>, List<String>) _parseOptions(List<String> args) {
  final options = <String, String>{};
  final positional = <String>[];
  for (var i = 0; i < args.length; i++) {
    final token = args[i];
    if (token.startsWith('--')) {
      final eq = token.indexOf('=');
      final name = eq > 2 ? token.substring(2, eq) : token.substring(2);
      if (!_knownValueOptions.contains(name)) {
        throw FormatException('Unknown option "--$name".');
      }
      if (eq > 2) {
        final value = token.substring(eq + 1);
        if (value.isEmpty) {
          throw FormatException('Option "--$name" requires a value.');
        }
        options[name] = value;
      } else if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        options[name] = args[++i];
      } else {
        throw FormatException('Option "--$name" requires a value.');
      }
    } else {
      positional.add(token);
    }
  }
  return (options, positional);
}
