import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/capture/master_capture.dart';
import 'package:frameflow/derive/effects.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/gallery_saver.dart';
import 'package:frameflow/models/capture_format.dart';
import 'package:frameflow/services/secret_store.dart';
import 'package:frameflow/services/subject_segmenter.dart';
import 'package:frameflow/state/flow_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('launches on record screen, records a take, derives all 4 formats, and saves to FrameFlow album', () async {
    final runner = _RecordingRunner();
    final gallery = _RecordingGallery();
    final capture = _FakeCapture(
      const CapturedMaster(
        path: '/tmp/master_240.mov',
        sourceFps: 240,
        width: 1920,
        height: 1080,
        duration: Duration(seconds: 2),
      ),
    );
    final model = FlowModel(
      capture: capture,
      runner: runner,
      gallery: gallery,
    );
    addTearDown(model.dispose);

    expect(model.page, AppPage.record);

    await model.startRecording();
    expect(capture.startedFps, 240);
    await model.stopRecording();

    expect(model.page, AppPage.saved);
    expect(runner.commands, hasLength(4));
    expect(gallery.saved, hasLength(4));
    expect(model.derivedPaths.keys, containsAll(allDeriveModes));

    // Edit preview defaults to the recorded master, then switches to a derived version.
    model.openEdit();
    expect(model.page, AppPage.edit);
    expect(model.activePreviewPath, '/tmp/master_240.mov');

    model.selectPreviewMode(DeriveMode.slowMotion);
    expect(model.activePreviewPath, model.derivedPaths[DeriveMode.slowMotion]);
    expect(model.activePreviewPath, contains('slowmo.mp4'));

    model.selectPreviewMode(null);
    expect(model.activePreviewPath, '/tmp/master_240.mov');
  });

  test('smooth slow motion includes minterpolate when recorded master is under the slow-motion tier', () async {
    final runner = _RecordingRunner();
    final gallery = _RecordingGallery();
    final capture = _FakeCapture(
      const CapturedMaster(
        path: '/tmp/master_4k60.mov',
        sourceFps: 60,
        width: 3840,
        height: 2160,
        duration: Duration(seconds: 3),
      ),
    );
    final model = FlowModel(
      capture: capture,
      runner: runner,
      gallery: gallery,
    );
    addTearDown(model.dispose);

    await model.setFormat(captureFormats[3]); // 4K @ 60 fps
    await model.startRecording();
    await model.stopRecording();

    final slowCmd = runner.commands.firstWhere((c) => c.plan.mode == DeriveMode.slowMotion);
    expect(slowCmd.plan.interpolate, isTrue);
    expect(slowCmd.versionFilter, contains('minterpolate=fps=120:mi_mode=mci'));
  });

  test('background blur uses native SubjectSegmenter and fails clearly when unavailable', () async {
    final runner = _RecordingRunner();
    final gallery = _RecordingGallery();
    final capture = _FakeCapture(
      const CapturedMaster(
        path: '/tmp/master_blur.mov',
        sourceFps: 240,
        width: 1920,
        height: 1080,
        duration: Duration(seconds: 2),
      ),
    );
    final model = FlowModel(
      capture: capture,
      runner: runner,
      gallery: gallery,
      segmenter: const _UnavailableSegmenter(),
    );
    addTearDown(model.dispose);

    model.setEffect(
      DeriveMode.slowMotion,
      const EffectSpec(id: EffectId.backgroundBlur, enabled: true),
    );
    await model.startRecording();
    await model.stopRecording();

    expect(model.tileState(DeriveMode.slowMotion), VersionTileState.failed);
    final slowJob = model.jobs.jobs.firstWhere((j) => j.mode == DeriveMode.slowMotion);
    expect(slowJob.message, contains('Background blur failed'));
    for (final cmd in runner.commands) {
      expect(cmd.videoFilter, isNot(contains('hypot(X-W/2,Y-H/2)')));
    }
  });

  test('voice hold-to-talk uses on-device STT, calls OpenRouter, speaks reply, and tap confirm executes delete & export', () async {
    final runner = _RecordingRunner();
    final gallery = _RecordingGallery();
    final speech = _FakeSpeech();
    final tts = _FakeTts();
    final secrets = MemorySecretStore();
    await secrets.writeKey('sk-or-test-key');

    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount += 1;
      expect(request.url.toString(), 'https://openrouter.ai/api/v1/chat/completions');
      expect(request.headers['Authorization'], 'Bearer sk-or-test-key');
      final body = jsonDecode(request.body) as Map<String, Object?>;
      final messages = body['messages'] as List;
      final userMsg = (messages.last as Map)['content'] as String;
      if (userMsg.contains('delete')) {
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '',
                  'tool_calls': [
                    {
                      'id': 'call_del',
                      'type': 'function',
                      'function': {
                        'name': 'delete',
                        'arguments': jsonEncode({'clip': 'c1'}),
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': '',
                'tool_calls': [
                  {
                    'id': 'call_exp',
                    'type': 'function',
                    'function': {
                      'name': 'export',
                      'arguments': '{}',
                    },
                  },
                ],
              },
            },
          ],
        }),
        200,
      );
    });

    final model = FlowModel(
      secrets: secrets,
      runner: runner,
      gallery: gallery,
      speech: speech,
      tts: tts,
      httpClient: client,
    );
    addTearDown(model.dispose);

    model.editor.loadVersions({
      'slow': '/tmp/slow.mp4',
      'normal': '/tmp/normal.mp4',
    });
    expect(model.editor.project.clips, hasLength(2));

    // 1. Voice delete request -> requires tap confirm -> tap confirm actually deletes clip
    await model.startListening();
    expect(speech.lastOnDevice, isTrue);
    speech.emit('delete the slow clip');
    await model.stopListeningAndProcess();

    expect(requestCount, 1);
    expect(model.pendingConfirm, 'delete');
    expect(tts.spoken, isNotEmpty);
    expect(model.editor.project.clips, hasLength(2)); // Not deleted before tap

    await model.confirmPendingAction();
    expect(model.pendingConfirm, isNull);
    expect(model.editor.project.clips, hasLength(1));
    expect(model.editor.project.clips.first.id, 'c2');

    // 2. Voice export request -> requires tap confirm -> tap confirm actually exports & saves
    await model.startListening();
    speech.emit('export my edit');
    await model.stopListeningAndProcess();

    expect(requestCount, 2);
    expect(model.pendingConfirm, 'export');
    expect(runner.rawArguments, isEmpty);

    await model.confirmPendingAction();
    expect(model.pendingConfirm, isNull);
    expect(runner.rawArguments, hasLength(1));
    expect(gallery.saved, hasLength(1));
    expect(model.lastExportedEditPath, isNotNull);
  });
}

