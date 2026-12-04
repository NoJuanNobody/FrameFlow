import 'sampling.dart';

/// Optional looks and timing added on top of one derived version.
///
/// The plain version is unchanged. A mix of these effects is encoded as an
/// extra `*_fx` file. Filters run after the version's own frame selection,
/// in this order: time, then lens, then light.
///
/// Each [EffectSpec] is data. [compileEffects] is the pure function that
/// turns a mix into ffmpeg filter strings.

enum EffectGroup { time, lens, light }

enum EffectId {
  // Time. These run first.
  slowDown,
  speedUp,
  timeStretch,
  reverse,

  // Lens, in the order from the implementation plan.
  fisheye,
  vignette,
  filmGrain,
  rgbSplit,
  bloom,
  halation,
  tiltShift,
  anamorphic,
  barrelWarp,
  lightLeaks,
  lensFlare,
  motionBlur,
  softEdges,
  backgroundBlur,

  // Light editor. This runs last.
  brightness,
  contrast,
  saturation,
  exposure,
  highlights,
  shadows,
  warmth,
  tint,
  vibrance,
  sharpness,
}

/// What the sheet shows besides the on/off toggle.
enum EffectControl { none, slider, presets }

class EffectCatalogEntry {
  const EffectCatalogEntry({
    required this.id,
    required this.group,
    required this.title,
    required this.summary,
    required this.control,
    this.min = 0,
    this.max = 1,
    this.defaultAmount = 0,
    this.sliderLabel = '',
    this.presets = const [],
    this.defaultPreset,
    this.implemented = true,
    this.todo,
    this.longEncode = false,
  });

  final EffectId id;
  final EffectGroup group;
  final String title;
  final String summary;
  final EffectControl control;
  final double min;
  final double max;
  final double defaultAmount;
  final String sliderLabel;
  final List<String> presets;
  final String? defaultPreset;
  final bool implemented;

  /// Set for effects that are listed but not built yet.
  final String? todo;

  /// Effects 10 and 13 are expected to take a long time.
  final bool longEncode;
}

const anamorphicStreaksTodo =
    'TODO(effects): Anamorphic light streaks need a wide horizontal blur. '
    'The 2.39:1 crop or bars are applied; the streaks are not '
    '(plan 4b effect 7, step 7e).';

