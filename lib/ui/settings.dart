import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/backup.dart';
import '../data/external_api.dart';
import '../data/workspace.dart';
import '../data/workspace_worker.dart';
import '../focus/focus_controller.dart';
import '../platform/windows_bridge.dart';
import 'design.dart';
import 'record_editor.dart';

enum _SettingsSection {
  personalization('Personalization', Icons.person_outline),
  focus('Focus Sessions', Icons.timer_outlined),
  windows('Windows Integration', Icons.desktop_windows_outlined),
  data('Data Management', Icons.storage_outlined),
  shortcuts('Keyboard Shortcuts', Icons.keyboard_outlined),
  about('About Frodigy', Icons.info_outline);

  const _SettingsSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.data,
    required this.now,
    required this.workspacePath,
    this.agentWorkspacePath = '',
    required this.previousLabel,
    required this.onBack,
    required this.save,
    required this.editProfile,
    required this.bridge,
    required this.focus,
    this.onLaunchModeChanged,
    this.onOpenFolder,
    this.onOpenAgentDocs,
    this.onCreateBackup,
    this.onExportBackup,
    this.onListBackups,
    this.onRestoreBackup,
  });

  final WorkspaceSnapshot data;
  final DateTime now;
  final String workspacePath;
  final String agentWorkspacePath;
  final String previousLabel;
  final VoidCallback onBack;
  final SaveRecord save;
  final VoidCallback editProfile;
  final DesktopBridge bridge;
  final FocusController focus;
  final Future<void> Function(String mode)? onLaunchModeChanged;
  final Future<void> Function(String folderPath)? onOpenFolder;
  final Future<void> Function()? onOpenAgentDocs;
  final Future<BackupMetadata> Function()? onCreateBackup;
  final Future<void> Function(String backupPath, String destinationPath)?
  onExportBackup;
  final Future<List<BackupMetadata>> Function()? onListBackups;
  final Future<RestoreResult> Function(String backupPath)? onRestoreBackup;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  _SettingsSection _section = _SettingsSection.personalization;
  late final TextEditingController _focusMinutes;
  late final TextEditingController _breakMinutes;
  String? _focusMessage;
  bool _focusError = false;
  bool _savingFocus = false;

  bool _launchAtSignIn = false;
  bool _loadingSignIn = true;
  String? _windowsMessage;
  bool _windowsError = false;

  List<BackupMetadata> _backups = const [];
  bool _loadingBackups = false;
  bool _dataBusy = false;
  String? _dataMessage;
  bool _dataError = false;

  @override
  void initState() {
    super.initState();
    _focusMinutes = TextEditingController(
      text: widget.data.settings.number('focus_minutes').toString(),
    );
    _breakMinutes = TextEditingController(
      text: widget.data.settings.number('break_minutes').toString(),
    );
    _loadSignInState();
    _refreshBackups();
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.settings['focus_minutes'] !=
        widget.data.settings['focus_minutes']) {
      _focusMinutes.text =
          widget.data.settings.number('focus_minutes').toString();
    }
    if (oldWidget.data.settings['break_minutes'] !=
        widget.data.settings['break_minutes']) {
      _breakMinutes.text =
          widget.data.settings.number('break_minutes').toString();
    }
  }

  @override
  void dispose() {
    _focusMinutes.dispose();
    _breakMinutes.dispose();
    super.dispose();
  }

  Future<void> _loadSignInState() async {
    final enabled = await widget.bridge.getLaunchAtSignIn();
    if (mounted) {
      setState(() {
        _launchAtSignIn = enabled;
        _loadingSignIn = false;
      });
    }
  }

  Future<void> _refreshBackups() async {
    final loader = widget.onListBackups;
    if (loader == null) return;
    setState(() => _loadingBackups = true);
    try {
      final list = await loader();
      if (mounted) {
        setState(() {
          _backups = list;
          _loadingBackups = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingBackups = false);
    }
  }

  Future<void> _saveFocusDefaults() async {
    final focus = int.tryParse(_focusMinutes.text.trim());
    final brk = int.tryParse(_breakMinutes.text.trim());
    if (focus == null || focus < 1 || focus > 240) {
      setState(() {
        _focusError = true;
        _focusMessage = 'Enter a focus length from 1 to 240 minutes.';
      });
      return;
    }
    if (brk == null || brk < 1 || brk > 120) {
      setState(() {
        _focusError = true;
        _focusMessage = 'Enter a break length from 1 to 120 minutes.';
      });
      return;
    }
    setState(() {
      _savingFocus = true;
      _focusMessage = null;
      _focusError = false;
    });
    try {
      await widget.save('saveSettings', {
        'focus_minutes': focus,
        'break_minutes': brk,
      });
      if (mounted) {
        setState(() {
          _savingFocus = false;
          _focusMessage = 'Saved. Changes apply to the next cycle.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _savingFocus = false;
          _focusError = true;
          _focusMessage = error.toString();
        });
      }
    }
  }

  Future<void> _toggleCloseToTray(bool value) async {
    setState(() {
      _windowsMessage = null;
      _windowsError = false;
    });
    try {
      final applied = await widget.bridge.setCloseToTray(value);
      if (value && !applied) {
        setState(() {
          _windowsError = true;
          _windowsMessage = 'Windows could not register the system tray icon.';
        });
        return;
      }
      await widget.save('saveSettings', {'close_to_tray': value ? 1 : 0});
      if (mounted) {
        setState(() {
          _windowsMessage = value
              ? 'Close to system tray enabled.'
              : 'Closing the window will exit Frodigy.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _windowsError = true;
          _windowsMessage = error.toString();
        });
      }
    }
  }

  Future<void> _toggleReminders(bool value) async {
    try {
      await widget.save('saveSettings', {'reminders_enabled': value ? 1 : 0});
      if (mounted) {
        setState(() {
          _windowsError = false;
          _windowsMessage = value
              ? 'Reminders enabled.'
              : 'Reminders paused.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _windowsError = true;
          _windowsMessage = error.toString();
        });
      }
    }
  }

  Future<void> _toggleSignIn(bool value) async {
    setState(() {
      _windowsMessage = null;
      _windowsError = false;
    });
    final (ok, error) = await widget.bridge.setLaunchAtSignIn(value);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _launchAtSignIn = value;
        _windowsMessage = value
            ? 'Frodigy will launch in full-screen dashboard mode at Windows sign-in.'
            : 'Launch at Windows sign-in disabled.';
      });
    } else {
      setState(() {
        _windowsError = true;
        _windowsMessage = error.isEmpty
            ? 'Windows denied startup registration.'
            : error;
      });
    }
  }

  Future<void> _toggleExternalAccess(bool value) async {
    setState(() {
      _dataMessage = null;
      _dataError = false;
    });
    try {
      await widget.save('saveSettings', {
        'external_access_enabled': value ? 1 : 0,
      });
      if (mounted) {
        setState(() {
          _dataMessage = value
              ? 'External agent CLI access enabled. Only allowlisted reads and validated batches are permitted.'
              : 'External agent CLI access disabled.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _dataError = true;
          _dataMessage = error.toString();
        });
      }
    }
  }

  Future<void> _createBackup() async {
    final action = widget.onCreateBackup;
    if (action == null || _dataBusy) return;
    setState(() {
      _dataBusy = true;
      _dataError = false;
      _dataMessage = 'Creating verified backup snapshot…';
    });
    try {
      final meta = await action();
      await _refreshBackups();
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataMessage =
              'Backup created and verified: ${meta.fileName} (${_formatBytes(meta.sizeBytes)}, v${meta.schemaVersion}).';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataError = true;
          _dataMessage = error.toString();
        });
      }
    }
  }

  Future<void> _promptExportBackup(BackupMetadata? selected) async {
    final exporter = widget.onExportBackup;
    if (exporter == null || _dataBusy) return;
    final backup = selected ?? _backups.firstOrNull;
    if (backup == null) {
      setState(() {
        _dataError = true;
        _dataMessage = 'Create a backup first before exporting.';
      });
      return;
    }
    final defaultDest = File.fromUri(
      Directory(
        widget.agentWorkspacePath.isNotEmpty
            ? widget.agentWorkspacePath
            : File(widget.workspacePath).parent.path,
      ).uri.resolve(backup.fileName),
    ).path;
    final destination = await showDialog<String>(
      context: context,
      builder: (context) => _ExportBackupDialog(initialPath: defaultDest),
    );
    if (destination == null || destination.isEmpty || !mounted) return;
    setState(() {
      _dataBusy = true;
      _dataError = false;
      _dataMessage = 'Exporting verified copy…';
    });
    try {
      await exporter(backup.path, destination);
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataMessage = 'Exported verified backup copy to $destination.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataError = true;
          _dataMessage = error.toString();
        });
      }
    }
  }

  Future<void> _promptRestoreBackup([BackupMetadata? preselected]) async {
    final restorer = widget.onRestoreBackup;
    if (restorer == null || _dataBusy) return;

    if (widget.focus.isActive) {
      final cancelTimer = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Focus session active'),
          constraints: const BoxConstraints(maxWidth: 460),
          content: const Text(
            'Wait for the active focus cycle to finish or cancel it explicitly before restoring a backup.',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep focusing'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: FrodigyColors.danger,
                foregroundColor: FrodigyColors.onDanger,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Cancel session & continue'),
            ),
          ],
        ),
      );
      if (cancelTimer != true || !mounted) return;
      try {
        await widget.focus.cancelCurrent();
      } catch (error) {
        if (mounted) {
          setState(() {
            _dataError = true;
            _dataMessage = error.toString();
          });
        }
        return;
      }
    }

    if (!mounted) return;
    String? chosenPath = preselected?.path ?? _backups.firstOrNull?.path;
    if (preselected == null) {
      chosenPath = await showDialog<String>(
        context: context,
        builder: (context) => _ChooseBackupDialog(
          initialPath: chosenPath ?? '',
          backups: _backups,
          formatBytes: _formatBytes,
        ),
      );
    }
    if (chosenPath == null || chosenPath.isEmpty || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Restore backup?'),
        constraints: const BoxConstraints(maxWidth: 500),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Frodigy will verify the selected backup, save a pre-restore safety snapshot of your current data, replace the workspace, rotate workspace_generation, and reset external agent access to disabled.',
            ),
            const SizedBox(height: 10),
            SelectableText(chosenPath!, style: mono),
          ],
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: FrodigyColors.warning,
              foregroundColor: FrodigyColors.onWarning,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore backup'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _dataBusy = true;
      _dataError = false;
      _dataMessage = 'Validating and restoring backup under exclusive lock…';
    });
    try {
      final result = await restorer(chosenPath);
      await _refreshBackups();
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataMessage =
              'Restore succeeded (migrated from v${result.migratedFromVersion}). External access was reset to disabled. Safety snapshot saved.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _dataBusy = false;
          _dataError = true;
          _dataMessage = error.toString();
        });
      }
    }
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }

  Widget _personalization() {
    final name = widget.data.profile.text('name');
    final birthday = widget.data.profile.text('birth_day');
    String? lifeDayText;
    if (birthday.isNotEmpty) {
      try {
        final days =
            calendarDay(localDay(widget.now))
                .difference(calendarDay(birthday))
                .inDays +
            1;
        lifeDayText = 'Day $days';
      } catch (_) {}
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(
            'Personalization',
            action: OutlinedButton(
              onPressed: widget.editProfile,
              child: const Text('Edit profile'),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _ReadOnlyField(
                label: 'Preferred name',
                value: name.isEmpty ? 'Unset' : name,
              ),
              _ReadOnlyField(
                label: 'Date of birth (Day 1)',
                value: birthday.isEmpty
                    ? 'Unset'
                    : '$birthday${lifeDayText != null ? ' ($lifeDayText)' : ''}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _focusSection() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PanelHeading('Focus Sessions'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 148,
              child: TextField(
                controller: _focusMinutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Focus (min)'),
              ),
            ),
            SizedBox(
              width: 148,
              child: TextField(
                controller: _breakMinutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Break (min)'),
              ),
            ),
            FilledButton(
              onPressed: _savingFocus ? null : _saveFocusDefaults,
              child: Text(_savingFocus ? 'Saving…' : 'Save defaults'),
            ),
          ],
        ),
        if (_focusMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _focusMessage!,
            style: TextStyle(
              color: _focusError ? FrodigyColors.danger : FrodigyColors.success,
              fontSize: 12,
            ),
          ),
        ],
      ],
    ),
  );

  Future<void> _setLaunchMode(String mode) async {
    setState(() {
      _windowsMessage = null;
      _windowsError = false;
    });
    try {
      await widget.save('saveSettings', {'launch_mode': mode});
      if (widget.onLaunchModeChanged != null) {
        await widget.onLaunchModeChanged!(mode);
      }
      if (mounted) {
        setState(() {
          _windowsMessage = mode == 'fullscreen'
              ? 'Default launch set to true full screen (no title bar or taskbar).'
              : 'Default launch set to maximized window (title bar and taskbar visible).';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _windowsError = true;
          _windowsMessage = error.toString();
        });
      }
    }
  }

  Widget _windowsSection() {
    final closeToTray = widget.data.settings.number('close_to_tray') == 1;
    final reminders = widget.data.settings.number('reminders_enabled') == 1;
    final launchMode = widget.data.settings.text('launch_mode').isEmpty
        ? 'fullscreen'
        : widget.data.settings.text('launch_mode');
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PanelHeading('Windows Integration'),
          const SizedBox(height: 8),
          Text(
            'Launch window mode',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('True full screen'),
                selected: launchMode == 'fullscreen',
                onSelected: (_) => _setLaunchMode('fullscreen'),
              ),
              ChoiceChip(
                label: const Text('Maximized window'),
                selected: launchMode == 'maximized',
                onSelected: (_) => _setLaunchMode('maximized'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Press F11 anytime to toggle true full screen. Exit full screen returns to a maximized window with the taskbar visible.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Launch at Windows sign-in'),
            subtitle: const Text(
              'Starts Frodigy automatically when you sign in.',
            ),
            value: _launchAtSignIn,
            onChanged: _loadingSignIn ? null : _toggleSignIn,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Close to system tray'),
            subtitle: const Text(
              'Keep timers and reminders running when you close the window.',
            ),
            value: closeToTray,
            onChanged: _toggleCloseToTray,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reminders and phase alerts'),
            subtitle: const Text(
              'Use generic desktop notifications without task or journal text.',
            ),
            value: reminders,
            onChanged: _toggleReminders,
          ),
          if (_windowsMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _windowsMessage!,
              style: TextStyle(
                color: _windowsError
                    ? FrodigyColors.danger
                    : FrodigyColors.success,
                fontSize: 12,
              ),
            ),
          ],
          ListenableBuilder(
            listenable: widget.focus,
            builder: (context, _) {
              if (widget.focus.alerts.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Recent alerts',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.focus.clearAlerts,
                        child: const Text('Clear'),
                      ),
                    ],
                  ),
                  for (final alert in widget.focus.alerts.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${alert.at.hour.toString().padLeft(2, '0')}:'
                        '${alert.at.minute.toString().padLeft(2, '0')} · '
                        '${alert.message}'
                        '${alert.delivered ? '' : ' (in-app)'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _dataSection() {
    final externalEnabled =
        widget.data.settings.optionalNumber('external_access_enabled') == 1;
    final generation = widget.data.settings.text('workspace_generation');
    final privateDir = widget.workspacePath.isEmpty
        ? ''
        : File(widget.workspacePath).parent.path;
    final agentDir = widget.agentWorkspacePath.isNotEmpty
        ? widget.agentWorkspacePath
        : (() {
            try {
              return defaultAgentWorkspaceDir();
            } catch (_) {
              return '';
            }
          })();

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Data Management',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: _dataBusy ? null : _createBackup,
                    icon: const Icon(Icons.backup_outlined, size: 16),
                    label: const Text('Create backup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _dataBusy
                        ? null
                        : () => _promptExportBackup(null),
                    icon: const Icon(Icons.ios_share_outlined, size: 16),
                    label: const Text('Export backup'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _dataBusy ? null : () => _promptRestoreBackup(),
                    icon: const Icon(Icons.restore_outlined, size: 16),
                    label: const Text('Restore backup'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          _PathRow(
            label: 'Private storage (live SQLite & automatic backups)',
            value: widget.workspacePath,
            folderPath: privateDir,
            onOpenFolder: widget.onOpenFolder,
          ),
          const SizedBox(height: 10),
          _PathRow(
            label: 'Agent workspace (discoverable AGENTS.md & schema docs)',
            value: agentDir,
            folderPath: agentDir,
            onOpenFolder: widget.onOpenFolder,
          ),
          if (generation.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Workspace generation: $generation · Schema v${Workspace.schemaVersion}',
              style: mono.copyWith(fontSize: 11, color: FrodigyColors.quiet),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow external agent access (CLI)'),
            subtitle: const Text(
              'Enables validated JSON batch edits and filtered reads via frodigy_cli. Excludes journal text, profile/settings, focus timer transitions, task deletion, and raw SQL. Note: any tool running under your Windows account may technically have filesystem access to Local AppData.',
            ),
            value: externalEnabled,
            onChanged: _dataBusy ? null : _toggleExternalAccess,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: widget.onOpenAgentDocs == null
                  ? null
                  : () async {
                      try {
                        await widget.onOpenAgentDocs!();
                        if (mounted) {
                          setState(() {
                            _dataError = false;
                            _dataMessage =
                                'Generated AGENTS.md and SCHEMA.md in the agent workspace.';
                          });
                        }
                      } catch (error) {
                        if (mounted) {
                          setState(() {
                            _dataError = true;
                            _dataMessage = error.toString();
                          });
                        }
                      }
                    },
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('Open agent instructions'),
            ),
          ),
          if (_dataMessage != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _dataError
                      ? FrodigyColors.dangerContainer
                      : FrodigyColors.row,
                  border: Border.all(
                    color: _dataError
                        ? FrodigyColors.danger
                        : FrodigyColors.border,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    _dataMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      color: _dataError
                          ? FrodigyColors.onDangerContainer
                          : FrodigyColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (_loadingBackups || _backups.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Local backups',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh backups',
                  onPressed: _loadingBackups ? null : _refreshBackups,
                  icon: const Icon(Icons.refresh, size: 16),
                ),
              ],
            ),
            if (_loadingBackups)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            for (final backup in _backups.take(8))
              RowSurface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(backup.fileName, style: mono),
                          Text(
                            'v${backup.schemaVersion} · ${_formatBytes(backup.sizeBytes)} · ${localDay(backup.createdAt.toLocal())}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          TextButton(
                            onPressed: _dataBusy
                                ? null
                                : () => _promptExportBackup(backup),
                            child: const Text('Export'),
                          ),
                          OutlinedButton(
                            onPressed: _dataBusy
                                ? null
                                : () => _promptRestoreBackup(backup),
                            child: const Text('Restore'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _shortcutsSection() => const Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelHeading('Keyboard Shortcuts'),
        SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            _ShortcutRow('Command palette', 'Ctrl+K'),
            _ShortcutRow('Quick task creation', 'Ctrl+N'),
            _ShortcutRow('Start focus or open timer', 'Ctrl+Shift+F'),
            _ShortcutRow('Switch primary views', 'Ctrl+1..5'),
            _ShortcutRow('Save journal or edit form', 'Ctrl+S'),
            _ShortcutRow('Toggle true full screen', 'F11'),
            _ShortcutRow('Minimize or hide to tray', 'Ctrl+W'),
            _ShortcutRow('Quit Frodigy', 'Ctrl+Q'),
          ],
        ),
      ],
    ),
  );

  Widget _aboutSection() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PanelHeading('About Frodigy'),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const FrodigyLogo(size: 48, framed: true),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Frodigy', style: heading(20, 26, tracking: -.2)),
                      const KeyCap('v1.0.0'),
                    ],
                  ),
                  const Text('Prodigy Level of Productivity'),
                  Text(
                    'Offline-first personal productivity and learning workspace for Windows. Schema v${Workspace.schemaVersion}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () =>
              showLicensePage(context: context, applicationName: 'Frodigy'),
          child: const Text('Open-source licenses'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sections = {
      _SettingsSection.personalization: _personalization(),
      _SettingsSection.focus: _focusSection(),
      _SettingsSection.windows: _windowsSection(),
      _SettingsSection.data: _dataSection(),
      _SettingsSection.shortcuts: _shortcutsSection(),
      _SettingsSection.about: _aboutSection(),
    };
    return LayoutBuilder(
      builder: (context, space) {
        final wide = space.maxWidth >= 900;
        final backButton = Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back, size: 16),
            label: Text('Back to ${widget.previousLabel}'),
          ),
        );
        if (!wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              backButton,
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _SettingsSection.values)
                    ChoiceChip(
                      label: Text(s.label),
                      selected: _section == s,
                      onSelected: (_) => setState(() => _section = s),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              sections[_section]!,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            backButton,
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 240,
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const PanelHeading('Settings'),
                        const SizedBox(height: 8),
                        for (final s in _SettingsSection.values)
                          ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            selected: _section == s,
                            selectedTileColor: FrodigyColors.raised,
                            leading: Icon(s.icon, size: 18),
                            title: Text(s.label),
                            onTap: () => setState(() => _section = s),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sections[_section]!,
                      if (_section == _SettingsSection.personalization) ...[
                        const SizedBox(height: 16),
                        LayoutBuilder(
                          builder: (context, right) {
                            if (right.maxWidth >= 740) {
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: _focusSection()),
                                  const SizedBox(width: 16),
                                  Expanded(child: _windowsSection()),
                                ],
                              );
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _focusSection(),
                                const SizedBox(height: 16),
                                _windowsSection(),
                              ],
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  const _ReadOnlyField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 260,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: FrodigyColors.input,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: FrodigyColors.border),
          ),
          child: Text(value),
        ),
      ],
    ),
  );
}

