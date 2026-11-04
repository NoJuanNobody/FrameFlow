import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/capture/master_capture.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/auto_derive.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/gallery_saver.dart';
import 'package:frameflow/models/capture_format.dart';
import 'package:frameflow/state/frameflow_model.dart';

void main() {
  test('stopping a real master saves the enabled modes', () async {
    final gallery = _Gallery();
    final runner = _Runner();
    final directory = Directory.systemTemp.createTempSync('frameflow-model');
    addTearDown(() => directory.deleteSync(recursive: true));
    final model = FrameFlowModel(
      capture: _ScriptedCapture(_master),
      pipeline: AutoDerivePipeline(runner: runner, gallery: gallery),
      masters: [],
      workDirectory: directory.path,
    );
    addTearDown(model.dispose);

    model.setModeEnabled(DeriveMode.timeLapse, false);
    model.setModeEnabled(DeriveMode.cinematic, false);
    await model.startRecording();
    await model.stopRecording();

    expect(model.phase, RecordPhase.idle);
    expect(model.masters, hasLength(1));
    expect(model.masters.first.sample, isFalse);
    expect(model.masters.first.savedModes, {
      DeriveMode.slowMotion,
      DeriveMode.normal,
    });
    expect(model.status, 'Saved 2 videos to your camera roll.');
    expect(gallery.saved, hasLength(2));
  });

  test('placeholder capture does not touch the gallery', () async {
    final gallery = _Gallery();
    final model = FrameFlowModel(
      capture: const PlaceholderCapture(),
      pipeline: AutoDerivePipeline(runner: _Runner(), gallery: gallery),
      masters: [],
    );
    addTearDown(model.dispose);

    await model.startRecording();
    expect(model.phase, RecordPhase.recording);
    await model.stopRecording();

    expect(gallery.saved, isEmpty);
    expect(gallery.accessCalls, 0);
    expect(model.masters, isEmpty);
    expect(model.status, 'Camera is not connected, so nothing was saved.');
    expect(model.phase, RecordPhase.idle);
  });

  test('the last enabled mode stays on', () {
    final model = FrameFlowModel(
      capture: const PlaceholderCapture(),
      pipeline: AutoDerivePipeline(runner: _Runner(), gallery: _Gallery()),
      masters: [],
    );
    addTearDown(model.dispose);

    model.setModeEnabled(DeriveMode.normal, false);
    model.setModeEnabled(DeriveMode.timeLapse, false);
    model.setModeEnabled(DeriveMode.cinematic, false);
    model.setModeEnabled(DeriveMode.slowMotion, false);

    expect(model.enabledModes, {DeriveMode.slowMotion});
    expect(model.modeWarning, contains('Keep one mode on'));
  });

  test('format changes the plan shown for the next take', () {
    final model = FrameFlowModel(
      capture: const PlaceholderCapture(),
      pipeline: AutoDerivePipeline(runner: _Runner(), gallery: _Gallery()),
    );
    addTearDown(model.dispose);

    model.setFormat(captureFormats.first);
    expect(model.format.fps, 240);
    expect(model.planFor(DeriveMode.normal).stride, 8);

    model.setFormat(captureFormats[3]);
    expect(model.format.name, '4K');
    expect(
      model.planFor(DeriveMode.slowMotion).timingLabel,
      '2× slower · 30 fps',
    );
    model.setFormat(captureFormats.last);
    expect(model.format.name, '4K');
    expect(model.format.fps, 60);
  });
}

const _master = CapturedMaster(
  path: '/tmp/take.mp4',
  sourceFps: 240,
  width: 1920,
  height: 1080,
  duration: Duration(milliseconds: 1200),
);

class _ScriptedCapture implements MasterCapture {
  _ScriptedCapture(this.master);

  final CapturedMaster master;

  @override
  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  }) async {}

  @override
  Future<CapturedMaster?> finish() async => master;
}

class _Runner extends FfmpegRunner {
  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }
}

class _Gallery implements GallerySaver {
  final saved = <String>[];
  var accessCalls = 0;

  @override
  Future<void> ensureAccess() async {
    accessCalls += 1;
  }

  @override
  Future<void> saveVideo(String path) async {
    saved.add(path);
  }
}