class _FakeCapture implements MasterCapture {
  _FakeCapture(this.master);

  final CapturedMaster master;
  int? startedFps;

  @override
  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  }) async {
    startedFps = sourceFps;
  }

  @override
  Future<CapturedMaster?> finish() async => master;
}

class _RecordingRunner extends FfmpegRunner {
  final commands = <FfmpegCommand>[];
  final rawArguments = <List<String>>[];

  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    commands.add(command);
    onProgress?.call(1);
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }

  @override
  Future<FfmpegRunResult> runArguments(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    rawArguments.add(arguments);
    onProgress?.call(1);
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }
}

class _RecordingGallery implements GallerySaver {
  final saved = <String>[];

  @override
  Future<void> ensureAccess() async {}

  @override
  Future<void> saveVideo(String path) async {
    saved.add(path);
  }
}

class _UnavailableSegmenter implements SubjectSegmenter {
  const _UnavailableSegmenter();

  @override
  Future<String> applyBackgroundBlur({
    required String inputPath,
    required String outputPath,
    double blurRadius = 18.0,
  }) async {
    throw const SegmentationUnavailableException(
      'Apple Vision / ML Kit segmentation unavailable on test host.',
    );
  }
}

class _FakeSpeech implements VoiceSpeechAdapter {
  bool? lastOnDevice;
  void Function(String words, bool isFinal)? _onResult;

  @override
  Future<bool> initialize() async => true;

  @override
  Future<void> listen({
    required bool onDevice,
    required void Function(String words, bool isFinal) onResult,
  }) async {
    lastOnDevice = onDevice;
    _onResult = onResult;
  }

  void emit(String text) => _onResult?.call(text, true);

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}

class _FakeTts implements VoiceTtsAdapter {
  final spoken = <String>[];

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> stop() async {}
}
