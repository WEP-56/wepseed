import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridge between Flutter desktop chrome and native Win32 DWM frameless window.
class WindowsWindow {
  WindowsWindow._() {
    if (isDesktopWindows) {
      _channel.setMethodCallHandler(_handleCall);
      unawaited(_syncMaximized());
    }
  }

  static final WindowsWindow instance = WindowsWindow._();

  static const _channel = MethodChannel('wepseed/window');

  static bool get isDesktopWindows => !kIsWeb && Platform.isWindows;

  final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);

  Future<void> _handleCall(MethodCall call) async {
    if (call.method == 'onMaximizeChanged' && call.arguments is bool) {
      isMaximized.value = call.arguments as bool;
    }
  }

  Future<void> _syncMaximized() async {
    try {
      final result = await _channel.invokeMethod<bool>('isMaximized');
      if (result != null) isMaximized.value = result;
    } catch (_) {}
  }

  Future<void> startDrag() async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  Future<void> startResizeTop() async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('startResizeTop');
    } catch (_) {}
  }

  Future<void> minimize() async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  Future<void> toggleMaximize() async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('toggleMaximize');
    } catch (_) {}
  }

  Future<void> close() async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  Future<void> setDarkMode(bool dark) async {
    if (!isDesktopWindows) return;
    try {
      await _channel.invokeMethod<void>('setDarkMode', dark);
    } catch (_) {}
  }
}