const effectCatalog = <EffectCatalogEntry>[
  EffectCatalogEntry(
    id: EffectId.slowDown,
    group: EffectGroup.time,
    title: 'Slow down',
    summary: 'Play this version more slowly, from 0.5× to 0.125×.',
    control: EffectControl.slider,
    min: 0.125,
    max: 0.5,
    defaultAmount: 0.5,
    sliderLabel: 'Speed',
  ),
  EffectCatalogEntry(
    id: EffectId.speedUp,
    group: EffectGroup.time,
    title: 'Speed up',
    summary: 'Play this version faster, from 1.25× to 16×.',
    control: EffectControl.slider,
    min: 1.25,
    max: 16,
    defaultAmount: 2,
    sliderLabel: 'Speed',
  ),
  EffectCatalogEntry(
    id: EffectId.timeStretch,
    group: EffectGroup.time,
    title: 'Time stretch',
    summary: 'Fit this version to a length you set, such as 15 seconds.',
    control: EffectControl.slider,
    min: 3,
    max: 60,
    defaultAmount: 15,
    sliderLabel: 'Seconds',
  ),
  EffectCatalogEntry(
    id: EffectId.reverse,
    group: EffectGroup.time,
    title: 'Reverse',
    summary: 'Play backwards, or forward and then back as a boomerang.',
    control: EffectControl.presets,
    presets: ['reverse', 'boomerang'],
    defaultPreset: 'reverse',
  ),
  EffectCatalogEntry(
    id: EffectId.fisheye,
    group: EffectGroup.lens,
    title: 'Fisheye',
    summary: 'Ultra-wide curved lens. Subtle, Medium, or Full.',
    control: EffectControl.presets,
    presets: ['subtle', 'medium', 'full'],
    defaultPreset: 'medium',
  ),
  EffectCatalogEntry(
    id: EffectId.vignette,
    group: EffectGroup.lens,
    title: 'Vignette',
    summary: 'Darken the edges so the subject holds the frame.',
    control: EffectControl.slider,
    min: 0.15,
    max: 1,
    defaultAmount: 0.5,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.filmGrain,
    group: EffectGroup.lens,
    title: 'Film grain',
    summary: 'Grain that changes on every frame.',
    control: EffectControl.slider,
    min: 5,
    max: 60,
    defaultAmount: 20,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.rgbSplit,
    group: EffectGroup.lens,
    title: 'RGB split',
    summary: 'Pull the red and blue edges apart.',
    control: EffectControl.slider,
    min: 1,
    max: 24,
    defaultAmount: 6,
    sliderLabel: 'Pixels',
  ),
  EffectCatalogEntry(
    id: EffectId.bloom,
    group: EffectGroup.lens,
    title: 'Bloom',
    summary: 'Soft glow on the highlights.',
    control: EffectControl.none,
    longEncode: false,
  ),
  EffectCatalogEntry(
    id: EffectId.halation,
    group: EffectGroup.lens,
    title: 'Halation',
    summary: 'Red-orange glow around bright edges.',
    control: EffectControl.none,
    longEncode: false,
  ),
  EffectCatalogEntry(
    id: EffectId.tiltShift,
    group: EffectGroup.lens,
    title: 'Tilt-shift',
    summary: 'A sharp band in the middle and a blurred, saturated frame.',
    control: EffectControl.none,
    longEncode: false,
  ),
  EffectCatalogEntry(
    id: EffectId.anamorphic,
    group: EffectGroup.lens,
    title: 'Anamorphic',
    summary: '2.39:1 crop, or the same crop with black bars.',
    control: EffectControl.presets,
    presets: ['crop', 'bars'],
    defaultPreset: 'crop',
  ),
  EffectCatalogEntry(
    id: EffectId.barrelWarp,
    group: EffectGroup.lens,
    title: 'Barrel warp',
    summary: 'Bend the frame outward or inward.',
    control: EffectControl.slider,
    min: -1,
    max: 1,
    defaultAmount: 0.4,
    sliderLabel: 'Bend',
  ),
  EffectCatalogEntry(
    id: EffectId.lightLeaks,
    group: EffectGroup.lens,
    title: 'Light leaks',
    summary: 'Warm light drifting across the frame.',
    control: EffectControl.none,
    longEncode: false,
  ),
  EffectCatalogEntry(
    id: EffectId.lensFlare,
    group: EffectGroup.lens,
    title: 'Lens flare',
    summary: 'Flare or star points on the brightest lights.',
    control: EffectControl.none,
    longEncode: true,
  ),
  EffectCatalogEntry(
    id: EffectId.motionBlur,
    group: EffectGroup.lens,
    title: 'Motion blur',
    summary: 'Blend neighbors to mimic a 90°, 180°, or 360° shutter.',
    control: EffectControl.presets,
    presets: ['90', '180', '360'],
    defaultPreset: '180',
  ),
  EffectCatalogEntry(
    id: EffectId.softEdges,
    group: EffectGroup.lens,
    title: 'Soft edges',
    summary: 'Blur the edges and keep the center sharp.',
    control: EffectControl.none,
    longEncode: false,
  ),
  EffectCatalogEntry(
    id: EffectId.backgroundBlur,
    group: EffectGroup.lens,
    title: 'Background blur',
    summary: 'Blur everything behind the subject.',
    control: EffectControl.none,
    longEncode: true,
  ),
  EffectCatalogEntry(
    id: EffectId.brightness,
    group: EffectGroup.light,
    title: 'Brightness',
    summary: 'Lift or drop the whole frame.',
    control: EffectControl.slider,
    min: -0.5,
    max: 0.5,
    defaultAmount: 0.1,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.contrast,
    group: EffectGroup.light,
    title: 'Contrast',
    summary: 'Separate the darks and the lights.',
    control: EffectControl.slider,
    min: 0.5,
    max: 1.5,
    defaultAmount: 1.15,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.saturation,
    group: EffectGroup.light,
    title: 'Saturation',
    summary: 'How strong the color is.',
    control: EffectControl.slider,
    min: 0,
    max: 2,
    defaultAmount: 1.2,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.exposure,
    group: EffectGroup.light,
    title: 'Exposure',
    summary: 'Stops brighter or darker.',
    control: EffectControl.slider,
    min: -2,
    max: 2,
    defaultAmount: 0.3,
    sliderLabel: 'Stops',
  ),
  EffectCatalogEntry(
    id: EffectId.highlights,
    group: EffectGroup.light,
    title: 'Highlights',
    summary: 'Only the bright end of the frame.',
    control: EffectControl.slider,
    min: -1,
    max: 1,
    defaultAmount: 0.2,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.shadows,
    group: EffectGroup.light,
    title: 'Shadows',
    summary: 'Only the dark end of the frame.',
    control: EffectControl.slider,
    min: -1,
    max: 1,
    defaultAmount: 0.15,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.warmth,
    group: EffectGroup.light,
    title: 'Warmth',
    summary: 'Color temperature, from cool to warm.',
    control: EffectControl.slider,
    min: 2500,
    max: 9000,
    defaultAmount: 7500,
    sliderLabel: 'Kelvin',
  ),
  EffectCatalogEntry(
    id: EffectId.tint,
    group: EffectGroup.light,
    title: 'Tint',
    summary: 'Green toward the positive end, magenta toward the negative.',
    control: EffectControl.slider,
    min: -1,
    max: 1,
    defaultAmount: 0.15,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.vibrance,
    group: EffectGroup.light,
    title: 'Vibrance',
    summary: 'Color that lifts the duller tones first.',
    control: EffectControl.slider,
    min: -1,
    max: 1,
    defaultAmount: 0.3,
    sliderLabel: 'Amount',
  ),
  EffectCatalogEntry(
    id: EffectId.sharpness,
    group: EffectGroup.light,
    title: 'Sharpness',
    summary: 'Crispen edges without a full contrast lift.',
    control: EffectControl.slider,
    min: 0,
    max: 2,
    defaultAmount: 0.8,
    sliderLabel: 'Amount',
  ),
];

