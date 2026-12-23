import 'dart:convert';
import 'dart:io';

import 'hash.dart';
import 'workspace.dart';

/// Structured error returned by the authorized external CLI/JSON API.
class ExternalApiError implements Exception {
  const ExternalApiError(this.code, this.message, {this.index});

  final String code;
  final String message;
  final int? index;

  Map<String, Object?> toJson() => {
    'ok': false,
    'error': {
      'code': code,
      'message': message,
      if (index != null) 'index': index,
    },
  };

  @override
  String toString() => '$code: $message';
}

/// Default discoverable agent workspace directory (`<Documents>\Frodigy`).
///
/// Pass [documentsPath] from the Windows Documents known folder when available
/// so redirected or OneDrive Documents folders are respected; otherwise falls
/// back to `%USERPROFILE%\Documents\Frodigy` (or `$HOME/Documents/Frodigy`).
String defaultAgentWorkspaceDir({String? documentsPath}) {
  final docs = documentsPath?.trim();
  if (docs != null && docs.isNotEmpty) {
    try {
      final dir = Directory(docs);
      if (dir.isAbsolute) {
        return File.fromUri(dir.uri.resolve('Frodigy')).path;
      }
    } on ArgumentError {
      // Fall back to environment variables for malformed platform paths.
    }
  }
  final userProfile = Platform.environment['USERPROFILE'];
  if (userProfile != null && userProfile.isNotEmpty) {
    return File.fromUri(
      Directory(userProfile).uri.resolve('Documents/Frodigy'),
    ).path;
  }
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return File.fromUri(Directory(home).uri.resolve('Documents/Frodigy')).path;
  }
  throw const WorkspaceError('Could not locate the user Documents directory.');
}

/// Default private backup directory beside the live SQLite workspace.
String defaultBackupsDir(String workspacePath) => File.fromUri(
  File(workspacePath).absolute.parent.uri.resolve('backups'),
).path;

/// Generates discoverable documentation (`AGENTS.md`, `SCHEMA.md`) in the
/// user's `Documents\Frodigy` directory without exposing private records.
class AgentDocs {
  static List<String> ensure(
    String agentDir, {
    required String workspacePath,
    String cliExecutable = 'frodigy_cli.exe',
  }) {
    final dir = Directory(agentDir)..createSync(recursive: true);
    final agentsFile = File.fromUri(dir.uri.resolve('AGENTS.md'));
    final schemaFile = File.fromUri(dir.uri.resolve('SCHEMA.md'));

    agentsFile.writeAsStringSync(_agentsMarkdown(workspacePath, cliExecutable));
    schemaFile.writeAsStringSync(_schemaMarkdown(workspacePath, cliExecutable));
    return [agentsFile.path, schemaFile.path];
  }

  static String _agentsMarkdown(String workspacePath, String cliExecutable) =>
      '''
# Frodigy Agent Instructions

This directory holds discoverable instructions for external tools and local agents working with **Frodigy**. Private productivity data, the live SQLite database, and automatic backups remain outside this folder in Local AppData:

- **Live database:** `$workspacePath`
- **CLI executable:** `$cliExecutable` (shipped with the Frodigy release bundle)
- **Schema & API reference:** `SCHEMA.md` (in this directory)

## Privacy and security boundaries

- **Disabled by default.** The user must explicitly turn on **Settings → Data Management → Allow external agent access** before the CLI accepts commands.
- **Same-account boundary.** This CLI gate limits the supported API. On Windows, any process running under the same user account may technically have filesystem access to Local AppData. Never read or edit the SQLite database directly with raw SQL. Always use `$cliExecutable`.
- **Excluded from external access.** Do **not** attempt to read or modify:
  - Personal journal entries (`journal_entries`)
  - Profile settings (`name`, `birth_day`) or app settings (`settings`)
  - Focus timer transitions (`focus_cycles`, `focus_daily_seconds`)
  - Task deletions (`deleteTask` is GUI-only with confirmation)
  - Raw SQL statements or destructive bulk edits

## Required workflow

1. **Inspect** — Read current state using filtered reads (`read status`, `read paths`, `read goals`, `read milestones`, `read tasks`, `read recurring`, `read progress`). Note the `workspace_generation` token and each editable record's `revision`.
2. **Prepare** — Build a versioned JSON batch (`batch_version: 1`) containing a unique `operation_id`, the exact `workspace_generation`, and allowlisted `operations`.
3. **Validate / preview** — Run `$cliExecutable validate --file batch.json` (executes inside a transaction that is always rolled back). Fix every reported error before applying.
4. **Apply transactionally** — Run `$cliExecutable apply --file batch.json`. Any single error rolls back the entire batch. Replaying the exact same `operation_id` and payload returns the prior receipt idempotently. Reusing an `operation_id` with different content fails with `operation_id_conflict`.
5. **Verify** — Re-read affected records (`read tasks`, `read goals`, etc.) to confirm the committed state and updated revisions.
6. **Report concisely** — Summarize created/updated IDs, revisions, and any rejected operations without dumping unrelated private records.

## Recovery notes

- If the CLI returns a schema compatibility error, ask the user to open Frodigy so the desktop app can back up and migrate the database safely.
- If a restore is pending, open Frodigy first to complete recovery before running CLI commands.
- After restoring a backup, `workspace_generation` rotates and external agent access resets to **disabled** until the user re-enables it in Settings.
''';

