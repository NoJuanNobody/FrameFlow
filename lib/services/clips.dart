import '../derive/planner.dart';

/// A video the pick screen can start from.
class LibraryClip {
  const LibraryClip({
    required this.id,
    required this.duration,
    this.frameRate,
    this.path,
    this.width,
    this.height,
    this.sample = false,
    this.photosSlowMotion = false,
    this.label = '',
    this.probe,
  });

  final String id;
  final Duration duration;
  final int? frameRate;
  final String? path;
  final int? width;
  final int? height;
  final bool sample;
  final bool photosSlowMotion;
  final String label;
  final ClipProbe? probe;

  String get durationLabel {
    final total = duration.inSeconds;
    final minutes = total ~/ 60;
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String get sourceClock {
    final total = duration.inSeconds;
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  String get resolutionLabel {
    final h = height;
    if (h == null || h <= 0) return '';
    return '${h}p';
  }
}

/// Shown when Photos is empty or access is off, so the grid matches the design.
const sampleClips = <LibraryClip>[
  LibraryClip(
    id: 'sample-1',
    duration: Duration(seconds: 12),
    frameRate: 240,
    width: 1920,
    height: 1080,
    sample: true,
    label: 'Skate ledge',
  ),
  LibraryClip(
    id: 'sample-2',
    duration: Duration(seconds: 31),
    width: 1920,
    height: 1080,
    sample: true,
    label: 'Pier',
  ),
  LibraryClip(
    id: 'sample-3',
    duration: Duration(seconds: 8),
    frameRate: 120,
    width: 1920,
    height: 1080,
    sample: true,
    label: 'Cliff',
  ),
  LibraryClip(
    id: 'sample-4',
    duration: Duration(minutes: 1, seconds: 4),
    width: 1280,
    height: 720,
    sample: true,
    label: 'Harbor',
  ),
  LibraryClip(
    id: 'sample-5',
    duration: Duration(seconds: 19),
    frameRate: 240,
    width: 1920,
    height: 1080,
    sample: true,
    label: 'Night ledge',
  ),
  LibraryClip(
    id: 'sample-6',
    duration: Duration(seconds: 45),
    width: 1920,
    height: 1080,
    sample: true,
    label: 'Traffic',
  ),
];
