// Icarus Pango addition — Apache-2.0
//
// The Win32 caption overlay: always on top, captions click through, the
// recording strip can stop the session.

import 'package:flutter/services.dart';

class OverlayChannel {
  OverlayChannel({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('pango/overlay');

  final MethodChannel _channel;
  void Function(String action)? onAction;

  void listen() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) {
        onAction?.call(call.arguments as String);
      }
    });
  }

  Future<void> show() => _channel.invokeMethod<void>('show');

  Future<void> hide() => _channel.invokeMethod<void>('hide');

  /// Hides or shows the caption window. The recording strip stays visible.
  Future<void> setCaptionsVisible(bool visible) =>
      _channel.invokeMethod<void>('setCaptionsVisible', {'visible': visible});

  Future<void> setStatus(String status) =>
      _channel.invokeMethod<void>('setStatus', {'status': status});

  Future<void> setCaptions(List<String> lines, List<bool> dimmed) =>
      _channel.invokeMethod<void>('setCaptions', {
        'lines': lines,
        'dimmed': dimmed,
      });
}