  static String _schemaMarkdown(String workspacePath, String cliExecutable) =>
      '''
# Frodigy Local API & Schema Reference

- **Database schema version:** `v${Workspace.schemaVersion}`
- **Batch format version:** `1`
- **Database path:** `$workspacePath`
- **Max batch payload size:** `262144` bytes (256 KB), max `100` operations per batch.

## Read commands

All commands return structured JSON to stdout. Exit code `0` means success, `2` means disabled/validation/conflict/compatibility error, and `1` means unexpected/usage error.

```powershell
$cliExecutable version
$cliExecutable read status
$cliExecutable read paths [--id <n>] [--query <text>]
$cliExecutable read goals [--path-id <n>] [--kind long|short|recurring] [--completed true|false]
$cliExecutable read milestones [--path-id <n>] [--goal-id <n>] [--completed true|false]
$cliExecutable read tasks [--path-id <n>] [--goal-id <n>] [--milestone-id <n>] [--completed true|false] [--overdue true|false] [--query <text>]
$cliExecutable read recurring [--path-id <n>] [--completed true|false]
$cliExecutable read progress [--path-id <n>] [--from YYYY-MM-DD] [--to YYYY-MM-DD]
```

Use `--db <path>` to target a specific database file (for testing with disposable data).

## Data model relationships

- `paths` — top-level learning journeys (`id`, `title`, `description`, `revision`). Default path is `id: 1` (`Default`).
- `goals` — belong to one `path_id` (`kind`: `long`, `short`, or `recurring`). A `short` goal may link to a `long` goal via `parent_id` in the same path.
- `milestones` — belong to a `path_id` and optionally a `goal_id` in that same path.
- `tasks` — global unless linked to `path_id` / `goal_id` / `milestone_id` (must agree on path and goal). Deleted tasks are excluded from all reads and reject updates.
- `subtasks` — one level deep under a `task_id`. Adding or completing a subtask increments the parent task's `revision`.
- `activity` — chronological accomplishment ledger (tasks, goals, milestones, recurring occurrences, completed focus phases). One row per `(kind, item_id, occurrence)`.
- `cli_receipts` — replay-protection ledger (`operation_id`, `request_hash`, `result_json`, `applied_at`).

## Allowlisted batch commands

| Command | Allowed fields |
| --- | --- |
| `savePath` | `id`, `revision`, `title`, `description` |
| `saveGoal` | `id`, `revision`, `path_id`, `kind`, `title`, `parent_id`, `due_day`, `progress`, `interval_days`, `anchor_day`, `target_minutes`, `reminder_time` |
| `saveMilestone` | `id`, `revision`, `path_id`, `goal_id`, `title` |
| `saveTask` | `id`, `revision`, `title`, `path_id`, `goal_id`, `milestone_id`, `due_at`, `reminder_at` |
| `addSubtask` | `id` (task ID), `revision` (task revision), `title` |
| `completeSubtask` | `id` (subtask ID), `task_id`, `task_revision` |
| `completeTask` | `id`, `revision` |
| `completeGoal` | `id`, `revision`, `occurrence` (required for recurring goals) |
| `completeMilestone` | `id`, `revision` |

Dates use `YYYY-MM-DD`. Times use `HH:MM`. Task deadlines/reminders use `YYYY-MM-DD HH:MM` (local time).

## Batch JSON example

```json
{
  "batch_version": 1,
  "workspace_generation": "<value from read status>",
  "operation_id": "plan-2026-12-22-001",
  "operations": [
    {
      "command": "saveTask",
      "title": "Review Wireshark capture notes",
      "path_id": 1,
      "due_at": "2026-12-23 18:00"
    }
  ]
}
```

Validate / preview (rolls back automatically):

```powershell
$cliExecutable validate --file batch.json
```

Apply atomically:

```powershell
$cliExecutable apply --file batch.json
```

## Error codes

- `external_access_disabled` — Enable external access in Settings → Data Management.
- `payload_too_large` / `invalid_json` / `invalid_batch` — Malformed or oversized batch payload.
- `generation_mismatch` — Database was restored or token is stale; re-read `status`.
- `operation_id_conflict` — Same `operation_id` was already applied with different payload content.
- `forbidden_resource` / `forbidden_command` — Journal, profile, settings, focus timer, task deletion, or raw SQL requested.
- `unknown_field` / `invalid_field_type` — Unexpected or mistyped JSON key.
- `validation_error` — Domain rule, relationship mismatch, or stale `revision` check failed.
- `incompatible_database` — Schema mismatch or pending restore recovery.
''';
}

