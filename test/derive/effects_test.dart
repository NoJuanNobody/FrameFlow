import 'package:flutter_test/flutter_test.dart';
import 'package:frameflow/derive/effects.dart';
import 'package:frameflow/derive/sampling.dart';

void main() {
  const context = EffectContext(
    outputFps: 30,
    versionDuration: Duration(seconds: 8),
  );

  test('chain order is time, then lens, then light', () {
    final compiled = compileEffects(const [
      EffectSpec(id: EffectId.brightness, enabled: true, amount: 0.1),
      EffectSpec(id: EffectId.vignette, enabled: true, amount: 0.5),
      EffectSpec(id: EffectId.speedUp, enabled: true, amount: 2),
    ], context);

    final filter = compiled.videoFilter!;
    expect(filter.indexOf('setpts'), lessThan(filter.indexOf('vignette')));
    expect(filter.indexOf('vignette'), lessThan(filter.indexOf('eq=brightness')));
  });

  test('every ffmpeg lens effect emits its filter token and background blur requires native segmentation', () {
    const tokens = {
      EffectId.fisheye: 'v360=input=flat:output=fisheye',
      EffectId.vignette: 'vignette',
      EffectId.filmGrain: 'noise=alls=',
      EffectId.rgbSplit: 'chromashift=cbh=',
      EffectId.bloom: 'blend=all_mode=screen',
      EffectId.halation: 'colorchannelmixer',
      EffectId.tiltShift: 'gblur=sigma=14',
      EffectId.anamorphic: 'crop=iw:iw/2.39',
      EffectId.barrelWarp: 'lenscorrection',
      EffectId.lightLeaks: 'geq=',
      EffectId.lensFlare: 'geq=',
      EffectId.motionBlur: 'tmix=frames=',
      EffectId.softEdges: 'gblur=sigma=16',
    };
    expect(tokens, hasLength(13));
    for (final entry in tokens.entries) {
      final compiled = compileEffects([
        EffectSpec(id: entry.key, enabled: true, amount: 0.5, preset: 'medium'),
      ], context);
      expect(compiled.videoFilter, contains(entry.value), reason: entry.key.name);
      expect(compiled.todos, isEmpty);
    }

    final blur = compileEffects(const [
      EffectSpec(id: EffectId.backgroundBlur, enabled: true),
    ], context);
    expect(blur.requiresSubjectSegmentation, isTrue);
    expect(blur.videoFilter, isNull);
  });

  test('fisheye uses a circle fov unless full frame is on', () {
    final circle = compileEffects(const [
      EffectSpec(id: EffectId.fisheye, enabled: true, preset: 'medium'),
    ], context);
    expect(circle.videoFilter, contains('ih_fov=70'));
    expect(circle.videoFilter, contains('d_fov=100'));
    final full = compileEffects(const [
      EffectSpec(id: EffectId.fisheye, enabled: true, preset: 'medium', flag: true),
    ], context);
    expect(full.videoFilter, contains('d_fov=140'));
  });

  test('v360, minterpolate, and reverse do not use enable=', () {
    expect(
      effectSupportsTimeline(const EffectSpec(id: EffectId.fisheye, enabled: true)),
      isFalse,
    );
    expect(
      effectSupportsTimeline(const EffectSpec(id: EffectId.reverse, enabled: true)),
      isFalse,
    );
    expect(
      effectSupportsTimeline(
        const EffectSpec(id: EffectId.slowDown, enabled: true, amount: 0.5, flag: true),
      ),
      isFalse,
    );
    final window = windowedEffect(
      const EffectSpec(id: EffectId.fisheye, enabled: true, preset: 'subtle'),
      context,
      1,
      2,
    );
    expect(window, contains('overlay=enable='));
    expect(window, isNot(contains(':enable=')));
  });

  test('a timeline filter gets enable between the layer times', () {
    final window = windowedEffect(
      const EffectSpec(id: EffectId.vignette, enabled: true, amount: 0.5),
      context,
      1,
      3,
    );
    expect(window, contains("enable='between(t,1,3)'"));
  });

  test('names follow the plan, and the plain file is a different path', () {
    expect(
      frameFlowOutputName('skate', DeriveMode.slowMotion),
      'FrameFlow_skate_slowmo.mp4',
    );
    expect(
      frameFlowOutputName('skate', DeriveMode.slowMotion, effects: true),
      'FrameFlow_skate_slowmo_fx.mp4',
    );
    expect(effectsFileName('FrameFlow_skate_slowmo.mp4'), 'FrameFlow_skate_slowmo_fx.mp4');
  });

  test('dreamy slow-mo turns on fisheye, vignette, and warmth', () {
    final mixed = applyPreset(defaultEffectSpecs(), dreamySlowMo);
    final on = mixed.where((spec) => spec.enabled).map((spec) => spec.id);
    expect(on, [EffectId.fisheye, EffectId.vignette, EffectId.warmth]);
  });
}
