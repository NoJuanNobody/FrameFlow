import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/app/frameflow_app.dart';
import 'package:frameflow/capture/master_capture.dart';
import 'package:frameflow/derive/edit_project.dart';
import 'package:frameflow/derive/ffmpeg_command.dart';
import 'package:frameflow/derive/sampling.dart';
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

  testWidgets('renders adaptive filmstrip thumbnails when local video file exists', (tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tempDir = Directory.systemTemp.createTempSync('ff_filmstrip_widget_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final videoFile = File('${tempDir.path}/normal_clip.mp4')
      ..writeAsBytesSync(<int>[0, 0, 0, 24, 102, 116, 121, 112]);

    final editor = TimelineEditor(
      project: EditProject(
        clips: [
          EditClip(id: 'c1', src: videoFile.path, inPoint: 0, outPoint: 4),
          const EditClip(
            id: 'c2',
            src: '/nonexistent/missing_clip.mp4',
            inPoint: 0,
            outPoint: 4,
          ),
        ],
      ),
    );
    final runner = _FilmstripFakeRunner();
    final model = FlowModel(
      editor: editor,
      runner: runner,
      gallery: _FakeGallery(),
      initialPage: AppPage.edit,
    );

    await tester.pumpWidget(FrameFlowApp(model: model));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    await tester.pump();

    expect(runner.extractedCount, greaterThan(0));
    expect(find.byKey(const Key('clip-filmstrip-c1')), findsOneWidget);
    // Missing local file falls back cleanly without rendering a filmstrip Row.
    expect(find.byKey(const Key('clip-filmstrip-c2')), findsNothing);
  });

  testWidgets('supports direct layer body drag, edge resize handles, and magnetic snapping with snap guide', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final editor = TimelineEditor(
      project: const EditProject(
        clips: [
          EditClip(id: 'c1', src: '/tmp/normal.mp4', inPoint: 0, outPoint: 4),
          EditClip(id: 'c2', src: '/tmp/slowmo.mp4', inPoint: 0, outPoint: 4),
        ],
        layers: [
          EditLayer(
            id: 'l1',
            type: 'lens',
            effect: 'fisheye',
            start: 1.0,
            end: 3.0,
          ),
        ],
      ),
    );
    final model = FlowModel(
      editor: editor,
      runner: _FakeRunner(),
      gallery: _FakeGallery(),
      initialPage: AppPage.edit,
    );

    await tester.pumpWidget(FrameFlowApp(model: model));
    await tester.pump();

    // 1. Direct horizontal drag on layer body moves start and end together.
    // Default scale is 56 px/s: dragging ~56px shifts layer by +1.0s (1..3 -> 2..4),
    // and end=4.0s lands on the c1|c2 clip cut boundary (4.0s), triggering magnetic snap.
    final layerFinder = find.byKey(const Key('layer-l1'));
    expect(layerFinder, findsOneWidget);

    final moveGesture = await tester.startGesture(tester.getCenter(layerFinder));
    // First move crosses touch slop to start the horizontal drag; second moves to ~3px shy of 4.0s cut.
    await moveGesture.moveBy(const Offset(20, 0));
    await tester.pump();
    await moveGesture.moveBy(const Offset(53, 0));
    await tester.pump();

    expect(find.byKey(const Key('timeline-snap-guide')), findsOneWidget);
    expect(model.editor.project.layers.first.start, closeTo(2.0, 0.02));
    expect(model.editor.project.layers.first.end, closeTo(4.0, 0.02));

    await moveGesture.up();
    await tester.pump();
    expect(find.byKey(const Key('timeline-snap-guide')), findsNothing);

    // 2. Layer is now selected -> left and right edge resize handles are visible.
    final startHandle = find.byKey(const Key('layer-handle-start-l1'));
    final endHandle = find.byKey(const Key('layer-handle-end-l1'));
    expect(startHandle, findsOneWidget);
    expect(endHandle, findsOneWidget);

    // Drag left handle right by 48px (~20px slop + 28px = +0.5s) -> start moves ~2.0 -> ~2.5, end stays 4.0.
    await tester.drag(startHandle, const Offset(48, 0));
    await tester.pump();
    expect(model.editor.project.layers.first.start, greaterThan(2.3));
    expect(model.editor.project.layers.first.end, closeTo(4.0, 0.02));

    // Drag right handle right by 76px (~20px slop + 56px = +1.0s) -> end moves ~4.0 -> ~5.0.
    await tester.drag(endHandle, const Offset(76, 0));
    await tester.pump();
    expect(model.editor.project.layers.first.end, greaterThan(4.8));

    // 3. Magnetic snap on clip trim-out handle against the playhead.
    // Move playhead to 3.0s via the playhead slider, then drag c1's out handle left by ~54px
    // (4.0s -> ~3.04s, within 8px of 3.0s playhead) -> snaps to 3.0s.
    final slider = find.byKey(const Key('playhead-slider'));
    final sliderBox = tester.renderObject<RenderBox>(slider);
    final sliderTopLeft = sliderBox.localToGlobal(Offset.zero);
    // Project duration is 8.0s -> 3.0 / 8.0 = 0.375 across slider track
    await tester.tapAt(
      Offset(
        sliderTopLeft.dx + sliderBox.size.width * 0.375,
        sliderTopLeft.dy + sliderBox.size.height / 2,
      ),
    );
    await tester.pump();

    final outHandle = find.byKey(const Key('trim-handle-out-c1'));
    expect(outHandle, findsOneWidget);
    final trimGesture = await tester.startGesture(tester.getCenter(outHandle));
    await trimGesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    await trimGesture.moveBy(const Offset(-54, 0));
    await tester.pump();

    expect(find.byKey(const Key('timeline-snap-guide')), findsOneWidget);
    await trimGesture.up();
    await tester.pump();
    expect(find.byKey(const Key('timeline-snap-guide')), findsNothing);
    expect(model.editor.project.clips.first.outPoint, lessThan(3.5));
  });

  testWidgets('renders live light ColorFiltered matrix, lens overlays, and active-effects pill only while playhead is inside layer windows', (tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final editor = TimelineEditor(
      project: const EditProject(
        clips: [
          EditClip(id: 'c1', src: '/tmp/normal.mp4', inPoint: 0, outPoint: 4),
          EditClip(id: 'c2', src: '/tmp/slowmo.mp4', inPoint: 0, outPoint: 4),
        ],
        layers: [
          EditLayer(
            id: 'l_light',
            type: 'adjust',
            params: {
              'brightness': 0.2,
              'contrast': 1.25,
              'saturation': 1.3,
              'warmth': 7800.0,
            },
            start: 1.0,
            end: 4.0,
          ),
          EditLayer(
            id: 'l_vignette',
            type: 'lens',
            effect: 'vignette',
            start: 1.0,
            end: 4.0,
          ),
          EditLayer(
            id: 'l_anamorphic',
            type: 'lens',
            effect: 'anamorphic',
            start: 1.5,
            end: 3.5,
          ),
          EditLayer(
            id: 'l_bloom',
            type: 'lens',
            effect: 'bloom',
            start: 1.5,
            end: 3.5,
          ),
        ],
      ),
    );
    final model = FlowModel(
      editor: editor,
      runner: _FakeRunner(),
      gallery: _FakeGallery(),
      initialPage: AppPage.edit,
    );

    await tester.pumpWidget(FrameFlowApp(model: model));
    await tester.pump();

    // At t = 0.0s (before all layer windows), no filter or lens overlay is active.
    expect(find.byKey(const Key('monitor-light-filter')), findsNothing);
    expect(find.byKey(const Key('monitor-active-effects')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-vignette')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-anamorphic')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-bloom')), findsNothing);

    // Scrub playhead to ~2.5s (inside all four active layers on an 8.0s timeline).
    final slider = find.byKey(const Key('playhead-slider'));
    final sliderBox = tester.renderObject<RenderBox>(slider);
    final sliderTopLeft = sliderBox.localToGlobal(Offset.zero);
    await tester.tapAt(
      Offset(
        sliderTopLeft.dx + sliderBox.size.width * (2.5 / 8.0),
        sliderTopLeft.dy + sliderBox.size.height / 2,
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('monitor-light-filter')), findsOneWidget);
    expect(find.byKey(const Key('monitor-lens-vignette')), findsOneWidget);
    expect(find.byKey(const Key('monitor-lens-anamorphic')), findsOneWidget);
    expect(find.byKey(const Key('monitor-lens-bloom')), findsOneWidget);
    expect(find.byKey(const Key('monitor-active-effects')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('monitor-active-effects')),
        matching: find.textContaining('Vignette'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('monitor-active-effects')),
        matching: find.textContaining('Anamorphic'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('monitor-active-effects')),
        matching: find.textContaining('Light'),
      ),
      findsOneWidget,
    );

    // Scrub playhead to ~6.5s (past all layer windows) -> filter & overlays disappear.
    await tester.tapAt(
      Offset(
        sliderTopLeft.dx + sliderBox.size.width * (6.5 / 8.0),
        sliderTopLeft.dy + sliderBox.size.height / 2,
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('monitor-light-filter')), findsNothing);
    expect(find.byKey(const Key('monitor-active-effects')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-vignette')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-anamorphic')), findsNothing);
    expect(find.byKey(const Key('monitor-lens-bloom')), findsNothing);
  });

  testWidgets('sequential playback switches preview mode automatically when crossing clip cuts', (tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final editor = TimelineEditor(
      project: const EditProject(
        clips: [
          EditClip(id: 'c1', src: '/tmp/normal.mp4', inPoint: 0, outPoint: 1.0),
          EditClip(id: 'c2', src: '/tmp/slowmo.mp4', inPoint: 0, outPoint: 2.0),
        ],
      ),
    );
    final model = FlowModel(
      editor: editor,
      runner: _FakeRunner(),
      gallery: _FakeGallery(),
      initialPage: AppPage.edit,
    );
    model.derivedPaths[DeriveMode.normal] = '/tmp/normal.mp4';
    model.derivedPaths[DeriveMode.slowMotion] = '/tmp/slowmo.mp4';

    await tester.pumpWidget(FrameFlowApp(model: model));
    await tester.pump();

    // Start sequential playback -> switches immediately to first clip's mode.
    await tester.tap(find.byKey(const Key('transport-play-pause')));
    await tester.pump();
    expect(model.activePreviewMode, DeriveMode.normal);

    // Advance past the 1.0s cut into clip c2 (slowmo).
    await tester.pump(const Duration(milliseconds: 1200));
    expect(model.activePreviewMode, DeriveMode.slowMotion);

    // Pause playback so no timer remains active at test end.
    await tester.tap(find.byKey(const Key('transport-play-pause')));
    await tester.pump();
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

class _FilmstripFakeRunner extends _FakeRunner {
  int extractedCount = 0;

  // Minimal valid 1x1 transparent PNG bytes (decoded by Image.file regardless of .jpg suffix).
  static const _onePixelPng = <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ];

  @override
  Future<FfmpegRunResult> runArguments(
    List<String> arguments, {
    void Function(double progress)? onProgress,
    Duration? expectedDuration,
  }) async {
    if (arguments.isNotEmpty) {
      final pattern = arguments.last;
      if (pattern.contains('%03d')) {
        for (var i = 1; i <= 4; i++) {
          final path = pattern.replaceAll(
            '%03d',
            i.toString().padLeft(3, '0'),
          );
          File(path)
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(_onePixelPng);
        }
        extractedCount += 1;
      }
    }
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