/// Shared filtered reader and validated JSON batch executor for GUI & CLI.
class ExternalApi {
  ExternalApi(this._store);

  static const batchVersion = 1;
  static const maxPayloadBytes = 256 * 1024; // 256 KB
  static const maxOperations = 100;

  static const _allowedReadResources = {
    'status',
    'paths',
    'goals',
    'milestones',
    'tasks',
    'recurring',
    'progress',
  };

  static const _forbiddenReadResources = {
    'journal',
    'journal_entries',
    'profile',
    'settings',
    'focus',
    'focus_cycles',
    'focus_daily_seconds',
    'reminder_deliveries',
    'raw_sql',
    'sql',
    'cli_receipts',
  };

  static const Map<String, Set<String>> _allowedReadFilters = {
    'status': {},
    'paths': {'id', 'query'},
    'goals': {'path_id', 'kind', 'completed'},
    'milestones': {'path_id', 'goal_id', 'completed'},
    'tasks': {
      'path_id',
      'goal_id',
      'milestone_id',
      'completed',
      'overdue',
      'query',
    },
    'recurring': {'path_id', 'completed'},
    'progress': {'path_id', 'from', 'to'},
  };

  static const _forbiddenCommands = {
    'deleteTask',
    'saveJournalEntry',
    'saveProfile',
    'saveSettings',
    'startFocus',
    'checkpointFocus',
    'completeFocusPhase',
    'completeBreakPhase',
    'cancelFocus',
    'cancelBreak',
    'interruptActiveFocus',
    'recordReminderDelivery',
    'rawSql',
    'exec',
    'sql',
  };

  static const Map<String, Set<String>> _commandFields = {
    'savePath': {'id', 'revision', 'title', 'description'},
    'saveGoal': {
      'id',
      'revision',
      'path_id',
      'kind',
      'title',
      'parent_id',
      'due_day',
      'progress',
      'interval_days',
      'anchor_day',
      'target_minutes',
      'reminder_time',
    },
    'saveMilestone': {'id', 'revision', 'path_id', 'goal_id', 'title'},
    'saveTask': {
      'id',
      'revision',
      'title',
      'path_id',
      'goal_id',
      'milestone_id',
      'due_at',
      'reminder_at',
    },
    'addSubtask': {'id', 'revision', 'title'},
    'completeSubtask': {'id', 'task_id', 'task_revision'},
    'completeTask': {'id', 'revision'},
    'completeGoal': {'id', 'revision', 'occurrence'},
    'completeMilestone': {'id', 'revision'},
  };

  static const Set<String> _intFields = {
    'id',
    'revision',
    'path_id',
    'goal_id',
    'milestone_id',
    'parent_id',
    'task_id',
    'task_revision',
    'progress',
    'interval_days',
    'target_minutes',
  };

  static const Set<String> _stringFields = {
    'title',
    'description',
    'kind',
    'due_day',
    'anchor_day',
    'reminder_time',
    'due_at',
    'reminder_at',
    'occurrence',
  };

  static final _opIdPattern = RegExp(r'^[A-Za-z0-9._:-]{1,128}$');

  final Workspace _store;

