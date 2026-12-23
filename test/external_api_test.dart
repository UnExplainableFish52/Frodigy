import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frodigy/data/external_api.dart';
import 'package:frodigy/data/hash.dart';
import 'package:frodigy/data/workspace.dart';
import 'package:frodigy/data/workspace_worker.dart';
import 'package:frodigy/platform/windows_bridge.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory dir;
  late String dbPath;

  setUp(() {
    final root = Directory('.dart_tool/workspace-tests')
      ..createSync(recursive: true);
    dir = root.createTempSync('ext-api-');
    dbPath = File.fromUri(dir.uri.resolve('frodigy.sqlite')).path;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('External API rejects access when disabled and allows when enabled', () {
    final now = DateTime(2026, 12, 22, 10);
    final store = Workspace.open(dbPath);
    try {
      final api = ExternalApi(store);
      expect(
        () => api.read('status', now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'external_access_disabled',
          ),
        ),
      );
      final gen = store.workspaceGeneration();
      expect(gen, isNotEmpty);
      final batch = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-disabled',
        'operations': [
          {'command': 'saveTask', 'title': 'Should fail'},
        ],
      });
      expect(
        () => api.previewJson(batch, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'external_access_disabled',
          ),
        ),
      );
      expect(
        () => api.applyJson(batch, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'external_access_disabled',
          ),
        ),
      );

      store.apply('saveSettings', {'external_access_enabled': 1}, now);
      final status = api.read('status', now: now);
      expect(status['ok'], true);
      expect(status['workspace_generation'], gen);
      expect(status['schema_version'], Workspace.schemaVersion);
    } finally {
      store.close();
    }
  });

  test('Filtered reads exclude journal, profile, settings, and raw SQL', () {
    final now = DateTime(2026, 12, 22, 10);
    final store = Workspace.open(dbPath);
    try {
      store.apply('saveSettings', {'external_access_enabled': 1}, now);
      store.apply('saveProfile', {'name': 'SecretName'}, now);
      store.apply('saveJournalEntry', {
        'entry_day': '2026-12-22',
        'title': 'Private diary',
        'body': 'Do not expose',
      }, now);
      store.apply('savePath', {'title': 'Security'}, now);
      store.apply('saveGoal', {
        'path_id': 2,
        'kind': 'recurring',
        'title': 'Daily lab',
        'interval_days': 1,
      }, now);
      store.apply('saveTask', {
        'title': 'Read RFC',
        'path_id': 2,
        'due_at': '2026-12-21 12:00',
      }, now);

      final api = ExternalApi(store);
      for (final forbidden in [
        'journal',
        'journal_entries',
        'profile',
        'settings',
        'raw_sql',
      ]) {
        expect(
          () => api.read(forbidden, now: now),
          throwsA(
            isA<ExternalApiError>().having(
              (e) => e.code,
              'code',
              'forbidden_resource',
            ),
          ),
        );
      }

      final paths = api.read('paths', filters: {'query': 'sec'}, now: now);
      expect(paths['items'] as List, hasLength(1));

      final tasks = api.read(
        'tasks',
        filters: {'path_id': '2', 'overdue': 'true'},
        now: now,
      );
      expect((tasks['items'] as List).single['title'], 'Read RFC');

      final recurring = api.read('recurring', now: now);
      expect((recurring['items'] as List).single['title'], 'Daily lab');

      final progress = api.read('progress', now: now);
      expect(progress['ok'], true);
      expect(jsonEncode(progress), isNot(contains('Do not expose')));
      expect(jsonEncode(progress), isNot(contains('SecretName')));

      // Internal focus/reminder tables must return forbidden_resource.
      for (final forbidden in [
        'focus',
        'focus_cycles',
        'focus_daily_seconds',
        'reminder_deliveries',
      ]) {
        expect(
          () => api.read(forbidden, now: now),
          throwsA(
            isA<ExternalApiError>().having(
              (e) => e.code,
              'code',
              'forbidden_resource',
            ),
          ),
        );
      }

      // Tasks must omit internal deleted_at field.
      expect(
        (tasks['items'] as List<Map<String, Object?>>).single.containsKey('deleted_at'),
        false,
      );

      // Invalid/unknown filters must throw ExternalApiError(invalid_filter), not WorkspaceError.
      expect(
        () => api.read('progress', filters: {'from': 'not-a-date'}, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'invalid_filter',
          ),
        ),
      );
      expect(
        () => api.read(
          'progress',
          filters: {'from': '2026-12-30', 'to': '2026-12-01'},
          now: now,
        ),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'invalid_filter',
          ),
        ),
      );
      expect(
        () => api.read('goals', filters: {'kind': 'bogus'}, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'invalid_filter',
          ),
        ),
      );
      expect(
        () => api.read('tasks', filters: {'unknown_key': '1'}, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'invalid_filter',
          ),
        ),
      );
    } finally {
      store.close();
    }
  });

  test('Batch preview rolls back, apply is atomic, replay is idempotent, conflict fails', () {
    final now = DateTime(2026, 12, 22, 10);
    final store = Workspace.open(dbPath);
    try {
      store.apply('saveSettings', {'external_access_enabled': 1}, now);
      final gen = store.workspaceGeneration();
      final api = ExternalApi(store);

      final createBatch = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-create-001',
        'operations': [
          {'command': 'savePath', 'title': 'Linux'},
          {'command': 'saveTask', 'title': 'Install VM', 'path_id': 1},
        ],
      });

      final preview = api.previewJson(createBatch, now: now);
      expect(preview['ok'], true);
      expect(preview['mode'], 'preview');
      expect((store.snapshot(now)['paths'] as List), hasLength(1));
      expect((store.snapshot(now)['tasks'] as List), isEmpty);

      final applied = api.applyJson(createBatch, now: now);
      expect(applied['ok'], true);
      expect(applied['replayed'], false);
      expect((store.snapshot(now)['paths'] as List), hasLength(2));
      expect((store.snapshot(now)['tasks'] as List), hasLength(1));

      // Replay with exact same payload (even with reordered keys).
      final reordered = jsonEncode({
        'operations': [
          {'title': 'Linux', 'command': 'savePath'},
          {'path_id': 1, 'title': 'Install VM', 'command': 'saveTask'},
        ],
        'operation_id': 'op-create-001',
        'workspace_generation': gen,
        'batch_version': 1,
      });
      final replay = api.applyJson(reordered, now: now);
      expect(replay['replayed'], true);
      expect((store.snapshot(now)['tasks'] as List), hasLength(1));

      // Replay with stale workspace_generation must fail with generation_mismatch,
      // even if operation_id exists in cli_receipts (e.g. after backup restore).
      final rotatedDb = sqlite3.open(dbPath);
      try {
        rotatedDb.execute(
          "UPDATE settings SET workspace_generation = 'rotated-gen-after-restore' WHERE id = 1",
        );
      } finally {
        rotatedDb.close();
      }
      expect(
        () => api.applyJson(createBatch, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'generation_mismatch',
          ),
        ),
      );
      final restoreGenDb = sqlite3.open(dbPath);
      try {
        restoreGenDb.execute(
          'UPDATE settings SET workspace_generation = ? WHERE id = 1',
          [gen],
        );
      } finally {
        restoreGenDb.close();
      }

      // Conflicting operation_id with different content must fail.
      final conflict = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-create-001',
        'operations': [
          {'command': 'saveTask', 'title': 'Different payload'},
        ],
      });
      expect(
        () => api.applyJson(conflict, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'operation_id_conflict',
          ),
        ),
      );

      // Atomic rollback on stale revision (first valid op must NOT persist).
      final task = (store.snapshot(now)['tasks'] as List<Fields>).single;
      final staleBatch = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-stale-002',
        'operations': [
          {'command': 'saveTask', 'title': 'Should roll back'},
          {
            'command': 'completeTask',
            'id': task['id'],
            'revision': (task.number('revision')) + 99,
          },
        ],
      });
      expect(
        () => api.applyJson(staleBatch, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'validation_error',
          ),
        ),
      );
      expect((store.snapshot(now)['tasks'] as List), hasLength(1));

      // Forbidden commands, unknown fields, generation mismatch, oversized payload.
      for (final forbiddenCmd in [
        'deleteTask',
        'saveJournalEntry',
        'saveProfile',
        'saveSettings',
        'startFocus',
      ]) {
        final bad = jsonEncode({
          'batch_version': 1,
          'workspace_generation': gen,
          'operation_id': 'op-bad-$forbiddenCmd',
          'operations': [
            {'command': forbiddenCmd, 'id': 1, 'revision': 1},
          ],
        });
        expect(
          () => api.previewJson(bad, now: now),
          throwsA(
            isA<ExternalApiError>().having(
              (e) => e.code,
              'code',
              'forbidden_command',
            ),
          ),
        );
      }

      final unknownField = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-unknown-key',
        'operations': [
          {'command': 'saveTask', 'title': 'Valid', 'extra': true},
        ],
      });
      expect(
        () => api.previewJson(unknownField, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'unknown_field',
          ),
        ),
      );

      final wrongGen = jsonEncode({
        'batch_version': 1,
        'workspace_generation': 'wrong-generation',
        'operation_id': 'op-wrong-gen',
        'operations': [
          {'command': 'saveTask', 'title': 'Valid'},
        ],
      });
      expect(
        () => api.previewJson(wrongGen, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'generation_mismatch',
          ),
        ),
      );

      final oversized = jsonEncode({
        'batch_version': 1,
        'workspace_generation': gen,
        'operation_id': 'op-big',
        'operations': [
          {'command': 'saveTask', 'title': 'a' * (300 * 1024)},
        ],
      });
      expect(
        () => api.previewJson(oversized, now: now),
        throwsA(
          isA<ExternalApiError>().having(
            (e) => e.code,
            'code',
            'payload_too_large',
          ),
        ),
      );
    } finally {
      store.close();
    }
  });

  test('openForCli refuses older schema and live worker detects external writes via data_version', () async {
    final now = DateTime(2026, 12, 22, 10);

    // Create a v3 database and verify openForCli rejects without migrating.
    final v3Path = File.fromUri(dir.uri.resolve('v3.sqlite')).path;
    final raw = sqlite3.open(v3Path);
    raw.execute('PRAGMA application_id = ${Workspace.applicationId}');
    raw.userVersion = 3;
    raw.close();
    expect(
      () => Workspace.openForCli(v3Path),
      throwsA(isA<WorkspaceError>()),
    );

    // Open worker, enable external access, write via CLI connection, verify refreshIfChanged.
    final worker = await WorkspaceWorker.open(dbPath);
    try {
      await worker.apply('saveSettings', {'external_access_enabled': 1}, now);
      expect(await worker.refreshIfChanged(now), isNull);

      final cli = Workspace.openForCli(dbPath);
      try {
        final gen = cli.workspaceGeneration();
        final api = ExternalApi(cli);
        api.applyJson(
          jsonEncode({
            'batch_version': 1,
            'workspace_generation': gen,
            'operation_id': 'op-live-refresh',
            'operations': [
              {'command': 'saveTask', 'title': 'Added by CLI'},
            ],
          }),
          now: now,
        );
      } finally {
        cli.close();
      }

      final refreshed = await worker.refreshIfChanged(now);
      expect(refreshed, isNotNull);
      expect(refreshed!.tasks.single['title'], 'Added by CLI');
      expect(await worker.refreshIfChanged(now), isNull);
    } finally {
      await worker.close();
    }
  });

  test('SHA-256 matches known FIPS 180-4 test vector and AgentDocs writes clean docs', () {
    expect(
      sha256Hex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      sha256Hex(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );

    final agentDir = File.fromUri(dir.uri.resolve('agent-docs')).path;
    final files = AgentDocs.ensure(agentDir, workspacePath: dbPath);
    expect(files, hasLength(2));
    final agentsContent = File(files[0]).readAsStringSync();
    final schemaContent = File(files[1]).readAsStringSync();
    expect(agentsContent, contains('Disabled by default'));
    expect(agentsContent, contains('deleteTask'));
    expect(schemaContent, contains('batch_version'));
    expect(schemaContent, contains('operation_id_conflict'));
  });

  test('defaultAgentWorkspaceDir prefers known Documents path and falls back cleanly', () {
    final fallback = defaultAgentWorkspaceDir();
    expect(
      fallback.toLowerCase().endsWith('${Platform.pathSeparator}documents${Platform.pathSeparator}frodigy'),
      isTrue,
    );
    expect(defaultAgentWorkspaceDir(documentsPath: null), fallback);
    expect(defaultAgentWorkspaceDir(documentsPath: ''), fallback);
    expect(defaultAgentWorkspaceDir(documentsPath: '   '), fallback);
    expect(defaultAgentWorkspaceDir(documentsPath: 'Documents'), fallback);
    expect(defaultAgentWorkspaceDir(documentsPath: 'foo/bar'), fallback);
    if (Platform.isWindows) {
      expect(defaultAgentWorkspaceDir(documentsPath: 'C:'), fallback);
      expect(
        defaultAgentWorkspaceDir(documentsPath: r'C:\Users\Me\Docs?a=1'),
        fallback,
      );
      expect(
        defaultAgentWorkspaceDir(documentsPath: r'\\server\share\Documents'),
        r'\\server\share\Documents\Frodigy',
      );
    }

    final redirected = File.fromUri(
      dir.absolute.uri.resolve('OneDrive - Work/Documents'),
    ).path;
    final expected = File.fromUri(
      Directory(redirected).uri.resolve('Frodigy'),
    ).path;
    expect(defaultAgentWorkspaceDir(documentsPath: redirected), expected);
    expect(
      defaultAgentWorkspaceDir(
        documentsPath: '$redirected${Platform.pathSeparator}',
      ),
      expected,
    );
    expect(defaultAgentWorkspaceDir(documentsPath: '  $redirected  '), expected);

    final sep = Platform.pathSeparator;
    final special =
        '${File.fromUri(dir.absolute.uri).path}Jöhn${sep}OneDrive #1${sep}100% Docs';
    expect(
      defaultAgentWorkspaceDir(documentsPath: special),
      '$special${sep}Frodigy',
    );
  });

  test('DesktopBridge.getDocumentsPath reads frodigy/windows channel with null fallback', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('frodigy/windows');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    expect(await NoopDesktopBridge().getDocumentsPath(), isNull);

    final bridge = WindowsDesktopBridge();
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'getDocumentsPath');
      return r'  C:\Users\Example\OneDrive\Documents  ';
    });
    expect(
      await bridge.getDocumentsPath(),
      Platform.isWindows ? r'C:\Users\Example\OneDrive\Documents' : isNull,
    );

    messenger.setMockMethodCallHandler(channel, (_) async => '');
    expect(await bridge.getDocumentsPath(), isNull);

    messenger.setMockMethodCallHandler(channel, (_) async => '   ');
    expect(await bridge.getDocumentsPath(), isNull);

    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await bridge.getDocumentsPath(), isNull);

    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw MissingPluginException('not registered'),
    );
    expect(await bridge.getDocumentsPath(), isNull);
  });
}
