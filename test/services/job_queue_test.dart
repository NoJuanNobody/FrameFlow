import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/gallery_saver.dart';
import 'package:frameflow/services/checkpoint.dart';
import 'package:frameflow/services/job_queue.dart';
import 'package:frameflow/state/flow_model.dart';

void main() {
  test('a killed queue keeps finished versions and pauses the rest', () {
    final queue = JobQueue();
    queue.markDone(DeriveMode.slowMotion, 'FrameFlow_clip_slowmo.mp4');
    queue.markRunning(DeriveMode.normal);
    queue.jobs.firstWhere((job) => job.mode == DeriveMode.timeLapse).status = JobStatus.queued;
    queue.markFailed(DeriveMode.cinematic, 'encoder failed');

    final restored = resumeAfterInterruption(JobQueue.decode(queue.toJsonString()));

    expect(restored.jobs.firstWhere((job) => job.mode == DeriveMode.slowMotion).status, JobStatus.done);
    expect(restored.jobs.firstWhere((job) => job.mode == DeriveMode.normal).status, JobStatus.paused);
    expect(restored.jobs.firstWhere((job) => job.mode == DeriveMode.timeLapse).status, JobStatus.paused);
    expect(restored.jobs.firstWhere((job) => job.mode == DeriveMode.cinematic).status, JobStatus.failed);
    expect(restored.jobs.firstWhere((job) => job.mode == DeriveMode.normal).message, 'Paused — tap to continue');
  });

  test('continuing after a kill encodes only the unfinished versions', () async {
    final queue = JobQueue();
    queue.markDone(DeriveMode.slowMotion, 'slow.mp4');
    queue.markDone(DeriveMode.cinematic, 'cine.mp4');
    queue.markRunning(DeriveMode.normal);
    queue.markFailed(DeriveMode.timeLapse, 'skipped');
    final checkpoint = DeriveCheckpoint(
      jobs: queue,
      clipId: 'pier',
      sourcePath: '/tmp/pier.mp4',
      frameRate: 240,
      duration: const Duration(seconds: 12),
      width: 1920,
      height: 1080,
      label: 'Pier',
    );
    final runner = _Runner();
    final model = FlowModel(
      restored: checkpoint,
      runner: runner,
      gallery: _Gallery(),
    );

    expect(model.page, AppPage.creating);
    expect(model.banner, 'Paused — tap to continue');
    expect(model.tileState(DeriveMode.slowMotion), VersionTileState.done);

    await model.continueJobs();

    expect(runner.commands, hasLength(1));
    expect(runner.commands.single.plan.mode, DeriveMode.normal);
    expect(model.tileState(DeriveMode.normal), VersionTileState.done);
    expect(model.tileState(DeriveMode.timeLapse), VersionTileState.failed);
    expect(model.tileState(DeriveMode.slowMotion), VersionTileState.done);
  });
}

class _Runner extends FfmpegRunner {
  final commands = <FfmpegCommand>[];

  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    commands.add(command);
    onProgress?.call(1);
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }
}

class _Gallery implements GallerySaver {
  @override
  Future<void> ensureAccess() async {}

  @override
  Future<void> saveVideo(String path) async {}
}