  void _requireEnabled({required bool enforceAccessGate}) {
    if (enforceAccessGate && !_store.externalAccessEnabled()) {
      throw const ExternalApiError(
        'external_access_disabled',
        'External agent access is disabled. Enable it in Frodigy under Settings → Data Management.',
      );
    }
  }

  /// Performs a filtered read without exposing journal text or profile fields.
  Map<String, Object?> read(
    String resource, {
    Map<String, Object?> filters = const {},
    DateTime? now,
    bool enforceAccessGate = true,
  }) {
    _requireEnabled(enforceAccessGate: enforceAccessGate);
    if (_forbiddenReadResources.contains(resource)) {
      throw ExternalApiError(
        'forbidden_resource',
        'Reading "$resource" is not permitted through the external API.',
      );
    }
    if (!_allowedReadResources.contains(resource)) {
      throw ExternalApiError(
        'unknown_resource',
        'Unknown resource "$resource". Allowed: ${_allowedReadResources.join(', ')}.',
      );
    }
    final allowedFilters = _allowedReadFilters[resource] ?? const {};
    for (final key in filters.keys) {
      if (!allowedFilters.contains(key)) {
        throw ExternalApiError(
          'invalid_filter',
          'Unknown filter "$key" for resource "$resource".',
        );
      }
    }
    final clock = now ?? DateTime.now();
    final snap = _store.snapshot(clock);
    final paths = (snap['paths'] as List<Fields>);
    final goals = (snap['goals'] as List<Fields>);
    final milestones = (snap['milestones'] as List<Fields>);
    final tasks = (snap['tasks'] as List<Fields>);
    final subtasks = (snap['subtasks'] as List<Fields>);
    final activity = (snap['activity'] as List<Fields>);
    final focusCycles = (snap['focus_cycles'] as List<Fields>);
    final focusDaily = (snap['focus_daily_seconds'] as List<Fields>);

    switch (resource) {
      case 'status':
        return {
          'ok': true,
          'resource': 'status',
          'schema_version': Workspace.schemaVersion,
          'batch_version': batchVersion,
          'workspace_generation': _store.workspaceGeneration(),
          'external_access_enabled': _store.externalAccessEnabled(),
          'today': localDay(clock),
          'counts': {
            'paths': paths.length,
            'goals': goals.length,
            'milestones': milestones.length,
            'tasks': tasks.length,
            'open_tasks': tasks.where((t) => t['completed_day'] == null).length,
            'recurring_goals': goals.where((g) => g['kind'] == 'recurring').length,
          },
        };
      case 'paths':
        final id = _optionalIntFilter(filters, 'id');
        final query = _optionalStringFilter(filters, 'query')?.toLowerCase();
        final rows = paths.where((p) {
          if (id != null && p['id'] != id) return false;
          if (query != null &&
              !p.text('title').toLowerCase().contains(query) &&
              !p.text('description').toLowerCase().contains(query)) {
            return false;
          }
          return true;
        }).toList();
        return {'ok': true, 'resource': 'paths', 'items': rows};
      case 'goals':
        final pathId = _optionalIntFilter(filters, 'path_id');
        final kind = _optionalStringFilter(filters, 'kind');
        if (kind != null && !const {'long', 'short', 'recurring'}.contains(kind)) {
          throw ExternalApiError(
            'invalid_filter',
            'Filter "kind" must be one of: long, short, recurring.',
          );
        }
        final completed = _optionalBoolFilter(filters, 'completed');
        final rows = goals.where((g) {
          if (pathId != null && g['path_id'] != pathId) return false;
          if (kind != null && g['kind'] != kind) return false;
          if (completed != null) {
            final isDone = g['kind'] == 'recurring'
                ? g['occurrence_completed'] == true
                : g['completed_day'] != null;
            if (isDone != completed) return false;
          }
          return true;
        }).toList();
        return {'ok': true, 'resource': 'goals', 'items': rows};
      case 'milestones':
        final pathId = _optionalIntFilter(filters, 'path_id');
        final goalId = _optionalIntFilter(filters, 'goal_id');
        final completed = _optionalBoolFilter(filters, 'completed');
        final rows = milestones.where((m) {
          if (pathId != null && m['path_id'] != pathId) return false;
          if (goalId != null && m['goal_id'] != goalId) return false;
          if (completed != null && (m['completed_day'] != null) != completed) {
            return false;
          }
          return true;
        }).toList();
        return {'ok': true, 'resource': 'milestones', 'items': rows};
      case 'tasks':
        final pathId = _optionalIntFilter(filters, 'path_id');
        final goalId = _optionalIntFilter(filters, 'goal_id');
        final milestoneId = _optionalIntFilter(filters, 'milestone_id');
        final completed = _optionalBoolFilter(filters, 'completed');
        final overdueOnly = _optionalBoolFilter(filters, 'overdue');
        final query = _optionalStringFilter(filters, 'query')?.toLowerCase();
        final subtasksByTask = <int, List<Fields>>{};
        for (final sub in subtasks) {
          subtasksByTask.putIfAbsent(sub.number('task_id'), () => []).add({
            'id': sub['id'],
            'task_id': sub['task_id'],
            'title': sub['title'],
            'completed': sub['completed'] == 1,
          });
        }
        final rows = tasks.where((t) {
          if (pathId != null && t['path_id'] != pathId) return false;
          if (goalId != null && t['goal_id'] != goalId) return false;
          if (milestoneId != null && t['milestone_id'] != milestoneId) {
            return false;
          }
          final isDone = t['completed_day'] != null;
          if (completed != null && isDone != completed) return false;
          if (overdueOnly != null) {
            final due = DateTime.tryParse(t.text('due_at'));
            final isOverdue = !isDone && due != null && due.isBefore(clock);
            if (isOverdue != overdueOnly) return false;
          }
          if (query != null && !t.text('title').toLowerCase().contains(query)) {
            return false;
          }
          return true;
        }).map((t) {
          final sanitized = Map<String, Object?>.of(t)..remove('deleted_at');
          return {
            ...sanitized,
            'subtasks': subtasksByTask[t.number('id')] ?? const [],
          };
        }).toList();
        return {'ok': true, 'resource': 'tasks', 'items': rows};
      case 'recurring':
        final pathId = _optionalIntFilter(filters, 'path_id');
        final completed = _optionalBoolFilter(filters, 'completed');
        final rows = goals.where((g) {
          if (g['kind'] != 'recurring') return false;
          if (pathId != null && g['path_id'] != pathId) return false;
          if (completed != null &&
              (g['occurrence_completed'] == true) != completed) {
            return false;
          }
          return true;
        }).toList();
        return {'ok': true, 'resource': 'recurring', 'items': rows};
      case 'progress':
        final pathId = _optionalIntFilter(filters, 'path_id');
        final from = _optionalStringFilter(filters, 'from');
        final to = _optionalStringFilter(filters, 'to');
        try {
          if (from != null) calendarDay(from);
          if (to != null) calendarDay(to);
        } on WorkspaceError catch (error) {
          throw ExternalApiError('invalid_filter', error.message);
        }
        if (from != null && to != null && from.compareTo(to) > 0) {
          throw const ExternalApiError(
            'invalid_filter',
            'Filter "from" must be on or before "to".',
          );
        }
        bool inDate(String day) {
          if (from != null && day.compareTo(from) < 0) return false;
          if (to != null && day.compareTo(to) > 0) return false;
          return true;
        }
        final filteredActivity = activity.where((row) {
          if (pathId != null && row['path_id'] != pathId) return false;
          return inDate(row.text('local_day'));
        }).toList();
        final countsByKind = <String, int>{};
        final countsByDay = <String, int>{};
        for (final row in filteredActivity) {
          final kind = row.text('kind');
          final day = row.text('local_day');
          countsByKind[kind] = (countsByKind[kind] ?? 0) + 1;
          countsByDay[day] = (countsByDay[day] ?? 0) + 1;
        }
        final completedCycleIds = {
          for (final c in focusCycles)
            if (c.text('focus_outcome') == 'completed' &&
                (pathId == null || c['path_id'] == pathId))
              c.number('id'),
        };
        final interruptedCycleIds = {
          for (final c in focusCycles)
            if ((c.text('focus_outcome') == 'interrupted' ||
                    c.text('focus_outcome') == 'canceled') &&
                (pathId == null || c['path_id'] == pathId))
              c.number('id'),
        };
        var completedFocusSeconds = 0;
        var interruptedFocusSeconds = 0;
        for (final slice in focusDaily) {
          final day = slice.text('local_day');
          if (!inDate(day)) continue;
          final id = slice.number('cycle_id');
          final sec = slice.number('seconds');
          if (completedCycleIds.contains(id)) {
            completedFocusSeconds += sec;
          } else if (interruptedCycleIds.contains(id)) {
            interruptedFocusSeconds += sec;
          }
        }
        return {
          'ok': true,
          'resource': 'progress',
          'path_id': pathId,
          'from': from,
          'to': to,
          'total_activities': filteredActivity.length,
          'active_days': countsByDay.length,
          'counts_by_kind': countsByKind,
          'completed_focus_seconds': completedFocusSeconds,
          'interrupted_focus_seconds': interruptedFocusSeconds,
          'daily_activity': countsByDay,
        };
      default:
        throw ExternalApiError('unknown_resource', 'Unknown resource $resource.');
    }
  }

