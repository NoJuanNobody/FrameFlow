import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/app/frameflow_app.dart';
import 'package:frameflow/capture/master_capture.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/export/ffmpeg_runner.dart';
import 'package:frameflow/export/gallery_saver.dart';
import 'package:frameflow/state/flow_model.dart';

void main() {
  testWidgets('launches on record screen, records a take, derives four versions, and opens edit preview', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(393, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gallery = _FakeGallery();
      final model = FlowModel(
        capture: _FakeCapture(),
        runner: _FakeRunner(),
        gallery: gallery,
      );
      await tester.pumpWidget(FrameFlowApp(model: model));
      await tester.pump();

      // Lands on the record screen with viewfinder, format chips, and record button
      expect(find.byKey(const Key('record-button')), findsOneWidget);
      expect(find.byKey(const Key('fps-pill')), findsOneWidget);
      expect(find.byKey(const Key('format-720p240')), findsOneWidget);
      expect(find.byKey(const Key('format-1080p120')), findsOneWidget);
      expect(find.byKey(const Key('format-1080p240')), findsOneWidget);
      expect(find.byKey(const Key('format-4k60')), findsOneWidget);
      expect(find.text('Choose from Photos'), findsNothing);

      // Start and stop recording
      await tester.tap(find.byKey(const Key('record-button')));
      await tester.pump();
      expect(find.byKey(const Key('recording-timer')), findsOneWidget);

      await tester.runAsync(() => model.stopRecording());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.text('Saved to FrameFlow Album'), findsOneWidget);
      expect(find.byKey(const Key('artifact-viewer')), findsOneWidget);
      expect(find.byKey(const Key('view-mode-master')), findsOneWidget);
      expect(find.byKey(const Key('view-mode-slow')), findsOneWidget);
      expect(find.byKey(const Key('view-mode-cinematic')), findsOneWidget);
      expect(find.text('Record Another'), findsOneWidget);
      expect(find.text('View in Photos'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(gallery.saved, hasLength(4));

      // Switch artifact viewer modes in-app on SavedScreen
      await tester.tap(find.byKey(const Key('view-mode-cinematic')));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('artifact-viewer')),
          matching: find.text('Cinematic'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('view-mode-master')));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('artifact-viewer')),
          matching: find.text('Original Master'),
        ),
        findsOneWidget,
      );

      // Open Edit screen and verify real interactive timeline controls
      await tester.tap(find.byKey(const Key('open-edit')));
      await tester.pump();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.byKey(const Key('play-preview')), findsNothing);
      expect(find.byKey(const Key('preview-source-master')), findsOneWidget);
      expect(find.byKey(const Key('preview-source-slow')), findsOneWidget);
      expect(find.byKey(const Key('playhead-slider')), findsOneWidget);

      // Speed tool inspector updates the selected clip
      await tester.tap(find.byKey(const Key('tool-Speed')));
      await tester.pump();
      expect(find.byKey(const Key('edit-inspector')), findsOneWidget);
      await tester.tap(find.byKey(const Key('speed-0.5')));
      await tester.pump();
      expect(model.editor.project.clips.first.speed, 0.5);

      // Reverse toggles on/off
      await tester.tap(find.byKey(const Key('tool-Reverse')));
      await tester.pump();
      expect(model.editor.project.clips.first.reverse, isTrue);

      // Lens inspector adds a real lens layer
      await tester.tap(find.byKey(const Key('tool-Lens')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('lens-fisheye')));
      await tester.pump();
      expect(model.editor.project.layers, hasLength(1));
      expect(model.editor.project.layers.first.effect, 'fisheye');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('settings holds camera formats, key, model, HDR, and smooth slow motion switches', (tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FrameFlowApp());
    await tester.pump();

    await tester.tap(find.byKey(const Key('open-settings')));
    await tester.pump();
    expect(find.text('Camera format'), findsOneWidget);
    expect(find.text('OpenRouter API key'), findsOneWidget);
    expect(find.text('Cloud transcription'), findsOneWidget);
    expect(find.text('Monthly spend cap'), findsOneWidget);
    expect(find.text('HDR HLG 10-bit HEVC'), findsOneWidget);
    expect(find.text('Smooth mode (frame interpolation)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Licenses'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.scrollUntilVisible(
      find.text('Licenses'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Licenses'), findsOneWidget);
  });
}

class _FakeCapture implements MasterCapture {
  @override
  Future<void> start({
    required int sourceFps,
    required int width,
    required int height,
  }) async {}

  @override
  Future<CapturedMaster?> finish() async => const CapturedMaster(
    path: '/tmp/test_take.mov',
    sourceFps: 240,
    width: 1920,
    height: 1080,
    duration: Duration(seconds: 2),
  );
}

class _FakeRunner extends FfmpegRunner {
  @override
  Future<FfmpegRunResult> run(
    FfmpegCommand command, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    onProgress?.call(1);
    return const FfmpegRunResult(exitCode: 0, stderr: '');
  }
}

class _FakeGallery implements GallerySaver {
  final saved = <String>[];

  @override
  Future<void> ensureAccess() async {}

  @override
  Future<void> saveVideo(String path) async {
    saved.add(path);
  }
}