EffectCatalogEntry catalogEntry(EffectId id) {
  for (final entry in effectCatalog) {
    if (entry.id == id) return entry;
  }
  throw ArgumentError('No catalog entry for $id.');
}

/// One effect and the settings the sheet is currently holding.
class EffectSpec {
  const EffectSpec({
    required this.id,
    required this.enabled,
    this.amount = 0,
    this.preset,
    this.flag = false,
  });

  final EffectId id;
  final bool enabled;

  /// Slider value. Ignored by effects that use a preset only.
  final double amount;

  /// Named choice, such as `medium`, `crop`, or `boomerang`.
  final String? preset;

  /// Extra on/off inside an effect.
  ///
  /// Slow down: fill in frames with interpolation.
  /// Fisheye: full frame when true, circle when false.
  /// Anamorphic: light streaks requested (not built yet).
  final bool flag;

  EffectGroup get group => catalogEntry(id).group;

  bool get implemented => catalogEntry(id).implemented;

  String? get todo => catalogEntry(id).todo;

  EffectSpec copyWith({
    bool? enabled,
    double? amount,
    String? preset,
    bool? flag,
  }) {
    return EffectSpec(
      id: id,
      enabled: enabled ?? this.enabled,
      amount: amount ?? this.amount,
      preset: preset ?? this.preset,
      flag: flag ?? this.flag,
    );
  }
}

/// Every effect, off, with the default slider or preset ready.
List<EffectSpec> defaultEffectSpecs() {
  return [
    for (final entry in effectCatalog)
      EffectSpec(
        id: entry.id,
        enabled: false,
        amount: entry.defaultAmount,
        preset: entry.defaultPreset,
      ),
  ];
}

/// A saved mix. Settings can later store one of these per version.
class EffectPreset {
  const EffectPreset({required this.name, required this.effects});

  final String name;
  final List<EffectSpec> effects;
}

/// Example mix named in the plan. Fisheye, vignette, and a warmer grade.
const dreamySlowMo = EffectPreset(
  name: 'Dreamy slow-mo',
  effects: [
    EffectSpec(id: EffectId.fisheye, enabled: true, preset: 'subtle'),
    EffectSpec(id: EffectId.vignette, enabled: true, amount: 0.5),
    EffectSpec(id: EffectId.warmth, enabled: true, amount: 7500),
  ],
);