  /// Validates a JSON batch payload inside a rolled-back transaction (dry run).
  Map<String, Object?> previewJson(
    String rawJson, {
    DateTime? now,
    bool enforceAccessGate = true,
  }) => _executeBatch(
    rawJson,
    applyChanges: false,
    now: now ?? DateTime.now(),
    enforceAccessGate: enforceAccessGate,
  );

  /// Atomically validates and applies a JSON batch payload with replay protection.
  Map<String, Object?> applyJson(
    String rawJson, {
    DateTime? now,
    bool enforceAccessGate = true,
  }) => _executeBatch(
    rawJson,
    applyChanges: true,
    now: now ?? DateTime.now(),
    enforceAccessGate: enforceAccessGate,
  );

  Map<String, Object?> _executeBatch(
    String rawJson, {
    required bool applyChanges,
    required DateTime now,
    required bool enforceAccessGate,
  }) {
    _requireEnabled(enforceAccessGate: enforceAccessGate);

    final byteLength = utf8.encode(rawJson).length;
    if (byteLength > maxPayloadBytes) {
      throw const ExternalApiError(
        'payload_too_large',
        'Batch JSON exceeds the 256 KB limit.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (error) {
      throw ExternalApiError('invalid_json', 'Could not parse JSON: $error');
    }
    if (decoded is! Map) {
      throw const ExternalApiError(
        'invalid_batch',
        'Batch payload must be a JSON object.',
      );
    }
    final batch = Map<String, Object?>.from(decoded);
    const allowedTopLevel = {
      'batch_version',
      'workspace_generation',
      'operation_id',
      'operations',
    };
    for (final key in batch.keys) {
      if (!allowedTopLevel.contains(key)) {
        throw ExternalApiError(
          'unknown_field',
          'Unknown top-level field "$key".',
        );
      }
    }
    if (batch['batch_version'] != batchVersion) {
      throw ExternalApiError(
        'invalid_batch',
        'Unsupported batch_version "${batch['batch_version']}". Expected $batchVersion.',
      );
    }
    final generation = batch['workspace_generation'];
    if (generation is! String || generation.isEmpty) {
      throw const ExternalApiError(
        'invalid_batch',
        'workspace_generation is required and must be a non-empty string.',
      );
    }
    final operationId = batch['operation_id'];
    if (operationId is! String || !_opIdPattern.hasMatch(operationId)) {
      throw const ExternalApiError(
        'invalid_batch',
        'operation_id is required (1–128 chars, alphanumeric or . _ : -).',
      );
    }
    final rawOps = batch['operations'];
    if (rawOps is! List || rawOps.isEmpty) {
      throw const ExternalApiError(
        'invalid_batch',
        'operations must be a non-empty array.',
      );
    }
    if (rawOps.length > maxOperations) {
      throw const ExternalApiError(
        'invalid_batch',
        'Too many operations in one batch (maximum $maxOperations).',
      );
    }

    final parsedOps = <(String, Fields)>[];
    for (var i = 0; i < rawOps.length; i++) {
      final entry = rawOps[i];
      if (entry is! Map) {
        throw ExternalApiError(
          'invalid_batch',
          'Each operation must be a JSON object.',
          index: i,
        );
      }
      final op = Map<String, Object?>.from(entry);
      final command = op.remove('command');
      if (command is! String || command.isEmpty) {
        throw ExternalApiError(
          'invalid_batch',
          'Operation is missing a string "command" field.',
          index: i,
        );
      }
      if (_forbiddenCommands.contains(command)) {
        throw ExternalApiError(
          'forbidden_command',
          'Command "$command" is excluded from the external API.',
          index: i,
        );
      }
      final allowedKeys = _commandFields[command];
      if (allowedKeys == null) {
        throw ExternalApiError(
          'unknown_command',
          'Unsupported external command "$command".',
          index: i,
        );
      }
      for (final key in op.keys) {
        if (!allowedKeys.contains(key)) {
          throw ExternalApiError(
            'unknown_field',
            'Unknown field "$key" for command "$command".',
            index: i,
          );
        }
        final value = op[key];
        if (value == null) continue;
        if (_intFields.contains(key) && value is! int) {
          throw ExternalApiError(
            'invalid_field_type',
            'Field "$key" must be an integer.',
            index: i,
          );
        }
        if (_stringFields.contains(key) && value is! String) {
          throw ExternalApiError(
            'invalid_field_type',
            'Field "$key" must be a string.',
            index: i,
          );
        }
      }
      if (command == 'addSubtask' ||
          command == 'completeTask' ||
          command == 'completeGoal' ||
          command == 'completeMilestone') {
        if (op['id'] is! int || op['revision'] is! int) {
          throw ExternalApiError(
            'validation_error',
            'Command "$command" requires integer "id" and "revision".',
            index: i,
          );
        }
      }
      if (command == 'completeSubtask') {
        if (op['id'] is! int ||
            op['task_id'] is! int ||
            op['task_revision'] is! int) {
          throw ExternalApiError(
            'validation_error',
            'Command "completeSubtask" requires integer "id", "task_id", and "task_revision".',
            index: i,
          );
        }
      }
      if (op['id'] != null &&
          command != 'completeSubtask' &&
          op['revision'] is! int) {
        throw ExternalApiError(
          'validation_error',
          'Updating an existing record with "$command" requires integer "revision".',
          index: i,
        );
      }
      parsedOps.add((command, op));
    }

    final requestHash = sha256Hex(canonicalJson(batch));

    return _store.runInTransaction(() {
      _requireEnabled(enforceAccessGate: enforceAccessGate);

      final currentGeneration = _store.workspaceGeneration();
      if (generation != currentGeneration) {
        throw ExternalApiError(
          'generation_mismatch',
          'workspace_generation does not match the current database. Re-read status and try again.',
        );
      }

      final existingReceipt = _store.findCliReceipt(operationId);
      if (existingReceipt != null) {
        if (existingReceipt.text('request_hash') != requestHash) {
          throw ExternalApiError(
            'operation_id_conflict',
            'operation_id "$operationId" was already used with different batch content.',
          );
        }
        final stored = jsonDecode(existingReceipt.text('result_json'))
            as Map<String, Object?>;
        return {
          ...stored,
          'replayed': true,
          'applied_at': existingReceipt.text('applied_at'),
        };
      }

      final results = <Map<String, Object?>>[];
      for (var i = 0; i < parsedOps.length; i++) {
        final (command, fields) = parsedOps[i];
        try {
          final outcome = _store.applyCommandUnlocked(command, fields, now);
          results.add({'index': i, 'command': command, ...outcome});
        } on WorkspaceError catch (error) {
          throw ExternalApiError('validation_error', error.message, index: i);
        }
      }

      final response = <String, Object?>{
        'ok': true,
        'mode': applyChanges ? 'apply' : 'preview',
        'operation_id': operationId,
        'workspace_generation': currentGeneration,
        'replayed': false,
        'results': results,
      };
      if (applyChanges) {
        final appliedAt = now.toUtc().toIso8601String();
        _store.saveCliReceipt(
          operationId,
          requestHash,
          jsonEncode(response),
          appliedAt,
        );
        response['applied_at'] = appliedAt;
      }
      return response;
    }, rollback: !applyChanges);
  }

  int? _optionalIntFilter(Map<String, Object?> filters, String key) {
    final value = filters[key];
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw ExternalApiError(
      'invalid_filter',
      'Filter "$key" must be an integer.',
    );
  }

  bool? _optionalBoolFilter(Map<String, Object?> filters, String key) {
    final value = filters[key];
    if (value == null) return null;
    if (value is bool) return value;
    if (value == 'true' || value == '1') return true;
    if (value == 'false' || value == '0') return false;
    throw ExternalApiError(
      'invalid_filter',
      'Filter "$key" must be true or false.',
    );
  }

  String? _optionalStringFilter(Map<String, Object?> filters, String key) {
    final value = filters[key];
    if (value == null) return null;
    if (value is String) return value.trim();
    throw ExternalApiError(
      'invalid_filter',
      'Filter "$key" must be a string.',
    );
  }
}
