import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../derive/ffmpeg_command.dart';

/// Result of one ffmpeg invocation.
class FfmpegRunResult {
  const FfmpegRunResult({
    required this.exitCode,
    required this.stderr,
    this.cancelled = false,
  });

  final int exitCode;
  final String stderr;
  final bool cancelled;

  bool get ok => exitCode == 0 && !cancelled;
}

/// Runs an [FfmpegCommand].
///
/// [ProcessFfmpegRunner] shells out to `ffmpeg` and is what Linux tests use.
/// Phones use [KitFfmpegRunner], which calls FFmpegKit from the LGPL
/// `ffmpeg_kit_flutter_new_full` package.
abstract class FfmpegRunner {
  const FfmpegRunner();

  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  });

  /// Stops the encode that is in flight. Safe to call when nothing is running.
  Future<void> cancel() async {}

  /// Raw arguments for a one-off command such as a preview proxy.
  Future<FfmpegRunResult> runArguments(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) {
    throw UnsupportedError('This runner does not accept raw arguments.');
  }
}

class ProcessFfmpegRunner implements FfmpegRunner {
  const ProcessFfmpegRunner({this.runProcess});

  final Future<ProcessResult> Function(List<String> args)? runProcess;

  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) {
    return runArguments(
      command.arguments,
      onProgress: onProgress,
      expectedDuration: expectedDuration,
    );
  }

  @override
  Future<FfmpegRunResult> runArguments(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    onProgress?.call(0);
    final injected = runProcess;
    if (injected != null) {
      try {
        final result = await injected(arguments);
        if (result.exitCode == 0) onProgress?.call(1);
        return FfmpegRunResult(
          exitCode: result.exitCode,
          stderr: '${result.stderr}'.trim(),
        );
      } on ProcessException catch (error) {
        return FfmpegRunResult(exitCode: 127, stderr: error.message);
      }
    }
    try {
      final process = await Process.start('ffmpeg', arguments);
      _ProcessHandle.instance.attach(process);
      final stderr = StringBuffer();
      final logs = process.stderr.transform(utf8.decoder).listen(stderr.write);
      await process.stdout.drain();
      final code = await process.exitCode;
      await logs.cancel();
      final cancelled = _ProcessHandle.instance.consumeCancel();
      if (!cancelled && code == 0) onProgress?.call(1);
      return FfmpegRunResult(
        exitCode: cancelled ? 255 : code,
        stderr: cancelled ? 'cancelled' : stderr.toString().trim(),
        cancelled: cancelled,
      );
    } on ProcessException catch (error) {
      return FfmpegRunResult(exitCode: 127, stderr: error.message);
    }
  }

  @override
  Future<void> cancel() async {
    _ProcessHandle.instance.cancel();
  }
}

/// One active desktop process. Tests inject [ProcessFfmpegRunner.runProcess]
/// and never touch this.
class _ProcessHandle {
  _ProcessHandle._();

  static final instance = _ProcessHandle._();

  Process? _process;
  var _cancel = false;

  void attach(Process process) {
    _cancel = false;
    _process = process;
  }

  void cancel() {
    _cancel = true;
    _process?.kill();
  }

  bool consumeCancel() {
    final value = _cancel;
    _cancel = false;
    _process = null;
    return value;
  }
}
