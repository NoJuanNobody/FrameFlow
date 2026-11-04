import 'package:flutter/services.dart';

/// Keeps an encode alive when the phone is backgrounded.
///
/// iOS begins a background task and, on iOS 26, a continued-processing task.
/// Android starts a foreground service with a progress notification.
abstract class ProcessingSession {
  const ProcessingSession();

  Future<void> begin();
  Future<void> update(double fraction, String label);
  Future<void> end();
}

class NoopProcessingSession implements ProcessingSession {
  const NoopProcessingSession();

  @override
  Future<void> begin() async {}

  @override
  Future<void> end() async {}

  @override
  Future<void> update(double fraction, String label) async {}
}

class MethodChannelProcessingSession implements ProcessingSession {
  MethodChannelProcessingSession({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.frameflow/background');

  final MethodChannel _channel;

  @override
  Future<void> begin() => _invoke('begin');

  @override
  Future<void> end() => _invoke('end');

  @override
  Future<void> update(double fraction, String label) {
    return _invoke('progress', {'fraction': fraction, 'label': label});
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Desktop tests and the CLI have no phone channel.
    } on PlatformException {
      // A missing notification permission should not fail the encode.
    }
  }
}