/// Applies [preset] onto a full catalog list.
///
/// Effects named in the preset replace those rows. Everything else turns off
/// so the saved mix is what gets encoded.
List<EffectSpec> applyPreset(List<EffectSpec> current, EffectPreset preset) {
  final byId = {for (final spec in preset.effects) spec.id: spec};
  return [
    for (final spec in current) byId[spec.id] ?? spec.copyWith(enabled: false),
  ];
}

/// Frame stats for the light editor's Auto button.
///
/// A later probe will measure one decoded frame. Callers can pass a
/// measurement they already have.
class LightMeasurement {
  const LightMeasurement({required this.averageLuma, required this.contrast});

  /// 0 is black, 1 is white.
  final double averageLuma;

  /// Spread of the luma, 0 to 1.
  final double contrast;
}

/// Turns brightness and contrast on from a measurement. Other light rows
/// are left as they are.
List<EffectSpec> autoLight(List<EffectSpec> current, LightMeasurement measured) {
  final brightness = (0.45 - measured.averageLuma).clamp(-0.5, 0.5);
  final contrast = (1 + (0.22 - measured.contrast)).clamp(0.5, 1.5);
  return [
    for (final spec in current)
      switch (spec.id) {
        EffectId.brightness => spec.copyWith(
          enabled: true,
          amount: brightness.toDouble(),
        ),
        EffectId.contrast => spec.copyWith(
          enabled: true,
          amount: contrast.toDouble(),
        ),
        _ => spec,
      },
  ];
}

/// Turns every light control off and restores its default amount.
List<EffectSpec> resetLight(List<EffectSpec> current) {
  return [
    for (final spec in current)
      if (spec.group == EffectGroup.light)
        EffectSpec(
          id: spec.id,
          enabled: false,
          amount: catalogEntry(spec.id).defaultAmount,
          preset: catalogEntry(spec.id).defaultPreset,
        )
      else
        spec,
  ];
}

/// Timing of the version these effects sit on.
class EffectContext {
  const EffectContext({required this.outputFps, this.versionDuration = Duration.zero});

  final int outputFps;
  final Duration versionDuration;

  double get versionSeconds => versionDuration.inMicroseconds / 1000000;
}

/// Filters for one enabled mix, already ordered time → lens → light.
class CompiledEffects {
  const CompiledEffects({
    required this.videoFilter,
    required this.audioFilter,
    required this.muteAudio,
    required this.todos,
    this.graph = false,
    this.requiresSubjectSegmentation = false,
  });

  final String? videoFilter;
  final String? audioFilter;
  final bool muteAudio;

  /// True when the video filter is a filter_complex graph, not a -vf chain.
  final bool graph;

  /// True when [EffectId.backgroundBlur] is enabled and requires native
  /// subject segmentation (Apple Vision on iOS, ML Kit on Android).
  final bool requiresSubjectSegmentation;

  /// Enabled effects that do not have a filter yet, plus partial TODOs.
  final List<String> todos;

  bool get hasVideo => videoFilter != null && videoFilter!.isNotEmpty;
}

/// Puts the version's own filter in front of an effect chain.
///
/// Boomerang graphs use `;`, so the version filter is prefixed onto the
/// linear section before `split`.
String composeVideoFilter(String versionFilter, CompiledEffects effects) {
  if (!effects.hasVideo) return versionFilter;
  if (!effects.graph) return '$versionFilter,${effects.videoFilter}';
  return '[0:v]$versionFilter[base];${effects.videoFilter}';
}

