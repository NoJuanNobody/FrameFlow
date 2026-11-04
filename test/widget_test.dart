import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/app/frameflow_app.dart';

void main() {
  testWidgets('pick a video, open effects, then land on saved', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      tester.view.physicalSize = const Size(393, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const FrameFlowApp());
      await tester.pump();

      expect(find.text('FrameFlow'), findsOneWidget);
      expect(find.text('Turn one video into four'), findsOneWidget);
      expect(find.text('Choose from Photos'), findsOneWidget);
      expect(find.text('240 fps'), findsWidgets);
      expect(find.byTooltip('Settings'), findsOneWidget);

      await tester.tap(find.byKey(const Key('clip-sample-1')));
      await tester.pump();
      expect(find.text('Creating versions'), findsOneWidget);
      expect(find.text('Slow Motion'), findsOneWidget);
      expect(find.text('8x · every frame'), findsOneWidget);

      await tester.tap(find.byKey(const Key('effects-slow')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Lens'), findsOneWidget);
      expect(find.text('Time'), findsOneWidget);
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Fisheye'), findsOneWidget);

      await tester.tap(find.text('Time'));
      await tester.pump();
      expect(find.text('Reverse'), findsWidgets);

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump();
      expect(find.text('Saved to Camera Roll'), findsOneWidget);
      expect(find.text('Choose Another Video'), findsOneWidget);
      expect(find.text('View in Photos'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('settings holds the key, model, and HDR switch', (tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const FrameFlowApp());
    await tester.pump();

    await tester.tap(find.byKey(const Key('open-settings')));
    await tester.pump();
    expect(find.text('OpenRouter API key'), findsOneWidget);
    expect(find.text('Cloud transcription'), findsOneWidget);
    expect(find.text('Monthly spend cap'), findsOneWidget);
    expect(find.text('HDR HLG 10-bit HEVC'), findsOneWidget);
    expect(find.text('Licenses'), findsOneWidget);
  });
}
