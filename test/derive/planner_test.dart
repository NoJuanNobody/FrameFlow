import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/planner.dart';
import 'package:frameflow/derive/sampling.dart';

void main() {
  const planner = DerivePlanner();

  ClipProbe clip({
    required int fps,
    int seconds = 12,
    bool slow = false,
    int? nominal,
    String? transfer,
    String? pixFmt,
  }) {
    return ClipProbe(
      frameRate: fps,
      nominalFrameRate: nominal,
      duration: Duration(seconds: seconds),
      width: 1920,
      height: 1080,
      photosSlowMotion: slow,
      colorTransfer: transfer,
      pixFmt: pixFmt,
    );
  }

  test('240 fps slow motion is 8× and lasts frameCount/30', () {
    final probe = clip(fps: 240);
    final version = planner.planMode(DeriveMode.slowMotion, probe);
    final plan = version.plan!;

    expect(plan.stride, 1);
    expect(plan.outputFps, 30);
    expect(plan.nominalSpeed, 0.125);
    expect(version.outputSeconds(probe), probe.resolvedFrameCount / 30);
  });

  test('120 fps is tagged and slows by 4×', () {
    final info = assessFrameRate(120);
    expect(info.tag, '120 fps');
    expect(info.note, contains('4'));
    final plan = planner.planMode(DeriveMode.slowMotion, clip(fps: 120)).plan!;
    expect(plan.sourceFps / (plan.stride * plan.outputFps), 4);
  });

  test('60 fps warns that slow motion is only 2×', () {
    final info = assessFrameRate(60);
    expect(info.warning, contains('2'));
    expect(planner.planMode(DeriveMode.slowMotion, clip(fps: 60)).enabled, isTrue);
  });

  test('30 fps turns slow motion off unless smooth mode is allowed', () {
    final probe = clip(fps: 30, seconds: 2);
    expect(planner.planMode(DeriveMode.slowMotion, probe).enabled, isFalse);
    const smooth = DerivePlanner(smoothSlowMotion: true, allowLongSmooth: true);
    expect(smooth.planMode(DeriveMode.slowMotion, probe).enabled, isTrue);
  });

  test('automatic time-lapse keeps at least two seconds when it can', () {
    final twelve = clip(fps: 240, seconds: 12);
    final plan = planner.planMode(DeriveMode.timeLapse, twelve).plan!;
    expect(plan.timeLapseFactor, 6);
    expect(plan.stride, 48);
    expect(planner.planMode(DeriveMode.timeLapse, twelve).outputSeconds(twelve), greaterThanOrEqualTo(2));

    final thirty = clip(fps: 240, seconds: 30);
    final fast = planner.planMode(DeriveMode.timeLapse, thirty).plan!;
    expect(fast.timeLapseFactor, 15);
    expect(fast.stride, 120);
  });

  test('an explicit lapse factor still overrides the automatic speed', () {
    const fixed = DerivePlanner(timeLapseFactor: 8);
    final plan = fixed.planMode(DeriveMode.timeLapse, clip(fps: 240)).plan!;
    expect(plan.stride, 64);
    expect(plan.nominalSpeed, 8);
  });

  test('a Photos slo-mo file under 100 fps is rejected', () {
    expect(slowMotionImportError(clip(fps: 30, slow: true)), contains('under 100'));
    expect(slowMotionImportError(clip(fps: 240, slow: true)), isNull);
  });

  test('VFR is detected from nominal versus average rate', () {
    final probe = clip(fps: 30, nominal: 240);
    expect(probe.isVariable, isTrue);
    expect(vfrNotice(probe), contains('Variable frame rate'));
    final steady = clip(fps: 240, nominal: 240);
    expect(steady.isVariable, isFalse);
  });

  test('HDR is detected from transfer, pixel format, or Dolby Vision', () {
    expect(clip(fps: 60, transfer: 'arib-std-b67').isHdr, isTrue);
    expect(clip(fps: 60, pixFmt: 'yuv420p10le').isHdr, isTrue);
    expect(const ClipProbe(frameRate: 60, dolbyVision: true).isHdr, isTrue);
    expect(clip(fps: 60).isHdr, isFalse);
  });
}
