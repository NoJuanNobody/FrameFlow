import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/encoders.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/kit_ffmpeg_runner.dart';

void main() {
  FfmpegCommand command({String encoder = 'h264_videotoolbox', bool hdr = false}) {
    return FfmpegCommand(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      plan: planDerivation(mode: DeriveMode.slowMotion, sourceFps: 240),
      videoEncoder: encoder,
      hdrHevc: hdr,
    );
  }

  test('phones use a hardware encoder and never a GPL one', () {
    final ios = commandForPlatform(command(), EncodePlatform.ios);
    final android = commandForPlatform(command(), EncodePlatform.android);
    expect(ios.arguments, contains('h264_videotoolbox'));
    expect(android.arguments, contains('h264_mediacodec'));
    expect(ios.arguments, isNot(contains('libx264')));
    expect(android.arguments, isNot(contains('libx264')));
    final hdr = commandForPlatform(command(hdr: true), EncodePlatform.android);
    expect(hdr.arguments, contains('hevc_mediacodec'));
    expect(() => fallbackEncoder('libx264'), throwsArgumentError);
    expect(fallbackEncoder('h264_videotoolbox'), 'mpeg4');
    expect(fallbackCommand(ios).arguments, contains('mpeg4'));
    expect(fallbackCommand(ios).arguments, isNot(contains('libx264')));
  });

  test('statistics time becomes a fraction of the expected duration', () {
    expect(progressFromTimeMs(500, const Duration(seconds: 1)), 0.5);
    expect(progressFromTimeMs(5000, const Duration(seconds: 1)), 0.99);
    expect(progressFromTimeMs(10, null), 0);
  });

  test('the kit runner reports progress, then falls back to mpeg4', () async {
    final seen = <List<String>>[];
    var calls = 0;
    final runner = KitFfmpegRunner(
      platform: EncodePlatform.android,
      execute: (arguments, {onStatistics, onSession}) async {
        calls += 1;
        seen.add(arguments);
        onSession?.call(calls);
        onStatistics?.call(400);
        if (calls == 1) {
          return const KitExecution(exitCode: 1, stderr: 'mediacodec failed');
        }
        return const KitExecution(exitCode: 0);
      },
    );
    final progress = <double>[];
    final result = await runner.run(
      command(),
      expectedDuration: const Duration(seconds: 1),
      onProgress: progress.add,
    );
    expect(result.ok, isTrue);
    expect(seen, hasLength(2));
    expect(seen.first, contains('h264_mediacodec'));
    expect(seen.last, contains('mpeg4'));
    expect(progress, contains(0.4));
  });

  test('cancel stops the kit runner before the fallback', () async {
    final runner = KitFfmpegRunner(
      platform: EncodePlatform.ios,
      cancelSession: (_) async {},
      execute: (arguments, {onStatistics, onSession}) async {
        onSession?.call(7);
        return const KitExecution(exitCode: 255, cancelled: true);
      },
    );
    final result = await runner.run(command());
    expect(result.cancelled, isTrue);
    expect(result.ok, isFalse);
  });

  test('the shell runner stays behind the same interface', () async {
    final runner = ProcessFfmpegRunner(
      runProcess: (args) async => ProcessResult(0, 0, '', ''),
    );
    final progress = <double>[];
    final result = await runner.run(command(), onProgress: progress.add);
    expect(result.ok, isTrue);
    expect(progress, [0, 1]);
    await runner.cancel();
  });

  test('a preview proxy stays on the hardware encoder', () {
    final args = proxyArguments(
      inputPath: 'in.mp4',
      outputPath: 'preview.mp4',
      videoEncoder: androidEncoders.h264,
    );
    expect(args, contains('h264_mediacodec'));
    expect(args, contains('scale=-2:540'));
    expect(args, contains('-an'));
    expect(() => proxyArguments(inputPath: 'a', outputPath: 'b', videoEncoder: 'libx264'), throwsArgumentError);
  });
}
