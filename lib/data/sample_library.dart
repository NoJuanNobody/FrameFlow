import '../models/master_recording.dart';

/// Sample masters so the library is not empty before the camera is connected.
final sampleMasters = <MasterRecording>[
  MasterRecording(
    id: 'skate-ledge',
    title: 'Skate ledge',
    place: 'Pier 48',
    sourceFps: 240,
    width: 1920,
    height: 1080,
    duration: const Duration(milliseconds: 4200),
    recordedOn: DateTime.utc(2026, 10, 12),
    sample: true,
    savedModes: const {},
  ),
  MasterRecording(
    id: 'cliff-spray',
    title: 'Cliff spray',
    place: 'Point Reyes',
    sourceFps: 120,
    width: 1920,
    height: 1080,
    duration: const Duration(seconds: 8),
    recordedOn: DateTime.utc(2026, 9, 2),
    sample: true,
    savedModes: const {},
  ),
  MasterRecording(
    id: 'night-traffic',
    title: 'Night traffic',
    place: 'Market Street',
    sourceFps: 60,
    width: 3840,
    height: 2160,
    duration: const Duration(seconds: 15),
    recordedOn: DateTime.utc(2026, 8, 19),
    sample: true,
    savedModes: const {},
  ),
];