CompiledEffects compileEffects(List<EffectSpec> effects, EffectContext context) {
  final ordered = [...effects]..sort((a, b) {
    final ai = effectCatalog.indexWhere((entry) => entry.id == a.id);
    final bi = effectCatalog.indexWhere((entry) => entry.id == b.id);
    return ai.compareTo(bi);
  });

  final beforeBoomerang = <String>[];
  final afterBoomerang = <String>[];
  final audio = <String>[];
  final todos = <String>[];
  String? boomerang;
  var mute = false;
  var sawBoomerang = false;
  var requiresSubjectSegmentation = false;

  for (final spec in ordered) {
    if (!spec.enabled) continue;
    if (spec.id == EffectId.backgroundBlur) {
      requiresSubjectSegmentation = true;
      continue;
    }
    final entry = catalogEntry(spec.id);
    if (!entry.implemented) {
      if (entry.todo != null) todos.add(entry.todo!);
      continue;
    }
    // Streaks are part of the anamorphic filter when [EffectSpec.flag] is set.
    if (_mutesAudio(spec, context)) mute = true;
    final audioFilter = _audioFilter(spec, context);
    if (audioFilter != null) audio.add(audioFilter);

    final video = _videoFilter(spec, context);
    if (video == null) continue;
    final isBoomerang =
        spec.id == EffectId.reverse && (spec.preset ?? 'reverse') == 'boomerang';
    if (isBoomerang) {
      boomerang = video;
      sawBoomerang = true;
      continue;
    }
    if (!sawBoomerang && spec.group == EffectGroup.time) {
      beforeBoomerang.add(video);
    } else {
      afterBoomerang.add(video);
    }
  }

  final videoParts = <String>[...beforeBoomerang];
  if (boomerang != null) videoParts.add(boomerang);
  videoParts.addAll(afterBoomerang);
  final graph = videoParts.any((part) => part.contains('{in}') || part.contains(';'));
  final video = videoParts.isEmpty
      ? null
      : graph
      ? _assembleGraph(videoParts)
      : videoParts.join(',');

  return CompiledEffects(
    videoFilter: video,
    audioFilter: mute || audio.isEmpty ? null : audio.join(','),
    muteAudio: mute,
    todos: todos,
    graph: graph,
    requiresSubjectSegmentation: requiresSubjectSegmentation,
  );
}

/// Turns `{in}` / `{out}` / `{id}` pieces into one filter_complex body
/// that reads `[base]` and writes `[vout]`.
String _assembleGraph(List<String> parts) {
  final buf = StringBuffer();
  var current = 'base';
  for (var i = 0; i < parts.length; i++) {
    final id = 'e$i';
    final next = i == parts.length - 1 ? 'vout' : 'v$i';
    final filled = parts[i].replaceAll('{id}', id);
    if (filled.contains('{in}')) {
      buf.write(
        filled.replaceAll('{in}', '[$current]').replaceAll('{out}', '[$next];'),
      );
    } else {
      buf.write('[$current]$filled[$next];');
    }
    current = next;
  }
  final text = buf.toString();
  return text.endsWith(';') ? text.substring(0, text.length - 1) : text;
}

/// `FrameFlow_skate_slowmo_fx.mp4` from a plain version path or stem.
String effectsFileName(String plainPath) {
  final slash = plainPath.lastIndexOf(RegExp(r'[\\/]'));
  final dir = slash < 0 ? '' : plainPath.substring(0, slash + 1);
  final name = slash < 0 ? plainPath : plainPath.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$dir${name}_fx';
  return '$dir${name.substring(0, dot)}_fx${name.substring(dot)}';
}

/// Plan file name for one version, with or without the effects suffix.
String frameFlowOutputName(
  String clip,
  DeriveMode mode, {
  bool effects = false,
}) {
  final suffix = switch (mode) {
    DeriveMode.slowMotion => 'slowmo',
    DeriveMode.normal => 'normal',
    DeriveMode.timeLapse => 'timelapse',
    DeriveMode.cinematic => 'cinematic',
  };
  final fx = effects ? '_fx' : '';
  return 'FrameFlow_${clip}_$suffix$fx.mp4';
}

