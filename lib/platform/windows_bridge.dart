import 'dart:io';

import 'package:flutter/services.dart';

/// Monotonic clock that excludes Windows sleep and hibernation when native.
abstract interface class AwakeClock {
  Future<int> awakeMicroseconds();
}

/// Platform operations exposed by the Windows runner channel `frodigy/windows`.
abstract interface class DesktopBridge implements AwakeClock {
  void setHandlers({
    void Function()? onSuspend,
    void Function()? onResume,
    void Function()? onWindowHidden,
    void Function()? onWindowShown,
    void Function()? onExitRequested,
    void Function()? onNotificationShown,
    void Function()? onNotificationTimedOut,
  });

  Future<void> setGracefulExit(bool enabled);
  Future<bool> setCloseToTray(bool enabled);
  Future<bool> showNotification(String message);
  Future<String?> getDocumentsPath();
  Future<bool> getLaunchAtSignIn();
  Future<(bool, String)> setLaunchAtSignIn(bool enabled);
  Future<bool> setFullScreen(bool enabled);
  Future<void> setMaximized();
  Future<void> minimizeOrHideToTray();
  Future<void> confirmExit();
}

class StopwatchAwakeClock implements AwakeClock {
  final Stopwatch _stopwatch = Stopwatch()..start();

  @override
  Future<int> awakeMicroseconds() async => _stopwatch.elapsedMicroseconds;
}

class NoopDesktopBridge implements DesktopBridge {
  final StopwatchAwakeClock _clock = StopwatchAwakeClock();

  @override
  Future<int> awakeMicroseconds() => _clock.awakeMicroseconds();

  @override
  void setHandlers({
    void Function()? onSuspend,
    void Function()? onResume,
    void Function()? onWindowHidden,
    void Function()? onWindowShown,
    void Function()? onExitRequested,
    void Function()? onNotificationShown,
    void Function()? onNotificationTimedOut,
  }) {}

  @override
  Future<void> setGracefulExit(bool enabled) async {}

  @override
  Future<bool> setCloseToTray(bool enabled) async => false;

  @override
  Future<bool> showNotification(String message) async => false;

  @override
  Future<String?> getDocumentsPath() async => null;

  @override
  Future<bool> getLaunchAtSignIn() async => false;

  @override
  Future<(bool, String)> setLaunchAtSignIn(bool enabled) async =>
      (false, 'Windows sign-in registration is available on Windows desktop.');

  @override
  Future<bool> setFullScreen(bool enabled) async => enabled;

  @override
  Future<void> setMaximized() async {}

  @override
  Future<void> minimizeOrHideToTray() async {}

  @override
  Future<void> confirmExit() async {}
}

class WindowsDesktopBridge implements DesktopBridge {
  WindowsDesktopBridge() : _fallback = StopwatchAwakeClock();

  static const _channel = MethodChannel('frodigy/windows');
  final StopwatchAwakeClock _fallback;

  @override
  void setHandlers({
    void Function()? onSuspend,
    void Function()? onResume,
    void Function()? onWindowHidden,
    void Function()? onWindowShown,
    void Function()? onExitRequested,
    void Function()? onNotificationShown,
    void Function()? onNotificationTimedOut,
  }) {
    if (!Platform.isWindows) return;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'suspend':
          onSuspend?.call();
        case 'resume':
          onResume?.call();
        case 'windowHidden':
          onWindowHidden?.call();
        case 'windowShown':
        case 'trayOpened':
          onWindowShown?.call();
        case 'exitRequested':
          onExitRequested?.call();
        case 'notificationShown':
          onNotificationShown?.call();
        case 'notificationTimedOut':
          onNotificationTimedOut?.call();
      }
    });
  }

  @override
  Future<int> awakeMicroseconds() async {
    if (!Platform.isWindows) return _fallback.awakeMicroseconds();
    try {
      final value = await _channel.invokeMethod<int>('awakeMicroseconds');
      if (value != null) return value;
    } catch (_) {
      // Fall back to monotonic stopwatch if channel is unavailable in tests.
    }
    return _fallback.awakeMicroseconds();
  }

  @override
  Future<void> setGracefulExit(bool enabled) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<bool>('setGracefulExit', enabled);
    } catch (_) {}
  }

  @override
  Future<bool> setCloseToTray(bool enabled) async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('setCloseToTray', enabled) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> showNotification(String message) async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('showNotification', message) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> getDocumentsPath() async {
    if (!Platform.isWindows) return null;
    try {
      final value = await _channel.invokeMethod<String>('getDocumentsPath');
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    } catch (_) {
      // Fall back to environment variables if channel is unavailable.
    }
    return null;
  }

  @override
  Future<bool> getLaunchAtSignIn() async {
    if (!Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('getLaunchAtSignIn') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<(bool, String)> setLaunchAtSignIn(bool enabled) async {
    if (!Platform.isWindows) {
      return (false, 'Startup registration is only available on Windows.');
    }
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'setLaunchAtSignIn',
        enabled,
      );
      final ok = result?['ok'] == true;
      final error = result?['error'] as String? ?? '';
      return (ok, error);
    } catch (error) {
      return (false, error.toString());
    }
  }

  @override
  Future<bool> setFullScreen(bool enabled) async {
    if (!Platform.isWindows) return enabled;
    try {
      return await _channel.invokeMethod<bool>('setFullScreen', enabled) ??
          enabled;
    } catch (_) {
      return enabled;
    }
  }

  @override
  Future<void> setMaximized() async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setMaximized');
    } catch (_) {}
  }

  @override
  Future<void> minimizeOrHideToTray() async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('minimizeOrHideToTray');
    } catch (_) {}
  }

  @override
  Future<void> confirmExit() async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('confirmExit');
    } catch (_) {}
  }
}
