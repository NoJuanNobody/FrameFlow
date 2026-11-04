import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../derive/planner.dart';
import 'clips.dart';
import 'job_queue.dart';

/// Enough of a derive to start again after the process dies.
class DeriveCheckpoint {
  const DeriveCheckpoint({
    required this.jobs,
    required this.clipId,
    required this.frameRate,
    required this.duration,
    this.sourcePath,
    this.width,
    this.height,
    this.photosSlowMotion = false,
    this.label = '',
    this.sample = false,
  });

  final JobQueue jobs;
  final String clipId;
  final String? sourcePath;
  final int frameRate;
  final Duration duration;
  final int? width;
  final int? height;
  final bool photosSlowMotion;
  final String label;
  final bool sample;

  bool get hasUnfinished => jobs.jobs.any(
    (job) =>
        job.status == JobStatus.paused ||
        job.status == JobStatus.queued ||
        job.status == JobStatus.running,
  );

  LibraryClip toClip() {
    return LibraryClip(
      id: clipId,
      duration: duration,
      frameRate: frameRate,
      path: sourcePath,
      width: width,
      height: height,
      sample: sample,
      photosSlowMotion: photosSlowMotion,
      label: label,
    );
  }

  ClipProbe toProbe() {
    return ClipProbe(
      frameRate: frameRate,
      duration: duration,
      width: width,
      height: height,
      photosSlowMotion: photosSlowMotion,
      frameCount: frameRate <= 0
          ? 0
          : (duration.inMilliseconds * frameRate / 1000).round(),
    );
  }

  DeriveCheckpoint interrupted() {
    return DeriveCheckpoint(
      jobs: resumeAfterInterruption(jobs),
      clipId: clipId,
      sourcePath: sourcePath,
      frameRate: frameRate,
      duration: duration,
      width: width,
      height: height,
      photosSlowMotion: photosSlowMotion,
      label: label,
      sample: sample,
    );
  }

  String encode() => jsonEncode({
    'clipId': clipId,
    'sourcePath': sourcePath,
    'frameRate': frameRate,
    'durationMs': duration.inMilliseconds,
    'width': width,
    'height': height,
    'photosSlowMotion': photosSlowMotion,
    'label': label,
    'sample': sample,
    'jobs': [for (final job in jobs.jobs) job.toJson()],
  });

  factory DeriveCheckpoint.decode(String raw) {
    final json = Map<String, Object?>.from(jsonDecode(raw) as Map);
    return DeriveCheckpoint(
      clipId: json['clipId'] as String? ?? 'clip',
      sourcePath: json['sourcePath'] as String?,
      frameRate: (json['frameRate'] as num?)?.toInt() ?? 30,
      duration: Duration(milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0),
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      photosSlowMotion: json['photosSlowMotion'] as bool? ?? false,
      label: json['label'] as String? ?? '',
      sample: json['sample'] as bool? ?? false,
      jobs: JobQueue(
        jobs: [
          for (final item in json['jobs'] as List? ?? const [])
            VersionJob.fromJson(Map<String, Object?>.from(item as Map)),
        ],
      ),
    );
  }
}

Future<File> _checkpointFile() async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}/derive-checkpoint.json');
}

Future<void> saveDeriveCheckpoint(DeriveCheckpoint checkpoint) async {
  final file = await _checkpointFile();
  await file.parent.create(recursive: true);
  await file.writeAsString(checkpoint.encode());
}

Future<DeriveCheckpoint?> loadDeriveCheckpoint() async {
  try {
    final file = await _checkpointFile();
    if (!file.existsSync()) return null;
    return DeriveCheckpoint.decode(await file.readAsString());
  } catch (_) {
    return null;
  }
}
