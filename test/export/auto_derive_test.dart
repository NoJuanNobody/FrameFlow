import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/capture/master_capture.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/auto_derive.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/gallery_saver.dart';

void main() {
  test('a finished master saves every enabled mode', () async {
    final gallery = _MemoryGallery();
    final runner = _MemoryRunner();
    final directory = Directory.systemTemp.createTempSync('frameflow-save');
    addTearDown(() => directory.deleteSync(recursive: true));

    final batch = await AutoDerivePipeline(runner: runner, gallery: gallery)
        .deriveAndSave(
          master: _master,
          modes: allDeriveModes.toSet(),
          workDirectory: directory.path,
        );

    expect(batch.saved, hasLength(4));
    expect(batch.failed, isEmpty);
    expect(batch.message, 'Saved 4 videos to your camera roll.');
    expect(gallery.accessCalls, 1);
    expect(gallery.saved, hasLength(4));
    expect(runner.commands.map((command) => command.plan.mode), [
      DeriveMode.slowMotion,
      DeriveMode.normal,
      DeriveMode.timeLapse,
      DeriveMode.cinematic,
    ]);
    expect(runner.commands.first.videoFilter, 'setpts=N/(30*TB)');
    expect(gallery.saved.first, endsWith('take.slow.mp4'));
  });

  test('disabled modes are not encoded or saved', () async {
    final gallery = _MemoryGallery();
    final runner = _MemoryRunner();
    final directory = Directory.systemTemp.createTempSync('frameflow-save');
    addTearDown(() => directory.deleteSync(recursive: true));

    final batch = await AutoDerivePipeline(runner: runner, gallery: gallery)
        .deriveAndSave(
          master: _master,
          modes: const {DeriveMode.slowMotion, DeriveMode.normal},
          workDirectory: directory.path,
        );

    expect(batch.savedModes, {DeriveMode.slowMotion, DeriveMode.normal});
    expect(gallery.saved, hasLength(2));
    expect(batch.message, 'Saved 2 videos to your camera roll.');
  });

  test('refused photo access saves nothing', () async {
    final gallery = _MemoryGallery()..allow = false;
    final runner = _MemoryRunner();
    final directory = Directory.systemTemp.createTempSync('frameflow-save');
    addTearDown(() => directory.deleteSync(recursive: true));

    final batch = await AutoDerivePipeline(runner: runner, gallery: gallery)
        .deriveAndSave(
          master: _master,
          modes: const {DeriveMode.normal},
          workDirectory: directory.path,
        );

    expect(gallery.saved, isEmpty);
    expect(gallery.accessCalls, 1);
    expect(
      batch.message,
      'Photo library access was denied, so nothing was saved.',
    );
  });

  test('failed encodes do not ask for photo access', () async {
    final gallery = _MemoryGallery();
    final runner = _MemoryRunner()..exitCode = 1;
    final directory = Directory.systemTemp.createTempSync('frameflow-save');
    addTearDown(() => directory.deleteSync(recursive: true));

    final batch = await AutoDerivePipeline(runner: runner, gallery: gallery)
        .deriveAndSave(
          master: _master,
          modes: const {DeriveMode.slowMotion},
          workDirectory: directory.path,
        );

    expect(gallery.accessCalls, 0);
    expect(gallery.saved, isEmpty);
    expect(batch.message, 'Could not save the derived videos.');
  });

  test('gallery saver requests access before it writes', () async {
    final saved = <String>[];
    var asked = false;
    final saver = GalGallerySaver(
      hasAccess: () async => false,
      requestAccess: () async {
        asked = true;
        return true;
      },
      putVideo: (path) async => saved.add(path),
    );

    await saver.ensureAccess();
    await saver.saveVideo('/tmp/a.mp4');

    expect(asked, isTrue);
    expect(saved, ['/tmp/a.mp4']);
  });

  test('gallery saver stops when access is denied', () async {
    final saver = GalGallerySaver(
      hasAccess: () async => false,
      requestAccess: () async => false,
      putVideo: (_) async => fail('should not write'),
    );

    expect(saver.ensureAccess(), throwsA(isA<GalleryAccessDenied>()));
  });
}

const _master = CapturedMaster(
  path: '/tmp/take.mp4',
  sourceFps: 240,
  width: 1920,
  height: 1080,
  duration: Duration(seconds: 1),
);

class _MemoryRunner extends FfmpegRunner {
  final commands = <FfmpegCommand>[];
  int exitCode = 0;

  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    commands.add(command);
    return FfmpegRunResult(
      exitCode: exitCode,
      stderr: exitCode == 0 ? '' : 'encoder failed',
    );
  }
}

class _MemoryGallery implements GallerySaver {
  final saved = <String>[];
  var accessCalls = 0;
  var allow = true;

  @override
  Future<void> ensureAccess() async {
    accessCalls += 1;
    if (!allow) throw const GalleryAccessDenied();
  }

  @override
  Future<void> saveVideo(String path) async {
    saved.add(path);
  }
}
