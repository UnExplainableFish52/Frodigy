import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frodigy/data/workspace.dart';
import 'package:frodigy/data/workspace_worker.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory directory;
  late String path;

  setUp(() {
    final scratch = Directory('.dart_tool/workspace-tests')
      ..createSync(recursive: true);
    directory = scratch.createTempSync('case-');
    path = File.fromUri(directory.uri.resolve('database.sqlite')).path;
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test(
    'Confirmed delete hides tasks, subtasks and reminders while retaining activity',
    () {
      final now = DateTime(2026, 12, 22, 9);
      final store = Workspace.open(path);
      try {
        expect(
          (store.snapshot(now)['paths'] as List).single['title'],
          'Default',
        );
        store.apply('saveTask', {
          'title': 'Review notes',
          'reminder_at': '2026-12-22 10:00',
        }, now);
        final task = (store.snapshot(now)['tasks'] as List<Fields>).single;
        store.apply('addSubtask', {
          'id': task['id'],
          'revision': task['revision'],
          'title': 'Find the notes',
        }, now);
        expect(store.taskReminders(), hasLength(1));
        expect(
          () => store.apply('deleteTask', task, now),
          throwsA(isA<WorkspaceError>()),
        );
        final updated = (store.snapshot(now)['tasks'] as List<Fields>).single;
        store.apply('completeTask', updated, now);
        expect(
          () => store.apply('deleteTask', updated, now),
          throwsA(isA<WorkspaceError>()),
        );
        expect(store.activity().single['title'], 'Review notes');
        final completed = (store.snapshot(now)['tasks'] as List<Fields>).single;
        store.apply('deleteTask', completed, now);
        expect(store.snapshot(now)['tasks'], isEmpty);
        expect(store.snapshot(now)['subtasks'], isEmpty);
        expect(store.taskReminders(), isEmpty);
        expect(
          () => store.apply('saveTask', completed, now),
          throwsA(isA<WorkspaceError>()),
        );

        store.apply('saveTask', {
          'title': 'Call library',
          'reminder_at': '2026-12-22 11:00',
        }, now);
        final pending = (store.snapshot(now)['tasks'] as List<Fields>).single;
        expect(store.taskReminders().single['id'], pending['id']);
        store.apply('deleteTask', pending, now);
        expect(store.taskReminders(), isEmpty);
      } finally {
        store.close();
      }
      final reopened = Workspace.open(path);
      try {
        expect(reopened.snapshot(now)['tasks'], isEmpty);
        expect(reopened.activity().single['title'], 'Review notes');
      } finally {
        reopened.close();
      }
    },
  );

  test(
    'Recurrence rollover retains completion and applies a new rule to future periods',
    () {
      final start = DateTime(2026, 12, 22);
      final next = DateTime(2026, 12, 23);
      final store = Workspace.open(path);
      try {
        store.apply('saveGoal', {
          'path_id': 1,
          'kind': 'recurring',
          'title': 'Review notes',
          'interval_days': 1,
        }, start);
        final goal = (store.snapshot(start)['goals'] as List<Fields>).single;
        store.apply('completeGoal', goal, start);
        store.apply('completeGoal', goal, start);
        store.apply('saveGoal', {...goal, 'interval_days': 7}, start);
        final today = (store.snapshot(start)['goals'] as List<Fields>).single;
        expect(today['occurrence_completed'], true);
        expect(today['effective_interval_days'], 1);
        final tomorrow = (store.snapshot(next)['goals'] as List<Fields>).single;
        expect(tomorrow['occurrence'], '2026-12-23');
        expect(tomorrow['occurrence_completed'], false);
        expect(tomorrow['effective_interval_days'], 7);
        expect(store.activity().single['local_day'], '2026-12-22');
      } finally {
        store.close();
      }
    },
  );

  test(
    'Worker saves linked records and rejects mismatched paths transactionally',
    () async {
      final now = DateTime(2026, 12, 22);
      final worker = await WorkspaceWorker.open(path);
      try {
        await worker.apply('savePath', {'title': 'Learning'}, now);
        final data = await worker.apply('saveGoal', {
          'path_id': 2,
          'title': 'Draft a syllabus',
          'kind': 'long',
        }, now);
        final goal = data.goals.single;
        await expectLater(
          worker.apply('saveTask', {
            'title': 'Mismatched',
            'path_id': 1,
            'goal_id': goal['id'],
          }, now),
          throwsA(isA<WorkspaceError>()),
        );
        final saved = await worker.apply('saveTask', {
          'title': 'Linked task',
          'goal_id': goal['id'],
        }, now);
        expect(saved.tasks.single['path_id'], 2);
        expect(saved.tasks.single['goal_id'], goal['id']);
      } finally {
        await worker.close();
      }
    },
  );

  test(
    'Focus completion survives break interruption and recovery is idempotent',
    () {
      final start = DateTime(2026, 12, 22, 23, 50);
      final afterMidnight = DateTime(2026, 12, 23, 0, 15);
      final store = Workspace.open(path);
      try {
        store.apply('startFocus', {
          'path_id': 1,
          'label': 'Deep study',
          'focus_minutes': 25,
          'break_minutes': 5,
        }, start);
        // Reject a second concurrent active cycle.
        expect(
          () => store.apply('startFocus', {'label': 'Duplicate'}, start),
          throwsA(isA<WorkspaceError>()),
        );
        final cycle = store.focusCycles().single;
        final id = cycle.number('id');
        // 10 minutes before midnight, 15 minutes after midnight.
        store.apply('checkpointFocus', {
          'id': id,
          'focus_delta_seconds': 600,
          'focus_remaining_seconds': 900,
          'local_day': '2026-12-22',
        }, DateTime(2026, 12, 23, 0, 0));
        store.apply('completeFocusPhase', {
          'id': id,
          'focus_delta_seconds': 900,
          'local_day': '2026-12-23',
        }, afterMidnight);
        // Repeated completion is a no-op.
        store.apply('completeFocusPhase', {
          'id': id,
          'focus_delta_seconds': 900,
          'local_day': '2026-12-23',
        }, afterMidnight);
        expect(store.activity(), hasLength(1));
        expect(store.activity().single['kind'], 'focus');
        expect(store.activity().single['local_day'], '2026-12-23');

        // Recovering while in break preserves completed focus & activity.
        final recovered = store.recoverActiveFocus(afterMidnight);
        expect(recovered, hasLength(1));
        expect(recovered.single['focus_outcome'], 'completed');
        expect(recovered.single['break_outcome'], 'interrupted');
        expect(recovered.single['measured_focus_seconds'], 1500);
        expect(store.recoverActiveFocus(afterMidnight), isEmpty);
        expect(store.activity(), hasLength(1));

        // Verify cross-midnight split.
        final slices = (store.snapshot(afterMidnight)['focus_daily_seconds']
            as List<Fields>);
        final byDay = {
          for (final s in slices) s.text('local_day'): s.number('seconds'),
        };
        expect(byDay['2026-12-22'], 600);
        expect(byDay['2026-12-23'], 900);
      } finally {
        store.close();
      }
    },
  );

  test(
    'Interrupted focus stays separate from completed focus count and activity',
    () {
      final now = DateTime(2026, 12, 22, 10);
      final store = Workspace.open(path);
      try {
        store.apply('startFocus', {
          'label': 'Draft notes',
          'focus_minutes': 25,
          'break_minutes': 5,
        }, now);
        final id = store.focusCycles().single.number('id');
        store.apply('checkpointFocus', {
          'id': id,
          'focus_delta_seconds': 420,
          'focus_remaining_seconds': 1080,
          'local_day': '2026-12-22',
        }, now.add(const Duration(minutes: 7)));
        final recovered = store.recoverActiveFocus(
          now.add(const Duration(minutes: 8)),
        );
        expect(recovered.single['focus_outcome'], 'interrupted');
        expect(recovered.single['measured_focus_seconds'], 420);
        expect(store.activity(), isEmpty);
        expect(store.recoverActiveFocus(now.add(const Duration(minutes: 9))), isEmpty);
      } finally {
        store.close();
      }
    },
  );

  test('Journal entries validate input, revisions, and reminder deduplication', () {
    final now = DateTime(2026, 12, 22, 14);
    final store = Workspace.open(path);
    try {
      expect(
        () => store.apply('saveJournalEntry', {'title': '  ', 'body': ''}, now),
        throwsA(isA<WorkspaceError>()),
      );
      store.apply('saveJournalEntry', {
        'entry_day': '2026-12-22',
        'title': 'Day one',
        'body': 'Learned SQLite WAL basics.',
      }, now);
      final entry = store.journalEntries().single;
      store.apply('saveJournalEntry', {
        ...entry,
        'body': 'Updated note.',
      }, now);
      expect(
        () => store.apply('saveJournalEntry', {...entry, 'body': 'Stale'}, now),
        throwsA(isA<WorkspaceError>()),
      );
      expect(store.journalEntries().single['body'], 'Updated note.');

      store.apply('recordReminderDelivery', {
        'item_kind': 'task',
        'item_id': 1,
        'occurrence': '',
        'scheduled_for': '2026-12-22T14:00',
      }, now);
      store.apply('recordReminderDelivery', {
        'item_kind': 'task',
        'item_id': 1,
        'occurrence': '',
        'scheduled_for': '2026-12-22T14:00',
      }, now);
      expect(
        store.snapshot(now)['delivered_reminders'] as List,
        hasLength(1),
      );
    } finally {
      store.close();
    }
  });

  test('Schema v1 migrates cleanly to v2 preserving existing data', () {
    final db = sqlite3.open(path);
    db.execute('''
      CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK (id = 1), name TEXT NOT NULL DEFAULT '', birth_day TEXT) STRICT;
      INSERT INTO profile (id, name) VALUES (1, 'Alex');
      CREATE TABLE paths (id INTEGER PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', revision INTEGER NOT NULL DEFAULT 1) STRICT;
      INSERT INTO paths (title) VALUES ('Default');
      CREATE TABLE goals (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), kind TEXT NOT NULL CHECK (kind IN ('long', 'short', 'recurring')), title TEXT NOT NULL, parent_id INTEGER REFERENCES goals(id), due_day TEXT, progress INTEGER NOT NULL DEFAULT 0 CHECK (progress BETWEEN 0 AND 100), interval_days INTEGER CHECK (interval_days > 0), anchor_day TEXT, next_interval_days INTEGER CHECK (next_interval_days > 0), next_anchor_day TEXT, target_minutes INTEGER CHECK (target_minutes > 0), reminder_time TEXT, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1, CHECK ((kind = 'recurring') = (interval_days IS NOT NULL AND anchor_day IS NOT NULL)), CHECK ((next_interval_days IS NULL) = (next_anchor_day IS NULL))) STRICT;
      CREATE TABLE milestones (id INTEGER PRIMARY KEY, path_id INTEGER NOT NULL REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), title TEXT NOT NULL, completed_day TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT NOT NULL, path_id INTEGER REFERENCES paths(id), goal_id INTEGER REFERENCES goals(id), milestone_id INTEGER REFERENCES milestones(id), due_at TEXT, reminder_at TEXT, completed_day TEXT, deleted_at TEXT, revision INTEGER NOT NULL DEFAULT 1) STRICT;
      CREATE TABLE subtasks (id INTEGER PRIMARY KEY, task_id INTEGER NOT NULL REFERENCES tasks(id), title TEXT NOT NULL, completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1))) STRICT;
      CREATE TABLE activity (id INTEGER PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('task', 'goal', 'milestone', 'recurring')), item_id INTEGER NOT NULL, occurrence TEXT NOT NULL DEFAULT '', path_id INTEGER REFERENCES paths(id), title TEXT NOT NULL, local_day TEXT NOT NULL, happened_at TEXT NOT NULL, UNIQUE (kind, item_id, occurrence)) STRICT;
      INSERT INTO activity (kind, item_id, path_id, title, local_day, happened_at) VALUES ('task', 1, 1, 'Old task', '2026-12-20', '2026-12-20T09:00:00Z');
      PRAGMA application_id = 0x46524447;
      PRAGMA user_version = 1;
    ''');
    db.close();

    final upgraded = Workspace.open(path);
    try {
      expect(
        (upgraded.snapshot(DateTime(2026, 12, 22))['profile'] as Fields)['name'],
        'Alex',
      );
      expect(upgraded.activity().single['title'], 'Old task');
      upgraded.apply('startFocus', {'focus_minutes': 25, 'break_minutes': 5}, DateTime(2026, 12, 22, 9));
      final id = upgraded.focusCycles().single.number('id');
      upgraded.apply('completeFocusPhase', {'id': id}, DateTime(2026, 12, 22, 9, 25));
      expect(upgraded.activity(), hasLength(2));
      expect(
        (upgraded.snapshot(DateTime(2026, 12, 22))['settings']
            as Fields)['launch_mode'],
        'fullscreen',
      );
      upgraded.apply('saveSettings', {'launch_mode': 'maximized'}, DateTime(2026, 12, 22));
      expect(
        (upgraded.snapshot(DateTime(2026, 12, 22))['settings']
            as Fields)['launch_mode'],
        'maximized',
      );
      expect(
        () => upgraded.apply(
          'saveSettings',
          {'launch_mode': 'invalid'},
          DateTime(2026, 12, 22),
        ),
        throwsA(isA<WorkspaceError>()),
      );
    } finally {
      upgraded.close();
    }
  });
}
