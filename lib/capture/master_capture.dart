import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A finished high-frame-rate master on disk.
class CapturedMaster {
  const CapturedMaster({
    required this.path,
    required this.sourceFps,
    required this.width,
    required this.height,
    required this.duration,
  });

  final String path;
  final int sourceFps;
  final int width;
  final int height;
  final Duration duration;
}

/// Capture layer for in-app high-frame-rate video recording.
abstract class MasterCapture {
  const MasterCapture();

  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  });

  /// Stops recording and returns the finished master file, or null if not connected.
  Future<CapturedMaster?> finish();
}

/// Native AVFoundation (iOS) and Camera2 (Android) high-fps capture via method channel.
class PlatformMasterCapture implements MasterCapture {
  PlatformMasterCapture({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.frameflow/camera';
  static const previewViewType = 'com.frameflow/camera_preview';

  final MethodChannel _channel;

  /// Configures the camera session and live preview for the requested format.
  Future<void> configure({
    required int sourceFps,
    required int width,
    required int height,
  }) async {
    await _channel.invokeMethod<void>('configure', {
      'fps': sourceFps,
      'width': width,
      'height': height,
    });
  }

  /// Queries the device for supported format IDs (e.g. `720p240`, `1080p120`, `1080p240`, `4k60`).
  Future<List<String>> supportedFormatIds() async {
    final result = await _channel.invokeListMethod<String>('supportedFormats');
    return result ?? const <String>[];
  }

  @override
  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  }) async {
    await _channel.invokeMethod<void>('start', {
      'fps': sourceFps,
      'width': width,
      'height': height,
    });
  }

  @override
  Future<CapturedMaster?> finish() async {
    final raw = await _channel.invokeMapMethod<String, Object?>('finish');
    if (raw == null) return null;
    final path = raw['path'] as String?;
    if (path == null || path.isEmpty) return null;
    return CapturedMaster(
      path: path,
      sourceFps: (raw['sourceFps'] as num?)?.toInt() ?? 30,
      width: (raw['width'] as num?)?.toInt() ?? 1920,
      height: (raw['height'] as num?)?.toInt() ?? 1080,
      duration: Duration(
        milliseconds: (raw['durationMs'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  Future<void> dispose() async {
    try {
      await _channel.invokeMethod<void>('dispose');
    } catch (_) {}
  }
}

/// Returns the native camera capture on iOS/Android, or [PlaceholderCapture] on unsupported platforms.
MasterCapture defaultMasterCapture() {
  if (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
    return PlatformMasterCapture();
  }
  return const PlaceholderCapture();
}

/// Unconnected capture used only when no camera hardware/channel is available.
class PlaceholderCapture implements MasterCapture {
  const PlaceholderCapture();

  @override
  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  }) async {}

  @override
  Future<CapturedMaster?> finish() async => null;
}