class _PathRow extends StatelessWidget {
  const _PathRow({
    required this.label,
    required this.value,
    required this.folderPath,
    this.onOpenFolder,
  });

  final String label;
  final String value;
  final String folderPath;
  final Future<void> Function(String path)? onOpenFolder;

  @override
  Widget build(BuildContext context) {
    final pathBox = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: FrodigyColors.input,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: FrodigyColors.border),
      ),
      child: SelectableText(value, style: mono),
    );
    final copyButton = IconButton(
      tooltip: 'Copy path',
      onPressed: value.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Path copied.')),
              );
            },
      icon: const Icon(Icons.copy, size: 16),
    );
    final openButton = (onOpenFolder != null && folderPath.isNotEmpty)
        ? OutlinedButton.icon(
            onPressed: () => onOpenFolder!(folderPath),
            icon: const Icon(Icons.folder_open_outlined, size: 16),
            label: const Text('Open folder'),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, space) {
            if (space.maxWidth < 520) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pathBox,
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [copyButton, ?openButton],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: pathBox),
                copyButton,
                ?openButton,
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ExportBackupDialog extends StatefulWidget {
  const _ExportBackupDialog({required this.initialPath});

  final String initialPath;

  @override
  State<_ExportBackupDialog> createState() => _ExportBackupDialogState();
}

