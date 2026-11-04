import '../capture/master_capture.dart';
import '../derive/sampling.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// One master kept after a take, or a sample shown in the library.
class MasterRecording {
  const MasterRecording({
    required this.id,
    required this.title,
    required this.place,
    required this.sourceFps,
    required this.width,
    required this.height,
    required this.duration,
    required this.recordedOn,
    required this.sample,
    required this.savedModes,
  });

  factory MasterRecording.fromCapture(
    CapturedMaster master, {
    required Set<DeriveMode> savedModes,
    DateTime? recordedOn,
  }) {
    final when = recordedOn ?? DateTime.now();
    final hour = when.hour.toString().padLeft(2, '0');
    final minute = when.minute.toString().padLeft(2, '0');
    return MasterRecording(
      id: '${when.microsecondsSinceEpoch}',
      title: 'Master $hour:$minute',
      place: 'This device',
      sourceFps: master.sourceFps,
      width: master.width,
      height: master.height,
      duration: master.duration,
      recordedOn: when,
      sample: false,
      savedModes: Set.unmodifiable(savedModes),
    );
  }

  final String id;
  final String title;
  final String place;
  final int sourceFps;
  final int width;
  final int height;
  final Duration duration;
  final DateTime recordedOn;
  final bool sample;
  final Set<DeriveMode> savedModes;

  String get resolutionLabel {
    if (height >= 2160) return '4K';
    if (height >= 1080) return '1080p';
    if (height >= 720) return '720p';
    return '$width×$height';
  }

  String get durationLabel {
    final seconds = duration.inMilliseconds / 1000;
    return '${seconds.toStringAsFixed(1)}s';
  }

  String get recordedLabel =>
      '${recordedOn.day} ${_months[recordedOn.month - 1]} ${recordedOn.year}';

  String get subtitle =>
      '$place · $recordedLabel · $resolutionLabel · $sourceFps fps · $durationLabel';
}
