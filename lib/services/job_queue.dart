import 'dart:convert';
import 'dart:io';

import '../derive/sampling.dart';

enum JobStatus { queued, running, done, failed, paused }

class VersionJob {
  VersionJob({
    required this.mode,
    this.status = JobStatus.queued,
    this.progress = 0,
    this.message,
    this.outputPath,
  });

  final DeriveMode mode;
  JobStatus status;
  double progress;
  String? message;
  String? outputPath;

  Map<String, Object?> toJson() => {
    'mode': mode.wireName,
    'status': status.name,
    'progress': progress,
    'message': message,
    'outputPath': outputPath,
  };

  factory VersionJob.fromJson(Map<String, Object?> json) {
    return VersionJob(
      mode: deriveModeFromName(json['mode'] as String),
      status: JobStatus.values.byName(json['status'] as String? ?? 'queued'),
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      message: json['message'] as String?,
      outputPath: json['outputPath'] as String?,
    );
  }
}

/// One source, four restartable versions. A version that did not finish
/// comes back as paused so the Creating screen can say "Paused — tap to continue".
class JobQueue {
  JobQueue({List<VersionJob>? jobs})
    : jobs = jobs ?? [for (final mode in allDeriveModes) VersionJob(mode: mode)];

  final List<VersionJob> jobs;

  bool get paused => jobs.any((job) => job.status == JobStatus.paused);

  void markRunning(DeriveMode mode) {
    final job = _job(mode);
    job.status = JobStatus.running;
    job.progress = 0;
    job.message = null;
  }

  void setProgress(DeriveMode mode, double value) {
    final job = _job(mode);
    if (value < 0) {
      job.progress = 0;
    } else if (value > 1) {
      job.progress = 1;
    } else {
      job.progress = value;
    }
  }

  void markDone(DeriveMode mode, String? path) {
    final job = _job(mode);
    job.status = JobStatus.done;
    job.progress = 1;
    job.outputPath = path;
  }

  void markFailed(DeriveMode mode, String message) {
    final job = _job(mode);
    job.status = JobStatus.failed;
    job.message = message;
  }

  void pauseUnfinished() {
    for (final job in jobs) {
      if (job.status == JobStatus.running || job.status == JobStatus.queued) {
        job.status = JobStatus.paused;
        job.message = 'Paused — tap to continue';
      }
    }
  }

  List<VersionJob> get restartable => [
    for (final job in jobs)
      if (job.status == JobStatus.paused || job.status == JobStatus.failed) job,
  ];

  String toJsonString() => jsonEncode({
    'jobs': [for (final job in jobs) job.toJson()],
  });

  factory JobQueue.decode(String raw) {
    final json = Map<String, Object?>.from(jsonDecode(raw) as Map);
    return JobQueue(
      jobs: [
        for (final item in json['jobs'] as List)
          VersionJob.fromJson(Map<String, Object?>.from(item as Map)),
      ],
    );
  }

  Future<void> save(File file) => file.writeAsString(toJsonString());

  VersionJob _job(DeriveMode mode) => jobs.firstWhere((job) => job.mode == mode);
}

/// After the process is killed, finished versions stay finished. Anything
/// still queued or running comes back paused so the person can tap to continue.
JobQueue resumeAfterInterruption(JobQueue saved) {
  final restored = JobQueue.decode(saved.toJsonString());
  for (final job in restored.jobs) {
    if (job.status == JobStatus.running || job.status == JobStatus.queued) {
      job.status = JobStatus.paused;
      job.message = 'Paused — tap to continue';
    }
  }
  return restored;
}
