import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/effects.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';

void main() {
  test('slow motion retimes by frame index and drops audio', () {
    final command = _command(DeriveMode.slowMotion);
    final frames = command.plan.keptFrameCount(240);

    expect(command.videoFilter, 'setpts=N/(30*TB)');
    expect(frames / command.plan.outputFps, 8);
    expect(command.arguments, contains('-an'));
    expect(command.arguments, contains('-fps_mode'));
    expect(command.arguments, contains('cfr'));
    expect(command.arguments, contains('h264_videotoolbox'));
    expect(command.arguments, isNot(contains('libx264')));
    expect(command.arguments.first, '-hide_banner');
    expect(command.arguments, isNot(contains('ffmpeg')));
    expect(
      command.shellCommand,
      "ffmpeg -hide_banner -y -i /tmp/master.mp4 -fps_mode cfr -an -vf 'setpts=N/(30*TB)' -c:v h264_videotoolbox -b:v 20M -pix_fmt yuv420p -r 30 -movflags +faststart /tmp/master.slow.mp4",
    );
  });

  test('normal speed keeps audio and stamps 30 fps', () {
    final command = _command(DeriveMode.normal);

    expect(command.videoFilter, 'fps=30');
    expect(command.arguments, contains('-c:a'));
    expect(command.arguments, contains('aac'));
    expect(command.arguments, isNot(contains('-an')));
    expect(
      derivedFileName('/tmp/master.mov', DeriveMode.normal),
      'master.normal.mp4',
    );
  });

  test('time-lapse selects by stride and cinematic blends then drops to 24', () {
    expect(
      _command(DeriveMode.timeLapse).videoFilter,
      "select='not(mod(n\\,64))',setpts=N/(30*TB)",
    );
    final cinematic = _command(DeriveMode.cinematic);
    expect(cinematic.videoFilter, 'tmix=frames=5,fps=24');
    expect(shutterBlendFrames(240), 5);
    expect(shutterBlendFrames(120), 3);
    expect(cinematic.arguments, contains('-an'));
    expect(cinematic.plan.outputDurationSeconds(240), 1);
  });

  test('a non-dividing slow-motion rate uses the output frame rate', () {
    final plan = planDerivation(
      mode: DeriveMode.slowMotion,
      sourceFps: 100,
      outputFps: 30,
    );
    final command = FfmpegCommand(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      plan: plan,
    );

    expect(ptsFactor(100, 30), '10/3');
    expect(command.videoFilter, 'setpts=N/(30*TB)');
    expect(plan.outputDurationSeconds(100), closeTo(100 / 30, 0.001));
  });

  test('shell quotes paths that contain spaces', () {
    final command = FfmpegCommand(
      inputPath: '/tmp/my clip.mp4',
      outputPath: '/tmp/out file.mp4',
      plan: planDerivation(mode: DeriveMode.normal, sourceFps: 240),
    );

    expect(command.arguments, contains('/tmp/my clip.mp4'));
    expect(command.shellCommand, contains("'/tmp/my clip.mp4'"));
    expect(command.shellCommand, contains("'/tmp/out file.mp4'"));
  });

  test('effects run after the version filter and HDR yields to tone mapping', () {
    final plan = planDerivation(mode: DeriveMode.slowMotion, sourceFps: 240);
    final command = FfmpegCommand(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      plan: plan,
      toneMap: true,
      hdrHevc: true,
      effects: const [
        EffectSpec(id: EffectId.vignette, enabled: true, amount: 0.5),
      ],
    );

    expect(command.videoFilter, startsWith(FfmpegCommand.sdrToneMap));
    expect(command.videoFilter, contains('setpts=N/(30*TB)'));
    expect(command.videoFilter, contains('vignette=angle=PI/4'));
    expect(command.arguments, contains('h264_videotoolbox'));
    expect(command.arguments, isNot(contains('main10')));
  });

  test('an HDR clip with no effects can stay HLG 10-bit HEVC', () {
    final command = FfmpegCommand(
      inputPath: 'in.mp4',
      outputPath: 'out.mp4',
      plan: planDerivation(mode: DeriveMode.normal, sourceFps: 60),
      hdrHevc: true,
    );

    expect(command.arguments, contains('hevc_videotoolbox'));
    expect(command.arguments, contains('main10'));
    expect(command.arguments, contains('p010le'));
    expect(command.arguments, contains('arib-std-b67'));
    expect(command.arguments, contains('hvc1'));
  });
}

FfmpegCommand _command(DeriveMode mode) {
  return FfmpegCommand(
    inputPath: '/tmp/master.mp4',
    outputPath: '/tmp/${derivedFileName('/tmp/master.mp4', mode)}',
    plan: planDerivation(mode: mode, sourceFps: 240),
  );
}
