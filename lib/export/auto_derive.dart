import 'dart:io';

import '../capture/master_capture.dart';
import '../derive/ffmpeg_command.dart';
import '../derive/sampling.dart';
import 'ffmpeg_runner.dart';
import 'gallery_saver.dart';

/// One derived file that reached the photo library.
class SavedDerivative {
  const SavedDerivative(this.mode, this.path);

  final DeriveMode mode;
  final String path;
}

/// One mode that did not reach the photo library.
class FailedDerivative {
  const FailedDerivative(this.mode, this.reason);

  final DeriveMode mode;
  final String reason;
}

/// Outcome of deriving every enabled mode from one master.
class DeriveBatch {
  const DeriveBatch({
    required this.saved,
    required this.failed,
    this.noneEnabled = false,
  });

  final List<SavedDerivative> saved;
  final List<FailedDerivative> failed;
  final bool noneEnabled;

  Set<DeriveMode> get savedModes => {for (final item in saved) item.mode};

  String get message {
    if (noneEnabled) {
      return 'No modes are enabled, so nothing was saved.';
    }
    final denied =
        failed.isNotEmpty &&
        saved.isEmpty &&
        failed.every(
          (failure) =>
              failure.reason.contains('Photo library access was denied'),
        );
    if (denied) {
      return 'Photo library access was denied, so nothing was saved.';
    }
    if (failed.isEmpty) {
      final count = saved.length;
      final noun = count == 1 ? 'video' : 'videos';
      return 'Saved $count $noun to your camera roll.';
    }
    if (saved.isEmpty) {
      return 'Could not save the derived videos.';
    }
    final total = saved.length + failed.length;
    return 'Saved ${saved.length} of $total videos to your camera roll.';
  }
}

/// Turns one master into the enabled modes and saves each file.
abstract class DeriveSaver {
  Future<DeriveBatch> deriveAndSave({
    required CapturedMaster master,
    required Set<DeriveMode> modes,
    required String workDirectory,
    int timeLapseFactor = 8,
  });
}

class AutoDerivePipeline implements DeriveSaver {
  const AutoDerivePipeline({required this.runner, required this.gallery});

  final FfmpegRunner runner;
  final GallerySaver gallery;

  @override
  Future<DeriveBatch> deriveAndSave({
    required CapturedMaster master,
    required Set<DeriveMode> modes,
    required String workDirectory,
    int timeLapseFactor = 8,
  }) async {
    final selected = [
      for (final mode in allDeriveModes)
        if (modes.contains(mode)) mode,
    ];
    if (selected.isEmpty) {
      return const DeriveBatch(saved: [], failed: [], noneEnabled: true);
    }

    await Directory(workDirectory).create(recursive: true);
    final encoded = <SavedDerivative>[];
    final failed = <FailedDerivative>[];

    for (final mode in selected) {
      final smooth = mode == DeriveMode.slowMotion && master.sourceFps < 100;
      final plan = planDerivation(
        mode: mode,
        sourceFps: master.sourceFps,
        timeLapseFactor: timeLapseFactor,
        interpolate: smooth,
        interpolatedFps: smooth ? 120 : null,
      );
      final output = joinPath(
        workDirectory,
        derivedFileName(master.path, mode),
      );
      final command = FfmpegCommand(
        inputPath: master.path,
        outputPath: output,
        plan: plan,
      );
      try {
        final result = await runner.run(command);
        if (!result.ok) {
          final reason = result.stderr.isEmpty
              ? 'ffmpeg exited with code ${result.exitCode}.'
              : result.stderr;
          failed.add(FailedDerivative(mode, reason));
          continue;
        }
        encoded.add(SavedDerivative(mode, output));
      } catch (error) {
        failed.add(FailedDerivative(mode, error.toString()));
      }
    }

    if (encoded.isEmpty) {
      return DeriveBatch(saved: const [], failed: failed);
    }

    try {
      await gallery.ensureAccess();
    } on GalleryAccessDenied {
      return DeriveBatch(
        saved: const [],
        failed: [
          ...failed,
          for (final item in encoded)
            FailedDerivative(item.mode, 'Photo library access was denied.'),
        ],
      );
    }

    final saved = <SavedDerivative>[];
    for (final item in encoded) {
      try {
        await gallery.saveVideo(item.path);
        saved.add(item);
      } catch (error) {
        failed.add(FailedDerivative(item.mode, error.toString()));
      }
    }
    return DeriveBatch(saved: saved, failed: failed);
  }
}
