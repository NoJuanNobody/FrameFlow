import 'package:flutter/services.dart';

/// Thrown when the current platform cannot perform real subject segmentation
/// (Apple Vision on iOS, ML Kit on Android). Never silently falls back to a
/// center-weighted mask.
class SegmentationUnavailableException implements Exception {
  const SegmentationUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Native subject segmentation pass for the Background blur effect.
abstract class SubjectSegmenter {
  const SubjectSegmenter();

  /// Applies subject-aware background blur to [inputPath] and writes [outputPath].
  /// Throws [SegmentationUnavailableException] if subject segmentation is not
  /// available on this platform or fails to segment.
  Future<String> applyBackgroundBlur({
    required String inputPath,
    required String outputPath,
    double blurRadius = 18.0,
  });
}

class MethodChannelSubjectSegmenter implements SubjectSegmenter {
  const MethodChannelSubjectSegmenter({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.frameflow/segmentation';

  final MethodChannel _channel;

  @override
  Future<String> applyBackgroundBlur({
    required String inputPath,
    required String outputPath,
    double blurRadius = 18.0,
  }) async {
    try {
      final result = await _channel.invokeMethod<String>('applyBackgroundBlur', {
        'inputPath': inputPath,
        'outputPath': outputPath,
        'blurRadius': blurRadius,
      });
      if (result == null || result.isEmpty) {
        throw const SegmentationUnavailableException(
          'Background blur failed: subject segmentation returned no output.',
        );
      }
      return result;
    } on MissingPluginException {
      throw const SegmentationUnavailableException(
        'Background blur requires subject segmentation (Apple Vision on iOS or ML Kit on Android), which is not available on this platform.',
      );
    } on PlatformException catch (error) {
      throw SegmentationUnavailableException(
        error.message ?? 'Subject segmentation failed (${error.code}).',
      );
    }
  }
}
