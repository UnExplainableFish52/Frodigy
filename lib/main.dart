import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/backup.dart';
import 'data/external_api.dart';
import 'data/workspace.dart';
import 'data/workspace_worker.dart';
import 'focus/focus_controller.dart';
import 'platform/windows_bridge.dart';
import 'ui/design.dart';
import 'ui/focus_ui.dart';
import 'ui/journal.dart';
import 'ui/learning_paths.dart';
import 'ui/overview.dart';
import 'ui/progress.dart';
import 'ui/record_editor.dart';
import 'ui/settings.dart';
import 'ui/tasks.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  for (final name in ['Geist', 'SpaceGrotesk', 'SpaceMono']) {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/fonts/$name-OFL.txt'));
    });
  }
  const smokePath = String.fromEnvironment('FRODIGY_DEV_WORKSPACE');
  final signInMode = args.contains('--signin');
  runApp(
    FrodigyApp(
      workspacePath: kDebugMode && smokePath.isNotEmpty ? smokePath : null,
      startFullScreen: signInMode,
    ),
  );
}

class FrodigyApp extends StatelessWidget {
  const FrodigyApp({
    super.key,
    this.workspacePath,
    this.bridge,
    this.startFullScreen = false,
  });

  final String? workspacePath;
  final DesktopBridge? bridge;
  final bool startFullScreen;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Frodigy',
    debugShowCheckedModeBanner: false,
    theme: frodigyTheme(),
    home: _WorkspaceHome(
      path: workspacePath,
      bridge: bridge,
      startFullScreen: startFullScreen,
    ),
  );
}

enum _Page {
  overview('Overview', Icons.dashboard_outlined),
  paths('Learning Paths', Icons.route_outlined),
  tasks('Tasks', Icons.check_circle_outline),
  journal('Journal', Icons.menu_book_outlined),
  progress('Progress', Icons.insights_outlined),
  settings('Settings', Icons.settings_outlined);

