import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/sampling.dart';

void main() {
  test('normal speed from 240 fps keeps every 8th frame', () {
    final plan = planDerivation(mode: DeriveMode.normal, sourceFps: 240);

    expect(plan.outputFps, 30);
    expect(plan.stride, 8);
    expect(plan.nominalSpeed, 1);
    expect(plan.isExact, isTrue);
    expect(plan.selectionLabel, 'Keeps every 8th frame');
    expect(plan.timingLabel, 'Real time · 30 fps');

    final indexes = plan.keptFrameIndices(240);
    expect(indexes, hasLength(30));
    expect(indexes.first, 0);
    expect(indexes.last, 232);
    expect(indexes[1] - indexes[0], 8);
    expect(plan.outputDurationSeconds(240), 1);
  });

  test('slow motion retimes every 240 fps frame to 30 fps', () {
    final plan = planDerivation(mode: DeriveMode.slowMotion, sourceFps: 240);

    expect(plan.stride, 1);
    expect(plan.outputFps, 30);
    expect(plan.nominalSpeed, 0.125);
    expect(plan.isExact, isTrue);
    expect(plan.selectionLabel, 'Keeps every frame');
    expect(plan.timingLabel, '8× slower · 30 fps');
    expect(plan.keptFrameCount(240), 240);
    expect(plan.outputDurationSeconds(240), 8);
  });

  test('120 fps slow motion is 4× slower', () {
    final plan = planDerivation(mode: DeriveMode.slowMotion, sourceFps: 120);

    expect(plan.stride, 1);
    expect(plan.timingLabel, '4× slower · 30 fps');
  });

  test('time-lapse keeps every 64th frame for an 8× speedup', () {
    final plan = planDerivation(mode: DeriveMode.timeLapse, sourceFps: 240);

    expect(plan.timeLapseFactor, 8);
    expect(plan.stride, 64);
    expect(plan.outputFps, 30);
    expect(plan.nominalSpeed, 8);
    expect(plan.isExact, isTrue);
    expect(plan.selectionLabel, 'Keeps every 64th frame');
    expect(plan.timingLabel, '8× faster · 30 fps');
    expect(plan.keptFrameIndices(240), [0, 64, 128, 192]);
  });

  test('cinematic delivery is 24 fps real time', () {
    final plan = planDerivation(mode: DeriveMode.cinematic, sourceFps: 240);

    expect(plan.outputFps, 24);
    expect(plan.stride, 10);
    expect(plan.isExact, isTrue);
    expect(plan.selectionLabel, 'Keeps every 10th frame');
    expect(plan.timingLabel, 'Real time · 24 fps');
    expect(plan.keptFrameCount(240), 24);
    expect(plan.outputDurationSeconds(240), 1);
  });

  test('inexact ratios round the stride and report the real speed', () {
    final plan = planDerivation(mode: DeriveMode.cinematic, sourceFps: 60);

    expect(plan.stride, 3);
    expect(plan.isExact, isFalse);
    expect(plan.nominalSpeed, 1.2);
    expect(plan.timingLabel, '1.2× faster · 24 fps');
  });

  test('60 fps normal speed keeps every 2nd frame', () {
    final plan = planDerivation(mode: DeriveMode.normal, sourceFps: 60);

    expect(plan.stride, 2);
    expect(plan.isExact, isTrue);
    expect(plan.selectionLabel, 'Keeps every 2nd frame');
  });

  test('empty and short masters keep a stable frame count', () {
    final plan = planDerivation(mode: DeriveMode.normal, sourceFps: 240);

    expect(plan.keptFrameCount(0), 0);
    expect(plan.keptFrameIndices(0), isEmpty);
    expect(plan.keptFrameIndices(1), [0]);
    expect(plan.keptFrameIndices(9), [0, 8]);
  });

  test('rejects frame rates the master cannot supply', () {
    expect(
      () => planDerivation(mode: DeriveMode.normal, sourceFps: 0),
      throwsArgumentError,
    );
    final upscale = planDerivation(
      mode: DeriveMode.normal,
      sourceFps: 24,
      outputFps: 30,
    );
    expect(upscale.outputFps, 30);
    expect(upscale.stride, 1);
    expect(
      () => planDerivation(
        mode: DeriveMode.slowMotion,
        sourceFps: 24,
        outputFps: 30,
      ),
      throwsArgumentError,
    );
    expect(
      () => planDerivation(
        mode: DeriveMode.timeLapse,
        sourceFps: 240,
        timeLapseFactor: 1,
      ),
      throwsArgumentError,
    );
    expect(
      () => planDerivation(
        mode: DeriveMode.normal,
        sourceFps: 240,
      ).keptFrameCount(-1),
      throwsArgumentError,
    );
  });

  test('ordinals cover the usual English endings', () {
    expect(ordinal(1), '1st');
    expect(ordinal(2), '2nd');
    expect(ordinal(3), '3rd');
    expect(ordinal(8), '8th');
    expect(ordinal(11), '11th');
    expect(ordinal(12), '12th');
    expect(ordinal(13), '13th');
    expect(ordinal(21), '21st');
    expect(ordinal(22), '22nd');
    expect(ordinal(23), '23rd');
  });
}
