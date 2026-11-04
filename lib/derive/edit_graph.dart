import 'edit_project.dart';
import 'effects.dart';

/// One ffmpeg filter_complex for an [EditProject].
///
/// Each clip is trimmed, retimed, and optionally reversed, then the clips
/// are concatenated. Layers are applied on the joined timeline. Filters
/// without timeline support are split and overlaid.
String editFilterGraph(EditProject project) {
  if (project.clips.isEmpty) return '';
  final parts = <String>[];
  final labels = <String>[];
  for (var i = 0; i < project.clips.length; i++) {
    final clip = project.clips[i];
    final speed = clip.speed <= 0 ? 1.0 : clip.speed;
    final label = 'c$i';
    final chain = StringBuffer('[$i:v]trim=start=${_n(clip.inPoint)}:end=${_n(clip.outPoint)},setpts=(PTS-STARTPTS)/${_n(speed)}');
    if (clip.reverse) chain.write(',reverse');
    chain.write('[$label]');
    parts.add(chain.toString());
    labels.add('[$label]');
  }
  final concat = '${labels.join()}concat=n=${labels.length}:v=1:a=0[joined]';
  parts.add(concat);
  var current = 'joined';
  for (var i = 0; i < project.layers.length; i++) {
    final layer = project.layers[i];
    final spec = _specForLayer(layer);
    if (spec == null) continue;
    final next = 'lay$i';
    final window = windowedEffect(
      spec,
      EffectContext(outputFps: project.canvas.fps),
      layer.start,
      layer.end,
    );
    if (window.isEmpty) continue;
    final body = window.replaceAll('{id}', 'lay$i');
    if (body.contains('split[')) {
      parts.add('[$current]$body[$next]');
    } else {
      parts.add('[$current]$body[$next]');
    }
    current = next;
  }
  parts.add('[$current]format=yuv420p[vout]');
  return parts.join(';');
}

EffectSpec? _specForLayer(EditLayer layer) {
  if (layer.type == 'lens') {
    final effect = layer.effect;
    if (effect == null) return null;
    final id = _lensId(effect);
    if (id == null) return null;
    final amount = layer.params['amount'];
    return EffectSpec(
      id: id,
      enabled: true,
      amount: amount is num ? amount.toDouble() : catalogEntry(id).defaultAmount,
      preset: layer.params['preset'] as String? ?? catalogEntry(id).defaultPreset,
    );
  }
  if (layer.type == 'adjust') {
    final key = layer.params.keys.isEmpty ? 'brightness' : layer.params.keys.first;
    final id = _lightId(key);
    if (id == null) return null;
    final value = layer.params[key];
    return EffectSpec(
      id: id,
      enabled: true,
      amount: value is num ? value.toDouble() : catalogEntry(id).defaultAmount,
    );
  }
  return null;
}

EffectId? _lensId(String name) {
  switch (name) {
    case 'fisheye':
      return EffectId.fisheye;
    case 'vignette':
      return EffectId.vignette;
    case 'grain':
    case 'filmGrain':
      return EffectId.filmGrain;
    case 'rgb':
    case 'rgbSplit':
      return EffectId.rgbSplit;
    case 'bloom':
      return EffectId.bloom;
    case 'halation':
      return EffectId.halation;
    case 'tilt':
    case 'tiltShift':
      return EffectId.tiltShift;
    case 'anamorphic':
      return EffectId.anamorphic;
    case 'barrel':
    case 'barrelWarp':
      return EffectId.barrelWarp;
    case 'leaks':
    case 'lightLeaks':
      return EffectId.lightLeaks;
    case 'flare':
    case 'lensFlare':
      return EffectId.lensFlare;
    case 'motion':
    case 'motionBlur':
      return EffectId.motionBlur;
    case 'soft':
    case 'softEdges':
      return EffectId.softEdges;
    case 'background':
    case 'backgroundBlur':
      return EffectId.backgroundBlur;
    default:
      return null;
  }
}

EffectId? _lightId(String name) {
  switch (name) {
    case 'brightness':
      return EffectId.brightness;
    case 'contrast':
      return EffectId.contrast;
    case 'saturation':
      return EffectId.saturation;
    case 'exposure':
      return EffectId.exposure;
    case 'highlights':
      return EffectId.highlights;
    case 'shadows':
      return EffectId.shadows;
    case 'warmth':
      return EffectId.warmth;
    case 'tint':
      return EffectId.tint;
    case 'vibrance':
      return EffectId.vibrance;
    case 'sharpness':
      return EffectId.sharpness;
    default:
      return null;
  }
}

String _n(double value) {
  final rounded = (value * 1000).round() / 1000;
  if ((rounded - rounded.round()).abs() < 1e-9) return rounded.round().toString();
  return rounded.toString();
}
