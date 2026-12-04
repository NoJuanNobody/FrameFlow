import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/services/filmstrip.dart';

bool _hasFfmpeg() {
  try {
    final result = Process.runSync('ffmpeg', <String>['-version']);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

class _FakeRunner extends FfmpegRunner {
  _FakeRunner({this.exitCode = 0, this.throwError = false});

  final int exitCode;
  final bool throwError;

  int callCount = 0;
  final List<List<String>> recordedArguments = <List<String>>[];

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
    callCount++;
    recordedArguments.add(List<String>.from(arguments));
    if (throwError) {
      throw StateError('simulated ffmpeg crash');
    }
    if (exitCode != 0) {
      return FfmpegRunResult(exitCode: exitCode, stderr: 'ffmpeg error');
    }

    final outputPattern = arguments.last;
    final framesIdx = arguments.indexOf('-frames:v');
    final targetCount =
        framesIdx >= 0 ? int.parse(arguments[framesIdx + 1]) : 1;

    for (var i = 1; i <= targetCount; i++) {
      final path = outputPattern.replaceFirst(
        '%03d',
        i.toString().padLeft(3, '0'),
      );
      File(path).writeAsBytesSync(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
    }
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }
}

void main() {
  final hasFfmpeg = _hasFfmpeg();

  group('FilmstripExtractor arguments', () {
    test('builds LGPL JPEG extraction args without libx264', () {
      final args = FilmstripExtractor.buildArguments(
        videoPath: '/tmp/clip.mp4',
        outputPattern: '/tmp/out/frame_%03d.jpg',
        count: 6,
        durationSeconds: 3.0,
      );

      expect(args, contains('-an'));
      expect(args, containsAllInOrder(<String>['-q:v', '6']));
      expect(args, containsAllInOrder(<String>['-frames:v', '6']));
      expect(args, containsAllInOrder(<String>['-vf', 'fps=2.0000,scale=-2:96']));
      expect(args.join(' '), isNot(contains('libx264')));
    });
  });

  group('FilmstripExtractor graceful failures', () {
    test('returns empty list without running FFmpeg when source file is missing', () async {
      final runner = _FakeRunner();
      final cacheDir = Directory.systemTemp.createTempSync('frameflow-fs-test');
      addTearDown(() => cacheDir.deleteSync(recursive: true));

      final extractor = FilmstripExtractor(
        runner: runner,
        cacheRoot: cacheDir,
        probeDuration: (_) async => 2.0,
      );

      final frames = await extractor.extract(
        joinPath(cacheDir.path, 'does_not_exist.mp4'),
        count: 5,
      );

      expect(frames, isEmpty);
      expect(runner.callCount, 0);
    });

    test('returns empty list for non-positive count or empty path', () async {
      final runner = _FakeRunner();
      final extractor = FilmstripExtractor(runner: runner);

      expect(await extractor.extract('', count: 4), isEmpty);
      expect(await extractor.extract('/tmp/video.mp4', count: 0), isEmpty);
      expect(await extractor.extract('/tmp/video.mp4', count: -2), isEmpty);
      expect(runner.callCount, 0);
    });

    test('returns empty list when FFmpeg fails or throws', () async {
      final workDir = Directory.systemTemp.createTempSync('frameflow-fs-fail');
      addTearDown(() => workDir.deleteSync(recursive: true));
      final dummyVideo = File(joinPath(workDir.path, 'clip.mp4'))
        ..writeAsBytesSync(<int>[1, 2, 3, 4]);

      final failingExtractor = FilmstripExtractor(
        runner: _FakeRunner(exitCode: 1),
        cacheRoot: Directory(joinPath(workDir.path, 'cache1')),
        probeDuration: (_) async => 2.0,
      );
      expect(await failingExtractor.extract(dummyVideo.path, count: 4), isEmpty);

      final throwingExtractor = FilmstripExtractor(
        runner: _FakeRunner(throwError: true),
        cacheRoot: Directory(joinPath(workDir.path, 'cache2')),
        probeDuration: (_) async => 2.0,
      );
      expect(await throwingExtractor.extract(dummyVideo.path, count: 4), isEmpty);
    });
  });

  group('FilmstripExtractor caching', () {
    test('caches per (videoPath, count) in memory and on disk', () async {
      final workDir = Directory.systemTemp.createTempSync('frameflow-fs-cache');
      addTearDown(() => workDir.deleteSync(recursive: true));
      final cacheRoot = Directory(joinPath(workDir.path, 'cache'));
      final dummyVideo = File(joinPath(workDir.path, 'sample.mp4'))
        ..writeAsBytesSync(<int>[10, 20, 30, 40]);

      final runner = _FakeRunner();
      final extractor = FilmstripExtractor(
        runner: runner,
        cacheRoot: cacheRoot,
        probeDuration: (_) async => 4.0,
      );

      final first = await extractor.extract(dummyVideo.path, count: 4);
      expect(first, hasLength(4));
      expect(runner.callCount, 1);
      expect(extractor.peekCache(dummyVideo.path, count: 4), equals(first));

      // Second call for same (videoPath, count) hits in-memory cache.
      final second = await extractor.extract(dummyVideo.path, count: 4);
      expect(second, equals(first));
      expect(runner.callCount, 1);

      // Different count extracts separately.
      final sixFrames = await extractor.extract(dummyVideo.path, count: 6);
      expect(sixFrames, hasLength(6));
      expect(runner.callCount, 2);

      // Fresh extractor instance pointing at the same cacheRoot reuses disk cache.
      final secondRunner = _FakeRunner();
      final secondExtractor = FilmstripExtractor(
        runner: secondRunner,
        cacheRoot: cacheRoot,
        probeDuration: (_) async => 4.0,
      );
      final fromDisk = await secondExtractor.extract(dummyVideo.path, count: 4);
      expect(fromDisk, equals(first));
      expect(secondRunner.callCount, 0);

      // Deleting cached files causes transparent re-extraction.
      for (final path in first) {
        File(path).deleteSync();
      }
      expect(extractor.peekCache(dummyVideo.path, count: 4), isNull);
      final reExtracted = await extractor.extract(dummyVideo.path, count: 4);
      expect(reExtracted, hasLength(4));
      expect(runner.callCount, 3);
    });
  });

  group('FilmstripExtractor real FFmpeg integration', () {
    const fixture = 'test/fixtures/golden_30fps_low.mp4';

    test('extracts real JPEG thumbnails from golden_30fps_low.mp4', () async {
      expect(File(fixture).existsSync(), isTrue);
      if (!hasFfmpeg) return;

      final cacheRoot = Directory.systemTemp.createTempSync('frameflow-fs-real');
      addTearDown(() => cacheRoot.deleteSync(recursive: true));

      final extractor = FilmstripExtractor(
        runner: const ProcessFfmpegRunner(),
        cacheRoot: cacheRoot,
      );

      final frames = await extractor.extract(fixture, count: 6);
      expect(frames, hasLength(6));

      for (final path in frames) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path should exist');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(100));
        // JPEG SOI marker: 0xFF 0xD8
        expect(bytes[0], 0xFF);
        expect(bytes[1], 0xD8);
      }

      // Repeat call returns identical cached paths.
      final cached = await extractor.extract(fixture, count: 6);
      expect(cached, equals(frames));
    });
  });
}
