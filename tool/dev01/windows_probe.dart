import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'storage_probe.dart';

void main(List<String> args) {
  runApp(MaterialApp(home: WindowsProbe(args: args)));
}

class WindowsProbe extends StatefulWidget {
  const WindowsProbe({super.key, required this.args});

  final List<String> args;

  @override
  State<WindowsProbe> createState() => _WindowsProbeState();
}

class _WindowsProbeState extends State<WindowsProbe> {
  static const _windows = MethodChannel('frodigy/windows');
  final _results = <String>[];
  bool _checkingStorage = false;
  bool _checkingTray = false;
  bool _trayReopened = false;
  DateTime? _wallStart;
  int? _awakeStart;

  @override
  void initState() {
    super.initState();
    _windows.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'resume':
          _record('Windows reported resume.');
          if (_awakeStart != null) await _sampleClock();
        case 'suspend':
          _record('Windows reported suspend.');
        case 'trayOpened':
          _trayReopened = true;
          _record('Tray activation reopened the window.');
        case 'trayMenuOpened':
          _record('Windows opened the tray menu.');
        case 'notificationShown':
          _record('Windows reported the notification was shown.');
        case 'notificationTimedOut':
          _record('Windows reported the notification expired.');
      }
    });
  }

  @override
  void dispose() {
    _windows.setMethodCallHandler(null);
    super.dispose();
  }

  void _record(String result) {
    if (mounted) setState(() => _results.add(result));
  }

  Future<void> _checkStorage() async {
    if (widget.args.length != 2) {
      _record('Launch the packaged probe with tool/dev01/run.ps1.');
      return;
    }
    setState(() => _checkingStorage = true);
    try {
      final results = await runStorageProbe(widget.args[0], widget.args[1]);
      for (final result in results) {
        _record(result);
      }
    } catch (error) {
      _record('Storage check failed: $error');
    } finally {
      if (mounted) setState(() => _checkingStorage = false);
    }
  }

  Future<void> _sampleClock() async {
    try {
      final awake = await _windows.invokeMethod<int>('awakeMicroseconds');
      if (awake == null) throw StateError('No Windows awake time returned.');
      final wall = DateTime.now().toUtc();
      final wallStart = _wallStart;
      final awakeStart = _awakeStart;
      if (wallStart == null || awakeStart == null) {
        _wallStart = wall;
        _awakeStart = awake;
        _record(
          'Start captured. Sample again after waiting or waking Windows.',
        );
        return;
      }
      _wallStart = null;
      _awakeStart = null;
      final wallSeconds = wall.difference(wallStart).inMicroseconds / 1000000;
      final awakeSeconds = (awake - awakeStart) / 1000000;
      _record(
        'Elapsed wall time ${wallSeconds.toStringAsFixed(2)} s. '
        'Windows awake time ${awakeSeconds.toStringAsFixed(2)} s.',
      );
    } catch (error) {
      _record('Awake clock check failed: $error');
    }
  }

  Future<void> _checkTray() async {
    setState(() {
      _checkingTray = true;
      _trayReopened = false;
    });
    _record(
      'Look for Frodigy by the taskbar clock or under the hidden icons arrow.',
    );
    try {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final hidden = await _windows.invokeMethod<bool>('hideToTray');
      if (hidden != true) {
        _record('Windows refused to add the tray icon.');
        return;
      }
      _record('Window hidden. Open Frodigy from the tray.');
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      final sent = await _windows.invokeMethod<bool>(
        'showNotification',
        'Windows integration test notification.',
      );
      _record(
        sent == true
            ? 'Windows accepted the notification request.'
            : 'Windows rejected the notification request.',
      );
      await Future<void>.delayed(const Duration(seconds: 15));
      if (mounted && !_trayReopened) {
        await _windows.invokeMethod<void>('openWindow');
        _record('The probe reopened automatically after the tray check.');
      }
    } catch (error) {
      _record('Tray or notification check failed: $error');
    } finally {
      if (mounted) setState(() => _checkingTray = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Frodigy DEV-01')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: _checkingStorage ? null : _checkStorage,
                child: const Text('Check packaged SQLite'),
              ),
              OutlinedButton(
                onPressed: _sampleClock,
                child: Text(
                  _awakeStart == null
                      ? 'Start clock sample'
                      : 'Read elapsed time',
                ),
              ),
              OutlinedButton(
                onPressed: _checkingTray ? null : _checkTray,
                child: const Text('Test tray and notification'),
              ),
              OutlinedButton(
                onPressed: () => _windows.invokeMethod<void>('exit'),
                child: const Text('Exit probe'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SelectableText(_results.join('\n')),
        ],
      ),
    );
  }
}
