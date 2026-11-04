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

/// Capture layer. The scaffold implementation does not open a camera.
///
/// A later platform channel will start an AVFoundation or Camera2 high-speed
/// session and return the master file from [finish]. Until then [finish]
/// returns null and nothing is written to the photo library.
abstract class MasterCapture {
  const MasterCapture();

  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  });

  /// Returns the master file, or null when capture is not connected.
  Future<CapturedMaster?> finish();
}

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