class _ExportBackupDialogState extends State<_ExportBackupDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPath,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Export backup copy'),
    constraints: const BoxConstraints(maxWidth: 520),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Note: Backups contain all private productivity data, including journal entries. Choose a local path you trust.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          decoration: const InputDecoration(labelText: 'Destination path'),
        ),
      ],
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Export copy'),
      ),
    ],
  );
}

class _ChooseBackupDialog extends StatefulWidget {
  const _ChooseBackupDialog({
    required this.initialPath,
    required this.backups,
    required this.formatBytes,
  });

  final String initialPath;
  final List<BackupMetadata> backups;
  final String Function(int bytes) formatBytes;

  @override
  State<_ChooseBackupDialog> createState() => _ChooseBackupDialogState();
}

class _ChooseBackupDialogState extends State<_ChooseBackupDialog> {
  late final TextEditingController _pathController = TextEditingController(
    text: widget.initialPath,
  );

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Choose backup to restore'),
    constraints: const BoxConstraints(maxWidth: 520),
    scrollable: true,
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _pathController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Backup SQLite file path',
              hintText: r'C:\...\frodigy-backup-....sqlite',
            ),
          ),
          if (widget.backups.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Available local backups',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            for (final b in widget.backups.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ListTile(
                  dense: true,
                  selected: _pathController.text.trim() == b.path,
                  selectedTileColor: FrodigyColors.raised,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  tileColor: FrodigyColors.row,
                  title: Text(b.fileName, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    'v${b.schemaVersion} · ${widget.formatBytes(b.sizeBytes)}',
                    style: mono,
                  ),
                  onTap: () => setState(() => _pathController.text = b.path),
                ),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _pathController.text.trim()),
        child: const Text('Review restore'),
      ),
    ],
  );
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow(this.label, this.keys);

  final String label;
  final String keys;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 300,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: FrodigyColors.row,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            KeyCap(keys),
          ],
        ),
      ),
    ),
  );
}
