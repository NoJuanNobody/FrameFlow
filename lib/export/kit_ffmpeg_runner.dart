import 'dart:async';

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';

import '../derive/encoders.dart';
import '../derive/ffmpeg_command.dart';
import 'ffmpeg_runner.dart';

/// What one FFmpegKit session reports back. Tests pass a fake.
class KitExecution {
  const KitExecution({
    required this.exitCode,
    this.stderr = '',
    this.cancelled = false,
    this.sessionId = 0,
  });

  final int exitCode;
  final String stderr;
  final bool cancelled;
  final int sessionId;
}

typedef KitExecute = Future<KitExecution> Function(
  List<String> arguments, {
  void Function(int timeMs)? onStatistics,
  void Function(int sessionId)? onSession,
});

/// Phone runner. Hardware encoder first, then mpeg4. Never libx264.
class KitFfmpegRunner implements FfmpegRunner {
  KitFfmpegRunner({
    KitExecute? execute,
    this.platform = EncodePlatform.ios,
    Future<void> Function(int? sessionId)? cancelSession,
  }) : _execute = execute ?? executeWithFfmpegKit,
       _cancelSession = cancelSession ?? FFmpegKit.cancel;

  final KitExecute _execute;
  final EncodePlatform platform;
  final Future<void> Function(int? sessionId) _cancelSession;
  int? _sessionId;
  var _cancelled = false;

  @override
  Future<void> cancel() async {
    _cancelled = true;
    await _cancelSession(_sessionId);
  }

  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    final adapted = commandForPlatform(command, platform);
    final first = await _once(
      adapted.arguments,
      onProgress: onProgress,
      expectedDuration: expectedDuration,
    );
    if (first.ok || first.cancelled || _cancelled) return first;
    final retry = fallbackCommand(adapted);
    if (retry.videoEncoder == adapted.videoEncoder && retry.hdrHevc == adapted.hdrHevc) {
      return first;
    }
    return _once(
      retry.arguments,
      onProgress: onProgress,
      expectedDuration: expectedDuration,
    );
  }

  @override
  Future<FfmpegRunResult> runArguments(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) {
    return _once(
      arguments,
      onProgress: onProgress,
      expectedDuration: expectedDuration,
    );
  }

  Future<FfmpegRunResult> _once(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    _cancelled = false;
    onProgress?.call(0);
    final execution = await _execute(
      arguments,
      onStatistics: (timeMs) {
        onProgress?.call(progressFromTimeMs(timeMs, expectedDuration));
      },
      onSession: (id) => _sessionId = id,
    );
    final cancelled = _cancelled || execution.cancelled;
    if (!cancelled && execution.exitCode == 0) onProgress?.call(1);
    return FfmpegRunResult(
      exitCode: cancelled ? ReturnCode.cancel : execution.exitCode,
      stderr: execution.stderr,
      cancelled: cancelled,
    );
  }
}

/// Low-resolution preview. Four seconds, 540p, no audio, hardware encoder.
List<String> proxyArguments({
  required String inputPath,
  required String outputPath,
  required String videoEncoder,
}) {
  rejectGplEncoder(videoEncoder);
  return [
    '-y',
    '-i',
    inputPath,
    '-t',
    '4',
    '-vf',
    'scale=-2:540',
    '-an',
    '-c:v',
    videoEncoder,
    '-b:v',
    '2M',
    '-pix_fmt',
    'yuv420p',
    outputPath,
  ];
}

Future<KitExecution> executeWithFfmpegKit(
  List<String> arguments, {
  void Function(int timeMs)? onStatistics,
  void Function(int sessionId)? onSession,
}) async {
  final done = Completer<void>();
  final session = await FFmpegKit.executeWithArgumentsAsync(
    arguments,
    (session) {
      if (!done.isCompleted) done.complete();
    },
    null,
    (statistics) => onStatistics?.call(statistics.getTime()),
  );
  final sessionId = session.getSessionId();
  if (sessionId != null) onSession?.call(sessionId);
  await done.future;
  final code = await session.getReturnCode();
  final value = code?.getValue() ?? 1;
  final fail = await session.getFailStackTrace();
  final output = await session.getOutput();
  return KitExecution(
    exitCode: value,
    stderr: (fail ?? output ?? '').trim(),
    cancelled: value == ReturnCode.cancel,
    sessionId: sessionId ?? 0,
  );
}

/// ffprobe through the same LGPL kit. Returns the JSON stdout.
Future<String> probeWithKit(String path) async {
  final session = await FFprobeKit.executeWithArguments([
    '-v',
    'error',
    '-count_frames',
    '-select_streams',
    'v:0',
    '-show_entries',
    'stream=codec_type,avg_frame_rate,r_frame_rate,nb_read_frames,width,height,pix_fmt,color_transfer,color_primaries,color_space:format=duration',
    '-of',
    'json',
    path,
  ]);
  final code = await session.getReturnCode();
  if (!ReturnCode.isSuccess(code)) {
    final fail = await session.getFailStackTrace();
    throw StateError(fail ?? 'ffprobe failed');
  }
  return (await session.getOutput()) ?? '';
}
