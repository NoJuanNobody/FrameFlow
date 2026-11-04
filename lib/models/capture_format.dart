/// A capture format the record screen can ask the device for.
class CaptureFormat {
  const CaptureFormat({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    required this.fps,
    this.supported = true,
  });

  final String id;
  final String name;
  final int width;
  final int height;
  final int fps;
  final bool supported;

  String get caption => '$name · $fps fps';

  String get chipLabel => '$name$fps';
}

const captureFormats = <CaptureFormat>[
  CaptureFormat(
    id: '720p240',
    name: '720p',
    width: 1280,
    height: 720,
    fps: 240,
  ),
  CaptureFormat(
    id: '1080p120',
    name: '1080p',
    width: 1920,
    height: 1080,
    fps: 120,
  ),
  CaptureFormat(
    id: '1080p240',
    name: '1080p',
    width: 1920,
    height: 1080,
    fps: 240,
  ),
  CaptureFormat(id: '4k60', name: '4K', width: 3840, height: 2160, fps: 60),
  CaptureFormat(
    id: '4k240',
    name: '4K',
    width: 3840,
    height: 2160,
    fps: 240,
    supported: false,
  ),
];

const defaultCaptureFormat = CaptureFormat(
  id: '1080p240',
  name: '1080p',
  width: 1920,
  height: 1080,
  fps: 240,
);