  const _Page(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _destinations = [
  _Page.overview,
  _Page.paths,
  _Page.tasks,
  _Page.journal,
  _Page.progress,
];

class _WorkspaceHome extends StatefulWidget {
  const _WorkspaceHome({
    this.path,
    this.bridge,
    this.startFullScreen = false,
  });

  final String? path;
  final DesktopBridge? bridge;
  final bool startFullScreen;

  @override
  State<_WorkspaceHome> createState() => _WorkspaceHomeState();
}

class _WorkspaceHomeState extends State<_WorkspaceHome> {
  late final DesktopBridge _bridge = widget.bridge ?? WindowsDesktopBridge();
  late final FocusController _focus = FocusController(
    bridge: _bridge,
    save: _save,
  );
  WorkspaceWorker? _worker;
  WorkspaceSnapshot? _data;
  String? _resolvedPath;
  String? _agentDir;
  String? _startupError;
  String? _dataNotice;
  StreamSubscription<FileSystemEvent>? _dirWatch;
  Timer? _refreshDebounce;
  bool _refreshing = false;
  bool _restoring = false;
  _Page _page = _Page.overview;
  _Page _previous = _Page.overview;
  int? _openTask;
  int? _openPath;
  int _taskRequest = 0;
  int _pathRequest = 0;
  bool _progressInterrupted = false;
  bool _fullScreen = false;
  bool _exiting = false;
  DateTime _now = DateTime.now();
  Timer? _clock;
  Timer? _toastTimer;
  final _pageFocus = [
    for (final page in _Page.values) FocusNode(debugLabel: page.label),
  ];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
    _wireBridge();
    _openWorkspace();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    if (widget.startFullScreen) {
      unawaited(_setFullScreen(true));
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _toastTimer?.cancel();
    _stopWatcher();
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    for (final node in _pageFocus) {
      node.dispose();
    }
    if (_worker case final worker?) unawaited(worker.close());
    super.dispose();
  }

  void _stopWatcher() {
    _refreshDebounce?.cancel();
    _refreshDebounce = null;
    unawaited(_dirWatch?.cancel());
    _dirWatch = null;
  }

  void _startWatcher(String dbPath) {
    _stopWatcher();
    try {
      final dbFile = File(dbPath).absolute;
      final baseName = dbFile.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      _dirWatch = dbFile.parent.watch(events: FileSystemEvent.all).listen(
        (event) {
          if (_restoring) return;
          if (!event.path.toLowerCase().contains(baseName.toLowerCase())) return;
          if (event.path.endsWith('.lock') ||
              event.path.endsWith('.staging') ||
              event.path.endsWith('.restore-old.sqlite')) {
            return;
          }
          _refreshDebounce?.cancel();
          _refreshDebounce = Timer(
            const Duration(milliseconds: 250),
            () => unawaited(_refreshIfExternalChanged()),
          );
        },
        onError: (_) {},
      );
    } catch (_) {
      // Directory watching is a hint only; focus/tick reconciliation remains active.
    }
  }

  Future<void> _refreshIfExternalChanged() async {
    final worker = _worker;
    if (worker == null || _refreshing || _restoring || !mounted) return;
    _refreshing = true;
    try {
      final now = DateTime.now();
      final updated = await worker.refreshIfChanged(now);
      if (updated != null && mounted) {
        setState(() {
          _data = updated;
          _now = now;
        });
        await _focus.syncFromSnapshot(updated);
        await _focus.evaluateReminders(updated);
      }
    } catch (_) {
      // Ignore transient lock/busy contention during concurrent CLI writes.
    } finally {
      _refreshing = false;
    }
  }

  void _onFocusChanged() {
    if (!mounted) return;
    if (_focus.lastToast != null) {
      _toastTimer?.cancel();
      _toastTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) _focus.clearToast();
      });
    }
    setState(() {});
  }

  void _wireBridge() {
    _bridge.setHandlers(
      onSuspend: () => unawaited(_focus.handleSuspend()),
      onResume: () {
        unawaited(_focus.handleResume());
        unawaited(_refreshIfExternalChanged());
        if (_data != null) unawaited(_focus.evaluateReminders(_data!));
      },
      onWindowHidden: () => _focus.setWindowVisible(false),
      onWindowShown: () {
        _focus.setWindowVisible(true);
        unawaited(_refreshIfExternalChanged());
      },
      onExitRequested: () => unawaited(_handleExitRequested()),
    );
  }

  Future<void> _handleExitRequested() async {
    if (_exiting) return;
    _exiting = true;
    try {
      await _focus.interruptForExit();
    } catch (_) {
      // Proceed to close cleanly even if workspace is unavailable.
    } finally {
      await _bridge.confirmExit();
    }
  }

  Future<void> _setFullScreen(bool enabled) async {
    final result = await _bridge.setFullScreen(enabled);
    if (mounted) setState(() => _fullScreen = result);
  }

  Future<void> _applyLaunchMode(String mode) async {
    if (mode == 'fullscreen') {
      await _setFullScreen(true);
    } else {
      await _setFullScreen(false);
      await _bridge.setMaximized();
    }
  }

  Future<void> _openWorkspace() async {
    setState(() => _startupError = null);
    WorkspaceWorker? worker;
    try {
      final resolved = widget.path ?? defaultWorkspacePath();
      worker = await WorkspaceWorker.open(resolved);
      final now = DateTime.now();
      final (snapshot, recovered) = await worker.recoverActiveFocus(now);
      if (!mounted) {
        await worker.close();
        return;
      }
      _resolvedPath = resolved;
      if (widget.path == null) {
        String? documentsPath;
        try {
          documentsPath = await _bridge.getDocumentsPath();
        } catch (_) {}
        if (!mounted) {
          await worker.close();
          return;
        }
        try {
          _agentDir = defaultAgentWorkspaceDir(documentsPath: documentsPath);
          AgentDocs.ensure(
            _agentDir!,
            workspacePath: resolved,
            cliExecutable: _cliHint(),
          );
        } catch (_) {}
      } else {
        try {
          _agentDir = File.fromUri(
            File(resolved).absolute.parent.uri.resolve('agent-workspace'),
          ).path;
        } catch (_) {}
      }
      _focus.setRecoveredCycles(recovered);
      await _bridge.setGracefulExit(true);
      await _bridge.setCloseToTray(
        snapshot.settings.number('close_to_tray') == 1,
      );
      if (!mounted) {
        await worker.close();
        return;
      }
      setState(() {
        _worker = worker;
        _data = snapshot;
        _now = now;
        _dataNotice = worker?.pendingRecoveryNotice;
      });
      _startWatcher(resolved);
      await _applyLaunchMode(
        widget.startFullScreen
            ? 'fullscreen'
            : snapshot.settings.text('launch_mode'),
      );
      await _focus.syncFromSnapshot(snapshot);
      await _focus.evaluateReminders(snapshot);
    } catch (error) {
      await worker?.close();
      if (mounted) setState(() => _startupError = error.toString());
    }
  }

  String _cliHint() {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final candidate = File.fromUri(
        exeDir.uri.resolve('cli/bin/frodigy_cli.exe'),
      );
      if (candidate.existsSync()) return candidate.path;
    } catch (_) {}
    return 'frodigy_cli.exe';
  }

  Future<void> _openFolder(String folderPath) async {
    final dir = Directory(folderPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    if (Platform.isWindows) {
      await Process.run('explorer.exe', [dir.path]);
    }
  }

  Future<void> _openAgentInstructions() async {
    final dbPath = _resolvedPath ?? widget.path ?? '';
    String? agentDir = _agentDir;
    if (agentDir == null || agentDir.isEmpty) {
      String? documentsPath;
      try {
        documentsPath = await _bridge.getDocumentsPath();
      } catch (_) {}
      if (!mounted) return;
      agentDir = defaultAgentWorkspaceDir(documentsPath: documentsPath);
      setState(() => _agentDir = agentDir);
    }
    final files = AgentDocs.ensure(
      agentDir,
      workspacePath: dbPath,
      cliExecutable: _cliHint(),
    );
    if (Platform.isWindows && files.isNotEmpty) {
      await Process.run('explorer.exe', ['/select,${files.first}']);
    }
  }

  Future<BackupMetadata> _createBackup() async {
    final dbPath = _resolvedPath ?? widget.path;
    if (dbPath == null || dbPath.isEmpty) {
      throw const WorkspaceError('Workspace path is unavailable.');
    }
    return BackupService.createBackup(dbPath);
  }

  Future<void> _exportBackup(String backupPath, String destinationPath) async {
    BackupService.exportBackup(backupPath, destinationPath);
  }

  Future<List<BackupMetadata>> _listBackups() async {
    final dbPath = _resolvedPath ?? widget.path;
    if (dbPath == null || dbPath.isEmpty) return const [];
    return BackupService.listBackups(dbPath);
  }

  Future<RestoreResult> _restoreBackup(String backupPath) async {
    final dbPath = _resolvedPath ?? widget.path;
    if (dbPath == null || dbPath.isEmpty) {
      throw const WorkspaceError('Workspace path is unavailable.');
    }
    _restoring = true;
    _stopWatcher();
    WorkspaceWorker? reopened;
    try {
      final result = await BackupService.restoreBackup(
        workspacePath: dbPath,
        backupPath: backupPath,
        closeLiveConnections: () async {
          final current = _worker;
          _worker = null;
          await current?.close();
        },
      );
      reopened = await WorkspaceWorker.open(dbPath);
      final now = DateTime.now();
      final (snapshot, recovered) = await reopened.recoverActiveFocus(now);
      await _bridge.setCloseToTray(
        snapshot.settings.number('close_to_tray') == 1,
      );
      if (mounted) {
        _focus.setRecoveredCycles(recovered);
        setState(() {
          _worker = reopened;
          _data = snapshot;
          _now = now;
          _dataNotice =
              'Backup restored. External agent access has been reset to disabled.';
        });
        await _focus.syncFromSnapshot(snapshot);
        await _focus.evaluateReminders(snapshot);
      } else {
        await reopened.close();
      }
      _startWatcher(dbPath);
      return result;
    } catch (_) {
      if (_worker == null) {
        try {
          reopened = await WorkspaceWorker.open(dbPath);
          final now = DateTime.now();
          final snapshot = await reopened.snapshot(now);
          if (mounted) {
            setState(() {
              _worker = reopened;
              _data = snapshot;
              _now = now;
            });
          } else {
            await reopened.close();
          }
          _startWatcher(dbPath);
        } catch (_) {}
      }
      rethrow;
    } finally {
      _restoring = false;
    }
  }

  Future<void> _tick() async {
    final next = DateTime.now();
    final changedDay = localDay(next) != localDay(_now);
    setState(() => _now = next);
    final worker = _worker;
    if (worker == null || _restoring) return;
    if (changedDay) {
      try {
        final snapshot = await worker.snapshot(next);
        if (mounted) {
          setState(() => _data = snapshot);
          await _focus.evaluateReminders(snapshot);
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
      }
    } else if (_data != null) {
      final externalEnabled =
          _data!.settings.optionalNumber('external_access_enabled') == 1;
      if (externalEnabled) {
        await _refreshIfExternalChanged();
      }
      if (_data != null) unawaited(_focus.evaluateReminders(_data!));
    }
  }

  Future<void> _save(String command, Fields fields) async {
    final now = DateTime.now();
    final snapshot = await _worker!.apply(command, fields, now);
    if (mounted) {
      setState(() {
        _data = snapshot;
        _now = now;
      });
      await _focus.syncFromSnapshot(snapshot);
    }
  }

  Future<void> _startFocus({
    int? pathId,
    int? goalId,
    int? taskId,
    String? label,
  }) async {
    if (_data == null) return;
    if (_focus.isActive) {
      await _openFocusPanel();
      return;
    }
    try {
      await _focus.start(
        pathId: pathId,
        goalId: goalId,
        taskId: taskId,
        label: label,
        snapshot: _data!,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _openFocusPanel() async {
    if (_data == null) return;
    await showFocusDialog(
      context,
      focus: _focus,
      data: _data!,
      onStart: _startFocus,
    );
  }

  void _navigate(_Page page, {int? task, int? path, bool interrupted = false}) {
    setState(() {
      if (page == _Page.settings && _page != _Page.settings) _previous = _page;
      if (task != null) {
        _openTask = task;
        _taskRequest++;
      }
      if (path != null) {
        _openPath = path;
        _pathRequest++;
      }
      if (page == _Page.progress) {
        _progressInterrupted = interrupted;
      }
      _page = page;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pageFocus[page.index].requestFocus();
    });
  }

  void _newTask() => editTask(context, _data!, _save);

  void _editProfile() => editRecord(
    context,
    title: 'Edit profile',
    initial: _data!.profile,
    fields: (_) => const [
      EditField('name', 'Preferred name'),
      EditField('birth_day', 'Date of birth', hint: 'YYYY-MM-DD'),
    ],
    save: (fields) => _save('saveProfile', fields),
  );

  Future<void> _search() async {
    final result = await showDialog<_Command>(
      context: context,
      builder: (context) => _CommandPalette(data: _data!),
    );
    if (!mounted || result == null) return;
    if (result.isFocus) {
      if (_focus.isActive) {
        await _openFocusPanel();
      } else {
        await _startFocus();
      }
    } else if (result.page == null) {
      _newTask();
    } else {
      _navigate(result.page!, task: result.task, path: result.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            child: Panel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FrodigyLogo(size: 32, framed: true),
                      SizedBox(width: 12),
                      Text('Frodigy', style: TextStyle(fontFamily: 'Space Grotesk', fontSize: 20, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(_startupError ?? 'Opening the local workspace…'),
                  if (_startupError != null)
                    OutlinedButton(
                      onPressed: _openWorkspace,
                      child: const Text('Retry'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final pages = [
      OverviewPage(
        data: data,
        now: _now,
        save: _save,
        openTask: (id) => _navigate(_Page.tasks, task: id),
        openPaths: () => _navigate(_Page.paths),
        openSettings: () => _navigate(_Page.settings),
        openProgress: () => _navigate(_Page.progress),
        startFocus: _startFocus,
      ),
      LearningPathsPage(
        data: data,
        now: _now,
        save: _save,
        openPathId: _openPath,
        navigationRequest: _pathRequest,
      ),
      TasksPage(
        data: data,
        now: _now,
        save: _save,
        openTaskId: _openTask,
        navigationRequest: _taskRequest,
        startFocusOnTask: (task) => _startFocus(
          pathId: task.optionalNumber('path_id'),
          goalId: task.optionalNumber('goal_id'),
          taskId: task.number('id'),
          label: task.text('title'),
        ),
      ),
      JournalPage(data: data, now: _now, save: _save),
      ProgressPage(
        key: ValueKey('progress-$_progressInterrupted'),
        data: data,
        now: _now,
        initialFocusSection: _progressInterrupted,
      ),
      SettingsPage(
        data: data,
        now: _now,
        workspacePath: _resolvedPath ?? widget.path ?? '',
        agentWorkspacePath: _agentDir ?? '',
        previousLabel: _previous.label,
        onBack: () => _navigate(_previous),
        save: _save,
        editProfile: _editProfile,
        bridge: _bridge,
        focus: _focus,
        onLaunchModeChanged: _applyLaunchMode,
        onOpenFolder: _openFolder,
        onOpenAgentDocs: _openAgentInstructions,
        onCreateBackup: _createBackup,
        onExportBackup: _exportBackup,
        onListBackups: _listBackups,
        onRestoreBackup: _restoreBackup,
      ),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newTask,
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          control: true,
          shift: true,
        ): () => _focus.isActive ? _openFocusPanel() : _startFocus(),
        const SingleActivator(LogicalKeyboardKey.f11): () =>
            _setFullScreen(!_fullScreen),
        const SingleActivator(LogicalKeyboardKey.keyW, control: true): () =>
            unawaited(_bridge.minimizeOrHideToTray()),
        const SingleActivator(LogicalKeyboardKey.keyQ, control: true): () =>
            unawaited(_handleExitRequested()),
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _navigate(_Page.overview),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _navigate(_Page.paths),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _navigate(_Page.tasks),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _navigate(_Page.journal),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            _navigate(_Page.progress),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Stack(
            children: [
              Column(
                children: [
                  _Header(
                    page: _page,
                    navigate: _navigate,
                    search: _search,
                    newTask: _newTask,
                    focus: _focus,
                    defaultFocusMinutes: data.settings.number('focus_minutes'),
                    onStartFocus: () => _startFocus(),
                    onOpenFocus: _openFocusPanel,
                    fullScreen: _fullScreen,
                    onExitFullScreen: () async {
                      await _setFullScreen(false);
                      await _bridge.setMaximized();
                    },
                  ),
                  if (_dataNotice case final notice?)
                    Material(
                      color: FrodigyColors.raised,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.restore,
                              size: 16,
                              color: FrodigyColors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(notice)),
                            IconButton(
                              tooltip: 'Dismiss notice',
                              onPressed: () =>
                                  setState(() => _dataNotice = null),
                              icon: const Icon(Icons.close, size: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_focus.recoveryNotice case final notice?)
                    Material(
                      color: FrodigyColors.raised,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline,
                              size: 16,
                              color: FrodigyColors.warning,
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: Text(notice)),
                            TextButton(
                              onPressed: () {
                                _focus.clearRecoveryNotice();
                                _navigate(_Page.progress, interrupted: true);
                              },
                              child: const Text('View in Progress'),
                            ),
                            IconButton(
                              tooltip: 'Dismiss notice',
                              onPressed: _focus.clearRecoveryNotice,
                              icon: const Icon(Icons.close, size: 16),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: _page.index,
                      sizing: StackFit.expand,
                      children: [
                        for (final (index, page) in pages.indexed)
                          ExcludeFocus(
                            excluding: index != _page.index,
                            child: Focus(
                              focusNode: _pageFocus[index],
                              skipTraversal: true,
                              child: SingleChildScrollView(
                                key: PageStorageKey(index),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.all(
                                        MediaQuery.sizeOf(context).width < 808
                                            ? 16
                                            : 24,
                                      ),
                                      child: page,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_focus.hasFreshToast && _focus.lastToast != null)
                Positioned(
                  right: 20,
                  bottom: 20,
                  child: IgnorePointer(
                    child: Semantics(
                      liveRegion: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: FrodigyColors.raised,
                          border: Border.all(color: FrodigyColors.border),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.timer_outlined,
                                size: 16,
                                color: FrodigyColors.primary,
                              ),
                              const SizedBox(width: 8),
                              Text(_focus.lastToast!),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.page,
    required this.navigate,
    required this.search,
    required this.newTask,
    required this.focus,
    required this.defaultFocusMinutes,
    required this.onStartFocus,
    required this.onOpenFocus,
    required this.fullScreen,
    required this.onExitFullScreen,
  });

  final _Page page;
  final ValueChanged<_Page> navigate;
  final VoidCallback search;
  final VoidCallback newTask;
  final FocusController focus;
  final int defaultFocusMinutes;
  final VoidCallback onStartFocus;
  final VoidCallback onOpenFocus;
  final bool fullScreen;
  final VoidCallback onExitFullScreen;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: FrodigyColors.panel,
      border: Border(bottom: BorderSide(color: FrodigyColors.border)),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1400),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: LayoutBuilder(
            builder: (context, space) {
              final scale = MediaQuery.textScalerOf(context);
              final label = Theme.of(context).textTheme.labelLarge!;
              double textWidth(String text, TextStyle style) {
                final painter = TextPainter(
                  text: TextSpan(text: text, style: style),
                  textDirection: Directionality.of(context),
                  textScaler: scale,
                  maxLines: 1,
                )..layout();
                final width = painter.width;
                painter.dispose();
                return width;
              }

              final wordmarkWidth = 48 + textWidth('Frodigy', heading(16, 22));
              final navigationWidth = _destinations.fold<double>(
                wordmarkWidth,
                (width, page) => width + 42 + textWidth(page.label, label),
              );
              const iconWidth = 48.0;
              const focusButtonReserve = 128.0;
              const actionSpacing = 40.0;
              final exitFullReserve = fullScreen
                  ? 40 + textWidth('Exit full screen', label)
                  : 0.0;
              final compact =
                  space.maxWidth < 760 ||
                  navigationWidth +
                          3 * iconWidth +
                          focusButtonReserve +
                          (fullScreen ? iconWidth : 0.0) +
                          actionSpacing >
                      space.maxWidth;
              final wide =
                  space.maxWidth >= 1100 &&
                  navigationWidth +
                          focusButtonReserve +
                          exitFullReserve +
                          iconWidth +
                          actionSpacing +
                          72 +
                          2 * iconWidth +
                          textWidth('Search or jump', label) +
                          textWidth('New task', label) <=
                      space.maxWidth;
              final wordmark = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FrodigyLogo(size: 26),
                  const SizedBox(width: 8),
                  Flexible(child: Text('Frodigy', style: heading(16, 22))),
                ],
              );
              final searchButton = wide
                  ? OutlinedButton.icon(
                      onPressed: search,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: FrodigyColors.input,
                        foregroundColor: FrodigyColors.muted,
                      ),
                      icon: const Icon(Icons.search, size: 16),
                      label: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Search or jump'),
                          SizedBox(width: 8),
                          KeyCap('Ctrl+K'),
                        ],
                      ),
                    )
                  : IconButton(
                      onPressed: search,
                      tooltip: 'Search or jump (Ctrl+K)',
                      icon: const Icon(Icons.search, size: 18),
                    );
              final taskButton = wide
                  ? FilledButton.icon(
                      onPressed: newTask,
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('New task'),
                    )
                  : IconButton(
                      onPressed: newTask,
                      tooltip: 'New task (Ctrl+N)',
                      icon: const Icon(Icons.add, size: 18),
                    );
              final focusButton = FocusShellButton(
                focus: focus,
                defaultMinutes: defaultFocusMinutes,
                onStartDefault: onStartFocus,
                onOpenPanel: onOpenFocus,
              );
              final settings = IconButton(
                onPressed: () => navigate(_Page.settings),
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined, size: 18),
              );
              final exitFull = fullScreen
                  ? (wide
                        ? OutlinedButton.icon(
                            onPressed: onExitFullScreen,
                            icon: const Icon(Icons.fullscreen_exit, size: 16),
                            label: const Text('Exit full screen'),
                          )
                        : IconButton(
                            onPressed: onExitFullScreen,
                            tooltip: 'Exit full screen (F11)',
                            icon: const Icon(Icons.fullscreen_exit, size: 18),
                          ))
                  : null;
              if (compact) {
                return Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    wordmark,
                    PopupMenuButton<_Page>(
                      tooltip: 'Primary navigation',
                      onSelected: navigate,
                      itemBuilder: (context) => [
                        for (final destination in _destinations)
                          PopupMenuItem(
                            value: destination,
                            child: Text(destination.label),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text('${page.label} ▾'),
                      ),
                    ),
                    searchButton,
                    taskButton,
                    focusButton,
                    ?exitFull,
                    settings,
                  ],
                );
              }
              return Row(
                children: [
                  wordmark,
                  const SizedBox(width: 16),
                  for (final destination in _destinations)
                    Semantics(
                      selected: destination == page,
                      child: TextButton.icon(
                        onPressed: () => navigate(destination),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(32, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          foregroundColor: destination == page
                              ? FrodigyColors.primary
                              : FrodigyColors.muted,
                          backgroundColor: destination == page
                              ? FrodigyColors.raised
                              : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: Icon(destination.icon, size: 18),
                        label: Text(destination.label),
                      ),
                    ),
                  const Spacer(),
                  searchButton,
                  const SizedBox(width: 8),
                  taskButton,
                  const SizedBox(width: 8),
                  focusButton,
                  if (exitFull != null) ...[
                    const SizedBox(width: 8),
                    exitFull,
                  ],
                  settings,
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _Command {
  const _Command(
    this.title,
    this.page, {
    this.task,
    this.path,
    this.isFocus = false,
  });

  final String title;
  final _Page? page;
  final int? task;
  final int? path;
  final bool isFocus;
}

class _CommandPalette extends StatefulWidget {
  const _CommandPalette({required this.data});
  final WorkspaceSnapshot data;

  @override
  State<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<_CommandPalette> {
  String _query = '';
  int _selected = 0;

  List<_Command> get _results => [
    for (final page in _Page.values) _Command(page.label, page),
    const _Command('New task', null),
    const _Command('Start focus timer', null, isFocus: true),
    if (_query.isNotEmpty) ...[
      for (final task in widget.data.tasks)
        _Command(task.text('title'), _Page.tasks, task: task.number('id')),
      for (final goal in widget.data.goals)
        _Command(goal.text('title'), _Page.paths, path: goal.number('path_id')),
    ],
  ].where((item) => item.title.toLowerCase().contains(_query)).take(9).toList();

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () {
          if (_selected < results.length - 1) setState(() => _selected++);
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp): () {
          if (_selected > 0) setState(() => _selected--);
        },
      },
      child: AlertDialog(
        title: const Text('Search or jump'),
        constraints: const BoxConstraints(maxWidth: 560),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Search commands, tasks, or goals',
                ),
                onChanged: (value) => setState(() {
                  _query = value.trim().toLowerCase();
                  _selected = 0;
                }),
                onSubmitted: (_) {
                  if (results.isNotEmpty) {
                    Navigator.pop(context, results[_selected]);
                  }
                },
              ),
              if (results.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('No matching commands or records'),
                ),
              for (final (index, command) in results.indexed)
                ListTile(
                  dense: true,
                  selected: index == _selected,
                  selectedTileColor: FrodigyColors.raised,
                  title: Text(command.title),
                  onTap: () => Navigator.pop(context, command),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
