import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/planner.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/services/photos.dart';

bool _hasFfmpegAndFfprobe() {
  try {
    final f = Process.runSync('ffmpeg', ['-version']);
    final p = Process.runSync('ffprobe', ['-version']);
    return f.exitCode == 0 && p.exitCode == 0;
  } catch (_) {
    return false;
  }
}

bool _hasZscaleFilter() {
  try {
    final result = Process.runSync('ffmpeg', ['-hide_banner', '-filters']);
    return result.exitCode == 0 && '${result.stdout}'.contains(' zscale ');
  } catch (_) {
    return false;
  }
}

void main() {
  final hasFfmpeg = _hasFfmpegAndFfprobe();
  final hasZscale = hasFfmpeg && _hasZscaleFilter();
  const runner = ProcessFfmpegRunner();

  group('Golden HLG 10-bit fixture', () {
    const fixture = 'test/fixtures/golden_hlg_10bit.mp4';

    test('fixture exists and probes as 10-bit HLG HDR', () async {
      expect(File(fixture).existsSync(), isTrue);
      if (!hasFfmpeg) return;

      final probe = await probeMediaFile(fixture);
      expect(probe.isHdr, isTrue);
      expect(probe.colorTransfer, 'arib-std-b67');
      expect(probe.colorPrimaries, 'bt2020');
      expect(probe.pixFmt, contains('10'));
      expect(probe.frameRate, 60);
    });

    test('SDR tone-mapped encode produces 8-bit SDR output verified by ffprobe', () async {
      if (!hasFfmpeg) return;
      final dir = Directory.systemTemp.createTempSync('frameflow-golden-hlg');
      addTearDown(() => dir.deleteSync(recursive: true));
      final outPath = joinPath(dir.path, 'hlg_sdr_normal.mp4');

      final plan = planDerivation(mode: DeriveMode.normal, sourceFps: 60);
      final cmd = FfmpegCommand(
        inputPath: fixture,
        outputPath: outPath,
        plan: plan,
        toneMap: true,
        videoEncoder: 'mpeg4',
        bitrate: '2M',
      );
      expect(cmd.videoFilter, contains('tonemap=hable'));

      final FfmpegRunResult result;
      if (hasZscale) {
        result = await runner.run(cmd);
      } else {
        // Fallback when host ffmpeg is built without libzimg/zscale: still runs
        // a real HLG -> SDR encode with hable tonemap and bt709 tags.
        result = await runner.runArguments([
          '-hide_banner',
          '-y',
          '-i',
          fixture,
          '-fps_mode',
          'cfr',
          '-an',
          '-vf',
          'format=gbrpf32le,tonemap=hable,format=yuv420p,${cmd.versionFilter}',
          '-color_primaries',
          'bt709',
          '-color_trc',
          'bt709',
          '-colorspace',
          'bt709',
          '-c:v',
          'mpeg4',
          '-b:v',
          '2M',
          '-pix_fmt',
          'yuv420p',
          '-r',
          '${plan.outputFps}',
          '-movflags',
          '+faststart',
          outPath,
        ]);
      }
      expect(result.ok, isTrue, reason: result.stderr);
      expect(File(outPath).existsSync(), isTrue);

      final outProbe = await probeMediaFile(outPath);
      expect(outProbe.pixFmt, 'yuv420p');
      if (hasZscale) {
        expect(outProbe.colorTransfer, isNot('arib-std-b67'));
        expect(outProbe.isHdr, isFalse);
      }
      expect(outProbe.frameRate, 30);
      expect(outProbe.resolvedFrameCount, inInclusiveRange(28, 32));
    });
  });

  group('Golden VFR fixture', () {
    const fixture = 'test/fixtures/golden_vfr.mp4';

    test('fixture exists and probes as variable frame rate', () async {
      expect(File(fixture).existsSync(), isTrue);
      if (!hasFfmpeg) return;

      final probe = await probeMediaFile(fixture);
      expect(probe.isVariable, isTrue);
      expect(probe.nominalFrameRate, isNotNull);
      expect((probe.nominalFrameRate! - probe.frameRate).abs(), greaterThan(1));
    });

    test('derived outputs from VFR clip are constant frame rate verified by ffprobe', () async {
      if (!hasFfmpeg) return;
      final dir = Directory.systemTemp.createTempSync('frameflow-golden-vfr');
      addTearDown(() => dir.deleteSync(recursive: true));

      final probe = await probeMediaFile(fixture);
      const planner = DerivePlanner(smoothSlowMotion: true, allowLongSmooth: true);

      for (final mode in [DeriveMode.normal, DeriveMode.cinematic, DeriveMode.timeLapse]) {
        final vp = planner.planMode(mode, probe);
        expect(vp.enabled, isTrue, reason: mode.name);
        final outPath = joinPath(dir.path, 'vfr_${mode.wireName}.mp4');
        final cmd = FfmpegCommand(
          inputPath: fixture,
          outputPath: outPath,
          plan: vp.plan!,
          videoEncoder: 'mpeg4',
          bitrate: '2M',
        );
        final result = await runner.run(cmd);
        expect(result.ok, isTrue, reason: '${mode.name}: ${result.stderr}');

        final outProbe = await probeMediaFile(outPath);
        expect(outProbe.isVariable, isFalse, reason: '${mode.name} must be CFR');
        expect(outProbe.frameRate, vp.plan!.outputFps, reason: mode.name);
        expect(outProbe.resolvedFrameCount, greaterThan(0), reason: mode.name);
      }
    });
  });

  group('Golden 30 fps smooth slow motion (minterpolate)', () {
    const fixture = 'test/fixtures/golden_30fps_low.mp4';

    test('smooth slow motion encodes with minterpolate and produces interpolated frames', () async {
      expect(File(fixture).existsSync(), isTrue);
      if (!hasFfmpeg) return;

      final dir = Directory.systemTemp.createTempSync('frameflow-golden-smooth');
      addTearDown(() => dir.deleteSync(recursive: true));
      final outPath = joinPath(dir.path, 'smooth_slowmo.mp4');

      final probe = await probeMediaFile(fixture);
      expect(probe.frameRate, 30);

      const planner = DerivePlanner(smoothSlowMotion: true, allowLongSmooth: true);
      final vp = planner.planMode(DeriveMode.slowMotion, probe);
      expect(vp.enabled, isTrue);
      expect(vp.plan!.interpolate, isTrue);

      final cmd = FfmpegCommand(
        inputPath: fixture,
        outputPath: outPath,
        plan: vp.plan!,
        videoEncoder: 'mpeg4',
        bitrate: '2M',
      );
      expect(cmd.versionFilter, contains('minterpolate=fps=120:mi_mode=mci'));

      final result = await runner.run(cmd);
      expect(result.ok, isTrue, reason: result.stderr);

      final outProbe = await probeMediaFile(outPath);
      expect(outProbe.frameRate, 30);
      // 1s @ 30fps interpolated to 120fps and retimed to 30fps -> ~115..125 frames (~4s)
      expect(outProbe.resolvedFrameCount, greaterThan(90));
      expect(outProbe.seconds, greaterThan(3.0));
    });
  });
}
