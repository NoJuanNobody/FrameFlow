import 'dart:io';

import '../derive/ffmpeg_command.dart';

/// Result of one ffmpeg invocation.
class FfmpegRunResult {
  const FfmpegRunResult({required this.exitCode, required this.stderr});

  final int exitCode;
  final String stderr;

  bool get ok => exitCode == 0;
}

/// Runs an [FfmpegCommand].
///
/// The desktop CLI and this default runner shell out to `ffmpeg`. On a phone
/// there is no ffmpeg binary. The README describes swapping this for
/// `FFmpegKit.executeWithArguments(command.arguments)` from
/// `ffmpeg_kit_flutter_new`.
abstract class FfmpegRunner {
  const FfmpegRunner();

  Future<FfmpegRunResult> run(FfmpegCommand command);
}

class ProcessFfmpegRunner implements FfmpegRunner {
  const ProcessFfmpegRunner({this.runProcess});

  final Future<ProcessResult> Function(List<String> args)? runProcess;

  @override
  Future<FfmpegRunResult> run(FfmpegCommand command) async {
    final run = runProcess ?? _run;
    try {
      final result = await run(command.arguments);
      return FfmpegRunResult(
        exitCode: result.exitCode,
        stderr: '${result.stderr}'.trim(),
      );
    } on ProcessException catch (error) {
      return FfmpegRunResult(exitCode: 127, stderr: error.message);
    }
  }

  static Future<ProcessResult> _run(List<String> args) {
    return Process.run('ffmpeg', args);
  }
}