String? _videoFilter(EffectSpec spec, EffectContext context) {
  switch (spec.id) {
    case EffectId.slowDown:
      final speed = _clamp(spec.amount, 0.125, 0.5);
      final factor = _fmt(1 / speed);
      final setpts = 'setpts=$factor*PTS';
      if (!spec.flag) return setpts;
      final filled = (context.outputFps / speed).round();
      return 'minterpolate=fps=$filled:mi_mode=mci,$setpts';
    case EffectId.speedUp:
      final speed = _clamp(spec.amount, 1.25, 16);
      return 'setpts=PTS/${_fmt(speed)}';
    case EffectId.timeStretch:
      final target = _clamp(spec.amount, 1, 120);
      final current = context.versionSeconds;
      if (current <= 0 || target <= 0) return null;
      final factor = target / current;
      if (factor >= 1) return 'setpts=${_fmt(factor)}*PTS';
      return 'setpts=PTS/${_fmt(1 / factor)}';
    case EffectId.reverse:
      if ((spec.preset ?? 'reverse') == 'boomerang') {
        return '{in}split[{id}f][{id}b];[{id}b]reverse[{id}r];[{id}f][{id}r]concat=n=2:v=1:a=0{out}';
      }
      return 'reverse';
    case EffectId.fisheye:
      final fov = switch (spec.preset ?? 'medium') {
        'subtle' => 100,
        'full' => 180,
        _ => 140,
      };
      final fullFrame = spec.flag ? ':d_fov=$fov' : ':d_fov=${fov - 40}';
      return 'v360=input=flat:output=fisheye:ih_fov=70:iv_fov=70:h_fov=$fov:v_fov=$fov$fullFrame';
    case EffectId.vignette:
      final amount = _clamp(spec.amount, 0.05, 1);
      if ((amount - 0.5).abs() < 1e-6) return 'vignette=angle=PI/4';
      return 'vignette=angle=${_fmt(amount * 3.141592653589793 / 2)}';
    case EffectId.filmGrain:
      final strength = _clamp(spec.amount, 1, 100).round();
      return 'noise=alls=$strength:allf=t';
    case EffectId.rgbSplit:
      final pixels = _clamp(spec.amount, 1, 40).round();
      return 'chromashift=cbh=$pixels:crh=-$pixels';
    case EffectId.anamorphic:
      const crop = 'crop=iw:iw/2.39';
      final framed = (spec.preset ?? 'crop') == 'bars'
          ? '$crop,pad=iw:iw*9/16:(ow-iw)/2:(oh-ih)/2:black'
          : crop;
      if (!spec.flag) return framed;
      return '$framed,gblur=sigma=24:sigmaV=1';
    case EffectId.barrelWarp:
      final k1 = _clamp(spec.amount, -1, 1) * 0.5;
      return 'lenscorrection=cx=0.5:cy=0.5:k1=${_fmt(k1)}:k2=0';
    case EffectId.motionBlur:
      final frames = switch (spec.preset ?? '180') {
        '90' => 2,
        '360' => 5,
        _ => 3,
      };
      return 'tmix=frames=$frames';
    case EffectId.brightness:
      return 'eq=brightness=${_fmt(spec.amount)}';
    case EffectId.contrast:
      return 'eq=contrast=${_fmt(spec.amount)}';
    case EffectId.saturation:
      return 'eq=saturation=${_fmt(spec.amount)}';
    case EffectId.exposure:
      return 'exposure=exposure=${_fmt(spec.amount)}';
    case EffectId.highlights:
      final value = _fmt(_clamp(spec.amount, -1, 1));
      return 'colorbalance=rh=$value:gh=$value:bh=$value';
    case EffectId.shadows:
      final value = _fmt(_clamp(spec.amount, -1, 1));
      return 'colorbalance=rs=$value:gs=$value:bs=$value';
    case EffectId.warmth:
      final kelvin = _clamp(spec.amount, 1000, 40000).round();
      return 'colortemperature=temperature=$kelvin';
    case EffectId.tint:
      return 'colorbalance=gm=${_fmt(_clamp(spec.amount, -1, 1))}';
    case EffectId.vibrance:
      return 'vibrance=intensity=${_fmt(_clamp(spec.amount, -2, 2))}';
    case EffectId.sharpness:
      return 'unsharp=5:5:${_fmt(_clamp(spec.amount, 0, 2))}:5:5:0';
    case EffectId.bloom:
      final opacity = _fmt(_clamp(spec.amount == 0 ? 0.65 : spec.amount, 0.1, 1));
      return '{in}split[{id}a][{id}b];[{id}b]eq=brightness=0.15:contrast=1.3,gblur=sigma=12[{id}g];[{id}a][{id}g]blend=all_mode=screen:all_opacity=$opacity{out}';
    case EffectId.halation:
      return '{in}split[{id}a][{id}b];[{id}b]gblur=sigma=10,colorchannelmixer=rr=1.5:rg=0.15:bb=0.2[{id}h];[{id}a][{id}h]blend=all_mode=screen:all_opacity=0.55{out}';
    case EffectId.tiltShift:
      return '{in}split[{id}a][{id}b];[{id}b]gblur=sigma=14[{id}g];[{id}a][{id}g]blend=all_expr=\'if(between(Y,H*0.35,H*0.65),A,B)\',eq=saturation=1.35{out}';
    case EffectId.lightLeaks:
      return 'geq=r=\'r(X,Y)+70*abs(sin(2*PI*T/4))*(1-X/W)\':g=\'g(X,Y)+36*abs(sin(2*PI*T/4))*(1-X/W)\':b=\'b(X,Y)+8*abs(sin(2*PI*T/4))*(1-X/W)\'';
    case EffectId.lensFlare:
      return 'geq=r=\'r(X,Y)+180*exp(-((X-W*0.72)^2+(Y-H*0.28)^2)/8000)\':g=\'g(X,Y)+150*exp(-((X-W*0.72)^2+(Y-H*0.28)^2)/8000)\':b=\'b(X,Y)+90*exp(-((X-W*0.72)^2+(Y-H*0.28)^2)/8000)\'';
    case EffectId.softEdges:
      return '{in}split[{id}a][{id}b];[{id}b]gblur=sigma=16[{id}g];[{id}a][{id}g]blend=all_expr=\'if(lt(hypot((X-W/2)/W,(Y-H/2)/H),0.32),A,B)\'{out}';
    case EffectId.backgroundBlur:
      // Performed natively via SubjectSegmenter (Apple Vision on iOS, ML Kit
      // on Android). Never falls back to a center-weighted mask.
      return null;
  }
}

