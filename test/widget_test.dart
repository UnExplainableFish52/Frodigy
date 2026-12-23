import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frodigy/data/backup.dart';
import 'package:frodigy/data/workspace.dart';
import 'package:frodigy/data/workspace_worker.dart';
import 'package:frodigy/focus/focus_controller.dart';
import 'package:frodigy/main.dart';
import 'package:frodigy/platform/windows_bridge.dart';
import 'package:frodigy/ui/design.dart';
import 'package:frodigy/ui/journal.dart';
import 'package:frodigy/ui/overview.dart';
import 'package:frodigy/ui/progress.dart';
import 'package:frodigy/ui/settings.dart';
import 'package:frodigy/ui/tasks.dart';

void main() {
  testWidgets(
    'Windows app shell opens its workspace and keeps task detail on resize',
    (tester) async {
      final root = Directory('.dart_tool/workspace-tests')
        ..createSync(recursive: true);
      final scratch = root.createTempSync('shell-');
      final path = File.fromUri(scratch.uri.resolve('database.sqlite')).path;
      addTearDown(() => scratch.deleteSync(recursive: true));
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final previousErrorHandler = FlutterError.onError;
      FlutterErrorDetails? layoutDetails;
      FlutterError.onError = (details) {
        layoutDetails = details;
        previousErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousErrorHandler);

      final store = Workspace.open(path);
      try {
        store.apply('saveTask', {
          'title': 'Prepare for the exam',
        }, DateTime(2026, 12, 22));
      } finally {
        store.close();
      }
      await tester.runAsync(() async {
        await tester.pumpWidget(
          FrodigyApp(workspacePath: path, bridge: NoopDesktopBridge()),
        );
        final ready = find.text('Welcome to Frodigy');
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (ready.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      void verifyLayout(String checkpoint) {
        final error = tester.takeException();
        expect(error, isNull, reason: '$checkpoint\n$layoutDetails');
      }

      try {
        expect(find.text('Welcome to Frodigy'), findsOneWidget);
        verifyLayout('Wide Overview');
        await tester.tap(find.text('Prepare for the exam').first);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Delete task'), findsOneWidget);
        verifyLayout('Wide task detail');
        tester.view.physicalSize = const Size(640, 800);
        await tester.pumpAndSettle();
        expect(find.text('Back to tasks'), findsOneWidget);
        expect(find.byTooltip('Delete task'), findsOneWidget);
        verifyLayout('Compact task detail');
      } finally {
        await tester.runAsync(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
      }
    },
  );

  testWidgets('Daily completion counts overdue work completed today', (
    tester,
  ) async {
    final data = WorkspaceSnapshot({
      'profile': <String, Object?>{},
      'paths': <Fields>[],
      'goals': <Fields>[],
      'tasks': <Fields>[
        {
          'id': 1,
          'title': 'Past deadline completed today',
          'due_at': '2026-12-21T10:00',
          'completed_day': '2026-12-22',
        },
        {
          'id': 2,
          'title': 'Completed ahead of deadline',
          'due_at': '2026-12-22T17:00',
          'completed_day': '2026-12-21',
        },
      ],
      'today_activity': <Fields>[],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: frodigyTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: OverviewPage(
              data: data,
              now: DateTime(2026, 12, 22, 12),
              save: (_, _) async {},
              openTask: (_) {},
              openPaths: () {},
              openSettings: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('1 / 1 completed (100%)'), findsOneWidget);
  });

  testWidgets('Task deletion requires confirmation and allows retry', (
    tester,
  ) async {
    final calls = <String>[];
    var reject = true;
    final data = WorkspaceSnapshot({
      'paths': <Fields>[
        {'id': 1, 'title': 'Default'},
      ],
      'goals': <Fields>[],
      'milestones': <Fields>[],
      'tasks': <Fields>[
        {
          'id': 1,
          'revision': 1,
          'title': 'Finish workbook',
          'reminder_at': '2026-12-22T17:00',
        },
      ],
      'subtasks': <Fields>[],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: frodigyTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: TasksPage(
              data: data,
              now: DateTime(2026, 12, 22, 16),
              openTaskId: 1,
              save: (command, fields) async {
                calls.add('$command:${fields['id']}');
                if (reject) throw const WorkspaceError('Reload the record.');
              },
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Delete task'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Finish workbook”'), findsOneWidget);
    expect(find.text('Its pending reminder will be canceled.'), findsOneWidget);
    expect(find.textContaining('Past activity will remain'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(find.byTooltip('Delete task'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete task'));
    await tester.pumpAndSettle();
    expect(find.text('Reload the record.'), findsOneWidget);
    expect(calls, ['deleteTask:1']);

    reject = false;
    await tester.tap(find.widgetWithText(FilledButton, 'Delete task'));
    await tester.pumpAndSettle();
    expect(find.text('Delete task?'), findsNothing);
    expect(calls, ['deleteTask:1', 'deleteTask:1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Journal retains draft on save failure and supports retry', (
    tester,
  ) async {
    var shouldFail = true;
    final data = WorkspaceSnapshot({
      'profile': <String, Object?>{'birth_day': '2005-07-24'},
      'journal_entries': <Fields>[],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: frodigyTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: JournalPage(
              data: data,
              now: DateTime(2026, 12, 22),
              save: (command, fields) async {
                if (shouldFail) throw const WorkspaceError('Disk busy.');
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('New entry').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Entry title'),
      'Reflection',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Journal notes'),
      'Finished the focus state machine.',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Disk busy.'), findsOneWidget);
    expect(find.text("Couldn't save"), findsOneWidget);
    expect(find.text('Finished the focus state machine.'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Saved locally'), findsOneWidget);
  });

  testWidgets(
    'Progress keeps interrupted focus separate and filters by path',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = WorkspaceSnapshot({
        'paths': <Fields>[
          {'id': 1, 'title': 'Security'},
          {'id': 2, 'title': 'Linux'},
        ],
        'activity': <Fields>[
          {
            'id': 1,
            'kind': 'focus',
            'path_id': 1,
            'title': 'Hardening lab',
            'local_day': '2026-12-22',
          },
          {
            'id': 2,
            'kind': 'task',
            'path_id': 2,
            'title': 'Read man page',
            'local_day': '2026-12-22',
          },
        ],
        'focus_cycles': <Fields>[
          {
            'id': 10,
            'path_id': 1,
            'label': 'Hardening lab',
            'focus_outcome': 'completed',
            'break_outcome': 'interrupted',
            'measured_focus_seconds': 1500,
            'focus_local_day': '2026-12-22',
          },
          {
            'id': 11,
            'path_id': 1,
            'label': 'Interrupted try',
            'focus_outcome': 'interrupted',
            'break_outcome': 'skipped',
            'measured_focus_seconds': 300,
            'started_at': '2026-12-22T10:00:00Z',
          },
        ],
        'focus_daily_seconds': <Fields>[
          {'cycle_id': 10, 'local_day': '2026-12-22', 'seconds': 1500},
          {'cycle_id': 11, 'local_day': '2026-12-22', 'seconds': 300},
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: frodigyTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProgressPage(data: data, now: DateTime(2026, 12, 22)),
            ),
          ),
        ),
      );
      expect(find.text('25m'), findsWidgets);
      expect(find.textContaining('Interrupted focus · 5m'), findsOneWidget);
      expect(find.text('Hardening lab'), findsOneWidget);
      expect(find.text('Read man page'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Linux'));
      await tester.pumpAndSettle();
      expect(find.text('Read man page'), findsOneWidget);
      expect(find.text('Hardening lab'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Settings Data Management handles narrow layout and dialogs without errors',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = NoopDesktopBridge();
      final focus = FocusController(bridge: bridge, save: (_, _) async {});
      addTearDown(focus.dispose);
      final fakeBackup = BackupMetadata(
        path: r'C:\Users\example\AppData\Local\Frodigy\backups\b1.sqlite',
        fileName: 'b1.sqlite',
        sizeBytes: 4096,
        createdAt: DateTime(2026, 12, 22),
        schemaVersion: Workspace.schemaVersion,
        workspaceGeneration: 'gen-1',
      );
      final data = WorkspaceSnapshot({
        'profile': <String, Object?>{},
        'settings': <String, Object?>{
          'focus_minutes': 25,
          'break_minutes': 5,
          'close_to_tray': 0,
          'reminders_enabled': 1,
          'launch_mode': 'fullscreen',
          'external_access_enabled': 0,
          'workspace_generation': 'gen-1',
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: frodigyTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SettingsPage(
                data: data,
                now: DateTime(2026, 12, 22),
                workspacePath:
                    r'C:\Users\example\AppData\Local\Frodigy\frodigy.sqlite',
                agentWorkspacePath:
                    r'C:\Users\example\Documents\Frodigy',
                previousLabel: 'Overview',
                onBack: () {},
                save: (_, _) async {},
                editProfile: () {},
                bridge: bridge,
                focus: focus,
                onOpenFolder: (_) async {},
                onOpenAgentDocs: () async {},
                onCreateBackup: () async => fakeBackup,
                onExportBackup: (_, _) async {},
                onListBackups: () async => [fakeBackup],
                onRestoreBackup: (_) async => RestoreResult(
                  preRestoreBackupPath: fakeBackup.path,
                  newGeneration: 'gen-2',
                  migratedFromVersion: 4,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Data Management'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Export backup'));
      await tester.pumpAndSettle();
      expect(find.text('Export backup copy'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Restore backup'));
      await tester.pumpAndSettle();
      expect(find.text('Choose backup to restore'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Overview commitments handle long path names without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = WorkspaceSnapshot({
        'profile': <String, Object?>{},
        'paths': <Fields>[
          {
            'id': 1,
            'title': 'Enterprise Cybersecurity & Linux Systems Engineering Mastery',
          },
        ],
        'goals': <Fields>[
          {
            'id': 10,
            'path_id': 1,
            'kind': 'recurring',
            'title': 'Daily packet capture review lab',
            'occurrence': '2026-12-22',
            'occurrence_completed': false,
            'effective_interval_days': 1,
          },
        ],
        'tasks': <Fields>[],
        'milestones': <Fields>[],
        'today_activity': <Fields>[],
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: frodigyTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: OverviewPage(
                data: data,
                now: DateTime(2026, 12, 22, 12),
                save: (_, _) async {},
                openTask: (_) {},
                openPaths: () {},
                openSettings: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