/// v360, minterpolate, and reverse cannot use ffmpeg's timeline `enable`.
bool effectSupportsTimeline(EffectSpec spec) {
  switch (spec.id) {
    case EffectId.fisheye:
    case EffectId.reverse:
      return false;
    case EffectId.slowDown:
      return !spec.flag;
    default:
      return true;
  }
}

/// A layer window. Timeline-capable filters get `enable=`. The others are
/// split, filtered, and merged with `overlay=enable=`.
String windowedEffect(EffectSpec spec, EffectContext context, double start, double end) {
  final raw = _videoFilter(spec, context);
  if (raw == null) return '';
  final between = 'between(t,${_fmt(start)},${_fmt(end)})';
  if (effectSupportsTimeline(spec) && !raw.contains('{in}')) {
    return "$raw:enable='$between'";
  }
  final body = raw.contains('{in}') ? raw : '{in}$raw{out}';
  return body
      .replaceAll('{in}', 'split[{id}base][{id}fx];[{id}fx]')
      .replaceAll('{out}', '[{id}fxo];[{id}base][{id}fxo]overlay=enable=\'$between\'');
}

String? _audioFilter(EffectSpec spec, EffectContext context) {
  if (_mutesAudio(spec, context)) return null;
  switch (spec.id) {
    case EffectId.slowDown:
      return _atempoChain(_clamp(spec.amount, 0.125, 0.5));
    case EffectId.speedUp:
      return _atempoChain(_clamp(spec.amount, 1.25, 16));
    case EffectId.timeStretch:
      final target = spec.amount;
      final current = context.versionSeconds;
      if (current <= 0 || target <= 0) return null;
      return _atempoChain(current / target);
    default:
      return null;
  }
}

bool _mutesAudio(EffectSpec spec, EffectContext context) {
  switch (spec.id) {
    case EffectId.slowDown:
      return spec.amount < 0.5 - 1e-9;
    case EffectId.reverse:
      return true;
    case EffectId.timeStretch:
      final target = spec.amount;
      final current = context.versionSeconds;
      if (current <= 0 || target <= 0) return false;
      return current / target < 0.5;
    default:
      return false;
  }
}

/// `atempo` only accepts 0.5 to 2, so larger speeds are chained.
String? _atempoChain(double speed) {
  if (speed < 0.5 || (speed - 1).abs() < 1e-9) return null;
  var rest = speed;
  final parts = <String>[];
  while (rest > 2 + 1e-9) {
    parts.add('atempo=2');
    rest /= 2;
  }
  while (rest < 0.5 - 1e-9) {
    parts.add('atempo=0.5');
    rest /= 0.5;
  }
  if ((rest - 1).abs() > 1e-6) {
    parts.add('atempo=${_fmt(rest)}');
  }
  if (parts.isEmpty) return null;
  return parts.join(',');
}

double _clamp(double value, double min, double max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

String _fmt(double value) {
  final rounded = (value * 1000).round() / 1000;
  if ((rounded - rounded.round()).abs() < 1e-9) {
    return rounded.round().toString();
  }
  var text = rounded.toStringAsFixed(3);
  while (text.contains('.') && text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  return text;
}
